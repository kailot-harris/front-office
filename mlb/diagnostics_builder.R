# ==============================================================================
# diagnostics_builder.R - walk-forward model diagnostics for the web payload
#
# Every figure is computed from the Elo history passed in. With 50 or fewer
# usable rows there are no figures: metrics are NA (JSON null) and the arrays
# are empty. Used by tools/export_web_data.R.
# ==============================================================================

#' Build projections_diagnostics.json content (without generated_at)
#'
#' @param elo_hist Data frame with home_win_prob and home_won, in
#'   chronological order.
#' @return List matching the web ModelDiagnostics payload. Serialize with
#'   na = "null".
build_mlb_diagnostics <- function(elo_hist) {
  h <- as.data.frame(elo_hist)
  if (nrow(h) > 0) {
    h <- h[!is.na(h$home_win_prob) & !is.na(h$home_won), , drop = FALSE]
  }
  n_res <- nrow(h)

  if (n_res <= 50) {
    return(list(
      totalResolvedGames   = 0L,
      overallAccuracy      = NA_real_,
      brierScore           = NA_real_,
      brierSkillScore      = NA_real_,
      logLoss              = NA_real_,
      homeWinRate          = NA_real_,
      weightedCalibError   = NA_real_,
      calibration          = list(),
      accuracyDrift        = list(),
      residualDistribution = list()
    ))
  }

  p <- pmax(1e-6, pmin(1 - 1e-6, h$home_win_prob))
  y <- as.numeric(h$home_won)

  brier_val <- round(mean((p - y)^2), 4)
  logloss_val <- round(-mean(y * log(p) + (1 - y) * log(1 - p)), 4)
  acc_val <- round(mean((p >= 0.5) == (y == 1)), 4)
  hwr_val <- round(mean(y), 4)

  # 7 calibration bins matching MLB probability distribution (35% to 70%)
  breaks_vec <- c(0.0, 0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 1.0)
  labels_vec <- c("<40%", "40-45%", "45-50%", "50-55%", "55-60%", "60-65%", "65%+")
  mids_vec   <- c(0.375, 0.425, 0.475, 0.525, 0.575, 0.625, 0.675)
  bin_idx    <- as.integer(cut(p, breaks = breaks_vec, include.lowest = TRUE))

  counts    <- vapply(seq_along(labels_vec), function(i) sum(bin_idx == i), integer(1))
  mean_pred <- vapply(seq_along(labels_vec), function(i) {
    if (counts[i] > 0) mean(h$home_win_prob[bin_idx == i]) else NA_real_
  }, numeric(1))
  observed  <- vapply(seq_along(labels_vec), function(i) {
    if (counts[i] > 0) mean(y[bin_idx == i]) else NA_real_
  }, numeric(1))

  calib_list <- lapply(seq_along(labels_vec), function(i) {
    list(
      bin               = labels_vec[i],
      midpoint          = mids_vec[i],
      count             = counts[i],
      meanPredictedProb = round(mean_pred[i], 4),
      empiricalWinRate  = round(observed[i], 4)
    )
  })

  # Count-weighted gap between predicted and observed over the published bins,
  # taken from the unrounded bin means.
  filled <- counts > 0
  calib_error <- sum(counts[filled] * abs(mean_pred[filled] - observed[filled])) / sum(counts[filled])

  # Early / Mid / Late chronological splits: only those that hold games, each
  # labelled with the first and last game number it actually contains.
  split_spec <- list(
    list(name = "Early", first = 1L,    last = 300L),
    list(name = "Mid",   first = 301L,  last = 1200L),
    list(name = "Late",  first = 1201L, last = n_res)
  )
  split_spec <- Filter(function(s) s$first <= n_res, split_spec)
  drift_list <- lapply(split_spec, function(s) {
    last <- min(s$last, n_res)
    sub <- h[s$first:last, , drop = FALSE]
    list(
      season     = sprintf("%s (Games %d-%d)", s$name, s$first, as.integer(last)),
      games      = nrow(sub),
      accuracy   = round(mean((sub$home_win_prob >= 0.5) == (sub$home_won == 1)), 4),
      brierScore = round(mean((sub$home_win_prob - sub$home_won)^2), 4)
    )
  })

  # Residual distribution (predicted prob - outcome)
  resid <- p - y
  resid_list <- list(
    list(bucket = "< -0.50",        count = sum(resid < -0.50),                    label = "Heavy Road Upset"),
    list(bucket = "-0.50 to -0.35", count = sum(resid >= -0.50 & resid < -0.35),   label = "Moderate Home Win"),
    list(bucket = "-0.35 to 0.00",  count = sum(resid >= -0.35 & resid < 0.00),    label = "Expected Favorite Win"),
    list(bucket = "0.00 to 0.35",   count = sum(resid >= 0.00 & resid < 0.35),     label = "Expected Road Win"),
    list(bucket = "0.35 to 0.50",   count = sum(resid >= 0.35 & resid < 0.50),     label = "Moderate Road Win"),
    list(bucket = "> 0.50",         count = sum(resid >= 0.50),                    label = "Heavy Home Upset")
  )

  list(
    totalResolvedGames   = n_res,
    overallAccuracy      = acc_val,
    brierScore           = brier_val,
    brierSkillScore      = round(1 - (brier_val / 0.2500), 4),
    logLoss              = logloss_val,
    homeWinRate          = hwr_val,
    weightedCalibError   = round(calib_error, 4),
    calibration          = calib_list,
    accuracyDrift        = drift_list,
    residualDistribution = resid_list
  )
}
