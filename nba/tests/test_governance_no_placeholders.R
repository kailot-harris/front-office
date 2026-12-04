# ==============================================================================
# tests/test_governance_no_placeholders.R
#
# accuracy_governance.R publishes computed figures or null: no asserted health
# verdict, no stand-in values in empty calibration bins. Runs on in-memory
# fixtures and writes only into tempdir().
#
# Usage: Rscript tests/test_governance_no_placeholders.R
#
# CI does not install testthat: PASS/FAIL lines and a non-zero exit on failure.
# Under testthat::test_file() each check is also a testthat expectation.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

REPO_ROOT <- if (file.exists("accuracy_governance.R")) "." else ".."

.in_testthat <- requireNamespace("testthat", quietly = TRUE) && testthat::is_testing()
failures <- 0L
checks <- 0L

ok <- function(label, cond) {
  checks <<- checks + 1L
  res <- isTRUE(cond)
  if (!res) failures <<- failures + 1L
  cat(sprintf("  %s  %s\n", if (res) "PASS" else "FAIL", label))
  if (.in_testthat) testthat::test_that(label, testthat::expect_true(res))
}

# Skip the stage autorun so sourcing only loads definitions.
old_skip <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
gov_env <- new.env(parent = globalenv())
source(file.path(REPO_ROOT, "accuracy_governance.R"), local = gov_env)
if (is.na(old_skip)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN") else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old_skip)

# ---- governance never asserts a health verdict -------------------------------
g <- gov_env$compute_forecast_governance(c(0.6, 0.4), c(1, 0))
empty_bins <- Filter(function(b) b$count == 0L, g$calibration_bins)
filled_bins <- Filter(function(b) b$count > 0L, g$calibration_bins)

ok("status is COMPUTED", identical(g$status, "COMPUTED"))
ok("the first bin is empty and has no empirical win rate",
   is.na(g$calibration_bins[[1]]$empiricalWinRate))
ok("every empty bin has no mean, win rate or error",
   length(empty_bins) > 0L &&
     all(vapply(empty_bins, function(b) {
       is.na(b$meanPredictedProb) && is.na(b$empiricalWinRate) && is.na(b$calibrationError)
     }, logical(1))))
ok("every filled bin has a mean, win rate and error",
   length(filled_bins) > 0L &&
     all(vapply(filled_bins, function(b) {
       is.finite(b$meanPredictedProb) && is.finite(b$empiricalWinRate) && is.finite(b$calibrationError)
     }, logical(1))))

# ---- written web payload -----------------------------------------------------
fixture <- data.frame(
  game_id = paste0("g", 1:4),
  game_date = as.Date("2026-10-25") + 1:4,
  season = 2027L,
  home_team = "Celtics",
  away_team = "Heat",
  prediction_timestamp = as.POSIXct("2026-10-24 08:00:00"),
  predicted_home_win_prob = c(0.62, 0.62, 0.44, 0.44),
  actual_winner = c("Celtics", "Heat", "Heat", "Heat"),
  status = "RESOLVED",
  log_source = "LOGGED_PREGAME"
)
tmp_dir <- tempfile("gov_placeholders_")
dir.create(tmp_dir, recursive = TRUE)
invisible(capture.output(
  gov_env$run_nba_accuracy_governance(
    log_df = fixture,
    out_rds = file.path(tmp_dir, "accuracy_governance.rds"),
    web_data_dir = tmp_dir,
    persist = TRUE
  )
))
txt <- paste(readLines(file.path(tmp_dir, "projections_diagnostics.json"), warn = FALSE), collapse = "\n")
diag <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
unlink(tmp_dir, recursive = TRUE)

blocks <- list(headline = diag, genuineForecast = diag$genuineForecast)

ok("generated_at is the first payload key", identical(names(diag)[1], "generated_at"))
ok("payload carries no calibration status",
   !grepl("calibrationStatus|OPTIMAL", txt))
ok("empty bins are published as JSON null",
   all(vapply(blocks, function(blk) {
     empty <- Filter(function(b) b$count == 0L, blk$calibration)
     length(empty) > 0L &&
       all(vapply(empty, function(b) {
         all(c("meanPredictedProb", "empiricalWinRate") %in% names(b)) &&
           is.null(b$meanPredictedProb) && is.null(b$empiricalWinRate)
       }, logical(1)))
   }, logical(1))))
ok("no value is serialized as the string NA or an empty object",
   !grepl('"NA"', txt, fixed = TRUE) && !grepl("\\{\\s*\\}", txt))
ok("an absent historical backtest is JSON null",
   "historicalBacktest" %in% names(diag) && is.null(diag$historicalBacktest))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L && !.in_testthat) quit(status = 1L)
