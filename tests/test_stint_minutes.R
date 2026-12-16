# ==============================================================================
# tests/test_stint_minutes.R
#
# NBA_analytics#296: every stint carries start_clock / end_clock (elapsed game
# seconds since the opening tip) and minutes, and each team's stint minutes in a
# game add up to 48 + 5 per overtime. Runs stint_clock_utils.R on a test-only
# fixture of two real 2026-27 games (one regulation, one with an overtime)
# extracted from the play-by-play cache, so CI needs no cache or network.
# A deliberately broken stint table must be reported as failing.
#
# Usage: Rscript tests/test_stint_minutes.R
#
# CI does not install testthat, so this file defines its own small test_that /
# expect_* helpers below and exits non-zero on any failure.
# ==============================================================================

.n_checks <- 0L
.n_fails <- 0L
.check <- function(cond, label, info = NULL) {
  .n_checks <<- .n_checks + 1L
  if (isTRUE(cond)) {
    cat("  PASS", label, "\n")
  } else {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL", label, "\n")
    if (!is.null(info)) cat(info, "\n")
  }
}
test_that <- function(desc, code) {
  cat("--", desc, "\n")
  tryCatch(code, error = function(e) {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL (error)", conditionMessage(e), "\n")
  })
  invisible(NULL)
}
expect_true <- function(x, info = NULL)
  .check(isTRUE(all(x)), deparse(substitute(x))[1], info)
expect_false <- function(x, info = NULL)
  .check(isTRUE(!any(x)), paste("not", deparse(substitute(x))[1]), info)
expect_equal <- function(object, expected, tolerance = 1.5e-8, info = NULL)
  .check(isTRUE(all.equal(object, expected, tolerance = tolerance,
                          check.attributes = FALSE)),
         deparse(substitute(object))[1], info)

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f))
          else if (file.exists("stint_clock_utils.R")) file.path(getwd(), "tests")
          else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))
source(file.path(REPO_ROOT, "stint_clock_utils.R"))

fx_dir <- file.path(REPO_ROOT, "tests", "fixtures")
pbp <- read.csv(file.path(fx_dir, "stint_minutes_pbp.csv"),
                colClasses = c(game_id = "character", athlete_id_1 = "character",
                               athlete_id_2 = "character"),
                stringsAsFactors = FALSE)
roster <- read.csv(file.path(fx_dir, "stint_minutes_roster.csv"),
                   colClasses = c(game_id = "character", player_id = "character"),
                   stringsAsFactors = FALSE)

REG_GAME <- "401910050"
OT_GAME <- "401909299"

stints <- do.call(rbind, lapply(split(pbp, pbp$game_id), function(g)
  extract_game_stints(g, roster[roster$game_id == g$game_id[1], ])))
stints$stint_key <- paste(stints$game_id, stints$period, stints$local_stint, sep = "-")

test_that("clock helpers follow the contract", {
  expect_equal(period_start_seconds(1:6), c(0, 720, 1440, 2160, 2880, 3180))
  expect_equal(period_end_seconds(c(4, 5)), c(2880, 3180))
  expect_equal(game_length_minutes(c(4, 5, 6)), c(48, 53, 58))
  g <- data.frame(period_number = c(1, 1, 5), clock_minutes = c(12, 0, 4),
                  clock_seconds = c(0, 23.5, 30))
  expect_equal(event_elapsed_seconds(g), c(0, 696.5, 2910))
})

test_that("fixture covers a regulation game and an overtime game", {
  per <- tapply(stints$game_periods, stints$game_id, max)
  expect_equal(unname(per[REG_GAME]), 4)
  expect_equal(unname(per[OT_GAME]), 5)
})

test_that("stints have valid clocks, minutes and contract stint keys", {
  expect_true(all(c("start_clock", "end_clock", "minutes") %in% names(stints)))
  expect_true(all(stints$start_clock <= stints$end_clock))
  expect_equal(stints$minutes, (stints$end_clock - stints$start_clock) / 60)
  expect_true(all(stints$start_clock >= period_start_seconds(stints$period)))
  expect_true(all(stints$end_clock <= period_end_seconds(stints$period)))
  expect_true(all(grepl("^[0-9]+-[0-9]+-[0-9]+$", stints$stint_key)))
  first <- stints[!duplicated(paste(stints$game_id, stints$period)), ]
  expect_true(all(first$local_stint == 1))
  # every stint has five players a side
  per_side <- table(stints$stint_key, stints$is_home)
  expect_true(all(per_side == 5))
})

test_that("each team's stint minutes equal the game length", {
  res <- check_stint_minutes(stints)
  expect_equal(nrow(res), 4)  # two games x two teams
  expect_true(all(res$ok), info = paste(capture.output(print(res)), collapse = "\n"))
  expect_equal(sort(unique(res$expected)), c(48, 53))
  expect_equal(res$minutes[res$game_id == OT_GAME], c(53, 53), tolerance = 1e-9)
  expect_equal(res$minutes[res$game_id == REG_GAME], c(48, 48), tolerance = 1e-9)
})

test_that("a broken stint table is reported as failing, not dropped", {
  # drop one OT stint: the OT game falls short for both teams
  victim <- stints$stint_key[stints$game_id == OT_GAME & stints$period == 5][1]
  broken <- stints[stints$stint_key != victim, ]
  res <- check_stint_minutes(broken)
  expect_equal(nrow(res), 4)
  expect_false(any(res$ok[res$game_id == OT_GAME]))
  expect_true(all(res$ok[res$game_id == REG_GAME]))
  expect_true(all(res$minutes[res$game_id == OT_GAME] < 53))

  # stretch a stint into its neighbour: overlap is caught even if a total matches
  k <- stints$stint_key[stints$game_id == REG_GAME & stints$period == 1][1]
  over <- stints
  over$end_clock[over$stint_key == k] <- over$end_clock[over$stint_key == k] + 30
  over_res <- check_stint_minutes(over)
  expect_false(any(over_res$ok[over_res$game_id == REG_GAME]))
  expect_true(any(over_res$overlap))

  # a game with only one side present is listed with a missing side
  one_side <- stints[!(stints$game_id == REG_GAME & !stints$is_home), ]
  os <- check_stint_minutes(one_side)
  expect_true("(missing side)" %in% os$team)
  expect_false(all(os$ok[os$game_id == REG_GAME]))
})

cat(sprintf("%d checks, %d failure(s)\n", .n_checks, .n_fails))
if (.n_fails > 0L) quit(status = 1L)
