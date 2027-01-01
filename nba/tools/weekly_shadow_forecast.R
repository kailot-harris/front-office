# tools/weekly_shadow_forecast.R - keeps the weekly forecast as a shadow (#699)
#
# On the first day of a week (Tuesday to Monday) this prices the whole week with
# the weekly projector and saves the rows with tools/shadow_timing_log.R. It
# publishes nothing and touches no cache or site file.
#
# schedule_daily.bat runs it last, through tools/weekly_shadow_step.ps1, which
# gives it a time limit and keeps its failures out of the daily run.
#
# Only the first day before 13:00 US Eastern counts: a later forecast is not the
# weekly one. The 02:00 run saves the week; the 09:00 run adds only games the
# first one missed. For that day's games a 09:00 row is close to the game-morning
# forecast, so it has its own `source` and a comparison can leave it out.

WS_SOURCE <- "weekly shadow step"
WS_SOURCE_LATE <- "weekly shadow step; game-morning run"
WS_LATE_HOUR <- 6L
WS_TZ <- "America/New_York"
WS_LAST_HOUR <- 12L

.ws_root <- local({
  hits <- character(0)
  for (fr in sys.frames()) for (v in c("ofile", "file")) {
    o <- tryCatch(get(v, envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(o) && length(o) == 1L && grepl("weekly_shadow_forecast\\.R$", o)) hits <- c(hits, dirname(dirname(o)))
  }
  a <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  a <- a[basename(a) == "weekly_shadow_forecast.R"]
  normalizePath(c(hits, dirname(dirname(a)), getwd())[1], winslash = "/")
})
.ws_load <- function(file, root = .ws_root) {
  e <- new.env(parent = globalenv())
  sys.source(file.path(root, "tools", file), envir = e)
  e
}

# Beside the game-day shadow test's folder, outside every checkout.
ws_default_dir <- function(root) {
  set <- Sys.getenv("NBA_TIMING_SHADOW_DIR")
  if (nzchar(set)) set else file.path(dirname(root), "shadow_forecast", "nba_timing")
}

# The weekly projector, reading the given cache folder.
ws_projector <- function(root, cache_dir = file.path(root, "cache")) {
  pj <- .ws_load("daily_forecast_logger.R", root)$dfl_load_projector(root)
  pj$CACHE_DIR <- cache_dir
  pj$CACHE_MATCHUPS_SCHEDULE <- function(season) file.path(cache_dir, sprintf("matchups_schedule_%s.rds", season))
  pj
}

.ws_commit <- function(root) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(root), "rev-parse", "--short=8", "HEAD"), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(out, "status")) || length(out) != 1L) stop("git could not name this checkout's commit", call. = FALSE)
  out
}

.ws_say <- function(level, ...) cat(sprintf("[%s] weekly shadow: %s\n", level, sprintf(...)))

# `clock` is read once for the forecast's time and again for saving.
weekly_shadow_run <- function(root, dir = ws_default_dir(root), cache_dir = file.path(root, "cache"), clock = Sys.time) {
  now <- clock()
  dfl <- .ws_load("daily_forecast_logger.R", root)
  st <- .ws_load("shadow_timing_log.R", root)
  if (!dir.exists(dir)) stop(sprintf("the shadow folder %s does not exist; nothing was saved", dir), call. = FALSE)

  pj <- ws_projector(root, cache_dir)
  spine <- pj$.pwp_spine()
  today <- dfl$dfl_today(now, WS_TZ)
  season_start <- min(spine$game_date)
  first_day <- as.integer(today - season_start) %% 7L == 0L
  hour <- as.integer(format(now, "%H", tz = WS_TZ))
  if (!first_day || hour > WS_LAST_HOUR) {
    .ws_say("INFO", "not due. It runs on the morning of a week's first day (%ss).", format(season_start, "%A"))
    return(invisible(NULL))
  }
  wk <- spine[pj$.pwp_slate_of(spine$game_date, season_start) == pj$.pwp_slate_of(today, season_start), , drop = FALSE]
  if (!nrow(wk)) {
    .ws_say("INFO", "no games in the week of %s.", format(today))
    return(invisible(NULL))
  }

  ratings_file <- file.path(cache_dir, "ensemble_team_ratings.rds")
  built <- file.info(ratings_file)$mtime
  fresh <- dfl$dfl_ratings_fresh(built, now, WS_TZ)
  if (!isTRUE(fresh$ok)) stop(sprintf("%s; nothing was saved", fresh$reason), call. = FALSE)
  ratings <- pj$.pwp_ratings()

  # One unrated team (an All-Star side) would stop the projector for the week.
  rated <- names(ratings$rating)[!is.na(ratings$rating)]
  has <- wk$home_short_display_name %in% rated & wk$away_short_display_name %in% rated
  for (id in wk$game_id[!has]) .ws_say("WARN", "game %s left out: no rating for one of its teams.", id)
  wk <- wk[has, , drop = FALSE]
  if (!nrow(wk)) return(invisible(NULL))

  priced <- as.data.frame(pj$.pwp_build_week_projections(wk, spine, ratings, now))
  starts <- dfl$dfl_game_start(wk)[match(priced$game_id, as.character(wk$game_id))]
  rows <- st$shadow_timing_rows(priced, starts, "weekly", pj$PWP_WEIGHTS, model_run_at = built,
                                model_version = .ws_commit(root), source = if (hour >= WS_LATE_HOUR) WS_SOURCE_LATE else WS_SOURCE)
  res <- st$append_shadow_timing(rows, dir, clock())
  for (i in seq_len(nrow(res$refused))) {
    .ws_say("WARN", "game %s refused: %s.", res$refused$game_id[i], res$refused$reason[i])
  }
  .ws_say("INFO", "week of %s: %d saved, %d already there, %d refused.",
          format(today), nrow(res$added), nrow(res$already), nrow(res$refused))
  invisible(res)
}

if (sys.nframe() == 0L) {
  ok <- tryCatch({ weekly_shadow_run(.ws_root); TRUE },
                 error = function(e) { .ws_say("WARN", "%s", conditionMessage(e)); FALSE })
  if (!ok) quit(status = 1L)
}
