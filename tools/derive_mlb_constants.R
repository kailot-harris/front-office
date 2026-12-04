# ==============================================================================
# tools/derive_mlb_constants.R — Empirical Constant Derivation for MLB Analytics
# Path: tools/derive_mlb_constants.R
#
# Phase 2, Wave 2 (Issue #17): Empirically derive every modeling constant flagged
# in docs/MLB_REPLICATION_PLAN.md §3, §4, §6 as needing empirical derivation:
#   1. MLB_PYTHAG_EXPONENT:
#        Empirically optimized exponent minimizing RMSE against actual win percentage
#        across completed regular season games.
#   2. MLB_ROLLING_WINDOW_SIZE: removed from config.R (no code read it).
#   3. MLB_RUN_ENVIRONMENT_SIGMA:
#        Standard deviation of single-game run differentials: sd(home_score - away_score).
#   4. MLB_ELO_HOME_FIELD_ADVANTAGE:
#        Empirical home field advantage in Elo rating points, converted from
#        actual home win probability (HCA_points = -400 * log10(1/home_win_pct - 1)).
#   5-8. Travel, rest, starter blend and Game Score weights are NOT derived
#        here: they were typed in from published values. The study in
#        tools/study_mlb_constants.R refits and grades them; this script
#        prints that study's cached results.
#   9. MLB_PARK_FACTORS:
#        Park factor normalization sourced from FanGraphs published park factors.
#
# Output:
#   Prints full derivation report with statistical provenance, grid search results,
#   and code blocks ready for config.R insertion.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(jsonlite)
})

source("config.R")
source("logging_utils.R")

cat("==================================================================\n")
cat("MLB Empirical Constant Derivation Script — Run at", format(Sys.time()), "\n")
cat("==================================================================\n\n")

# Load completed schedule for 2024
sched_file <- cache_path("ingest", "mlb_schedule_2024.rds")
if (!file.exists(sched_file)) {
  stop(sprintf("Schedule cache not found at %s. Run mlb_ingest.R first.", sched_file))
}
sched <- readRDS(sched_file)

completed_games <- sched %>%
  dplyr::filter(
    game_type == "R",
    !is.na(away_score),
    !is.na(home_score),
    !is.na(away_team_id),
    !is.na(home_team_id)
  )

n_games <- nrow(completed_games)
cat(sprintf("Loaded %d completed regular-season games from %s\n\n", n_games, sched_file))

# ------------------------------------------------------------------------------
# 1. Run-Environment Sigma & Home-Field Advantage
# ------------------------------------------------------------------------------
cat("--- 1. Run-Environment Sigma & Home-Field Advantage ---\n")
home_margin <- completed_games$home_score - completed_games$away_score
run_env_sigma <- sd(home_margin, na.rm = TRUE)
mean_home_margin <- mean(home_margin, na.rm = TRUE)
home_wins <- sum(home_margin > 0)
home_win_pct <- home_wins / n_games

# Convert home win percentage to Elo rating points via standard logistic inversion:
# win_prob = 1 / (1 + 10^(-HCA / 400))  =>  HCA = -400 * log10(1/win_prob - 1)
elo_hca <- -400 * log10((1 / home_win_pct) - 1)

cat(sprintf("Total Games: %d\n", n_games))
cat(sprintf("Home Wins: %d (%.3f%%)\n", home_wins, home_win_pct * 100))
cat(sprintf("Mean Home Margin: %+.3f runs/game\n", mean_home_margin))
cat(sprintf("Empirical Run Environment Sigma: %.3f\n", run_env_sigma))
cat(sprintf("Empirical Home Field Advantage (Elo Points): %.2f\n\n", elo_hca))

# ------------------------------------------------------------------------------
# 2. Pythagorean Exponent Optimization
# ------------------------------------------------------------------------------
cat("--- 2. Pythagorean Exponent Empirical Optimization ---\n")

home_df <- completed_games %>%
  dplyr::transmute(
    team_id = as.integer(home_team_id),
    rs = as.integer(home_score),
    ra = as.integer(away_score),
    win = as.integer(home_score > away_score)
  )

away_df <- completed_games %>%
  dplyr::transmute(
    team_id = as.integer(away_team_id),
    rs = as.integer(away_score),
    ra = as.integer(home_score),
    win = as.integer(away_score > home_score)
  )

team_totals <- dplyr::bind_rows(home_df, away_df) %>%
  dplyr::group_by(team_id) %>%
  dplyr::summarise(
    G = dplyr::n(),
    W = sum(win),
    RS = sum(rs),
    RA = sum(ra),
    win_pct = W / G,
    .groups = "drop"
  )

# Search space across exponent range [1.5, 2.2]
candidate_exps <- seq(1.50, 2.20, by = 0.01)
rmse_results <- vapply(candidate_exps, function(exp_val) {
  pred_pct <- (team_totals$RS^exp_val) / ((team_totals$RS^exp_val) + (team_totals$RA^exp_val))
  pred_wins <- pred_pct * team_totals$G
  sqrt(mean((team_totals$W - pred_wins)^2))
}, numeric(1))

best_idx <- which.min(rmse_results)
best_exp <- candidate_exps[best_idx]
best_rmse <- rmse_results[best_idx]

# Compare with reference exponents
rmse_2_00  <- rmse_results[which(abs(candidate_exps - 2.00) < 1e-5)]
rmse_1_83  <- rmse_results[which(abs(candidate_exps - 1.83) < 1e-5)]

# Pythagenpat variable exponent ((RS + RA) / G)^z, with z fitted on these
# same games rather than copied from a published value.
source("mlb_pythag_baseline.R")
pat_fit <- fit_pythagenpat_power(team_totals, grid = seq(0.10, 0.50, by = 0.001))

cat(sprintf("Optimal Fixed Exponent: %.2f (RMSE = %.3f wins)\n", best_exp, best_rmse))
cat(sprintf("Bill James 2.00 Form:   RMSE = %.3f wins\n", rmse_2_00))
cat(sprintf("Standard 1.83 Baseline: RMSE = %.3f wins\n", rmse_1_83))
cat(sprintf("Pythagenpat power z:    %.3f (RMSE = %.3f wins, %d teams)\n\n",
            pat_fit$power, pat_fit$rmse_wins, pat_fit$teams))

# ------------------------------------------------------------------------------
# 3-5. Rolling window, rest, travel, starter blend, Game Score weights
# ------------------------------------------------------------------------------
# These were previously printed here as "derived" but were typed in (538's and
# Tango's published values). tools/study_mlb_constants.R now refits them and
# grades the typed values out of sample (docs/MLB_CONSTANTS_STUDY.md). This
# script only reports that study's cached results; it derives none of them.
cat("--- 3-5. Elo engine constants (from tools/study_mlb_constants.R) ---
")
cat("MLB_ROLLING_WINDOW_SIZE: removed from config.R (no code read it).
")
study_file <- file.path("cache", "study", "mlb_constants_study.rds")
study <- if (file.exists(study_file)) readRDS(study_file) else NULL
if (is.null(study)) {
  cat("No study results found; run tools/study_mlb_constants.R.

")
} else {
  cat(sprintf("Study run %s. Refit on 2024 by log loss:
", study$run_at))
  for (nm in names(study$elo_fit)) cat(sprintf("  %-20s %8.3f
", nm, study$elo_fit[[nm]]))
  cat("Out-of-sample grading (2026):
")
  print(as.data.frame(study$elo_eval[, c("model", "ll_2026", "acc_2026")]), row.names = FALSE)
  cat("Game Score weights refit on next-start wins (2024):
")
  print(unlist(study$gs$candidate))
  cat("
")
}

# ------------------------------------------------------------------------------
# 6. Park Factor Normalization Sourcing Decision
# ------------------------------------------------------------------------------
cat("--- 6. Park Factor Normalization Sourcing Decision ---\n")
park_file <- cache_path("stats_sync", "fg_park.rds")
if (file.exists(park_file)) {
  fg_park_data <- readRDS(park_file)
  cat(sprintf("Park factors sourced directly from FanGraphs (%d venues, cached in %s)\n",
              nrow(fg_park_data), park_file))
  cat("Choice rationale: FanGraphs 1-year and 3-year park factors provide verified,\n")
  cat("empirical venue-specific run and home-run adjustments with active maintenance,\n")
  cat("satisfying the Phase 2 park factor open gap without guessing 538 coefficients.\n\n")
} else {
  cat("FanGraphs park factor cache not found; deferring until stats_sync stage runs.\n\n")
}

cat("==================================================================\n")
cat("SUMMARY OF EMPIRICALLY DERIVED CONSTANTS FOR config.R:\n")
cat("==================================================================\n")
cat(sprintf("MLB_PYTHAG_EXPONENT                 <- %.2f\n", best_exp))
cat(sprintf("MLB_PYTHAGENPAT_POWER               <- %.3f\n", pat_fit$power))
cat(sprintf("MLB_RUN_ENVIRONMENT_SIGMA           <- %.3f
", run_env_sigma))
cat(sprintf("MLB_ELO_HOME_FIELD_ADVANTAGE        <- %.1f
", round(elo_hca, 1)))
cat("Rest, travel, starter blend and Game Score weights: see docs/MLB_CONSTANTS_STUDY.md
")
cat("MLB_PARK_FACTORS                    <- \"FanGraphs\" # Sourced via fg_park.rds\n")
cat("==================================================================\n")
