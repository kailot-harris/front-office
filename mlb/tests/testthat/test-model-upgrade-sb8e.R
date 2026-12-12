# ==============================================================================
# tests/testthat/test-model-upgrade-sb8e.R -- SB-8e (MLB-Analytics#229)
#
# Fixture-only look-ahead guards for the SB-8e research code: the decaying K
# uses only the games a team has already played; park deviations for season T
# use only earlier seasons (plus games on earlier dates, for 2d); a park break
# applies only from the season it took effect. Also: every new engine option is
# off by default, so the fast engine still reproduces production. Never reads
# the cache.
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
source("tools/model_upgrade/sb8e_models.R")

mk_season <- function(season, home_scores, away_scores = 3L, starters = c(11L, 21L, 12L, 22L), same_day = FALSE) {
  n <- length(home_scores)
  day <- if (same_day) rep(seq_len(ceiling(n / 2)), each = 2)[seq_len(n)] else seq_len(n)
  sched <- data.frame(
    game_pk = seq_len(n) + season * 100L, season = season, game_type = "R",
    official_date = sprintf("%d-04-%02d", season, day),
    game_start = sprintf("%d-04-%02dT%02d:00:00Z", season, day, 17L + seq_len(n) %% 2L),
    status = "Final", home_team_id = rep(c(1L, 2L, 3L), length.out = n), away_team_id = rep(c(2L, 3L, 1L), length.out = n),
    home_team_name = "H", away_team_name = "A",
    home_score = home_scores, away_score = rep_len(away_scores, n), stringsAsFactors = FALSE)
  pit <- data.frame(game_pk = rep(sched$game_pk, each = 2), side = c("home", "away"),
                    pitcher_id = rep_len(starters, 2 * n), appearance = 1L,
                    k = rep_len(c(5, 8, 2), 2 * n), outs = rep_len(c(18, 21, 4), 2 * n), bb = 1, h = 5,
                    r = rep_len(c(2, 0, 4), 2 * n), hr = rep_len(c(1, 0), 2 * n), bf = 25, hbp = 0)
  list(season = season, schedule = sched, pitching = pit, batting = NULL)
}
scores <- c(5L, 1L, 6L, 2L, 7L, 0L, 4L, 3L, 9L, 2L, 5L, 5L)

test_that("every SB-8e engine option is off by default", {
  d <- mk_season(2030L, scores); P <- fe_prepare(d)
  r0 <- fe_run(P)
  r1 <- fe_run(P, k_a = 0, k_tau = 7, k_scale = c("1" = 3), hfa_off = numeric(P$n), park = rep(1L, P$n), park_n0 = Inf)
  expect_identical(r0$games$p, r1$games$p)
  expect_identical(r0$final, r1$final)
  # Production parity moved to test-elo-ship-231.R (production ships Test A + step 2, #234).
})

test_that("the decaying K uses only the team's games before this game", {
  d1 <- mk_season(2030L, scores); d2 <- d1
  d2$schedule$home_score[7:12] <- 0L
  r1 <- fe_run(fe_prepare(d1), k_a = 2, k_tau = 5); r2 <- fe_run(fe_prepare(d2), k_a = 2, k_tau = 5)
  expect_identical(r1$games$p[1:7], r2$games$p[1:7])
  # the first game: both teams have played 0 games, so each moves by K (1 + a)
  P <- fe_prepare(d1); par <- fe_default_par()
  g <- fe_run(P, k_a = 2, k_tau = 5)
  mov <- log(P$margin[1] + 1) * (2.2 / (abs(qlogis(g$games$p[1]) * 400 / log(10)) * 0.001 + 2.2))
  r_after <- fe_run(lapply(P, function(x) if (length(x) == P$n) x[1] else x) |> (\(q) { q$n <- 1L; q })(), k_a = 2, k_tau = 5)
  move <- unname(r_after$final[P$teams[P$h[1]]]) - 1500
  expect_equal(move, par$k * 3 * mov * (P$home_won[1] - g$games$p[1]), tolerance = 1e-9)
})

test_that("park deviations for season T use only earlier seasons", {
  st <- data.frame(key = rep(c("AAA01", "BBB01"), each = 4), season = rep(2016:2019, 2),
                   R = c(5, 3, 4, 6, -2, -1, -3, 0), W = 20, n = 81)
  d1 <- pk_deviation(st, 2018, 324)
  st2 <- st; st2$R[st2$season >= 2018] <- 99
  d2 <- pk_deviation(st2, 2018, 324)
  expect_identical(d1$dev, d2$dev)
  expect_false(identical(pk_deviation(st2, 2019, 324)$dev, d1$dev))
  expect_true(all(pk_weights(st, 2018)[st$season >= 2018] == 0))
  expect_true(all(pk_weights(st, 2021)[st$season == 2020] == 0 | !any(st$season == 2020)))
})

test_that("a park break applies only from the season it took effect", {
  st <- data.frame(key = "AAA01", season = 2014:2019, R = 4, W = 20, n = 81)
  ch <- data.frame(site = "AAA01", season = 2018L, change = "x", source = "y")
  for (T in 2015:2018) {
    w_no <- pk_weights(st, T, 4, 1, NULL); w_br <- pk_weights(st, T, 4, 0, ch)
    if (T < 2018) expect_identical(w_no, w_br) else expect_true(all(w_br[st$season < 2018] == 0))
  }
  expect_identical(pk_deviation(st, 2017, 324, 4, 0, ch)$dev, pk_deviation(st, 2017, 324, 4, 1, NULL)$dev)
})

test_that("neutral or new parks without enough history keep the league value", {
  st <- data.frame(key = c("AAA01", "AAA01", "TOK01"), season = c(2017, 2018, 2018), R = c(8, 8, 2), W = c(20, 20, 0.5), n = c(81, 81, 2))
  d <- pk_deviation(st, 2019, 324, min_games = 81)
  expect_equal(unname(d$dev["TOK01"]), 0)
  expect_gt(unname(d$dev["AAA01"]), 0)
})

test_that("the in-season park update (2d) uses only games from earlier dates", {
  d1 <- mk_season(2030L, scores, same_day = TRUE); d2 <- d1
  d2$schedule$home_score[3] <- 0L                    # game 3 shares a date with game 4
  P1 <- fe_prepare(d1); P2 <- fe_prepare(d2); pk <- rep(1L, P1$n)
  r1 <- fe_run(P1, park = pk, park_n0 = 200); r2 <- fe_run(P2, park = pk, park_n0 = 200)
  expect_identical(r1$games$hfa_off[1:4], r2$games$hfa_off[1:4])
  expect_false(identical(r1$games$hfa_off[5:6], r2$games$hfa_off[5:6]))
  expect_equal(r1$games$hfa_off[1], 0)
  # a per-game offset moves only that game's probability before its result
  off <- numeric(P1$n); off[6] <- 25
  r3 <- fe_run(P1, hfa_off = off)
  expect_identical(r3$games$p[1:5], fe_run(P1)$games$p[1:5])
  expect_gt(r3$games$p[6], fe_run(P1)$games$p[6])
})

test_that("API venues map to Retrosheet sites by date and teams; unseen venues get their own key", {
  sched <- function(y) data.frame(official_date = c("2024-04-01", "2024-04-02"), home_team_id = c(1L, 2L),
                                  away_team_id = c(2L, 1L), venue_id = c(10L, 20L))
  sites <- function(y) data.frame(date = c("2024-04-01", "2024-04-02"), home = c(1L, 2L), away = c(2L, 1L),
                                  site = c("AAA01", "BBB01"))
  vm <- pk_venue_map(2024, sched, sites)
  expect_identical(vm$site, c("AAA01", "BBB01"))
  expect_identical(pk_api_key(c(20L, 99L), vm), c("BBB01", "API_99"))
})

test_that("the regression-scaled K multiplier is mean 1 and uses only last season", {
  s <- pk_regress_scale(c(a = 1540, b = 1500, c = 1460), 0.5)
  expect_equal(mean(s), 1)
  expect_equal(unname(s["b"]), 0)
  expect_null(pk_regress_scale(NULL, 0.5))
})

test_that("every park-change entry has a public source", {
  ch <- pk_changes()
  expect_true(all(grepl("^https://", ch$source)))
  expect_false(anyDuplicated(paste(ch$site, ch$season)) > 0)
})
