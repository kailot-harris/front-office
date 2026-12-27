# Look-ahead, scoring and holdout-gate tests for the rest and schedule study (NFL_analytics#484).
# Synthetic data only; never loads a cache file. Run: Rscript tests/test_nfl_rest_schedule_lookahead.R
suppressPackageStartupMessages({ library(testthat); library(jsonlite); library(dplyr) })
if (!file.exists("config.R")) setwd("..")
source("config.R")
source("tools/elo_model.R")
source("R/nfl_rest_schedule.R")

rules <- read_json("docs/research/nfl_rest_schedule_rules.json")
rules$train_start <- 2004; rules$test_seasons <- as.list(2008:2010); rules$holdout <- 2011
stadiums <- nrs_stadiums()
OUTCOMES <- c("home_score", "away_score", "home_margin", "home_win")

make_games <- function(seasons = 2003:2011, seed = 1) {
  set.seed(seed)
  clubs <- c("BUF", "MIA", "SEA", "DEN", "OAK", "SD", "NYG", "DAL", "GB", "TB", "LA", "KC")
  one <- function(s) do.call(rbind, lapply(1:17, function(w) {
    playing <- sample(clubs, if (w %in% 5:9) 8 else 12)
    n <- length(playing) / 2
    day <- as.Date(paste0(s, "-09-08")) + 7 * (w - 1) + sample(c(-3, 0, 0, 0, 1), n, TRUE)
    data.frame(season = s, week = w, game_type = if (w == 17) "WC" else "REG", gameday = day, home_team = playing[1:n], away_team = playing[n + 1:n])
  }))
  g <- do.call(rbind, lapply(seasons, one))
  g$weekday <- c("Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday")[as.POSIXlt(g$gameday)$wday + 1]
  g$location <- ifelse(runif(nrow(g)) < 0.05, "Neutral", "Home")
  g$game_id <- sprintf("%d_%02d_%s_%s", g$season, g$week, g$away_team, g$home_team)
  g$home_score <- sample(10:40, nrow(g), TRUE); g$away_score <- sample(10:40, nrow(g), TRUE)
  g[order(g$gameday, g$game_id), ]
}
flip <- function(g, i) { h <- g$home_score[i]; g$home_score[i] <- g$away_score[i] + 7L; g$away_score[i] <- h; g }
# The path the study script takes, with Elo alone standing in for production.
prepare <- function(g) {
  d <- nrs_features(g, stadiums)
  d$home_margin <- g$home_score - g$away_score; d$home_win <- as.integer(d$home_margin > 0)
  d$prod_margin <- nrs_elo_margin(g, 28); d$prod_p <- pnorm(d$prod_margin / rules$sigma)
  d$old_term <- d$rest_diff / 10
  d[d$season >= 2004, ]
}
g <- make_games(); d <- prepare(g)
walk <- nrs_walk_forward(d, rules)
p_cols <- grep("^p_", names(walk$games), value = TRUE)

test_that("the walk-forward returns every candidate, finite, for every test season", {
  expect_setequal(p_cols, paste0("p_", c(rules$primary$candidate, unlist(rules$secondary))))
  expect_false(anyNA(walk$games[p_cols]))
  expect_setequal(walk$games$season, 2008:2010)
})

test_that("changing results of a later season leaves every earlier weight and forecast alone", {
  for (s in 2008:2011) {
    w2 <- nrs_walk_forward(prepare(flip(g, g$season == s)), rules)
    same <- walk$games$season < s
    keep <- names(walk$fits)[as.integer(names(walk$fits)) <= s]   # weights used for s itself must hold too
    expect_identical(walk$fits[keep], w2$fits[keep])
    expect_identical(walk$games[same, p_cols], w2$games[same, p_cols])
    if (s < 2010) expect_false(identical(walk$fits[["2010"]], w2$fits[["2010"]]))   # the change is strong enough to see
  }
})

test_that("within a season, results after a date leave forecasts up to that date alone", {
  cut <- as.Date("2010-10-20")
  w2 <- nrs_walk_forward(prepare(flip(g, g$gameday >= cut)), rules)
  before <- walk$games$gameday < cut
  expect_gt(sum(before & walk$games$season == 2010), 10)
  expect_identical(walk$games[before, p_cols], w2$games[before, p_cols])
  expect_false(identical(walk$games[!before, p_cols], w2$games[!before, p_cols]))
})

test_that("inputs use earlier dates only and no score", {
  f1 <- nrs_features(g, stadiums)
  cut <- as.Date("2009-11-01")
  later <- g; i <- later$gameday > cut & later$season == 2009; later$gameday[i] <- later$gameday[i] + 2
  f2 <- nrs_features(later, stadiums)
  expect_identical(f1[g$gameday <= cut, ], f2[g$gameday <= cut, ])
  expect_false(identical(f1$rest_diff, f2$rest_diff))
  expect_identical(f1, nrs_features(g[setdiff(names(g), OUTCOMES)], stadiums))
})

test_that("the gate refuses the test season, later seasons and postseason rows", {
  expect_error(nrs_gate(d, 2010), "test season")
  expect_error(nrs_training(d, 2004, 2010), "postseason")
  expect_true(all(nrs_training(d[d$game_type == "REG", ], 2004, 2010)$season < 2010))
})

test_that("leaky versions are caught by the same comparisons", {
  leaky <- function(x) nrs_fit(nrs_candidates(rules)$rest, x[x$game_type == "REG" & x$season <= 2010, ])$weights
  expect_false(identical(leaky(d), leaky(prepare(flip(g, g$season == 2010)))))
  mean_all <- function(x) ave(x$home_margin, x$home_club, x$season)   # full-season mean as an input
  cut <- as.Date("2010-10-20"); d2 <- prepare(flip(g, g$gameday >= cut))
  before <- d$season == 2010 & d$gameday < cut
  expect_false(identical(mean_all(d)[before], mean_all(d2)[before]))
})

test_that("K refitted on earlier seasons ignores later results", {
  a <- nrs_fit_k(g, rules$sigma, 2008)
  expect_identical(a, nrs_fit_k(flip(g, g$season >= 2008), rules$sigma, 2008))
  expect_false(identical(a, nrs_fit_k(flip(g, g$season == 2006), rules$sigma, 2008)))
})

test_that("the quick Elo equals run_elo_walkforward()", {
  fat <- data.frame(game_id = g$game_id, team = g$home_team, fatigue_drag_pts = 0)
  # Without the location column: the study was registered before production dropped the home term at
  # neutral sites (NFL_analytics#498), and keeps the rule it was scored on.
  slow <- run_elo_walkforward(g[g$season <= 2005, names(g) != "location"], fat, 28)
  expect_equal(nrs_elo_margin(g[g$season <= 2005, ], 28), slow$elo_margin_pts, tolerance = 1e-12)
  expect_gt(max(abs(nrs_elo_margin(g[g$season <= 2005, ], 20) - slow$elo_margin_pts)), 0.01)
})

test_that("frozen weights survive the file and reproduce the direct fit", {
  fz <- nrs_freeze(d, rules)
  tmp <- tempfile(); write_json(fz, tmp, auto_unbox = TRUE, digits = NA)
  h <- nrs_score_frozen(d[d$season == 2011, ], read_json(tmp), rules)
  direct <- nrs_walk_forward(d, rules, 2011)$games
  expect_equal(unlist(h[p_cols]), unlist(direct[p_cols]), tolerance = 1e-10, ignore_attr = TRUE)
  after <- prepare(flip(g, g$season == 2011))
  expect_identical(fz, nrs_freeze(after, rules))
  bad <- read_json(tmp); bad$rest <- NULL
  expect_error(nrs_score_frozen(d, bad, rules), "lacks rest")
})

test_that("the features are right on a schedule worked out by hand", {
  s <- data.frame(
    game_id = paste0("g", 1:5), season = 2010, week = c(1, 1, 2, 3, 4), game_type = "REG",
    gameday = as.Date(c("2010-09-12", "2010-09-12", "2010-09-16", "2010-09-30", "2010-10-04")),
    weekday = c("Sunday", "Sunday", "Thursday", "Thursday", "Monday"),
    home_team = c("BUF", "SEA", "BUF", "SEA", "SEA"), away_team = c("MIA", "DEN", "SEA", "MIA", "BUF"),
    location = c("Home", "Home", "Home", "Neutral", "Home")
  )
  f <- nrs_features(s, stadiums)
  expect_equal(f$opener, c(1, 1, 0, 0, 0))
  expect_equal(f$rest_diff, c(0, 0, 0, 0, -10))          # 4 v 4; 14 v 18 capped at 14; 4 v 18 capped at 14
  expect_equal(f$both_short, c(0, 0, 1, 0, 0))
  expect_equal(f$short_diff, c(0, 0, 0, 0, 1))
  expect_equal(f$bye_diff, c(0, 0, 0, 0, -1))
  expect_equal(f$east_home_diff, c(0, 0, -3, 0, 0))
  expect_equal(f$west_home_diff, c(0, -1, 0, 0, -3))
  expect_equal(f$miles_home_diff[4], 0)                  # neutral site
  expect_equal(f$home_prev_site[5], "SEA")               # back from a neutral site: own stadium
  expect_equal(f$away_prev_site[5], "BUF")
  expect_error(nrs_features(rbind(s, s[1, ]), stadiums), "duplicate")
  s$gameday[2] <- NA
  expect_error(nrs_features(s, stadiums), "without a date")
})

test_that("known weights are recovered, and ridge matches least squares at a tiny penalty", {
  set.seed(3); x <- matrix(rnorm(900), 300, dimnames = list(NULL, c("a", "b", "c")))
  y <- 1.5 + x %*% c(2, 0, -1) + rnorm(300, sd = 0.01)
  expect_equal(nrs_ls(x, y[, 1])$weights, c(a = 2, b = 0, c = -1), tolerance = 0.01)
  expect_equal(nrs_ridge_at(x, y[, 1], 1e-10)$weights, nrs_ls(x, y[, 1])$weights, tolerance = 1e-6)
  expect_equal(unname(nrs_ridge_at(x, y[, 1], Inf)$weights), c(0, 0, 0))
  expect_lt(nrs_ridge(x, y[, 1], rep(1:5, 60))$lambda, 0.01)
  expect_identical(nrs_ridge(x, rep(1, 300), rep(1:5, 60))$lambda, Inf)
})

test_that("constants match the code they are copied from", {
  expect_identical(NRS_FRANCHISE, LIVE_WP_FRANCHISE_MAP)
  expect_equal(NRS_REST_CAP, REST_DAYS_CAP)
  txt <- readLines("fatigue_engine.R")
  expect_true(any(txt == paste(".SHORT_WEEK_MAX_REST_DAYS <-", NRS_SHORT_MAX)))
  expect_true(any(txt == paste(".OFF_BYE_MIN_REST_DAYS <-", NRS_BYE_MIN)))
})

test_that("verdict phrases follow the skill's table", {
  iv <- function(lo, hi) list(list(low = lo, high = hi))
  v <- function(...) nrs_verdict(c(...), 0.0002)
  expect_identical(v(iv(-0.001, -0.0003), iv(-0.002, -0.00021)), "better")
  expect_identical(v(iv(-0.001, -0.0003), iv(-0.002, -0.0001)), "better, by less than the difference that matters")
  expect_identical(v(iv(0.0003, 0.001)), "worse")
  expect_identical(v(iv(0.0001, 0.001)), "worse, by less than the difference that matters")
  expect_identical(v(iv(-0.001, 0.001)), "cannot be told apart")
  expect_identical(v(iv(-0.001, -0.000004)), "cannot be told apart")      # rounds to zero
  expect_identical(v(iv(-0.001, 0.001), iv(-0.002, -0.0003)), "cannot be told apart (checks disagree)")
  expect_error(nrs_verdict(list(), 0.0002), "every interval")
})

test_that("the comparison covers every block and check and finds a planted gain", {
  x <- walk$games[walk$games$home_margin != 0, ]
  cmp <- nrs_compare(x, x, "p_rest", rules, 200)
  expect_setequal(names(cmp$brier), c("all", "without_2020", "without_2022", "without_neutral", "with_relocated_clubs", paste0("leave_out_", 2008:2010)))
  expect_setequal(names(cmp$brier$all), unlist(rules$blocks))
  expect_equal(cmp$brier$all$season$blocks, 3)
  x$p_good <- pnorm((x$prod_margin + 0.5 * (x$home_margin - x$prod_margin)) / rules$sigma)
  good <- nrs_compare(x, x, "p_good", rules, 200)
  expect_identical(good$verdict, "better")
  expect_identical(nrs_decision(good, nrs_slope(x$prod_p, x$home_win), modifyList(rules, list(adopt_calibration_slope_tolerance = 100))), "adopt")
  expect_identical(nrs_decision(good, 1, modifyList(rules, list(adopt_calibration_slope_tolerance = 0))), "early read")
  x$p_same <- x$prod_p
  same <- nrs_compare(x, x, "p_same", rules, 200)
  expect_identical(same$verdict, "cannot be told apart")
  expect_identical(nrs_decision(same, 1, rules), "do not adopt")
  x$home_margin[1] <- 0
  expect_error(nrs_compare(x, x, "p_rest", rules, 200), "tie")
})

test_that("the holdout stage refuses a rerun, uncommitted files and a dirty tree", {
  old <- getwd(); on.exit(setwd(old))
  repo <- function() {
    p <- tempfile("nrs484_"); dir.create(p); setwd(p)
    git <- function(...) system2("git", c(...), stdout = FALSE, stderr = FALSE)
    git("init", "-q"); git("config", "user.email", "test@example.invalid"); git("config", "user.name", "test"); git("config", "core.autocrlf", "false")
    writeLines("{}", "x_frozen.json"); writeLines("{}", "x_fit_results.json")
    git
  }
  run <- function(load = function() 1, score = function(h) h + 1) nrs_holdout_stage("x", ".", load, score)
  git <- repo(); expect_error(run(), "not committed")
  git("add", "-A"); git("commit", "-q", "-m", "fit")
  writeLines("a", "stray"); expect_error(run(), "not clean"); unlink("stray")
  expect_error(run(load = function() stop("load failed")), "load failed")
  expect_false(file.exists("x_holdout_scoring"))                         # a failed load burns nothing
  git("add", "-A"); git("commit", "-q", "-m", "log")
  expect_error(run(score = function(h) stop("score failed")), "score failed")
  expect_length(readLines("x_holdout_receipt.log"), 2)
  expect_error(run(), "seen once")
  git("add", "-A"); git("rm", "-q", "--cached", "x_holdout_scoring"); unlink("x_holdout_scoring"); git("commit", "-q", "-m", "hide")
  expect_error(run(), "seen once")                                       # history keeps the marker
})
