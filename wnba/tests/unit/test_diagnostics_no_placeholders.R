# ==============================================================================
# test_diagnostics_no_placeholders.R
# Published model diagnostics are computed from the calibration set or reported
# unavailable (NA, serialized as JSON null). No stand-in figures.
#
# Runs completely offline with zero reads from or writes to cache/ or web/.
# ==============================================================================

# ------------------------------------------------------------------------------
# Root-resolution prelude (Issue #90 Working Directory Trap)
# ------------------------------------------------------------------------------
args_all <- commandArgs(trailingOnly = FALSE)
f <- sub("^--file=", "", args_all[grepl("^--file=", args_all)])
if (length(f) == 1 && nzchar(f) && file.exists(f)) {
  cand <- normalizePath(dirname(dirname(dirname(f))), winslash = "/", mustWork = FALSE)
  if (file.exists(file.path(cand, "config.R"))) setwd(cand)
}
cur <- getwd()
while (!file.exists(file.path(cur, "config.R")) && dirname(cur) != cur) {
  cur <- dirname(cur)
}
if (file.exists(file.path(cur, "config.R"))) setwd(cur)

# Ensure user library is accessible even when running inside an isolated renv sandbox
user_lib <- Sys.getenv("R_LIBS_USER")
if (nzchar(user_lib) && dir.exists(user_lib) && !(user_lib %in% .libPaths())) {
  .libPaths(c(.libPaths(), user_lib))
} else {
  default_user_lib <- file.path(
    Sys.getenv("LOCALAPPDATA", file.path(Sys.getenv("USERPROFILE"), "AppData", "Local")),
    "R", "win-library", "4.5"
  )
  if (dir.exists(default_user_lib) && !(default_user_lib %in% .libPaths())) {
    .libPaths(c(.libPaths(), default_user_lib))
  }
}

suppressPackageStartupMessages({
  library(testthat)
})

repo_root <- getwd()
source(file.path(repo_root, "diagnostics_builder.R"))

# accuracy_governance.R runs its stage when sourced non-interactively, so it is
# parsed and only the compute_forecast_governance assignment is evaluated.
load_governance_fn <- function() {
  exprs <- parse(file.path(repo_root, "accuracy_governance.R"), encoding = "UTF-8")
  env <- new.env(parent = globalenv())
  for (e in as.list(exprs)) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) &&
        identical(e[[2]], as.name("compute_forecast_governance"))) {
      eval(e, env)
    }
  }
  get("compute_forecast_governance", envir = env, inherits = FALSE)
}

metric_keys <- c("overallAccuracy", "brierScore", "brierSkillScore", "logLoss", "homeWinRate")

test_that("no calibration set means no figures", {
  for (x in list(NULL, data.frame())) {
    d <- build_wnba_diagnostics(x)
    expect_identical(d$totalResolvedGames, 0L)
    expect_true(all(is.na(unlist(d[metric_keys]))))
    expect_length(d$calibration, 0)
    expect_length(d$accuracyDrift, 0)
    expect_length(d$residualDistribution, 0)
  }
})

test_that("rows without a probability or an outcome are not figures", {
  d <- build_wnba_diagnostics(data.frame(.pred_Win = c(NA, .39),
                                         target_home_win = c("Win", NA),
                                         season = 2025))
  expect_identical(d$totalResolvedGames, 0L)
  expect_true(all(is.na(unlist(d[metric_keys]))))
})

test_that("figures are computed from the calibration set", {
  d <- build_wnba_diagnostics(data.frame(.pred_Win = c(.61, .39), target_home_win = c("Win", "Loss"), season = 2025))
  expect_identical(d$totalResolvedGames, 2L)
  expect_equal(d$overallAccuracy, 1)
  expect_equal(d$brierScore, round(0.39^2, 4))
  expect_equal(d$logLoss, round(-log(0.61), 4))
  expect_equal(d$homeWinRate, 0.5)
  expect_equal(d$calibration[[7]]$empiricalWinRate, 1)
  expect_equal(d$accuracyDrift[[1]]$games, 2L)
  expect_equal(sum(vapply(d$residualDistribution, function(r) r$count, numeric(1))), 2)
})

test_that("empty bins carry no values", {
  d <- build_wnba_diagnostics(data.frame(.pred_Win = c(.61, .39), target_home_win = c("Win", "Loss"), season = 2025))
  b <- d$calibration[[1]]
  expect_equal(b$count, 0L)
  expect_true(is.na(b$meanPredictedProb) && is.na(b$empiricalWinRate))
})

test_that("NA serializes as null", {
  j <- jsonlite::toJSON(build_wnba_diagnostics(NULL), auto_unbox = TRUE, na = "null")
  expect_match(j, '"overallAccuracy":null', fixed = TRUE)
  expect_match(j, '"calibration":[]', fixed = TRUE)
})

test_that("the exporter writes both diagnostics payloads with na = \"null\"", {
  src <- readLines(file.path(repo_root, "export_web_json.R"), warn = FALSE, encoding = "UTF-8")
  writes <- grep("write_json\\(diagnostics_obj", src, value = TRUE)
  expect_length(writes, 2)
  expect_true(all(grepl('na = "null"', writes, fixed = TRUE)))
})

test_that("governance never asserts a health verdict", {
  compute_forecast_governance <- load_governance_fn()
  g <- compute_forecast_governance(c(0.6, 0.4), c(1, 0))
  expect_equal(g$status, "COMPUTED")
  b <- g$calibration_bins[[1]]
  expect_true(is.na(b$meanPredictedProb) && is.na(b$empiricalWinRate) && is.na(b$calibrationError))
})

test_that("brierSkillScore is 1 - Brier/0.25 from the unrounded Brier, placed after brierScore", {
  p <- c(0.61, 0.39, 0.72, 0.55)
  y <- c("Win", "Loss", "Loss", "Win")
  d <- build_wnba_diagnostics(data.frame(.pred_Win = p, target_home_win = y, season = 2025))
  raw <- mean((p - as.integer(y == "Win"))^2)
  expect_equal(d$brierSkillScore, round(1 - raw / 0.25, 4))
  expect_identical(match("brierSkillScore", names(d)), match("brierScore", names(d)) + 1L)
  expect_true(is.na(build_wnba_diagnostics(NULL)$brierSkillScore))
})
