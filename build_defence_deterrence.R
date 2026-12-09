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
#   Season: CURRENT_SEASON only (exact single-season cache CACHE_DNA_PBP, refreshed by
#     Stage 14.1). No earlier season enters any displayed number or the reliability curves.
#
# Pipeline wiring: Stage 14.4e of run_full_pipeline.R via run_build_defence_deterrence().
# Output: WEB_JSON_DEFENCE_DETERRENCE (web/public/data/defence/defence_deterrence.json).
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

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

# ------------------------------------------------------------------------------
# 2. Play preparation (pure): one row per classified play
# ------------------------------------------------------------------------------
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
  cell <- ifelse(p$play_type == "pass", deter_classify_pass_cell(p$pass_location, p$pass_length), NA_character_)
  lane <- ifelse(p$play_type == "run" & !scr, deter_classify_run_lane(p$run_location, p$run_gap), NA_character_)
  p$family <- ifelse(!is.na(cell), "pass", ifelse(!is.na(lane), "run", NA_character_))
  p$cat <- ifelse(!is.na(cell), cell, lane)
  p <- p[!is.na(p$family), , drop = FALSE]
  dropped_missing <- sum(is.na(p$success) | is.na(p$epa))
  p <- p[!is.na(p$success) & !is.na(p$epa), , drop = FALSE]
  bad <- setdiff(unique(c(p$posteam, p$defteam)), teams)
  if (length(bad)) stop(sprintf("unknown team codes in play-by-play: %s", paste(bad, collapse = ", ")))
  p <- p[order(p$week, p$game_id, p$play_id), , drop = FALSE]
  attr(p, "dropped_missing_success_or_epa") <- dropped_missing
  p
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
  value_at <- function(h, ti, n) {
    if (unit == "cell") h <- h[h$cat == cat, , drop = FALSE]
    if (!is.finite(n)) n <- nrow(h)
    if (nrow(h) < n || n == 0) return(NA_real_)
    m <- deter_measures(h[seq_len(n), , drop = FALSE], bases[[ti]], teams, cats)
    deter_shift(m[m$cat == cat, ], stat)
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
# 5. Build one family (pass or run)
# ------------------------------------------------------------------------------
deter_build_family <- function(plays, family, cats, n_boot, seed, grid_family, grid_cell, min_teams) {
  fam <- plays[plays$family == family, , drop = FALSE]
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
    for (b in seq_len(n_boot)) {
      mult <- tabulate(sample.int(length(games), replace = TRUE), length(games))
      mb <- deter_measures(dp, bases[[ti]], teams, cats, w = mult[gi])
      for (s in DETER_STATS) boots[[s]][b, ] <- deter_shift(mb, s)
    }
    air <- tapply(as.numeric(dp$air_yards), dp$cat, function(v) mean(v, na.rm = TRUE))
    list(team = teams[ti], games = length(games), m = m, boots = boots, air = air)
  })

  # Reliability curves per category x statistic.
  rel <- list()
  for (cat in cats) for (s in DETER_STATS) {
    unit <- if (s == "deterrence") "family" else "cell"
    grid <- if (unit == "family") grid_family else grid_cell
    rel[[paste(family, cat, s, sep = ".")]] <- c(
      list(measure_id = paste(family, cat, s, sep = "."), family = family, category = cat, stat = s,
           unit = if (unit == "family") sprintf("opponent %s plays (all %s)", family, if (family == "pass") "cells" else "lanes")
                  else sprintf("opponent plays in this %s", if (family == "pass") "cell" else "lane")),
      deter_reliability_curve(fam, tot, bases, cat, s, unit, grid, min_teams, n_boot, seed))
  }
  list(fam = fam, tot = tot, per_team = per_team, rel = rel)
}

deter_round <- function(x, d) if (is.null(x) || length(x) == 0 || !is.finite(x)) NULL else round(x, d)

# Assemble the published figures for one family into per-team lists.
deter_publish_family <- function(b, cats, family) {
  digits <- c(deterrence = 1, success_rate = 1, epa_per_play = 3)
  teams <- vapply(b$per_team, function(p) p$team, character(1))
  # Tiers and values, then percentile / z / rank among ranked teams per measure.
  fig <- list()
  for (ci in seq_along(cats)) for (s in DETER_STATS) {
    mid <- paste(family, cats[ci], s, sep = ".")
    rl <- b$rel[[mid]]
    vals <- vapply(b$per_team, function(p) deter_shift(p$m[ci, ], s), numeric(1))
    units <- vapply(b$per_team, function(p) if (s == "deterrence") p$m$total[ci] else p$m$plays[ci], numeric(1))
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
      p <- b$per_team[[ti]]
      ci95 <- unname(quantile(p$boots[[s]][, ci], c(0.025, 0.975), na.rm = TRUE))
      obs <- switch(s, deterrence = 100 * p$m$share_obs[ci], success_rate = 100 * p$m$sr_obs[ci], epa_per_play = p$m$epa_obs[ci])
      expd <- switch(s, deterrence = 100 * p$m$share_exp[ci], success_rate = 100 * p$m$sr_exp[ci], epa_per_play = p$m$epa_exp[ci])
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
    tc <- NULL
    list(measure_id = r$measure_id, family = r$family, category = r$category, stat = r$stat, unit = r$unit,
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
# 6. Stage entry point
# ------------------------------------------------------------------------------
run_build_defence_deterrence <- function(pbp = NULL, out_path = NULL, n_boot = NULL) {
  if (!exists("NFL_TEAMS") || !exists("DETERRENCE_PASS_CELLS")) source("config.R")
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

  pass <- deter_build_family(plays, "pass", DETERRENCE_PASS_CELLS, n_boot, DETERRENCE_SEED,
                             DETERRENCE_GRID_FAMILY_PLAYS, DETERRENCE_GRID_CELL_PLAYS, DETERRENCE_MIN_TEAMS_PER_POINT)
  run <- deter_build_family(plays, "run", DETERRENCE_RUN_LANES, n_boot, DETERRENCE_SEED + 1L,
                            DETERRENCE_GRID_FAMILY_PLAYS, DETERRENCE_GRID_CELL_PLAYS, DETERRENCE_MIN_TEAMS_PER_POINT)
  pf <- deter_publish_family(pass, DETERRENCE_PASS_CELLS, "pass")
  rf <- deter_publish_family(run, DETERRENCE_RUN_LANES, "run")

  league_rows <- function(fam, cats) {
    lapply(cats, function(k) {
      x <- fam[fam$cat == k, ]
      list(id = k, plays = nrow(x), share = round(100 * nrow(x) / nrow(fam), 1),
           success_rate = round(100 * mean(x$success), 1), epa_per_play = round(mean(x$epa), 3),
           mean_air_yards = if (all(is.na(x$air_yards))) NULL else round(mean(as.numeric(x$air_yards), na.rm = TRUE), 1))
    })
  }
  team_rows <- lapply(seq_along(teams), function(ti) {
    t <- teams[ti]; pp <- pass$per_team[[ti]]; rp <- run$per_team[[ti]]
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
      }))
  })
  rel_all <- c(deter_reliability_json(pass$rel), deter_reliability_json(run$rel))
  tier_counts <- function(fig) table(factor(unlist(lapply(fig, function(tm) lapply(tm, function(c) lapply(c, `[[`, "tier")))),
                                            levels = c("ranked", "early_read", "hidden")))
  qualifies <- lapply(rel_all, function(r) {
    fig <- if (r$family == "pass") pf else rf
    tiers <- vapply(fig, function(tm) tm[[r$category]][[r$stat]]$tier, character(1))
    list(measure_id = r$measure_id, ranked = sum(tiers == "ranked"), early_read = sum(tiers == "early_read"),
         hidden = sum(tiers == "hidden"))
  })

  payload <- list(
    schema_version = "1.0",
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    season = season,
    through_week = max(plays$week),
    source = "nflverse play-by-play (nflreadr::load_pbp), current season only",
    issue = "front-office#339",
    method = list(
      pass_cells = "pass_location (left, middle, right) x pass_length (short, deep); targeted passes with both fields charted",
      run_lanes = "run_location with run_gap (end, tackle, guard each side; middle is one lane); designed runs (no scrambles); two-point tries excluded",
      deterrence = "share of this defense's opponent plays in the cell, minus those offenses' share against every other defense, each opponent weighted by its plays against this defense; percentage points",
      contest = "opponents' success rate (points) and EPA per play in the cell against this defense, minus the same offenses' figures in that cell against every other defense, weighted by each opponent's plays in the cell against this defense",
      interval = sprintf("game-block bootstrap of the defense's games, %d resamples, percentile 95%%", n_boot),
      reliability = "split-half method of tools/leader_reliability_study.R (NFL_analytics#229, NBA_analytics#253) on the current season: odd/even games, first n units per half, Pearson across defenses, Spearman-Brown to 2n; minimum = first grid point reaching the bar",
      tier_rule = list(ranked_at = DETERRENCE_RANK_AT, early_read_at = DETERRENCE_EARLY_AT,
                       note = "ranked: full-season split-half agreement >= 0.7 and the sample reaches the 0.7 minimum (percentile, z-score, rank given); early_read: agreement >= 0.5 and the sample reaches the 0.5 minimum (shown grayed, unranked); hidden: value withheld"),
      percentile = "among ranked defenses for that figure; 100 = largest positive shift",
      dropped_plays_missing_success_or_epa = attr(plays, "dropped_missing_success_or_epa")),
    limits = c(
      "Cells and lanes come from charted direction and depth, not field coordinates.",
      "There is no information on where defenders lined up, so no shift is tied to any defender or alignment.",
      "Shifts describe what opponents did against this defense; they do not show why.",
      "Game situation (score, down, distance) is not adjusted for beyond comparing the same offenses."),
    reliability = list(
      settings = list(min_teams_per_point = DETERRENCE_MIN_TEAMS_PER_POINT, n_boot = n_boot, seed = DETERRENCE_SEED,
                      grid_family_plays_per_half = DETERRENCE_GRID_FAMILY_PLAYS, grid_cell_plays_per_half = DETERRENCE_GRID_CELL_PLAYS),
      qualifies = qualifies,
      measures = rel_all),
    league = list(pass_cells = league_rows(pass$fam, DETERRENCE_PASS_CELLS), run_lanes = league_rows(run$fam, DETERRENCE_RUN_LANES)),
    teams = team_rows)

  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(out_path, ".tmp")
  writeLines(toJSON(payload, auto_unbox = TRUE, null = "null", na = "null", digits = NA, pretty = FALSE), tmp, useBytes = TRUE)
  file.rename(tmp, out_path)
  q <- do.call(rbind, lapply(qualifies, as.data.frame))
  cat(sprintf(">>> [DEFENSE DETERRENCE] wrote %s (%d teams); measures with any ranked team: %d of %d; any early read: %d\n",
              out_path, length(team_rows), sum(q$ranked > 0), nrow(q), sum(q$early_read > 0)))
  invisible(payload)
}
