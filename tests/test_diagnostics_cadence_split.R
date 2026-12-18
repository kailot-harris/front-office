# ==============================================================================
# tests/test_diagnostics_cadence_split.R  (NBA_analytics#515 Q4)
#
# Verifies that accuracy_governance.R exports `cadenceSplit` in
# projections_diagnostics.json only when NBA_DAILY_FORECAST_ENABLED is TRUE AND
# at least one resolved genuine pre-game row exists on/after
# NBA_DAILY_FORECAST_START, and uses the configured cutover date dynamically.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")

make_log <- function(dates, probs, home_won) {
  n <- length(dates)
  data.frame(
    game_id                 = as.character(401950000L + seq_len(n)),
    game_date               = as.Date(dates),
    season                  = rep(2027L, n),
    home_team               = rep("Knicks", n),
    away_team               = rep("Celtics", n),
    prediction_timestamp    = as.POSIXct(paste(dates, "14:00:00"), tz = "UTC"),
    predicted_home_win_prob = probs,
    actual_winner           = ifelse(home_won, "Knicks", "Celtics"),
    status                  = rep("RESOLVED", n),
    log_source              = rep("LOGGED_PREGAME", n),
    stringsAsFactors        = FALSE
  )
}

run_gov_fixture <- function(log_df, enabled, start_date) {
  e <- new.env(parent = globalenv())
  wd <- getwd(); on.exit(setwd(wd))
  setwd(REPO_ROOT)
  source(file.path(REPO_ROOT, "accuracy_governance.R"), local = e)
  sb <- normalizePath(tempfile("gov-cadence-"), winslash = "/", mustWork = FALSE)
  dir.create(file.path(sb, "cache"), recursive = TRUE)
  dir.create(file.path(sb, "web"), recursive = TRUE)
  e$CACHE_DIR <- file.path(sb, "cache")
  e$NBA_DAILY_FORECAST_ENABLED <- enabled
  e$NBA_DAILY_FORECAST_START <- as.Date(start_date)
  # Skip variant_comparison.R inside fixture test by pointing .THIS_DIR to sb
  # (it checks file.exists(file.path(.THIS_DIR, "variant_comparison.R"))).
  e$.THIS_DIR <- sb
  invisible(capture.output(
    e$run_nba_accuracy_governance(log_df = log_df, persist = TRUE, web_data_dir = file.path(sb, "web"))
  ))
  fromJSON(file.path(sb, "web", "projections_diagnostics.json"), simplifyVector = FALSE)
}

cat("diagnostics cadence split\n")
pre_only <- make_log(c("2027-01-10", "2027-01-12"), c(0.7, 0.4), c(TRUE, FALSE))
mixed <- make_log(
  c("2027-01-10", "2027-01-12", "2027-01-15", "2027-01-16", "2027-01-17"),
  c(0.7, 0.4, 0.8, 0.6, 0.3),
  c(TRUE, FALSE, TRUE, FALSE, FALSE)
)

d_off <- run_gov_fixture(mixed, enabled = FALSE, start_date = "2027-01-15")
ok("switch OFF: cadenceSplit is NULL even when dates span START", is.null(d_off$cadenceSplit))

d_pre <- run_gov_fixture(pre_only, enabled = TRUE, start_date = "2027-01-15")
ok("switch ON with 0 post-cutover rows: cadenceSplit is NULL", is.null(d_pre$cadenceSplit))

d_mix <- run_gov_fixture(mixed, enabled = TRUE, start_date = "2027-01-15")
ok("switch ON with post-cutover rows: cadenceSplit is populated", !is.null(d_mix$cadenceSplit))
ok("cutoverDate matches arbitrary configured START (2027-01-15)",
   identical(d_mix$cadenceSplit$cutoverDate, "2027-01-15"))
ok("weekly bucket has 2 games and 100% accuracy",
   identical(d_mix$cadenceSplit$weekly$games, 2L) &&
     abs(d_mix$cadenceSplit$weekly$overallAccuracy - 1.0) < 1e-6)
ok("gameDay bucket has 3 games and 2/3 accuracy",
   identical(d_mix$cadenceSplit$gameDay$games, 3L) &&
     abs(d_mix$cadenceSplit$gameDay$overallAccuracy - round(2 / 3, 4)) < 1e-6)
ok("headline totalResolvedGames remains pooled genuine total (5)",
   identical(d_mix$totalResolvedGames, 5L))

cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
