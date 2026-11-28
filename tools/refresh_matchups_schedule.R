# ==============================================================================
# tools/refresh_matchups_schedule.R  (issue #273)
# Refreshes cache/matchups_schedule_<season>.rds from hoopR BEFORE the first stage
# that reads it. season_simulator.R, prediction_accuracy_logger.R and
# xgboost_shap_engine.R (8.6) all read this cache, but until now only
# build_matchups_dataset.R (stage 9) refreshed it, so games the league added to
# the schedule that day (e.g. NBA Cup week games) were invisible to the simulator
# and to TreeSHAP until the next run, and published without SHAP explanations.
#
# Semantics match build_matchups_dataset.R's fetch_or_cache() and the team-box
# refresher (issue #171): a successful, non-empty pull overwrites the cache; a
# failed or empty pull leaves the existing cache untouched (warn, never throw).
# Stage 9 still pulls again and so stays self-sufficient when run alone.
# ==============================================================================

refresh_matchups_schedule <- function(season = NULL, path = NULL, pull = NULL) {
  if (is.null(season)) season <- MATCHUPS_HOOPR_SEASON
  if (is.null(path))   path   <- CACHE_MATCHUPS_SCHEDULE(season)
  if (is.null(pull))   pull   <- function() hoopR::load_nba_schedule(seasons = season)
  got <- tryCatch(as.data.frame(pull()), error = function(e) {
    cat(sprintf(">>> [WARN] refresh_matchups_schedule: live pull failed: %s\n", conditionMessage(e)))
    NULL
  })
  if (!is.null(got) && nrow(got) > 0) {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    saveRDS(got, path)
    cat(sprintf(">>> refresh_matchups_schedule: cached %d rows to %s\n", nrow(got), basename(path)))
    return(invisible("refreshed"))
  }
  if (!is.null(got)) {
    cat(">>> [WARN] refresh_matchups_schedule: live pull returned 0 rows; keeping existing cache.\n")
  }
  invisible(if (file.exists(path)) "kept" else "missing")
}

run_refresh_matchups_schedule <- function() refresh_matchups_schedule()
