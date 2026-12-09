# ==============================================================================
# R/team_shot_quality.R - rolling shot quality on both ends for the Momentum Board
# (front-office#327, MB-3). Pure functions, no I/O; wired into
# build_momentum_dataset.R and tested by tests/test_team_shot_quality.R.
#
# Per team, for the last 5 / 10 / 18 games and the season, on offence (the team's
# own field-goal attempts) and defence (its opponents' attempts against it):
#   xefg        expected eFG% from the shot mix: every attempt is given the
#               league's make rate for its zone and shot type this season, and
#               xefg = sum(rate x value weight) / attempts, value weight 1 for a
#               two and 1.5 for a three (the eFG% weighting);
#   actual_efg  (makes + 0.5 x made threes) / attempts over the same attempts;
#   gap         actual_efg - xefg, with gap_low / gap_high (95% interval).
#
# ZONES are RS-1's and #337's (R/defensive_onoff.R classify_shot_zone, ESPN raw
# coordinates converted by R/team_shot_defence.R espn_raw_to_legacy). SHOT TYPE is
# the play-by-play's shot_family (dunk, layup, hook, tip, jump shot, heave). The
# rate for a zone x shot-type cell is the shot-charts empirical-Bayes rate
# (R/team_shot_defence.R tsd_eb_rate: (makes + 15 x zone rate) / (attempts + 15)),
# so thin cells lean on their zone's league rate.
#
# INTERVAL: given the shot mix, each attempt's eFG contribution is a weighted
#   Bernoulli draw, so Var(actual eFG) = sum(w^2 p (1 - p)) / attempts^2 with p the
#   attempt's league rate. gap +/- 1.96 x that standard error (95%). The league
#   rates are treated as known (about 60,000 attempts back them).
#
# SHRINKAGE (5- and 10-game windows only; the 18-game and season windows are
#   published as measured). The shot-charts empirical-Bayes form with its 15
#   pseudo-shot weight: shrunk = (n x window value + 15 x target) / (n + 15),
#   n = attempts in the window.
#     xefg (shot mix), both ends -> the team's own season xefg on that end;
#     defensive gap              -> zero (opponent shot-making is mostly outside a
#                                   defence's control);
#     offensive gap              -> the team's own season offensive gap (shooter
#                                   talent is real).
#   The interval keeps the unshrunk standard error: shrinkage moves the centre and
#   never narrows the range.
#
# RANKS: only among teams with a full window. xefg is ranked on both ends (offence:
#   1 = highest; defence: 1 = lowest allowed). The gap's rank is published only
#   when its interval excludes zero; otherwise rank is null and the reading says
#   "not distinguishable from expected" in words.
# ==============================================================================

# Callers source R/defensive_onoff.R and R/team_shot_defence.R first.
if (!exists("classify_shot_zone", mode = "function") || !exists("tsd_eb_rate", mode = "function")) {
  stop("R/team_shot_quality.R: source R/defensive_onoff.R and R/team_shot_defence.R first")
}

TSQ_INTERVAL_LEVEL <- 0.95
TSQ_INTERVAL_Z <- 1.96
TSQ_SHRINK_WINDOWS <- c(5L, 10L)
TSQ_PRIOR_WEIGHT <- TSD_EB_PRIOR_WEIGHT   # 15 pseudo-shots, web/lib/shotChartUtils.ts M_PRIOR_WEIGHT
TSQ_NOT_DISTINGUISHABLE <- "not distinguishable from expected"
TSQ_ENDS <- c("offence", "defence")

# One row per field-goal attempt from ESPN play-by-play: game, shooting and
# defending ESPN team ids, made, value (2 or 3), zone and shot type. Free throws
# and non-regular-season plays are dropped.
tsq_shots <- function(pbp) {
  need <- c("game_id", "team_id", "home_team_id", "away_team_id", "shooting_play", "type_text",
            "scoring_play", "points_attempted", "coordinate_x_raw", "coordinate_y_raw", "shot_family")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop("tsq_shots: play-by-play lacks ", paste(miss, collapse = ", "))
  keep <- !is.na(pbp$shooting_play) & as.logical(pbp$shooting_play) &
    !grepl("Free Throw", pbp$type_text, ignore.case = TRUE)
  if ("season_type" %in% names(pbp)) keep <- keep & !is.na(pbp$season_type) & pbp$season_type == 2
  s <- pbp[keep, , drop = FALSE]
  tid <- as.character(s$team_id); hid <- as.character(s$home_team_id); aid <- as.character(s$away_team_id)
  leg <- espn_raw_to_legacy(s$coordinate_x_raw, s$coordinate_y_raw)
  out <- data.frame(
    game_id = as.character(s$game_id), shooting_team_id = tid,
    defense_team_id = ifelse(tid == hid, aid, ifelse(tid == aid, hid, NA_character_)),
    made = !is.na(s$scoring_play) & as.logical(s$scoring_play),
    value = as.integer(s$points_attempted),
    zone = classify_shot_zone(leg$x, leg$y, s$points_attempted),
    shot_type = as.character(s$shot_family),
    stringsAsFactors = FALSE)
  out$shot_type[is.na(out$shot_type) | !nzchar(out$shot_type)] <- "unknown"
  out[!is.na(out$defense_team_id) & !is.na(out$zone) & out$value %in% c(2L, 3L), , drop = FALSE]
}

# League make rate for every zone x shot-type cell: the zone's league rate, and the
# cell's empirical-Bayes rate shrunk toward it with the shot-charts rule.
tsq_cell_rates <- function(shots) {
  zr <- tapply(shots$made, shots$zone, mean)
  key <- paste(shots$zone, shots$shot_type, sep = "|")
  att <- tapply(shots$made, key, length); mk <- tapply(shots$made, key, sum)
  zone <- sub("\\|.*$", "", names(att))
  eb <- tsd_eb_rate(as.numeric(mk), as.numeric(att), as.numeric(zr[zone]))
  data.frame(key = names(att), zone = zone, shot_type = sub("^[^|]*\\|", "", names(att)),
             attempts = as.integer(att), made = as.integer(mk), zone_rate = as.numeric(zr[zone]),
             rate = eb$shrunk, stringsAsFactors = FALSE)
}

# Expected make rate per attempt from the cell table.
tsq_expected_rate <- function(shots, cells) {
  cells$rate[match(paste(shots$zone, shots$shot_type, sep = "|"), cells$key)]
}

# Per (game, ESPN team id): offensive and defensive sums. For each end:
#   n  attempts, a  actual eFG numerator (made x weight), x  expected numerator
#   (rate x weight), v  variance numerator (weight^2 x rate x (1 - rate)).
tsq_game_sums <- function(shots) {
  w <- ifelse(shots$value == 3L, 1.5, 1)
  shots$a <- shots$made * w
  shots$x <- shots$p * w
  shots$v <- w^2 * shots$p * (1 - shots$p)
  agg <- function(team_col, prefix) {
    k <- paste(shots$game_id, shots[[team_col]], sep = "|")
    n <- tapply(shots$a, k, length)
    out <- data.frame(key = names(n), n = as.integer(n),
                      a = as.numeric(tapply(shots$a, k, sum)[names(n)]),
                      x = as.numeric(tapply(shots$x, k, sum)[names(n)]),
                      v = as.numeric(tapply(shots$v, k, sum)[names(n)]), stringsAsFactors = FALSE)
    names(out)[-1] <- paste0(prefix, names(out)[-1])
    out
  }
  o <- agg("shooting_team_id", "off_"); d <- agg("defense_team_id", "def_")
  m <- merge(o, d, by = "key", all = TRUE)
  m$game_id <- sub("\\|.*$", "", m$key); m$team_id <- sub("^[^|]*\\|", "", m$key)
  m$key <- NULL
  m
}

# Play-by-play -> attempts with expected rates, cell table and per-game sums.
tsq_from_pbp <- function(pbp) {
  shots <- tsq_shots(pbp)
  if (!nrow(shots)) stop("tsq_from_pbp: no field-goal attempts with a zone in the play-by-play")
  cells <- tsq_cell_rates(shots)
  shots$p <- tsq_expected_rate(shots, cells)
  list(shots = shots, cells = cells, sums = tsq_game_sums(shots))
}

# Attach the per-game sums to the board's team-game panel by game and ESPN team id.
# A game without play-by-play keeps NA sums (so its windows are incomplete).
tsq_attach <- function(p, sums, pbp_game_ids) {
  cols <- c(paste0("off_", c("n", "a", "x", "v")), paste0("def_", c("n", "a", "x", "v")))
  m <- sums[match(paste(p$game_id, p$team_id), paste(sums$game_id, sums$team_id)), cols, drop = FALSE]
  rownames(m) <- NULL
  have <- as.character(p$game_id) %in% as.character(pbp_game_ids)
  for (cc in cols) m[[cc]][have & is.na(m[[cc]])] <- 0
  out <- cbind(p[, c("team", "game_id", "game_date"), drop = FALSE], m)
  out$tsq_complete <- have
  out
}

# The pseudo-shot shrinkage: (n x value + m x target) / (n + m).
tsq_shrink <- function(value, n, target, m = TSQ_PRIOR_WEIGHT) {
  ifelse(is.na(value) | is.na(target) | is.na(n), value, (n * value + m * target) / (n + m))
}

# One end's raw window values from summed counts.
tsq_end_raw <- function(n, a, x, v) {
  ok <- !is.na(n) & n > 0
  xefg <- ifelse(ok, x / n, NA_real_); act <- ifelse(ok, a / n, NA_real_)
  se <- ifelse(ok, sqrt(v) / n, NA_real_)
  list(n = n, xefg = xefg, actual = act, gap = act - xefg, se = se)
}

# Rank among eligible teams; descending = TRUE ranks the largest value 1st.
tsq_rank <- function(value, eligible, descending = TRUE) {
  out <- rep(NA_integer_, length(value))
  ok <- eligible & !is.na(value)
  if (any(ok)) out[ok] <- as.integer(rank(if (descending) -value[ok] else value[ok], ties.method = "min"))
  out
}

# Every team, one window. `w` = number of most recent games, NA for the season.
# `season` = this function's output for the season (the shrinkage targets), or NULL.
tsq_window_frame <- function(g, w, season = NULL, shrink = !is.na(w) && w %in% TSQ_SHRINK_WINDOWS,
                             m = TSQ_PRIOR_WEIGHT, z = TSQ_INTERVAL_Z) {
  teams <- sort(unique(g$team))
  base <- do.call(rbind, lapply(teams, function(t) {
    tg <- g[g$team == t, , drop = FALSE]
    tg <- tg[order(tg$game_date, tg$game_id), , drop = FALSE]
    wg <- if (is.na(w)) tg else utils::tail(tg, w)
    complete <- all(wg$tsq_complete)
    s <- function(cc) if (complete) sum(wg[[cc]]) else NA_real_
    data.frame(team = t, games_played = nrow(wg), ranked = is.na(w) || nrow(tg) >= w, complete = complete,
               first_game = as.character(min(wg$game_date)), last_game = as.character(max(wg$game_date)),
               off_n = s("off_n"), off_a = s("off_a"), off_x = s("off_x"), off_v = s("off_v"),
               def_n = s("def_n"), def_a = s("def_a"), def_x = s("def_x"), def_v = s("def_v"),
               stringsAsFactors = FALSE)
  }))
  if (shrink && is.null(season)) stop("tsq_window_frame: shrinkage needs the season frame")
  for (end in c("off", "def")) {
    r <- tsq_end_raw(base[[paste0(end, "_n")]], base[[paste0(end, "_a")]], base[[paste0(end, "_x")]],
                     base[[paste0(end, "_v")]])
    base[[paste0(end, "_xefg_raw")]] <- r$xefg
    base[[paste0(end, "_actual")]] <- r$actual
    base[[paste0(end, "_gap_raw")]] <- r$gap
    base[[paste0(end, "_se")]] <- r$se
    if (shrink) {
      si <- match(base$team, season$team)
      x_target <- season[[paste0(end, "_xefg_raw")]][si]
      # Defensive gap -> zero; offensive gap -> the team's own season gap.
      g_target <- if (end == "def") rep(0, nrow(base)) else season$off_gap_raw[si]
      base[[paste0(end, "_xefg")]] <- tsq_shrink(r$xefg, r$n, x_target, m)
      base[[paste0(end, "_gap")]] <- tsq_shrink(r$gap, r$n, g_target, m)
      base[[paste0(end, "_xefg_target")]] <- x_target
      base[[paste0(end, "_gap_target")]] <- g_target
    } else {
      base[[paste0(end, "_xefg")]] <- r$xefg
      base[[paste0(end, "_gap")]] <- r$gap
      base[[paste0(end, "_xefg_target")]] <- NA_real_
      base[[paste0(end, "_gap_target")]] <- NA_real_
    }
    gp <- base[[paste0(end, "_gap")]]; se <- base[[paste0(end, "_se")]]
    base[[paste0(end, "_gap_low")]] <- gp - z * se
    base[[paste0(end, "_gap_high")]] <- gp + z * se
    # Judged on the bounds as published (4 decimals), so the flag always matches the numbers shown.
    base[[paste0(end, "_includes_zero")]] <- !is.na(gp) & round(base[[paste0(end, "_gap_low")]], 4) <= 0 &
      round(base[[paste0(end, "_gap_high")]], 4) >= 0
    elig <- base$ranked & base$complete
    # Offence: 1st = highest (best shot mix / most above expected).
    # Defence: 1st = lowest allowed (best shot mix allowed / opponents furthest below expected).
    desc <- end == "off"
    base[[paste0(end, "_xefg_rank")]] <- tsq_rank(base[[paste0(end, "_xefg")]], elig, descending = desc)
    gr <- tsq_rank(gp, elig, descending = desc)
    gr[base[[paste0(end, "_includes_zero")]]] <- NA_integer_
    base[[paste0(end, "_gap_rank")]] <- gr
  }
  base
}

# Reading of a gap in words, by end.
tsq_reading <- function(gap, includes_zero, end) {
  if (is.na(gap)) return(NULL)
  if (isTRUE(includes_zero)) return(TSQ_NOT_DISTINGUISHABLE)
  if (end == "offence") {
    if (gap > 0) "making more than expected" else "making less than expected"
  } else {
    if (gap > 0) "opponents making more than expected" else "opponents making less than expected"
  }
}

# ------------------------------------------------------------------------------
# Payload: the board's `team_shot_quality` block and its methods text.
#   g           tsq_attach() output (this season's team-games with shot sums)
#   cells       tsq_cell_rates() output
#   windows     the board's game windows (5, 10, 18)
#   team_names  named vector team -> display name
# ------------------------------------------------------------------------------
tsq_payload <- function(g, cells, windows, team_names, default_window = "season", total_shots = NA_integer_) {
  rnd <- function(x, d = 4) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else round(as.numeric(x), d)
  int <- function(x) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else as.integer(x)
  season <- tsq_window_frame(g, NA_integer_)
  keys <- c(as.character(windows), "season")
  by_window <- list(); league_windows <- list()
  for (k in keys) {
    w <- if (k == "season") NA_integer_ else as.integer(k)
    f <- if (k == "season") season else tsq_window_frame(g, w, season)
    shrunk <- !is.na(w) && w %in% TSQ_SHRINK_WINDOWS
    ok <- f$complete
    league_windows[[k]] <- list(
      attempts = int(sum(f$off_n[ok])),
      xefg = rnd(sum(f$off_x[ok]) / sum(f$off_n[ok])),
      actual_efg = rnd(sum(f$off_a[ok]) / sum(f$off_n[ok])))
    elig_n <- sum(f$ranked & f$complete)
    end_block <- function(r, pre, end) {
      gp <- r[[paste0(pre, "_gap")]]
      iz <- r[[paste0(pre, "_includes_zero")]]
      reasons <- list()
      if (!isTRUE(r$complete)) reasons$row <- "play-by-play missing for at least one game in the window"
      else if (!isTRUE(r$ranked)) reasons$ranks <- sprintf("fewer than %s games played (%d), so unranked in this window", k, r$games_played)
      else if (isTRUE(iz)) reasons$gap_rank <- "the gap's interval includes zero, so it is not ranked"
      list(
        attempts = int(r[[paste0(pre, "_n")]]),
        xefg = rnd(r[[paste0(pre, "_xefg")]]),
        xefg_raw = rnd(r[[paste0(pre, "_xefg_raw")]]),
        xefg_rank = int(r[[paste0(pre, "_xefg_rank")]]),
        actual_efg = rnd(r[[paste0(pre, "_actual")]]),
        gap = rnd(gp), gap_raw = rnd(r[[paste0(pre, "_gap_raw")]]),
        gap_low = rnd(r[[paste0(pre, "_gap_low")]]), gap_high = rnd(r[[paste0(pre, "_gap_high")]]),
        gap_se = rnd(r[[paste0(pre, "_se")]], 5),
        gap_interval_includes_zero = if (is.na(gp)) NULL else isTRUE(iz),
        gap_rank = int(r[[paste0(pre, "_gap_rank")]]),
        gap_reading = tsq_reading(gp, iz, end),
        shrinkage = if (shrunk) list(
          xefg_target = rnd(r[[paste0(pre, "_xefg_target")]]),
          gap_target = rnd(r[[paste0(pre, "_gap_target")]]),
          gap_target_rule = if (end == "defence") "zero" else "team's own season offensive gap",
          prior_weight_attempts = TSQ_PRIOR_WEIGHT) else NULL,
        null_reasons = if (length(reasons)) reasons else NULL)
    }
    f <- f[order(is.na(f$off_xefg_rank), f$off_xefg_rank, f$team), , drop = FALSE]
    rows <- lapply(seq_len(nrow(f)), function(i) {
      r <- f[i, ]
      list(team = r$team, team_name = unname(team_names[r$team]),
           games_played = r$games_played, ranked = isTRUE(r$ranked), complete = isTRUE(r$complete),
           first_game = r$first_game, last_game = r$last_game,
           offence = end_block(r, "off", "offence"), defence = end_block(r, "def", "defence"))
    })
    by_window[[k]] <- list(window = k, label = if (k == "season") "Season" else sprintf("Last %s games", k),
                           shrunk = shrunk, ranked_count = int(elig_n), team_count = nrow(f), rows = rows)
  }

  cell_rows <- cells[order(cells$zone, -cells$attempts), , drop = FALSE]
  league <- list(
    by_window = league_windows, total_attempts = int(total_shots),
    cells = lapply(seq_len(nrow(cell_rows)), function(i) list(
      zone = cell_rows$zone[i], shot_type = cell_rows$shot_type[i], attempts = cell_rows$attempts[i],
      made = cell_rows$made[i], zone_rate = rnd(cell_rows$zone_rate[i]), rate = rnd(cell_rows$rate[i]))))

  methods <- list(
    definition = "Expected eFG% (xefg) is the eFG% a league-average shooter would make on the team's shot mix: each field-goal attempt is given this season's league make rate for its zone and shot type, weighted 1 for a two and 1.5 for a three, and averaged over the attempts. Actual eFG% = (makes + 0.5 x made threes) / attempts over the same attempts. The gap is actual minus expected. Offense uses the team's own attempts; defense uses its opponents' attempts against it.",
    zones = "Zones are the RS-1 and team shot defense zones (rim, paint outside the rim, mid-range, corner 3, above-the-break 3; R/defensive_onoff.R classify_shot_zone). Shot types are the play-by-play's shot families (dunk, layup, hook, tip, jump shot, heave). A zone and shot-type cell's rate is the shot-charts empirical-Bayes rate, (makes + 15 x the zone's league rate) / (attempts + 15), so thin cells lean on their zone.",
    windows = sprintf("Last %s games and the season to date, the board's windows. A team with fewer games than the window shows its games so far and has no rank.", paste(windows, collapse = ", ")),
    interval = list(
      method = "Given the shot mix, each attempt adds a weighted make-or-miss to actual eFG%, so the standard error of the gap is the square root of the sum of (weight squared x p x (1 - p)) divided by the attempts, with p the attempt's league rate. The interval is the gap plus or minus 1.96 standard errors. The league rates are treated as known. On the 5- and 10-game windows the interval keeps this unshrunk standard error, so shrinkage moves its center and never narrows it.",
      level = TSQ_INTERVAL_LEVEL, z = TSQ_INTERVAL_Z,
      reading = sprintf("When the interval includes zero the gap is described as \"%s\" and has no rank.", TSQ_NOT_DISTINGUISHABLE)),
    shrinkage = list(
      windows = "Only the 5- and 10-game windows are shrunk; the 18-game and season windows are published as measured.",
      form = sprintf("The shot-charts empirical-Bayes form: shrunk = (attempts x window value + %d x target) / (attempts + %d), the same %d pseudo-shot weight the shot charts use. At 5 games (about 450 attempts) the target carries about 3%% of the weight, at 10 games under 2%%.", TSQ_PRIOR_WEIGHT, TSQ_PRIOR_WEIGHT, TSQ_PRIOR_WEIGHT),
      xefg = "Expected eFG% (shot mix), both ends: shrunk toward the team's own season expected eFG% on that end.",
      defensive_gap = "Defensive gap: shrunk toward zero. How well opponents make their shots is mostly outside a defense's control, so shrinking toward the team's own season gap would treat a season of good or bad luck as skill.",
      offensive_gap = "Offensive gap: shrunk toward the team's own season offensive gap, since shooter talent is real.",
      target_season = "The season target is the team's season to date, the same season window shown on the board.",
      published = "Both the shrunk value (xefg, gap) and the measured one (xefg_raw, gap_raw) are published; actual eFG% is never shrunk, so on these windows the shrunk gap is not exactly actual minus shrunk expected."),
    ranks = "Expected eFG% is ranked on both ends among teams with a full window (offense: 1st = the best shot mix; defense: 1st = the lowest expected eFG% allowed). The gap is ranked in the same direction (offense: 1st = most above expected; defense: 1st = opponents furthest below expected), but its rank is shown only when its interval excludes zero.",
    actual_vs_box = "Actual eFG% here is counted from play-by-play attempts with a location, so it can differ slightly from the box-score eFG% elsewhere on the board.",
    nulls = "Values that cannot be computed are left blank with the reason; nothing is filled in.")

  list(block = list(windows = keys, default_window = as.character(default_window), league = league,
                    by_window = by_window),
       methods = methods)
}
