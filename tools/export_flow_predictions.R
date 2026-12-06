# ==============================================================================
# tools/export_flow_predictions.R - logged pre-game predictions for the game-flow
# archive (NBA_analytics#386)
#
# Writes web/public/data/flow/_predictions.json: for every game of the season
# that the prediction accuracy log holds a pre-game prediction for, the ESPN
# event id, the logged home-perspective margin and home win probability, and the
# time the prediction was logged. The flow archiver (web/lib/flow/wpInputs.ts)
# reads it as a fallback when the current matchups slate has no entry for a
# game, so a backfilled game's win-probability line is rebuilt from the
# prediction actually logged before it, never from today's model.
#
# Carries predictions only: no team ratings, no model components, no pricing
# fields, no paths.
#
# GAME KEY. Most rows of this season's log carry the ESPN event id. Rows logged
# before the ESPN ids were known carry the repo's own hash ids; those are mapped
# the way build_matchups_dataset.R joins the log to the schedule: game date plus
# the home and away short display names (NBA_TEAM_CROSSWALK's
# short_display_name), here against the season spine in
# web/public/data/matchups_slates.json, which carries the ESPN ids. A row that
# maps to no game, or to more than one, is dropped and counted.
#
# SIGN. predicted_margin and predicted_home_win_prob are home perspective (home
# minus away; P(home wins)), as in the log and the slate. Some rows left the
# margin NA and logged only the probability; the loader then derives the margin
# from that probability through lib/live/liveWp.ts pregameMargin, exactly as it
# does for a slate row.
#
# MORE THAN ONE ROW PER GAME. Only rows logged on or before the game date are
# kept, and per game the latest of those wins.
#
# Usage (from anywhere):
#   Rscript tools/export_flow_predictions.R [path/to/prediction_accuracy_log.rds]
# The log path is the first argument, else env NBA_PREDICTION_LOG, else
# <project root>/cache/prediction_accuracy_log.rds. The project root is env
# NBA_PROJECT_ROOT, else the parent of this script's directory. The log is only
# read.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

FLOW_PREDICTIONS_SCHEMA_VERSION <- "1.0"
FLOW_PREDICTIONS_TZ <- "America/New_York"

.fp_script_root <- function() {
  env_root <- Sys.getenv("NBA_PROJECT_ROOT", "")
  if (nzchar(env_root)) return(normalizePath(env_root, winslash = "/", mustWork = TRUE))
  file_arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
  if (length(file_arg) == 1) {
    script <- normalizePath(sub("^--file=", "", file_arg), winslash = "/", mustWork = TRUE)
    return(dirname(dirname(script)))
  }
  normalizePath(getwd(), winslash = "/", mustWork = TRUE)
}

.fp_key <- function(date, home, away) paste(format(as.Date(date)), home, away, sep = "|")

#' Build the export payload from a prediction log data frame and the slate list.
fp_build <- function(log, slates, now = Sys.time()) {
  season <- as.integer(slates$season)
  sm <- slates$matchups
  spine <- data.frame(
    game_id = as.character(sm$game_id),
    key = .fp_key(sm$game_date, sm$home_team_name, sm$away_team_name),
    stringsAsFactors = FALSE
  )
  if (anyDuplicated(spine$game_id)) stop("export_flow_predictions: duplicate game_id in matchups_slates.json", call. = FALSE)

  x <- log[log$season == season & log$log_source != "BACKTEST_SEEDED", , drop = FALSE]
  x <- x[!is.na(x$predicted_margin) | !is.na(x$predicted_home_win_prob), , drop = FALSE]
  x$game_id <- as.character(x$game_id)
  key <- .fp_key(x$game_date, x$home_team, x$away_team)
  key_hits <- vapply(key, function(k) sum(spine$key == k), integer(1))
  by_key <- spine$game_id[match(key, spine$key)]
  is_espn <- x$game_id %in% spine$game_id
  # An ESPN-id row must agree with the spine on date and teams; a hash row maps by that key.
  espn_ok <- is_espn & (spine$key[match(x$game_id, spine$game_id)] == key)
  x$espn_id <- ifelse(espn_ok, x$game_id, ifelse(!is_espn & key_hits == 1, by_key, NA_character_))
  unmapped <- x$game_id[is.na(x$espn_id)]

  x <- x[!is.na(x$espn_id), , drop = FALSE]
  logged_day <- as.Date(format(x$prediction_timestamp, tz = FLOW_PREDICTIONS_TZ, "%Y-%m-%d"))
  late <- sum(logged_day > as.Date(x$game_date))
  x <- x[logged_day <= as.Date(x$game_date), , drop = FALSE]
  x <- x[order(x$espn_id, x$prediction_timestamp), , drop = FALSE]
  x <- x[!duplicated(x$espn_id, fromLast = TRUE), , drop = FALSE]

  num <- function(v) ifelse(is.finite(v), v, NA_real_)
  preds <- data.frame(
    game_id = x$espn_id,
    predicted_margin = num(as.numeric(x$predicted_margin)),
    predicted_home_win_prob = num(as.numeric(x$predicted_home_win_prob)),
    logged_at = format(x$prediction_timestamp, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    stringsAsFactors = FALSE
  )
  list(
    payload = list(
      schema_version = FLOW_PREDICTIONS_SCHEMA_VERSION,
      generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
      source = "cache/prediction_accuracy_log.rds (pre-game rows; hash ids mapped by date + short team names)",
      sign = "home perspective: predicted_margin = home minus away points, predicted_home_win_prob = P(home wins)",
      season = season,
      count = nrow(preds),
      predictions = preds
    ),
    unmapped = unmapped,
    logged_after_game_date = late
  )
}

run_export_flow_predictions <- function(log_path = NULL, root = .fp_script_root()) {
  if (is.null(log_path) || !nzchar(log_path)) log_path <- Sys.getenv("NBA_PREDICTION_LOG", "")
  if (!nzchar(log_path)) log_path <- file.path(root, "cache", "prediction_accuracy_log.rds")
  if (!file.exists(log_path)) stop("export_flow_predictions: prediction log not found", call. = FALSE)
  slates_path <- file.path(root, "web", "public", "data", "matchups_slates.json")
  if (!file.exists(slates_path)) stop("export_flow_predictions: web/public/data/matchups_slates.json not found", call. = FALSE)

  res <- fp_build(readRDS(log_path), fromJSON(slates_path, simplifyVector = TRUE))
  out <- file.path(root, "web", "public", "data", "flow", "_predictions.json")
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  writeLines(toJSON(res$payload, auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null", dataframe = "rows"),
             out, useBytes = TRUE)
  cat(sprintf("export_flow_predictions: %d predictions written (season %d); %d unmapped row(s)%s; %d row(s) logged after the game date dropped\n",
              res$payload$count, res$payload$season, length(res$unmapped),
              if (length(res$unmapped)) paste0(" [", paste(res$unmapped, collapse = ", "), "]") else "",
              res$logged_after_game_date))
  invisible(res)
}

if (sys.nframe() == 0L && !identical(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"), "1")) {
  args <- commandArgs(trailingOnly = TRUE)
  run_export_flow_predictions(if (length(args)) args[[1]] else NULL)
}
