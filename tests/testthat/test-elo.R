if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else {
    stop("Cannot locate the project root: no config.R at ./ or ../../. Run tests from the repo root or from tests/testthat/.", call. = FALSE)
  }
  setwd(proj_dir)
}

suppressPackageStartupMessages({
  library(testthat)
})

source("logging_utils.R")
source("config.R")
source("mlb_elo_engine.R")

test_that("Elo parameter resolution and Tangotiger game score calculation behave correctly", {
  params <- get_elo_params()
  expect_true(is.numeric(params$hfa))
  expect_true(params$hfa > 0)
  expect_true(is.numeric(params$pitcher_blend_coef))
  expect_true(params$pitcher_blend_coef > 0)

  # Average start: 6 IP (18 outs), 5 H, 2 R, 2 BB, 5 K, 1 HR
  # GS = 47.4 + 5 + 1.5*18 - 2*2 - 2*5 - 3*2 - 4*1
  #    = 47.4 + 5 + 27 - 4 - 10 - 6 - 4 = 55.4
  gs_avg <- calc_pitcher_game_score(
    k = 5, outs = 18, bb = 2, h = 5, r = 2, hr = 1,
    weights = params$gs_weights, park_factor = 100
  )
  expect_equal(gs_avg, 55.4, tolerance = 1e-4)

  # Dominant start (shutout, 10 K): 9 IP (27 outs), 2 H, 0 R, 0 BB, 10 K, 0 HR
  # GS = 47.4 + 10 + 1.5*27 - 0 - 4 - 0 - 0 = 93.9
  gs_dom <- calc_pitcher_game_score(
    k = 10, outs = 27, bb = 0, h = 2, r = 0, hr = 0,
    weights = params$gs_weights, park_factor = 100
  )
  expect_true(gs_dom > 90)
  expect_true(gs_dom > gs_avg)

  # Hitter park adjustment (e.g. Coors Field PF = 115) rewards pitcher
  gs_coors <- calc_pitcher_game_score(
    k = 5, outs = 18, bb = 2, h = 5, r = 2, hr = 1,
    weights = params$gs_weights, park_factor = 115
  )
  expect_true(gs_coors > gs_avg)
})

test_that("Elo win probability formula behaves symmetrically and monotonically", {
  # Even matchup
  diff_0 <- 0
  prob_even <- 1 / (1 + 10^(-diff_0 / 400))
  expect_equal(prob_even, 0.50, tolerance = 1e-4)

  # 100 point favorite
  diff_100 <- 100
  prob_fav <- 1 / (1 + 10^(-diff_100 / 400))
  prob_dog <- 1 / (1 + 10^(-(-100) / 400))
  expect_equal(prob_fav + prob_dog, 1.0, tolerance = 1e-4)
  expect_true(prob_fav > 0.60 && prob_fav < 0.70)
})

test_that("a suspended game listed on two dates is counted once, at its original start", {
  # Game 2 is suspended on 06-16 and finished on 06-17 (two "Final" rows);
  # game 3 is unplayed and game 4 is spring training.
  sched <- tibble::tribble(
    ~game_pk, ~game_date,   ~game_type, ~away_team_id, ~home_team_id, ~away_score, ~home_score,
    1L,       "2026-06-16", "R",        10L,           20L,           3L,          2L,
    2L,       "2026-06-16", "R",        11L,           21L,           7L,          2L,
    2L,       "2026-06-17", "R",        11L,           21L,           7L,          2L,
    3L,       "2026-06-17", "R",        12L,           22L,           NA,          NA,
    4L,       "2026-06-17", "S",        13L,           23L,           1L,          0L
  )
  sched$game_date <- as.Date(sched$game_date)
  games <- completed_regular_season_games(sched)
  expect_equal(games$game_pk, 1:2)
  expect_true(all(games$game_date == as.Date("2026-06-16")))
})

test_that("pitcher seeds come only from the season before the one simulated", {
  old_root <- MLB_CACHE_ROOT
  MLB_CACHE_ROOT <<- file.path(tempfile("elo_seed_"), "cache")
  on.exit(MLB_CACHE_ROOT <<- old_root, add = TRUE)
  lines <- function(yr, ids, war) data.frame(Season = yr, season = yr, xMLBAMID = ids,
                                             WAR = war, IP = 100, GS = 20)
  # The current-season file holds the target season only: it must be skipped.
  saveRDS(lines(2026L, c("1", "2"), c(9, 9)), cache_path("stats_sync", "fg_pitchers.rds"))
  saveRDS(rbind(lines(2024L, "1", 1), lines(2025L, c("1", "3"), c(2, 4))),
          cache_path("stats_sync", "fg_pitchers_prior_2026.rds"))
  seeds <- seed_pitcher_rgs(season = 2026L, default_rgs = 50)
  expect_equal(seeds, c(`1` = 53, `3` = 56))
  # The current-season file is used when it holds the season before.
  expect_equal(seed_pitcher_rgs(season = 2027L, default_rgs = 50), c(`1` = 63.5, `2` = 63.5))
  # Nothing cached for the season before: every starter begins at the default.
  expect_length(seed_pitcher_rgs(season = 2030L, default_rgs = 50), 0)
})
