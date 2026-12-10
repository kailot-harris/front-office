# ==============================================================================
# tests/testthat/test-forecast-ledger.R -- MLB forecast ledger (MLB-Analytics#217)
#
# Fixture-driven: a temp data dir with matchups_index.json + matchups/week-01.json
# and an in-memory schedule, all with invented future (2027) dates, so the tests
# never read the published data or the cache. Covers acceptance (b) of the issue:
# a dry run against a future-dated fixture game writes a genuine row, and a
# second run leaves it unchanged.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages({ library(testthat); library(jsonlite) })
dir.create("logs", showWarnings = FALSE)
Sys.setenv(MLB_SKIP_MANIFEST_AUTORUN = "1")
source("logging_utils.R")
source("config.R")
source("tools/build_forecast_ledger.R")

utc <- function(x) as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# ------------------------------------------------------------------------------
# Fixture. Season 2027; every start is UTC.
#   9001-9003  completed before the forecast (NYY 2-1, BOS 1-1, TB 0-1)
#   9004       NYY lost at home to BOS, first pitch 09:00 -> not "before the game"
#              for a 12:00 forecast (start + 4 h > cutoff), so it must NOT count
#   9101/9102  doubleheader NYY v BOS on 2027-04-02, distinct game_pks
#   9103       already under way at the 12:30 run (first pitch 12:15)
#   9104       beyond the 36 h horizon
#   9105       placeholder teams ("MLB"), no real matchup yet
# ------------------------------------------------------------------------------
fx_games <- function() {
  # One row per fixture game (see the table above); scores and probabilities are
  # synthetic test inputs, never published.
  g <- utils::read.csv(text = paste(
    "game_pk,game_date,start,home_team,away_team,status,home_score,away_score,home_win_prob",
    "9001,2027-03-30,2027-03-30T23:00:00Z,NYY,BOS,Final,5,2,0.55",
    "9002,2027-03-31,2027-03-31T23:00:00Z,BOS,NYY,Final,3,1,0.52",
    "9003,2027-03-31,2027-03-31T23:05:00Z,NYY,TB,Final,4,0,0.6",
    "9004,2027-04-02,2027-04-02T09:00:00Z,NYY,BOS,Final,1,6,0.57",
    "9101,2027-04-02,2027-04-02T17:05:00Z,NYY,BOS,Scheduled,,,0.5612",
    "9102,2027-04-02,2027-04-02T21:10:00Z,NYY,BOS,Scheduled,,,0.5598",
    "9103,2027-04-02,2027-04-02T12:15:00Z,TB,BOS,In Progress,,,0.48",
    "9104,2027-04-04,2027-04-04T23:00:00Z,TB,NYY,Scheduled,,,0.47",
    "9105,2027-04-02,2027-04-02T23:00:00Z,MLB,MLB,Scheduled,,,0.5",
    sep = "
"),
    colClasses = c(game_pk = "integer", home_score = "integer", away_score = "integer",
                   game_date = "character", start = "character"),
    stringsAsFactors = FALSE)
  data.frame(game_pk = g$game_pk, game_date = g$game_date, start = g$start, game_type = "R",
             home_team = g$home_team, away_team = g$away_team, status = g$status,
             home_score = g$home_score, away_score = g$away_score,
             home_win_prob = g$home_win_prob, projection_source = "walk_forward",
             stringsAsFactors = FALSE)
}

fx_schedule <- function(g) {
  data.frame(game_pk = g$game_pk, game_date = g$start, official_date = g$game_date,
             game_type = g$game_type, status_detailed_state = g$status,
             home_score = g$home_score, away_score = g$away_score, stringsAsFactors = FALSE)
}

fx_write_data_dir <- function(g, generated_at, dir = tempfile("fl_data_")) {
  dir.create(file.path(dir, "matchups"), recursive = TRUE, showWarnings = FALSE)
  week <- lapply(seq_len(nrow(g)), function(i) list(
    game_pk = g$game_pk[i], game_date = g$game_date[i], week = 1L, game_type = g$game_type[i],
    status_detail = g$status[i], home_team = g$home_team[i], away_team = g$away_team[i],
    is_completed = g$status[i] == "Final", home_win_prob = g$home_win_prob[i],
    away_win_prob = 1 - g$home_win_prob[i], projection_source = g$projection_source[i],
    home_score = if (is.na(g$home_score[i])) NULL else g$home_score[i],
    away_score = if (is.na(g$away_score[i])) NULL else g$away_score[i]))
  writeLines(toJSON(week, auto_unbox = TRUE, null = "null"), file.path(dir, "matchups", "week-01.json"))
  writeLines(toJSON(list(generated_at = generated_at, season = 2027L,
                         available_weeks = list(list(week = 1L))), auto_unbox = TRUE),
             file.path(dir, "matchups_index.json"))
  dir
}

fx_build <- function(g, generated_at, now, existing = NULL, ...) {
  dd <- fx_write_data_dir(g, generated_at)
  build_forecast_ledger(run_time = utc(now), data_dir = dd, existing = existing,
                        schedule = fx_schedule(g), ...)
}

rows_by_key <- function(l) { r <- l$rows; names(r) <- vapply(r, .fl_key, character(1)); r }

# Independent re-statement of the owner's formula for one game.
hand_baseline <- function(hw, hl, aw, al, prev = MLB_LEAGUE_HOME_WIN_RATE[["2026"]]) {
  ph <- (hw + 5) / (hw + hl + 10); pa <- (aw + 5) / (aw + al + 10)
  neutral <- ph * (1 - pa) / (ph * (1 - pa) + pa * (1 - ph))
  h <- prev$home_wins / prev$games
  round(1 / (1 + exp(-(log(neutral / (1 - neutral)) + log(h / (1 - h))))), 4)
}

# ------------------------------------------------------------------------------
test_that("acceptance (b): a future-dated game gets a genuine row, and a rerun leaves it unchanged", {
  g <- fx_games()
  r1 <- fx_build(g, "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  k1 <- rows_by_key(r1$ledger)
  expect_setequal(names(k1), c("9101|genuine", "9102|genuine"))
  row <- k1[["9101|genuine"]]
  expect_identical(names(row), FL_ROW_FIELDS)
  expect_identical(row$game_id, "9101")
  expect_identical(row$game_start, "2027-04-02T17:05:00Z")
  expect_identical(row$forecast_generated_at, "2027-04-02T12:00:00Z")
  expect_equal(row$home_win_probability, 0.5612)
  expect_identical(row$baseline_coin_flip, 0.5)
  expect_true(is.na(row$home_won))

  # Rerun three hours later with a different forecast for the same games.
  g2 <- g; g2$home_win_prob[g2$game_pk %in% c(9101L, 9102L)] <- c(0.61, 0.39)
  r2 <- fx_build(g2, "2027-04-02T15:00:00Z", "2027-04-02T15:10:00Z", existing = r1$ledger)
  expect_identical(r2$ledger$rows, r1$ledger$rows)
  expect_identical(r2$stats$added, 0L)
  expect_identical(r2$ledger$generated_at, "2027-04-02T15:10:00Z")

  # The CLI dry run does the same against the fixture on disk.
  out1 <- tempfile(fileext = ".json"); out2 <- tempfile(fileext = ".json")
  sched <- tempfile(fileext = ".rds"); saveRDS(fx_schedule(g), sched)
  dd <- fx_write_data_dir(g, "2027-04-02T12:00:00Z")
  rs <- file.path(R.home("bin"), "Rscript")
  cli <- function(now, ledger_in, out) system2(rs, c("--vanilla", "tools/build_forecast_ledger.R", "--dry-run",
                                                    "--now", now, "--data-dir", shQuote(dd), "--schedule", shQuote(sched),
                                                    "--ledger", shQuote(ledger_in), "--out", shQuote(out)),
                                              stdout = TRUE, stderr = TRUE)
  cli("2027-04-02T12:30:00Z", tempfile(), out1)
  cli("2027-04-02T15:10:00Z", out1, out2)
  a <- fl_read_ledger(out1); b <- fl_read_ledger(out2)
  expect_identical(length(a$rows), 2L)
  expect_identical(a$rows, b$rows)
  expect_identical(a$rows[[1]]$kind, "genuine")
})

test_that("doubleheader games are separate rows with distinct game_ids", {
  r <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  ids <- vapply(r$ledger$rows, `[[`, "", "game_id")
  expect_identical(sort(ids), c("9101", "9102"))
  expect_identical(vapply(r$ledger$rows, `[[`, "", "game_date"), c("2027-04-02", "2027-04-02"))
})

test_that("genuine rows skip started games, games past the horizon and placeholder teams", {
  r <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  ids <- vapply(r$ledger$rows, `[[`, "", "game_id")
  expect_false(any(c("9103", "9104", "9105") %in% ids))
  # A forecast written after first pitch is never genuine.
  r_late <- fx_build(fx_games(), "2027-04-02T17:30:00Z", "2027-04-02T17:31:00Z")
  expect_false("9101" %in% vapply(r_late$ledger$rows, `[[`, "", "game_id"))
})

test_that("baseline_home_record matches a hand computation and uses only pre-game results", {
  r <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  # NYY 2-1 (9001 W, 9002 L, 9003 W); BOS 1-1 (9001 L, 9002 W). 9004 (09:00 start) is excluded.
  expected <- hand_baseline(2, 1, 1, 1)
  expect_equal(rows_by_key(r$ledger)[["9101|genuine"]]$baseline_home_record, expected)
  expect_false(isTRUE(all.equal(expected, hand_baseline(2, 2, 2, 1))))
  # Same-day doubleheader games share the same pre-forecast information.
  expect_equal(rows_by_key(r$ledger)[["9102|genuine"]]$baseline_home_record, expected)
})

test_that("results fill home_won null -> value and nothing else changes", {
  g <- fx_games()
  r1 <- fx_build(g, "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  g$status[g$game_pk == 9101L] <- "Final"; g$home_score[g$game_pk == 9101L] <- 2L; g$away_score[g$game_pk == 9101L] <- 7L
  r2 <- fx_build(g, "2027-04-03T10:00:00Z", "2027-04-03T10:05:00Z", existing = r1$ledger)
  a <- rows_by_key(r1$ledger)[["9101|genuine"]]; b <- rows_by_key(r2$ledger)[["9101|genuine"]]
  expect_identical(b$home_won, FALSE)
  a$home_won <- FALSE
  expect_identical(a, b)
  expect_identical(r2$stats$filled, 1L)
  # A resolved result never flips.
  bad <- r2$ledger$rows; bad[[1]]$home_won <- !bad[[1]]$home_won
  expect_error(fl_assert_append_only(r2$ledger$rows, bad), "resolved home_won changed")
})

test_that("postponed games move only while the forecast still precedes the new start", {
  g <- fx_games()
  r1 <- fx_build(g, "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  g$start[g$game_pk == 9102L] <- "2027-04-03T17:05:00Z"; g$game_date[g$game_pk == 9102L] <- "2027-04-03"
  r2 <- fx_build(g, "2027-04-02T22:00:00Z", "2027-04-02T22:05:00Z", existing = r1$ledger)
  moved <- rows_by_key(r2$ledger)[["9102|genuine"]]
  expect_identical(moved$game_start, "2027-04-03T17:05:00Z")
  expect_identical(moved$game_date, "2027-04-03")
  expect_identical(moved$forecast_generated_at, "2027-04-02T12:00:00Z")
  expect_identical(r2$stats$moved, 1L)

  # Moved EARLIER, to before the 12:00 forecast: row left as is, game flagged.
  g3 <- fx_games(); g3$start[g3$game_pk == 9101L] <- "2027-04-02T11:50:00Z"
  r3 <- fx_build(g3, "2027-04-02T12:40:00Z", "2027-04-02T12:45:00Z", existing = r1$ledger)
  expect_identical(rows_by_key(r3$ledger)[["9101|genuine"]], rows_by_key(r1$ledger)[["9101|genuine"]])
  expect_length(r3$stats$flags, 1L)
  expect_match(r3$stats$flags, "9101")
})

test_that("--backfill-season writes backtest rows stamped after first pitch, beside genuine ones", {
  g <- fx_games()
  r1 <- fx_build(g, "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  g$status[g$game_pk == 9101L] <- "Final"; g$home_score[g$game_pk == 9101L] <- 7L; g$away_score[g$game_pk == 9101L] <- 2L
  r2 <- fx_build(g, "2027-04-03T10:00:00Z", "2027-04-03T10:05:00Z", existing = r1$ledger, backfill_season = 2027L)
  k <- rows_by_key(r2$ledger)
  expect_setequal(names(k), c("9001|backtest", "9002|backtest", "9003|backtest", "9004|backtest",
                              "9101|backtest", "9101|genuine", "9102|genuine"))
  for (r in Filter(function(r) r$kind == "backtest", r2$ledger$rows)) {
    expect_identical(r$forecast_generated_at, "2027-04-03T10:05:00Z")
    expect_true(utc(r$forecast_generated_at) > utc(r$game_start))
  }
  # First game of the season: both teams at the 5-5 prior, so neutral .500.
  expect_equal(k[["9001|backtest"]]$baseline_home_record, hand_baseline(0, 0, 0, 0))
  # 9004 at 09:00 on 04-02 sees 9001-9003 but not itself.
  expect_equal(k[["9004|backtest"]]$baseline_home_record, hand_baseline(2, 1, 1, 1))
  # The genuine row is untouched apart from its result.
  expect_identical(k[["9101|genuine"]]$home_win_probability, rows_by_key(r1$ledger)[["9101|genuine"]]$home_win_probability)
  expect_identical(k[["9101|genuine"]]$home_won, TRUE)
  expect_error(fx_build(g, "2027-04-03T10:00:00Z", "2027-04-03T10:05:00Z", backfill_season = 2026L),
               "published matchup files are season 2027")
})

test_that("a new season archives the old rows and starts the file over; seasons never go backwards", {
  old <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")$ledger
  old$season <- "2026"
  for (i in seq_along(old$rows)) old$rows[[i]]$game_date <- "2026-09-01"
  arch <- tempfile("fl_arch_")
  r <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z", existing = old, archive_dir = arch)
  expect_identical(r$ledger$season, "2027")
  expect_true(file.exists(file.path(arch, "forecast_ledger_2026.json")))
  expect_identical(fl_read_ledger(file.path(arch, "forecast_ledger_2026.json"))$rows, old$rows)
  newer <- r$ledger; newer$season <- "2028"
  expect_error(fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z", existing = newer, archive_dir = arch),
               "never go backwards")
})

test_that("validation enforces the SB-1 contract", {
  l <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")$ledger
  expect_true(validate_forecast_ledger(l))
  bad <- function(f) { x <- l; x$rows[[1]] <- f(x$rows[[1]]); x }
  expect_error(validate_forecast_ledger(bad(function(r) { r$forecast_generated_at <- r$game_start; r })), "not generated before")
  expect_error(validate_forecast_ledger(bad(function(r) { r$home_win_probability <- 1; r })), "strictly inside")
  expect_error(validate_forecast_ledger(bad(function(r) { r$baseline_coin_flip <- 0.4999; r })), "exactly 0.5")
  expect_error(validate_forecast_ledger(bad(function(r) { r$home_team <- "nyy"; r })), "capital letters")
  expect_error(validate_forecast_ledger(bad(function(r) { r$away_team <- r$home_team; r })), "equals away_team")
  expect_error(validate_forecast_ledger(bad(function(r) { r$game_start <- "2027-04-02T17:05:00+00:00"; r })), "UTC")
  expect_error(validate_forecast_ledger(bad(function(r) { r[c(6, 1:5, 7:11)] })), "order")
  expect_error(validate_forecast_ledger(bad(function(r) { r$game_date <- "2026-04-02"; r })), "one season per file")
  dup <- l; dup$rows[[2]] <- dup$rows[[1]]
  expect_error(validate_forecast_ledger(dup), "duplicate")
  early <- l; early$generated_at <- "2027-04-01T00:00:00Z"
  expect_error(validate_forecast_ledger(early), "after the file's generated_at")
  expect_equal(fl_clamp(0), 0.001)
  expect_equal(fl_clamp(0.5), 0.5)
  expect_equal(fl_clamp(1), 0.999)
})

test_that("the written file passes the publish gate's betting scan and keeps one row per line", {
  r <- fx_build(fx_games(), "2027-04-02T12:00:00Z", "2027-04-02T12:30:00Z")
  f <- tempfile(fileext = ".json"); fl_write_ledger(r$ledger, f)
  expect_identical(fl_read_ledger(f)$rows, r$ledger$rows)
  lines <- readLines(f)
  expect_identical(sum(grepl('^    \\{"game_id"', lines)), 2L)
  pw <- new.env()
  sys.source("tools/publish_web.R", envir = pw)
  z <- pw$.assert_zero_betting(c(f, WEB_JSON_FORECAST_LEDGER))
  expect_true(z$pass, info = paste(z$violations, collapse = "; "))
})

test_that("config: the ledger is published, live off-season and never frozen", {
  expect_true(WEB_JSON_FORECAST_LEDGER %in% WEB_DATA_FILES)
  expect_true(WEB_JSON_FORECAST_LEDGER %in% WEB_DATA_FILES_OFFSEASON)
  expect_false("forecast_ledger.json" %in% WEB_DATA_SEASON_FILES)
  expect_identical(mlb_data_lifecycle("forecast_ledger.json")[["forecast_ledger.json"]]$lifecycle, "live")
  for (s in names(MLB_LEAGUE_HOME_WIN_RATE)) {
    e <- MLB_LEAGUE_HOME_WIN_RATE[[s]]
    expect_true(e$home_wins / e$games > 0.5 && e$home_wins / e$games < 0.56, info = s)
  }
})

test_that("the published ledger (2026 backfill) satisfies the contract", {
  skip_if_not(file.exists(WEB_JSON_FORECAST_LEDGER))
  l <- fl_read_ledger(WEB_JSON_FORECAST_LEDGER)
  expect_true(validate_forecast_ledger(l))
  expect_identical(l$season, "2026")
  kinds <- vapply(l$rows, `[[`, "", "kind")
  expect_true(all(kinds %in% FL_KINDS))
  expect_gt(sum(kinds == "backtest"), 2400L)
})
