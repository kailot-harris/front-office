# ==============================================================================
# export_live_accountability.R  (NFL_analytics#306, public model accountability)
#
# Writes web/public/data/live_accountability.json (WEB_JSON_LIVE_ACCOUNTABILITY) on every
# pipeline run (Stage 14.0d): the completed games the live companion is allowed to grade the
# model on, the input the browser's web/lib/live/accountability.ts needs.
#
# Only rows CACHE_PREDICTION_ACCURACY_LOG wrote as LOGGED_PREGAME are exported, and only from
# LIVE_ACCOUNTABILITY_START_DATE onward, and only regular-season games (NFL_analytics#518). That filter is the whole point of the file: the same
# log also holds BACKTEST_PREWEEK rows, which are projections produced after the game. Mixing
# those into a public accuracy number would flatter the model, so the filter happens here, in
# the pipeline, rather than being left to the browser to get right.
#
# The payload is deliberately small -- one flat object per graded game -- because the live
# companion loads it on a page that already carries the matchups dataset.
#
# Any missing input stop()s before writing, so the stage fails and the stale file is flagged.
# Sourcing defines functions only; run_full_pipeline.R calls run_export_live_accountability().
# ==============================================================================

if (!exists("LIVE_ACCOUNTABILITY_START_DATE") || !exists("WEB_JSON_LIVE_ACCOUNTABILITY")) source("config.R")
if (!exists("regular_season_rows", mode = "function")) source("R/regular_season.R")

.lac_iso_now <- function(now = Sys.time()) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

.lac_git_commit <- function() {
  out <- tryCatch(suppressWarnings(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                  error = function(e) character(0))
  if (length(out) == 1 && grepl("^[0-9a-f]{40}$", out)) out else NA_character_
}

# The logged, completed, in-window rows of the prediction log, oldest first.
# A row is gradable only with both a prediction and a result: predicted_winner comes from the
# logged forecast, actual_winner only exists once the game finished with a winner (a tie has
# none and is ungraded, NFL_analytics#460).
lac_gradable_rows <- function(log, since = LIVE_ACCOUNTABILITY_START_DATE) {
  need <- c("game_id", "gameday", "home_team", "away_team", "log_source",
            "predicted_winner", "home_win_prob", "actual_winner", "prediction_correct")
  if (!is.data.frame(log)) stop("export_live_accountability: prediction log is not a data frame")
  miss <- setdiff(need, names(log))
  if (length(miss)) stop("export_live_accountability: prediction log lacks columns: ",
                         paste(miss, collapse = ", "))
  keep <- !is.na(log$log_source) & log$log_source == "LOGGED_PREGAME" &
    !is.na(log$predicted_winner) & nzchar(as.character(log$predicted_winner)) &
    !is.na(log$actual_winner) &
    (log$actual_winner == log$home_team | log$actual_winner == log$away_team) &
    !is.na(log$home_win_prob) &
    !is.na(log$gameday) & as.character(log$gameday) >= since
  rows <- log[keep, need, drop = FALSE]
  rows[order(as.character(rows$gameday), as.character(rows$game_id)), , drop = FALSE]
}

build_live_accountability <- function(log, since = LIVE_ACCOUNTABILITY_START_DATE,
                                      now = Sys.time(), commit = .lac_git_commit()) {
  rows <- lac_gradable_rows(log, since)
  games <- lapply(seq_len(nrow(rows)), function(i) {
    list(
      game_id          = as.character(rows$game_id[i]),
      game_date        = as.character(rows$gameday[i]),
      home_team        = as.character(rows$home_team[i]),
      away_team        = as.character(rows$away_team[i]),
      is_completed     = TRUE,
      # Same vocabulary web/lib/gameDetailTypes.ts already uses for a logged pre-game
      # forecast, so the browser does not learn a second word for one thing.
      projection_basis = "logged_pregame",
      predicted_winner = as.character(rows$predicted_winner[i]),
      home_win_prob    = as.numeric(rows$home_win_prob[i]),
      actual_winner    = as.character(rows$actual_winner[i]),
      correct          = as.logical(rows$prediction_correct[i])
    )
  })
  list(schema_version = LIVE_ACCOUNTABILITY_SCHEMA_VERSION,
       generated_at   = .lac_iso_now(now),
       code_commit    = commit,
       since_date     = since,
       game_count     = length(games),
       games          = games)
}

run_export_live_accountability <- function(out_file = WEB_JSON_LIVE_ACCOUNTABILITY,
                                           log_file = CACHE_PREDICTION_ACCURACY_LOG,
                                           since = LIVE_ACCOUNTABILITY_START_DATE,
                                           schedule_file = CACHE_SCHEDULES) {
  if (!file.exists(log_file)) stop("export_live_accountability: missing ", log_file)
  if (!file.exists(schedule_file)) stop("export_live_accountability: missing ", schedule_file)
  log <- regular_season_rows(as.data.frame(readRDS(log_file)), readRDS(schedule_file))
  payload <- build_live_accountability(log, since)
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  txt <- jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)
  writeLines(txt, out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (%d graded game(s) since %s, %d correct)", out_file,
                  payload$game_count, payload$since_date,
                  sum(vapply(payload$games, function(g) isTRUE(g$correct), logical(1)))))
  invisible(payload)
}
