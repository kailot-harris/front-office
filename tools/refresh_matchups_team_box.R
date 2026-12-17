# ==============================================================================
# tools/refresh_matchups_team_box.R  (issue #171)
# Refreshes cache/matchups_team_box_<season>.rds from hoopR BEFORE the XGBoost
# TreeSHAP stage (8.6). xgboost_shap_engine.R derives each game's prior-games
# counts and rolling features from this cache, but until now only
# build_matchups_dataset.R (stage 9) refreshed it, so SHAP always ran on the
# previous run's box scores -- one day stale on the first run of each day.
#
# Semantics match build_matchups_dataset.R's fetch_or_cache(): a successful, non-
# empty pull overwrites the cache; a failed or empty pull leaves the existing
# cache untouched (warn, never throw). Stage 9 still pulls again and so stays
# self-sufficient when run alone.
# ==============================================================================

# Atomic writes (NBA_analytics#514). The pipeline has them from config.R; when
# this file is loaded on its own (source() or sys.source()), load
# R/atomic_write.R from the repo root, found from this file's own path, else
# the working directory.
if (!exists("write_atomic", mode = "function")) {
  .aw_file <- local({
    roots <- character(0)
    for (fr in sys.frames()) {
      # `ofile` is source()'s file; `file` is sys.source()'s.
      for (v in c("ofile", "file")) {
        o <- tryCatch(get(v, envir = fr, inherits = FALSE), error = function(e) NULL)
        if (is.character(o) && length(o) == 1L && nzchar(o) && grepl("\\.R$", o, ignore.case = TRUE)) {
          roots <- c(roots, dirname(o), dirname(dirname(o)))
        }
      }
    }
    hits <- file.path(c(roots, getwd()), "R", "atomic_write.R")
    hits[file.exists(hits)][1]
  })
  if (!is.na(.aw_file)) source(.aw_file, local = TRUE)
  rm(.aw_file)
}

refresh_matchups_team_box <- function(season = NULL, path = NULL, pull = NULL,
                                      fallback = NULL, today = Sys.Date()) {
  if (is.null(season)) season <- MATCHUPS_HOOPR_SEASON
  if (is.null(path))   path   <- CACHE_MATCHUPS_TEAM_BOX(season)
  if (is.null(pull))   pull   <- function() hoopR::load_nba_team_box(seasons = season)
  # fallback (current season only): espn_fallback_config("team_box") from
  # pbp_espn_fallback.R. Games the release lacks are fetched per game from ESPN.
  prior <- if (!is.null(fallback) && file.exists(path)) tryCatch(readRDS(path), error = function(e) NULL) else NULL
  got <- tryCatch(as.data.frame(pull()), error = function(e) {
    cat(sprintf(">>> [WARN] refresh_matchups_team_box: live pull failed: %s
", conditionMessage(e)))
    NULL
  })
  if (!is.null(fallback)) {
    base <- if (!is.null(got) && nrow(got) > 0) got else prior
    if (!is.null(base) && nrow(base) > 0) {
      out <- espn_fallback_apply(base, prior, fallback, today = today, tag = "TEAM_BOX")
      dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
      write_rds_atomic(out, path)
      cat(sprintf(">>> refresh_matchups_team_box: cached %d rows (%d per-game ESPN fallback games) to %s
",
                  nrow(out), length(espn_fallback_ids(out)), basename(path)))
      return(invisible("refreshed"))
    }
  }
  if (!is.null(got) && nrow(got) > 0) {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    write_rds_atomic(got, path)
    cat(sprintf(">>> refresh_matchups_team_box: cached %d rows to %s
", nrow(got), basename(path)))
    return(invisible("refreshed"))
  }
  if (!is.null(got)) {
    cat(">>> [WARN] refresh_matchups_team_box: live pull returned 0 rows; keeping existing cache.
")
  }
  invisible(if (file.exists(path)) "kept" else "missing")
}

run_refresh_matchups_team_box <- function() {
  source("pbp_cache_utils.R")
  source("pbp_espn_fallback.R")
  fb <- if (MATCHUPS_HOOPR_SEASON == CURRENT_SEASON) espn_fallback_config("team_box") else NULL
  refresh_matchups_team_box(fallback = fb)
}
