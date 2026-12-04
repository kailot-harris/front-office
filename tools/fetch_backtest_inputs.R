# ==============================================================================
# tools/fetch_backtest_inputs.R — inputs for the preseason Marcel and Bayes
# research backtests of a season (variant_comparison.R)
#
# Fetches, for --season S (default 2026):
#   1. FanGraphs batter and pitcher season lines for S-3 .. S-1, through the
#      same baseballr calls mlb_stats_sync.R uses. Written to separate files so
#      the production fg_batters.rds / fg_pitchers.rds stay as they are.
#   2. Each club's active roster on the day of the season's first regular-
#      season game (MLB Stats API via baseballr::mlb_rosters), so players are
#      assigned to the team they started the season with, not where they ended.
#
# Nothing here reads a result from season S itself.
#
# Usage: Rscript --no-init-file tools/fetch_backtest_inputs.R [--season 2026]
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
})

source("config.R")
source("logging_utils.R")
.LOG_SCRIPT <- "tools/fetch_backtest_inputs.R"

args <- commandArgs(trailingOnly = TRUE)
season <- if (length(args) >= 2 && args[1] == "--season") as.integer(args[2]) else as.integer(format(Sys.Date(), "%Y"))
prior <- seq(season - 3L, season - 1L)

fetch_fg <- function(fn, label) {
  parts <- lapply(prior, function(yr) {
    df <- tryCatch(fn(startseason = yr, endseason = yr, qual = 0), error = function(e) {
      log_warn(sprintf("%s failed for %d: %s", label, yr, conditionMessage(e)), script = .LOG_SCRIPT)
      NULL
    })
    if (is.null(df) || nrow(df) == 0) stop(sprintf("No FanGraphs %s rows for %d", label, yr), call. = FALSE)
    df <- as.data.frame(df)
    df$season <- as.integer(yr)
    df
  })
  dplyr::bind_rows(parts)
}

roster_only <- "--rosters-only" %in% args
if (!roster_only) {
bat <- fetch_fg(baseballr::fg_batter_leaders, "batter")
pit <- fetch_fg(baseballr::fg_pitcher_leaders, "pitcher")
saveRDS(bat, cache_path("stats_sync", sprintf("fg_batters_prior_%d.rds", season)))
saveRDS(pit, cache_path("stats_sync", sprintf("fg_pitchers_prior_%d.rds", season)))
cat(sprintf("FanGraphs batters: %s\n", paste(sprintf("%d=%d", prior, as.integer(table(bat$season))), collapse = " ")))
cat(sprintf("FanGraphs pitchers: %s\n", paste(sprintf("%d=%d", prior, as.integer(table(pit$season))), collapse = " ")))
}

sched <- readRDS(cache_path("ingest", sprintf("mlb_schedule_%d.rds", season), create = FALSE))
reg <- sched[sched$game_type == "R", , drop = FALSE]
# First game's US Eastern calendar date (game_date is a UTC timestamp).
first_utc <- as.POSIXct(substr(as.character(reg$game_date), 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
opening_day <- as.Date(format(min(first_utc, na.rm = TRUE), "%Y-%m-%d", tz = "America/New_York"))
team_ids <- sort(unique(as.integer(c(reg$home_team_id, reg$away_team_id))))

rosters <- dplyr::bind_rows(lapply(team_ids, function(tid) {
  r <- tryCatch(
    baseballr::mlb_rosters(team_id = tid, season = season, date = format(opening_day), roster_type = "active"),
    error = function(e) stop(sprintf("Roster fetch failed for team %d: %s", tid, conditionMessage(e)), call. = FALSE)
  )
  r <- as.data.frame(r)
  data.frame(
    team_id   = tid,
    person_id = as.integer(r$person_id),
    name      = as.character(r$person_full_name),
    position  = as.character(r$position_abbreviation),
    stringsAsFactors = FALSE
  )
}))
attr(rosters, "roster_date") <- format(opening_day)
saveRDS(rosters, cache_path("stats_sync", sprintf("opening_day_rosters_%d.rds", season)))
cat(sprintf("Opening-day rosters (%s): %d players on %d teams\n",
            format(opening_day), nrow(rosters), length(unique(rosters$team_id))))
