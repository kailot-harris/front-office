library(testthat)

if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else {
    stop("Cannot locate project root", call. = FALSE)
  }
  setwd(proj_dir)
}

source("config.R")
source("logging_utils.R")
source("classification_metrics.R")
source("variant_comparison.R")
source("mlb_marcel_baseline.R")
source("mlb_preseason_backtest.R")

test_that("team ratings weight players by playing time and split by position", {
  rosters <- tibble::tribble(
    ~team_id, ~person_id, ~position,
    1L,       11L,        "CF",
    1L,       12L,        "1B",
    1L,       13L,        "P",
    1L,       99L,        "C",    # no batting line: left out, counted unmatched
    2L,       21L,        "SS",
    2L,       22L,        "TWP"   # rated as both a hitter and a pitcher
  )
  bat <- tibble::tribble(
    ~xMLBAMID, ~rate, ~pa,
    11L,       0.30,  100,
    12L,       0.36,  300,
    21L,       0.31,  200,
    22L,       0.35,  200
  )
  pit <- tibble::tribble(
    ~xMLBAMID, ~rate, ~ip,
    13L,       -4.0,  150,
    22L,       -3.0,  50
  )
  r <- preseason_team_ratings(rosters, bat, pit, "rate", "pa", "rate", "ip")
  expect_identical(r$team_id, 1:2)
  # Team 1: (0.30 * 100 + 0.36 * 300) / 400 = 0.345.
  expect_equal(r$offense[1], 0.345)
  expect_identical(r$bat_players[1], 3L)
  expect_identical(r$bat_matched[1], 2L)
  expect_equal(r$pitching[1], -4.0)
  # Team 2: hitters 21 and 22 equally weighted; pitcher 22 only.
  expect_equal(r$offense[2], 0.33)
  expect_equal(r$pitching[2], -3.0)
})

# Four clubs, four games a day for six days, mixed results so no fit separates.
wf_rating_games <- function() {
  n <- 24L
  i <- seq_len(n)
  day <- (i - 1L) %/% 4L
  data.frame(
    game_date    = sprintf("2026-04-%02dT17:00:00Z", 1L + day),
    home_team_id = 1L + (i %% 4L),
    away_team_id = 1L + ((i + 1L + day) %% 4L),
    home_won     = as.integer(i %% 3L != 0L),
    stringsAsFactors = FALSE
  )
}
wf_ratings <- data.frame(
  team_id  = 1:4,
  offense  = 0.30 + (1:4) / 100,
  pitching = -(4 + ((1:4 * 7) %% 5) / 10)
)

test_that("rating logistic forecasts nothing on the first day and stays in [0, 1]", {
  g <- wf_rating_games()
  g <- g[g$home_team_id != g$away_team_id, , drop = FALSE]
  out <- walkforward_rating_logistic(g, wf_ratings)
  first_day <- substr(g$game_date, 1, 10) == "2026-04-01"
  expect_true(all(is.na(out$p_home[first_day])))
  later <- out$p_home[!first_day]
  expect_true(any(!is.na(later)))
  expect_true(all(later[!is.na(later)] > 0 & later[!is.na(later)] < 1))
  expect_named(out$coef, c("(Intercept)", "d_off", "d_pit"))
})

test_that("rating logistic uses no result from the game's own date or later", {
  g <- wf_rating_games()
  g <- g[g$home_team_id != g$away_team_id, , drop = FALSE]
  base <- walkforward_rating_logistic(g, wf_ratings)$p_home
  flipped <- g
  last_two <- substr(g$game_date, 1, 10) >= "2026-04-05"
  flipped$home_won[last_two] <- 1L - flipped$home_won[last_two]
  moved <- walkforward_rating_logistic(flipped, wf_ratings)$p_home
  through_apr5 <- substr(g$game_date, 1, 10) <= "2026-04-05"
  expect_identical(moved[through_apr5], base[through_apr5])
  apr6 <- substr(g$game_date, 1, 10) == "2026-04-06"
  expect_false(isTRUE(all.equal(moved[apr6], base[apr6])))
})

test_that("rating logistic leaves out games with an unrated club", {
  g <- wf_rating_games()
  g <- g[g$home_team_id != g$away_team_id, , drop = FALSE]
  r <- wf_ratings
  r$offense[r$team_id == 4L] <- NA_real_
  out <- walkforward_rating_logistic(g, r)$p_home
  has4 <- g$home_team_id == 4L | g$away_team_id == 4L
  expect_true(all(is.na(out[has4])))
})

test_that("Marcel from a data frame refuses to project without prior seasons", {
  lines <- data.frame(season = 2026L, Season = 2026L, playerid = "1", PlayerName = "X",
                      PA = 500, AB = 450, H = 120, HR = 20, BB = 40, SO = 100, HBP = 5)
  expect_error(marcel_batters_from(lines, 2026L), "three prior seasons")
})

test_that("preseason ratings refuse lines from the target season", {
  lines <- data.frame(season = 2026L)
  expect_error(preseason_ratings(2026L, lines, lines, data.frame(), numeric(0)),
               "target season")
})

test_that("MLB builder adds preseason rows to the run-history population", {
  g <- wf_rating_games()
  g <- g[g$home_team_id != g$away_team_id, , drop = FALSE]
  set_scores <- function(won) ifelse(won == 1L, 5, 2)
  h <- data.frame(
    game_pk        = seq_len(nrow(g)),
    game_date      = g$game_date,
    home_team_id   = g$home_team_id,
    away_team_id   = g$away_team_id,
    home_team_name = LETTERS[g$home_team_id],
    away_team_name = LETTERS[g$away_team_id],
    home_score     = set_scores(g$home_won),
    away_score     = 3,
    home_won       = g$home_won,
    home_win_prob  = 0.55,
    base_home_elo  = 1500,
    base_away_elo  = 1500,
    stringsAsFactors = FALSE
  )
  ratio_win_pct <- function(rs, ra, games) rs / (rs + ra)
  pre <- list(marcel = wf_ratings, bayes = wf_ratings)
  expect_error(build_mlb_variant_comparison(h, "x", preseason = pre), "win_pct_fn")
  out <- build_mlb_variant_comparison(h, "2026-12-04T00:00:00Z",
                                      win_pct_fn = ratio_win_pct, preseason = pre)
  pop <- out$populations[[2]]
  ids <- vapply(pop$variants, `[[`, "", "id")
  expect_true(all(c("marcel_preseason_backtest", "bayes_preseason_backtest") %in% ids))
  for (r in pop$variants) expect_identical(r$classification$games, pop$games)
  pre_rows <- pop$variants[ids %in% c("marcel_preseason_backtest", "bayes_preseason_backtest")]
  for (r in pre_rows) expect_identical(r$provenance, "research_backtest")
  expect_match(pop$note, "Opening Day roster")
  expect_true("mlb_preseason_backtest.R" %in% unlist(out$sources))
})

test_that("FanGraphs innings notation converts .1 and .2 to thirds", {
  expect_equal(fg_true_innings(c(6.2, 6.1, 6, 0.1, 200.2)), c(6 + 2/3, 6 + 1/3, 6, 1/3, 200 + 2/3))
})

test_that("Marcel pitchers read their constants from config.R", {
  mw <- MLB_MARCEL_WEIGHTS
  expect_false(is.null(mw$pitcher_recency_weights))
  expect_false(is.null(mw$pitcher_regression_ip))
  old <- MLB_MARCEL_WEIGHTS
  on.exit(MLB_MARCEL_WEIGHTS <<- old, add = TRUE)
  MLB_MARCEL_WEIGHTS$pitcher_regression_ip <<- NULL
  expect_error(marcel_pitchers_from(data.frame(season = 2025L), 2026L), "pitcher")
})
