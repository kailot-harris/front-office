if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else {
    stop("Cannot locate the project root: no config.R at ./ or ../../. Run tests from the repo root or from tests/testthat/.", call. = FALSE)
  }
  setwd(proj_dir)
}

source("diagnostics_builder.R")
h <- data.frame(home_win_prob = c(rep(0.42, 40), rep(0.57, 60)),
                home_won      = c(rep(c(1, 0), 20), rep(c(1, 1, 0), 20)))

test_that("calibration error comes from the published bins", {
  d <- build_mlb_diagnostics(h)
  expect_equal(d$weightedCalibError, round((40 * abs(0.42 - 0.5) + 60 * abs(0.57 - 2/3)) / 100, 4))
  expect_null(d$calibrationStatus)
})

test_that("no data means no figures", {
  for (x in list(data.frame(), h[1:50, ])) {
    d <- build_mlb_diagnostics(x)
    expect_identical(d$totalResolvedGames, 0L)
    expect_true(all(is.na(unlist(d[c("overallAccuracy","brierScore","brierSkillScore","logLoss","homeWinRate","weightedCalibError")]))))
    expect_length(d$calibration, 0)
    expect_length(d$accuracyDrift, 0)
    expect_length(d$residualDistribution, 0)
  }
})

test_that("empty bins carry no values", {
  b <- Filter(function(x) x$count == 0, build_mlb_diagnostics(h)$calibration)
  expect_gt(length(b), 0)
  expect_true(all(vapply(b, function(x) is.na(x$meanPredictedProb) && is.na(x$empiricalWinRate), logical(1))))
})

test_that("short samples do not duplicate splits", {
  d <- build_mlb_diagnostics(h)
  expect_equal(vapply(d$accuracyDrift, `[[`, "", "season"), "Early (Games 1-100)")
})

test_that("split labels name the games each split actually holds", {
  long <- h[rep(seq_len(nrow(h)), 13), ]
  d <- build_mlb_diagnostics(long)
  expect_equal(vapply(d$accuracyDrift, `[[`, "", "season"),
               c("Early (Games 1-300)", "Mid (Games 301-1200)", "Late (Games 1201-1300)"))
  expect_equal(sum(vapply(d$accuracyDrift, function(s) as.integer(s$games), integer(1))),
               d$totalResolvedGames)
})

test_that("NA serializes as null", {
  j <- jsonlite::toJSON(build_mlb_diagnostics(data.frame()), auto_unbox = TRUE, na = "null")
  expect_match(j, '"overallAccuracy":null', fixed = TRUE)
  expect_match(j, '"calibration":[]', fixed = TRUE)
})

# accuracy_governance.R runs its stage when sourced non-interactively, so only
# the function definition is evaluated here.
gov_exprs <- Filter(function(e) {
  is.call(e) && identical(e[[1]], as.name("<-")) &&
    identical(e[[2]], as.name("compute_forecast_governance"))
}, as.list(parse("accuracy_governance.R")))
eval(gov_exprs[[1]])

test_that("governance never asserts a health verdict", {
  g <- compute_forecast_governance(c(0.6, 0.4), c(1, 0))
  expect_equal(g$status, "COMPUTED")
  expect_true(is.na(g$calibration_bins[[1]]$meanPredictedProb))
  expect_true(is.na(g$calibration_bins[[1]]$empiricalWinRate))
  expect_true(is.na(g$calibration_bins[[1]]$calibrationError))
})
