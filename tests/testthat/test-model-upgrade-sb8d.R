# ==============================================================================
# tests/testthat/test-model-upgrade-sb8d.R -- SB-8d (MLB-Analytics#228)
#
# Fixture-only look-ahead guards for the SB-8d research code. Each test alters
# information that is not known before a game (its result, later games, the
# season being projected) and checks the pre-game input does not move. Also:
# the fast engine reproduces the production engine. Never reads the cache.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages(library(testthat))
source("config.R")
source("tools/model_upgrade/carryover.R")
co_load_engine()
source("tools/model_upgrade/fast_engine.R")
source("tools/model_upgrade/sb8c_models.R")
source("tools/model_upgrade/sb8d_models.R")

mk_season <- function(season, home_scores, away_scores = 3L, starters = c(11L, 21L, 12L, 22L)) {
  n <- length(home_scores)
  sched <- data.frame(
    game_pk = seq_len(n) + season * 100L, season = season, game_type = "R",
    official_date = sprintf("%d-04-%02d", season, seq_len(n)),
    game_start = sprintf("%d-04-%02dT23:00:00Z", season, seq_len(n)),
    status = "Final", home_team_id = rep(c(1L, 2L, 3L), length.out = n), away_team_id = rep(c(2L, 3L, 1L), length.out = n),
    home_team_name = "H", away_team_name = "A",
    home_score = home_scores, away_score = rep_len(away_scores, n), stringsAsFactors = FALSE)
  pit <- data.frame(game_pk = rep(sched$game_pk, each = 2), side = c("home", "away"),
                    pitcher_id = rep_len(starters, 2 * n), appearance = 1L,
                    k = rep_len(c(5, 8, 2), 2 * n), outs = rep_len(c(18, 21, 4), 2 * n), bb = 1, h = 5,
                    r = rep_len(c(2, 0, 4), 2 * n), hr = rep_len(c(1, 0), 2 * n), bf = 25, hbp = 0)
  bat <- data.frame(game_pk = rep(sched$game_pk, each = 2), side = c("home", "away"),
                    batter_id = rep_len(c(101L, 201L, 102L), 2 * n), pa = 4, h = 1, d2 = 0, d3 = 0, hr = rep_len(c(0, 1), 2 * n),
                    bb = 1, hbp = 0)
  list(season = season, schedule = sched, pitching = pit, batting = bat)
}
scores <- c(5L, 1L, 6L, 2L, 7L, 0L, 4L, 3L, 9L, 2L, 5L, 5L)
test_that("the in-season home-advantage switch is off by default", {
  d <- mk_season(2030L, scores); P <- fe_prepare(d)
  expect_identical(fe_run(P)$games$p, fe_run(P, hfa_n0 = Inf)$games$p)
  expect_true(all(fe_run(P)$games$hfa == fe_default_par()$hfa))
  # Production parity moved to test-elo-ship-231.R (production ships Test A + step 2, #234).
})

test_that("in-season home advantage uses only games already played", {
  d1 <- mk_season(2030L, scores); d2 <- d1
  d2$schedule$home_score[7:12] <- 0L
  r1 <- fe_run(fe_prepare(d1), hfa_n0 = 500); r2 <- fe_run(fe_prepare(d2), hfa_n0 = 500)
  expect_identical(r1$games$p[1:7], r2$games$p[1:7])
  expect_identical(r1$games$hfa[1:7], r2$games$hfa[1:7])
  expect_false(identical(r1$games$hfa[8:12], r2$games$hfa[8:12]))
  expect_equal(r1$games$hfa[1], fe_default_par()$hfa)
  expect_false(r1$games$hfa[2] == r1$games$hfa[1])          # one finished date later it has moved
})

test_that("in-season home advantage never uses a game from the same date", {
  d1 <- mk_season(2030L, scores)
  d1$schedule$official_date[6] <- d1$schedule$official_date[5]
  d1$schedule$game_start[6] <- sub("T23:00:00Z", "T23:30:00Z", d1$schedule$game_start[5])
  d2 <- d1; d2$schedule$home_score[5] <- 0L                   # flip game 5 (same date as game 6)
  r1 <- fe_run(fe_prepare(d1), hfa_n0 = 500); r2 <- fe_run(fe_prepare(d2), hfa_n0 = 500)
  expect_identical(r1$games$hfa[1:6], r2$games$hfa[1:6])
  expect_false(identical(r1$games$hfa[7], r2$games$hfa[7]))
})

test_that("season home advantage for T uses only earlier seasons and skips 2020", {
  h <- c("2015" = 10, "2016" = 20, "2019" = 30, "2020" = 99, "2021" = 40, "2022" = -50)
  expect_equal(hfa_prior(h, 2021, 0), 20)
  expect_equal(hfa_prior(h, 2021, 1), 30)
  expect_equal(hfa_prior(h, 2021, 0.5), 25)
  h2 <- h; h2[c("2021", "2022")] <- c(500, 600)
  expect_identical(hfa_prior(h, 2021, 0.5), hfa_prior(h2, 2021, 0.5))
  expect_equal(hfa_prior(h, 2015, 0.5, default = 14.9), 14.9)
})

test_that("season home-edge estimate recovers a known edge", {
  n <- 4000; y <- rep(c(1, 1, 1, 0, 0), length.out = n)        # 60% home wins, everything else equal
  g <- data.frame(base_h = rep(1500, n), base_a = 1500, rest_h = 0, rest_a = 0, padj_h = 0, padj_a = 0)
  par <- fe_default_par()
  expect_equal(hfa_season_estimate(g, y, par), 400 * log10(0.6 / 0.4) + par$travel * 500^(1 / 3), tolerance = 1e-6)
})

test_that("seed offset depends only on games already played", {
  P <- fe_prepare(mk_season(2030L, scores)); gp <- games_played_before(P)
  expect_equal(gp$nh[1:3], c(0L, 1L, 1L)); expect_equal(gp$na[1:3], c(0L, 0L, 1L))
  P2 <- fe_prepare(mk_season(2030L, rev(scores))); expect_identical(games_played_before(P2)$nh, gp$nh)
  d <- c("1" = 40, "2" = -40, "3" = 0); p0 <- rep(0.5, P$n)
  home <- P$teams[P$h]; away <- P$teams[P$a]
  expect_identical(seed_offset_prob(p0, home, away, gp$nh, gp$na, d, 0, 20), p0)
  p <- seed_offset_prob(p0, home, away, gp$nh, gp$na, d, 1, 20)
  expect_gt(p[1], 0.5)                                         # team 1 (seeded up) at home vs team 2
  expect_lt(abs(seed_offset_prob(0.5, "1", "2", 1e4, 1e4, d, 1, 20) - 0.5), 1e-12)   # fully decayed
})

test_that("calibration step: no change by default, pulled toward no change, earlier seasons only", {
  set.seed(1); n <- 3000
  d <- data.frame(season = rep(c(2018L, 2019L, 2021L), each = n), p = runif(3 * n, 0.3, 0.7))
  d$y <- rbinom(nrow(d), 1, plogis(0.1 + 0.8 * qlogis(d$p))); d$early <- rep(c(TRUE, FALSE), length.out = nrow(d))
  expect_equal(unname(pcal_fit(d$p, d$y, d$early, Inf)), c(0, 1, 0, 1))
  f0 <- pcal_fit(d$p, d$y, d$early, 0); fbig <- pcal_fit(d$p, d$y, d$early, 1e6)
  expect_lt(abs(fbig[["b_late"]] - 1), abs(f0[["b_late"]] - 1))
  expect_equal(pcal_apply(c(a_early = 0, b_early = 1, a_late = 0, b_late = 1), d$p, d$early), d$p, tolerance = 1e-9)
  # the choice for 2021 cannot see 2021 (or later); with one earlier season there is nothing to validate on
  a <- pcal_choose_lambda(d, 2021L, c(0, 100, Inf))
  d2 <- d; d2$y[d2$season == 2021L] <- 1 - d2$y[d2$season == 2021L]
  d2 <- rbind(d2, transform(d[d$season == 2021L, ], season = 2022L))
  expect_identical(a, pcal_choose_lambda(d2, 2021L, c(0, 100, Inf)))
  expect_identical(pcal_choose_lambda(d, 2019L, c(0, 100, Inf))$lambda, Inf)
})
