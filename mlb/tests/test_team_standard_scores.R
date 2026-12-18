# ==============================================================================
# tests/test_team_standard_scores.R - tests for R/team_standard_scores.R
# (front-office#479)
# ==============================================================================

suppressPackageStartupMessages(library(testthat))

REPO_ROOT <- local({
  d <- getwd()
  if (basename(d) == "tests") normalizePath("..", winslash = "/") else normalizePath(d, winslash = "/")
})
source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "team_standard_scores.R"))

test_that("attach_mlb_team_standard_scores leaves projections and observed unranked (null)", {
  df <- data.frame(
    team = sprintf("T%02d", 1:12),
    team_rgs = seq(42, 53, length.out = 12),
    team_woba_pooled = seq(0.317, 0.319, length.out = 12),
    team_xfip_pooled = seq(4.5, 3.4, length.out = 12),
    run_differential = seq(-80, 120, length.out = 12),
    luck_wins = seq(-4, 4, length.out = 12),
    stringsAsFactors = FALSE
  )
  out <- attach_mlb_team_standard_scores(df, season = "2026")
  ss <- out$block$standard_scores
  expect_equal(ss$season, "2026")
  expect_equal(ss$stats$team_rgs$status, "hidden")
  expect_equal(ss$stats$team_rgs$basis, "projection")
  expect_equal(ss$stats$team_rgs$peer_groups$league, 0L)
  expect_equal(ss$stats$team_woba_pooled$status, "hidden")
  expect_equal(ss$stats$team_xfip_pooled$status, "hidden")
  expect_equal(ss$stats$run_differential$status, "early_read")
  expect_equal(ss$stats$luck_wins$status, "hidden")
  expect_true(all(is.na(out$teams$team_rgs_percentile_league)))
  expect_true(all(is.na(out$teams$team_xfip_pooled_z_league)))
  expect_true(all(is.na(out$teams$run_differential_percentile_league)))
  expect_true(all(is.na(out$teams$luck_wins_z_league)))
})
