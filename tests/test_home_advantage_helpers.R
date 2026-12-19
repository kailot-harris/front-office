# ==============================================================================
# tests/test_home_advantage_helpers.R
# Unit tests for tools/home_advantage_helpers.R (home advantage study, NFL_analytics#439).
# Run: Rscript -e "testthat::test_file('tests/test_home_advantage_helpers.R')"
# ==============================================================================
suppressPackageStartupMessages(library(testthat))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
source(file.path(root_dir, "tools", "home_advantage_helpers.R"))

toy_sched <- function() {
  data.frame(
    game_id = c("g1", "g2", "g3", "g4"), season = c(2010, 2010, 2010, 2011),
    game_type = c("REG", "REG", "SB", "REG"), week = c(1, 2, 21, 1),
    gameday = c("2010-09-10", "2010-09-17", "2011-02-06", "2011-09-09"),
    home_team = c("A", "B", "A", "A"), away_team = c("B", "A", "B", "B"),
    home_score = c(20, 10, 17, NA), away_score = c(10, 10, 14, NA),
    location = c("Home", "Home", "Neutral", "Home"), stringsAsFactors = FALSE)
}

test_that("ha_prepare_games keeps completed games, flags neutral and ties", {
  g <- ha_prepare_games(toy_sched(), 2010, 2011)
  expect_equal(nrow(g), 3)
  expect_equal(g$neutral, c(FALSE, FALSE, TRUE))
  expect_equal(g$y, c(1, 0.5, 1))
  expect_equal(g$tie, c(FALSE, TRUE, FALSE))
})

test_that("ha_prepare_games refuses bad input", {
  s <- toy_sched(); s$game_id[2] <- "g1"
  expect_error(ha_prepare_games(s, 2010, 2011), "duplicated")
  s <- toy_sched(); s$away_score[1] <- NA
  expect_error(ha_prepare_games(s, 2010, 2011), "one score missing")
  s <- toy_sched(); s$location[1] <- "Away"
  expect_error(ha_prepare_games(s, 2010, 2011), "unexpected location")
})

test_that("season_prev uses earlier seasons only", {
  season <- c(1, 1, 2, 2, 3); resid <- c(2, 4, 10, 10, 99); upd <- rep(TRUE, 5)
  t1 <- ha_season_prev_terms(season, resid, upd, 1:3, W = 1)
  expect_equal(t1, c(NA, 3, 10))
  t2 <- ha_season_prev_terms(season, resid, upd, 1:3, W = 2)
  expect_equal(t2[3], mean(c(2, 4, 10, 10)))
  resid2 <- resid; resid2[season >= 2] <- -50
  expect_equal(ha_season_prev_terms(season, resid2, upd, 1:2, 1), t1[1:2])
})

test_that("dynamic term: same-date games share a term, and later results never move it", {
  day <- as.Date("2020-01-01") + c(0, 0, 1, 2, 2, 3)
  resid <- c(4, 0, 2, 6, -2, 1); upd <- c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE)
  h <- ha_dynamic_terms(day, resid, upd, lambda = 0.5, h0 = 2)
  expect_equal(h[1], 2); expect_equal(h[2], 2)
  h_after1 <- 2 + 0.5 * (4 - 2); h_after1 <- h_after1 + 0.5 * (0 - h_after1)
  expect_equal(h[3], h_after1)           # game 3 is not an update game
  expect_equal(h[4], h_after1); expect_equal(h[5], h_after1)
  resid2 <- resid; resid2[day >= as.Date("2020-01-03")] <- 1000
  h2 <- ha_dynamic_terms(day, resid2, upd, 0.5, 2)
  expect_equal(h2[day < as.Date("2020-01-03")], h[day < as.Date("2020-01-03")])
  expect_equal(h2[4:5], h[4:5])          # same-date results do not reach same-date forecasts
  expect_error(ha_dynamic_terms(rev(day), resid, upd, 0.5, 2), "date order")
})

test_that("walk-forward choice for a season never reads that season or later", {
  set.seed(439)
  season <- rep(2003:2010, each = 20)
  loss <- matrix(runif(length(season) * 3), ncol = 3)
  ch <- ha_choose_walkforward(loss, season, 2005:2010, 2003)
  for (s in 2005:2010) {
    loss2 <- loss
    loss2[season >= s, ] <- matrix(runif(sum(season >= s) * 3) * 10, ncol = 3)
    loss2[season >= s, 1] <- -100      # makes column 1 best if these rows were read
    ch2 <- ha_choose_walkforward(loss2, season, s, 2003)
    expect_equal(ch2, ch[s - 2004])
  }
  expected_2007 <- which.min(colMeans(loss[season %in% 2003:2006, ]))
  expect_equal(ch[3], expected_2007)
})

test_that("block bootstrap keeps blocks together and reports their number", {
  x <- c(1, 1, 1, 5); block <- c("a", "a", "a", "b")
  iv <- ha_block_boot(x, block, B = 200, seed = 439)
  expect_equal(unname(iv["n_blocks"]), 2)
  expect_true(all(round(iv[c("lo", "hi")], 8) %in% round(c(1, 2, 4, 5), 8)))
  expect_error(ha_block_boot(1:3, 1:2, 10, 1), "differ in length")
})

test_that("split-half r: identical halves give 1; units without enough games drop out", {
  mk <- function(unit, home_vals, road_vals) data.frame(
    unit = unit, is_home = c(rep(TRUE, length(home_vals)), rep(FALSE, length(road_vals))),
    ord = c(seq_along(home_vals), seq_along(road_vals)), value = c(home_vals, road_vals))
  tg <- rbind(mk("u1", c(3, 3), c(1, 1)), mk("u2", c(5, 5), c(0, 0)),
              mk("u3", c(1, 1), c(2, 2)), mk("u4", c(9), c(0, 0)))
  r <- ha_split_half(tg, 1)
  expect_equal(r$n_units, 3)
  expect_equal(r$r, 1)
  expect_equal(ha_spearman_brown(0.5), 2 / 3)
})

test_that("trend models: a clean step is found and beats a constant", {
  season <- 2001:2012; m <- ifelse(season < 2007, 3, 1); w <- rep(250, 12)
  tm <- ha_trend_models(season, m, w)
  expect_equal(tm$step_season, 2007)
  expect_lt(tm$loso_mse[["step"]], tm$loso_mse[["constant"]])
  expect_lt(tm$slope_per_season, 0)
})

test_that("forecast and scores", {
  expect_equal(ha_prob(0, 0, 12.6), 0.5)
  expect_equal(ha_brier(0.7, 1), 0.09)
  expect_equal(ha_logloss(0.5, 1), log(2))
  expect_true(is.finite(ha_logloss(1, 0)))
})
