# ==============================================================================
# build_defence_deterrence.R
# Defence-level deterrence and contest (front-office#339, NF-1).
#
# For every defence, where did opponents throw and run AGAINST THIS DEFENCE, compared with
# what those same offences did against every other defence?
#
#   Pass grid: 3 directions (pass_location: left, middle, right) x 2 depths (pass_length:
#     short, deep) = 6 cells. Targeted passes only (a sack, scramble or throw with no charted
#     location or length has no cell). Mean air_yards is reported per cell as context.
#   Run lanes: 7 lanes from left end to right end (run_location with run_gap; "middle" is one
#     lane). Designed runs only (qb_scramble == 0). Two-point tries are excluded.
#
#   Deterrence (per cell/lane): share of this defence's opponent plays that went to the cell,
#     minus the expected share = each opponent's own share against every OTHER defence,
#     weighted by that opponent's plays in this defence's sample. Reported in percentage
#     points (share x 100).
#   Contest (per cell/lane): opponents' success rate (points) and EPA per play in the cell
#     against this defence, minus the same offences' figures in that cell against every other
#     defence, weighted by each opponent's plays in the cell against this defence. An
#     opponent with no plays in the cell against anyone else uses the league figure for the
#     cell excluding this defence.
#   A defence whose opponents behave exactly as they do against everyone else gets 0.
#
#   Intervals: game-block bootstrap of the defence's games (DETERRENCE_N_BOOT resamples),
#     percentile 95%. Opponent baselines are held fixed (they come from far larger samples).
#
#   Reliability (owner rule 2026-12-09, config.R DETERRENCE_RANK_AT / DETERRENCE_EARLY_AT):
#     the leader reliability study's split-half method (tools/leader_reliability_study.R,
#     NFL_analytics#229 / NBA_analytics#253) applied to these team measures on the current
#     season: each defence's games in week order, odd games = half A, even = half B; at n
#     units the measure is computed from the first n units of each half and correlated
#     across defences (Pearson, >= DETERRENCE_MIN_TEAMS_PER_POINT teams per point);
#     Spearman-Brown 2r/(1+r) is the reliability of a 2n sample. The minimum for a tier is
#     2n at the first grid point where Spearman-Brown reaches the bar. A team's figure is
#     "ranked" when the measure's full-season split-half agreement is >= 0.7 AND its sample
#     reaches the 0.7 minimum, "early_read" when agreement is >= 0.5 AND its sample reaches the
#     0.5 minimum, "hidden" (value withheld) otherwise. Percentile, z-score and rank are given
#     for ranked figures only, among ranked teams.
#
#   Coarser groupings (front-office#358, NF-1b): each family is also grouped by pass direction
#     alone, pass depth alone, run direction alone and inside against outside runs
#     (DETERRENCE_VIEWS in config.R), each through the same comparison, intervals and
#     reliability check. Contest is also pooled across the grid's cells and across the lanes
#     (each play still compared with its own offence in its own cell). The published file
#     reports tier counts per grouping, the games each minimum takes, the default grouping per
#     family (finest where most figures are shown) and whether pooling contest helps. The 6-cell
#     grid and 7 lanes stay as the detail view.
#
#   Season: CURRENT_SEASON only (exact single-season cache CACHE_DNA_PBP, refreshed by
#     Stage 14.1). No earlier season enters any displayed number or the reliability curves.
#
# Pipeline wiring: Stage 14.4e of run_full_pipeline.R via run_build_defence_deterrence().
# Output: WEB_JSON_DEFENCE_DETERRENCE (web/public/data/defence/defence_deterrence.json).
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})
# Atomic writes (NFL_analytics#416): from config.R; loaded here when config.R was skipped.
if (!exists("write_lines_atomic", mode = "function")) {
  for (.aw in file.path(c(if (exists("PROJECT_DIR")) PROJECT_DIR, ".", ".."), "R", "atomic_write.R")) {
    if (file.exists(.aw)) { source(.aw, local = TRUE); break }
  }
  rm(.aw)
}

# ------------------------------------------------------------------------------
# 1. Classification (pure)
# ------------------------------------------------------------------------------
deter_classify_pass_cell <- function(pass_location, pass_length) {
  loc <- tolower(trimws(as.character(pass_location)))
  len <- tolower(trimws(as.character(pass_length)))
  ok <- !is.na(loc) & !is.na(len) & loc %in% DETERRENCE_PASS_DIRECTIONS & len %in% DETERRENCE_PASS_DEPTHS
  out <- rep(NA_character_, length(loc))
  out[ok] <- paste(len[ok], loc[ok], sep = "_")
  out
}

deter_classify_run_lane <- function(run_location, run_gap) {
  loc <- tolower(trimws(as.character(run_location)))
  gap <- tolower(trimws(as.character(run_gap)))
  out <- rep(NA_character_, length(loc))
  mid <- !is.na(loc) & loc == "middle"
  out[mid] <- "middle"
  side <- !is.na(loc) & !is.na(gap) & loc %in% c("left", "right") & gap %in% c("end", "tackle", "guard")
  out[side] <- paste(loc[side], gap[side], sep = "_")
  out
}

deter_classify_run_io <- function(run_location, run_gap) {
  loc <- tolower(trimws(as.character(run_location)))
  gap <- tolower(trimws(as.character(run_gap)))
  out <- rep(NA_character_, length(loc))
  out[!is.na(loc) & loc == "middle"] <- "inside"
  side <- !is.na(loc) & !is.na(gap) & loc %in% c("left", "right")
  out[side & gap %in% DETERRENCE_RUN_INSIDE_GAPS] <- "inside"
  out[side & gap %in% DETERRENCE_RUN_OUTSIDE_GAPS] <- "outside"
  out
}

deter_classify_one <- function(x, allowed) {
  v <- tolower(trimws(as.character(x)))
  ifelse(!is.na(v) & v %in% allowed, v, NA_character_)
}

# ------------------------------------------------------------------------------
# 2. Play preparation (pure): one row per play with a category in at least one grouping
# ------------------------------------------------------------------------------
# Each grouping of DETERRENCE_VIEWS has its own column (NA when the play has no category in it):
# pass_grid needs both pass_location and pass_length; pass_direction / pass_depth need only
# their own field; likewise for runs. `cat` keeps the finest category (cell or lane).
deter_prepare_plays <- function(pbp, season, teams = names(NFL_TEAMS)) {
  need <- c("season", "game_id", "week", "play_id", "posteam", "defteam", "play_type",
            "pass_location", "pass_length", "air_yards", "run_location", "run_gap",
            "qb_scramble", "two_point_attempt", "success", "epa")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop(sprintf("play-by-play is missing required fields: %s", paste(miss, collapse = ", ")))
  p <- as.data.frame(pbp[pbp$season == season, need, drop = FALSE])
  two_pt <- !is.na(p$two_point_attempt) & p$two_point_attempt == 1
  p <- p[!two_pt & !is.na(p$posteam) & !is.na(p$defteam) & p$play_type %in% c("pass", "run"), , drop = FALSE]
  scr <- !is.na(p$qb_scramble) & p$qb_scramble == 1
  is_pass <- p$play_type == "pass"
  is_run <- p$play_type == "run" & !scr
  p$pass_grid <- ifelse(is_pass, deter_classify_pass_cell(p$pass_location, p$pass_length), NA_character_)
  p$pass_direction <- ifelse(is_pass, deter_classify_one(p$pass_location, DETERRENCE_PASS_DIRECTION_CATS), NA_character_)
  p$pass_depth <- ifelse(is_pass, deter_classify_one(p$pass_length, DETERRENCE_PASS_DEPTH_CATS), NA_character_)
  p$run_lanes <- ifelse(is_run, deter_classify_run_lane(p$run_location, p$run_gap), NA_character_)
  p$run_direction <- ifelse(is_run, deter_classify_one(p$run_location, DETERRENCE_RUN_DIRECTION_CATS), NA_character_)
  p$run_inside_outside <- ifelse(is_run, deter_classify_run_io(p$run_location, p$run_gap), NA_character_)
  any_pass <- !is.na(p$pass_grid) | !is.na(p$pass_direction) | !is.na(p$pass_depth)
  any_run <- !is.na(p$run_lanes) | !is.na(p$run_direction) | !is.na(p$run_inside_outside)
  p$family <- ifelse(any_pass, "pass", ifelse(any_run, "run", NA_character_))
  p$cat <- ifelse(!is.na(p$pass_grid), p$pass_grid, p$run_lanes)
  p <- p[!is.na(p$family), , drop = FALSE]
  dropped_missing <- sum(is.na(p$success) | is.na(p$epa))
  p <- p[!is.na(p$success) & !is.na(p$epa), , drop = FALSE]
  bad <- setdiff(unique(c(p$posteam, p$defteam)), teams)
  if (length(bad)) stop(sprintf("unknown team codes in play-by-play: %s", paste(bad, collapse = ", ")))
  p <- p[order(p$week, p$game_id, p$play_id), , drop = FALSE]
  attr(p, "dropped_missing_success_or_epa") <- dropped_missing
  p
}

# Plays of one grouping, with `cat` set to that grouping's category.
deter_view_plays <- function(plays, view_id) {
  v <- plays[!is.na(plays[[view_id]]), , drop = FALSE]
  v$cat <- v[[view_id]]
  v
}

# ------------------------------------------------------------------------------
# 3. Core comparison (pure)
# ------------------------------------------------------------------------------
# Totals per (offence, defence, category): arrays [T, T, K] of plays, success sum, EPA sum.
deter_totals <- function(plays, cats, teams = names(NFL_TEAMS)) {
  T <- length(teams); K <- length(cats)
  o <- match(plays$posteam, teams); d <- match(plays$defteam, teams); k <- match(plays$cat, cats)
  if (anyNA(k)) stop("deter_totals: play with a category outside cats")
  key <- o + T * (d - 1L) + T * T * (k - 1L)
  arr <- function(v) { out <- numeric(T * T * K); s <- rowsum(v, key); out[as.integer(rownames(s))] <- s[, 1]; array(out, c(T, T, K)) }
  list(teams = teams, cats = cats, A = arr(rep(1, nrow(plays))), S = arr(as.numeric(plays$success)),
       E = arr(as.numeric(plays$epa)))
}

# Each opponent's figures against every defence except `d_idx` ([T, K] matrices).
deter_baseline_excluding <- function(tot, d_idx) {
  Aex <- apply(tot$A, c(1, 3), sum) - tot$A[, d_idx, ]
  Sex <- apply(tot$S, c(1, 3), sum) - tot$S[, d_idx, ]
  Eex <- apply(tot$E, c(1, 3), sum) - tot$E[, d_idx, ]
  Aex <- matrix(Aex, nrow = length(tot$teams)); Sex <- matrix(Sex, nrow = length(tot$teams)); Eex <- matrix(Eex, nrow = length(tot$teams))
  lg_n <- colSums(Aex)
  lg_share <- lg_n / sum(lg_n)
  lg_sr <- colSums(Sex) / pmax(lg_n, 1); lg_epa <- colSums(Eex) / pmax(lg_n, 1)
  n_ex <- rowSums(Aex)
  share <- Aex / ifelse(n_ex > 0, n_ex, NA_real_)
  for (j in seq_along(lg_share)) share[is.na(share[, j]), j] <- lg_share[j]
  sr <- Sex / ifelse(Aex > 0, Aex, NA_real_); epa <- Eex / ifelse(Aex > 0, Aex, NA_real_)
  for (j in seq_along(lg_sr)) { sr[is.na(sr[, j]), j] <- lg_sr[j]; epa[is.na(epa[, j]), j] <- lg_epa[j] }
  list(share = share, sr = sr, epa = epa)
}

# Measures for one defence from a sample of its plays (rows of plays with defteam == d),
# optionally weighted (bootstrap multiplicity). Returns one row per category.
deter_measures <- function(samp, base, teams, cats, w = NULL) {
  T <- length(teams); K <- length(cats)
  if (is.null(w)) w <- rep(1, nrow(samp))
  o <- match(samp$posteam, teams); k <- match(samp$cat, cats)
  key <- o + T * (k - 1L)
  a <- s <- e <- numeric(T * K)
  if (nrow(samp)) {
    rs <- rowsum(cbind(w, w * samp$success, w * samp$epa), key)
    idx <- as.integer(rownames(rs)); a[idx] <- rs[, 1]; s[idx] <- rs[, 2]; e[idx] <- rs[, 3]
  }
  a <- matrix(a, T, K); s <- matrix(s, T, K); e <- matrix(e, T, K)
  n_o <- rowSums(a); N <- sum(n_o); ak <- colSums(a)
  share_obs <- if (N > 0) ak / N else rep(NA_real_, K)
  share_exp <- if (N > 0) colSums(n_o * base$share) / N else rep(NA_real_, K)
  dk <- ifelse(ak > 0, ak, NA_real_)
  data.frame(cat = cats, plays = ak, total = N,
             share_obs = share_obs, share_exp = share_exp,
             sr_obs = colSums(s) / dk, sr_exp = colSums(a * base$sr) / dk,
             epa_obs = colSums(e) / dk, epa_exp = colSums(a * base$epa) / dk,
             stringsAsFactors = FALSE)
}

# Shift for each published statistic, in display units.
deter_shift <- function(m, stat) {
  switch(stat,
         deterrence   = 100 * (m$share_obs - m$share_exp),
         success_rate = 100 * (m$sr_obs - m$sr_exp),
         epa_per_play = m$epa_obs - m$epa_exp)
}
DETER_STATS <- c("deterrence", "success_rate", "epa_per_play")
DETER_CONTEST_STATS <- c("success_rate", "epa_per_play")

# Contest pooled across every cell (front-office#358): one success-rate and one EPA shift per
# defence, from all its opponent plays. Each play is still compared with its own offence in its
# own cell, so the pooled figure is the play-weighted mean of the cell shifts (the cell mix is
# held as it was against this defence). Deterrence has no pooled form (shares sum to 100).
DETER_POOLED_CAT <- "all"
deter_pooled <- function(m) {
  a <- m$plays; N <- sum(a)
  wm <- function(v) if (N > 0) sum(a[a > 0] * v[a > 0]) / N else NA_real_
  data.frame(cat = DETER_POOLED_CAT, plays = N, total = N, share_obs = 1, share_exp = 1,
             sr_obs = wm(m$sr_obs), sr_exp = wm(m$sr_exp), epa_obs = wm(m$epa_obs), epa_exp = wm(m$epa_exp),
             stringsAsFactors = FALSE)
}

# ------------------------------------------------------------------------------
# 4. Reliability (study method)
# ------------------------------------------------------------------------------
deter_sb <- function(r) 2 * r / (1 + r)
deter_first_cross <- function(grid, v, bar) { i <- which(!is.na(v) & v >= bar); if (length(i)) grid[i[1]] else Inf }

# Odd/even halves of one defence's games (week order).
deter_halves <- function(dp) {
  g <- unique(dp[order(dp$week, dp$game_id), c("week", "game_id")])$game_id
  list(A = dp[dp$game_id %in% g[seq(1, length(g), 2)], , drop = FALSE],
       B = dp[dp$game_id %in% g[seq(2, length(g), 2)], , drop = FALSE])
}

# Split-half curve of one statistic for one category across defences.
#   unit = "family": first n plays of the half (any category); unit = "cell": first n plays in the category.
deter_reliability_curve <- function(fam, tot, bases, cat, stat, unit, grid, min_teams, n_boot, seed) {
  teams <- tot$teams; cats <- tot$cats
  halves <- lapply(teams, function(t) deter_halves(fam[fam$defteam == t, , drop = FALSE]))
  pooled <- identical(cat, DETER_POOLED_CAT)
  value_at <- function(h, ti, n) {
    if (unit == "cell") h <- h[h$cat == cat, , drop = FALSE]
    if (!is.finite(n)) n <- nrow(h)
    if (nrow(h) < n || n == 0) return(NA_real_)
    m <- deter_measures(h[seq_len(n), , drop = FALSE], bases[[ti]], teams, cats)
    if (pooled) deter_shift(deter_pooled(m), stat) else deter_shift(m[m$cat == cat, ], stat)
  }
  set.seed(seed)
  draws <- replicate(n_boot, sample.int(length(teams), replace = TRUE))
  one_point <- function(n) {
    va <- vb <- rep(NA_real_, length(teams))
    for (ti in seq_along(teams)) { va[ti] <- value_at(halves[[ti]]$A, ti, n); vb[ti] <- value_at(halves[[ti]]$B, ti, n) }
    ok <- is.finite(va) & is.finite(vb)
    r <- if (sum(ok) >= min_teams && sd(va[ok]) > 0 && sd(vb[ok]) > 0) cor(va[ok], vb[ok]) else NA_real_
    rb <- if (is.na(r)) rep(NA_real_, n_boot) else apply(draws, 2, function(ix) {
      ix <- ix[ok[ix]]; if (length(ix) < 3) return(NA_real_)
      x <- va[ix]; y <- vb[ix]; if (sd(x) == 0 || sd(y) == 0) NA_real_ else cor(x, y)
    })
    list(teams = sum(ok), r = r, boot = rb)
  }
  pts <- lapply(grid, one_point)
  full <- one_point(Inf)
  boot_sb <- sapply(pts, function(p) deter_sb(p$boot))   # n_boot x grid
  if (is.null(dim(boot_sb))) boot_sb <- matrix(boot_sb, ncol = length(grid))
  q <- function(v) { v <- v[is.finite(v)]; if (length(v) < 10) c(NA_real_, NA_real_) else unname(quantile(v, c(0.025, 0.975))) }
  curve <- lapply(seq_along(grid), function(i) {
    ci <- q(deter_sb(pts[[i]]$boot))
    list(n_per_half = grid[i], sample = 2 * grid[i], teams = pts[[i]]$teams,
         r = pts[[i]]$r, r_sb = deter_sb(pts[[i]]$r), r_sb_lo = ci[1], r_sb_hi = ci[2])
  })
  r_sb <- vapply(curve, function(p) p$r_sb, numeric(1))
  crossing <- function(bar) {
    pt <- deter_first_cross(grid, r_sb, bar)
    bc <- apply(boot_sb, 1, function(v) deter_first_cross(grid, v, bar))
    qs <- unname(quantile(bc, c(0.025, 0.975), type = 1))
    list(bar = bar, min_sample = if (is.finite(pt)) 2 * pt else NULL,
         lo = if (is.finite(qs[1])) 2 * qs[1] else NULL, hi = if (is.finite(qs[2])) 2 * qs[2] else NULL,
         share_of_resamples_not_reached = mean(!is.finite(bc)))
  }
  full_ci <- q(deter_sb(full$boot))
  list(curve = curve,
       full_season = list(teams = full$teams, r = full$r, r_sb = deter_sb(full$r), r_sb_lo = full_ci[1], r_sb_hi = full_ci[2]),
       early = crossing(DETERRENCE_EARLY_AT), ranked = crossing(DETERRENCE_RANK_AT))
}

# Tier of one team's figure. Both conditions of the owner rule must hold: the measure's
# split-half agreement on this season's full sample (Spearman-Brown of the two halves) reaches
# the bar, AND the team's own sample reaches the minimum the curve gives for that bar. With 32
# defences a curve can touch a bar at a small n by chance; the full-sample check stops that
# from promoting a measure whose halves do not agree.
deter_tier <- function(units, min_early, min_ranked, full_r_sb) {
  ok_full <- function(bar) !is.null(full_r_sb) && is.finite(full_r_sb) && full_r_sb >= bar
  if (ok_full(DETERRENCE_RANK_AT) && !is.null(min_ranked) && units >= min_ranked) return("ranked")
  if (ok_full(DETERRENCE_EARLY_AT) && !is.null(min_early) && units >= min_early) return("early_read")
  "hidden"
}

# ------------------------------------------------------------------------------
# 5. Build one grouping (a view of DETERRENCE_VIEWS)
# ------------------------------------------------------------------------------
# prefix: measure ids are "<prefix>.<category>.<stat>"; the 6-cell grid and 7 lanes keep the
# family as prefix ("pass.short_left.deterrence"), coarser views use their view id.
# pooled = TRUE also builds contest pooled across all the view's categories (category "all").
deter_build_view <- function(plays, view_id, family, cats, n_boot, seed, grid_family, grid_cell, min_teams,
                             prefix = view_id, pooled = FALSE) {
  fam <- deter_view_plays(plays, view_id)
  teams <- names(NFL_TEAMS)
  tot <- deter_totals(fam, cats, teams)
  bases <- lapply(seq_along(teams), function(i) deter_baseline_excluding(tot, i))

  # Point estimates and game-block bootstrap intervals.
  set.seed(seed)
  per_team <- lapply(seq_along(teams), function(ti) {
    dp <- fam[fam$defteam == teams[ti], , drop = FALSE]
    m <- deter_measures(dp, bases[[ti]], teams, cats)
    games <- unique(dp$game_id)
    gi <- match(dp$game_id, games)
    boots <- lapply(DETER_STATS, function(s) matrix(NA_real_, n_boot, length(cats)))
    names(boots) <- DETER_STATS
    bootsp <- lapply(DETER_CONTEST_STATS, function(s) matrix(NA_real_, n_boot, 1L))
    names(bootsp) <- DETER_CONTEST_STATS
    for (b in seq_len(n_boot)) {
      mult <- tabulate(sample.int(length(games), replace = TRUE), length(games))
      mb <- deter_measures(dp, bases[[ti]], teams, cats, w = mult[gi])
      for (s in DETER_STATS) boots[[s]][b, ] <- deter_shift(mb, s)
      if (pooled) { mpb <- deter_pooled(mb); for (s in DETER_CONTEST_STATS) bootsp[[s]][b, 1] <- deter_shift(mpb, s) }
    }
    air <- tapply(as.numeric(dp$air_yards), dp$cat, function(v) mean(v, na.rm = TRUE))
    list(team = teams[ti], games = length(games), m = m, boots = boots, air = air,
         mp = if (pooled) deter_pooled(m) else NULL, bootsp = if (pooled) bootsp else NULL)
  })

  unit_label <- function(unit, cat) {
    what <- if (family == "pass") "passes" else "runs"
    if (unit == "family") sprintf("opponent %s plays (all %s in this grouping)", family, what)
    else sprintf("opponent plays in this %s", if (family == "pass") "pass group" else "run group")
  }
  # Reliability curves per category x statistic.
  rel <- list()
  add_rel <- function(cat, s, unit) {
    grid <- if (unit == "family") grid_family else grid_cell
    mid <- paste(prefix, cat, s, sep = ".")
    rel[[mid]] <<- c(
      list(measure_id = mid, view = view_id, family = family, category = cat, stat = s, unit = unit_label(unit, cat)),
      deter_reliability_curve(fam, tot, bases, cat, s, unit, grid, min_teams, n_boot, seed))
  }
  for (cat in cats) for (s in DETER_STATS) add_rel(cat, s, if (s == "deterrence") "family" else "cell")
  if (pooled) for (s in DETER_CONTEST_STATS) add_rel(DETER_POOLED_CAT, s, "family")
  list(view = view_id, family = family, prefix = prefix, cats = cats, pooled = pooled,
       fam = fam, tot = tot, per_team = per_team, rel = rel)
}

# Back-compatible wrapper: the 6-cell grid ("pass") or the 7 lanes ("run").
deter_build_family <- function(plays, family, cats, n_boot, seed, grid_family, grid_cell, min_teams) {
  deter_build_view(plays, if (family == "pass") "pass_grid" else "run_lanes", family, cats, n_boot, seed,
                   grid_family, grid_cell, min_teams, prefix = family)
}

deter_round <- function(x, d) if (is.null(x) || length(x) == 0 || !is.finite(x)) NULL else round(x, d)

# Assemble the published figures for one grouping into per-team lists:
# fig[[team]][[category]][[stat]]. With pooled = TRUE, the single pooled contest category.
deter_publish_family <- function(b, cats = b$cats, prefix = b$prefix, pooled = FALSE) {
  digits <- c(deterrence = 1, success_rate = 1, epa_per_play = 3)
  stats <- if (pooled) DETER_CONTEST_STATS else DETER_STATS
  if (pooled) cats <- DETER_POOLED_CAT
  get_m <- function(p) if (pooled) p$mp else p$m
  get_boot <- function(p, s, ci) if (pooled) p$bootsp[[s]][, 1] else p$boots[[s]][, ci]
  teams <- vapply(b$per_team, function(p) p$team, character(1))
  # Tiers and values, then percentile / z / rank among ranked teams per measure.
  fig <- list()
  for (ci in seq_along(cats)) for (s in stats) {
    mid <- paste(prefix, cats[ci], s, sep = ".")
    rl <- b$rel[[mid]]
    vals <- vapply(b$per_team, function(p) deter_shift(get_m(p)[ci, ], s), numeric(1))
    units <- vapply(b$per_team, function(p) if (s == "deterrence" || pooled) get_m(p)$total[ci] else get_m(p)$plays[ci], numeric(1))
    tiers <- vapply(units, deter_tier, character(1), min_early = rl$early$min_sample, min_ranked = rl$ranked$min_sample,
                    full_r_sb = rl$full_season$r_sb)
    tiers[!is.finite(vals)] <- "hidden"
    rk <- tiers == "ranked"
    pct <- z <- rank <- rep(NA_real_, length(teams))
    if (sum(rk) >= 2) {
      v <- vals[rk]
      pct[rk] <- round(100 * (rank(v, ties.method = "average") - 1) / (length(v) - 1))
      z[rk] <- if (sd(v) > 0) (v - mean(v)) / sd(v) else 0
      rank[rk] <- rank(-v, ties.method = "min")
    }
    for (ti in seq_along(teams)) {
      p <- b$per_team[[ti]]; m <- get_m(p)
      ci95 <- unname(quantile(get_boot(p, s, ci), c(0.025, 0.975), na.rm = TRUE))
      obs <- switch(s, deterrence = 100 * m$share_obs[ci], success_rate = 100 * m$sr_obs[ci], epa_per_play = m$epa_obs[ci])
      expd <- switch(s, deterrence = 100 * m$share_exp[ci], success_rate = 100 * m$sr_exp[ci], epa_per_play = m$epa_exp[ci])
      shown <- tiers[ti] != "hidden"
      d <- digits[[s]]
      fig[[teams[ti]]][[cats[ci]]][[s]] <- list(
        tier = tiers[ti], sample = units[ti],
        value = if (shown) deter_round(vals[ti], d) else NULL,
        observed = if (shown) deter_round(obs, d) else NULL,
        expected = if (shown) deter_round(expd, d) else NULL,
        lo = if (shown) deter_round(ci95[1], d) else NULL,
        hi = if (shown) deter_round(ci95[2], d) else NULL,
        percentile = if (rk[ti]) deter_round(pct[ti], 0) else NULL,
        z = if (rk[ti]) deter_round(z[ti], 2) else NULL,
        rank = if (rk[ti]) as.integer(rank[ti]) else NULL,
        ranked_teams = if (rk[ti]) sum(rk) else NULL)
    }
  }
  fig
}

deter_reliability_json <- function(rel) {
  lapply(unname(rel), function(r) {
    list(measure_id = r$measure_id, view = r$view, family = r$family, category = r$category, stat = r$stat, unit = r$unit,
         full_season = lapply(r$full_season, function(x) if (is.numeric(x) && length(x) == 1 && !is.finite(x)) NULL else if (is.numeric(x)) round(x, 3) else x),
         min_sample_early_read = r$early$min_sample, min_sample_early_read_interval = c(r$early$lo, r$early$hi),
         early_read_not_reached_share = round(r$early$share_of_resamples_not_reached, 3),
         min_sample_ranked = r$ranked$min_sample, min_sample_ranked_interval = c(r$ranked$lo, r$ranked$hi),
         ranked_not_reached_share = round(r$ranked$share_of_resamples_not_reached, 3),
         curve = lapply(r$curve, function(p) list(n_per_half = p$n_per_half, sample = p$sample, teams = p$teams,
                                                  r = deter_round(p$r, 3), r_sb = deter_round(p$r_sb, 3),
                                                  r_sb_lo = deter_round(p$r_sb_lo, 3), r_sb_hi = deter_round(p$r_sb_hi, 3))))
  })
}

# ------------------------------------------------------------------------------
# 6. Qualification summary and page default (front-office#358)
# ------------------------------------------------------------------------------
# Games a sample minimum takes: the minimum divided by the median plays per game across
# defences for that unit (all plays in the grouping for deterrence and pooled contest, plays in
# the category for contest), rounded up. NULL when the curve never reaches the bar.
deter_games_for <- function(min_sample, per_game) {
  if (is.null(min_sample) || !is.finite(per_game) || per_game <= 0) NULL else as.integer(ceiling(min_sample / per_game))
}

# One row per measure of a built view: tier counts across the 32 defences, full-season
# agreement, minimum samples and the games they take.
deter_measure_summary <- function(b, fig, pooled = FALSE) {
  cats <- if (pooled) DETER_POOLED_CAT else b$cats
  stats <- if (pooled) DETER_CONTEST_STATS else DETER_STATS
  out <- list()
  for (ci in seq_along(cats)) for (s in stats) {
    mid <- paste(b$prefix, cats[ci], s, sep = ".")
    r <- b$rel[[mid]]
    tiers <- vapply(fig, function(tm) tm[[cats[ci]]][[s]]$tier, character(1))
    per_game <- stats::median(vapply(b$per_team, function(p) {
      m <- if (pooled) p$mp else p$m
      (if (s == "deterrence" || pooled) m$total[ci] else m$plays[ci]) / max(p$games, 1)
    }, numeric(1)))
    out[[length(out) + 1]] <- list(
      measure_id = mid, view = b$view, family = b$family, category = cats[ci], stat = s,
      ranked = sum(tiers == "ranked"), early_read = sum(tiers == "early_read"), hidden = sum(tiers == "hidden"),
      full_season_r_sb = deter_round(r$full_season$r_sb, 3),
      median_sample_per_game = round(per_game, 2),
      min_sample_early_read = r$early$min_sample, games_early_read = deter_games_for(r$early$min_sample, per_game),
      min_sample_ranked = r$ranked$min_sample, games_ranked = deter_games_for(r$ranked$min_sample, per_game))
  }
  out
}

# Tier counts over a whole view (all teams x categories x statistics).
deter_view_summary <- function(view_id, spec, measures) {
  mine <- Filter(function(m) identical(m$view, view_id) && !identical(m$category, DETER_POOLED_CAT), measures)
  sm <- function(k) sum(vapply(mine, function(m) m[[k]], numeric(1)))
  det <- Filter(function(m) m$stat == "deterrence", mine)
  figures <- sm("ranked") + sm("early_read") + sm("hidden")
  det_n <- sum(vapply(det, function(m) m$ranked + m$early_read + m$hidden, numeric(1)))
  det_shown <- sum(vapply(det, function(m) m$ranked + m$early_read, numeric(1)))
  list(id = view_id, family = spec$family, label = spec$label, detail = isTRUE(spec$detail), categories = spec$cats,
       figures = figures, ranked = sm("ranked"), early_read = sm("early_read"), hidden = sm("hidden"),
       shown_share = round((sm("ranked") + sm("early_read")) / max(figures, 1), 3),
       deterrence_shown_share = round(det_shown / max(det_n, 1), 3))
}

# Default view per family: the finest grouping (most categories; config order breaks ties)
# where most figures are shown (shown_share > 0.5). If none qualifies, the grouping with the
# largest shown share (ties: more ranked figures, then finer), flagged majority_shown = FALSE.
deter_pick_default <- function(view_rows, family) {
  rows <- Filter(function(v) v$family == family, view_rows)
  ord <- order(-vapply(rows, function(v) length(v$categories), numeric(1)), seq_along(rows))
  rows <- rows[ord]
  hit <- Filter(function(v) v$shown_share > 0.5, rows)
  if (length(hit)) return(list(view = hit[[1]]$id, majority_shown = TRUE, shown_share = hit[[1]]$shown_share))
  ord2 <- order(-vapply(rows, function(v) v$shown_share, numeric(1)), -vapply(rows, function(v) v$ranked, numeric(1)), seq_along(rows))
  best <- rows[[ord2[1]]]
  list(view = best$id, majority_shown = FALSE, shown_share = best$shown_share)
}

# Does pooling contest across cells help? Compare, per family and contest statistic, the pooled
# figure's agreement and tier counts with the best single cell of the detail view.
deter_pooling_summary <- function(measures) {
  out <- list()
  for (fam in c("pass", "run")) for (s in DETER_CONTEST_STATS) {
    pooled <- Filter(function(m) m$family == fam && m$stat == s && identical(m$category, DETER_POOLED_CAT), measures)
    cells <- Filter(function(m) m$family == fam && m$stat == s && m$view %in% c("pass_grid", "run_lanes") &&
                      !identical(m$category, DETER_POOLED_CAT), measures)
    if (!length(pooled)) next
    p <- pooled[[1]]
    rsb <- vapply(cells, function(m) if (is.null(m$full_season_r_sb)) NA_real_ else m$full_season_r_sb, numeric(1))
    out[[length(out) + 1]] <- list(
      family = fam, stat = s, pooled_measure_id = p$measure_id, pooled_full_season_r_sb = p$full_season_r_sb,
      pooled_ranked = p$ranked, pooled_early_read = p$early_read, pooled_hidden = p$hidden,
      pooled_games_early_read = p$games_early_read, pooled_games_ranked = p$games_ranked,
      cells_median_full_season_r_sb = deter_round(stats::median(rsb, na.rm = TRUE), 3),
      cells_best_full_season_r_sb = deter_round(suppressWarnings(max(rsb, na.rm = TRUE)), 3),
      cells_shown_figures = sum(vapply(cells, function(m) m$ranked + m$early_read, numeric(1))),
      cells_figures = sum(vapply(cells, function(m) m$ranked + m$early_read + m$hidden, numeric(1))),
      helps = (p$ranked + p$early_read) > 0 &&
        isTRUE(!is.null(p$full_season_r_sb) && p$full_season_r_sb > suppressWarnings(max(rsb, na.rm = TRUE))))
  }
  out
}

# ------------------------------------------------------------------------------
# 7. Stage entry point
# ------------------------------------------------------------------------------
run_build_defence_deterrence <- function(pbp = NULL, out_path = NULL, n_boot = NULL) {
  if (!exists("NFL_TEAMS") || !exists("DETERRENCE_VIEWS")) source("config.R")
  out_path <- if (is.null(out_path)) WEB_JSON_DEFENCE_DETERRENCE else out_path
  n_boot <- if (is.null(n_boot)) DETERRENCE_N_BOOT else n_boot
  season <- as.integer(CURRENT_SEASON)
  if (is.null(pbp)) {
    if (!file.exists(CACHE_DNA_PBP)) stop(sprintf("Current-season play-by-play cache missing: %s (Stage 14.1 refreshes it).", CACHE_DNA_PBP))
    pbp <- readRDS(CACHE_DNA_PBP)
  }
  cat(sprintf(">>> [DEFENSE DETERRENCE] season %d, %d bootstrap resamples\n", season, n_boot))
  plays <- deter_prepare_plays(pbp, season)
  if (!nrow(plays)) stop(sprintf("No classified plays for season %d.", season))
  teams <- names(NFL_TEAMS)
  missing_def <- setdiff(teams, unique(plays$defteam))
  if (length(missing_def)) stop(sprintf("No plays for defenses: %s", paste(missing_def, collapse = ", ")))

  # Every grouping: the detail views keep the family as measure prefix and also carry contest
  # pooled across their cells / lanes.
  built <- list(); figs <- list(); pooled_figs <- list()
  # Seeds: the grid and lanes keep their #339 seeds (DETERRENCE_SEED, + 1); coarser views follow.
  seed_order <- c("pass_grid", "run_lanes", setdiff(names(DETERRENCE_VIEWS), c("pass_grid", "run_lanes")))
  for (vid in names(DETERRENCE_VIEWS)) {
    spec <- DETERRENCE_VIEWS[[vid]]; vi <- match(vid, seed_order)
    detail <- isTRUE(spec$detail)
    built[[vid]] <- deter_build_view(plays, vid, spec$family, spec$cats, n_boot, DETERRENCE_SEED + vi - 1L,
                                     DETERRENCE_GRID_FAMILY_PLAYS, DETERRENCE_GRID_CELL_PLAYS, DETERRENCE_MIN_TEAMS_PER_POINT,
                                     prefix = if (detail) spec$family else vid, pooled = detail)
    figs[[vid]] <- deter_publish_family(built[[vid]])
    if (detail) pooled_figs[[spec$family]] <- deter_publish_family(built[[vid]], pooled = TRUE)
    cat(sprintf(">>> [DEFENSE DETERRENCE] built %s\n", vid))
  }
  pass <- built$pass_grid; run <- built$run_lanes
  pf <- figs$pass_grid; rf <- figs$run_lanes

  league_rows <- function(fam, cats) {
    lapply(cats, function(k) {
      x <- fam[fam$cat == k, ]
      list(id = k, plays = nrow(x), share = round(100 * nrow(x) / nrow(fam), 1),
           success_rate = round(100 * mean(x$success), 1), epa_per_play = round(mean(x$epa), 3),
           mean_air_yards = if (all(is.na(x$air_yards))) NULL else round(mean(as.numeric(x$air_yards), na.rm = TRUE), 1))
    })
  }
  coarse_ids <- names(DETERRENCE_VIEWS)[!vapply(DETERRENCE_VIEWS, function(v) isTRUE(v$detail), logical(1))]
  team_rows <- lapply(seq_along(teams), function(ti) {
    t <- teams[ti]; pp <- pass$per_team[[ti]]; rp <- run$per_team[[ti]]
    views <- lapply(coarse_ids, function(vid) {
      b <- built[[vid]]; bp <- b$per_team[[ti]]
      lapply(seq_along(b$cats), function(ci) c(list(id = b$cats[ci], plays = bp$m$plays[ci]), figs[[vid]][[t]][[b$cats[ci]]]))
    })
    names(views) <- coarse_ids
    list(
      team = t, team_name = unname(NFL_TEAMS[[t]]), games = pp$games,
      pass_plays = pp$m$total[1], run_plays = rp$m$total[1],
      pass_grid = lapply(seq_along(DETERRENCE_PASS_CELLS), function(ci) {
        k <- DETERRENCE_PASS_CELLS[ci]; parts <- strsplit(k, "_")[[1]]
        c(list(id = k, depth = parts[1], direction = parts[2], plays = pp$m$plays[ci],
               mean_air_yards = deter_round(unname(pp$air[k]), 1)), pf[[t]][[k]])
      }),
      run_lanes = lapply(seq_along(DETERRENCE_RUN_LANES), function(ci) {
        k <- DETERRENCE_RUN_LANES[ci]
        c(list(id = k, plays = rp$m$plays[ci]), rf[[t]][[k]])
      }),
      views = views,
      pooled_contest = list(
        pass = c(list(plays = pp$mp$plays), pooled_figs$pass[[t]][[DETER_POOLED_CAT]]),
        run = c(list(plays = rp$mp$plays), pooled_figs$run[[t]][[DETER_POOLED_CAT]])))
  })
  rel_all <- unlist(lapply(built, function(b) deter_reliability_json(b$rel)), recursive = FALSE)
  names(rel_all) <- NULL
  measure_rows <- unlist(lapply(names(built), function(vid) {
    b <- built[[vid]]
    c(deter_measure_summary(b, figs[[vid]]),
      if (b$pooled) deter_measure_summary(b, pooled_figs[[b$family]], pooled = TRUE) else list())
  }), recursive = FALSE)
  # Back-compatible per-measure counts (every measure, every grouping).
  qualifies <- lapply(measure_rows, function(m) list(measure_id = m$measure_id, ranked = m$ranked, early_read = m$early_read, hidden = m$hidden))
  view_rows <- lapply(names(DETERRENCE_VIEWS), function(vid) deter_view_summary(vid, DETERRENCE_VIEWS[[vid]], measure_rows))
  default_view <- list(pass = deter_pick_default(view_rows, "pass"), run = deter_pick_default(view_rows, "run"),
                       rule = "finest grouping (most categories) where more than half of its figures (all defenses, categories and statistics) are shown as ranked or early read; otherwise the grouping with the largest shown share (ties: more ranked figures, then finer)")
  pooling <- deter_pooling_summary(measure_rows)

  payload <- list(
    schema_version = "1.1",
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    season = season,
    through_week = max(plays$week),
    source = "nflverse play-by-play (nflreadr::load_pbp), current season only",
    issue = "front-office#339, front-office#358",
    method = list(
      pass_cells = "pass_location (left, middle, right) x pass_length (short, deep); targeted passes with both fields charted",
      run_lanes = "run_location with run_gap (end, tackle, guard each side; middle is one lane); designed runs (no scrambles); two-point tries excluded",
      groupings = list(
        pass_direction = "pass_location alone (left, middle, right); passes with a charted direction",
        pass_depth = "pass_length alone (short, deep); passes with a charted depth",
        run_direction = "run_location alone (left, middle, right); designed runs",
        run_inside_outside = "inside = middle and the guard gaps; outside = the tackle and end gaps; designed runs with a recorded gap or middle"),
      deterrence = "share of this defense's opponent plays in the cell, minus those offenses' share against every other defense, each opponent weighted by its plays against this defense; percentage points",
      contest = "opponents' success rate (points) and EPA per play in the cell against this defense, minus the same offenses' figures in that cell against every other defense, weighted by each opponent's plays in the cell against this defense",
      pooled_contest = "contest over all of a defense's opponent plays in the grid (or lanes): each play still compared with its own offense in its own cell, so the figure is the play-weighted mean of the cell shifts",
      interval = sprintf("game-block bootstrap of the defense's games, %d resamples, percentile 95%%", n_boot),
      reliability = "split-half method of tools/leader_reliability_study.R (NFL_analytics#229, NBA_analytics#253) on the current season: odd/even games, first n units per half, Pearson across defenses, Spearman-Brown to 2n; minimum = first grid point reaching the bar",
      tier_rule = list(ranked_at = DETERRENCE_RANK_AT, early_read_at = DETERRENCE_EARLY_AT,
                       note = "ranked: full-season split-half agreement >= 0.7 and the sample reaches the 0.7 minimum (percentile, z-score, rank given); early_read: agreement >= 0.5 and the sample reaches the 0.5 minimum (shown grayed, unranked); hidden: value withheld"),
      games = "games for a minimum = the minimum sample divided by the median plays per game across defenses for that unit, rounded up",
      percentile = "among ranked defenses for that figure; 100 = largest positive shift",
      dropped_plays_missing_success_or_epa = attr(plays, "dropped_missing_success_or_epa")),
    limits = c(
      "Cells and lanes come from charted direction and depth, not field coordinates.",
      "There is no information on where defenders lined up, so no shift is tied to any defender or alignment.",
      "Shifts describe what opponents did against this defense; they do not show why.",
      "Game situation (score, down, distance) is not adjusted for beyond comparing the same offenses."),
    views = view_rows,
    default_view = default_view,
    pooling = pooling,
    reliability = list(
      settings = list(min_teams_per_point = DETERRENCE_MIN_TEAMS_PER_POINT, n_boot = n_boot, seed = DETERRENCE_SEED,
                      grid_family_plays_per_half = DETERRENCE_GRID_FAMILY_PLAYS, grid_cell_plays_per_half = DETERRENCE_GRID_CELL_PLAYS),
      qualifies = qualifies,
      summary = measure_rows,
      measures = rel_all),
    league = list(pass_cells = league_rows(pass$fam, DETERRENCE_PASS_CELLS), run_lanes = league_rows(run$fam, DETERRENCE_RUN_LANES)),
    teams = team_rows)

  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  # Shared atomic write (R/atomic_write.R, NFL_analytics#416): checked rename, close
  # warnings are errors, and the file must parse as JSON before it replaces the old one.
  write_lines_atomic(toJSON(payload, auto_unbox = TRUE, null = "null", na = "null", digits = NA, pretty = FALSE),
                     out_path, useBytes = TRUE)
  for (v in view_rows) cat(sprintf(">>> [DEFENSE DETERRENCE] %-20s figures %4d  ranked %4d  early %4d  hidden %4d  shown %.3f\n",
                                   v$id, v$figures, v$ranked, v$early_read, v$hidden, v$shown_share))
  cat(sprintf(">>> [DEFENSE DETERRENCE] wrote %s (%d teams); default pass view %s, run view %s\n",
              out_path, length(team_rows), default_view$pass$view, default_view$run$view))
  invisible(payload)
}
