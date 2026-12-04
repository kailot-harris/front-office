# ==============================================================================
# accuracy_governance.R — Forecast Governance & Calibration Engine
#
# GitHub issue #17 (Part of epic #31).
# Evaluates model forecast quality without betting or financial grading:
#   - Straight-Up (SU) Accuracy: Season-to-date and rolling 30-game accuracy.
#   - Brier Skill Score (BSS): Evaluated against naive benchmarks:
#       1) 50/50 toss-up baseline (Brier = 0.2500)
#       2) Home-team-always-wins empirical baseline
#   - Multi-class / Binary Log-Loss: Penalizes overconfident mispredictions.
#   - Expected Calibration Error (ECE) & 10-decile reliability bin table.
#
# Generates cache/accuracy_governance.rds and exports summary metrics.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

if (!exists(".LOG_SCRIPT", inherits = FALSE)) {
  .LOG_SCRIPT <- "accuracy_governance.R"
}

if (!exists("CACHE_DIR", inherits = FALSE)) {
  CACHE_DIR <- if (exists("PROJECT_DIR", inherits = FALSE)) file.path(PROJECT_DIR, "cache") else "cache"
}

if (!exists("compute_classification_report", mode = "function", inherits = TRUE)) {
  .cls_path <- if (file.exists("classification_metrics.R")) {
    "classification_metrics.R"
  } else if (exists("PROJECT_DIR", inherits = TRUE) &&
             file.exists(file.path(PROJECT_DIR, "classification_metrics.R"))) {
    file.path(PROJECT_DIR, "classification_metrics.R")
  } else {
    NULL
  }
  if (!is.null(.cls_path)) {
    source(.cls_path, local = TRUE)
  }
}

#' Compute Forecast Governance Metrics
#'
#' @param p_pred Numeric vector of predicted home win probabilities [0, 1].
#' @param y_obs Numeric/logical vector of actual home outcomes (1 = Home Win, 0 = Away Win).
#' @param n_bins Integer number of calibration decile bins (default: 10).
#' @param rolling_window Integer rolling game window size (default: 30).
#' @return List of governance metrics and calibration deciles.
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
    err <- abs(mean_p - obs_rate)

    if (cnt > 0L) {
      weighted_calib_error <- weighted_calib_error + (cnt / n) * err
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

#' Run Accuracy Governance Stage for MLB
#'
#' @param history_file Optional path to mlb_elo_history.rds (defaults to pipeline cache).
#' @param out_rds Optional output path for accuracy_governance.rds.
run_mlb_accuracy_governance <- function(history_file = NULL, out_rds = NULL) {
  if (exists("log_info")) log_info("Running MLB forecast governance engine...", script = "accuracy_governance.R")
  
  if (is.null(history_file)) {
    history_file <- if (exists("cache_path")) cache_path("ratings", "mlb_elo_history.rds", create = FALSE)
                    else file.path(CACHE_DIR, "ratings", "mlb_elo_history.rds")
  }
  if (is.null(out_rds)) {
    out_rds <- file.path(CACHE_DIR, "accuracy_governance.rds")
  }
  
  if (!file.exists(history_file)) {
    if (exists("log_warn")) log_warn(sprintf("MLB history cache not found: %s", history_file), script = "accuracy_governance.R")
    return(invisible(FALSE))
  }
  
  h <- readRDS(history_file)
  valid <- !is.na(h$home_win_prob) & !is.na(h$home_won)
  h <- h[valid, ]
  
  gov <- compute_forecast_governance(h$home_win_prob, h$home_won)
  if (exists("compute_classification_report", mode = "function", inherits = TRUE)) {
    n_h <- nrow(h)
    date_col <- if ("game_date" %in% names(h)) h$game_date else if ("date" %in% names(h)) h$date else NULL
    h_ord <- h
    if (!is.null(date_col)) {
      d <- suppressWarnings(as.Date(substr(as.character(date_col), 1, 10)))
      if (any(!is.na(d))) {
        ord <- order(d, na.last = TRUE)
        h_ord <- h[ord, , drop = FALSE]
        d_ord <- d[ord]
        pd <- ifelse(is.na(d_ord), "All", format(d_ord, "%b %Y"))
      } else {
        pd <- rep("All", n_h)
      }
    } else {
      pd <- rep("All", n_h)
    }
    ht <- if ("home_team_name" %in% names(h_ord)) as.character(h_ord$home_team_name) else rep("", n_h)
    at <- if ("away_team_name" %in% names(h_ord)) as.character(h_ord$away_team_name) else rep("", n_h)
    gov$classification <- compute_classification_report(
      p_home    = h_ord$home_win_prob,
      home_won  = as.integer(h_ord$home_won),
      home_team = ht,
      away_team = at,
      period    = pd
    )
  }
  saveRDS(gov, out_rds)
  
  if (exists("log_info")) {
    log_info(sprintf("MLB Governance: N=%d SU=%.1f%% Brier=%.4f BSS(50/50)=+%.2f%% ECE=%.4f",
                     gov$total_games, gov$su_accuracy * 100, gov$brier_score,
                     gov$brier_skill_score_tossup * 100, gov$ece),
             script = "accuracy_governance.R")
  }
  invisible(gov)
}

if (!interactive() && !nzchar(Sys.getenv("MLB_SKIP_STAGE_AUTORUN", ""))) {
  # Auto-run if executed standalone
  run_mlb_accuracy_governance()
}
