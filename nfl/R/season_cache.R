# R/season_cache.R
# The one rule for reusing a single-season nflreadr copy that has a row per game
# (nfl_pbp_<season>.rds, nfl_player_stats_<season>.rds). Loaded by config.R.
#
# WHY (NFL_analytics#555): the builders reused these copies on age alone, so the 02:00 and 04:15
# runs read the copy the 18:00 run had saved before the night's games, and pages went back a day.
# A copy is now reused only when it is young enough AND holds every finished game.

# Game ids of `season` with both scores in the schedule cache, which daily_ingest.R refreshes at
# the start of every run. Empty when the schedule cannot be read: then only age decides.
finished_game_ids <- function(season, schedule_path = CACHE_SCHEDULES) {
  tryCatch({
    s <- as.data.frame(readRDS(schedule_path))
    s$game_id[s$season %in% season & !is.na(s$home_score) & !is.na(s$away_score)]
  }, error = function(e) character(), warning = function(w) character())
}

# A warning the owner sees: the ops alert reads the run's log_warn() lines, not warning().
pipeline_warn <- function(msg, call) {
  if (exists("log_warn", mode = "function")) log_warn(msg, call = call) else warning(msg, call. = FALSE)
}

#' Read a season copy, downloading it again when it is missing, unreadable, older than
#' `max_age_hours`, or lacks a finished game.
#'
#' A download that fails, is empty (what nflreadr returns when it cannot reach the file), holds
#' another season, or has fewer games than the copy never replaces the copy: the copy is used, with
#' a warning. With no usable copy that is an error. Games are counted, not matched by id, so an id
#' that nflverse renames cannot hold back every later download; force_refresh skips the count.
#' @param fetch function() returning the season's rows, with game_id and season columns.
load_season_games <- function(path, fetch, label, season, max_age_hours, force_refresh = FALSE) {
  usable <- function(d) is.data.frame(d) && nrow(d) > 0L && all(c("game_id", "season") %in% names(d)) &&
    all(d$season %in% season)
  n_games <- function(d) length(unique(d$game_id))
  finished <- finished_game_ids(season)

  old <- if (file.exists(path)) tryCatch(readRDS(path), error = function(e) NULL)
  if (!usable(old)) old <- NULL
  old_missing <- length(setdiff(finished, old$game_id))
  young <- !is.null(old) &&
    as.numeric(difftime(Sys.time(), file.info(path)$mtime, units = "hours")) <= max_age_hours
  if (young && old_missing == 0L && !isTRUE(force_refresh)) {
    cat(sprintf(">>> Reading %s from %s (%d rows).\n", label, basename(path), nrow(old)))
    return(old)
  }

  cat(sprintf(">>> Downloading %s for season %d -> %s%s\n", label, as.integer(season), basename(path),
              if (!is.null(old) && old_missing) sprintf(" (the copy lacks %d finished game(s))", old_missing) else ""))
  new <- tryCatch(fetch(), error = function(e) e)
  problem <- if (inherits(new, "error")) conditionMessage(new)
    else if (!usable(new)) "the download was empty or not that season's games"
    else if (!isTRUE(force_refresh) && n_games(new) < n_games(old))
      sprintf("the download has %d games, the copy %d", n_games(new), n_games(old))
  if (!is.null(problem)) {
    if (is.null(old)) stop(sprintf("Could not load %s for season %d: %s", label, as.integer(season), problem), call. = FALSE)
    pipeline_warn(sprintf("Kept the existing %s copy, which lacks %d finished game(s): %s", label, old_missing, problem),
                  call = "load_season_games()")
    return(old)
  }

  new_missing <- length(setdiff(finished, new$game_id))
  # Expected for some hours after a final, and said by every builder: not a warning.
  if (new_missing) cat(sprintf(">>> The %s source does not have %d finished game(s) yet.\n", label, new_missing))
  if (!dir.exists(dirname(path))) dir.create(dirname(path), recursive = TRUE)
  tryCatch(write_rds_atomic(new, path), error = function(e)
    pipeline_warn(sprintf("Could not save the new %s copy: %s", label, conditionMessage(e)), call = "load_season_games()"))
  new
}
