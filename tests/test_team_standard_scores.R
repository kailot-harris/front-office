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
`%||%` <- function(x, y) if (is.null(x)) y else x

test_that("attach_standings_standard_scores emits NA_real_ fields and derives rolling vs season tiers", {
  sp <- list(
    season = 2026L,
    teams = list(
      list(team = "KC", games_played = 13L, off_epa_roll = 0.12, def_epa_roll = -0.05,
           net_epa_roll = 0.17, points_for = 300L, points_against = 220L, point_diff = 80L)
    )
  )
  out <- attach_standings_standard_scores(sp)
  expect_equal(out$standard_scores$convention_version, 1L)
  expect_equal(out$standard_scores$season, "2026")
  expect_equal(out$standard_scores$stats$off_epa_roll$status, "hidden")
  expect_equal(out$standard_scores$stats$net_epa_roll$status, "hidden")
  expect_equal(out$standard_scores$stats$def_epa_roll$status, "hidden")
  expect_equal(out$standard_scores$stats$points_for$status, "early_read")
  expect_equal(out$standard_scores$stats$point_diff$status, "early_read")
  expect_equal(out$standard_scores$stats$points_against$status, "hidden")
  expect_true("off_epa_roll_percentile_league" %in% names(out$teams[[1]]))
  expect_true(is.na(out$teams[[1]]$off_epa_roll_percentile_league))
  expect_true(is.na(out$teams[[1]]$point_diff_z_league))
})

test_that("attach_team_epa_standard_scores emits NA_real_ fields and hidden status at 4 games", {
  rows <- list(
    list(team = "KC", games_in_sample = 4L, off_epa_per_play = 0.12, def_epa_per_play = -0.05,
         net_epa_per_play = 0.17, off_success_rate = 48.0, def_success_rate = 44.0)
  )
  out <- attach_team_epa_standard_scores(rows, 2026L)
  expect_equal(out$block$standard_scores$season, "2026")
  expect_equal(out$block$standard_scores$stats$off_epa_per_play$status, "hidden")
  expect_true("off_epa_per_play_percentile_league" %in% names(out$rows[[1]]))
  expect_true(is.na(out$rows[[1]]$off_epa_per_play_percentile_league))
  expect_true(is.na(out$rows[[1]]$def_success_rate_z_league))
})
