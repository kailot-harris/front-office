if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else {
    getwd()
  }
  setwd(proj_dir)
}

suppressPackageStartupMessages({
  library(testthat)
  library(jsonlite)
})

source("tools/refresh_live_results.R")

# ------------------------------------------------------------------------------
# Fixtures
#
# A two-week slate directory written to a tempdir, plus a stub MLB Stats API
# response. Nothing here touches the network or the pipeline caches — that is
# the whole point of this script, so the tests hold the same line.
# ------------------------------------------------------------------------------

make_row <- function(game_pk, date, week, type, home, away, home_score = NA,
                     away_score = NA, completed = FALSE, status = "Scheduled") {
  data.frame(
    game_pk            = as.integer(game_pk),
    game_date          = date,
    week               = as.integer(week),
    game_type          = type,
    series_description = if (type == "W") "World Series" else "Regular Season",
    status_detail      = status,
    venue_name         = if (home == "MIL") "American Family Field" else "Tropicana Field",
    home_team_id       = if (home == "MIL") 158L else 139L,
    home_team_name     = if (home == "MIL") "Milwaukee Brewers" else "Tampa Bay Rays",
    home_team          = home,
    away_team_id       = if (away == "MIL") 158L else 139L,
    away_team_name     = if (away == "MIL") "Milwaukee Brewers" else "Tampa Bay Rays",
    away_team          = away,
    is_completed       = completed,
    home_win_prob      = 0.5712,
    away_win_prob      = 0.4288,
    projection_source  = "current_elo",
    home_score         = as.integer(home_score),
    away_score         = as.integer(away_score),
    prediction_correct = NA,
    stringsAsFactors   = FALSE
  )
}

write_fixture_data_dir <- function() {
  dir <- file.path(tempdir(), paste0("refresh-test-", as.integer(runif(1, 1, 1e6))))
  dir.create(file.path(dir, "matchups"), recursive = TRUE, showWarnings = FALSE)

  wk31 <- rbind(
    make_row(1L, "2026-10-23", 31, "W", "MIL", "TB", 3, 2, TRUE, "Final"),
    make_row(2L, "2026-10-24", 31, "W", "MIL", "TB")
  )
  wk32 <- rbind(
    make_row(3L, "2026-10-26", 32, "W", "TB", "MIL"),
    make_row(4L, "2026-10-27", 32, "W", "TB", "MIL")
  )
  write_json(wk31, file.path(dir, "matchups", "week-31.json"),
             pretty = FALSE, auto_unbox = TRUE, na = "null")
  write_json(wk32, file.path(dir, "matchups", "week-32.json"),
             pretty = FALSE, auto_unbox = TRUE, na = "null")

  index <- list(
    season = 2026L, generated_at = "2026-10-25T00:00:00Z", active_week = 31L,
    total_games = 4L, completed_games = 1L, graded_games = 0L, correct_picks = 0L,
    overall_accuracy = NULL,
    available_weeks = list(
      list(week = 31L, label = "Oct 19-25", status = "active",
           start_date = "2026-10-19", end_date = "2026-10-25",
           game_count = 2L, graded_count = 0L, correct_count = 0L),
      list(week = 32L, label = "Oct 26 - Nov 1", status = "future",
           start_date = "2026-10-26", end_date = "2026-11-01",
           game_count = 2L, graded_count = 0L, correct_count = 0L)
    )
  )
  write_json(index, file.path(dir, "matchups_index.json"),
             pretty = TRUE, auto_unbox = TRUE, na = "null")
  dir
}

# Stub API: game 2 finished 5-4, game 3 is live (not final), game 4 untouched.
stub_reader <- function(...) {
  function(url) {
    list(dates = list(
      list(games = list(
        list(gamePk = 1, status = list(detailedState = "Final"),
             teams = list(home = list(score = 3), away = list(score = 2))),
        list(gamePk = 2, status = list(detailedState = "Final"),
             teams = list(home = list(score = 5), away = list(score = 4))),
        list(gamePk = 3, status = list(detailedState = "In Progress"),
             teams = list(home = list(score = 1), away = list(score = 0))),
        list(gamePk = 4, status = list(detailedState = "Scheduled"),
             teams = list(home = list(score = NULL), away = list(score = NULL)))
      ))
    ))
  }
}

# ------------------------------------------------------------------------------

test_that("apply_results() fills in finished games and leaves the rest alone", {
  rows <- rbind(
    make_row(2L, "2026-10-24", 31, "W", "MIL", "TB"),
    make_row(3L, "2026-10-26", 32, "W", "TB", "MIL"),
    make_row(4L, "2026-10-27", 32, "W", "TB", "MIL")
  )
  results <- data.frame(
    game_pk = c(2L, 3L, 4L),
    status_detail = c("Final", "In Progress", "Scheduled"),
    home_score = c(5L, 1L, NA_integer_),
    away_score = c(4L, 0L, NA_integer_),
    stringsAsFactors = FALSE
  )

  out <- apply_results(rows, results)

  expect_equal(out$n_changed, 1L)
  expect_true(out$rows$is_completed[1])
  expect_equal(out$rows$home_score[1], 5L)
  expect_equal(out$rows$status_detail[1], "Final")

  # An in-progress game is NOT written in: a mid-game score is not a result.
  expect_false(out$rows$is_completed[2])
  expect_true(is.na(out$rows$home_score[2]))
  expect_equal(out$rows$status_detail[2], "Scheduled")
})

test_that("apply_results() never overwrites a score already recorded", {
  rows <- make_row(1L, "2026-10-23", 31, "W", "MIL", "TB", 3, 2, TRUE, "Final")
  # The API disagrees with the committed file. The committed file wins.
  results <- data.frame(game_pk = 1L, status_detail = "Final",
                        home_score = 99L, away_score = 0L, stringsAsFactors = FALSE)

  out <- apply_results(rows, results)

  expect_equal(out$n_changed, 0L)
  expect_equal(out$rows$home_score[1], 3L)
})

test_that("apply_results() ignores games the committed slates do not contain", {
  rows <- make_row(2L, "2026-10-24", 31, "W", "MIL", "TB")
  results <- data.frame(game_pk = 999L, status_detail = "Final",
                        home_score = 7L, away_score = 1L, stringsAsFactors = FALSE)

  out <- apply_results(rows, results)

  expect_equal(out$n_changed, 0L)
  expect_false(out$rows$is_completed[1])
})

test_that("refresh_live_results() writes scores and rebuilds the series summary", {
  dir <- write_fixture_data_dir()

  res <- refresh_live_results(season = 2026, data_dir = dir,
                              url_reader = stub_reader(),
                              today = as.Date("2026-10-25"))

  expect_equal(res$n_changed, 1L)

  wk31 <- fromJSON(file.path(dir, "matchups", "week-31.json"), simplifyDataFrame = TRUE)
  expect_true(all(wk31$is_completed))
  expect_equal(wk31$home_score[2], 5L)

  ws <- fromJSON(file.path(dir, "world_series.json"), simplifyVector = FALSE)
  expect_equal(ws$status, "in_progress")
  expect_equal(ws$games_played, 2L)
  expect_equal(ws$home_field$team, "MIL")
  expect_equal(ws$home_field$wins, 2L)
  expect_equal(ws$challenger$wins, 0L)

  idx <- fromJSON(file.path(dir, "matchups_index.json"), simplifyVector = FALSE)
  expect_equal(idx$completed_games, 2)
})

test_that("refresh_live_results() is a no-op on a second run", {
  dir <- write_fixture_data_dir()
  refresh_live_results(season = 2026, data_dir = dir, url_reader = stub_reader(),
                       today = as.Date("2026-10-25"))

  before <- vapply(list.files(dir, recursive = TRUE, full.names = TRUE),
                   function(f) paste(readLines(f, warn = FALSE), collapse = ""),
                   character(1))

  second <- refresh_live_results(season = 2026, data_dir = dir, url_reader = stub_reader(),
                                 today = as.Date("2026-10-25"))

  after <- vapply(list.files(dir, recursive = TRUE, full.names = TRUE),
                  function(f) paste(readLines(f, warn = FALSE), collapse = ""),
                  character(1))

  expect_equal(second$n_changed, 0L)
  expect_equal(length(second$files), 0L)
  # Byte-identical, including generated_at: a quiet day must not produce a commit.
  expect_identical(before, after)
})

test_that("refresh_live_results() moves the active week with the date", {
  dir <- write_fixture_data_dir()

  refresh_live_results(season = 2026, data_dir = dir, url_reader = stub_reader(),
                       today = as.Date("2026-10-28"))

  idx <- fromJSON(file.path(dir, "matchups_index.json"), simplifyVector = FALSE)
  expect_equal(idx$active_week, 32)
  expect_equal(idx$available_weeks[[1]]$status, "past")
  expect_equal(idx$available_weeks[[2]]$status, "active")
})

test_that("refresh_live_results() errors loudly when there is no index to patch", {
  empty <- file.path(tempdir(), paste0("refresh-empty-", as.integer(runif(1, 1, 1e6))))
  dir.create(empty, showWarnings = FALSE)

  expect_error(
    refresh_live_results(season = 2026, data_dir = empty, url_reader = stub_reader()),
    "no index at"
  )
})

test_that("fetch_season_results() flattens the API shape it is given", {
  out <- fetch_season_results(2026, stub_reader())

  expect_equal(nrow(out), 4L)
  expect_equal(out$game_pk, 1:4)
  expect_equal(out$status_detail[3], "In Progress")
  expect_true(is.na(out$home_score[4]))
})

# ------------------------------------------------------------------------------
# Landing digest patch (MLB-Analytics#125): slots B/C update yesterday, record
# and calibration in landing_digest.json; today and movers are left alone.
# ------------------------------------------------------------------------------

write_digest_fixture <- function(dir) {
  f31 <- file.path(dir, "matchups", "week-31.json")
  wk <- jsonlite::fromJSON(f31)
  wk$projection_source <- "walk_forward"
  write_json(wk, f31, pretty = FALSE, auto_unbox = TRUE, na = "null")
  digest <- list(
    schema_version = 1L, sport = "mlb", generated_at = "2026-10-25T09:00:00Z",
    slate_date = "2026-10-25", season_state = "postseason", next_milestone = NULL,
    today = list(list(game_id = "3", start_time_utc = "2026-10-26T00:08:00Z", home = "TB",
                      away = "MIL", status = "Scheduled", home_win_prob = 0.5712,
                      away_win_prob = 0.4288, prediction_status = "available")),
    yesterday = list(list(game_id = "2", start_time_utc = "2026-10-25T00:08:00Z", home = "MIL",
                          away = "TB", status = "In Progress", home_win_prob = 0.5712,
                          away_win_prob = 0.4288, prediction_status = "available",
                          home_score = NULL, away_score = NULL, final = FALSE,
                          predicted_winner = "MIL", hit = NULL)),
    record = list(season = list(hits = 0L, games = 0L, excluded = 0L),
                  last_7 = list(hits = 0L, games = 0L, excluded = 0L)),
    calibration = list(),
    movers = list(metric = "elo_rating", windows = list(
      "1" = list(compared_to = "2026-10-24",
                 items = list(list(team = "MIL", previous = 1580, current = 1584.6, delta = 4.6))),
      "7" = list(compared_to = NULL, items = list()),
      "21" = list(compared_to = NULL, items = list())))
  )
  writeLines(ld_to_json(digest), file.path(dir, "landing_digest.json"))
}

test_that("refresh_live_results() patches yesterday, record and calibration in the digest", {
  dir <- write_fixture_data_dir()
  write_digest_fixture(dir)
  f <- file.path(dir, "landing_digest.json")
  res <- refresh_live_results(season = 2026, data_dir = dir, url_reader = stub_reader(),
                              today = as.Date("2026-10-25"))
  expect_true(f %in% res$files)
  d <- jsonlite::fromJSON(f, simplifyVector = FALSE)

  y <- d$yesterday[[1]]
  expect_identical(y$status, "Final")
  expect_true(y$final)
  expect_equal(c(y$home_score, y$away_score), c(5, 4))
  expect_true(y$hit)

  # Games 1 (3-2) and 2 (5-4): MIL at home at 0.5712, both won -> 2 of 2.
  expect_equal(d$record$season, list(hits = 2L, games = 2L, excluded = 0L))
  expect_equal(d$record$last_7$games, 2L)
  expect_equal(vapply(d$calibration, function(b) b$lo, integer(1)), c(50L, 60L, 70L, 80L, 90L))
  expect_equal(d$calibration[[1]]$games, 2L)
  expect_equal(d$calibration[[1]]$actual_rate, 1)

  # Slot A's fields are untouched.
  expect_identical(d$today[[1]]$game_id, "3")
  expect_equal(d$movers$windows[["1"]]$items[[1]]$delta, 4.6)
  expect_false(identical(d$generated_at, "2026-10-25T09:00:00Z"))

  # Second run: nothing changed, nothing written.
  again <- refresh_live_results(season = 2026, data_dir = dir, url_reader = stub_reader(),
                                today = as.Date("2026-10-25"))
  expect_false(f %in% again$files)
})

# ------------------------------------------------------------------------------
# Frozen-season guard (MLB-Analytics#147 assertion M)
#
# On 2026-12-05 a scheduled run rewrote landing_digest.json, a dataset the
# manifest had pinned as season_final since 2026-11-24. Nothing about the games
# had changed — yesterday[] was empty — but record and calibration are
# recomputed from the prediction log on every pass, and a re-grade had landed in
# that log. The frozen hash stopped matching and publish_web.R refused to
# publish anything for the days that followed. These tests hold that line.
# ------------------------------------------------------------------------------

write_frozen_manifest <- function(dir, files) {
  write_json(list(datasets = lapply(files, function(f) {
    list(file = f, lifecycle = "season_final", frozen_sha256 = strrep("a", 64))
  })), file.path(dir, "data_manifest.json"), pretty = TRUE, auto_unbox = TRUE)
}

test_that("frozen_dataset_files() reads season_final pins out of the manifest", {
  dir <- file.path(tempdir(), paste0("frozen-", as.integer(runif(1, 1, 1e6))))
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)

  # No manifest at all: empty, and no error.
  expect_length(frozen_dataset_files(dir), 0L)

  write_json(list(datasets = list(
    list(file = "live.json", lifecycle = "live"),
    # season_final but never actually frozen — not pinned, so not protected.
    list(file = "unpinned.json", lifecycle = "season_final"),
    list(file = "pinned.json", lifecycle = "season_final",
         frozen_sha256 = strrep("a", 64))
  )), file.path(dir, "data_manifest.json"), pretty = TRUE, auto_unbox = TRUE)

  expect_identical(frozen_dataset_files(dir), "pinned.json")
})

test_that("refresh_live_results() will not rewrite a frozen dataset", {
  dir <- write_fixture_data_dir()
  write_frozen_manifest(dir, c("world_series.json", "matchups_index.json"))

  before_ws  <- if (file.exists(file.path(dir, "world_series.json"))) {
    readLines(file.path(dir, "world_series.json"), warn = FALSE)
  } else NULL
  before_idx <- readLines(file.path(dir, "matchups_index.json"), warn = FALSE)

  res <- refresh_live_results(season = 2026, data_dir = dir,
                              url_reader = stub_reader(),
                              today = as.Date("2026-10-25"))

  # Reported, not silently swallowed.
  expect_true("world_series.json" %in% basename(res$frozen_skipped))
  expect_true("matchups_index.json" %in% basename(res$frozen_skipped))
  expect_false(file.path(dir, "matchups_index.json") %in% res$files)

  # Bytes untouched, which is the whole point.
  expect_identical(readLines(file.path(dir, "matchups_index.json"), warn = FALSE),
                   before_idx)
  if (!is.null(before_ws)) {
    expect_identical(readLines(file.path(dir, "world_series.json"), warn = FALSE),
                     before_ws)
  }

  # The unfrozen week files still get their scores.
  wk31 <- fromJSON(file.path(dir, "matchups", "week-31.json"), simplifyDataFrame = TRUE)
  expect_equal(wk31$home_score[2], 5L)
})

test_that("refresh_live_results() still writes everything when nothing is frozen", {
  dir <- write_fixture_data_dir()
  write_json(list(datasets = list(
    list(file = "matchups_index.json", lifecycle = "live")
  )), file.path(dir, "data_manifest.json"), pretty = TRUE, auto_unbox = TRUE)

  res <- refresh_live_results(season = 2026, data_dir = dir,
                              url_reader = stub_reader(),
                              today = as.Date("2026-10-25"))

  expect_length(res$frozen_skipped, 0L)
  expect_true(file.path(dir, "matchups_index.json") %in% res$files)
})
