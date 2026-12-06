# ==============================================================================
# tools/export_flow_predictions.R  (NFL_analytics#297)
#
# Writes web/public/data/flow/_predictions.json: the pre-game prediction the
# prediction log (cache/prediction_accuracy_log.rds) holds for each game,
# keyed by ESPN event id. The game-flow archiver (web/scripts/archive-flow.mjs)
# reads it as a fallback for a game's pre-game margin when the current slate
# (matchups_current_week.json) has no entry for that game, so a backfilled
# game's win-probability line is rebuilt from the logged prediction, never
# from today's model.
#
#   Rscript tools/export_flow_predictions.R [--log=<path to prediction_accuracy_log.rds>]
#
# The log is read only. Its path is, in order: --log=<path>, the env var
# NFL_PREDICTION_LOG, else config.R's CACHE_PREDICTION_ACCURACY_LOG. The
# project root is NFL_PROJECT_DIR, else this script's own folder's parent,
# else a working directory holding config.R.
#
# Output carries predictions only:
#   { generated_at, predictions: [ { espn_event_id, predicted_home_margin, logged_at } ] }
#   * predicted_home_margin: the log's projected_margin (home minus away points,
#     positive = home favored; the same convention as matchups_current_week.json).
#   * logged_at: when the log recorded that prediction (UTC, ISO 8601).
#   * One entry per game. When the log holds more than one row for a game, the
#     last one logged before kickoff is used; a game with no row logged before
#     kickoff keeps its latest row (the log's walk-forward reconstruction,
#     log_source BACKTEST_PREWEEK, built from data available before the game).
#   * Game ids map to ESPN event ids through web/public/data/nfl_team_crosswalk.json;
#     the export stops without writing if any logged game has no event id.
# ==============================================================================

resolve_project_root <- function() {
  env <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (nzchar(env) && file.exists(file.path(env, "config.R"))) return(normalizePath(env, winslash = "/"))
  file_arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
  if (length(file_arg) > 0) {
    root <- dirname(dirname(normalizePath(sub("^--file=", "", file_arg[1]), winslash = "/", mustWork = FALSE)))
    if (file.exists(file.path(root, "config.R"))) return(root)
  }
  if (file.exists("config.R")) return(normalizePath(".", winslash = "/"))
  stop("export_flow_predictions: cannot find the project root (set NFL_PROJECT_DIR)")
}

#' One prediction per game: the last row logged before kickoff, else the latest row.
pick_prediction_rows <- function(log_df) {
  stopifnot(all(c("game_id", "projected_margin", "logged_at", "kickoff_time") %in% names(log_df)))
  log_df <- log_df[!is.na(log_df$game_id) & is.finite(log_df$projected_margin) & !is.na(log_df$logged_at), , drop = FALSE]
  rows <- lapply(split(seq_len(nrow(log_df)), log_df$game_id), function(idx) {
    g <- log_df[idx, , drop = FALSE]
    pre <- !is.na(g$kickoff_time) & g$logged_at < g$kickoff_time
    pool <- if (any(pre)) g[pre, , drop = FALSE] else g
    pool[order(pool$logged_at, decreasing = TRUE)[1], , drop = FALSE]
  })
  do.call(rbind, rows)
}

build_flow_predictions <- function(log_df, crosswalk_games, now = Sys.time()) {
  picked <- pick_prediction_rows(log_df)
  event_of <- setNames(as.character(crosswalk_games$espn_event_id), as.character(crosswalk_games$game_id))
  ev <- unname(event_of[as.character(picked$game_id)])
  if (any(is.na(ev) | !nzchar(ev))) {
    stop(sprintf("export_flow_predictions: no ESPN event id for %s", paste(picked$game_id[is.na(ev) | !nzchar(ev)], collapse = ", ")))
  }
  if (anyDuplicated(ev)) stop("export_flow_predictions: two games map to one ESPN event id")
  ord <- order(ev)
  iso <- function(t) format(as.POSIXct(t), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  list(
    generated_at = iso(now),
    predictions = lapply(ord, function(i) list(
      espn_event_id = ev[i],
      predicted_home_margin = round(as.numeric(picked$projected_margin[i]), 2),
      logged_at = iso(picked$logged_at[i])
    ))
  )
}

export_flow_predictions <- function(log_path = NULL) {
  root <- resolve_project_root()
  setwd(root)
  source("config.R")
  if (is.null(log_path) || !nzchar(log_path)) log_path <- Sys.getenv("NFL_PREDICTION_LOG", "")
  if (!nzchar(log_path)) log_path <- CACHE_PREDICTION_ACCURACY_LOG
  if (!file.exists(log_path)) stop(sprintf("export_flow_predictions: prediction log not found: %s", log_path))
  log_df <- as.data.frame(readRDS(log_path))
  xw <- jsonlite::fromJSON(WEB_JSON_TEAM_CROSSWALK)$games
  out <- build_flow_predictions(log_df, xw)
  out_file <- file.path(WEB_DATA_DIR, "flow", "_predictions.json")
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, pretty = TRUE, digits = NA), out_file, useBytes = TRUE)
  cat(sprintf("export_flow_predictions: wrote %d predictions to %s\n", length(out$predictions), out_file))
  invisible(out)
}

if (!interactive()) {
  log_arg <- sub("^--log=", "", grep("^--log=", commandArgs(trailingOnly = TRUE), value = TRUE))
  export_flow_predictions(if (length(log_arg) > 0) log_arg[1] else NULL)
}
