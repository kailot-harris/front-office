# ==============================================================================
# R/defensive_onoff.R - helpers for the defensive reliability study
# (front-office#335 RS-1; extends the NBA_analytics#253 leader reliability study)
#
# Pure functions, no I/O. Used by tools/defensive_reliability_study.R and
# build_defense_dataset.R (the measured rim-share shift, front-office#336), and
# tested by tests/test_defensive_onoff.R and tests/test_build_defense_dataset.R.
#
#   classify_shot_zone()    rim / paint / mid_range / corner_3 / above_break_3
#                           from NBA Stats legacy shot coordinates.
#   clock_to_seconds()      "PT11M40.00S" -> 700 (seconds left in the period).
#   join_shots_to_lineups() each shot -> the five defenders on the floor, from
#                           the published possession table (hoopR
#                           load_nba_stats_possessions), matched on game,
#                           period, shooting team and clock.
#   player_game_onoff()     per defender and game: opponent shots and makes by
#                           zone while he was on the floor and while he was off.
#   team_game_shots()       per defence and game: opponent shots and makes by zone.
#   onoff_deterrence()      on-floor share of opponent shots in a zone minus
#                           off-floor share ("raw deterrence").
#   onoff_contest()         on-floor opponent accuracy in a zone minus off-floor
#                           accuracy ("raw contest").
#   rim_proxy_values()      the box-score rim formula that build_defense_dataset.R
#                           published as rimDfgDelta / rimDeterrenceIndex before
#                           front-office#336, for any sample (the study's
#                           rim_proxy rows; the producer now keeps it only,
#                           unpublished, for the defensive role).
#   rim_shift_opponent_shots()  opponent field-goal attempts from ESPN play-by-play
#                           with the defending side and play number (DS-1's filter
#                           and zones).
#   join_shots_to_stints()  each such shot -> the five defenders on the floor, from
#                           the stints of cache/stint_lineups.rds.
#   player_rim_shift()      per player, season totals: on-floor share of opponent
#                           shots at the rim minus off-floor share in the same
#                           games, in percentage points (front-office#336).
#   gate_by_reliability()   the owner's reliability rule for a per-player value:
#                           ranked / early_read / hidden, hidden values -> NA.
#
# The reliability machinery (cum sums, first reach, weighted bootstrap
# correlation, Spearman-Brown, crossings) is copied unchanged from
# tools/leader_reliability_study.R so the method is the same; only
# cum_frame_multi() generalises cum_frame() from two summed columns to several,
# because an on/off difference needs four sums instead of a numerator and a
# denominator.
# ==============================================================================

DEF_ZONES <- c("rim", "paint", "mid_range", "corner_3", "above_break_3")
DEF_ZONE_LABELS <- c(rim = "Rim", paint = "Paint (non-rim)", mid_range = "Mid-range",
                     corner_3 = "Corner 3", above_break_3 = "Above-the-break 3")

# NBA Stats legacy coordinates: tenths of a foot, hoop at (0, 0), baseline at
# y = -47.5. Zones follow the NBA's own shot-zone boundaries:
#   rim           2-point shot within 4 ft of the hoop (restricted area)
#   paint         other 2-point shot inside the lane (|x| < 8 ft, up to the
#                 free-throw line 19 ft from the baseline: y < 142.5)
#   mid_range     every other 2-point shot
#   corner_3      3-point shot below the break (y <= 92.5, 14 ft from the baseline)
#   above_break_3 every other 3-point shot
classify_shot_zone <- function(x, y, shot_value) {
  x <- as.numeric(x); y <- as.numeric(y); v <- as.integer(shot_value)
  d <- sqrt(x^2 + y^2) / 10
  out <- rep(NA_character_, length(x))
  two <- !is.na(v) & v == 2L & !is.na(d)
  three <- !is.na(v) & v == 3L & !is.na(y)
  out[two & d <= 4] <- "rim"
  out[two & d > 4 & abs(x) < 80 & y < 142.5] <- "paint"
  out[two & is.na(out)] <- "mid_range"
  out[three & y <= 92.5] <- "corner_3"
  out[three & y > 92.5] <- "above_break_3"
  out
}

clock_to_seconds <- function(clock) {
  m <- regmatches(clock, regexec("^PT([0-9]+)M([0-9.]+)S$", clock))
  vapply(m, function(z) if (length(z) == 3L) as.numeric(z[2]) * 60 + as.numeric(z[3]) else NA_real_, 0)
}

# shots: game_id, period, team_id (shooting team), clock or secs, made (logical), zone
# poss:  game_id, period, offense_team_id, defense_team_id, start_seconds_remaining,
#        end_seconds_remaining, def_player_1..5
# A shot belongs to the possession of its team that contains its clock time
# (end <= t <= start). Ties at a boundary go to the earlier possession (larger
# start). Shots with no matching possession are returned with NA defenders.
join_shots_to_lineups <- function(shots, poss) {
  stopifnot(requireNamespace("data.table", quietly = TRUE))
  S <- data.table::data.table(
    sid = seq_len(nrow(shots)), game_id = as.character(shots$game_id),
    period = as.integer(shots$period), team = as.character(shots$team_id),
    t = as.numeric(shots$secs))
  P <- data.table::data.table(
    pid = seq_len(nrow(poss)), game_id = as.character(poss$game_id),
    period = as.integer(poss$period), team = as.character(poss$offense_team_id),
    start = as.numeric(poss$start_seconds_remaining), end = as.numeric(poss$end_seconds_remaining))
  m <- P[S, on = .(game_id, period, team, start >= t, end <= t),
         .(sid = i.sid, pid = x.pid, pstart = x.start), nomatch = NA, allow.cartesian = TRUE]
  data.table::setorder(m, sid, -pstart, pid)
  m <- m[!duplicated(m$sid)]
  pid <- m$pid[match(seq_len(nrow(shots)), m$sid)]
  out <- shots
  out$defense_team_id <- as.character(poss$defense_team_id)[pid]
  for (k in 1:5) out[[paste0("def_", k)]] <- as.character(poss[[paste0("def_player_", k)]])[pid]
  out
}

# Per defence and game: opponent shots (att_<zone>, made_<zone>, att_all, made_all).
team_game_shots <- function(js) {
  js <- js[!is.na(js$defense_team_id) & !is.na(js$zone), , drop = FALSE]
  key <- paste(js$game_id, js$defense_team_id, sep = "|")
  u <- unique(key)
  out <- data.frame(game_id = sub("\\|.*$", "", u), team_id = sub("^.*\\|", "", u), stringsAsFactors = FALSE)
  idx <- match(key, u)
  for (z in DEF_ZONES) {
    out[[paste0("att_", z)]]  <- tabulate(idx[js$zone == z], length(u))
    out[[paste0("made_", z)]] <- tabulate(idx[js$zone == z & js$made], length(u))
  }
  out$att_all <- tabulate(idx, length(u))
  out
}

# Per defender and game: on-floor counts (on_att_<z>, on_made_<z>, on_all) and
# off-floor counts (off_att_<z>, off_made_<z>, off_all) = team total - on-floor.
# A defender appears for a game only if he was on the floor for at least one
# opponent shot in it.
player_game_onoff <- function(js) {
  js <- js[!is.na(js$defense_team_id) & !is.na(js$zone), , drop = FALSE]
  long <- do.call(rbind, lapply(1:5, function(k) data.frame(
    game_id = js$game_id, team_id = js$defense_team_id, player_id = js[[paste0("def_", k)]],
    zone = js$zone, made = js$made, stringsAsFactors = FALSE)))
  long <- long[!is.na(long$player_id), , drop = FALSE]
  key <- paste(long$game_id, long$team_id, long$player_id, sep = "|")
  u <- unique(key)
  parts <- do.call(rbind, strsplit(u, "|", fixed = TRUE))
  out <- data.frame(game_id = parts[, 1], team_id = parts[, 2], player_id = parts[, 3], stringsAsFactors = FALSE)
  idx <- match(key, u)
  for (z in DEF_ZONES) {
    out[[paste0("on_att_", z)]]  <- tabulate(idx[long$zone == z], length(u))
    out[[paste0("on_made_", z)]] <- tabulate(idx[long$zone == z & long$made], length(u))
  }
  out$on_all <- tabulate(idx, length(u))
  tg <- team_game_shots(js)
  ti <- match(paste(out$game_id, out$team_id), paste(tg$game_id, tg$team_id))
  for (z in DEF_ZONES) {
    out[[paste0("off_att_", z)]]  <- tg[[paste0("att_", z)]][ti]  - out[[paste0("on_att_", z)]]
    out[[paste0("off_made_", z)]] <- tg[[paste0("made_", z)]][ti] - out[[paste0("on_made_", z)]]
  }
  out$off_all <- tg$att_all[ti] - out$on_all
  out
}

safe_div <- function(a, b) ifelse(!is.na(b) & b > 0, a / b, NA_real_)

# Raw deterrence: share of opponent shots in the zone on the floor minus off it.
# Positive = opponents took MORE of their shots in that zone with him on the floor.
onoff_deterrence <- function(on_z, on_all, off_z, off_all) {
  safe_div(on_z, on_all) - safe_div(off_z, off_all)
}

# Raw contest: opponent accuracy in the zone on the floor minus off it.
# Positive = opponents shot BETTER in that zone with him on the floor.
onoff_contest <- function(on_made, on_att, off_made, off_att) {
  safe_div(on_made, on_att) - safe_div(off_made, off_att)
}

# Position normalisation for ESPN box abbreviations: older seasons use
# PG/SG/SF/PF, the current season uses G/F/C (build_defense_dataset.R reads G/F/C).
normalise_espn_position <- function(pos) {
  pos <- toupper(as.character(pos))
  ifelse(pos %in% c("G", "PG", "SG"), "G", ifelse(pos %in% c("F", "SF", "PF"), "F",
         ifelse(pos == "C", "C", NA_character_)))
}

# The box-score rim formula behind the old rimDfgDelta and rimDeterrenceIndex
# (build_defense_dataset.R before front-office#336), for any sample. Inputs are
# sample totals. The producer no longer publishes it; it keeps an internal copy
# only for the Primary Rim Anchor role.
#   pos      player's position (G / F / C) -> matchup prior
#   n_<pos>  observed matchup events against PG/SG/SF/PF/C opponents
#   max_blk  league maximum blocks per 36 (the producer's normaliser)
# Returns NA for both when the producer would publish null (no matchup events).
RIM_PRIORS <- list(
  G = c(pg = 6.0, sg = 6.0, sf = 2.0, pf = 0.8, c = 0.2),
  F = c(pg = 2.5, sg = 3.5, sf = 5.0, pf = 3.0, c = 1.0),
  C = c(pg = 0.8, sg = 1.2, sf = 3.0, pf = 4.0, c = 6.0))
rim_proxy_values <- function(min, blk, dreb, pos, n_pg, n_sg, n_sf, n_pf, n_c, max_blk) {
  n <- length(min)
  out <- list(rim_dfg_delta = rep(NA_real_, n), rim_deterrence_index = rep(NA_real_, n))
  eff_min <- pmax(min, 40.0)
  blk36 <- blk / eff_min * 36
  dreb36 <- dreb / eff_min * 36
  pr <- t(vapply(pos, function(p) {
    p <- if (identical(p, "G")) "G" else if (identical(p, "F")) "F" else "C"
    RIM_PRIORS[[p]]
  }, numeric(5)))
  sm <- cbind(n_pg, n_sg, n_sf, n_pf, n_c) + pr
  tot <- rowSums(sm)
  pf_pct <- round(sm[, 4] / tot * 100, 1)
  c_pct <- round(100 - (round(sm[, 1] / tot * 100, 1) + round(sm[, 2] / tot * 100, 1) +
                        round(sm[, 3] / tot * 100, 1) + pf_pct), 1)
  has_m <- (n_pg + n_sg + n_sf + n_pf + n_c) > 0
  rim_presence <- (c_pct + pf_pct) / 100
  rim_factor <- (blk36 / max_blk) * 0.65 + (pmin(dreb36, 12.0) / 12.0) * 0.20 + rim_presence * 0.15
  out$rim_dfg_delta <- ifelse(has_m, round(2.2 - rim_factor * 16.5, 1), NA_real_)
  out$rim_deterrence_index <- ifelse(has_m, round(pmax(0.1, rim_factor * 10.0), 1), NA_real_)
  out
}

# ---- Measured player rim-share shift (front-office#336, owner decision 2026-12-10) ----
#
# The same measure as the team defensive shot chart (DS-1, front-office#337,
# R/team_shot_defence.R) and the defensive reliability study's player rim
# deterrence (det_player_rim): the player's on-floor share of opponent shots at
# the rim minus his off-floor share, in the games he played. Data and zones are
# DS-1's (current-season ESPN play-by-play, classify_shot_zone() on the raw
# coordinates); the on/off counts are player_game_onoff() above, unchanged.

# Opponent field-goal attempts, one row per shot. The filter is exactly
# tsd_opponent_shots() (R/team_shot_defence.R): shooting plays except free
# throws, regular season only, raw coordinates -> legacy -> classify_shot_zone.
# It also keeps the play number (game_play_number, the stints' play span), the
# period and whether the defence is the home side. Needs espn_raw_to_legacy()
# (source R/team_shot_defence.R first).
rim_shift_opponent_shots <- function(pbp) {
  if (!exists("espn_raw_to_legacy", mode = "function")) {
    stop("rim_shift_opponent_shots: source R/team_shot_defence.R first (espn_raw_to_legacy)")
  }
  need <- c("game_id", "game_play_number", "period_number", "team_id", "home_team_id", "away_team_id",
            "shooting_play", "type_text", "scoring_play", "points_attempted",
            "coordinate_x_raw", "coordinate_y_raw")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop("rim_shift_opponent_shots: play-by-play lacks ", paste(miss, collapse = ", "))
  keep <- !is.na(pbp$shooting_play) & as.logical(pbp$shooting_play) &
    !grepl("Free Throw", pbp$type_text, ignore.case = TRUE)
  if ("season_type" %in% names(pbp)) keep <- keep & !is.na(pbp$season_type) & pbp$season_type == 2
  s <- pbp[keep, , drop = FALSE]
  tid <- as.character(s$team_id); hid <- as.character(s$home_team_id); aid <- as.character(s$away_team_id)
  def <- ifelse(tid == hid, aid, ifelse(tid == aid, hid, NA_character_))
  leg <- espn_raw_to_legacy(s$coordinate_x_raw, s$coordinate_y_raw)
  out <- data.frame(
    game_id = as.character(s$game_id), play = as.numeric(s$game_play_number),
    period = as.integer(s$period_number),
    defense_team_id = def, defense_is_home = def == hid,
    made = !is.na(s$scoring_play) & as.logical(s$scoring_play),
    zone = classify_shot_zone(leg$x, leg$y, s$points_attempted),
    stringsAsFactors = FALSE)
  out[!is.na(out$defense_team_id) & !is.na(out$zone) & !is.na(out$play), , drop = FALSE]
}

# Each shot -> the defending five, from stint rows of cache/stint_lineups.rds
# (build_stint_dataset.R; one row per stint and player on the floor, with
# stint_key, game_id, period, is_home, first_play, last_play). A shot belongs
# to the stint of its game and period whose play span first_play..last_play
# holds its play number: the rotation files' event-to-stint rule
# (build_rotation_events.R). Stints without exactly five players a side are
# not used; shots that match no stint are dropped, so they count neither on
# nor off the floor. Returns the columns player_game_onoff() reads: game_id,
# defense_team_id, zone, made, def_1..def_5.
join_shots_to_stints <- function(shots, stints) {
  stopifnot(requireNamespace("data.table", quietly = TRUE))
  st <- data.frame(stint_key = as.character(stints$stint_key), game_id = as.character(stints$game_id),
                   period = as.integer(stints$period), is_home = as.logical(stints$is_home),
                   first_play = as.numeric(stints$first_play), last_play = as.numeric(stints$last_play),
                   player_id = as.character(stints$player_id), stringsAsFactors = FALSE)
  st <- st[!is.na(st$first_play) & !is.na(st$last_play) & !is.na(st$is_home) & !is.na(st$player_id), , drop = FALSE]
  st <- st[order(st$stint_key, st$player_id), , drop = FALSE]
  fives <- function(home) {
    d <- st[st$is_home == home, , drop = FALSE]
    sp <- split(d$player_id, d$stint_key)
    sp[lengths(sp) == 5L]
  }
  h5 <- fives(TRUE); a5 <- fives(FALSE)
  keys <- intersect(names(h5), names(a5))
  span <- st[!duplicated(st$stint_key), c("stint_key", "game_id", "period", "first_play", "last_play")]
  span <- span[span$stint_key %in% keys, , drop = FALSE]
  P <- data.table::data.table(pid = seq_len(nrow(span)), game_id = span$game_id, period = span$period,
                              first = span$first_play, last = span$last_play)
  S <- data.table::data.table(sid = seq_len(nrow(shots)), game_id = as.character(shots$game_id),
                              period = as.integer(shots$period), play = as.numeric(shots$play))
  m <- P[S, on = .(game_id, period, first <= play, last >= play),
         .(sid = i.sid, pid = x.pid), nomatch = NULL, mult = "first"]
  pid <- m$pid[match(seq_len(nrow(shots)), m$sid)]
  ok <- !is.na(pid)
  out <- data.frame(game_id = as.character(shots$game_id)[ok],
                    defense_team_id = as.character(shots$defense_team_id)[ok],
                    zone = shots$zone[ok], made = shots$made[ok], stringsAsFactors = FALSE)
  key <- span$stint_key[pid[ok]]
  home <- shots$defense_is_home[ok]
  five <- mapply(function(k, h) if (isTRUE(h)) h5[[k]] else a5[[k]], key, home, SIMPLIFY = FALSE, USE.NAMES = FALSE)
  for (j in 1:5) out[[paste0("def_", j)]] <- vapply(five, `[`, character(1), j)
  out
}

# Per player, season totals over the games he played (player_game_onoff()):
#   games       games in which he was on the floor for an opponent shot
#   on_rim, on_all    opponent rim attempts and all attempts while on the floor
#   off_rim, off_all  the same while off the floor, in those games
#   rim_shift_pp      100 x (on_rim / on_all - off_rim / off_all), percentage
#                     points; negative = opponents took a smaller share of their
#                     shots at the rim while he was on the floor. Unrounded.
# The sample unit is on_all (opponent shots faced on the floor), the unit of the
# study's det_player_rim curve.
player_rim_shift <- function(js) {
  g <- player_game_onoff(js)
  if (!nrow(g)) {
    return(data.frame(player_id = character(0), games = integer(0), on_rim = numeric(0), on_all = numeric(0),
                      off_rim = numeric(0), off_all = numeric(0), rim_shift_pp = numeric(0)))
  }
  ids <- sort(unique(g$player_id))
  idx <- match(g$player_id, ids)
  tot <- function(v) as.numeric(tapply(v, factor(idx, levels = seq_along(ids)), sum))
  out <- data.frame(player_id = ids, games = tabulate(idx, length(ids)),
                    on_rim = tot(g$on_att_rim), on_all = tot(g$on_all),
                    off_rim = tot(g$off_att_rim), off_all = tot(g$off_all), stringsAsFactors = FALSE)
  out$rim_shift_pp <- 100 * onoff_deterrence(out$on_rim, out$on_all, out$off_rim, out$off_all)
  out
}

# The owner's reliability rule (2026-12-09) for one per-player value. The
# minimums are a study curve's ranked (0.7) and early-read (0.5) sample sizes
# from derive_reliability_minimums() (R/standard_scores.R); NA where the curve
# never reaches the bar. Uses reliability_status() from R/standard_scores.R, so
# the statuses match the ZS-1 block. Hidden values become NA: the producer
# publishes them as null, never a stand-in.
gate_by_reliability <- function(value, sample, ranked_minimum, early_read_minimum) {
  if (!exists("reliability_status", mode = "function")) {
    stop("gate_by_reliability: source R/standard_scores.R first (reliability_status)")
  }
  status <- reliability_status(sample, ranked_minimum, early_read_minimum)
  value[status == "hidden"] <- NA_real_
  list(value = value, status = status)
}

# ---- Reliability machinery, copied unchanged from tools/leader_reliability_study.R ----
boot_cor <- function(Wm, idx, x, y) {
  x <- x - mean(x); y <- y - mean(y)
  Wq  <- Wm[idx, , drop = FALSE]
  sw  <- colSums(Wq)
  sx  <- drop(crossprod(Wq, x));     sy  <- drop(crossprod(Wq, y))
  sxx <- drop(crossprod(Wq, x * x)); syy <- drop(crossprod(Wq, y * y))
  sxy <- drop(crossprod(Wq, x * y))
  num <- sw * sxy - sx * sy
  den <- sqrt(pmax(sw * sxx - sx^2, 0) * pmax(sw * syy - sy^2, 0))
  ifelse(den > 0, num / den, NA_real_)
}
sb  <- function(r) 2 * r / (1 + r)
q95 <- function(v) {
  v <- v[is.finite(v)]
  if (length(v) < 10) return(c(NA_real_, NA_real_))
  unname(quantile(v, c(0.025, 0.975)))
}
first_reach <- function(cf, n) {
  r <- cf[!is.na(cf$cu) & cf$cu >= n, ]
  r[!duplicated(r$grp), ]
}
first_cross <- function(grid, v, bar) { i <- which(!is.na(v) & v >= bar); if (length(i)) grid[i[1]] else Inf }
cross_summary <- function(grid, point_curve, boot_mat, bar, scale = 1) {
  pt <- first_cross(grid, point_curve, bar)
  bc <- apply(boot_mat, 2, function(v) first_cross(grid, v, bar))
  qs <- unname(quantile(bc, c(0.025, 0.975), type = 1))
  list(bar = bar, point = if (is.finite(pt)) pt * scale else NULL,
       lo = if (is.finite(qs[1])) qs[1] * scale else NULL,
       hi = if (is.finite(qs[2])) qs[2] * scale else NULL,
       share_not_reached = mean(!is.finite(bc)))
}

# cum_frame() generalised: cumulative sums of several named components along each
# ordered sequence (grp, ordered by k). comps: named list of numeric vectors.
cum_frame_multi <- function(d, comps, unit, grp) {
  o <- order(grp, d$k)
  out <- data.frame(grp = grp[o], ps = d$ps[o])
  for (nm in names(comps)) out[[nm]] <- ave(comps[[nm]][o], grp[o], FUN = cumsum)
  out$cu <- ave(unit[o], grp[o], FUN = cumsum)
  out
}

# Shrinkage constant K for a starting estimate: the sample size at which an
# n-unit sample would carry reliability 0.5 under r(n) = n / (n + K), fitted by
# least squares on the measure's own split-half curve (points with 0 < r < 1).
fit_shrinkage_k <- function(n, r) {
  ok <- is.finite(r) & r > 0 & r < 1
  if (sum(ok) < 3) return(NA_real_)
  f <- function(K) sum((r[ok] - n[ok] / (n[ok] + K))^2)
  optimize(f, c(1, 1e6))$minimum
}

# Starting-estimate blend: (n * x + K * prior) / (n + K).
blend_with_prior <- function(x, n_units, prior, K) (n_units * x + K * prior) / (n_units + K)
