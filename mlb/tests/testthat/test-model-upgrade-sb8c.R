# ==============================================================================
# tests/testthat/test-model-upgrade-sb8c.R -- SB-8c (MLB-Analytics#226)
#
# Fixture-only look-ahead guards for the SB-8c research code. Each test alters
# information that is not known before a game (its result, later games, the
# season being projected) and checks the pre-game input does not move. Also:
# the fast engine reproduces the production engine. Never reads the cache.
# Production now ships Test A + SB-8c step 2 (kailot-harris/MLB-Analytics#234), so it no
# longer equals this engine's pre-ship defaults. tests/testthat/test-elo-ship-231.R checks
# production against the research engine with the shipped settings instead.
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

test_that("fast engine reproduces the production engine (with and without start ratings)", {
  skip("superseded by test-elo-ship-231.R once production shipped Test A + step 2 (#234)")
  d <- mk_season(2030L, scores)
  expect_lt(fe_check_against_production(d), 1e-4)
  expect_lt(fe_check_against_production(d, c("1" = 1530, "2" = 1480, "3" = 1490)), 1e-4)
})

test_that("engine: a game's probability ignores its own and later results", {
  d1 <- mk_season(2030L, scores); d2 <- d1
  d2$schedule$home_score[7:12] <- 0L; d2$pitching$r[13:24] <- 9
  p1 <- fe_run(fe_prepare(d1), init_prgs = c("11" = 60))$games$p
  p2 <- fe_run(fe_prepare(d2), init_prgs = c("11" = 60))$games$p
  expect_identical(p1[1:7], p2[1:7])
  expect_false(identical(p1[8:12], p2[8:12]))
})

test_that("pitcher prior for season S uses only seasons before S", {
  prep <- list("2028" = fe_prepare(mk_season(2028L, scores)), "2029" = fe_prepare(mk_season(2029L, rev(scores))),
               "2030" = fe_prepare(mk_season(2030L, scores)))
  a <- pm_pitcher_prior(prep, 2030, R = 5)
  prep2 <- prep; prep2[["2030"]] <- fe_prepare(mk_season(2030L, scores, starters = c(99L, 98L, 97L, 96L)))
  prep2[["2030"]]$h_gs[] <- 100
  expect_identical(a, pm_pitcher_prior(prep2, 2030, R = 5))
  expect_identical(pm_pitcher_prior(prep, 2028, R = 5), numeric())
  expect_true(all(a > min(prep[["2029"]]$h_gs) - 1e-9 & a < max(prep[["2029"]]$h_gs) + 1e-9))
})

test_that("runs model: expected runs for a game ignore its own and later scores", {
  d1 <- mk_season(2030L, scores); d2 <- d1
  d2$schedule$home_score[5:12] <- 15L
  r1 <- rm_run(fe_prepare(d1), 0.002, 0.5); r2 <- rm_run(fe_prepare(d2), 0.002, 0.5)
  expect_identical(r1$games$lam_h[1:5], r2$games$lam_h[1:5])
  expect_false(identical(r1$games$lam_h[6], r2$games$lam_h[6]))
  expect_equal(rm_prob(4.5, 4.5), 0.5)
  expect_gt(rm_prob(6, 3), 0.7)
})

test_that("Marcel projection for season S never asks for season S or later", {
  seasons <- list("2027" = mk_season(2027L, scores), "2028" = mk_season(2028L, scores), "2029" = mk_season(2029L, rev(scores)))
  asked <- integer()
  lines <- function(s) { asked <<- c(asked, s); if (s >= 2030) stop("look-ahead: asked for ", s); seasons[[as.character(s)]] }
  birth <- setNames(as.Date(c("1995-01-01", "1985-01-01", "1990-01-01", "1992-06-01")), c("101", "201", "11", "21"))
  pj <- mc_project(2030, lines, birth)
  expect_true(all(asked < 2030))
  expect_setequal(pj$batters$id, c("101", "201", "102"))
  # young players are adjusted up, older down, relative to their unadjusted rate
  expect_true(all(is.finite(pj$batters$rel)))
  ro <- data.frame(team_id = c(1L, 1L, 1L), player_id = c(101L, 11L, 555L), position = c("CF", "P", "SS"))
  tp <- mc_team_projection(pj, ro)
  expect_equal(nrow(tp), 1L)
  expect_equal(tp$share_known, 2 / 3)
})

test_that("walk-forward folds only train on earlier seasons and skip 2020", {
  for (T in c(2018L, 2019L, 2021:2026)) {
    tr <- sb8c_train_seasons(T)
    expect_true(all(tr < T)); expect_false(2020L %in% tr); expect_true(all(tr >= 2015L))
  }
  expect_identical(sb8c_train_seasons(2021L), c(2015:2019))
})

test_that("cached opening-day rosters are dated inside their own season (fetch uses each team's first game date)", {
  f <- list.files(file.path("cache", "model_upgrade", "rosters"), full.names = TRUE)
  skip_if(length(f) == 0, "no roster cache (fixture-only run)")
  for (x in f) {
    ro <- readRDS(x)
    expect_true(all(as.integer(substr(ro$date, 1, 4)) == ro$season))
  }
})
