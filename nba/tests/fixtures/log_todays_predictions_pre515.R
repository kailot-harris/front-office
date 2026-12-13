# Frozen copy of log_todays_predictions() from origin/main at commit add07906,
# before NBA_analytics#515. tests/test_daily_forecast_logger.R checks that, with the
# game-day switch off, the current function behaves byte-identically to this one.
log_todays_predictions <- function(slate = NULL, spine = NULL,
                                   existing_log = NULL, persist = TRUE) {
  if (is.null(slate)) {
    today <- Sys.Date()
    is_tuesday <- identical(weekdays(today), "Tuesday")
    force_run <- nzchar(Sys.getenv("NBA_FORCE_PROJECT_WEEK"))

    if (!is_tuesday && !force_run) {
      cat(sprintf("[PREDICTION LOG] Non-Tuesday cadence (%s); weekly schedule projection skipped (runs on Tuesdays).\n",
                  format(today, "%A")))
      return(invisible(if (is.null(existing_log)) get_prediction_log() else existing_log))
    }

    pwp_path <- file.path(PROJECT_DIR, "tools", "project_week_predictions.R")
    if (!file.exists(pwp_path)) {
      cat(sprintf("[PREDICTION LOG] %s not found; skipping weekly projection.\n", pwp_path))
      return(invisible(if (is.null(existing_log)) get_prediction_log() else existing_log))
    }

    cat(sprintf("[PREDICTION LOG] Running weekly prediction projector (%s cadence)...\n",
                format(today, "%A")))
    pwp_env <- new.env(parent = .GlobalEnv)
    sys.source(pwp_path, envir = pwp_env)
    if (exists("main", envir = pwp_env, mode = "function")) {
      pwp_env$main(do_write = isTRUE(persist))
    }
    return(invisible(get_prediction_log()))
  }

  if (nrow(slate) == 0) {
    cat("[PREDICTION LOG] 0 games in slate; skipping prediction logging.\n")
    return(invisible(NULL))
  }

  new_rows <- .build_slate_rows(slate)
  if (nrow(new_rows) == 0) return(invisible(NULL))

  # GUARD 1: predicted_winner must be derivable from this row's own teams and
  # probability. These rows were just computed here, so a violation is a code
  # bug and must not be published.
  .check_predicted_winner_consistency(new_rows, label = "parsed active slate",
                                      strict = TRUE)

  # GUARD 2: the (game_date, home_team, away_team) triple must be a real
  # scheduled game. See the SCHEDULE SPINE CONTRACT note at the top of this file.
  if (is.null(spine)) spine <- .load_schedule_spine()
  checked <- .validate_slate_against_spine(new_rows, spine)
  if (!isTRUE(checked$spine_available)) {
    cat(paste0("[PREDICTION LOG] WARNING: no schedule spine available - slate ",
               "rows written WITHOUT the (date, home, away) contract check.\n"))
  }
  .report_spine_rejections(checked$rejected)
  new_rows <- checked$accepted

  if (nrow(new_rows) > 0) {
    cat(sprintf("[PREDICTION LOG] %d slate row(s) validated against the schedule spine.\n",
                nrow(new_rows)))
  }
  if (nrow(new_rows) == 0) {
    cat("[PREDICTION LOG] No slate rows survived the schedule spine contract; nothing logged.\n")
    return(invisible(existing_log))
  }

  if (is.null(existing_log)) existing_log <- get_prediction_log()

  # Correcting upsert, NOT anti_join(by = "game_id"): a stored PENDING row with
  # the wrong teams has to be repairable on the next run (issue 24).
  res         <- .upsert_predictions(existing_log, new_rows)
  updated_log <- res$log

  if (res$n_inserted == 0L && res$n_corrected == 0L) {
    cat("[PREDICTION LOG] All active slate predictions are already logged.\n")
    return(invisible(existing_log))
  }

  if (isTRUE(persist)) {
    saveRDS(updated_log, PRED_LOG_RDS)
    utils::write.csv(updated_log, PRED_LOG_CSV, row.names = FALSE, na = "")
  }

  cat(sprintf(paste0(
    "[PREDICTION LOG] Logged %d new PENDING prediction(s), corrected %d stored ",
    "row(s), left %d unchanged%s.\n"),
    res$n_inserted, res$n_corrected, res$n_unchanged,
    if (res$n_locked > 0) sprintf(", %d graded row(s) need manual repair", res$n_locked) else ""))
  invisible(updated_log)
}
