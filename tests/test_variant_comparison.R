library(testthat)

if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else if (file.exists("../config.R")) {
    normalizePath("..", winslash = "/")
  } else {
    stop("Cannot locate project root", call. = FALSE)
  }
  setwd(proj_dir)
}

source("config.R")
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

test_that("NFL 18-candidate builder reproduces the saved per-game cache and preserves diagnostics parity", {
  pg <- readRDS("cache/model_comparison_pergame.rds")
  out <- build_nfl_variant_comparison(pg, "2026-12-04T00:00:00Z")
  expect_length(out$populations, 1L)
  pop <- out$populations[[1]]
  expect_identical(pop$games, 6232L)
  expect_length(pop$variants, 18L)
  expect_identical(pop$variants[[1]]$id, "prod_ridge_elo_2model")
  expect_identical(pop$variants[[1]]$provenance, "production")
  expect_true(all(vapply(pop$variants[-1], function(v) identical(v$provenance, "research_backtest"), logical(1))))
  expect_length(pop$variants[[1]]$classification$breakdowns$team, 32L)
  expect_length(pop$variants[[1]]$classification$breakdowns$period, 23L)
  expect_identical(vapply(pop$variants[[1]]$classification$breakdowns$period, `[[`, "", "label"),
                   as.character(2003:2025))

  bt <- readRDS("cache/model_comparison_backtest.rds")$comparison
  diag <- jsonlite::fromJSON("web/public/data/model_diagnostics.json")
  prod_bt <- bt[bt$candidate == "prod_ridge_elo_2model", , drop = FALSE]
  expect_equal(diag$production_backtest$brier, round(prod_bt$brier, 4))
  expect_equal(diag$production_backtest$logloss, round(prod_bt$logloss, 4))
  expect_identical(diag$production_backtest$n_games, as.integer(prod_bt$n_games))
})

test_that("a relocated club's games are listed under its current code", {
  pg <- data.frame(
    candidate = "prod_ridge_elo_2model", game_id = c("g1", "g2", "g3"),
    season = c(2015L, 2016L, 2020L), week = 1L,
    home_team = c("OAK", "SD", "LV"), away_team = c("STL", "OAK", "LAC"),
    home_win = c(1L, 0L, 1L), home_win_prob = c(0.6, 0.4, 0.7), stringsAsFactors = FALSE
  )
  team <- build_nfl_variant_comparison(pg, "2026-12-04T00:00:00Z")$populations[[1]]$variants[[1]]$
    classification$breakdowns$team
  expect_setequal(vapply(team, `[[`, "", "label"), c("LA", "LAC", "LV"))
})

test_that("empty NFL per-game input yields zero populations", {
  out <- build_nfl_variant_comparison(data.frame(), "2026-12-04T00:00:00Z")
  expect_length(out$populations, 0L)
})
