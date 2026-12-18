# ==============================================================================
# build_coverage_defenders.R
# Coverage defenders: targets per pass snap and contest (front-office#341, NF-3).
#
# For every corner and safety with a defensive snap this season: how often passes went his
# way, and what happened on them, against the norm for his position (corners against corners,
# safeties against safeties).
#
#   Source: Pro Football Reference weekly advanced defence stats (nflreadr::load_pfr_advstats,
#     stat_type "def"): targets, completions and yards allowed. Which defender a target counts
#     against is PFR's charting judgement, one service's call; nothing here checks it.
#   Snaps: nflverse snap counts (CACHE_SNAP_COUNTS), regular season. There is no coverage-snap
#     count in any source the pipeline loads, so deterrence uses ESTIMATED defensive snaps on
#     pass plays: defensive snaps in a game x the share of that game's opponent plays (pass or
#     run) that were dropbacks (CACHE_DNA_PBP). For a defender on the field for every snap this
#     is exact; for a part-time defender it assumes his snaps split like the team's.
#   A game with snaps and no PFR row counts as no targets (as the study treats box-score rows);
#     a PFR row with no snap row has no denominator and is dropped (counted).
#   Yards allowed: PFR leaves the field empty when no pass was completed; that is 0 yards
#     (PFR's own per-target figure is 0 there). A game with completions and no yards is
#     dropped from yards per target only (counted); nothing is imputed.
#
#   Deterrence: targets per 100 estimated pass snaps. Contest: completion rate allowed (%) and
#     yards per target allowed. Position norm: the pooled figure of every player in the group
#     (sum over sum). Difference = player figure minus norm.
#
#   Reliability (owner rule 2026-12-09; bars DETERRENCE_RANK_AT / DETERRENCE_EARLY_AT): the
#     split-half method of tools/leader_reliability_study.R (NFL_analytics#229, NBA_analytics#253)
#     as #339 and #340 applied it, here across corners and safeties on the current season: each
#     player's games in week order, odd games = half A, even = half B. The figures only exist
#     per game, so (as the study does for game-level stats) the first n units of a half are the
#     shortest run of whole games whose cumulative units reach n. The curve correlates the
#     difference from the position norm across players (Pearson, >= COVERAGE_MIN_PLAYERS_PER_POINT
#     players per point, the study's MIN_PLAYERS), so the gap between corners and safeties does
#     not count as agreement; Spearman-Brown 2r/(1+r) is the reliability of a 2n sample. The
#     minimum for a tier is 2n at the first grid point where Spearman-Brown reaches the bar; its
#     interval is the same rule on player-block bootstrap curves. A figure is "ranked" when the
#     player's sample reaches the 0.7 minimum, "early_read" when it reaches the 0.5 minimum and
#     "hidden" (value withheld) otherwise, or when the curve never reaches the bar. Percentile,
#     z-score and rank are among ranked players of the same position only.
#
#   Season: CURRENT_SEASON regular season only. No earlier season enters any number or curve.
#
# Pipeline wiring: Stage 14.4g of run_full_pipeline.R via run_build_coverage_defenders().
# Output: WEB_COVERAGE_DIR/<gsis_id>.json (one per player) and WEB_JSON_COVERAGE_INDEX.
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

COV_STATS <- c("targets_per_100_pass_snaps", "completion_rate", "yards_per_target")
COV_DIGITS <- list(targets_per_100_pass_snaps = 1, completion_rate = 1, yards_per_target = 2)
COV_UNIT <- list(targets_per_100_pass_snaps = "estimated pass snaps", completion_rate = "targets",
                 yards_per_target = "targets")

# ------------------------------------------------------------------------------
# 1. Inputs (pure)
# ------------------------------------------------------------------------------
# Position group of each player: the most common snap-count position this season; a generic
# "DB" takes the nflverse players table position. Returns a named character vector (NA = not a
# coverage defender or unresolved DB).
cov_position_groups <- function(snaps, players, groups = COVERAGE_POSITION_GROUPS) {
  modal <- tapply(snaps$position, snaps$pfr_player_id, function(x) names(sort(table(x), decreasing = TRUE))[1])
  ids <- names(modal)
  pos <- unname(modal)
  db <- pos %in% "DB"
  if (any(db) && !is.null(players)) {
    m <- match(ids[db], players$pfr_id)
    pos[db] <- ifelse(is.na(m), "DB", players$position[m])
  }
  out <- rep(NA_character_, length(pos))
  for (g in names(groups)) out[pos %in% groups[[g]]] <- g
  names(out) <- ids
  attr(out, "unresolved_db") <- ids[pos %in% "DB"]
  out
}

# Share of each (game, defence)'s opponent plays that were dropbacks.
cov_pass_share <- function(pbp, season) {
  need <- c("season", "game_id", "defteam", "play_type", "qb_dropback")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop(sprintf("play-by-play is missing required fields: %s", paste(miss, collapse = ", ")))
  pbp <- as.data.frame(pbp)
  keep <- pbp$season == season & pbp$play_type %in% c("pass", "run") & !is.na(pbp$defteam)
  if ("season_type" %in% names(pbp)) keep <- keep & pbp$season_type %in% "REG"
  p <- as.data.frame(pbp[keep, need, drop = FALSE])
  db <- as.numeric(!is.na(p$qb_dropback) & p$qb_dropback == 1)
  key <- paste(p$game_id, p$defteam)
  s <- tapply(db, key, mean)
  data.frame(key = names(s), pass_share = as.numeric(s), stringsAsFactors = FALSE)
}

# One row per (coverage defender, game) with a defensive snap.
cov_prepare <- function(pfr_def, snaps, players, pbp, season) {
  need_pfr <- c("season", "game_type", "game_id", "week", "pfr_player_id", "def_targets",
                "def_completions_allowed", "def_yards_allowed")
  need_sn <- c("season", "game_type", "game_id", "week", "player", "pfr_player_id", "position",
               "team", "defense_snaps")
  for (x in list(list(pfr_def, need_pfr, "PFR defense stats"), list(snaps, need_sn, "snap counts"))) {
    miss <- setdiff(x[[2]], names(x[[1]]))
    if (length(miss)) stop(sprintf("%s are missing required fields: %s", x[[3]], paste(miss, collapse = ", ")))
  }
  snaps <- as.data.frame(snaps); pfr_def <- as.data.frame(pfr_def)
  if (!is.null(players)) players <- as.data.frame(players)
  sn <- as.data.frame(snaps[snaps$season == season & snaps$game_type %in% "REG", need_sn, drop = FALSE])
  sn <- sn[!is.na(sn$defense_snaps) & sn$defense_snaps > 0 & !is.na(sn$pfr_player_id), , drop = FALSE]
  sn <- sn[!duplicated(sn[, c("pfr_player_id", "game_id")]), , drop = FALSE]
  grp <- cov_position_groups(sn, players)
  sn$group <- unname(grp[sn$pfr_player_id])
  unresolved <- attr(grp, "unresolved_db")
  sn <- sn[!is.na(sn$group), , drop = FALSE]

  pd <- as.data.frame(pfr_def[pfr_def$season == season & pfr_def$game_type %in% "REG", need_pfr, drop = FALSE])
  pd <- pd[!duplicated(pd[, c("pfr_player_id", "game_id")]), , drop = FALSE]
  cov_ids <- unique(sn$pfr_player_id)
  pd_cov <- pd[pd$pfr_player_id %in% cov_ids, , drop = FALSE]
  k_pd <- paste(pd_cov$pfr_player_id, pd_cov$game_id)
  k_sn <- paste(sn$pfr_player_id, sn$game_id)
  no_snap <- !(k_pd %in% k_sn)
  m <- match(k_sn, k_pd)
  sn$targets <- ifelse(is.na(m), 0, as.numeric(pd_cov$def_targets[m]))
  sn$completions <- ifelse(is.na(m), 0, as.numeric(pd_cov$def_completions_allowed[m]))
  yds <- ifelse(is.na(m), 0, as.numeric(pd_cov$def_yards_allowed[m]))
  yds[is.na(yds) & !is.na(sn$completions) & sn$completions == 0] <- 0
  sn$yards <- yds

  ps <- cov_pass_share(pbp, season)
  # The defence in a snap-count row is the player's team.
  sn$pass_share <- ps$pass_share[match(paste(sn$game_id, sn$team), ps$key)]
  sn$pass_snaps <- sn$defense_snaps * sn$pass_share

  xw <- if (is.null(players)) NULL else {
    x <- players[!is.na(players$pfr_id) & !is.na(players$gsis_id) & nzchar(players$pfr_id), c("pfr_id", "gsis_id")]
    x[!duplicated(x$pfr_id), , drop = FALSE]
  }
  sn$gsis_id <- if (is.null(xw)) NA_character_ else xw$gsis_id[match(sn$pfr_player_id, xw$pfr_id)]
  sn <- sn[order(sn$pfr_player_id, sn$week, sn$game_id), , drop = FALSE]
  attr(sn, "dropped") <- list(
    pfr_rows_without_snaps = sum(no_snap),
    pfr_targets_without_snaps = sum(as.numeric(pd_cov$def_targets[no_snap]), na.rm = TRUE),
    games_missing_pass_share = sum(is.na(sn$pass_share)),
    games_missing_targets = sum(is.na(sn$targets)),
    games_missing_yards = sum(is.na(sn$yards) & !is.na(sn$targets)),
    unresolved_db_players = length(unresolved))
  sn
}

# ------------------------------------------------------------------------------
# 2. Figures (pure)
# ------------------------------------------------------------------------------
# Numerator, denominator and sample unit of each statistic on a set of player-games. A game
# with a missing input to the statistic is left out of it (both parts).
cov_parts <- function(g, stat) {
  switch(stat,
         targets_per_100_pass_snaps = { ok <- !is.na(g$targets) & !is.na(g$pass_snaps)
           list(num = 100 * g$targets[ok], den = g$pass_snaps[ok], unit = g$pass_snaps[ok], ok = ok) },
         completion_rate = { ok <- !is.na(g$targets) & !is.na(g$completions)
           list(num = 100 * g$completions[ok], den = g$targets[ok], unit = g$targets[ok], ok = ok) },
         yards_per_target = { ok <- !is.na(g$targets) & !is.na(g$yards)
           list(num = g$yards[ok], den = g$targets[ok], unit = g$targets[ok], ok = ok) })
}
cov_ratio <- function(num, den) { s <- sum(den); if (s > 0) sum(num) / s else NA_real_ }

# Pooled position norms: list(group -> list(stat -> value)).
cov_norms <- function(games) {
  out <- lapply(split(games, games$group), function(g) {
    v <- lapply(COV_STATS, function(s) { p <- cov_parts(g, s); cov_ratio(p$num, p$den) })
    names(v) <- COV_STATS
    v
  })
  out
}

# One player's season figures.
cov_player_raw <- function(g, norm) {
  v <- lapply(COV_STATS, function(s) {
    p <- cov_parts(g, s)
    val <- cov_ratio(p$num, p$den)
    list(value = val, norm = norm[[s]], difference = val - norm[[s]], sample = sum(p$unit))
  })
  names(v) <- COV_STATS
  v
}

# ------------------------------------------------------------------------------
# 3. Reliability (study method, across players, game-level units)
# ------------------------------------------------------------------------------
cov_sb <- function(r) 2 * r / (1 + r)
cov_first_cross <- function(grid, v, bar) { i <- which(!is.na(v) & v >= bar); if (length(i)) grid[i[1]] else Inf }

# Odd/even halves of each player's games (week order): list per player of list(A, B).
cov_halves <- function(games) {
  lapply(split(games, games$pfr_player_id), function(d) {
    d <- d[order(d$week, d$game_id), , drop = FALSE]
    odd <- seq_len(nrow(d)) %% 2 == 1
    list(A = d[odd, , drop = FALSE], B = d[!odd, , drop = FALSE])
  })
}

# Difference from the norm over the shortest run of whole games (in order) whose cumulative
# units reach n; NA when the half never reaches n.
cov_first_reach_value <- function(cum, n) {
  if (is.infinite(n)) {   # the whole half (full-season agreement)
    k <- length(cum$cden)
    return(if (k && cum$cden[k] > 0) cum$cnum[k] / cum$cden[k] - cum$norm else NA_real_)
  }
  i <- which(cum$cu >= n)
  if (!length(i) || n <= 0) return(NA_real_)
  i <- i[1]
  if (cum$cden[i] > 0) cum$cnum[i] / cum$cden[i] - cum$norm else NA_real_
}

# Weighted Pearson correlation for every resample at once (the study's boot_cor).
cov_boot_cor <- function(Wm, idx, x, y) {
  x <- x - mean(x); y <- y - mean(y)
  Wq <- Wm[idx, , drop = FALSE]
  sw <- colSums(Wq)
  sx <- drop(crossprod(Wq, x)); sy <- drop(crossprod(Wq, y))
  sxx <- drop(crossprod(Wq, x * x)); syy <- drop(crossprod(Wq, y * y)); sxy <- drop(crossprod(Wq, x * y))
  num <- sw * sxy - sx * sy
  den <- sqrt(pmax(sw * sxx - sx^2, 0) * pmax(sw * syy - sy^2, 0))
  ifelse(den > 0, num / den, NA_real_)
}

cov_reliability_curve <- function(halves, groups, norms, stat, grid, min_players, W) {
  cums <- lapply(names(halves), function(id) lapply(halves[[id]], function(d) {
    p <- cov_parts(d, stat)
    list(cnum = cumsum(p$num), cden = cumsum(p$den), cu = cumsum(p$unit), norm = norms[[groups[[id]]]][[stat]])
  }))
  one_point <- function(n) {
    va <- vapply(cums, function(c) cov_first_reach_value(c$A, n), numeric(1))
    vb <- vapply(cums, function(c) cov_first_reach_value(c$B, n), numeric(1))
    ok <- is.finite(va) & is.finite(vb)
    r <- if (sum(ok) >= min_players && sd(va[ok]) > 0 && sd(vb[ok]) > 0) cor(va[ok], vb[ok]) else NA_real_
    rb <- if (is.na(r)) rep(NA_real_, ncol(W)) else cov_boot_cor(W, which(ok), va[ok], vb[ok])
    list(players = sum(ok), r = r, boot = rb)
  }
  pts <- lapply(grid, one_point)
  full <- one_point(Inf)
  boot_sb <- do.call(cbind, lapply(pts, function(p) cov_sb(p$boot)))   # n_boot x grid
  q <- function(v) { v <- v[is.finite(v)]; if (length(v) < 10) c(NA_real_, NA_real_) else unname(quantile(v, c(0.025, 0.975))) }
  curve <- lapply(seq_along(grid), function(i) {
    ci <- q(cov_sb(pts[[i]]$boot))
    list(n_per_half = grid[i], sample = 2 * grid[i], players = pts[[i]]$players,
         r = pts[[i]]$r, r_sb = cov_sb(pts[[i]]$r), r_sb_lo = ci[1], r_sb_hi = ci[2])
  })
  r_sb <- vapply(curve, function(p) p$r_sb, numeric(1))
  crossing <- function(bar) {
    pt <- cov_first_cross(grid, r_sb, bar)
    bc <- apply(boot_sb, 1, function(v) cov_first_cross(grid, v, bar))
    qs <- unname(quantile(bc, c(0.025, 0.975), type = 1))
    list(bar = bar, min_sample = if (is.finite(pt)) 2 * pt else NULL,
         lo = if (is.finite(qs[1])) 2 * qs[1] else NULL, hi = if (is.finite(qs[2])) 2 * qs[2] else NULL,
         share_of_resamples_not_reached = mean(!is.finite(bc)))
  }
  full_ci <- q(cov_sb(full$boot))
  list(curve = curve,
       full_season = list(players = full$players, r = full$r, r_sb = cov_sb(full$r), r_sb_lo = full_ci[1], r_sb_hi = full_ci[2]),
       early = crossing(DETERRENCE_EARLY_AT), ranked = crossing(DETERRENCE_RANK_AT))
}

# Tier of one figure from the player's sample and the two minimums (NULL = never reached).
cov_tier <- function(sample, min_early, min_ranked) {
  if (!is.null(min_ranked) && sample >= min_ranked) return("ranked")
  if (!is.null(min_early) && sample >= min_early) return("early_read")
  "hidden"
}

# ------------------------------------------------------------------------------
# 4. Assemble published figures
# ------------------------------------------------------------------------------
cov_round <- function(x, d) if (is.null(x) || length(x) == 0 || !is.finite(x)) NULL else round(x, d)

# raw: id -> cov_player_raw(); groups: id -> group; rel: stat -> curve. Returns id -> stat -> figure.
cov_publish_figures <- function(raw, groups, rel) {
  ids <- names(raw)
  out <- lapply(ids, function(i) list())
  names(out) <- ids
  for (s in COV_STATS) {
    rl <- rel[[s]]
    samples <- vapply(ids, function(i) raw[[i]][[s]]$sample, numeric(1))
    vals <- vapply(ids, function(i) raw[[i]][[s]]$value, numeric(1))
    tiers <- vapply(samples, cov_tier, character(1), min_early = rl$early$min_sample, min_ranked = rl$ranked$min_sample)
    tiers[!is.finite(vals)] <- "hidden"
    pct <- z <- rank <- n_rk <- rep(NA_real_, length(ids))
    for (g in unique(unlist(groups))) {
      rk <- tiers == "ranked" & unlist(groups[ids]) == g
      if (sum(rk) >= 2) {
        v <- vals[rk]
        pct[rk] <- round(100 * (rank(v, ties.method = "average") - 1) / (length(v) - 1))
        z[rk] <- if (sd(v) > 0) (v - mean(v)) / sd(v) else 0
        rank[rk] <- rank(-v, ties.method = "min")
        n_rk[rk] <- sum(rk)
      }
    }
    d <- COV_DIGITS[[s]]
    for (j in seq_along(ids)) {
      f <- raw[[ids[j]]][[s]]
      shown <- tiers[j] != "hidden"
      rkj <- tiers[j] == "ranked" && is.finite(pct[j])
      out[[ids[j]]][[s]] <- list(
        tier = tiers[j], sample = round(samples[j]), unit = COV_UNIT[[s]],
        value = if (shown) cov_round(f$value, d) else NULL,
        norm = cov_round(f$norm, d),
        difference = if (shown) cov_round(f$difference, d) else NULL,
        min_early_read = rl$early$min_sample, min_ranked = rl$ranked$min_sample,
        percentile = if (rkj) cov_round(pct[j], 0) else NULL,
        z = if (rkj) cov_round(z[j], 2) else NULL,
        rank = if (rkj) as.integer(rank[j]) else NULL,
        ranked_players = if (rkj) as.integer(n_rk[j]) else NULL)
    }
  }
  out
}

COV_LIMITS <- c(
  "Which defender a target counts against is Pro Football Reference's charting judgment, one service's call; no second source checks it.",
  "Pass snaps are estimated: the player's defensive snaps times the share of that game's opponent plays that were dropbacks. No source the site loads counts coverage snaps.",
  "Figures describe passes against this defense while he was on the field; they do not show why (scheme, assignment, pass rush and the receivers he faced are not adjusted for).",
  "The norm is every corner (or every safety) this season, pooled.")

# ------------------------------------------------------------------------------
# 5. Stage entry point
# ------------------------------------------------------------------------------
cov_load_inputs <- function(season) {
  if (!file.exists(CACHE_DNA_PBP)) stop(sprintf("Current-season play-by-play cache missing: %s (Stage 14.1 refreshes it).", CACHE_DNA_PBP))
  if (!file.exists(CACHE_SNAP_COUNTS)) stop(sprintf("Snap count cache missing: %s (daily_ingest.R refreshes it).", CACHE_SNAP_COUNTS))
  if (!file.exists(CACHE_LEADERS_PLAYERS)) stop(sprintf("Players table cache missing: %s (Stage 14.4b refreshes it).", CACHE_LEADERS_PLAYERS))
  if (!requireNamespace("nflreadr", quietly = TRUE)) stop("build_coverage_defenders: nflreadr is not installed")
  pfr <- tryCatch(as.data.frame(nflreadr::load_pfr_advstats(seasons = season, stat_type = "def", summary_level = "week")),
                  error = function(e) stop(sprintf("Pro Football Reference defense stats for %d could not be fetched: %s", season, conditionMessage(e))))
  list(pbp = as.data.frame(readRDS(CACHE_DNA_PBP)), snaps = as.data.frame(readRDS(CACHE_SNAP_COUNTS)),
       players = as.data.frame(readRDS(CACHE_LEADERS_PLAYERS)), pfr_def = pfr)
}

run_build_coverage_defenders <- function(inputs = NULL, out_dir = NULL, n_boot = NULL, season = NULL) {
  if (!exists("NFL_TEAMS") || !exists("COVERAGE_SEED")) source("config.R")
  out_dir <- if (is.null(out_dir)) WEB_COVERAGE_DIR else out_dir
  index_path <- file.path(out_dir, basename(WEB_JSON_COVERAGE_INDEX))
  n_boot <- if (is.null(n_boot)) COVERAGE_N_BOOT else n_boot
  season <- if (is.null(season)) as.integer(CURRENT_SEASON) else as.integer(season)
  cat(sprintf(">>> [COVERAGE DEFENDERS] season %d, %d bootstrap resamples\n", season, n_boot))
  inp <- if (is.null(inputs)) cov_load_inputs(season) else inputs
  if (is.null(inp$pfr_def) || !nrow(inp$pfr_def)) stop(sprintf("No Pro Football Reference defense rows for %d.", season))

  games <- cov_prepare(inp$pfr_def, inp$snaps, inp$players, inp$pbp, season)
  if (!nrow(games)) stop(sprintf("No corner or safety snaps for season %d.", season))
  dropped <- attr(games, "dropped")
  pl_ids <- unique(games$pfr_player_id)
  linked <- unique(games$pfr_player_id[!is.na(games$gsis_id)])
  match_rate <- length(linked) / length(pl_ids)
  if (match_rate < COVERAGE_MIN_ID_MATCH_RATE) {
    stop(sprintf("pfr_id -> gsis_id link rate %.3f is below COVERAGE_MIN_ID_MATCH_RATE %.2f; not writing.", match_rate, COVERAGE_MIN_ID_MATCH_RATE))
  }

  norms <- cov_norms(games)
  groups <- tapply(games$group, games$pfr_player_id, function(x) x[1])
  groups <- as.list(groups)
  by_player <- split(games, games$pfr_player_id)
  raw <- lapply(names(by_player), function(i) cov_player_raw(by_player[[i]], norms[[groups[[i]]]]))
  names(raw) <- names(by_player)

  # Reliability curves: player-block bootstrap weights shared by every curve.
  halves <- cov_halves(games)
  set.seed(COVERAGE_SEED)
  np <- length(halves)
  W <- matrix(0, np, n_boot)
  for (b in seq_len(n_boot)) W[, b] <- tabulate(sample.int(np, np, replace = TRUE), np)
  rel <- list()
  for (s in COV_STATS) {
    grid <- if (s == "targets_per_100_pass_snaps") COVERAGE_GRID_PASS_SNAPS else COVERAGE_GRID_TARGETS
    rel[[s]] <- c(list(measure_id = s, stat = s, unit = COV_UNIT[[s]]),
                  cov_reliability_curve(halves, groups, norms, s, grid, COVERAGE_MIN_PLAYERS_PER_POINT, W))
  }
  figs <- cov_publish_figures(raw, groups, rel)

  generated_at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  through_week <- max(games$week)
  norms_json <- lapply(names(norms), function(g) c(list(group = g, players = length(unique(games$pfr_player_id[games$group == g]))),
                                                   lapply(setNames(COV_STATS, COV_STATS), function(s) cov_round(norms[[g]][[s]], COV_DIGITS[[s]]))))
  minimums <- lapply(unname(rel), function(r) list(
    measure_id = r$measure_id, stat = r$stat, unit = r$unit, status = "proposed",
    full_season = list(players = r$full_season$players, r = cov_round(r$full_season$r, 3), r_sb = cov_round(r$full_season$r_sb, 3),
                       r_sb_lo = cov_round(r$full_season$r_sb_lo, 3), r_sb_hi = cov_round(r$full_season$r_sb_hi, 3)),
    min_early_read = r$early$min_sample, min_early_read_interval = c(r$early$lo, r$early$hi),
    early_read_not_reached_share = round(r$early$share_of_resamples_not_reached, 3),
    min_ranked = r$ranked$min_sample, min_ranked_interval = c(r$ranked$lo, r$ranked$hi),
    ranked_not_reached_share = round(r$ranked$share_of_resamples_not_reached, 3),
    curve = lapply(r$curve, function(p) list(n_per_half = p$n_per_half, sample = p$sample, players = p$players,
                                             r = cov_round(p$r, 3), r_sb = cov_round(p$r_sb, 3),
                                             r_sb_lo = cov_round(p$r_sb_lo, 3), r_sb_hi = cov_round(p$r_sb_hi, 3)))))

  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  # Shared atomic write (R/atomic_write.R, NFL_analytics#416): checked rename, close
  # warnings are errors, and the file must parse as JSON before it replaces the old one.
  write_json_file <- function(x, path) {
    write_lines_atomic(toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA, pretty = FALSE),
                       path, useBytes = TRUE)
  }
  ids <- sort(linked)
  existing <- sub("[.]json$", "", list.files(out_dir, pattern = "^[0-9]{2}-[0-9]+[.]json$"))
  out_gsis <- vapply(ids, function(i) games$gsis_id[match(i, games$pfr_player_id)], character(1))
  stale <- setdiff(existing, out_gsis)
  if (length(stale)) unlink(file.path(out_dir, paste0(stale, ".json")))

  index_rows <- list()
  for (j in seq_along(ids)) {
    pid <- ids[j]; g <- by_player[[pid]]; last <- g[nrow(g), ]; f <- figs[[pid]]
    payload <- list(
      schema_version = "1.0", generated_at = generated_at, season = season, through_week = through_week,
      issue = "front-office#341",
      player_id = last$gsis_id, pfr_player_id = pid, player_name = last$player, team = last$team,
      position = groups[[pid]],
      games = nrow(g), defense_snaps = sum(g$defense_snaps),
      pass_snaps_estimated = round(sum(g$pass_snaps, na.rm = TRUE)),
      targets = sum(g$targets, na.rm = TRUE),
      figures = f,
      norm = norms_json[[match(groups[[pid]], names(norms))]],
      limits = COV_LIMITS)
    write_json_file(payload, file.path(out_dir, paste0(last$gsis_id, ".json")))
    index_rows[[j]] <- list(player_id = last$gsis_id, player_name = last$player, team = last$team, position = groups[[pid]],
                            games = nrow(g), pass_snaps_estimated = payload$pass_snaps_estimated, targets = payload$targets,
                            tiers = lapply(setNames(COV_STATS, COV_STATS), function(s) f[[s]]$tier))
  }
  ord <- order(vapply(index_rows, `[[`, "", "team"), vapply(index_rows, `[[`, "", "position"),
               -vapply(index_rows, `[[`, 0, "pass_snaps_estimated"), vapply(index_rows, `[[`, "", "player_name"))
  index_rows <- index_rows[ord]
  tier_counts <- lapply(setNames(COV_STATS, COV_STATS), function(s) {
    t <- vapply(index_rows, function(r) r$tiers[[s]], "")
    list(ranked = sum(t == "ranked"), early_read = sum(t == "early_read"), hidden = sum(t == "hidden"))
  })

  index <- list(
    schema_version = "1.0", generated_at = generated_at, season = season, through_week = through_week,
    source = "Pro Football Reference weekly advanced defense stats (nflreadr::load_pfr_advstats, stat_type def), nflverse snap counts and play-by-play; current regular season only",
    issue = "front-office#341",
    method = list(
      players = "corners and safeties (snap-count position; a generic DB takes the nflverse players table position) with a defensive snap this regular season",
      charting = "targets, completions and yards allowed are Pro Football Reference's charting: which defender a target counts against is one service's judgment",
      pass_snaps = "estimated defensive snaps on pass plays: defensive snaps x the share of that game's opponent plays (pass or run) that were dropbacks; no coverage-snap count is available",
      targets_per_100_pass_snaps = "100 x targets / estimated pass snaps",
      completion_rate = "100 x completions allowed / targets",
      yards_per_target = "yards allowed / targets (an empty yards field with no completion is 0)",
      norm = "pooled figure of every player in the same group (corners or safeties) this season; difference = player figure minus norm",
      reliability = sprintf("split-half method of tools/leader_reliability_study.R (NFL_analytics#229, NBA_analytics#253) on the current season across corners and safeties: odd/even games, first n units per half as the shortest run of whole games reaching n, Pearson of the difference from the position norm across players (>= %d per point), Spearman-Brown to 2n; minimum = first grid point reaching the bar", COVERAGE_MIN_PLAYERS_PER_POINT),
      tier_rule = list(ranked_at = DETERRENCE_RANK_AT, early_read_at = DETERRENCE_EARLY_AT,
                       note = "ranked: the sample reaches the 0.7 minimum (percentile, z-score, rank among ranked players of the same position); early_read: the sample reaches the 0.5 minimum (shown grayed, unranked); hidden: below the minimum or the curve never reached the bar, value withheld"),
      percentile = "among ranked players of the same position for that figure; 100 = highest",
      dropped = dropped,
      id_link_rate = round(match_rate, 4)),
    limits = COV_LIMITS,
    minimums_status = "proposed: computed by the split-half method, awaiting owner confirmation",
    minimums = minimums,
    reliability_settings = list(min_players_per_point = COVERAGE_MIN_PLAYERS_PER_POINT, n_boot = n_boot, seed = COVERAGE_SEED,
                                grid_pass_snaps_per_half = COVERAGE_GRID_PASS_SNAPS, grid_targets_per_half = COVERAGE_GRID_TARGETS),
    norms = norms_json,
    tier_counts = tier_counts,
    players = index_rows)
  write_json_file(index, index_path)
  cat(sprintf(">>> [COVERAGE DEFENDERS] wrote %d player files and %s\n", length(ids), index_path))
  for (m in minimums) cat(sprintf("    %s: full-season split-half %s; early-read minimum %s, ranked minimum %s (%s)\n", m$measure_id,
                                  if (is.null(m$full_season$r_sb)) "n/a" else m$full_season$r_sb,
                                  if (is.null(m$min_early_read)) "not reached" else m$min_early_read,
                                  if (is.null(m$min_ranked)) "not reached" else m$min_ranked, m$unit))
  invisible(index)
}
