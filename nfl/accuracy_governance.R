# ==============================================================================
# accuracy_governance.R — Forecast Governance & Calibration Engine (NFL)
#
# GitHub issue #17 (Part of epic #31).
# Evaluates model forecast quality without betting or financial grading:
#   - Straight-Up (SU) Accuracy: Season-to-date and rolling 30-game accuracy.
#   - Brier Skill Score (BSS): Benchmarked against naive baselines:
#       1) 50/50 toss-up baseline (Brier = 0.2500)
#       2) Home-team-always-wins empirical baseline
#   - Binary Log-Loss: Penalizes overconfident mispredictions.
#   - Expected Calibration Error (ECE) & 10-decile reliability bin table.
#
# Integrates with NFL accuracy_history.rds and writes cache/accuracy_governance.rds.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

.THIS_DIR <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (!is.null(ofile)) dirname(ofile)
          else if (length(f) == 1L && nzchar(f)) dirname(f)
          else getwd()
  normalizePath(base, winslash = "/", mustWork = FALSE)
})

if (file.exists(file.path(.THIS_DIR, "config.R"))) {
  source(file.path(.THIS_DIR, "config.R"))
}

if (file.exists(file.path(.THIS_DIR, "classification_metrics.R"))) {
  source(file.path(.THIS_DIR, "classification_metrics.R"), local = TRUE)
}
source(file.path(.THIS_DIR, "tools", "accuracy_history_ties.R"), local = TRUE)  # -> tied_game_keys()
source(file.path(.THIS_DIR, "R", "regular_season.R"), local = TRUE)        # -> regular_season_rows()

if (!exists(".LOG_SCRIPT", inherits = FALSE)) {
  .LOG_SCRIPT <- "accuracy_governance.R"
}

if (!exists("CACHE_DIR", inherits = FALSE)) {
  CACHE_DIR <- if (exists("PROJECT_DIR", inherits = FALSE)) file.path(PROJECT_DIR, "cache") else "cache"
}

#' Compute Forecast Governance Metrics
compute_forecast_governance <- function(p_pred, y_obs, n_bins = 10L, rolling_window = 30L) {
  valid <- !is.na(p_pred) & !is.na(y_obs)
  p <- pmin(pmax(as.numeric(p_pred[valid]), 1e-6), 1 - 1e-6)
  y <- as.numeric(y_obs[valid])
  n <- length(y)

  if (n == 0L) {
    return(list(
      status                   = "NO_DATA",
      total_games              = 0L,
      su_accuracy              = NA_real_,
      rolling_su_accuracy      = NA_real_,
      brier_score              = NA_real_,
      brier_skill_score_tossup = NA_real_,
      brier_skill_score_home   = NA_real_,
      log_loss                 = NA_real_,
      ece                      = NA_real_,
      home_win_rate            = NA_real_,
      calibration_bins         = list()
    ))
  }

  # Straight-Up Accuracy
  pred_winner <- p >= 0.5
  su_correct <- pred_winner == (y == 1)
  su_accuracy <- mean(su_correct)
  rolling_n <- min(n, rolling_window)
  rolling_su_accuracy <- mean(tail(su_correct, rolling_n))

  # Brier Score & BSS benchmarks
  brier <- mean((p - y)^2)
  brier_baseline_tossup <- 0.2500
  home_win_rate <- mean(y)
  brier_baseline_home <- mean((home_win_rate - y)^2)

  bss_tossup <- 1 - (brier / brier_baseline_tossup)
  bss_home <- if (brier_baseline_home > 0) 1 - (brier / brier_baseline_home) else 0.0

  # Log-loss
  log_loss <- -mean(y * log(p) + (1 - y) * log(1 - p))

  # Decile Reliability Table & ECE
  cuts <- seq(0, 1, length.out = n_bins + 1L)
  calib_bins <- list()
  weighted_calib_error <- 0.0

  for (b in 1:n_bins) {
    low <- cuts[b]
    high <- cuts[b + 1L]
    mask <- if (b == n_bins) (p >= low & p <= high) else (p >= low & p < high)
    cnt <- sum(mask)
    mean_p <- if (cnt > 0L) mean(p[mask]) else NA_real_
    obs_rate <- if (cnt > 0L) mean(y[mask]) else NA_real_

    if (cnt > 0L) {
      weighted_calib_error <- weighted_calib_error + (cnt / n) * abs(mean_p - obs_rate)
    }

    calib_bins[[b]] <- list(
      bin               = sprintf("%d-%d%%", as.integer(round(low * 100)), as.integer(round(high * 100))),
      midpoint          = round((low + high) / 2, 2),
      count             = as.integer(cnt),
      meanPredictedProb = round(mean_p, 4),
      empiricalWinRate  = round(obs_rate, 4),
      calibrationError  = round(mean_p - obs_rate, 4)
    )
  }

  list(
    status                   = "COMPUTED",
    total_games              = as.integer(n),
    su_accuracy              = round(su_accuracy, 4),
    rolling_su_accuracy      = round(rolling_su_accuracy, 4),
    rolling_window           = as.integer(rolling_n),
    brier_score              = round(brier, 4),
    brier_skill_score_tossup = round(bss_tossup, 4),
    brier_skill_score_home   = round(bss_home, 4),
    log_loss                 = round(log_loss, 4),
    ece                      = round(weighted_calib_error, 4),
    home_win_rate            = round(home_win_rate, 4),
    calibration_bins         = calib_bins,
    evaluated_at             = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )
}

compute_genuine_classification <- function(log_df) {
  if (is.null(log_df) || !is.data.frame(log_df) || nrow(log_df) == 0L ||
      !exists("compute_classification_report", mode = "function")) {
    return(NULL)
  }
  g_rows <- log_df[log_df$log_source == "LOGGED_PREGAME" &
                   !is.na(log_df$home_score) &
                   !is.na(log_df$away_score), , drop = FALSE]
  if (nrow(g_rows) == 0L) {
    return(NULL)
  }
  wk_num <- suppressWarnings(as.integer(g_rows$week))
  ord <- order(is.na(wk_num), wk_num, as.character(g_rows$week))
  g_ord <- g_rows[ord, , drop = FALSE]
  hw <- ifelse(
    g_ord$home_score == g_ord$away_score,
    NA_integer_,
    as.integer(g_ord$home_score > g_ord$away_score)
  )
  compute_classification_report(
    p_home    = g_ord$home_win_prob,
    home_won  = hw,
    home_team = g_ord$home_team,
    away_team = g_ord$away_team,
    period    = sprintf("Week %s", as.character(g_ord$week))
  )
}

run_nfl_accuracy_governance <- function(log_df = NULL) {
  cat("\n==================================================================\n")
  cat("     FORECAST ACCURACY GOVERNANCE & CALIBRATION ENGINE (NFL)       \n")
  cat("==================================================================\n\n")

  history_path <- if (exists("CACHE_ACCURACY_HISTORY")) CACHE_ACCURACY_HISTORY else file.path(CACHE_DIR, "accuracy_history.rds")
  if (!file.exists(history_path)) {
    cat(sprintf("[ACCURACY GOVERNANCE] Accuracy history not found: %s\n", history_path))
    return(invisible(FALSE))
  }

  acc_obj <- readRDS(history_path)

  # Extract all graded games from history
  if (!("newly_graded_games" %in% names(acc_obj)) || length(acc_obj$newly_graded_games) == 0) {
    cat("[ACCURACY GOVERNANCE] No graded games found in accuracy history.\n")
    return(invisible(FALSE))
  }

  all_games <- do.call(rbind, acc_obj$newly_graded_games)
  if (is.null(all_games) || nrow(all_games) == 0) {
    cat("[ACCURACY GOVERNANCE] Empty graded games table.\n")
    return(invisible(FALSE))
  }

  # A tied game has no winner and is left out (NFL_analytics#460). The scores are checked too:
  # if accuracy_tracker.R stopped before correcting its stored rows, they still name one.
  ties <- if (exists("CACHE_SCHEDULES") && file.exists(CACHE_SCHEDULES)) {
    sch <- readRDS(CACHE_SCHEDULES)
    unlist(lapply(unique(sch$season), function(s) tied_game_keys(sch, s)))
  }
  all_games <- all_games[!is.na(all_games$actual_winner) & !all_games$game_key %in% ties, , drop = FALSE]
  if (nrow(all_games) == 0) {
    cat("[ACCURACY GOVERNANCE] Every graded game was tied.\n")
    return(invisible(FALSE))
  }

  # Parse home team from game_key (season|week|away|home)
  parts <- strsplit(as.character(all_games$game_key), "\\|")
  all_games$home_team_name <- vapply(parts, function(p) p[4], character(1))
  all_games$home_win <- as.integer(all_games$actual_winner == all_games$home_team_name)

  gov <- compute_forecast_governance(all_games$predicted_win_prob, all_games$home_win)

  pred_log_df <- log_df
  if (is.null(pred_log_df)) {
    pred_log_path <- if (exists("CACHE_PREDICTION_ACCURACY_LOG")) {
      CACHE_PREDICTION_ACCURACY_LOG
    } else {
      file.path(CACHE_DIR, "prediction_accuracy_log.rds")
    }
    if (file.exists(pred_log_path)) {
      pred_log_df <- tryCatch(readRDS(pred_log_path), error = function(e) NULL)
    }
  }
  # Regular season only (NFL_analytics#518).
  if (!is.null(pred_log_df)) {
    sch_all <- if (exists("CACHE_SCHEDULES") && file.exists(CACHE_SCHEDULES)) readRDS(CACHE_SCHEDULES) else data.frame()
    pred_log_df <- regular_season_rows(pred_log_df, sch_all)
  }
  gov$classification <- compute_genuine_classification(pred_log_df)

  out_rds <- file.path(CACHE_DIR, "accuracy_governance.rds")
  saveRDS(gov, out_rds)

  cat(sprintf("[ACCURACY GOVERNANCE] Saved metrics to %s\n", out_rds))
  cat(sprintf("  -> Total Evaluated: %d | SU Acc: %.1f%% | Rolling 30 SU: %.1f%%\n",
              gov$total_games, gov$su_accuracy * 100, gov$rolling_su_accuracy * 100))
  cat(sprintf("  -> Brier Score: %.4f | BSS(50/50): +%.2f%% | Log-Loss: %.4f | ECE: %.4f\n",
              gov$brier_score, gov$brier_skill_score_tossup * 100, gov$log_loss, gov$ece))

  invisible(gov)
}

if (!interactive() && !nzchar(Sys.getenv("NFL_SKIP_STAGE_AUTORUN", ""))) {
  run_nfl_accuracy_governance()
}
