# ==============================================================================
# build_rusher_lanes.R
# Run direction by rusher (front-office#340, NF-2).
#
# For every rusher with a designed carry this season: carries, yards per carry, success rate
# and EPA per carry in each of seven lanes from left end to right end, with the league figure
# for the same lane and the rusher's difference from it.
#
#   Lanes: run_location with run_gap (end, tackle, guard each side; "middle" is one lane), the
#     same seven lanes and the same classifier as the defence view (build_defence_deterrence.R,
#     front-office#339). Designed carries only, as in the leader reliability study: play_type
#     "run" with rush_attempt, no QB scrambles, no kneels, no two-point tries. A carry with no
#     charted lane counts toward the rusher's carries_without_lane only.
#   League figure (per lane): every laned designed carry in the lane by any rusher. A rusher
#     whose carries in a lane match the league's has a difference of 0.
#   Overall: the rusher's laned carries across all seven lanes against the league's.
#
#   Reliability (owner rule 2026-12-09; bars DETERRENCE_RANK_AT / DETERRENCE_EARLY_AT): the
#     split-half method of tools/leader_reliability_study.R (NFL_analytics#229, NBA_analytics#253)
#     as #339 applied it, here across rushers on the current season: each rusher's games in week
#     order, odd games = half A, even = half B; at n carries the figure is computed from the first
#     n carries of each half (in the lane, or across lanes for "overall") and correlated across
#     rushers (Pearson, >= RUSH_LANES_MIN_RUSHERS_PER_POINT rushers per point, the study's
#     MIN_PLAYERS); Spearman-Brown 2r/(1+r) is the reliability of a 2n sample. The minimum for a
#     tier is 2n at the first grid point where Spearman-Brown reaches the bar; its interval is
#     the same rule on rusher-block bootstrap curves. A figure is "ranked" when the rusher's
#     carries reach the 0.7 minimum, "early_read" when they reach the 0.5 minimum, and "hidden"
#     (value withheld, shown greyed with its carries) otherwise, or when the curve never
#     reaches the bar. Percentile, z-score and rank are among ranked rushers only.
#
#   Season: CURRENT_SEASON only (exact single-season cache CACHE_DNA_PBP, refreshed by Stage
#     14.1), regular season. No earlier season enters any number or the reliability curves.
#
# Pipeline wiring: Stage 14.4f of run_full_pipeline.R via run_build_rusher_lanes().
# Output: WEB_RUSHING_DIR/<gsis_id>.json (one per rusher) and WEB_JSON_RUSHING_INDEX.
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
if (!exists("deter_classify_run_lane")) source("build_defence_deterrence.R")

RL_STATS <- c("yards_per_carry", "success_rate", "epa_per_carry")
RL_DIGITS <- c(yards_per_carry = 2, success_rate = 1, epa_per_carry = 3)

# ------------------------------------------------------------------------------
# 1. Carries (pure)
# ------------------------------------------------------------------------------
rl_prepare_carries <- function(pbp, season) {
  need <- c("season", "week", "game_id", "play_id", "posteam", "play_type", "rush_attempt",
            "qb_scramble", "qb_kneel", "two_point_attempt", "rusher_player_id", "rusher_player_name",
            "rushing_yards", "run_location", "run_gap", "success", "epa")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop(sprintf("play-by-play is missing required fields: %s", paste(miss, collapse = ", ")))
  keep <- pbp$season == season
  if ("season_type" %in% names(pbp)) keep <- keep & pbp$season_type %in% "REG"
  p <- as.data.frame(pbp[keep, need, drop = FALSE])
  nz <- function(x) !is.na(x) & x == 1
  p <- p[p$play_type %in% "run" & nz(p$rush_attempt) & !nz(p$qb_scramble) & !nz(p$qb_kneel) &
           !nz(p$two_point_attempt) & !is.na(p$rusher_player_id), , drop = FALSE]
  dropped <- sum(is.na(p$success) | is.na(p$epa) | is.na(p$rushing_yards))
  p <- p[!is.na(p$success) & !is.na(p$epa) & !is.na(p$rushing_yards), , drop = FALSE]
  p$lane <- deter_classify_run_lane(p$run_location, p$run_gap)
  p$yards <- as.numeric(p$rushing_yards)
  p$success <- as.numeric(p$success)
  p$epa <- as.numeric(p$epa)
  p <- p[order(p$week, p$game_id, p$play_id), , drop = FALSE]
  attr(p, "dropped_missing_fields") <- dropped
  p
}

rl_stat_col <- function(stat) switch(stat, yards_per_carry = "yards", success_rate = "success", epa_per_carry = "epa")
rl_value <- function(x, stat) if (!length(x)) NA_real_ else if (stat == "success_rate") 100 * mean(x) else mean(x)

# League figures per lane (and overall) from laned carries.
rl_league <- function(laned, lanes) {
  row <- function(x) list(carries = nrow(x),
                          yards_per_carry = rl_value(x$yards, "yards_per_carry"),
                          success_rate = rl_value(x$success, "success_rate"),
                          epa_per_carry = rl_value(x$epa, "epa_per_carry"))
  out <- lapply(lanes, function(k) c(list(id = k, share = 100 * mean(laned$lane == k)), row(laned[laned$lane == k, , drop = FALSE])))
  names(out) <- lanes
  list(lanes = out, overall = row(laned))
}

# One rusher's raw figures and differences from the league (pure).
rl_rusher_raw <- function(rc, league, lanes) {
  fig <- function(x, lg) {
    vals <- lapply(RL_STATS, function(s) {
      v <- rl_value(x[[rl_stat_col(s)]], s)
      list(value = v, league = lg[[s]], difference = v - lg[[s]])
    })
    names(vals) <- RL_STATS
    c(list(carries = nrow(x)), vals)
  }
  laned <- rc[!is.na(rc$lane), , drop = FALSE]
  lane_figs <- lapply(lanes, function(k) fig(laned[laned$lane == k, , drop = FALSE], league$lanes[[k]]))
  names(lane_figs) <- lanes
  list(lanes = lane_figs, overall = fig(laned, league$overall), carries_without_lane = sum(is.na(rc$lane)))
}

# ------------------------------------------------------------------------------
# 2. Reliability (study method, across rushers)
# ------------------------------------------------------------------------------
rl_sb <- function(r) 2 * r / (1 + r)
rl_first_cross <- function(grid, v, bar) { i <- which(!is.na(v) & v >= bar); if (length(i)) grid[i[1]] else Inf }

# Odd/even halves of each rusher's games (week order): list per rusher of list(A, B) data frames.
rl_halves <- function(laned) {
  lapply(split(laned, laned$rusher_player_id), function(d) {
    g <- unique(d[order(d$week, d$game_id), c("week", "game_id")])$game_id
    odd <- seq_along(g) %% 2 == 1   # a rusher with one game has an empty half B
    list(A = d[d$game_id %in% g[odd], , drop = FALSE],
         B = d[d$game_id %in% g[!odd], , drop = FALSE])
  })
}

# Weighted Pearson correlation for every resample at once (the study's boot_cor).
rl_boot_cor <- function(Wm, idx, x, y) {
  x <- x - mean(x); y <- y - mean(y)
  Wq <- Wm[idx, , drop = FALSE]
  sw <- colSums(Wq)
  sx <- drop(crossprod(Wq, x)); sy <- drop(crossprod(Wq, y))
  sxx <- drop(crossprod(Wq, x * x)); syy <- drop(crossprod(Wq, y * y)); sxy <- drop(crossprod(Wq, x * y))
  num <- sw * sxy - sx * sy
  den <- sqrt(pmax(sw * sxx - sx^2, 0) * pmax(sw * syy - sy^2, 0))
  ifelse(den > 0, num / den, NA_real_)
}

# Split-half curve of one figure (lane = NULL for overall).
rl_reliability_curve <- function(halves, lane, stat, grid, min_rushers, W) {
  col <- rl_stat_col(stat)
  seqs <- lapply(halves, function(h) lapply(h, function(d) {
    if (!is.null(lane)) d <- d[d$lane == lane, , drop = FALSE]
    d[[col]]
  }))
  one_point <- function(n) {
    va <- vapply(seqs, function(s) if (length(s$A) >= n && n > 0) rl_value(s$A[seq_len(n)], stat) else NA_real_, numeric(1))
    vb <- vapply(seqs, function(s) if (length(s$B) >= n && n > 0) rl_value(s$B[seq_len(n)], stat) else NA_real_, numeric(1))
    ok <- is.finite(va) & is.finite(vb)
    r <- if (sum(ok) >= min_rushers && sd(va[ok]) > 0 && sd(vb[ok]) > 0) cor(va[ok], vb[ok]) else NA_real_
    rb <- if (is.na(r)) rep(NA_real_, ncol(W)) else rl_boot_cor(W, which(ok), va[ok], vb[ok])
    list(rushers = sum(ok), r = r, boot = rb)
  }
  pts <- lapply(grid, one_point)
  boot_sb <- do.call(cbind, lapply(pts, function(p) rl_sb(p$boot)))   # n_boot x grid
  q <- function(v) { v <- v[is.finite(v)]; if (length(v) < 10) c(NA_real_, NA_real_) else unname(quantile(v, c(0.025, 0.975))) }
  curve <- lapply(seq_along(grid), function(i) {
    ci <- q(rl_sb(pts[[i]]$boot))
    list(n_per_half = grid[i], sample = 2 * grid[i], rushers = pts[[i]]$rushers,
         r = pts[[i]]$r, r_sb = rl_sb(pts[[i]]$r), r_sb_lo = ci[1], r_sb_hi = ci[2])
  })
  r_sb <- vapply(curve, function(p) p$r_sb, numeric(1))
  crossing <- function(bar) {
    pt <- rl_first_cross(grid, r_sb, bar)
    bc <- apply(boot_sb, 1, function(v) rl_first_cross(grid, v, bar))
    qs <- unname(quantile(bc, c(0.025, 0.975), type = 1))
    list(bar = bar, min_sample = if (is.finite(pt)) 2 * pt else NULL,
         lo = if (is.finite(qs[1])) 2 * qs[1] else NULL, hi = if (is.finite(qs[2])) 2 * qs[2] else NULL,
         share_of_resamples_not_reached = mean(!is.finite(bc)))
  }
  list(curve = curve, early = crossing(DETERRENCE_EARLY_AT), ranked = crossing(DETERRENCE_RANK_AT))
}

# Tier of one figure from the rusher's carries and the two minimums (NULL = never reached).
rl_tier <- function(carries, min_early, min_ranked) {
  if (!is.null(min_ranked) && carries >= min_ranked) return("ranked")
  if (!is.null(min_early) && carries >= min_early) return("early_read")
  "hidden"
}

# ------------------------------------------------------------------------------
# 3. Assemble published figures
# ------------------------------------------------------------------------------
rl_round <- function(x, d) if (is.null(x) || length(x) == 0 || !is.finite(x)) NULL else round(x, d)

# raw: named list rusher_id -> rl_rusher_raw(); rel: measure_id -> curve. Returns rusher_id ->
# list(lanes = list(lane -> figures), overall = figures).
rl_publish_figures <- function(raw, rel, lanes) {
  ids <- names(raw)
  out <- lapply(ids, function(i) list(lanes = setNames(vector("list", length(lanes)), lanes), overall = list()))
  names(out) <- ids
  for (cat in c(lanes, "overall")) for (s in RL_STATS) {
    rl <- rel[[paste(cat, s, sep = ".")]]
    get <- function(i) if (cat == "overall") raw[[i]]$overall else raw[[i]]$lanes[[cat]]
    carries <- vapply(ids, function(i) get(i)$carries, numeric(1))
    vals <- vapply(ids, function(i) get(i)[[s]]$value, numeric(1))
    tiers <- vapply(carries, rl_tier, character(1), min_early = rl$early$min_sample, min_ranked = rl$ranked$min_sample)
    tiers[!is.finite(vals)] <- "hidden"
    rk <- tiers == "ranked"
    pct <- z <- rank <- rep(NA_real_, length(ids))
    if (sum(rk) >= 2) {
      v <- vals[rk]
      pct[rk] <- round(100 * (rank(v, ties.method = "average") - 1) / (length(v) - 1))
      z[rk] <- if (sd(v) > 0) (v - mean(v)) / sd(v) else 0
      rank[rk] <- rank(-v, ties.method = "min")
    }
    d <- RL_DIGITS[[s]]
    for (j in seq_along(ids)) {
      g <- get(ids[j])[[s]]
      shown <- tiers[j] != "hidden"
      f <- list(tier = tiers[j], sample = carries[j],
                value = if (shown) rl_round(g$value, d) else NULL,
                league = rl_round(g$league, d),
                difference = if (shown) rl_round(g$difference, d) else NULL,
                min_early_read = rl$early$min_sample, min_ranked = rl$ranked$min_sample,
                percentile = if (rk[j]) rl_round(pct[j], 0) else NULL,
                z = if (rk[j]) rl_round(z[j], 2) else NULL,
                rank = if (rk[j]) as.integer(rank[j]) else NULL,
                ranked_rushers = if (rk[j]) sum(rk) else NULL)
      if (cat == "overall") out[[ids[j]]]$overall[[s]] <- f else out[[ids[j]]]$lanes[[cat]][[s]] <- f
    }
  }
  out
}

# Name, team and position: the published season lines (live_season_lines.json, GSIS ids),
# else the play-by-play rusher name and the team of the rusher's latest carry.
rl_identity <- function(carries, season_lines_path) {
  ids <- unique(carries$rusher_player_id)
  last <- carries[!duplicated(carries$rusher_player_id, fromLast = TRUE), ]
  out <- data.frame(player_id = last$rusher_player_id, player_name = last$rusher_player_name,
                    team = last$posteam, position = NA_character_, stringsAsFactors = FALSE)
  if (!is.null(season_lines_path) && file.exists(season_lines_path)) {
    sl <- tryCatch(fromJSON(season_lines_path, simplifyVector = TRUE)$players, error = function(e) NULL)
    if (!is.null(sl) && all(c("gsis_id", "name", "team") %in% names(sl))) {
      m <- match(out$player_id, sl$gsis_id)
      hit <- !is.na(m)
      out$player_name[hit] <- sl$name[m[hit]]
      out$team[hit] <- sl$team[m[hit]]
      if ("position" %in% names(sl)) out$position[hit] <- sl$position[m[hit]]
    }
  }
  out <- out[match(ids, out$player_id), ]
  # A rusher the season lines lack would keep the play-by-play short form; the names table is
  # joined by GSIS id for those (NFL_analytics#433). Unknown ids keep the source name.
  if (!exists("pn_apply_names")) source("export_player_names.R")
  out$player_name <- pn_apply_names(out$player_id, out$player_name, pn_read_table(), label = "rusher_lanes")$names
  out
}

# ------------------------------------------------------------------------------
# 4. Stage entry point
# ------------------------------------------------------------------------------
run_build_rusher_lanes <- function(pbp = NULL, out_dir = NULL, n_boot = NULL, season_lines_path = NULL) {
  if (!exists("NFL_TEAMS") || !exists("RUSH_LANES_SEED")) source("config.R")
  out_dir <- if (is.null(out_dir)) WEB_RUSHING_DIR else out_dir
  index_path <- file.path(out_dir, basename(WEB_JSON_RUSHING_INDEX))
  n_boot <- if (is.null(n_boot)) RUSH_LANES_N_BOOT else n_boot
  season_lines_path <- if (is.null(season_lines_path)) WEB_JSON_LIVE_SEASON_LINES else season_lines_path
  season <- as.integer(CURRENT_SEASON)
  lanes <- DETERRENCE_RUN_LANES
  if (is.null(pbp)) {
    if (!file.exists(CACHE_DNA_PBP)) stop(sprintf("Current-season play-by-play cache missing: %s (Stage 14.1 refreshes it).", CACHE_DNA_PBP))
    pbp <- readRDS(CACHE_DNA_PBP)
  }
  cat(sprintf(">>> [RUSHER LANES] season %d, %d bootstrap resamples\n", season, n_boot))
  carries <- rl_prepare_carries(pbp, season)
  if (!nrow(carries)) stop(sprintf("No designed carries for season %d.", season))
  laned <- carries[!is.na(carries$lane), , drop = FALSE]
  league <- rl_league(laned, lanes)

  ids <- sort(unique(carries$rusher_player_id))
  by_rusher <- split(carries, carries$rusher_player_id)
  raw <- lapply(ids, function(i) rl_rusher_raw(by_rusher[[i]], league, lanes))
  names(raw) <- ids

  # Reliability curves: rusher-block bootstrap weights shared by every curve.
  halves <- rl_halves(laned)
  set.seed(RUSH_LANES_SEED)
  nr <- length(halves)
  W <- matrix(0, nr, n_boot)
  for (b in seq_len(n_boot)) W[, b] <- tabulate(sample.int(nr, nr, replace = TRUE), nr)
  rel <- list()
  for (cat in c(lanes, "overall")) for (s in RL_STATS) {
    grid <- if (cat == "overall") RUSH_LANES_GRID_OVERALL_CARRIES else RUSH_LANES_GRID_LANE_CARRIES
    rel[[paste(cat, s, sep = ".")]] <- c(
      list(measure_id = paste(cat, s, sep = "."), category = cat, stat = s,
           unit = if (cat == "overall") "carries in all seven lanes" else "carries in this lane"),
      rl_reliability_curve(halves, if (cat == "overall") NULL else cat, s, grid, RUSH_LANES_MIN_RUSHERS_PER_POINT, W))
  }
  figs <- rl_publish_figures(raw, rel, lanes)
  who <- rl_identity(carries, season_lines_path)

  generated_at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  through_week <- max(carries$week)
  limits <- c(
    "Lanes are the run direction and gap recorded in play-by-play, not field coordinates.",
    "Lane figures describe what happened on this rusher's carries; they do not show why (blocking, scheme, defense and game situation are not adjusted for).",
    "The league figure is every rusher's carries in the same lane this season.")
  league_json <- list(
    lanes = lapply(lanes, function(k) { x <- league$lanes[[k]]
      list(id = k, carries = x$carries, share = round(x$share, 1),
           yards_per_carry = rl_round(x$yards_per_carry, 2), success_rate = rl_round(x$success_rate, 1),
           epa_per_carry = rl_round(x$epa_per_carry, 3)) }),
    overall = list(carries = league$overall$carries, yards_per_carry = rl_round(league$overall$yards_per_carry, 2),
                   success_rate = rl_round(league$overall$success_rate, 1), epa_per_carry = rl_round(league$overall$epa_per_carry, 3)))

  minimums <- lapply(rel, function(r) list(
    measure_id = r$measure_id, category = r$category, stat = r$stat, unit = r$unit,
    status = "proposed",
    min_carries_early_read = r$early$min_sample, min_carries_early_read_interval = c(r$early$lo, r$early$hi),
    early_read_not_reached_share = round(r$early$share_of_resamples_not_reached, 3),
    min_carries_ranked = r$ranked$min_sample, min_carries_ranked_interval = c(r$ranked$lo, r$ranked$hi),
    ranked_not_reached_share = round(r$ranked$share_of_resamples_not_reached, 3),
    curve = lapply(r$curve, function(p) list(n_per_half = p$n_per_half, sample = p$sample, rushers = p$rushers,
                                             r = rl_round(p$r, 3), r_sb = rl_round(p$r_sb, 3),
                                             r_sb_lo = rl_round(p$r_sb_lo, 3), r_sb_hi = rl_round(p$r_sb_hi, 3)))))
  names(minimums) <- NULL

  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  # Shared atomic write (R/atomic_write.R, NFL_analytics#416): checked rename, close
  # warnings are errors, and the file must parse as JSON before it replaces the old one.
  write_json_file <- function(x, path) {
    write_lines_atomic(toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA, pretty = FALSE),
                       path, useBytes = TRUE)
  }
  # Prune files of rushers no longer in the season (as build_passing_dataset.R does).
  existing <- sub("[.]json$", "", list.files(out_dir, pattern = "^[0-9]{2}-[0-9]+[.]json$"))
  stale <- setdiff(existing, ids)
  if (length(stale)) unlink(file.path(out_dir, paste0(stale, ".json")))

  index_rows <- list()
  for (j in seq_along(ids)) {
    pid <- ids[j]; r <- raw[[pid]]; f <- figs[[pid]]; idn <- who[who$player_id == pid, ]
    lane_rows <- lapply(lanes, function(k) c(list(id = k, carries = r$lanes[[k]]$carries,
                                                 share = if (r$overall$carries > 0) round(100 * r$lanes[[k]]$carries / r$overall$carries, 1) else NULL),
                                            f$lanes[[k]]))
    payload <- list(
      schema_version = "1.0", generated_at = generated_at, season = season, through_week = through_week,
      issue = "front-office#340",
      player_id = pid, player_name = idn$player_name, team = idn$team,
      position = if (is.na(idn$position)) NULL else idn$position,
      carries = r$overall$carries + r$carries_without_lane,
      laned_carries = r$overall$carries, carries_without_lane = r$carries_without_lane,
      overall = c(list(carries = r$overall$carries), f$overall),
      lanes = lane_rows,
      league = league_json,
      limits = limits)
    write_json_file(payload, file.path(out_dir, paste0(pid, ".json")))
    ov <- f$overall
    index_rows[[j]] <- list(player_id = pid, player_name = idn$player_name, team = idn$team,
                            position = if (is.na(idn$position)) NULL else idn$position,
                            carries = payload$carries, laned_carries = r$overall$carries,
                            yards_per_carry = ov$yards_per_carry$value, success_rate = ov$success_rate$value,
                            epa_per_carry = ov$epa_per_carry$value, overall_tier = ov$epa_per_carry$tier,
                            lanes_shown = sum(vapply(lanes, function(k) f$lanes[[k]]$epa_per_carry$tier != "hidden", logical(1))))
  }
  ord <- order(vapply(index_rows, `[[`, "", "team"), -vapply(index_rows, `[[`, 0, "carries"), vapply(index_rows, `[[`, "", "player_name"))
  index_rows <- index_rows[ord]

  index <- list(
    schema_version = "1.0", generated_at = generated_at, season = season, through_week = through_week,
    source = "nflverse play-by-play (nflreadr::load_pbp), current regular season only",
    issue = "front-office#340",
    method = list(
      lanes = "run_location with run_gap (end, tackle, guard each side; middle is one lane); the lanes of the defense view (front-office#339)",
      carries = "designed carries: play_type run with rush_attempt; no QB scrambles, kneels or two-point tries; a carry with no recorded lane counts only in carries_without_lane",
      league = "every rusher's laned carries in the same lane this season; difference = rusher figure minus league figure",
      reliability = "split-half method of tools/leader_reliability_study.R (NFL_analytics#229, NBA_analytics#253) on the current season across rushers: odd/even games, first n carries per half, Pearson across rushers (>= 30 per point), Spearman-Brown to 2n; minimum = first grid point reaching the bar",
      tier_rule = list(ranked_at = DETERRENCE_RANK_AT, early_read_at = DETERRENCE_EARLY_AT,
                       note = "ranked: carries reach the 0.7 minimum (percentile, z-score, rank among ranked rushers); early_read: carries reach the 0.5 minimum (shown grayed, unranked); hidden: below the minimum, value withheld and the lane grayed with its carries"),
      percentile = "among ranked rushers for that lane and figure; 100 = highest",
      dropped_carries_missing_fields = attr(carries, "dropped_missing_fields")),
    limits = limits,
    minimums_status = "proposed: computed by the split-half method, awaiting owner confirmation",
    minimums = minimums,
    reliability_settings = list(min_rushers_per_point = RUSH_LANES_MIN_RUSHERS_PER_POINT, n_boot = n_boot, seed = RUSH_LANES_SEED,
                                grid_lane_carries_per_half = RUSH_LANES_GRID_LANE_CARRIES,
                                grid_overall_carries_per_half = RUSH_LANES_GRID_OVERALL_CARRIES),
    league = league_json,
    rushers = index_rows)
  write_json_file(index, index_path)
  shown <- sum(vapply(minimums, function(m) !is.null(m$min_carries_early_read), logical(1)))
  cat(sprintf(">>> [RUSHER LANES] wrote %d rusher files and %s; figures with a usable minimum: %d of %d\n",
              length(ids), index_path, shown, length(minimums)))
  invisible(index)
}
