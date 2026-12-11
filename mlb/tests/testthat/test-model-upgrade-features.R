# ==============================================================================
# tests/testthat/test-model-upgrade-features.R -- SB-8 (MLB-Analytics#218)
#
# Fixture-only tests for tools/model_upgrade/pregame_features.R: every input
# for a game uses only earlier dates (no look-ahead), and hand-counted values
# for bullpen workload and platoon advantage. Never reads the cache.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages(library(testthat))
source("tools/model_upgrade/pregame_features.R")

# Three dates, teams 1 (home) and 2 (away) every day; game 3 is a doubleheader
# partner of game 2 on day 2. Pitchers: 11/21 starters, 12/13/22 relievers.
mk_fixture <- function(late_runs = 0) {
  sched <- data.frame(
    game_pk = 1:4, season = 2027L, game_type = "R",
    official_date = c("2027-04-01", "2027-04-02", "2027-04-02", "2027-04-03"),
    game_start = c("2027-04-01T23:00:00Z", "2027-04-02T17:00:00Z", "2027-04-02T23:00:00Z", "2027-04-03T23:00:00Z"),
    status = "Final", home_team_id = 1L, away_team_id = 2L,
    home_score = c(3L, 1L, 4L, 2L), away_score = c(1L, 2L, 0L, 5L), stringsAsFactors = FALSE)
  pit <- data.frame(
    game_pk = rep(1:4, each = 4), side = rep(c("home", "home", "away", "away"), 4),
    team_id = rep(c(1L, 1L, 2L, 2L), 4), pitcher_id = rep(c(11L, 12L, 21L, 22L), 4),
    appearance = rep(c(1L, 2L, 1L, 2L), 4), outs = rep(c(18, 9, 15, 12), 4),
    k = 5, bb = 1, hbp = 0, h = 5, r = 2, er = 2, hr = c(rep(1, 12), late_runs, 1, 1, 1), bf = 25,
    pitches = rep(c(90, 30, 85, 40), 4))
  bat <- data.frame(
    game_pk = rep(1:4, each = 18), side = rep(rep(c("home", "away"), each = 9), 4),
    team_id = rep(rep(1:2, each = 9), 4), batter_id = rep(c(101:109, 201:209), 4),
    slot = rep(1:9, 8), pa = 4, ab = 4, h = 1, d2 = 0, d3 = 0, hr = 0, bb = 0, hbp = 0, sf = 0, so = 1)
  ppl <- data.frame(player_id = c(11L, 12L, 21L, 22L, 101:109, 201:209),
                    bat_side = c(rep("R", 4), rep("L", 5), rep("R", 4), "S", rep("R", 8)),
                    pitch_hand = c("R", "R", "L", "R", rep("R", 18)), stringsAsFactors = FALSE)
  list(season = 2027L, schedule = sched, pitching = pit, batting = bat, people = ppl)
}

test_that("inputs use only earlier dates", {
  a <- mu_team_game_inputs(mk_fixture(late_runs = 0))
  b <- mu_team_game_inputs(mk_fixture(late_runs = 5))   # changes game 4's starter line only
  expect_identical(a, b)                                # game 4's own line never feeds game 4 or earlier
  # First game of the season: nothing before it, so every rate is the league default.
  g1 <- a[a$game_pk == 1, ]
  expect_true(all(g1$starter_season_ip == 0))
  expect_true(all(g1$bp_pitches_3d == 0))
})

test_that("doubleheader games share the same pre-game state", {
  a <- mu_team_game_inputs(mk_fixture())
  h2 <- a[a$game_pk == 2 & a$side == "home", ]; h3 <- a[a$game_pk == 3 & a$side == "home", ]
  expect_equal(h2$bp_pitches_1d, h3$bp_pitches_1d)
  expect_equal(h2$lineup_woba, h3$lineup_woba)
})

test_that("bullpen workload counts relief pitches on previous days", {
  a <- mu_team_game_inputs(mk_fixture())
  h4 <- a[a$game_pk == 4 & a$side == "home", ]
  expect_equal(h4$bp_pitches_1d, 60)   # games 2 and 3 on day 2, 30 relief pitches each
  expect_equal(h4$bp_pitches_3d, 90)   # plus 30 on day 1
  expect_equal(h4$bp_arms_back_to_back, 1)  # pitcher 12 threw on days 1 and 2
})

test_that("platoon advantage counts batters opposite the starter's hand", {
  a <- mu_team_game_inputs(mk_fixture())
  # Home lineup (5 L, 4 R) faces a left-handed starter (21): the 4 R have the edge.
  expect_equal(a$lineup_platoon_adv[a$game_pk == 1 & a$side == "home"], 4)
  # Away lineup (1 S, 8 R) faces a right-handed starter (11): only the switch hitter.
  expect_equal(a$lineup_platoon_adv[a$game_pk == 1 & a$side == "away"], 1)
})
