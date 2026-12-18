# ==============================================================================
# tests/test_playoff_team_standard_scores.R - tests for R/playoff_team_standard_scores.R
# (front-office#479)
# ==============================================================================

suppressPackageStartupMessages(library(testthat))

REPO_ROOT <- local({
  d <- getwd()
  if (basename(d) == "tests") normalizePath("..", winslash = "/") else normalizePath(d, winslash = "/")
})
source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "playoff_team_standard_scores.R"))

test_that("attach_playoff_team_standard_scores leaves regularNetRtg unranked (null)", {
  teams <- setNames(lapply(1:12, function(i) {
    list(teamAbbr = sprintf("T%02d", i), regularNetRtg = i - 6.5, playoffNetRtg = i - 6.0)
  }), sprintf("T%02d", 1:12))
  out <- attach_playoff_team_standard_scores(list(teams = teams), season = "2026")
  expect_equal(out$standard_scores$season, "2026")
  expect_equal(names(out$standard_scores$stats), "regularNetRtg")
  expect_equal(out$standard_scores$stats$regularNetRtg$status, "hidden")
  expect_equal(out$standard_scores$stats$regularNetRtg$basis, "projection")
  expect_equal(out$standard_scores$stats$regularNetRtg$peer_groups$league, 0L)
  expect_true(is.na(out$standard_scores$stats$regularNetRtg$sample_minimum))
  expect_true(is.na(out$teams$T12$regularNetRtgPercentileLeague))
  expect_true(is.na(out$teams$T12$regularNetRtgZLeague))
  expect_null(out$teams$T12$playoffNetRtgPercentileLeague)
})

test_that("export_web_json.R season constant (CURRENT_SEASON) is defined and accepted", {
  cfg <- new.env(parent = globalenv())
  sys.source(file.path(REPO_ROOT, "config.R"), envir = cfg)
  expect_true(exists("CURRENT_SEASON", envir = cfg))
  teams <- setNames(lapply(1:10, function(i) {
    list(teamAbbr = sprintf("T%02d", i), regularNetRtg = as.numeric(i))
  }), sprintf("T%02d", 1:10))
  out <- attach_playoff_team_standard_scores(list(teams = teams), season = as.character(cfg$CURRENT_SEASON))
  expect_equal(out$standard_scores$season, as.character(cfg$CURRENT_SEASON))
})
