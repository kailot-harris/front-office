# ==============================================================================
# tools/rolling_window_study.R - NBA rolling-window & season-boundary study
# (NBA_analytics#252, Part 1)
#
# Research only; NOT wired into run_full_pipeline.R or build_momentum_dataset.R.
# Changes no config.R values and no Momentum Board windows.
#
# Two arms (mirroring NFL_analytics#228):
#   Arm A (Replication): literal rerun of the `rolling-window-expt` chunk from
#     `NBA_Analysis_Project - Original -no Llm.Rmd` (ranger, 300 trees, k=3..25,
#     trained on season < 2026, tested on season == 2026; 2027 excluded as
#     partial). Adds fixed seeds and 2,000-draw game-bootstrap 95% CIs, plus
#     extra comparison rows for `reset`, `mean_regress`, and `decay`.
#   Arm B (Stronger): leave-one-season-out (LOSO) over 2020-2026 (2019 seeds
#     Elo and carried windows; 2027 excluded), regular season only
#     (season_type == 2, matching build_momentum_dataset.R). Windows k = 1..25
#     plus season-to-date ("std") under `reset`, `mean_regress`, and `decay`.
#     Primary feature: exact Momentum Board form measure (`adj_net` from
#     build_momentum_dataset.R::attach_elo() / attach_schedule_context() /
#     build_team_game_panel(), with pregame Elo from R/elo.R). Comparison
#     feature: opponent-adjusted point margin. Targets: next-game margin and
#     next-game win, each raw and beyond Elo. Team-season block bootstrap 95%
#     intervals (N_BOOT = 2000). Selection rule: shortest window inside the 95%
#     interval of the best window's score.
#
# Usage:
#   Rscript tools/rolling_window_study.R
#   RWS_N_BOOT=200 Rscript tools/rolling_window_study.R   # smoke test only
# ==============================================================================

STUDY_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  start <- if (length(f)) dirname(normalizePath(f[1], winslash = "/", mustWork = FALSE)) else getwd()
  root <- start
  while (!file.exists(file.path(root, "config.R"))) {
    parent <- dirname(root)
    if (identical(parent, root)) stop("rolling_window_study.R: cannot find config.R at or above ", start)
    root <- parent
  }
  normalizePath(root, winslash = "/")
})
setwd(STUDY_ROOT)

suppressPackageStartupMessages({
  library(dplyr); library(tidyr); library(stringr); library(slider); library(jsonlite)
  library(recipes); library(parsnip); library(workflows); library(yardstick)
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
STUDY_SEED      <- 20261129L
N_BOOT          <- as.integer(Sys.getenv("RWS_N_BOOT", "2000"))
DATA_FIRST      <- 2019L
DATA_LAST       <- 2026L               # 2027 excluded (partial in-progress season)
HIST_SEASONS    <- 2020L:2026L         # 2019 seeds Elo & carried windows
REP_TEST_SEASON <- 2026L               # last complete season
KS_A            <- 3L:25L
KS_B            <- 1L:25L
WINDOWS_B       <- c(as.character(KS_B), "std")
METHODS         <- c("reset", "mean_regress", "decay")
REP_VARIANTS    <- c("literal", METHODS)
REGRESS_KEEP    <- 0.5
DECAY_BASE      <- 0.5
MIN_ROWS        <- 200L

NBA_FRANCHISES <- c(
  "ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
  "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
  "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS"
)

# ------------------------------------------------------------------------------
# 1. Load box_scores_cache.rds
# ------------------------------------------------------------------------------
if (!file.exists(CACHE_TEAM_BOX)) stop("Missing box_scores_cache.rds at ", CACHE_TEAM_BOX)
RAW_BS <- as.data.frame(readRDS(CACHE_TEAM_BOX), stringsAsFactors = FALSE)
RAW_BS$game_date <- as.Date(RAW_BS$game_date)
BS_THROUGH_2026 <- RAW_BS[RAW_BS$season >= DATA_FIRST & RAW_BS$season <= DATA_LAST, , drop = FALSE]
say("Loaded box_scores_cache.rds: %d rows in %d-%d (%d rows in 2027 excluded)",
    nrow(BS_THROUGH_2026), DATA_FIRST, DATA_LAST, sum(RAW_BS$season > DATA_LAST))

# ------------------------------------------------------------------------------
# 2. Arm A: Replication of the original Rmd `rolling-window-expt` chunk
# ------------------------------------------------------------------------------
say("Arm A: replication (%d variants x %d windows, ranger 300 trees)", length(REP_VARIANTS), length(KS_A))

# Helper for computing season-boundary window means on a vector v grouped by team/season
arm_a_window_vec <- function(v, season, k, variant) {
  n <- length(v)
  out <- rep(NA_real_, n)
  if (variant == "literal") {
    # Exact Rmd rule: slider::slide_dbl(v, mean, .before = k, .after = -1) by team
    return(slider::slide_dbl(v, mean, .before = k, .after = -1))
  }
  avg_by_s <- tapply(v, season, mean, na.rm = TRUE)
  for (i in seq_len(n)) {
    if (i == 1L) next
    idx <- max(1L, i - k):(i - 1L)
    if (variant == "reset") {
      idx <- idx[season[idx] == season[i]]
      if (length(idx) == k && all(!is.na(v[idx]))) out[i] <- mean(v[idx])
    } else if (variant == "mean_regress") {
      vals <- v[idx]
      if (length(vals) == 0L || any(is.na(vals))) next
      d_back <- season[i] - season[idx]
      a <- as.numeric(avg_by_s[as.character(season[idx])])
      reg <- a + (REGRESS_KEEP ^ d_back) * (vals - a)
      out[i] <- mean(reg)
    } else if (variant == "decay") {
      vals <- v[idx]
      if (length(vals) == 0L || any(is.na(vals))) next
      d_back <- season[i] - season[idx]
      w <- DECAY_BASE ^ d_back
      out[i] <- sum(w * vals) / sum(w)
    }
  }
  out
}

prep_arm_a_base <- function(bs) {
  bs %>%
    arrange(team_id, game_date, game_id) %>%
    group_by(team_id) %>%
    mutate(
      efg = (field_goals_made + 0.5 * three_point_field_goals_made) / field_goals_attempted,
      tov = total_turnovers / (field_goals_attempted + 0.44 * free_throws_attempted + total_turnovers),
      ftr = free_throws_attempted / field_goals_attempted,
      ts  = team_score / (2 * (field_goals_attempted + (0.44 * free_throws_attempted))),
      days_rest = as.numeric(game_date - lag(game_date))
    ) %>%
    ungroup()
}
ARM_A_BASE <- prep_arm_a_base(BS_THROUGH_2026)

auc_point <- function(p, y) {
  r <- rank(p); n1 <- sum(y == 1); n0 <- length(y) - n1
  (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}
q95 <- function(x) unname(stats::quantile(x, c(0.025, 0.975), na.rm = TRUE))

run_arm_a_one <- function(k, variant) {
  features <- ARM_A_BASE %>%
    arrange(team_id, game_date, game_id) %>%
    group_by(team_id) %>%
    mutate(
      roll_pts_scored = arm_a_window_vec(team_score, season, k, variant),
      roll_oreb       = arm_a_window_vec(offensive_rebounds, season, k, variant),
      roll_dreb       = arm_a_window_vec(defensive_rebounds, season, k, variant),
      roll_ast        = arm_a_window_vec(assists, season, k, variant),
      roll_stl        = arm_a_window_vec(steals, season, k, variant),
      roll_blk        = arm_a_window_vec(blocks, season, k, variant),
      roll_tov        = arm_a_window_vec(turnovers, season, k, variant),
      roll_efg        = arm_a_window_vec(efg, season, k, variant),
      roll_tovp       = arm_a_window_vec(tov, season, k, variant),
      roll_ftr        = arm_a_window_vec(ftr, season, k, variant),
      roll_ts         = arm_a_window_vec(ts, season, k, variant)
    ) %>%
    ungroup()

  home_df <- features %>%
    filter(team_home_away == "home") %>%
    select(game_id, season, game_date, home_team = team_id, home_win = team_winner,
           home_roll_pts = roll_pts_scored, home_roll_oreb = roll_oreb, home_roll_dreb = roll_dreb,
           home_roll_ast = roll_ast, home_roll_stl = roll_stl, home_roll_blk = roll_blk,
           home_roll_tov = roll_tov, home_roll_efg = roll_efg, home_roll_tovp = roll_tovp,
           home_roll_ftr = roll_ftr, home_roll_ts = roll_ts, home_days_rest = days_rest)

  away_df <- features %>%
    filter(team_home_away == "away") %>%
    select(game_id, away_team = team_id, away_win = team_winner,
           away_roll_pts = roll_pts_scored, away_roll_oreb = roll_oreb, away_roll_dreb = roll_dreb,
           away_roll_ast = roll_ast, away_roll_stl = roll_stl, away_roll_blk = roll_blk,
           away_roll_tov = roll_tov, away_roll_efg = roll_efg, away_roll_tovp = roll_tovp,
           away_roll_ftr = roll_ftr, away_roll_ts = roll_ts, away_days_rest = days_rest)

  model_df <- inner_join(home_df, away_df, by = "game_id") %>%
    mutate(
      target_home_win = factor(if_else(home_win == TRUE, "Win", "Loss"), levels = c("Win", "Loss")),
      diff_roll_pts   = home_roll_pts - away_roll_pts,
      diff_roll_oreb  = home_roll_oreb - away_roll_oreb,
      diff_roll_dreb  = home_roll_dreb - away_roll_dreb,
      diff_rol_treb   = (home_roll_oreb + home_roll_dreb) - (away_roll_oreb + away_roll_dreb),
      diff_roll_ast   = home_roll_ast - away_roll_ast,
      diff_roll_stl   = home_roll_stl - away_roll_stl,
      diff_roll_blk   = home_roll_blk - away_roll_blk,
      diff_roll_tov   = home_roll_tov - away_roll_tov,
      diff_roll_efg   = home_roll_efg - away_roll_efg,
      diff_roll_tovp  = home_roll_tovp - away_roll_tovp,
      diff_roll_ftr   = home_roll_ftr - away_roll_ftr,
      diff_roll_ts    = home_roll_ts - away_roll_ts,
      diff_days_rest  = home_days_rest - away_days_rest
    ) %>%
    drop_na()

  train_data <- model_df %>% filter(season < REP_TEST_SEASON)
  test_data  <- model_df %>% filter(season == REP_TEST_SEASON)

  out <- data.frame(
    variant = variant, window_size = k,
    accuracy = NA_real_, roc_auc = NA_real_, auc_lo = NA_real_, auc_hi = NA_real_, kappa = NA_real_,
    train_games = nrow(train_data), test_games = nrow(test_data),
    stringsAsFactors = FALSE
  )
  if (nrow(test_data) < 20L || nrow(train_data) < 200L) return(out)

  recipe_spec <- recipe(target_home_win ~ ., data = train_data) %>%
    step_rm(game_id, game_date, home_team, away_team, home_win, away_win,
            home_roll_ts, home_roll_ftr, home_roll_efg, away_roll_ts, away_roll_ftr,
            away_roll_efg, home_roll_pts, away_roll_pts, home_roll_tovp, away_roll_tovp) %>%
    step_normalize(all_numeric_predictors())

  rf_spec <- rand_forest(trees = 300, mode = "classification") %>%
    set_engine("ranger", num.threads = 4)
  wf <- workflow() %>% add_recipe(recipe_spec) %>% add_model(rf_spec)

  set.seed(STUDY_SEED + 100L * match(variant, REP_VARIANTS) + k)
  fit_obj <- fit(wf, data = train_data)

  preds <- predict(fit_obj, test_data) %>%
    bind_cols(predict(fit_obj, test_data, type = "prob")) %>%
    bind_cols(test_data["target_home_win"])

  out$accuracy <- preds %>% accuracy(truth = target_home_win, estimate = .pred_class) %>% pull(.estimate)
  out$roc_auc  <- preds %>% roc_auc(truth = target_home_win, .pred_Win, event_level = "first") %>% pull(.estimate)
  out$kappa    <- preds %>% kap(truth = target_home_win, estimate = .pred_class) %>% pull(.estimate)

  set.seed(STUDY_SEED + 5000L + 100L * match(variant, REP_VARIANTS) + k)
  yb <- as.numeric(preds$target_home_win == "Win")
  pb <- preds$.pred_Win
  ab <- replicate(N_BOOT, {
    i <- sample.int(length(yb), replace = TRUE)
    if (length(unique(yb[i])) < 2L) NA_real_ else auc_point(pb[i], yb[i])
  })
  ci <- q95(ab)
  out$auc_lo <- ci[1]; out$auc_hi <- ci[2]
  out
}

REP_LIST <- list()
for (v in REP_VARIANTS) {
  say("  Arm A variant: %s", v)
  REP_LIST[[v]] <- do.call(rbind, lapply(KS_A, run_arm_a_one, variant = v))
}
REP <- do.call(rbind, REP_LIST); rownames(REP) <- NULL
REP_BEST <- do.call(rbind, lapply(REP_VARIANTS, function(v) {
  r <- REP[REP$variant == v & !is.na(REP$roc_auc), , drop = FALSE]
  b <- r[which.max(r$roc_auc), , drop = FALSE]
  data.frame(
    variant = v, best_window = b$window_size, roc_auc = b$roc_auc,
    auc_lo = b$auc_lo, auc_hi = b$auc_hi, accuracy = b$accuracy, kappa = b$kappa,
    train_games = b$train_games, test_games = b$test_games,
    windows_inside_best_interval = paste(r$window_size[r$roc_auc >= b$auc_lo], collapse = ","),
    stringsAsFactors = FALSE
  )
}))
say("Arm A done. Literal best window: k=%d (ROC-AUC=%.4f)",
    REP_BEST$best_window[REP_BEST$variant == "literal"],
    REP_BEST$roc_auc[REP_BEST$variant == "literal"])

# ------------------------------------------------------------------------------
# 3. Build Arm B team-game panel using R/elo.R and build_momentum_dataset.R
# ------------------------------------------------------------------------------
say("Building Arm B team-game panel (2019-2026) via R/elo.R & build_momentum_dataset.R")

# Canonicalize and filter to real NBA games; keep season_type %in% c(2, 3, 5)
# for Elo carry-over (matching build_momentum_dataset.R), and season_type == 2
# for rolling windows and scored games.
norm_bs <- function(df) {
  # One row in 2019-2026 has NA total_turnovers; fall back to turnovers there.
  if ("total_turnovers" %in% names(df) && "turnovers" %in% names(df)) {
    miss_tov <- is.na(df$total_turnovers) & !is.na(df$turnovers)
    df$total_turnovers[miss_tov] <- df$turnovers[miss_tov]
  }
  tb <- normalise_team_box(df)
  tb$season <- as.integer(df$season)
  tb$season_type <- as.integer(df$season_type)
  tb <- tb[tb$team %in% NBA_FRANCHISES & tb$opp %in% NBA_FRANCHISES, , drop = FALSE]
  tb
}

ALL_TB <- norm_bs(BS_THROUGH_2026)

# Walk-forward Elo per season using R/elo.R (elo_run_games + elo_carry_over)
# Seeding across all completed games (season_type %in% c(2, 3, 5)), matching
# build_momentum_dataset.R.
elo_seed <- NULL
PANEL_LIST <- list()
for (s in DATA_FIRST:DATA_LAST) {
  tb_elo <- ALL_TB[ALL_TB$season == s & ALL_TB$season_type %in% c(2L, 3L, 5L), , drop = FALSE]
  p_elo <- build_team_game_panel(tb_elo)
  eg <- elo_games_from_panel(p_elo)
  played_s <- elo_run_games(eg, seed = elo_seed)
  elo_seed <- elo_carry_over(attr(played_s, "final"))

  # Regular-season panel (season_type == 2) for rolling windows & scoring
  tb_reg <- ALL_TB[ALL_TB$season == s & ALL_TB$season_type == 2L, , drop = FALSE]
  p_reg <- build_team_game_panel(tb_reg)
  p_reg$season <- s
  p_reg <- attach_schedule_context(p_reg)
  p_reg <- attach_elo(p_reg, played_s)
  p_reg$home_sign <- ifelse(p_reg$neutral, 0, ifelse(p_reg$home, 1, -1))
  p_reg$elo_exp_margin <- (p_reg$elo_pre + p_reg$home_sign * ELO_HOME_ADV - p_reg$opp_elo_pre) /
    ELO_POINTS_PER_MARGIN_POINT
  p_reg$elo_win_prob <- elo_expected_home(
    ifelse(p_reg$home, p_reg$elo_pre, p_reg$opp_elo_pre),
    ifelse(p_reg$home, p_reg$opp_elo_pre, p_reg$elo_pre),
    neutral = p_reg$neutral
  )
  # Opponent-adjusted margin comparison feature (same Elo + HCA + fatigue adjustment, game margin scale)
  opp_strength <- (p_reg$opp_elo_pre - ELO_MEAN) / ELO_POINTS_PER_MARGIN_POINT
  p_reg$adj_margin <- p_reg$margin + opp_strength - p_reg$home_sign * ELO_HOME_ADV / ELO_POINTS_PER_MARGIN_POINT +
    (p_reg$fatigue_drag - p_reg$opp_fatigue_drag)

  PANEL_LIST[[as.character(s)]] <- p_reg
}

H <- do.call(rbind, PANEL_LIST)
H <- H[order(H$team, H$season, H$game_date, H$game_id), , drop = FALSE]
rownames(H) <- NULL
N <- nrow(H)

# Match opponent row index for each team-game row
key_self <- paste(H$game_id, H$team)
key_opp  <- paste(H$game_id, H$opp)
H$opp_row <- match(key_opp, key_self)
stopifnot(!anyNA(H$opp_row))

H$ts <- paste(H$team, H$season)
H$pos_season <- ave(seq_len(N), H$ts, FUN = seq_along)

# ------------------------------------------------------------------------------
# 4. Precompute lags & season-boundary window evaluator (zero look-ahead)
# ------------------------------------------------------------------------------
KMAX <- max(KS_B)
LAG_IDX <- matrix(NA_integer_, nrow = N, ncol = KMAX)
DBACK   <- matrix(NA_integer_, nrow = N, ncol = KMAX)

team_splits <- split(seq_len(N), H$team)
for (ix in team_splits) {
  m <- length(ix)
  for (j in seq_len(m)) {
    row_i <- ix[j]
    take <- min(KMAX, j - 1L)
    if (take > 0L) {
      prev_rows <- ix[(j - 1L):(j - take)]
      LAG_IDX[row_i, seq_len(take)] <- prev_rows
      DBACK[row_i, seq_len(take)]   <- H$season[row_i] - H$season[prev_rows]
    }
  }
}

series_lags <- function(name) {
  v <- H[[name]]
  avg_s <- tapply(v, H$season, mean, na.rm = TRUE)
  V <- matrix(NA_real_, nrow = N, ncol = KMAX)
  A <- matrix(NA_real_, nrow = N, ncol = KMAX)
  for (l in seq_len(KMAX)) {
    idx <- LAG_IDX[, l]
    ok <- !is.na(idx)
    V[ok, l] <- v[idx[ok]]
    A[ok, l] <- as.numeric(avg_s[as.character(H$season[idx[ok]])])
  }
  list(V = V, A = A)
}

prior_mean_in_group <- function(v, grp) {
  out <- rep(NA_real_, length(v))
  for (ix in split(seq_along(v), grp)) {
    ok <- !is.na(v[ix])
    cs_v <- c(0, cumsum(ifelse(ok, v[ix], 0)))
    cs_n <- c(0L, cumsum(as.integer(ok)))
    k <- seq_along(ix)
    cnt <- cs_n[k]
    out[ix[cnt > 0L]] <- cs_v[k[cnt > 0L]] / cnt[cnt > 0L]
  }
  out
}

prev_season_mean <- function(v) {
  sm <- tapply(v, H$ts, mean, na.rm = TRUE)
  as.numeric(sm[paste(H$team, H$season - 1L)])
}

LAG_CACHE <- list(
  adj_net    = series_lags("adj_net"),
  adj_margin = series_lags("adj_margin")
)

window_value <- function(name, k, method) {
  L <- LAG_CACHE[[name]]
  V <- L$V[, seq_len(k), drop = FALSE]
  D <- DBACK[, seq_len(k), drop = FALSE]
  if (method == "reset") {
    ok <- rowSums(!is.na(D) & D == 0L & !is.na(V)) == k
    out <- rowMeans(V); out[!ok] <- NA_real_
  } else if (method == "mean_regress") {
    A <- L$A[, seq_len(k), drop = FALSE]
    out <- rowMeans(A + (REGRESS_KEEP ^ D) * (V - A))
  } else if (method == "decay") {
    W <- DECAY_BASE ^ D
    out <- rowSums(W * V) / rowSums(W)
  } else stop("unknown method: ", method)
  out
}

std_value <- function(name, method) {
  v <- H[[name]]
  pm <- prior_mean_in_group(v, H$ts)
  if (method == "reset") return(pm)
  prev <- prev_season_mean(v)
  if (method == "mean_regress") {
    avg <- tapply(v, H$season, mean, na.rm = TRUE)
    a <- as.numeric(avg[as.character(H$season - 1L)])
    prev <- a + REGRESS_KEEP * (prev - a)
  }
  ifelse(H$pos_season == 1L, prev, pm)
}

win_value <- function(name, w, method) {
  if (w == "std") std_value(name, method) else window_value(name, as.integer(w), method)
}

# ------------------------------------------------------------------------------
# 5. Arm B: LOSO (2020-2026) & vectorized team-season block bootstrap
# ------------------------------------------------------------------------------
IN_HIST <- H$season %in% HIST_SEASONS
BLOCK_LEVELS <- sort(unique(H$ts[IN_HIST]))
NB <- length(BLOCK_LEVELS)
BLK <- match(H$ts, BLOCK_LEVELS)

set.seed(STUDY_SEED)
BOOT_C <- t(apply(matrix(sample.int(NB, NB * N_BOOT, replace = TRUE), nrow = N_BOOT), 1, tabulate, nbins = NB))

bsum <- function(S, blk) {
  out <- matrix(0, NB, ncol(S))
  rs <- rowsum(S, blk)
  out[as.integer(rownames(rs)), ] <- rs
  out
}
solve_safe <- function(A, b) tryCatch(solve(A, b), error = function(e) qr.solve(A, b))
logit_fit  <- function(X, y) suppressWarnings(stats::glm.fit(cbind(1, X), y, family = stats::binomial())$coefficients)
logit_pred <- function(b, X) as.numeric(stats::plogis(cbind(1, X) %*% b))
log_loss   <- function(p, y) { p <- pmin(pmax(p, 1e-12), 1 - 1e-12); -(y * log(p) + (1 - y) * log(1 - p)) }

auc_boot <- function(p, y, blk) {
  pos <- y == 1
  G <- outer(p[pos], p[!pos], ">") + 0.5 * outer(p[pos], p[!pos], "==")
  R1 <- bsum(G, blk[pos])
  M <- t(bsum(t(R1), blk[!pos]))
  n1 <- bsum(matrix(as.numeric(pos)), blk)[, 1]
  n0 <- bsum(matrix(as.numeric(!pos)), blk)[, 1]
  rowSums((BOOT_C %*% M) * BOOT_C) / (as.numeric(BOOT_C %*% n1) * as.numeric(BOOT_C %*% n0))
}
r2_boot <- function(y, pred, blk) {
  S <- bsum(cbind(1, y, y^2, (y - pred)^2), blk)
  f <- function(B) 1 - B[, 4] / (B[, 3] - B[, 2]^2 / B[, 1])
  list(point = f(matrix(colSums(S), 1)), boot = f(BOOT_C %*% S))
}
mean_boot <- function(v, blk) {
  S <- bsum(cbind(1, v), blk)
  list(point = sum(S[, 2]) / sum(S[, 1]), boot = as.numeric((BOOT_C %*% S[, 2]) / (BOOT_C %*% S[, 1])))
}

loso_linear <- function(y, X, sea, ok) {
  pred <- rep(NA_real_, length(y))
  for (s in HIST_SEASONS) {
    tr <- ok & sea != s; te <- ok & sea == s
    if (sum(te) == 0L || sum(tr) < 50L) next
    b <- solve_safe(crossprod(X[tr, , drop = FALSE]), crossprod(X[tr, , drop = FALSE], y[tr]))
    pred[te] <- X[te, , drop = FALSE] %*% b
  }
  pred
}
loso_logit <- function(y, X, sea, ok) {
  pred <- rep(NA_real_, length(y))
  for (s in HIST_SEASONS) {
    tr <- ok & sea != s; te <- ok & sea == s
    if (sum(te) == 0L || sum(tr) < 50L) next
    pred[te] <- logit_pred(logit_fit(X[tr, , drop = FALSE], y[tr]), X[te, , drop = FALSE])
  }
  pred
}

y_margin <- H$margin
y_beyond <- H$margin - H$elo_exp_margin
y_win    <- as.numeric(H$margin > 0)
elo_logit <- stats::qlogis(H$elo_win_prob)

score_diff <- function(d, mask = IN_HIST) {
  okm <- mask & !is.na(d)
  Xr <- cbind(1, H$home_sign, d); Xe <- cbind(1, d)
  pr <- loso_linear(y_margin, Xr, H$season, okm)
  pe <- loso_linear(y_beyond, Xe, H$season, okm)
  okp <- okm & !is.na(pr)
  res <- list()
  if (sum(okp) >= MIN_ROWS) {
    a <- r2_boot(y_margin[okp], pr[okp], BLK[okp])
    b <- r2_boot(y_beyond[okp], pe[okp], BLK[okp])
    res$margin_raw <- list(point = a$point, boot = a$boot, n = sum(okp))
    res$margin_beyond_elo <- list(point = b$point, boot = b$boot, n = sum(okp))
  }
  okw <- mask & H$home & !is.na(d) & !is.na(y_win)
  if (sum(okw) >= MIN_ROWS) {
    pw <- loso_logit(y_win, cbind(d), H$season, okw)
    pb <- loso_logit(y_win, cbind(elo_logit), H$season, okw)
    pc <- loso_logit(y_win, cbind(elo_logit, d), H$season, okw)
    ok2 <- okw & !is.na(pw) & !is.na(pc)
    yy <- y_win[ok2]; bb <- BLK[ok2]
    ll_raw <- mean_boot(log_loss(pw[ok2], yy), bb)
    ll_c   <- mean_boot(log_loss(pc[ok2], yy), bb)
    ll_b   <- mean_boot(log_loss(pb[ok2], yy), bb)
    auc_r  <- auc_boot(pw[ok2], yy, bb)
    auc_c  <- auc_boot(pc[ok2], yy, bb)
    auc_b  <- auc_boot(pb[ok2], yy, bb)
    res$win_raw_auc     <- list(point = auc_point(pw[ok2], yy), boot = auc_r, n = sum(ok2))
    res$win_raw_logloss <- list(point = ll_raw$point, boot = ll_raw$boot, n = sum(ok2))
    res$win_beyond_elo_logloss_gain <- list(point = ll_b$point - ll_c$point, boot = ll_b$boot - ll_c$boot, n = sum(ok2))
    res$win_beyond_elo_auc_gain     <- list(point = auc_point(pc[ok2], yy) - auc_point(pb[ok2], yy),
                                            boot = auc_c - auc_b, n = sum(ok2))
  }
  res
}

say("Arm B: LOSO %d-%d, 2 features x 3 methods x %d windows, %d bootstrap draws",
    min(HIST_SEASONS), max(HIST_SEASONS), length(WINDOWS_B), N_BOOT)

FEATURES_B <- c(adj_form = "adj_net", opp_adj_margin = "adj_margin")
COMMON25 <- IN_HIST & H$pos_season >= 26L & H$pos_season[H$opp_row] >= 26L

B_ROWS <- list(); B_COMMON <- list(); COUNT_ROWS <- list(); FEATVALS <- list()
for (fn in names(FEATURES_B)) {
  for (m in METHODS) {
    say("  Arm B feature=%s method=%s", fn, m)
    for (w in WINDOWS_B) {
      x <- win_value(FEATURES_B[[fn]], w, m)
      FEATVALS[[paste(fn, m, w)]] <- x
      d <- x - x[H$opp_row]
      res <- score_diff(d)
      B_ROWS[[paste(fn, m, w)]] <- res
      if (m == "reset") B_COMMON[[paste(fn, "reset_same_rows", w)]] <- score_diff(d, COMMON25)
      if (fn == "adj_form") {
        early <- IN_HIST & H$pos_season <= 18L
        COUNT_ROWS[[paste(m, w)]] <- data.frame(
          method = m, window = w,
          team_games_scorable = sum(IN_HIST & !is.na(d)),
          team_games_total = sum(IN_HIST),
          early18_scorable = sum(early & !is.na(d)),
          early18_total = sum(early),
          stringsAsFactors = FALSE
        )
      }
    }
  }
}

B_TARGETS <- c("margin_raw", "margin_beyond_elo", "win_raw_auc", "win_raw_logloss",
               "win_beyond_elo_logloss_gain", "win_beyond_elo_auc_gain")
LOWER_BETTER <- c(win_raw_logloss = TRUE)

ALL_B <- c(B_ROWS, B_COMMON)
B_TABLE <- do.call(rbind, lapply(names(ALL_B), function(key) {
  parts <- strsplit(key, " ")[[1]]; r <- ALL_B[[key]]
  do.call(rbind, lapply(B_TARGETS, function(tg) {
    z <- r[[tg]]
    if (is.null(z)) return(data.frame(feature = parts[1], method = parts[2], window = parts[3],
                                      target = tg, score = NA_real_, lo = NA_real_, hi = NA_real_, n = 0L,
                                      stringsAsFactors = FALSE))
    ci <- q95(z$boot)
    data.frame(feature = parts[1], method = parts[2], window = parts[3], target = tg,
               score = z$point, lo = ci[1], hi = ci[2], n = z$n, stringsAsFactors = FALSE)
  }))
}))
rownames(B_TABLE) <- NULL

select_window <- function(tab, lower_better, is_gain = FALSE) {
  tab <- tab[!is.na(tab$score), , drop = FALSE]
  if (!nrow(tab)) return(list(best = NA_character_, best_score = NA_real_, best_lo = NA_real_, best_hi = NA_real_,
                              chosen = NA_character_, chosen_score = NA_real_, within = character(0),
                              reason = "no scorable rows"))
  ord <- match(tab$window, WINDOWS_B); tab <- tab[order(ord), ]
  bi <- if (lower_better) which.min(tab$score) else which.max(tab$score)
  lo <- tab$lo[bi]; hi <- tab$hi[bi]
  if (is_gain && lo <= 0 && hi >= 0) {
    return(list(best = tab$window[bi], best_score = tab$score[bi], best_lo = lo, best_hi = hi,
                chosen = NA_character_, chosen_score = NA_real_, within = character(0),
                reason = "best window's 95% interval includes zero; no selection"))
  }
  inside <- if (lower_better) tab$score <= hi else tab$score >= lo
  ci <- which(inside)[1]
  list(best = tab$window[bi], best_score = tab$score[bi], best_lo = lo, best_hi = hi,
       chosen = tab$window[ci], chosen_score = tab$score[ci], within = tab$window[inside],
       reason = NA_character_)
}

SELECT_DF <- do.call(rbind, lapply(names(FEATURES_B), function(fn) {
  do.call(rbind, lapply(c(METHODS, "reset_same_rows"), function(m) {
    do.call(rbind, lapply(B_TARGETS, function(tg) {
      s <- select_window(B_TABLE[B_TABLE$feature == fn & B_TABLE$method == m & B_TABLE$target == tg, ],
                         isTRUE(LOWER_BETTER[tg]),
                         is_gain = grepl("beyond_elo", tg, fixed = TRUE))
      data.frame(feature = fn, method = m, target = tg,
                 best = s$best, best_score = s$best_score, best_lo = s$best_lo, best_hi = s$best_hi,
                 chosen = s$chosen, chosen_score = s$chosen_score,
                 windows_within = paste(s$within, collapse = ","),
                 reason = s$reason, stringsAsFactors = FALSE)
    }))
  }))
}))
rownames(SELECT_DF) <- NULL

# Early-season method comparison on rows reset leaves unscored
METHOD_EARLY <- do.call(rbind, lapply(c("5", "10", "18", "std"), function(w) {
  xr <- FEATVALS[[paste("adj_form reset", w)]]; dr <- xr - xr[H$opp_row]
  do.call(rbind, lapply(c("mean_regress", "decay"), function(m) {
    x <- FEATVALS[[paste("adj_form", m, w)]]; d <- x - x[H$opp_row]
    ok <- IN_HIST & !is.na(d)
    pe <- loso_linear(y_beyond, cbind(1, d), H$season, ok)
    sub <- ok & is.na(dr) & !is.na(pe)
    if (sum(sub) < 30L) return(NULL)
    a <- r2_boot(y_beyond[sub], pe[sub], BLK[sub])
    ci <- q95(a$boot)
    data.frame(window = w, method = m, rows_reset_cannot_score = sum(sub),
               r2_beyond_elo = a$point, lo = ci[1], hi = ci[2], stringsAsFactors = FALSE)
  }))
}))

# ------------------------------------------------------------------------------
# 6. Save results JSON
# ------------------------------------------------------------------------------
src_sha <- tryCatch(trimws(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                    error = function(e) NA_character_)
runtime_min <- round(elapsed(), 2)
COUNTS_DF <- do.call(rbind, COUNT_ROWS); rownames(COUNTS_DF) <- NULL

out_dir <- file.path(STUDY_ROOT, "docs", "research")
if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
json_path <- file.path(out_dir, "rolling_window_study_results.json")

results_obj <- list(
  meta = list(
    issue = "NBA_analytics#252",
    source_commit_sha = src_sha,
    runtime_minutes = runtime_min,
    seed = STUDY_SEED,
    n_boot = N_BOOT,
    r_version = R.version.string,
    seasons = list(
      elo_and_window_seed = DATA_FIRST,
      loso_held_out = HIST_SEASONS,
      replication_train = paste0(DATA_FIRST, "-", REP_TEST_SEASON - 1L),
      replication_test = REP_TEST_SEASON,
      excluded = 2027L
    ),
    row_counts = list(
      arm_a_total_2019_2026 = nrow(BS_THROUGH_2026),
      arm_a_literal_train_games = REP_BEST$train_games[REP_BEST$variant == "literal"],
      arm_a_literal_test_games = REP_BEST$test_games[REP_BEST$variant == "literal"],
      arm_b_team_games_2020_2026 = sum(IN_HIST),
      arm_b_team_season_blocks = NB,
      arm_b_common25_team_games = sum(COMMON25)
    )
  ),
  arm_a_summary = REP_BEST,
  arm_a_by_window = REP,
  arm_b_selections = SELECT_DF,
  arm_b_by_window = B_TABLE,
  arm_b_scorable_counts = COUNTS_DF,
  arm_b_early_method_comparison = METHOD_EARLY
)

writeLines(jsonlite::toJSON(results_obj, auto_unbox = TRUE, pretty = TRUE, digits = 6), json_path)
say("Wrote %s (runtime %.2f min)", json_path, runtime_min)

cat("\n=== ARM A BEST BY ROC-AUC ===\n"); print(REP_BEST, row.names = FALSE)
cat("\n=== ARM B SELECTIONS (adj_form) ===\n")
print(SELECT_DF[SELECT_DF$feature == "adj_form" & SELECT_DF$method != "reset_same_rows", 1:9], row.names = FALSE)
