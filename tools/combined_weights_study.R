# ==============================================================================
# tools/combined_weights_study.R - NBA Momentum Board combined-score weights
# study (NBA_analytics#252, Part 2)
#
# Research only; NOT wired into run_full_pipeline.R or build_momentum_dataset.R.
# Changes no config.R values and no Momentum Board windows.
#
# Reuses Part B (`blend_eval` / `simplex_grid` / `zdate` / `net10_beyond_elo`)
# from tools/momentum_measures_study.R and the LOSO + team-season block
# bootstrap from tools/rolling_window_study.R.
#
# Usage:
#   Rscript tools/combined_weights_study.R
#   CWS_N_BOOT=200 Rscript tools/combined_weights_study.R   # smoke test only
# ==============================================================================

STUDY_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  start <- if (length(f)) dirname(normalizePath(f[1], winslash = "/", mustWork = FALSE)) else getwd()
  root <- start
  while (!file.exists(file.path(root, "config.R"))) {
    parent <- dirname(root)
    if (identical(parent, root)) stop("combined_weights_study.R: cannot find config.R at or above ", start)
    root <- parent
  }
  normalizePath(root, winslash = "/")
})
setwd(STUDY_ROOT)

suppressPackageStartupMessages({
  library(dplyr); library(jsonlite)
})

source(file.path(STUDY_ROOT, "config.R"))
source(file.path(STUDY_ROOT, "R", "elo.R"))
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
source(file.path(STUDY_ROOT, "build_momentum_dataset.R"))
Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")

t_start <- Sys.time()
elapsed <- function() as.numeric(difftime(Sys.time(), t_start, units = "mins"))
say <- function(...) cat(sprintf("[%5.1f min] ", elapsed()), sprintf(...), "\n", sep = "")

# ------------------------------------------------------------------------------
# 0. Settings
# ------------------------------------------------------------------------------
STUDY_SEED   <- 20261129L
N_BOOT       <- as.integer(Sys.getenv("CWS_N_BOOT", "2000"))
GRID_STEP    <- 0.05
DATA_FIRST   <- 2019L
DATA_LAST    <- 2026L
HIST_SEASONS <- 2020L:2026L   # 2019-20 to 2025-26; 2018-19 seeds Elo; 2026-27 excluded
WINDOWS      <- c(5L, 10L, 18L)
BOARD_MIN_Z_TEAMS <- 10L

NBA_FRANCHISES <- c(
  "ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
  "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
  "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS"
)

season_name <- function(s) sprintf("%d-%02d", s - 1L, s %% 100L)
q95 <- function(x) unname(stats::quantile(x, c(0.025, 0.975), na.rm = TRUE))

# ------------------------------------------------------------------------------
# 1. Load box_scores_cache.rds & build panels (matching build_momentum_dataset.R)
# ------------------------------------------------------------------------------
if (!file.exists(CACHE_TEAM_BOX)) stop("Missing box_scores_cache.rds at ", CACHE_TEAM_BOX)
RAW_BS <- as.data.frame(readRDS(CACHE_TEAM_BOX), stringsAsFactors = FALSE)
RAW_BS$game_date <- as.Date(RAW_BS$game_date)
BS <- RAW_BS[RAW_BS$season >= DATA_FIRST & RAW_BS$season <= DATA_LAST, , drop = FALSE]
if ("total_turnovers" %in% names(BS) && "turnovers" %in% names(BS)) {
  miss_tov <- is.na(BS$total_turnovers) & !is.na(BS$turnovers)
  BS$total_turnovers[miss_tov] <- BS$turnovers[miss_tov]
}
ALL_TB <- normalise_team_box(BS)
ALL_TB$season <- as.integer(BS$season)
ALL_TB$season_type <- as.integer(BS$season_type)
ALL_TB <- ALL_TB[ALL_TB$team %in% NBA_FRANCHISES & ALL_TB$opp %in% NBA_FRANCHISES, , drop = FALSE]

say("Building 2019-2026 panels via R/elo.R & build_momentum_dataset.R")
elo_seed <- NULL
PANELS <- list()
for (s in DATA_FIRST:DATA_LAST) {
  tb_elo <- ALL_TB[ALL_TB$season == s & ALL_TB$season_type %in% c(2L, 3L, 5L), , drop = FALSE]
  p_elo <- build_team_game_panel(tb_elo)
  played_s <- elo_run_games(elo_games_from_panel(p_elo), seed = elo_seed)
  elo_seed <- elo_carry_over(attr(played_s, "final"))

  tb_reg <- ALL_TB[ALL_TB$season == s & ALL_TB$season_type == 2L, , drop = FALSE]
  p_reg <- build_team_game_panel(tb_reg)
  p_reg$season <- s
  p_reg <- attach_schedule_context(p_reg)
  p_reg <- attach_elo(p_reg, played_s)
  PANELS[[as.character(s)]] <- p_reg
}

# ------------------------------------------------------------------------------
# 2. Build TG (targets & baseline covariates) and date-indexed z-scores
# ------------------------------------------------------------------------------
lead_in_team <- function(x, team, i) ave(x, team, FUN = function(v) {
  n <- length(v); if (i >= n) rep(NA_real_, n) else c(v[(i + 1L):n], rep(NA_real_, i))
})

season_rows <- function(p) {
  p$home_sign <- ifelse(p$neutral, 0, ifelse(p$home, 1, -1))
  oi <- match(paste(p$game_id, p$opp), paste(p$game_id, p$team))
  out <- data.frame(
    season = p$season, team = p$team, game_id = p$game_id, game_date = p$game_date,
    k = p$game_index, elo_c = p$elo_post - ELO_MEAN,
    stringsAsFactors = FALSE
  )
  cs <- function(x) ave(x, p$team, FUN = cumsum)
  out$snet <- 100 * (cs(p$pts) - cs(p$opp_pts)) / cs(p$poss)

  # Primary target (#245): mean of (margin - elo_exp_margin) over next 10 games
  acc_m <- 0
  for (i in 1:10) {
    m  <- lead_in_team(p$margin, p$team, i)
    oe <- lead_in_team(p$opp_elo_pre, p$team, i)
    hs <- lead_in_team(p$home_sign, p$team, i)
    d  <- p$elo_post - oe + hs * ELO_HOME_ADV
    acc_m <- acc_m + m - d / ELO_POINTS_PER_MARGIN_POINT
  }
  out$net10_beyond_elo <- acc_m / 10

  # Secondary target (Part 1): next-game margin beyond Elo (k+1)
  m1  <- lead_in_team(p$margin, p$team, 1L)
  oe1 <- lead_in_team(p$opp_elo_pre, p$team, 1L)
  hs1 <- lead_in_team(p$home_sign, p$team, 1L)
  out$next1_beyond_elo <- m1 - (p$elo_post - oe1 + hs1 * ELO_HOME_ADV) / ELO_POINTS_PER_MARGIN_POINT
  out
}

TG <- do.call(rbind, lapply(PANELS[as.character(HIST_SEASONS)], season_rows))
rownames(TG) <- NULL
TG$block <- paste(TG$season, TG$team)
NTG <- nrow(TG)

# Date-indexed cross-team z-scoring (matching momentum_measures_study.R)
ZIDX <- list()
for (s in HIST_SEASONS) {
  r <- which(TG$season == s)
  dates <- sort(unique(TG$game_date[r]))
  teams <- sort(unique(TG$team[r]))
  LR <- matrix(NA_integer_, length(dates), length(teams))
  for (tm in seq_along(teams)) {
    rr <- r[TG$team[r] == teams[tm]]
    pos <- findInterval(as.numeric(dates), as.numeric(TG$game_date[rr]))
    LR[pos > 0, tm] <- rr[pos[pos > 0]]
  }
  on_date <- split(r, factor(match(TG$game_date[r], dates), levels = seq_along(dates)))
  ZIDX[[as.character(s)]] <- list(dates = dates, LR = LR, on_date = on_date)
}

zdate <- function(M, min_teams) {
  Z <- matrix(NA_real_, nrow(M), ncol(M), dimnames = list(NULL, colnames(M)))
  for (zi in ZIDX) for (di in seq_along(zi$dates)) {
    lr <- zi$LR[di, ]; lr <- lr[!is.na(lr)]
    X <- M[lr, , drop = FALSE]; ok <- !is.na(X); cnt <- colSums(ok); X[!ok] <- 0
    mu <- colSums(X) / cnt
    sdv <- sqrt(pmax((colSums(X^2) - cnt * mu^2) / (cnt - 1), 0))
    bad <- cnt < min_teams
    den <- ifelse(is.na(sdv) | sdv < 1e-9, Inf, sdv)
    rows <- zi$on_date[[di]]
    if (length(rows)) {
      Y <- sweep(sweep(M[rows, , drop = FALSE], 2, mu), 2, den, "/")
      Y[, bad] <- NA_real_
      Z[rows, ] <- Y
    }
  }
  Z
}

say("Computing board components (form, trend, elo) for windows 5, 10, 18")
BOARD <- list()
for (w in WINDOWS) {
  raw <- matrix(NA_real_, NTG, 3, dimnames = list(NULL, c("form", "trend", "elo")))
  for (s in HIST_SEASONS) {
    st <- window_states(PANELS[[as.character(s)]], w)
    r <- which(TG$season == s)
    ix <- match(paste(TG$team[r], TG$k[r]), paste(st$team, st$game_index))
    st <- st[ix, ]
    raw[r, "form"]  <- ifelse(st$ranked, st$adj_form, NA_real_)
    raw[r, "trend"] <- ifelse(st$ranked, st$net_change, NA_real_)
    raw[r, "elo"]   <- ifelse(st$ranked, st$elo_change_window, NA_real_)
  }
  BOARD[[as.character(w)]] <- zdate(raw, BOARD_MIN_Z_TEAMS)
}

CURRENT_W3 <- COMBINED_WEIGHTS[c("form", "trend", "elo")] / sum(COMBINED_WEIGHTS[c("form", "trend", "elo")])

# ------------------------------------------------------------------------------
# 3. Simplex grid & Part B blend_eval (reused from momentum_measures_study.R)
# ------------------------------------------------------------------------------
simplex_grid <- function(comps, step = GRID_STEP) {
  m <- round(1 / step); k <- length(comps)
  g <- as.matrix(expand.grid(rep(list(0:m), k - 1L)))
  g <- g[rowSums(g) <= m, , drop = FALSE]
  g <- cbind(g, m - rowSums(g)) / m
  colnames(g) <- comps; rownames(g) <- NULL
  g
}
G3 <- simplex_grid(c("form", "trend", "elo"))
stopifnot(nrow(G3) == 231L)

BLOCK_LEVELS <- sort(unique(TG$block))
NB <- length(BLOCK_LEVELS)
set.seed(STUDY_SEED)
BOOT_C <- t(apply(matrix(sample.int(NB, NB * N_BOOT, replace = TRUE), nrow = N_BOOT), 1, tabulate, nbins = NB))

block_sums <- function(M, blk) {
  out <- matrix(0, NB, ncol(M))
  rs <- rowsum(M, blk)
  out[as.integer(rownames(rs)), ] <- rs
  out
}
solve_safe <- function(A, b) tryCatch(solve(A, b), error = function(e) qr.solve(A, b))

blend_eval <- function(tid, rows, Cm_mat, grid, current) {
  ri <- which(rows)
  sea <- TG$season[ri]; y <- TG[[tid]][ri]; blk <- match(TG$block[ri], BLOCK_LEVELS)
  Wall <- rbind(grid, current = current[colnames(grid)])
  G <- nrow(Wall); cur_j <- G; ngrid <- G - 1L
  SSEB <- matrix(0, NB, G); eb2 <- numeric(length(y)); pbo <- numeric(length(y))

  for (s in HIST_SEASONS) {
    Cm <- Cm_mat[ri, , drop = FALSE]
    X <- cbind(1, TG$elo_c[ri], TG$snet[ri], Cm)
    tr <- sea != s; te <- sea == s
    A <- crossprod(X[tr, ]); cv <- crossprod(X[tr, ], y[tr])[, 1]
    bb <- solve_safe(A[1:3, 1:3], cv[1:3])
    pbo[te] <- X[te, 1:3] %*% bb
    eb2[te] <- (y[te] - pbo[te])^2
    A3c <- A[1:3, -(1:3), drop = FALSE]
    Acc <- A[-(1:3), -(1:3), drop = FALSE]
    cc  <- cv[-(1:3)]
    B <- vapply(seq_len(G), function(g) {
      w <- Wall[g, ]; a34 <- A3c %*% w
      Aw <- rbind(cbind(A[1:3, 1:3], a34), c(a34, as.numeric(t(w) %*% Acc %*% w)))
      solve_safe(Aw, c(cv[1:3], sum(w * cc)))
    }, numeric(4))
    S <- Cm[te, , drop = FALSE] %*% t(Wall)
    E <- y[te] - X[te, 1:3] %*% B[1:3, , drop = FALSE] - sweep(S, 2, B[4, ], "*")
    SSEB <- SSEB + block_sums(E^2, blk[te])
  }

  SB <- block_sums(cbind(1, y, y^2, eb2), blk)
  sst_pt <- sum(SB[, 3]) - sum(SB[, 2])^2 / sum(SB[, 1])
  gain <- (sum(SB[, 4]) - colSums(SSEB)) / sst_pt
  BS <- BOOT_C %*% SB
  sst_b <- BS[, 3] - BS[, 2]^2 / BS[, 1]
  GB <- (BS[, 4] - BOOT_C %*% SSEB) / sst_b

  best_j <- which.max(gain[seq_len(ngrid)])
  dbest <- GB[, best_j] - GB[, seq_len(ngrid)]
  flat <- sum(apply(dbest, 2, function(x) stats::quantile(x, 0.025) <= 0))
  d_bc <- GB[, best_j] - GB[, cur_j]

  bseason <- as.integer(sub(" .*", "", BLOCK_LEVELS))
  sel_blk <- numeric(NB); chosen <- list()
  for (s in HIST_SEASONS) {
    o <- bseason != s
    j <- which.min(colSums(SSEB[o, seq_len(ngrid), drop = FALSE]))
    sel_blk[!o] <- SSEB[!o, j]
    chosen[[season_name(s)]] <- Wall[j, ]
  }
  g_sel <- (sum(SB[, 4]) - sum(sel_blk)) / sst_pt
  GSEL <- (BS[, 4] - BOOT_C %*% sel_blk) / sst_b
  d_sc <- GSEL - GB[, cur_j]

  list(
    target = tid, rows = length(y),
    current_weights = current[colnames(grid)],
    current_r2_gain = gain[cur_j],
    best_weights = Wall[best_j, ],
    best_r2_gain = gain[best_j],
    best_vs_current = c(delta = gain[best_j] - gain[cur_j], ci_lo = q95(d_bc)[1], ci_hi = q95(d_bc)[2]),
    flatness = c(within_ci_of_best = flat, of = ngrid),
    nested = list(
      chosen = chosen,
      r2_gain = g_sel,
      vs_current = c(delta = g_sel - gain[cur_j], ci_lo = q95(d_sc)[1], ci_hi = q95(d_sc)[2])
    ),
    .SSEB = SSEB, .SB = SB, .GB = GB, .GB_best = GB[, best_j], .GSEL = GSEL, .GB_cur = GB[, cur_j]
  )
}
strip <- function(x) x[!grepl("^\\.", names(x))]

# ------------------------------------------------------------------------------
# 4. Run per-window and shared-vs-separate comparison
# ------------------------------------------------------------------------------
TARGETS <- c("net10_beyond_elo", "next1_beyond_elo")
RESULTS <- list()
SHARED_VS_SEP <- list()

for (tid in TARGETS) {
  say("Evaluating target: %s", tid)
  RESULTS[[tid]] <- list()
  for (w in WINDOWS) {
    Bz <- BOARD[[as.character(w)]]
    rows_w <- !is.na(TG$elo_c) & !is.na(TG$snet) & !is.na(TG[[tid]]) & stats::complete.cases(Bz)
    RESULTS[[tid]][[paste0("w", w)]] <- blend_eval(tid, rows_w, Bz, G3, CURRENT_W3)
  }

  # Shared-vs-separate comparison on common rows where all three windows exist
  rows_all <- !is.na(TG$elo_c) & !is.na(TG$snet) & !is.na(TG[[tid]]) &
    stats::complete.cases(BOARD[["5"]]) & stats::complete.cases(BOARD[["10"]]) & stats::complete.cases(BOARD[["18"]])
  common <- lapply(WINDOWS, function(w) blend_eval(tid, rows_all, BOARD[[as.character(w)]], G3, CURRENT_W3))
  names(common) <- paste0("w", WINDOWS)

  # Average gain across the 3 windows for each fixed weighting on common rows
  avg_SSEB <- (common$w5$.SSEB + common$w10$.SSEB + common$w18$.SSEB) / 3
  SB_c <- common$w5$.SB
  sst_pt_c <- sum(SB_c[, 3]) - sum(SB_c[, 2])^2 / sum(SB_c[, 1])
  BS_c <- BOOT_C %*% SB_c; sst_b_c <- BS_c[, 3] - BS_c[, 2]^2 / BS_c[, 1]
  shared_gain <- (sum(SB_c[, 4]) - colSums(avg_SSEB)) / sst_pt_c
  ngrid <- nrow(G3)
  shared_j <- which.max(shared_gain[seq_len(ngrid)])
  GB_shared <- (BS_c[, 4] - BOOT_C %*% avg_SSEB[, shared_j]) / sst_b_c
  GB_sep_best <- (common$w5$.GB_best + common$w10$.GB_best + common$w18$.GB_best) / 3
  sep_best_pt <- mean(c(common$w5$best_r2_gain, common$w10$best_r2_gain, common$w18$best_r2_gain))
  d_sep_shared <- GB_sep_best - GB_shared

  # Also nested shared vs nested separate on common rows
  bseason <- as.integer(sub(" .*", "", BLOCK_LEVELS))
  sel_shared_SSEB <- numeric(NB)
  for (s in HIST_SEASONS) {
    o <- bseason != s
    j <- which.min(colSums(avg_SSEB[o, seq_len(ngrid), drop = FALSE]))
    sel_shared_SSEB[!o] <- avg_SSEB[!o, j]
  }
  nested_shared_pt <- (sum(SB_c[, 4]) - sum(sel_shared_SSEB)) / sst_pt_c
  GB_nested_shared <- (BS_c[, 4] - BOOT_C %*% sel_shared_SSEB) / sst_b_c
  nested_sep_pt <- mean(c(common$w5$nested$r2_gain, common$w10$nested$r2_gain, common$w18$nested$r2_gain))
  GB_nested_sep <- (common$w5$.GSEL + common$w10$.GSEL + common$w18$.GSEL) / 3
  d_nested_sep_shared <- GB_nested_sep - GB_nested_shared

  SHARED_VS_SEP[[tid]] <- list(
    common_rows = sum(rows_all),
    shared_best_weights = G3[shared_j, ],
    shared_best_mean_r2_gain = shared_gain[shared_j],
    separate_best_mean_r2_gain = sep_best_pt,
    separate_minus_shared_best = c(delta = sep_best_pt - shared_gain[shared_j],
                                   ci_lo = q95(d_sep_shared)[1], ci_hi = q95(d_sep_shared)[2]),
    nested_shared_mean_r2_gain = nested_shared_pt,
    nested_separate_mean_r2_gain = nested_sep_pt,
    nested_separate_minus_shared = c(delta = nested_sep_pt - nested_shared_pt,
                                     ci_lo = q95(d_nested_sep_shared)[1], ci_hi = q95(d_nested_sep_shared)[2])
  )
}

# ------------------------------------------------------------------------------
# 5. Save JSON
# ------------------------------------------------------------------------------
src_sha <- tryCatch(trimws(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                    error = function(e) NA_character_)
runtime_min <- round(elapsed(), 2)

out_dir <- file.path(STUDY_ROOT, "docs", "research")
if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
json_path <- file.path(out_dir, "combined_weights_study_results.json")

clean_results <- lapply(RESULTS, function(by_w) lapply(by_w, strip))
out_obj <- list(
  meta = list(
    issue = "NBA_analytics#252",
    part = "Part 2: combined-score weights study",
    source_commit_sha = src_sha,
    runtime_minutes = runtime_min,
    seed = STUDY_SEED,
    n_boot = N_BOOT,
    grid_step = GRID_STEP,
    grid_points = nrow(G3),
    windows = WINDOWS,
    seasons_held_out = HIST_SEASONS,
    elo_seed_season = DATA_FIRST,
    excluded_season = 2027L,
    current_weights_4 = COMBINED_WEIGHTS,
    current_weights_3_rescaled = CURRENT_W3,
    residual_note = "Residual component exists only for 2026-27 (LOGGED_PREGAME), so it cannot be fitted on 2019-20 to 2025-26."
  ),
  results = clean_results,
  shared_vs_separate = SHARED_VS_SEP
)

writeLines(jsonlite::toJSON(out_obj, auto_unbox = TRUE, pretty = TRUE, digits = 6), json_path)
say("Wrote %s (runtime %.2f min)", json_path, runtime_min)

cat("\n=== PRIMARY TARGET (net10_beyond_elo) ===\n")
for (w in WINDOWS) {
  r <- clean_results$net10_beyond_elo[[paste0("w", w)]]
  cat(sprintf("w=%2d (n=%d): cur=%.5f | best=(%.2f/%.2f/%.2f) %.5f [delta=%.5f, 95%% %.5f..%.5f] | flat=%d/%d | nested=%.5f [delta=%.5f, 95%% %.5f..%.5f]\n",
              w, r$rows, r$current_r2_gain, r$best_weights["form"], r$best_weights["trend"], r$best_weights["elo"],
              r$best_r2_gain, r$best_vs_current["delta"], r$best_vs_current["ci_lo"], r$best_vs_current["ci_hi"],
              r$flatness["within_ci_of_best"], r$flatness["of"],
              r$nested$r2_gain, r$nested$vs_current["delta"], r$nested$vs_current["ci_lo"], r$nested$vs_current["ci_hi"]))
}
