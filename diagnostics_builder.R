# ==============================================================================
# diagnostics_builder.R — Published model diagnostics (projections_diagnostics.json)
#
# Every figure is computed from the calibration set. With no usable rows the
# payload says so: zero resolved games, NA metrics (serialized as JSON null by
# the exporter) and empty arrays.
# ==============================================================================

unavailable_wnba_diagnostics <- function() {
  list(
    totalResolvedGames   = 0L,
    overallAccuracy      = NA_real_,
    brierScore           = NA_real_,
    logLoss              = NA_real_,
    homeWinRate          = NA_real_,
    calibration          = list(),
    accuracyDrift        = list(),
    residualDistribution = list()
  )
}

#' Build model diagnostics from the calibration set
#'
#' @param calib_df data.frame with `.pred_Win`, `target_home_win` ("Win"/"Loss")
#'   and optionally `season`, or NULL when no calibration set is cached. Rows
#'   missing a probability or an outcome are not counted.
build_wnba_diagnostics <- function(calib_df) {
  if (is.null(calib_df) || nrow(calib_df) == 0 ||
      !all(c(".pred_Win", "target_home_win") %in% names(calib_df))) {
    return(unavailable_wnba_diagnostics())
  }

  usable <- !is.na(calib_df$.pred_Win) & !is.na(calib_df$target_home_win)
  calib_df <- calib_df[usable, , drop = FALSE]
  if (nrow(calib_df) == 0) return(unavailable_wnba_diagnostics())

  p_win <- calib_df$.pred_Win
  y_true <- as.integer(calib_df$target_home_win == "Win")

  total_resolved <- nrow(calib_df)
  overall_acc <- round(mean((p_win >= 0.5) == y_true), 4)
  brier <- round(mean((p_win - y_true)^2), 4)
  eps <- 1e-15
  p_clamped <- pmax(eps, pmin(1 - eps, p_win))
  log_loss <- round(-mean(y_true * log(p_clamped) + (1 - y_true) * log(1 - p_clamped)), 4)
  home_win_rate <- round(mean(y_true), 4)

  # Calibration Bins (10 bins: 0-10%, 10-20%, ..., 90-100%)
  bins_list <- list()
  cuts <- seq(0, 1, by = 0.1)
  for (b in 1:10) {
    low <- cuts[b]
    high <- cuts[b + 1]
    mask <- if (b == 10) (p_win >= low & p_win <= high) else (p_win >= low & p_win < high)
    cnt <- sum(mask)
    mean_p <- if (cnt > 0) round(mean(p_win[mask]), 3) else NA_real_
    emp_rate <- if (cnt > 0) round(mean(y_true[mask]), 3) else NA_real_

    bins_list[[b]] <- list(
      bin               = sprintf("%d-%d%%", as.integer(low * 100), as.integer(high * 100)),
      midpoint          = round((low + high) / 2, 2),
      count             = as.integer(cnt),
      meanPredictedProb = mean_p,
      empiricalWinRate  = emp_rate
    )
  }

  # Accuracy Drift by season
  drift_list <- list()
  if ("season" %in% names(calib_df)) {
    seasons <- sort(unique(calib_df$season))
    for (s in seasons) {
      s_mask <- !is.na(calib_df$season) & calib_df$season == s
      s_cnt <- sum(s_mask)
      if (s_cnt > 0) {
        s_p <- p_win[s_mask]
        s_y <- y_true[s_mask]
        s_acc <- round(mean((s_p >= 0.5) == s_y), 3)
        s_brier <- round(mean((s_p - s_y)^2), 4)
        drift_list[[length(drift_list) + 1]] <- list(
          season     = as.character(s),
          games      = as.integer(s_cnt),
          accuracy   = s_acc,
          brierScore = s_brier
        )
      }
    }
  }

  # Residual distribution (residual = p_win - y_true)
  residuals <- p_win - y_true
  residual_dist <- list(
    list(bucket = "< -0.4",       count = sum(residuals < -0.4),                     label = "Large Under-forecast"),
    list(bucket = "-0.4 to -0.2", count = sum(residuals >= -0.4 & residuals < -0.2), label = "Moderate Under-forecast"),
    list(bucket = "-0.2 to 0.2",  count = sum(residuals >= -0.2 & residuals <= 0.2), label = "Well Calibrated"),
    list(bucket = "0.2 to 0.4",   count = sum(residuals > 0.2 & residuals <= 0.4),   label = "Moderate Over-forecast"),
    list(bucket = "> 0.4",        count = sum(residuals > 0.4),                      label = "Large Over-forecast")
  )

  list(
    totalResolvedGames   = as.integer(total_resolved),
    overallAccuracy      = overall_acc,
    brierScore           = brier,
    logLoss              = log_loss,
    homeWinRate          = home_win_rate,
    calibration          = bins_list,
    accuracyDrift        = drift_list,
    residualDistribution = residual_dist
  )
}
