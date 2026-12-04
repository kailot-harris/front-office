library(testthat)

if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else {
    stop("Cannot locate project root", call. = FALSE)
  }
  setwd(proj_dir)
}

source("classification_metrics.R")
source("variant_comparison.R")

fx <- jsonlite::fromJSON("tests/fixtures/variant_comparison_fixture.json")
prod_meta <- list(id = "prod", name = "Production", family = NULL)
pop_meta <- list(id = "pop", label = "Fixture", note = NA_character_)
variant_of <- function(rows, provenance = "component_signal") {
  list(id = "v1", name = "Variant one", family = NULL, provenance = provenance,
       game_id = rows$game_id, p_home = rows$p_home)
}
run <- function(v_rows = fx$variant, provenance = "component_signal") {
  compute_variant_comparison(list(variant_of(v_rows, provenance)), fx$production, pop_meta, prod_meta)
}

test_that("Wilson interval matches the hand calculation", {
  expect_equal(wilson_interval(4, 6), list(low = 0.3, high = 0.9032))
  expect_equal(wilson_interval(3, 6), list(low = 0.1876, high = 0.8124))
  expect_equal(wilson_interval(5, 5), list(low = 0.5655, high = 1))
  expect_true(is.na(wilson_interval(0, 0)))
  expect_error(wilson_interval(7, 6))
})

test_that("production row comes first and matches the hand count", {
  pop <- run()
  expect_identical(pop$games, 6L)
  expect_length(pop$variants, 2L)
  p <- pop$variants[[1]]
  expect_identical(p$provenance, "production")
  expect_equal(unlist(p$classification$matrix), c(tp = 3L, fp = 1L, fn = 1L, tn = 1L))
  expect_equal(p$classification$metrics$accuracy, 0.6667)
  expect_equal(p$accuracyInterval, wilson_interval(4, 6))
})

test_that("variant is aligned by game id and 0.5 is graded as a home forecast", {
  v <- run()$variants[[2]]
  expect_identical(v$id, "v1")
  expect_identical(v$provenance, "component_signal")
  expect_true(is.na(v$family))
  # g4 (p = 0.5, away won) is a false positive; g5 (p = 0.5, home won) a true positive.
  expect_equal(unlist(v$classification$matrix), c(tp = 2L, fp = 1L, fn = 2L, tn = 1L))
  expect_equal(v$classification$metrics$accuracy, 0.5)
  expect_equal(v$accuracyInterval, wilson_interval(3, 6))
  expect_identical(v$classification$games, 6L)
})

test_that("variant on different games stops the build", {
  shifted <- fx$variant
  shifted$game_id[1] <- "g7"
  expect_error(run(shifted), "not graded on the production games")
  expect_error(run(fx$variant[1:5, ]), "not graded on the production games")
  dup <- fx$variant
  dup$game_id[1] <- "g5"
  expect_error(run(dup), "not graded on the production games")
})

test_that("unknown provenance stops the build", {
  expect_error(run(provenance = "made_up"), "unknown provenance")
})

test_that("MLB builder grades base Elo on the production games", {
  h <- data.frame(
    game_pk = 1:4,
    game_date = c("2026-04-01T18:00:00Z", "2026-04-02T18:00:00Z", "2026-05-01T18:00:00Z", "2026-05-02T18:00:00Z"),
    home_team_name = c("A", "B", "A", "B"),
    away_team_name = c("B", "A", "B", "A"),
    home_won = c(1, 0, 0, 1),
    home_win_prob = c(0.6, 0.4, 0.45, 0.55),
    base_home_elo = c(1500, 1490, 1510, 1500),
    base_away_elo = c(1500, 1510, 1490, 1520),
    stringsAsFactors = FALSE
  )
  out <- build_mlb_variant_comparison(h, "2026-12-04T00:00:00Z")
  expect_length(out$populations, 1L)
  pop <- out$populations[[1]]
  expect_identical(pop$label, "2026 season, walk-forward")
  expect_identical(vapply(pop$variants, `[[`, "", "id"), c("starting_pitcher_elo", "base_elo"))
  expect_equal(pop$variants[[1]]$classification$metrics$accuracy, 1)
  # base Elo: equal ratings -> 0.5 home (won), home weaker (lost: correct), home stronger (lost), home weaker (won)
  expect_equal(unlist(pop$variants[[2]]$classification$matrix), c(tp = 1L, fp = 1L, fn = 1L, tn = 1L))
  expect_identical(vapply(pop$variants[[1]]$classification$breakdowns$period, `[[`, "", "label"), c("Apr 2026", "May 2026"))
})

test_that("empty history gives no populations", {
  out <- build_mlb_variant_comparison(data.frame(), "2026-12-04T00:00:00Z")
  expect_length(out$populations, 0L)
})

# Run-expectation backtest. A plain run-ratio win% keeps the hand count simple:
# win% = rs / (rs + ra), so a team's odds are rs / ra.
ratio_win_pct <- function(rs, ra, games) rs / (rs + ra)

# Row 3 starts 01:30 UTC on Apr 2, which is 21:30 on Apr 1 in New York.
wf_games <- tibble::tribble(
  ~game_date,             ~home_team, ~away_team, ~home_score, ~away_score,
  "2026-04-01T17:00:00Z", "A",        "B",        3,           1,
  "2026-04-01T23:00:00Z", "C",        "D",        2,           4,
  "2026-04-02T01:30:00Z", "A",        "D",        4,           5,
  "2026-04-02T17:00:00Z", "B",        "C",        2,           1,
  "2026-04-03T17:00:00Z", "A",        "C",        1,           0
)

test_that("run-expectation backtest matches the hand count", {
  p <- walkforward_run_expectation(wf_games, ratio_win_pct)
  # Rows 1-3 are all on Apr 1 (Eastern): nothing earlier, so no forecast.
  expect_true(all(is.na(p[1:3])))
  # Row 4 (Apr 2), B hosts C. From Apr 1 only: B 1 scored / 3 allowed (odds
  # 1/3), C 2 / 4 (odds 1/2), home teams won 1 of 3 (odds 1/2).
  # odds = (1/3) / (1/2) * (1/2) = 1/3, so p = 1/4.
  expect_equal(p[4], 1 / 4)
  # Row 5 (Apr 3), A hosts C. A: 3 + 4 = 7 scored, 1 + 5 = 6 allowed (odds
  # 7/6). C: 2 + 1 = 3 scored, 4 + 2 = 6 allowed (odds 1/2). Home teams won
  # 2 of 4 (odds 1). odds = (7/6) / (1/2) = 7/3, so p = 7/10.
  expect_equal(p[5], 7 / 10)
})

test_that("run-expectation backtest uses no result from the game's own date or later", {
  base <- walkforward_run_expectation(wf_games, ratio_win_pct)
  flipped <- wf_games
  # Reverse the Apr 2 and Apr 3 results. Forecasts through Apr 2 must not
  # move; Apr 3 must, since it sees the new Apr 2 result.
  flipped$home_score[4:5] <- c(0, 0)
  flipped$away_score[4:5] <- c(9, 9)
  moved <- walkforward_run_expectation(flipped, ratio_win_pct)
  expect_identical(moved[1:4], base[1:4])
  expect_false(isTRUE(all.equal(moved[5], base[5])))
})

test_that("run-expectation backtest gives no forecast when a team has no earlier game", {
  g <- wf_games[c(1, 4), ]
  # B hosts C on Apr 2, but C has no earlier game.
  expect_true(all(is.na(walkforward_run_expectation(g, ratio_win_pct))))
})

test_that("MLB builder puts the backtest in its own same-games population", {
  h <- data.frame(
    game_pk = seq_len(nrow(wf_games)),
    game_date = wf_games$game_date,
    home_team_name = wf_games$home_team,
    away_team_name = wf_games$away_team,
    home_score = wf_games$home_score,
    away_score = wf_games$away_score,
    stringsAsFactors = FALSE
  )
  h$home_won <- as.integer(h$home_score > h$away_score)
  h$home_win_prob <- 0.55
  h$base_home_elo <- 1500
  h$base_away_elo <- 1500
  out <- build_mlb_variant_comparison(h, "2026-12-04T00:00:00Z", win_pct_fn = ratio_win_pct)
  expect_length(out$populations, 2L)

  # The full-season table is unchanged: production and base Elo, all 5 games.
  full <- out$populations[[1]]
  expect_identical(vapply(full$variants, `[[`, "", "id"), c("starting_pitcher_elo", "base_elo"))
  expect_identical(full$games, 5L)
  expect_true(is.na(full$note))

  # The backtest table holds only the 2 games both teams had played before.
  pop <- out$populations[[2]]
  rows <- pop$variants
  expect_identical(vapply(rows, `[[`, "", "id"),
                   c("starting_pitcher_elo_run_history", "base_elo_run_history", "run_expectation_backtest"))
  expect_identical(pop$games, 2L)
  for (r in rows) {
    expect_identical(r$classification$games, 2L)
    expect_identical(r$classification$excluded, 0L)
  }
  bt <- rows[[3]]
  expect_identical(bt$provenance, "research_backtest")
  # Row 4: p = 1/4 forecasts the away team, but B won at home (false
  # negative). Row 5: p = 7/10 forecasts A, and A won (true positive).
  m <- bt$classification$matrix
  expect_identical(m$tp, 1L)
  expect_identical(m$fp, 0L)
  expect_identical(m$fn, 1L)
  expect_identical(m$tn, 0L)
  expect_match(pop$note, "research backtest")
  expect_match(pop$note, "The 3 games")
  expect_true("mlb_pythag_baseline.R" %in% unlist(out$sources))
  expect_error(
    build_mlb_variant_comparison(h[, setdiff(names(h), "home_score")], "x", win_pct_fn = ratio_win_pct),
    "home_score"
  )
})
