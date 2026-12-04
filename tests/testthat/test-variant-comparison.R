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
