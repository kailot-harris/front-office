# ==============================================================================
# test_forecast_ledger.R
# build_forecast_ledger.R: the shared baseline, the genuine/backtest rule, the
# append-only merge, postponements, and a dry run against a future-dated
# fixture slate (data/fixtures/forecast_ledger_future_slate.json) that must
# produce a genuine row which a second run leaves unchanged.
#
# Runs offline. Reads only the tracked fixture; writes only to tempdir().
# ==============================================================================

args_all <- commandArgs(trailingOnly = FALSE)
f <- sub("^--file=", "", args_all[grepl("^--file=", args_all)])
if (length(f) == 1 && nzchar(f) && file.exists(f)) {
  cand <- normalizePath(dirname(dirname(dirname(f))), winslash = "/", mustWork = FALSE)
  if (file.exists(file.path(cand, "config.R"))) setwd(cand)
}
cur <- getwd()
while (!file.exists(file.path(cur, "config.R")) && dirname(cur) != cur) cur <- dirname(cur)
if (file.exists(file.path(cur, "config.R"))) setwd(cur)

suppressPackageStartupMessages(library(testthat))
repo_root <- getwd()
source(file.path(repo_root, "build_forecast_ledger.R"))

utc <- function(x) as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

spine_of <- function(...) {
  rows <- list(...)
  data.frame(
    game_id = vapply(rows, `[[`, "", "id"),
    game_date = as.Date(vapply(rows, `[[`, "", "date")),
    home_team = vapply(rows, `[[`, "", "home"),
    away_team = vapply(rows, `[[`, "", "away"),
    is_completed = vapply(rows, function(r) !is.na(r$home_won), logical(1)),
    home_won = vapply(rows, function(r) r$home_won, logical(1)),
    home_win_prob = vapply(rows, function(r) r$prob %||% NA_real_, numeric(1)),
    is_playoff = vapply(rows, function(r) isTRUE(r$playoff), logical(1)),
    stringsAsFactors = FALSE
  )
}
no_logged <- data.frame(game_id = character(), forecast_at = as.POSIXct(character(), tz = "UTC"),
                        prob = numeric(), stringsAsFactors = FALSE)
no_backtest <- data.frame(game_id = character(), prob = numeric(), stringsAsFactors = FALSE)

# ------------------------------------------------------------------------------
# Baseline
# ------------------------------------------------------------------------------
test_that("baseline: even teams with no home advantage is 0.5", {
  expect_equal(baseline_home_record_probability(0, 0, 0, 0), 0.5)
  expect_equal(baseline_home_record_probability(7, 3, 7, 3), 0.5)
})

test_that("baseline: shrinks by 5 wins and 5 losses, then log5", {
  # 1-0 vs 0-1: (1+5)/(1+10) = 6/11 and 5/11; log5 = 36 / (36 + 25).
  expect_equal(baseline_home_record_probability(1, 0, 0, 1), 36 / 61)
  # 10-0 vs 0-10: 15/20 and 5/20; log5 = .75*.75 / (.75*.75 + .25*.25) = 0.9.
  expect_equal(baseline_home_record_probability(10, 0, 0, 10), 0.9)
})

test_that("baseline: home advantage shifts the log-odds", {
  hfa <- qlogis(0.56)
  expect_equal(baseline_home_record_probability(0, 0, 0, 0, hfa), 0.56)
  p <- baseline_home_record_probability(1, 0, 0, 1, hfa)
  expect_equal(qlogis(p), qlogis(36 / 61) + hfa)
})

test_that("league home advantage uses that season's regular-season home win rate", {
  # One row per team-game: game a twice (deduped), b, a 2025 playoff game c, a 2024 game d.
  box <- rbind(
    data.frame(game_id = "a", season = 2025L, season_type = 2L, team_home_away = "home", team_winner = TRUE),
    data.frame(game_id = "a", season = 2025L, season_type = 2L, team_home_away = "home", team_winner = TRUE),
    data.frame(game_id = "b", season = 2025L, season_type = 2L, team_home_away = "home", team_winner = FALSE),
    data.frame(game_id = "c", season = 2025L, season_type = 3L, team_home_away = "home", team_winner = TRUE),
    data.frame(game_id = "d", season = 2024L, season_type = 2L, team_home_away = "home", team_winner = TRUE)
  )
  # Season 2025, type 2, deduped: games a (home won) and b (home lost) -> 0.5.
  expect_equal(league_home_advantage_log_odds(box, 2025), 0)
  expect_true(is.na(league_home_advantage_log_odds(box, 2019)))
})

test_that("pre-game records use only earlier dates", {
  sp <- spine_of(
    list(id = "1", date = "2030-06-01", home = "A", away = "B", home_won = TRUE),
    list(id = "2", date = "2030-06-02", home = "B", away = "A", home_won = TRUE),
    list(id = "3", date = "2030-06-02", home = "C", away = "A", home_won = NA, prob = 0.5)
  )
  r <- pregame_records(sp)
  # Game 1 has no earlier games: both sides 0-0.
  expect_equal(r$home_wins[1] + r$home_losses[1] + r$away_wins[1] + r$away_losses[1], 0)
  # Game 3 (same day as game 2) sees only game 1: C is 0-0, A is 1-0.
  expect_equal(r$home_wins[3] + r$home_losses[3], 0)
  expect_equal(r$away_wins[3], 1)
  expect_equal(r$away_losses[3], 0)
})

test_that("playoff games carry the regular-season record", {
  sp <- spine_of(
    list(id = "1", date = "2030-08-01", home = "A", away = "B", home_won = TRUE),
    list(id = "2", date = "2030-09-10", home = "A", away = "B", home_won = TRUE, playoff = TRUE),
    list(id = "3", date = "2030-09-12", home = "B", away = "A", home_won = NA, prob = 0.5, playoff = TRUE)
  )
  r <- pregame_records(sp)
  # Game 3 ignores playoff game 2: A is still 1-0 and B 0-1 from game 1 only.
  expect_equal(r$home_wins[3], 0)
  expect_equal(r$home_losses[3], 1)
  expect_equal(r$away_wins[3], 1)
  expect_equal(r$away_losses[3], 0)
})

test_that("the spine marks postseason games from matchups season_type", {
  m <- data.frame(game_id = c("x", "y"), game_date = c("2030-08-01", "2030-09-10"),
                  season_type = c("regular", "postseason"), home_team = "A", away_team = "B",
                  is_completed = FALSE, actual_winner = NA_character_, home_win_prob = 0.5)
  expect_identical(fl_spine_from_matchups(m)$is_playoff, c(FALSE, TRUE))
})

# ------------------------------------------------------------------------------
# Genuine vs backtest
# ------------------------------------------------------------------------------
sp2 <- spine_of(
  list(id = "g1", date = "2030-06-01", home = "A", away = "B", home_won = TRUE, prob = 0.6),
  list(id = "g2", date = "2030-06-05", home = "B", away = "A", home_won = NA, prob = 0.45)
)
starts2 <- c(g1 = "2030-06-01T23:00:00Z", g2 = "2030-06-05T23:00:00Z")

test_that("a logged forecast is genuine only when recorded before the tip", {
  logged <- data.frame(game_id = c("g1"), forecast_at = utc("2030-06-01T15:00:00Z"), prob = 0.58)
  c1 <- fl_candidate_rows(sp2, starts2, logged, no_backtest, utc("2030-06-03T00:00:00Z"), 0)
  g <- c1[c1$kind == "genuine" & c1$game_id == "g1", ]
  expect_equal(nrow(g), 1)
  expect_equal(g$forecast_generated_at, "2030-06-01T15:00:00Z")
  late <- data.frame(game_id = "g1", forecast_at = utc("2030-06-02T01:00:00Z"), prob = 0.58)
  c2 <- fl_candidate_rows(sp2, starts2, late, no_backtest, utc("2030-06-03T00:00:00Z"), 0)
  expect_equal(nrow(c2[c2$kind == "genuine" & c2$game_id == "g1", ]), 0)
})

test_that("no start time means no genuine row", {
  c1 <- fl_candidate_rows(sp2, c(g1 = starts2[["g1"]]), no_logged, no_backtest,
                          utc("2030-06-03T00:00:00Z"), 0)
  expect_false("g2" %in% c1$game_id)
})

test_that("an unplayed game with a future start gets a genuine row stamped now", {
  now <- utc("2030-06-03T00:00:00Z")
  c1 <- fl_candidate_rows(sp2, starts2, no_logged, no_backtest, now, 0)
  g <- c1[c1$game_id == "g2", ]
  expect_equal(g$kind, "genuine")
  expect_equal(g$forecast_generated_at, "2030-06-03T00:00:00Z")
  expect_equal(g$home_win_probability, 0.45)
  expect_true(is.na(g$home_won))
  # After the tip it is too late.
  c2 <- fl_candidate_rows(sp2, starts2, no_logged, no_backtest, utc("2030-06-06T00:00:00Z"), 0)
  expect_false(any(c2$game_id == "g2" & c2$kind == "genuine"))
})

test_that("backtest rows exist only for games already started", {
  bt <- data.frame(game_id = c("g1", "g2"), prob = c(0.7, 0.3))
  c1 <- fl_candidate_rows(sp2, starts2, no_logged, bt, utc("2030-06-03T00:00:00Z"), 0)
  expect_equal(c1$game_id[c1$kind == "backtest"], "g1")
  expect_true(all(c1$forecast_generated_at[c1$kind == "backtest"] >= c1$game_start[c1$kind == "backtest"]))
})

# ------------------------------------------------------------------------------
# Append-only merge
# ------------------------------------------------------------------------------
test_that("rerun never rewrites a forecast; home_won fills once", {
  r1 <- build_forecast_ledger_rows(NULL, sp2, starts2, no_logged, no_backtest,
                                   utc("2030-06-03T00:00:00Z"), 0)$rows
  sp_b <- sp2
  sp_b$home_win_prob[2] <- 0.2
  r2 <- build_forecast_ledger_rows(r1, sp_b, starts2, no_logged, no_backtest,
                                   utc("2030-06-04T00:00:00Z"), 0)$rows
  expect_identical(r2, r1)
  sp_c <- sp_b
  sp_c$is_completed[2] <- TRUE
  sp_c$home_won[2] <- FALSE
  r3 <- build_forecast_ledger_rows(r2, sp_c, starts2, no_logged, no_backtest,
                                   utc("2030-06-06T00:00:00Z"), 0)$rows
  g <- r3[r3$game_id == "g2" & r3$kind == "genuine", ]
  expect_false(g$home_won)
  expect_equal(g$home_win_probability, 0.45)
  expect_equal(g$forecast_generated_at, "2030-06-03T00:00:00Z")
  expect_identical(r3[, setdiff(FL_ROW_FIELDS, "home_won")], r1[, setdiff(FL_ROW_FIELDS, "home_won")])
})

test_that("a conflicting result is flagged, not overwritten", {
  r1 <- build_forecast_ledger_rows(NULL, sp2, starts2, no_logged, data.frame(game_id = "g1", prob = 0.7),
                                   utc("2030-06-03T00:00:00Z"), 0)$rows
  sp_x <- sp2
  sp_x$home_won[1] <- FALSE
  res <- build_forecast_ledger_rows(r1, sp_x, starts2, no_logged, no_backtest,
                                    utc("2030-06-04T00:00:00Z"), 0)
  expect_true(res$rows$home_won[res$rows$game_id == "g1"])
  expect_length(res$flags, 1)
})

test_that("postponement: a genuine row follows a later start; otherwise flagged and unchanged", {
  now <- utc("2030-06-03T00:00:00Z")
  r1 <- build_forecast_ledger_rows(NULL, sp2, starts2, no_logged, data.frame(game_id = "g1", prob = 0.7),
                                   now, 0)$rows
  later <- starts2
  later[["g2"]] <- "2030-06-09T23:00:00Z"
  sp_p <- sp2
  sp_p$game_date[2] <- as.Date("2030-06-09")
  res <- build_forecast_ledger_rows(r1, sp_p, later, no_logged, no_backtest, utc("2030-06-04T00:00:00Z"), 0)
  g <- res$rows[res$rows$game_id == "g2", ]
  expect_equal(g$game_start, "2030-06-09T23:00:00Z")
  expect_equal(g$game_date, "2030-06-09")
  expect_length(res$flags, 0)

  # Moved earlier than the forecast: the row stays as it was and is flagged.
  earlier <- starts2
  earlier[["g2"]] <- "2030-06-02T23:00:00Z"
  res2 <- build_forecast_ledger_rows(r1, sp2, earlier, no_logged, no_backtest, utc("2030-06-04T00:00:00Z"), 0)
  expect_identical(res2$rows, r1)
  expect_length(res2$flags, 1)

  # A backtest row never moves.
  moved_bt <- starts2
  moved_bt[["g1"]] <- "2030-06-01T20:00:00Z"
  res3 <- build_forecast_ledger_rows(r1, sp2, moved_bt, no_logged, no_backtest, utc("2030-06-04T00:00:00Z"), 0)
  expect_identical(res3$rows, r1)
  expect_length(res3$flags, 1)
})

test_that("one row per game per kind", {
  logged <- data.frame(game_id = "g2", forecast_at = utc("2030-06-02T00:00:00Z"), prob = 0.4)
  r <- build_forecast_ledger_rows(NULL, sp2, starts2, logged, no_backtest, utc("2030-06-03T00:00:00Z"), 0)$rows
  g <- r[r$game_id == "g2", ]
  expect_equal(nrow(g), 1)
  # The recorded (earlier) forecast wins over the one stamped now.
  expect_equal(g$forecast_generated_at, "2030-06-02T00:00:00Z")
  expect_equal(g$home_win_probability, 0.4)
})

# ------------------------------------------------------------------------------
# Dry run against the future-dated fixture slate, end to end through the files
# ------------------------------------------------------------------------------
test_that("fixture dry run: a genuine row is created and a second run leaves it unchanged", {
  fixture <- file.path(repo_root, "data", "fixtures", "forecast_ledger_future_slate.json")
  expect_true(file.exists(fixture))
  root <- tempfile("fl_root_")
  rel <- function(p) substring(normalizePath(p, winslash = "/", mustWork = FALSE),
                               nchar(normalizePath(PROJECT_DIR, winslash = "/", mustWork = FALSE)) + 2L)
  dir.create(file.path(root, dirname(rel(WEB_JSON_MATCHUPS_SLATES))), recursive = TRUE)
  dir.create(file.path(root, dirname(rel(CACHE_WNBA_SCHEDULE))), recursive = TRUE)
  file.copy(fixture, file.path(root, rel(WEB_JSON_MATCHUPS_SLATES)))
  saveRDS(data.frame(game_id = c("fixture-001", "fixture-002", "fixture-003"),
                     game_start_utc = c("2030-06-01T23:00Z", "2030-06-03T23:30Z", "2030-06-05T02:00Z")),
          file.path(root, rel(CACHE_WNBA_SCHEDULE)))
  out <- file.path(root, "forecast_ledger.json")

  suppressWarnings(run_forecast_ledger(out_path = out, input_root = root,
                                       now = utc("2030-06-02T12:00:00Z"), fetch_starts = FALSE,
                                       archive_dir = file.path(root, "archive"), season = 2030L))
  first <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  expect_equal(first$schema_version, 1L)
  expect_equal(first$sport, "wnba")
  expect_equal(first$season, "2030")
  expect_length(first$rows, 1)
  row <- first$rows[[1]]
  expect_equal(row$game_id, "fixture-002")
  expect_equal(row$kind, "genuine")
  expect_equal(row$game_start, "2030-06-03T23:30:00Z")
  expect_equal(row$forecast_generated_at, "2030-06-02T12:00:00Z")
  expect_equal(row$home_win_probability, 0.4213)
  expect_equal(row$baseline_coin_flip, 0.5)
  # CON 0-1 vs NY 1-0, no home advantage (no box scores): 25 / 61.
  expect_equal(row$baseline_home_record, round(25 / 61, 4))
  expect_null(row$home_won)

  # Second run, later, with the forecast changed upstream: the row is unchanged.
  m <- jsonlite::fromJSON(fixture, simplifyVector = FALSE)
  m$matchups[[2]]$home_win_prob <- 0.9
  jsonlite::write_json(m, file.path(root, rel(WEB_JSON_MATCHUPS_SLATES)), auto_unbox = TRUE,
                       null = "null", digits = NA)
  suppressWarnings(run_forecast_ledger(out_path = out, input_root = root,
                                       now = utc("2030-06-02T18:00:00Z"), fetch_starts = FALSE,
                                       archive_dir = file.path(root, "archive"), season = 2030L))
  second <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  expect_identical(second$rows, first$rows)
  expect_equal(second$generated_at, "2030-06-02T18:00:00Z")
  unlink(root, recursive = TRUE)
})

# ------------------------------------------------------------------------------
# Season rollover (owner 2026-12-09)
# ------------------------------------------------------------------------------
old_season_ledger <- function(dir) {
  path <- file.path(dir, "forecast_ledger.json")
  rows <- data.frame(game_id = "old-1", game_date = "2029-06-01", game_start = "2029-06-01T23:00:00Z",
                     home_team = "NY", away_team = "CON", kind = "backtest",
                     forecast_generated_at = "2029-12-01T00:00:00Z", home_win_probability = 0.6,
                     baseline_coin_flip = 0.5, baseline_home_record = 0.55, home_won = TRUE,
                     stringsAsFactors = FALSE)
  fl_write_ledger(rows, path, utc("2029-12-01T00:00:00Z"), 2029L)
  path
}

test_that("rollover copies the finished season byte for byte and starts the new one empty", {
  dir <- tempfile("fl_roll_"); dir.create(dir)
  path <- old_season_ledger(dir)
  before <- readBin(path, "raw", file.size(path))
  archive <- file.path(dir, "archive")
  expect_true(fl_rollover_season(path, 2030L, archive))
  dest <- file.path(archive, "forecast_ledger_2029.json")
  expect_identical(readBin(dest, "raw", file.size(dest)), before)
  # Same season: nothing to do.
  expect_false(fl_rollover_season(dest, 2029L, archive))
  unlink(dir, recursive = TRUE)
})

test_that("run_forecast_ledger archives the old season before writing the new one", {
  dir <- tempfile("fl_roll_"); dir.create(dir)
  path <- old_season_ledger(dir)
  before <- readBin(path, "raw", file.size(path))
  archive <- file.path(dir, "archive")
  # No matchups under this input root: the run keeps (no) rows and restamps.
  suppressWarnings(run_forecast_ledger(out_path = path, input_root = dir, now = utc("2030-05-01T00:00:00Z"),
                                       fetch_starts = FALSE, archive_dir = archive, season = 2030L))
  new <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  expect_equal(new$season, "2030")
  expect_length(new$rows, 0)
  dest <- file.path(archive, "forecast_ledger_2029.json")
  expect_identical(readBin(dest, "raw", file.size(dest)), before)
  unlink(dir, recursive = TRUE)
})

test_that("rollover refuses to go backwards or to overwrite a different archive", {
  dir <- tempfile("fl_roll_"); dir.create(dir)
  path <- old_season_ledger(dir)
  expect_error(fl_rollover_season(path, 2028L, file.path(dir, "archive")), "backwards")
  archive <- file.path(dir, "archive"); dir.create(archive)
  other <- fl_read_existing(path); other$home_win_probability <- 0.1
  fl_write_ledger(other, file.path(archive, "forecast_ledger_2029.json"), utc("2029-12-01T00:00:00Z"), 2029L)
  expect_error(fl_rollover_season(path, 2030L, archive), "differs")
  # An earlier state of the same file (result not yet in) may be replaced.
  earlier <- fl_read_existing(path); earlier$home_won <- NA
  fl_write_ledger(earlier, file.path(archive, "forecast_ledger_2029.json"), utc("2029-11-01T00:00:00Z"), 2029L)
  expect_true(fl_rollover_season(path, 2030L, archive))
  unlink(dir, recursive = TRUE)
})
