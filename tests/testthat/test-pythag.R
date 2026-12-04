# Ensure working directory is project root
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
source("mlb_pythag_baseline.R")

test_that("Pythagorean win expectation conforms to bounds and monotonicity", {
  # 1. 0.500 when RS == RA
  p_even <- calc_pythagorean_win_pct(rs = 750, ra = 750, games = 162, method = "pythagenpat")
  expect_equal(p_even, 0.50, tolerance = 1e-4)

  # 2. Strict monotonicity with RS
  p_700 <- calc_pythagorean_win_pct(rs = 700, ra = 700, games = 162, method = "pythagenpat")
  p_800 <- calc_pythagorean_win_pct(rs = 800, ra = 700, games = 162, method = "pythagenpat")
  p_900 <- calc_pythagorean_win_pct(rs = 900, ra = 700, games = 162, method = "pythagenpat")
  expect_true(p_700 < p_800)
  expect_true(p_800 < p_900)

  # 3. Strict monotonicity with RA (inversely)
  p_ra_low  <- calc_pythagorean_win_pct(rs = 750, ra = 650, games = 162, method = "pythagenpat")
  p_ra_high <- calc_pythagorean_win_pct(rs = 750, ra = 850, games = 162, method = "pythagenpat")
  expect_true(p_ra_low > p_ra_high)

  # 4. Comparison across methods
  p_pat  <- calc_pythagorean_win_pct(rs = 800, ra = 650, games = 162, method = "pythagenpat")
  p_port <- calc_pythagorean_win_pct(rs = 800, ra = 650, games = 162, method = "pythagenport")
  p_183  <- calc_pythagorean_win_pct(rs = 800, ra = 650, games = 162, method = "fixed_1.83")
  p_sq   <- calc_pythagorean_win_pct(rs = 800, ra = 650, games = 162, method = "fixed_2")

  expect_true(p_pat > 0.5 && p_pat < 1.0)
  expect_true(p_port > 0.5 && p_port < 1.0)
  expect_true(p_183 > 0.5 && p_183 < 1.0)
  expect_true(p_sq > 0.5 && p_sq < 1.0)
  # Standard 800 RS / 650 RA is ~60% win expectation
  expect_true(abs(p_pat - 0.60) < 0.05)
})

test_that("pythagenport is robust to zero-run and low-run-environment edge cases (issue #126)", {
  # 1. 0-0 / 0-game edge case must not be NaN -- falls back to 0.500
  p_zero <- calc_pythagorean_win_pct(rs = 0, ra = 0, games = 0, method = "pythagenport")
  expect_false(is.nan(p_zero))
  expect_equal(p_zero, 0.500, tolerance = 1e-9)

  # 2. Low-run environment (< ~0.5 combined runs/game) must not invert:
  # the team with more runs scored and fewer runs allowed must project
  # at or above .500, not under it.
  p_low <- calc_pythagorean_win_pct(rs = 3, ra = 1, games = 162, method = "pythagenport")
  expect_false(is.nan(p_low))
  expect_true(p_low >= 0.500)
})

test_that("pythagenpat_win_pct varies the exponent with the run environment", {
  # Same 10% run edge: a higher-scoring environment gives a bigger exponent,
  # so a larger win% than a low-scoring one.
  low  <- pythagenpat_win_pct(rs = 550, ra = 500, games = 162, z = 0.3)
  high <- pythagenpat_win_pct(rs = 880, ra = 800, games = 162, z = 0.3)
  expect_gt(high, low)
  # Hand check: exponent = (1050 / 162)^0.3, win% = 550^x / (550^x + 500^x).
  x <- (1050 / 162)^0.3
  expect_equal(low, 550^x / (550^x + 500^x))
  expect_equal(pythagenpat_win_pct(700, 700, 162, z = 0.3), 0.5)
  # The pythagenpat method uses the config power, so a different z differs.
  expect_false(isTRUE(all.equal(low, calc_pythagorean_win_pct(550, 500, 162, method = "pythagenpat"))))
  expect_error(pythagenpat_win_pct(700, 600, 162, z = NULL), "fitted power")
})

test_that("fit_pythagenpat_power recovers the power that generated the wins", {
  teams <- data.frame(RS = seq(600, 890, by = 10), RA = rev(seq(600, 890, by = 10)), G = 162)
  teams$W <- pythagenpat_win_pct(teams$RS, teams$RA, teams$G, z = 0.31) * teams$G
  fit <- fit_pythagenpat_power(teams, grid = seq(0.10, 0.50, by = 0.01))
  expect_equal(fit$power, 0.31)
  expect_equal(fit$rmse_wins, 0, tolerance = 1e-9)
  expect_identical(fit$teams, 30L)
  expect_error(fit_pythagenpat_power(teams[, c("RS", "RA")], grid = 0.3), "RS, RA, G and W")
})

test_that("each Pythagorean method computes what its name says", {
  rs <- 800; ra <- 650; g <- 162
  by_exp <- function(x) rs^x / (rs^x + ra^x)
  expect_equal(calc_pythagorean_win_pct(rs, ra, g, method = "fixed_1.83"), by_exp(1.83))
  expect_equal(calc_pythagorean_win_pct(rs, ra, g, method = "fixed_2"), by_exp(2))
  expect_equal(calc_pythagorean_win_pct(rs, ra, g, method = "fixed_config"), by_exp(MLB_PYTHAG_EXPONENT))
  # Pythagenpat uses the fitted power from config.R, not a typed 0.287.
  expect_equal(calc_pythagorean_win_pct(rs, ra, g, method = "pythagenpat"),
               by_exp(((rs + ra) / g)^MLB_PYTHAGENPAT_POWER))
  expect_equal(calc_pythagorean_win_pct(rs, ra, g, method = "pythagenpat"),
               pythagenpat_win_pct(rs, ra, g))
  # The default keeps the fitted fixed exponent.
  expect_equal(calc_pythagorean_win_pct(rs, ra, g), by_exp(MLB_PYTHAG_EXPONENT))
  expect_error(calc_pythagorean_win_pct(rs, ra, g, method = "nope"), "Unknown Pythagorean method")
})
