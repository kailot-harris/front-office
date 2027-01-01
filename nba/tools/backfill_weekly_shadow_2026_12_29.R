# tools/backfill_weekly_shadow_2026_12_29.R - one-off, kept as the record (#699)
#
# The week of 2026-12-29 was logged weekly only through 2026-12-31. For the 30
# games of 2027-01-01 to 01-04 the site did show a forecast, made the same
# Tuesday at 09:12 US Eastern, about seven hours after a normal weekly run, and
# committed at 09:19. This turns those forecasts into weekly-side shadow rows.
# Their `source` says what they are, and their generated time is the true one.
#
# The writer's rules are not relaxed: it saves only games that have not tipped
# off, so this had to be run before the first tip-off on 2027-01-01.
#
# Usage: Rscript tools/backfill_weekly_shadow_2026_12_29.R <schedule.rds> <new folder>

BF_COMMIT <- "9ce0e7449afcccdfefd9d0b9b61442db54af244f"
BF_SOURCE <- paste("site forecast made 2026-12-29 09:12 US Eastern; committed 09:19 in 9ce0e744;",
                   "not the 02:24 weekly run; points rounded to 2 decimals")
BF_GENERATED <- "2026-12-29T14:12:55Z"
BF_CODE <- "b6d0e0c7"                                                  # the commit that run started from
BF_MODEL_RUN <- as.POSIXct("2026-12-29 14:10:45", tz = "UTC")         # season_simulator.R, pipeline_execution.log
BF_DATES <- c("2027-01-01", "2027-01-02", "2027-01-03", "2027-01-04")
BF_PARTS <- c("bottom_up", "rapm", "shot_fatigue", "embeddings", "home_court", "schedule")

# `read_site(path)` returns a site data file as a list; `start` is tip-off by
# game id; `st` is tools/shadow_timing_log.R.
backfill_rows <- function(read_site, start, st, weights, expected = 30L) {
  games <- Filter(function(m) m$game_date %in% BF_DATES, read_site("matchups_slates.json")$matchups)
  if (length(games) != expected) stop(sprintf("backfill: expected %d games, found %d", expected, length(games)), call. = FALSE)
  rows <- do.call(rbind, lapply(games, function(m) {
    stop_for <- function(why) stop(sprintf("backfill: game %s: %s", m$game_id, why), call. = FALSE)
    x <- read_site(sprintf("explainability/%s.json", m$game_id))
    if (!identical(x$generated_at, BF_GENERATED)) stop_for("its forecast is from another run")
    if (!isTRUE(all.equal(x$data$predicted_home_win_prob, m$predicted_home_win_prob))) {
      stop_for("the two site files differ on its probability")
    }
    points <- vapply(x$data$margin_waterfall, function(w) as.numeric(w$points), numeric(1))
    names(points) <- vapply(x$data$margin_waterfall, function(w) w$key, character(1))
    gone <- setdiff(BF_PARTS, names(points))
    if (length(gone)) stop_for(paste("no points for", paste(gone, collapse = ", ")))
    if (!m$game_id %in% names(start) || is.na(start[[m$game_id]])) stop_for("no tip-off time")
    data.frame(game_id = m$game_id, game_date = m$game_date, home_team = m$home_team_name, away_team = m$away_team_name,
               prediction_timestamp = as.POSIXct(BF_GENERATED, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
               predicted_home_win_prob = m$predicted_home_win_prob,
               setNames(as.list(points[BF_PARTS]), paste0("comp_", BF_PARTS)),
               sigma_game = x$data$sigma_game, stringsAsFactors = FALSE)
  }))
  st$shadow_timing_rows(rows, start[rows$game_id], "weekly", weights, model_run_at = BF_MODEL_RUN,
                        model_version = BF_CODE, source = BF_SOURCE)
}

if (sys.nframe() == 0L) {
  a <- commandArgs(trailingOnly = TRUE)
  if (length(a) != 2L) stop("give the schedule file and an output folder")
  root <- dirname(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)), winslash = "/")))
  load_tool <- function(f) { e <- new.env(parent = globalenv()); sys.source(file.path(root, "tools", f), envir = e); e }
  st <- load_tool("shadow_timing_log.R"); dfl <- load_tool("daily_forecast_logger.R")
  # Read from the commit itself, so the rows are what the site had on that day.
  read_site <- function(path) {
    tmp <- tempfile(fileext = ".json"); on.exit(unlink(tmp))
    rc <- system2("git", c("-C", shQuote(root), "show", paste0(BF_COMMIT, ":web/public/data/", path)), stdout = tmp)
    if (rc != 0L) stop("git could not read ", path)
    jsonlite::fromJSON(tmp, simplifyVector = FALSE)
  }
  schedule <- as.data.frame(readRDS(a[1]))
  start <- setNames(dfl$dfl_game_start(schedule), as.character(schedule$game_id))
  rows <- backfill_rows(read_site, start, st, dfl$dfl_load_projector(root)$PWP_WEIGHTS)
  res <- st$append_shadow_timing(rows, a[2])
  cat(sprintf("%d saved, %d already there, %d refused\n", nrow(res$added), nrow(res$already), nrow(res$refused)))
  if (nrow(res$refused)) { print(res$refused); quit(status = 1L) }
}
