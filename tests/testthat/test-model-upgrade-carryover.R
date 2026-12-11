# ==============================================================================
# tests/testthat/test-model-upgrade-carryover.R -- SB-8b (MLB-Analytics#219)
#
# Fixture-only tests for tools/model_upgrade/carryover.R: the carry-over engine
# with no start ratings is the production engine, start ratings are regressed
# toward 1500 by the kept fraction, and they only change where a season starts.
# Never reads the cache.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages(library(testthat))
source("config.R")
source("tools/model_upgrade/carryover.R")
co_load_engine()

mk_season <- function(season, home_scores) {
  n <- length(home_scores)
  sched <- data.frame(
    game_pk = seq_len(n) + season * 100L, season = season, game_type = "R",
    official_date = sprintf("%d-04-%02d", season, seq_len(n)),
    game_start = sprintf("%d-04-%02dT23:00:00Z", season, seq_len(n)),
    status = "Final", home_team_id = rep(c(1L, 2L), length.out = n), away_team_id = rep(c(2L, 1L), length.out = n),
    home_team_name = "H", away_team_name = "A",
    home_score = home_scores, away_score = 3L, stringsAsFactors = FALSE)
  pit <- data.frame(game_pk = rep(sched$game_pk, each = 2), side = c("home", "away"),
                    pitcher_id = rep(c(11L, 21L), n), appearance = 1L,
                    k = 5, outs = 18, bb = 1, h = 5, r = 2, hr = 1)
  list(season = season, schedule = sched, pitching = pit)
}

test_that("no start ratings reproduces the production engine exactly", {
  d <- mk_season(2030L, c(5L, 1L, 6L, 2L, 7L, 0L))
  a <- co_run_season(d, NULL, co_make_carry_engine())
  b <- co_run_season(d, NULL, simulate_elo_walkforward)
  expect_identical(a$games, b$games)
  expect_identical(a$final, b$final)
})

test_that("start ratings are last season's finals regressed toward 1500", {
  fin <- c("1" = 1520, "2" = 1480)
  expect_null(co_start_ratings(fin, 0))
  expect_null(co_start_ratings(NULL, 0.5))
  expect_equal(co_start_ratings(fin, 0.5), c("1" = 1510, "2" = 1490))
  expect_equal(co_start_ratings(c("1" = 1530, "2" = 1490), 0.25), c("1" = 1505, "2" = 1495))
})

test_that("carry-over changes only the season's start, and the first game's forecast", {
  d <- mk_season(2030L, c(5L, 1L, 6L, 2L))
  base <- co_run_season(d, NULL)
  carry <- co_run_season(d, c("1" = 1540, "2" = 1460))
  # game 1: team 1 at home, rated 80 points higher before any result
  # (both teams' rest adjustments are equal; no pitcher history, so no pitcher term)
  pr <- get_elo_params()
  p_expected <- 1 / (1 + 10^(-(80 + pr$hfa - pr$travel_coef * 500^(1/3)) / 400))
  expect_equal(carry$games$p[1], round(p_expected, 4))
  expect_gt(carry$games$p[1], base$games$p[1])
  expect_gt(carry$final[["1"]], base$final[["1"]])
})

test_that("chains seed each season from the previous one only", {
  dd <- list("2030" = mk_season(2030L, c(9L, 9L, 9L, 9L)), "2031" = mk_season(2031L, c(1L, 1L)))
  ch0 <- co_run_chain(dd, 2030:2031, 0)
  ch5 <- co_run_chain(dd, 2030:2031, 0.5)
  expect_identical(ch0[["2030"]]$games, ch5[["2030"]]$games)      # burn-in season starts at 1500 either way
  expect_false(identical(ch0[["2031"]]$games$p, ch5[["2031"]]$games$p))
  expect_identical(ch0[["2031"]]$games, co_run_season(dd[["2031"]], NULL)$games)
})

test_that("postseason forecast matches the ledger's current-Elo formula", {
  expect_equal(co_postseason_prob(1500, 1500), 1 / (1 + 10^(-MLB_ELO_HOME_FIELD_ADVANTAGE / 400)))
  expect_equal(co_postseason_prob(3000, 1000), 0.99)
})
