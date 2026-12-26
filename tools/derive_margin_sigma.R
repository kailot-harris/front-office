# ==============================================================================
# Reproducible Out-of-Sample Calibration of NFL_MARGIN_SIGMA
# Path: tools/derive_margin_sigma.R
#
# Fits NFL_MARGIN_SIGMA on the residual margin distribution of the live
# 2-model production formula (0.5 * ridge_margin + 0.5 * elo_margin + QB-backup
# shift) using an expanding-window out-of-sample protocol over completed,
# non-tie regular/postseason games from MODERN_ERA_START_SEASON + 1 (2003)
# through CURRENT_SEASON - 1 (2025), plus an out-of-sample check on completed
# games in CURRENT_SEASON (2026) from CACHE_PREDICTION_LOG when available.
#
# Usage:
#   Rscript tools/derive_margin_sigma.R
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
})

source("config.R")
source("logging_utils.R")
.LOG_SCRIPT <- "tools/derive_margin_sigma.R"

source("team_ratings_engine.R")
source("tools/backtest_common.R")
source("tools/qb_injury_features.R")
source("tools/ridge_massey_model.R")
source("tools/elo_model.R")

epa <- readRDS(CACHE_EPA_METRICS) |> mutate(game_date = as.Date(game_date))
sch <- readRDS(CACHE_SCHEDULES)   |> mutate(gameday = as.Date(gameday))
completed <- sch |> filter(!is.na(home_score), !is.na(away_score))
fatigue <- readRDS(CACHE_FATIGUE_METRICS)

CALIBRATION_SEASONS <- (MODERN_ERA_START_SEASON + 1L):(CURRENT_SEASON - 1L)
avg_plays_per_game <- mean(epa$n_off_plays, na.rm = TRUE)

games <- build_walkforward_games(epa, completed, CALIBRATION_SEASONS, avg_plays_per_game)
starter_tbl <- get_qb_starter_table((MODERN_ERA_START_SEASON):(CURRENT_SEASON - 1L), completed)
qb_flags <- compute_qb_backup_flags(starter_tbl) |> select(season, week, team, qb_backup_started)
games <- games |>
  left_join(qb_flags |> rename(home_qb_backup = qb_backup_started), by = c("season", "week", "home_team" = "team")) |>
  left_join(qb_flags |> rename(away_qb_backup = qb_backup_started), by = c("season", "week", "away_team" = "team"))

elo_full_history <- sch |>
  filter(!is.na(home_score), !is.na(away_score), season >= MODERN_ERA_START_SEASON, season <= CURRENT_SEASON - 1L)
elo_results <- run_elo_walkforward(elo_full_history, fatigue, ELO_K_FACTOR) |>
  select(game_id, elo_margin_pts)
games <- games |> left_join(elo_results, by = "game_id")

home_adj <- ifelse(is.na(games$home_qb_backup), 0, as.integer(games$home_qb_backup))
away_adj <- ifelse(is.na(games$away_qb_backup), 0, as.integer(games$away_qb_backup))
qb_shift <- -QB_INJURY_RATING_PENALTY_PTS * home_adj + QB_INJURY_RATING_PENALTY_PTS * away_adj
ridge_margin <- predict_ridge_massey_walkforward(games) + qb_shift
elo_margin   <- games$elo_margin_pts + qb_shift
games$projected_margin <- 0.5 * ridge_margin + 0.5 * elo_margin

games <- games |> filter(is.finite(projected_margin), !is.na(home_win), home_margin != 0)

score_sigma <- function(df, sigma) {
  p <- pmin(pmax(pnorm(df$projected_margin / sigma), 1e-6), 1 - 1e-6)
  y <- df$home_win
  list(
    n = nrow(df),
    brier = mean((p - y)^2),
    logloss = -mean(y * log(p) + (1 - y) * log(1 - p))
  )
}

fit_sigma <- function(df) {
  opt <- optimize(function(s) score_sigma(df, s)$logloss, interval = c(5, 25))
  opt$minimum
}

calib_table <- function(df, sigma) {
  p <- pmin(pmax(pnorm(df$projected_margin / sigma), 1e-6), 1 - 1e-6)
  y <- df$home_win
  bin <- cut(p, breaks = seq(0, 1, 0.1), include.lowest = TRUE)
  tibble(p = p, y = y, bin = bin) |>
    group_by(bin) |>
    summarise(
      n = dplyr::n(),
      mean_predicted = mean(p),
      mean_actual = mean(y),
      diff = mean_actual - mean_predicted,
      .groups = "drop"
    )
}

# Expanding-window OOS over 2016..(CURRENT_SEASON - 1): fit on seasons < S, score on S
oos_list <- list()
yearly_sigmas <- numeric()
eval_seasons <- 2016:(CURRENT_SEASON - 1L)
for (yr in eval_seasons) {
  tr <- games |> filter(season < yr)
  te <- games |> filter(season == yr)
  sig_yr <- fit_sigma(tr)
  yearly_sigmas[as.character(yr)] <- sig_yr
  te$p_oos <- pmin(pmax(pnorm(te$projected_margin / sig_yr), 1e-6), 1 - 1e-6)
  oos_list[[as.character(yr)]] <- te
}
oos_df <- bind_rows(oos_list)

# Latest expanding-window fit (all seasons <= CURRENT_SEASON - 1)
fitted_sigma <- round(fit_sigma(games), 2)

cat(sprintf("Walk-forward completed non-tie games (%d-%d): n = %d\n",
            min(games$season), max(games$season), nrow(games)))
cat("Expanding-window yearly fitted sigmas (fit on seasons < S):\n")
print(round(yearly_sigmas, 2))
cat(sprintf("Full-history fitted sigma (2003-%d, n=%d): %.2f\n",
            max(games$season), nrow(games), fitted_sigma))

s_oos_1460 <- score_sigma(oos_df, 14.60)
s_oos_fit  <- score_sigma(oos_df, fitted_sigma)
cat(sprintf("\nExpanding-window OOS (2016-%d, n=%d):\n", max(eval_seasons), nrow(oos_df)))
cat(sprintf("  At 14.60: Brier = %.5f, LogLoss = %.5f\n", s_oos_1460$brier, s_oos_1460$logloss))
cat(sprintf("  At %.2f: Brier = %.5f, LogLoss = %.5f (delta Brier=%+.5f, LogLoss=%+.5f)\n",
            fitted_sigma, s_oos_fit$brier, s_oos_fit$logloss,
            s_oos_fit$brier - s_oos_1460$brier, s_oos_fit$logloss - s_oos_1460$logloss))

cat("\nExpanding-window OOS reliability table at 14.60:\n")
print(as.data.frame(calib_table(oos_df, 14.60)), row.names = FALSE)
cat(sprintf("\nExpanding-window OOS reliability table at %.2f:\n", fitted_sigma))
print(as.data.frame(calib_table(oos_df, fitted_sigma)), row.names = FALSE)

pal_path <- file.path(CACHE_DIR, "prediction_accuracy_log.rds")
if (file.exists(pal_path)) {
  pal <- readRDS(pal_path)
  pal_comp <- pal |>
    filter(!is.na(actual_margin), actual_margin != 0, is.finite(projected_margin)) |>
    mutate(home_win = as.numeric(actual_margin > 0))
  s26_1460 <- score_sigma(pal_comp, 14.60)
  s26_fit  <- score_sigma(pal_comp, fitted_sigma)
  cat(sprintf("\nCURRENT_SEASON (%d) OOS completed games (n=%d):\n", CURRENT_SEASON, nrow(pal_comp)))
  cat(sprintf("  At 14.60: Brier = %.5f, LogLoss = %.5f\n", s26_1460$brier, s26_1460$logloss))
  cat(sprintf("  At %.2f: Brier = %.5f, LogLoss = %.5f (delta Brier=%+.5f, LogLoss=%+.5f)\n",
              fitted_sigma, s26_fit$brier, s26_fit$logloss,
              s26_fit$brier - s26_1460$brier, s26_fit$logloss - s26_1460$logloss))
}
