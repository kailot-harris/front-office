# Reader for the production row of the backtest harness output, and the
# governance report's handling of status and empty calibration bins.
library(testthat)

.root <- if (file.exists("accuracy_governance.R")) "." else ".."
source(file.path(.root, "backtest_summary.R"))

# accuracy_governance.R runs its stage when sourced non-interactively, so only
# the function assignment is evaluated here.
for (e in parse(file.path(.root, "accuracy_governance.R"))) {
  if (is.call(e) && identical(e[[1]], as.name("<-")) &&
      identical(e[[2]], as.name("compute_forecast_governance"))) eval(e)
}

test_that("missing file or candidate yields no figures", {
  f <- tempfile(fileext = ".rds")
  saveRDS(list(comparison = data.frame(candidate = "ridge_only", brier = .23, logloss = .65, n_games = 10L), run_at = Sys.time()), f)
  for (p in c(f, tempfile())) {
    r <- read_production_backtest(p)
    expect_true(is.na(r$brier) && is.na(r$logloss) && is.na(r$n_games))
  }
})

test_that("the candidate row is passed through", {
  f <- tempfile(fileext = ".rds")
  saveRDS(list(comparison = data.frame(candidate = "prod_ridge_elo_2model", brier = .222812, logloss = .636309, n_games = 5548L), run_at = as.POSIXct("2026-12-03", tz = "UTC")), f)
  r <- read_production_backtest(f)
  expect_equal(c(r$brier, r$logloss), c(0.2228, 0.6363))
  expect_identical(r$n_games, 5548L)
  expect_identical(r$run_at, "2026-12-03T00:00:00Z")
})

test_that("a row without exactly one value per figure omits the block and says so", {
  good <- data.frame(candidate = "prod_ridge_elo_2model", brier = .222812, logloss = .636309, n_games = 5548L)
  bad <- list(
    brier = good[setdiff(names(good), "brier")],
    logloss = good[setdiff(names(good), "logloss")],
    n_games = good[setdiff(names(good), "n_games")],
    brier = transform(good, brier = NA_real_))
  for (i in seq_along(bad)) {
    f <- tempfile(fileext = ".rds")
    saveRDS(list(comparison = bad[[i]], run_at = as.POSIXct("2026-12-03", tz = "UTC")), f)
    expect_message(r <- read_production_backtest(f), names(bad)[i])
    expect_null(production_backtest_block(r))
  }
  f <- tempfile(fileext = ".rds")
  saveRDS(list(comparison = good), f)
  expect_message(r <- read_production_backtest(f), "run_at")
  expect_null(production_backtest_block(r))
})

# tools/refresh_live_results.R reads model_diagnostics.json and writes it back,
# which turns a JSON null inside an object into {}. The payload therefore carries
# the block only when every figure is present.
test_that("the payload block is present only when every figure is", {
  expect_null(production_backtest_block(read_production_backtest(tempfile())))
  full <- list(candidate = "prod_ridge_elo_2model", brier = 0.2001, logloss = 0.6001,
               n_games = 12L, run_at = "2026-12-03T00:00:00Z")
  expect_identical(production_backtest_block(full), full)
  expect_null(production_backtest_block(modifyList(full, list(run_at = NA_character_))))

  j <- jsonlite::toJSON(list(production_backtest = full), auto_unbox = TRUE, na = "null", digits = 4)
  back <- jsonlite::toJSON(jsonlite::fromJSON(j), auto_unbox = TRUE, na = "null", digits = 4)
  expect_identical(as.character(back), as.character(j))
})

test_that("governance never asserts a health verdict", {
  g <- compute_forecast_governance(c(0.6, 0.4), c(1, 0))
  expect_equal(g$status, "COMPUTED")
  expect_true(is.na(g$calibration_bins[[1]]$empiricalWinRate))
  expect_true(is.na(g$calibration_bins[[1]]$meanPredictedProb))
  expect_true(is.na(g$calibration_bins[[1]]$calibrationError))
  expect_equal(g$ece, 0.4)
})
