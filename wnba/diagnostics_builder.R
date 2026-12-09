# ==============================================================================
# diagnostics_builder.R — Published model diagnostics (projections_diagnostics.json)
#
# Every figure is computed from the calibration set. With no usable rows the
# payload says so: zero resolved games, NA metrics (serialized as JSON null by
# the exporter) and empty arrays.
# ==============================================================================

if (!exists("compute_classification_report", mode = "function")) {
  .cls_candidates <- c(
    "classification_metrics.R",
    file.path("..", "classification_metrics.R"),
    file.path("..", "..", "classification_metrics.R")
  )
  .cls_hit <- .cls_candidates[file.exists(.cls_candidates)][1]
  if (!is.na(.cls_hit)) source(.cls_hit, local = FALSE)
}

unavailable_wnba_diagnostics <- function() {
  list(
    totalResolvedGames   = 0L,
    overallAccuracy      = NA_real_,
    brierScore           = NA_real_,
    brierSkillScore      = NA_real_,
    logLoss              = NA_real_,
    homeWinRate          = NA_real_,
    calibration          = list(),
    accuracyDrift        = list(),
    residualDistribution = list(),
    classification       = compute_classification_report(
      numeric(), integer(), character(), character(), character()
    )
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
  brier_raw <- mean((p_win - y_true)^2)
  brier <- round(brier_raw, 4)
  # Brier skill score against a coin flip (Brier 0.25), the NBA repo's field and
  # definition: 1 - brier / 0.25, from the UNROUNDED Brier, then rounded.
  brier_skill <- round(1 - brier_raw / 0.25, 4)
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
    list(bucket = "< -0.8",       count = sum(residuals < -0.8),                           label = "Extreme Under-forecast"),
    list(bucket = "-0.8 to -0.6", count = sum(residuals >= -0.8 & residuals < -0.6),       label = "Severe Under-forecast"),
    list(bucket = "-0.6 to -0.4", count = sum(residuals >= -0.6 & residuals < -0.4),       label = "Large Under-forecast"),
    list(bucket = "-0.4 to -0.2", count = sum(residuals >= -0.4 & residuals < -0.2),       label = "Moderate Under-forecast"),
    list(bucket = "-0.2 to 0.0",  count = sum(residuals >= -0.2 & residuals < 0.0),        label = "Slight Under-forecast"),
    list(bucket = "0.0 to 0.2",   count = sum(residuals >= 0.0 & residuals <= 0.2),        label = "Slight Over-forecast"),
    list(bucket = "0.2 to 0.4",   count = sum(residuals > 0.2 & residuals <= 0.4),         label = "Moderate Over-forecast"),
    list(bucket = "0.4 to 0.6",   count = sum(residuals > 0.4 & residuals <= 0.6),         label = "Large Over-forecast"),
    list(bucket = "0.6 to 0.8",   count = sum(residuals > 0.6 & residuals <= 0.8),         label = "Severe Over-forecast"),
    list(bucket = "> 0.8",        count = sum(residuals > 0.8),                            label = "Extreme Over-forecast")
  )

  # Classification report on the calibration set (period = season, chronological)
  cls_df <- calib_df
  if ("season" %in% names(cls_df)) {
    ord <- if ("game_date" %in% names(cls_df)) {
      order(cls_df$season, cls_df$game_date, na.last = TRUE)
    } else {
      order(cls_df$season, na.last = TRUE)
    }
    cls_df <- cls_df[ord, , drop = FALSE]
  }
  cls_p  <- cls_df$.pred_Win
  cls_y  <- as.integer(cls_df$target_home_win == "Win")
  cls_ht <- if ("home_team" %in% names(cls_df)) as.character(cls_df$home_team) else rep("", nrow(cls_df))
  cls_at <- if ("away_team" %in% names(cls_df)) as.character(cls_df$away_team) else rep("", nrow(cls_df))
  cls_pd <- if ("season" %in% names(cls_df)) as.character(cls_df$season) else rep("", nrow(cls_df))
  cls_report <- compute_classification_report(cls_p, cls_y, cls_ht, cls_at, cls_pd)

  list(
    totalResolvedGames   = as.integer(total_resolved),
    overallAccuracy      = overall_acc,
    brierScore           = brier,
    brierSkillScore      = brier_skill,
    logLoss              = log_loss,
    homeWinRate          = home_win_rate,
    calibration          = bins_list,
    accuracyDrift        = drift_list,
    residualDistribution = residual_dist,
    classification       = cls_report
  )
}

#' Build separate live-forecast classification block from prediction_accuracy_log.rds.
#' Never pooled with the historical calibration set above.
build_live_forecast_diagnostics <- function(log_df) {
  empty_cls <- compute_classification_report(
    numeric(), integer(), character(), character(), character()
  )
  if (is.null(log_df) || !is.data.frame(log_df) || nrow(log_df) == 0L ||
      !("status" %in% names(log_df))) {
    return(list(
      totalResolvedGames = 0L,
      overallAccuracy    = NA_real_,
      classification     = empty_cls
    ))
  }

  keep <- !is.na(log_df$status) & as.character(log_df$status) == "RESOLVED"
  if ("is_synthetic" %in% names(log_df)) {
    syn <- log_df$is_synthetic
    keep <- keep & (is.na(syn) | !as.logical(syn))
  }

  res_df <- log_df[keep, , drop = FALSE]
  if (nrow(res_df) == 0L) {
    return(list(
      totalResolvedGames = 0L,
      overallAccuracy    = NA_real_,
      classification     = empty_cls
    ))
  }

  if ("game_date" %in% names(res_df)) {
    gd <- suppressWarnings(as.Date(as.character(res_df$game_date)))
    ord <- order(gd, na.last = TRUE)
    res_df <- res_df[ord, , drop = FALSE]
    gd <- gd[ord]
    pd <- ifelse(is.na(gd), "", format(gd, "%b %Y"))
  } else {
    pd <- rep("", nrow(res_df))
  }

  p_home <- if ("predicted_home_win_prob" %in% names(res_df)) {
    suppressWarnings(as.numeric(res_df$predicted_home_win_prob))
  } else {
    rep(NA_real_, nrow(res_df))
  }
  ht <- if ("home_team" %in% names(res_df)) as.character(res_df$home_team) else rep("", nrow(res_df))
  at <- if ("away_team" %in% names(res_df)) as.character(res_df$away_team) else rep("", nrow(res_df))
  aw <- if ("actual_winner" %in% names(res_df)) as.character(res_df$actual_winner) else rep(NA_character_, nrow(res_df))
  home_won <- ifelse(!is.na(aw) & !is.na(ht) & nzchar(aw) & nzchar(ht), as.integer(aw == ht), NA_integer_)

  cls <- compute_classification_report(p_home, home_won, ht, at, pd)
  list(
    totalResolvedGames = cls$games,
    overallAccuracy    = cls$metrics$accuracy,
    classification     = cls
  )
}
