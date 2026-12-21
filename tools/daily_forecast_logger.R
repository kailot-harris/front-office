# tools/daily_forecast_logger.R - game-day forecast logging (NBA_analytics#515)
#
# The weekly cadence logs a Saturday game on the Tuesday before it. This file
# holds the game-day path: on each day's model run, log only the games whose
# game day (the date of game_start in NBA_DAILY_FORECAST_TZ) is today, that have
# not started, that start at least NBA_DAILY_FORECAST_CUTOFF_MINS from now, and
# that have no row in the prediction log yet. Prices come from that morning's
# ensemble ratings through the SAME function the weekly projector uses
# (.pwp_build_week_projections in tools/project_week_predictions.R), so only the
# timing changes.
#
# Everything here is a pure function of its arguments (`now`, `spine`, the
# ratings, the existing log). Nothing here writes a file: the caller
# (log_todays_predictions() when the switch is on, or the shadow test in
# tools/shadow_daily_forecast.R) decides where rows go.
#
# Guards, each of which refuses a game rather than logging it:
#   * no game_start               -> "no_start"
#   * game day is not today       -> "not_today"
#   * already in the log          -> "already_logged"  (rows are never rewritten)
#   * now >= game_start - cutoff  -> "too_late"
#   * ratings file not written on today's game day, or written before this
#     pipeline run began (when the caller says when) -> every game "stale_ratings"
# and dfl_assert_before_tip() stop()s if any built row would still be late.

`%||%` <- function(a, b) if (is.null(a)) b else a

DFL_DEFAULT_TZ <- "America/New_York"
DFL_DEFAULT_CUTOFF_MINS <- 15

.dfl_cfg <- function(name, default) {
  if (exists(name, inherits = TRUE)) get(name, inherits = TRUE) else default
}

# game_start as POSIXct UTC. The ledger reads `start_date` (falling back to
# `date`); the same field is used here so both agree on when a game starts.
dfl_game_start <- function(spine) {
  raw <- spine$start_date %||% spine$game_date_time %||% spine$date
  if (is.null(raw)) return(rep(as.POSIXct(NA, tz = "UTC"), nrow(spine)))
  if (inherits(raw, "POSIXct")) return(as.POSIXct(format(raw, tz = "UTC", usetz = TRUE), tz = "UTC"))
  x <- sub("Z$", "", as.character(raw))
  x <- sub("T", " ", x, fixed = TRUE)
  out <- as.POSIXct(x, tz = "UTC", tryFormats = c("%Y-%m-%d %H:%M:%OS", "%Y-%m-%d %H:%M"))
  out
}

dfl_game_day <- function(start, tz = DFL_DEFAULT_TZ) {
  as.Date(format(start, "%Y-%m-%d", tz = tz))
}

dfl_today <- function(now, tz = DFL_DEFAULT_TZ) dfl_game_day(now, tz)

.dfl_keys <- function(game_date, home, away) {
  paste(format(as.Date(game_date)), as.character(home), as.character(away))
}

# Decide, for every spine game, whether this run logs it. Returns the spine
# with game_start, game_day and `decision` columns added.
dfl_select_games <- function(spine, now, existing_log = NULL,
                             tz = DFL_DEFAULT_TZ,
                             cutoff_mins = DFL_DEFAULT_CUTOFF_MINS) {
  stopifnot(length(now) == 1L, inherits(now, "POSIXct"), !is.na(now))
  s <- as.data.frame(spine, stringsAsFactors = FALSE)
  s$game_start <- dfl_game_start(s)
  s$game_day <- dfl_game_day(s$game_start, tz)
  today <- dfl_today(now, tz)

  logged_ids <- character(0)
  logged_keys <- character(0)
  if (!is.null(existing_log) && nrow(existing_log) > 0L) {
    logged_ids <- as.character(existing_log$game_id)
    logged_keys <- .dfl_keys(existing_log$game_date, existing_log$home_team, existing_log$away_team)
  }
  keys <- .dfl_keys(s$game_date, s$home_short_display_name, s$away_short_display_name)
  cutoff_at <- as.numeric(now) + 60 * cutoff_mins

  decision <- rep("log", nrow(s))
  decision[is.na(s$game_day) | s$game_day != today] <- "not_today"
  decision[decision == "log" & (as.character(s$game_id) %in% logged_ids | keys %in% logged_keys)] <- "already_logged"
  decision[decision == "log" & as.numeric(s$game_start) <= cutoff_at] <- "too_late"
  decision[is.na(s$game_start)] <- "no_start"
  s$decision <- decision
  s
}

# May this run log game-day forecasts? Only the 09:00 daily run may (#600): the
# 02:00 slot runs before last night's games are published, and the 18:00 slot
# would act as a catch-up. Anything missing or unreadable refuses.
#   slot        - value of the slot marker the entry point set ("" when unset)
#   run_started - POSIXct start of this pipeline run (NULL when not a pipeline run)
#   window_hours - hours of the day in `tz` when the run may start and log
dfl_run_allowed <- function(slot, run_started, now, tz = DFL_DEFAULT_TZ,
                            want_slot = "A", slot_env = "FRONT_OFFICE_SLOT",
                            window_hours = 8:12) {
  no <- function(reason) list(ok = FALSE, reason = reason)
  if (length(slot) != 1L || is.na(slot) || !nzchar(slot)) {
    return(no(sprintf("%s is not set, so this is not the 09:00 daily run", slot_env)))
  }
  if (!identical(as.character(slot), want_slot)) {
    return(no(sprintf("%s is \"%s\"; only the 09:00 daily run (\"%s\") logs", slot_env, slot, want_slot)))
  }
  if (!inherits(run_started, "POSIXct") || length(run_started) != 1L || is.na(run_started)) {
    return(no("the start time of this pipeline run is unknown"))
  }
  if (as.numeric(run_started) > as.numeric(now)) return(no("the pipeline run starts after the current time"))
  if (dfl_game_day(run_started, tz) != dfl_today(now, tz)) {
    return(no(sprintf("the pipeline run started on %s, today is %s",
                      format(dfl_game_day(run_started, tz)), format(dfl_today(now, tz)))))
  }
  hour <- function(t) as.integer(format(t, "%H", tz = tz))
  if (!(hour(run_started) %in% window_hours) || !(hour(now) %in% window_hours)) {
    return(no(sprintf("the run started at %s ET and it is now %s ET, outside the morning window %02d:00-%02d:59 ET",
                      format(run_started, "%H:%M", tz = tz), format(now, "%H:%M", tz = tz),
                      min(window_hours), max(window_hours))))
  }
  list(ok = TRUE, reason = "")
}

# How many of today's games have no row in the log. TBD games are already out of
# the spine; postponed and cancelled ones are not counted.
dfl_unlogged_today <- function(spine, now, existing_log, tz = DFL_DEFAULT_TZ) {
  sel <- dfl_select_games(spine, now, existing_log, tz = tz)
  off <- if ("status_type_name" %in% names(sel)) {
    sel$status_type_name %in% c("STATUS_POSTPONED", "STATUS_CANCELED")
  } else rep(FALSE, nrow(sel))
  sum(!is.na(sel$game_day) & sel$game_day == dfl_today(now, tz) &
        sel$decision != "already_logged" & !off)
}

# The ratings must come from today's model run. A file last written on an
# earlier game day means the morning run failed; logging from it would date an
# old forecast as today's. With `run_started`, the file must also have been
# built by this run: the 02:00 slot rewrites it on the same day, before last
# night's games are in.
dfl_ratings_fresh <- function(mtime, now, tz = DFL_DEFAULT_TZ, run_started = NULL) {
  if (length(mtime) != 1L || is.na(mtime)) {
    return(list(ok = FALSE, reason = "ratings file missing"))
  }
  rd <- dfl_game_day(mtime, tz)
  td <- dfl_today(now, tz)
  if (rd != td) {
    return(list(ok = FALSE, reason = sprintf("ratings written %s, today is %s", format(rd), format(td))))
  }
  if (as.numeric(mtime) > as.numeric(now)) {
    return(list(ok = FALSE, reason = "ratings file is newer than the run time"))
  }
  if (!is.null(run_started) && !isTRUE(as.numeric(mtime) >= as.numeric(run_started))) {
    return(list(ok = FALSE, reason = sprintf(
      "ratings built %s ET, before this run started at %s ET",
      format(mtime, "%Y-%m-%d %H:%M:%S", tz = tz), format(run_started, "%Y-%m-%d %H:%M:%S", tz = tz))))
  }
  list(ok = TRUE, reason = "")
}

# Hard check: no row may be stamped at or after (game_start - cutoff).
dfl_assert_before_tip <- function(prediction_timestamp, game_start,
                                  cutoff_mins = DFL_DEFAULT_CUTOFF_MINS) {
  bad <- is.na(game_start) | is.na(prediction_timestamp) |
    as.numeric(prediction_timestamp) > as.numeric(game_start) - 60 * cutoff_mins
  if (any(bad)) {
    stop(sprintf("daily forecast: %d row(s) would be logged less than %d min before game_start",
                 sum(bad), cutoff_mins), call. = FALSE)
  }
  invisible(TRUE)
}

# Load the weekly projector's functions (pricing, ratings reader, spine
# reader) without running it. The projector only runs main() when invoked as
# a script, so sys.source defines functions and constants only. It may setwd()
# to the repo root; the working directory is restored.
dfl_load_projector <- function(root) {
  wd <- getwd()
  on.exit(setwd(wd), add = TRUE)
  e <- new.env(parent = globalenv())
  sys.source(file.path(root, "tools", "project_week_predictions.R"), envir = e)
  e
}

# The game-day run. Returns list(rows, report, ratings_ok, ratings_reason):
#   rows   - prediction-log rows (LOGGED_PREGAME, PENDING) to insert
#   report - one line per spine game on today's game day, with its decision
# `ratings` is the list .pwp_ratings() returns; `ratings_mtime` the file time;
# `run_started` the start of the pipeline run that must have built them (NULL,
# as in the shadow test, checks the day only).
dfl_build_game_day <- function(now, spine, ratings, ratings_mtime, existing_log,
                               proj_env,
                               tz = .dfl_cfg("NBA_DAILY_FORECAST_TZ", DFL_DEFAULT_TZ),
                               cutoff_mins = .dfl_cfg("NBA_DAILY_FORECAST_CUTOFF_MINS", DFL_DEFAULT_CUTOFF_MINS),
                               run_started = NULL) {
  sel <- dfl_select_games(spine, now, existing_log, tz = tz, cutoff_mins = cutoff_mins)
  today <- sel[!is.na(sel$game_day) & sel$game_day == dfl_today(now, tz), , drop = FALSE]
  fresh <- dfl_ratings_fresh(ratings_mtime, now, tz, run_started)
  if (!fresh$ok) today$decision[today$decision == "log"] <- "stale_ratings"

  to_log <- today[today$decision == "log", , drop = FALSE]
  rows <- NULL
  if (nrow(to_log) > 0L) {
    base_cols <- setdiff(names(to_log), c("game_start", "game_day", "decision"))
    rows <- proj_env$.pwp_build_week_projections(to_log[, base_cols, drop = FALSE], spine, ratings,
                                                 prediction_timestamp = now)
    starts <- to_log$game_start[match(as.character(rows$game_id), as.character(to_log$game_id))]
    dfl_assert_before_tip(rows$prediction_timestamp, starts, cutoff_mins)
  }
  report <- data.frame(
    game_id    = as.character(today$game_id),
    game_start = format(today$game_start, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    home_team  = as.character(today$home_short_display_name),
    away_team  = as.character(today$away_short_display_name),
    decision   = today$decision,
    stringsAsFactors = FALSE
  )
  list(rows = rows, report = report, ratings_ok = fresh$ok, ratings_reason = fresh$reason)
}
