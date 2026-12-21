# ==============================================================================
# test_classification_metrics.R — WNBA Classification Diagnostics Unit Tests
#
# Covers:
#   - compute_classification_report() fixture counts, edge cases, sample threshold
#   - diagnostics_builder.R calibration classification + unavailable state
#   - export_web_json.R calibration vs liveForecast separation & synthetic/UNRESOLVABLE exclusion
#   - build_matchups_dataset.R per-week and summary classification parity & ungraded weeks
#   - accuracy_governance.R + notify_pipeline_ops.R + format_classification_line()
# ==============================================================================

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
  library(jsonlite)
})

.repo_root <- getwd()
source(file.path(.repo_root, "classification_metrics.R"))
source(file.path(.repo_root, "diagnostics_builder.R"))

fx <- jsonlite::fromJSON(file.path(.repo_root, "tests/fixtures/classification_fixture.json"))
r <- compute_classification_report(fx$p_home, fx$home_won, fx$home_team, fx$away_team, fx$period)
col <- function(rows, k) unlist(lapply(rows, `[[`, k))
vec_num <- function(...) as.numeric(unlist(list(...)))
vec_int <- function(...) as.integer(unlist(list(...)))

test_that("matrix and metrics match the hand count", {
  expect_equal(c(r$games, r$excluded), c(6L, 1L))
  expect_equal(r$matrix$tp, 3L)
  expect_equal(r$matrix$fp, 1L)
  expect_equal(r$matrix$fn, 1L)
  expect_equal(r$matrix$tn, 1L)
  expect_equal(r$metrics$accuracy, 0.6667)
  expect_equal(r$metrics$precision, 0.75)
  expect_equal(r$metrics$recall, 0.75)
  expect_equal(r$metrics$specificity, 0.5)
  expect_equal(r$metrics$f1, 0.75)
  expect_equal(r$metrics$precisionAwayForecast, 0.5)
})

test_that("breakdowns match the hand count", {
  expect_equal(col(r$breakdowns$confidence, "label"), c("50-60%", "60-70%", "70-80%", "80%+"))
  expect_equal(col(r$breakdowns$confidence, "games"), vec_int(2L, 0L, 2L, 2L))
  expect_equal(col(r$breakdowns$confidence, "accuracy"), vec_num(0.5, NA_real_, 0.5, 1))
  expect_equal(col(r$breakdowns$side, "label"), c("Home team forecast to win", "Away team forecast to win"))
  expect_equal(col(r$breakdowns$side, "games"), c(4L, 2L))
  expect_equal(col(r$breakdowns$side, "accuracy"), c(0.75, 0.5))
  expect_equal(col(r$breakdowns$team, "label"), c("C", "A", "D", "B"))
  expect_equal(col(r$breakdowns$period, "label"), c("P1", "P2"))
  expect_true(all(col(r$breakdowns$team, "smallSample")))
})

test_that("0.50 threshold predicts home and confidence rounding places boundaries in higher band", {
  p_vals <- vec_num(0.50, 0.30, 0.20, 0.40)
  won_vals <- vec_int(1L, 1L, 0L, 0L)
  rep_edge <- compute_classification_report(
    p_vals,
    won_vals,
    c("H1", "H2", "H3", "H4"),
    c("A1", "A2", "A3", "A4"),
    c("P1", "P1", "P1", "P1")
  )
  expect_equal(rep_edge$matrix$tp, 1L)
  expect_equal(col(rep_edge$breakdowns$confidence, "games"), vec_int(1L, 1L, 1L, 1L))
})

test_that("one-sided and empty inputs give unavailable, not zero", {
  h <- compute_classification_report(c(0.6, 0.7), c(1L, 0L), c("A", "A"), c("B", "B"), c("P1", "P1"))
  expect_true(is.na(h$metrics$precisionAwayForecast))
  expect_equal(h$metrics$specificity, 0)

  all_home_wins <- compute_classification_report(c(0.6, 0.4), c(1L, 1L), c("A", "A"), c("B", "B"), c("P1", "P1"))
  expect_true(is.na(all_home_wins$metrics$specificity))

  e <- compute_classification_report(numeric(), integer(), character(), character(), character())
  expect_equal(e$games, 0L)
  expect_equal(e$excluded, 0L)
  expect_true(all(is.na(unlist(e$metrics))))

  z <- compute_classification_report(c(0.6, 0.4), c(0L, 0L), c("A", "A"), c("B", "B"), c("P1", "P1"))
  expect_equal(z$metrics$f1, 0)
})

test_that("20 games is not a small sample and team sort places 20+ games before small samples", {
  s <- compute_classification_report(rep(0.6, 20), rep(1L, 20), rep("A", 20), rep("B", 20), rep("P1", 20))
  expect_false(s$breakdowns$period[[1]]$smallSample)
  expect_false(s$breakdowns$team[[1]]$smallSample)

  p <- c(rep(0.6, 20), 0.6, 0.6)
  w <- c(rep(1L, 20), 0L, 0L)
  ht <- c(rep("A", 20), "C", "C")
  at <- c(rep("B", 20), "D", "D")
  pd <- rep("P1", 22)
  mixed <- compute_classification_report(p, w, ht, at, pd)
  expect_equal(col(mixed$breakdowns$team, "label"), c("A", "B", "C", "D"))
  expect_equal(col(mixed$breakdowns$team, "smallSample"), c(FALSE, FALSE, TRUE, TRUE))
})

test_that("diagnostics_builder includes classification on calibration set and empty unavailable state", {
  unavail <- unavailable_wnba_diagnostics()
  expect_equal(unavail$classification$games, 0L)
  expect_true(all(is.na(unlist(unavail$classification$metrics))))

  # Unsorted seasons (2025 before 2024) should emit chronological period breakdown (2024, 2025)
  calib_df <- data.frame(
    season = vec_int(2025L, 2025L, 2024L, 2024L),
    game_date = as.Date(c("2025-07-02", "2025-06-01", "2024-08-01", "2024-06-15")),
    home_team = c("NY", "LV", "MIN", "SEA"),
    away_team = c("ATL", "CON", "PHX", "CHI"),
    .pred_Win = vec_num(0.72, 0.61, 0.35, 0.80),
    target_home_win = c("Win", "Loss", "Loss", "Win"),
    stringsAsFactors = FALSE
  )
  diag <- build_wnba_diagnostics(calib_df)
  expect_equal(diag$classification$games, 4L)
  expect_equal(diag$classification$metrics$accuracy, diag$overallAccuracy)
  expect_equal(col(diag$classification$breakdowns$period, "label"), c("2024", "2025"))

  # Missing home_team/away_team falls back to empty team breakdown without error
  minimal_df <- data.frame(.pred_Win = c(0.65, 0.40), target_home_win = c("Win", "Loss"), season = c(2025L, 2025L))
  diag_min <- build_wnba_diagnostics(minimal_df)
  expect_equal(diag_min$classification$games, 2L)
  expect_length(diag_min$classification$breakdowns$team, 0L)
})

test_that("build_live_forecast_diagnostics isolates RESOLVED non-synthetic rows chronologically", {
  empty_lf <- build_live_forecast_diagnostics(NULL)
  expect_equal(empty_lf$totalResolvedGames, 0L)
  expect_true(is.na(empty_lf$overallAccuracy))
  expect_equal(empty_lf$classification$games, 0L)

  log_df <- data.frame(
    game_id = paste0("g", 1:6),
    game_date = as.Date(c("2026-10-05", "2026-09-20", "2026-09-25", "2026-09-28", "2026-10-01", "2026-10-08")),
    home_team = c("NY", "MIN", "LV", "SEA", "ATL", "IND"),
    away_team = c("MIN", "NY", "PHX", "CHI", "CON", "DAL"),
    predicted_home_win_prob = vec_num(0.70, 0.60, 0.40, 0.80, 0.90, 0.75),
    actual_winner = c("NY", "MIN", "LV", "SEA", "CON", NA_character_),
    status = c("RESOLVED", "RESOLVED", "RESOLVED", "UNRESOLVABLE", "RESOLVED", "PENDING"),
    is_synthetic = c(FALSE, NA, FALSE, FALSE, TRUE, FALSE),
    stringsAsFactors = FALSE
  )
  lf <- build_live_forecast_diagnostics(log_df)
  expect_equal(lf$totalResolvedGames, 3L)
  expect_equal(lf$classification$games, 3L)
  expect_equal(lf$overallAccuracy, lf$classification$metrics$accuracy)
  # Chronological month labels: Sep 2026 before Oct 2026
  expect_equal(col(lf$classification$breakdowns$period, "label"), c("Sep 2026", "Oct 2026"))
  # Synthetic row (ATL vs CON) and UNRESOLVABLE (SEA vs CHI) and PENDING (IND vs DAL) excluded
  teams <- col(lf$classification$breakdowns$team, "label")
  expect_false("ATL" %in% teams)
  expect_false("SEA" %in% teams)
  expect_false("IND" %in% teams)
})

test_that("export_web_json section 4 exports separate calibration classification and liveForecast with zero NA strings", {
  old_skip <- Sys.getenv("WNBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
  Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
  on.exit({
    if (is.na(old_skip)) Sys.unsetenv("WNBA_SKIP_STAGE_AUTORUN") else Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = old_skip)
  }, add = TRUE)

  tmp_cache <- tempfile("wnba_cls_cache_")
  tmp_web <- tempfile("wnba_cls_web_")
  dir.create(tmp_cache, recursive = TRUE)
  dir.create(tmp_web, recursive = TRUE)
  on.exit(unlink(c(tmp_cache, tmp_web), recursive = TRUE), add = TRUE)

  # Minimal valid caches required by export_web_json()
  standings_df <- data.frame(
    Rank = 1:15,
    Team = unname(c(
      "Atlanta Dream", "Chicago Sky", "Connecticut Sun", "Dallas Wings",
      "Golden State Valkyries", "Indiana Fever", "Los Angeles Sparks",
      "Las Vegas Aces", "Minnesota Lynx", "New York Liberty",
      "Phoenix Mercury", "Portland Fire", "Seattle Storm",
      "Toronto Tempo", "Washington Mystics"
    )),
    Proj_Wins = rep(22, 15),
    Proj_Wins_SD = rep(3.0, 15),
    stringsAsFactors = FALSE
  )
  saveRDS(standings_df, file.path(tmp_cache, "projected_wnba_standings.rds"))

  rosters_df <- data.frame(
    player_id = paste0("p", 1:15),
    player_name = paste("Player", 1:15),
    team_abbreviation = c("ATL", "CHI", "CON", "DAL", "GS", "IND", "LA", "LV",
                          "MIN", "NY", "PHX", "POR", "SEA", "TOR", "WSH"),
    position = rep("G", 15),
    stringsAsFactors = FALSE
  )
  saveRDS(rosters_df, file.path(tmp_cache, "active_rosters_cache.rds"))

  calib_df <- data.frame(
    season = vec_int(2024L, 2024L, 2025L, 2025L),
    game_date = as.Date(c("2024-06-01", "2024-07-01", "2025-06-01", "2025-07-01")),
    home_team = c("NY", "LV", "MIN", "SEA"),
    away_team = c("ATL", "CON", "PHX", "CHI"),
    .pred_Win = vec_num(0.75, 0.30, 0.65, 0.80),
    target_home_win = c("Win", "Loss", "Win", "Loss"),
    stringsAsFactors = FALSE
  )
  saveRDS(calib_df, file.path(tmp_cache, "model_calibration_input.rds"))

  log_df <- data.frame(
    game_id = c("l1", "l2", "l3", "l4"),
    game_date = as.Date(c("2026-10-04", "2026-09-18", "2026-09-20", "2026-09-22")),
    home_team = c("NY", "MIN", "ATL", "IND"),
    away_team = c("MIN", "LV", "CON", "DAL"),
    predicted_home_win_prob = vec_num(0.72, 0.40, 0.95, 0.60),
    actual_winner = c("NY", "LV", "CON", "IND"),
    status = c("RESOLVED", "RESOLVED", "RESOLVED", "UNRESOLVABLE"),
    is_synthetic = c(FALSE, FALSE, TRUE, FALSE),
    stringsAsFactors = FALSE
  )
  saveRDS(log_df, file.path(tmp_cache, "prediction_accuracy_log.rds"))

  exp_env <- new.env(parent = globalenv())
  suppressMessages(source(file.path(.repo_root, "export_web_json.R"), local = exp_env))
  exp_env$CACHE_DIR <- tmp_cache
  exp_env$CACHE_RAPM_RATINGS <- file.path(tmp_cache, "missing_rapm.rds")
  exp_env$CACHE_PLAYER_PBP_FEATURES <- file.path(tmp_cache, "missing_pbp.rds")
  exp_env$CACHE_PLAYOFF_BRACKET_RESULTS <- file.path(tmp_cache, "missing_bracket.rds")
  exp_env$CACHE_FINALS_GAME_PREDICTIONS <- file.path(tmp_cache, "missing_finals.rds")
  exp_env$CACHE_FINALS_SERIES_BACKTEST <- file.path(tmp_cache, "missing_bt.rds")

  suppressMessages(suppressWarnings(exp_env$export_web_json(output_dir = tmp_web, sync_cache = FALSE)))

  diag_path <- file.path(tmp_web, "projections_diagnostics.json")
  raw_txt <- paste(readLines(diag_path, warn = FALSE), collapse = "\n")
  expect_false(grepl('"NA"', raw_txt, fixed = TRUE))

  diag <- jsonlite::fromJSON(raw_txt, simplifyVector = FALSE)
  expect_equal(diag$totalResolvedGames, 4L)
  expect_equal(diag$classification$games, 4L)
  expect_equal(diag$classification$metrics$accuracy, diag$overallAccuracy)
  expect_equal(col(diag$classification$breakdowns$period, "label"), c("2024", "2025"))

  # Live forecast block stays strictly separate (2 resolved non-synthetic rows, never 4 + 2 = 6)
  expect_equal(diag$liveForecast$totalResolvedGames, 2L)
  expect_equal(diag$liveForecast$classification$games, 2L)
  expect_equal(diag$liveForecast$overallAccuracy, diag$liveForecast$classification$metrics$accuracy)
  expect_equal(col(diag$liveForecast$classification$breakdowns$period, "label"), c("Sep 2026", "Oct 2026"))

  # Without prediction_accuracy_log.rds, liveForecast is a 0-game report with null overallAccuracy
  unlink(file.path(tmp_cache, "prediction_accuracy_log.rds"))
  suppressMessages(suppressWarnings(exp_env$export_web_json(output_dir = tmp_web, sync_cache = FALSE)))
  raw_no_log <- paste(readLines(diag_path, warn = FALSE), collapse = "\n")
  expect_false(grepl('"NA"', raw_no_log, fixed = TRUE))
  diag_no_log <- jsonlite::fromJSON(raw_no_log, simplifyVector = FALSE)
  expect_equal(diag_no_log$liveForecast$totalResolvedGames, 0L)
  expect_null(diag_no_log$liveForecast$overallAccuracy)
  expect_equal(diag_no_log$liveForecast$classification$games, 0L)
})

test_that("build_matchups_dataset attaches classification to each week and summary", {
  old_skip <- Sys.getenv("WNBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
  Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
  on.exit({
    if (is.na(old_skip)) Sys.unsetenv("WNBA_SKIP_STAGE_AUTORUN") else Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = old_skip)
  }, add = TRUE)

  tmp_dir <- tempfile("wnba_matchups_cls_")
  dir.create(tmp_dir, recursive = TRUE)
  on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)

  # Schedule: Week 1 (2026-05-08, ungraded) and Week 2 (2026-05-15..16, 3 games: 2 graded, 1 ungraded)
  sched_df <- data.frame(
    game_id = c(
      "101", "101",
      "201", "201",
      "202", "202",
      "203", "203"
    ),
    season = rep(2026L, 8),
    game_date = as.Date(c(
      "2026-05-08", "2026-05-08",
      "2026-05-15", "2026-05-15",
      "2026-05-16", "2026-05-16",
      "2026-05-17", "2026-05-17"
    )),
    season_type = rep(2L, 8),
    is_completed = rep(TRUE, 8),
    is_home = c(TRUE, FALSE, TRUE, FALSE, TRUE, FALSE, TRUE, FALSE),
    team_abbreviation = c("NY", "ATL", "MIN", "LV", "SEA", "CHI", "IND", "DAL"),
    opponent_team_abbreviation = c("ATL", "NY", "LV", "MIN", "CHI", "SEA", "DAL", "IND"),
    stringsAsFactors = FALSE
  )
  saveRDS(sched_df, file.path(tmp_dir, "sched.rds"))

  box_df <- data.frame(
    game_id = c("101", "201", "202", "203"),
    season = rep(2026L, 4),
    team_home_away = rep("home", 4),
    team_abbreviation = c("NY", "MIN", "SEA", "IND"),
    team_display_name = c("New York Liberty", "Minnesota Lynx", "Seattle Storm", "Indiana Fever"),
    team_score = vec_int(85L, 80L, 70L, 90L),
    opponent_team_score = vec_int(78L, 75L, 82L, 88L),
    stringsAsFactors = FALSE
  )
  # Add away rows to populate full team crosswalk
  box_away <- data.frame(
    game_id = c("101", "201", "202", "203"),
    season = rep(2026L, 4),
    team_home_away = rep("away", 4),
    team_abbreviation = c("ATL", "LV", "CHI", "DAL"),
    team_display_name = c("Atlanta Dream", "Las Vegas Aces", "Chicago Sky", "Dallas Wings"),
    team_score = vec_int(78L, 75L, 82L, 88L),
    opponent_team_score = vec_int(85L, 80L, 70L, 90L),
    stringsAsFactors = FALSE
  )
  saveRDS(rbind(box_df, box_away), file.path(tmp_dir, "box.rds"))

  pred_log <- data.frame(
    game_id = c("h1", "h2", "h_syn"),
    game_date = as.Date(c("2026-05-15", "2026-05-16", "2026-05-17")),
    home_team = c("MIN", "SEA", "IND"),
    away_team = c("LV", "CHI", "DAL"),
    predicted_home_win_prob = vec_num(0.70, 0.60, 0.90),
    predicted_margin = vec_num(5.0, 2.0, 12.0),
    predicted_winner = c("MIN", "SEA", "IND"),
    status = c("RESOLVED", "RESOLVED", "RESOLVED"),
    correct = c(TRUE, FALSE, TRUE),
    is_synthetic = c(FALSE, FALSE, TRUE),
    stringsAsFactors = FALSE
  )
  saveRDS(pred_log, file.path(tmp_dir, "pred_log.rds"))

  ratings_df <- data.frame(
    Team = c("New York Liberty", "Atlanta Dream", "Minnesota Lynx", "Las Vegas Aces",
             "Seattle Storm", "Chicago Sky", "Indiana Fever", "Dallas Wings"),
    Net_Rating = vec_num(6, 1, 5, 4, 2, -2, 3, -4),
    stringsAsFactors = FALSE
  )
  saveRDS(ratings_df, file.path(tmp_dir, "ratings.rds"))

  mu_env <- new.env(parent = globalenv())
  capture.output(source(file.path(.repo_root, "build_matchups_dataset.R"), local = mu_env))
  mu_env$CURRENT_SEASON <- 2026L
  mu_env$CACHE_WNBA_SCHEDULE <- file.path(tmp_dir, "sched.rds")
  mu_env$CACHE_TEAM_BOX <- file.path(tmp_dir, "box.rds")
  mu_env$MATCHUPS_PRED_LOG <- file.path(tmp_dir, "pred_log.rds")
  mu_env$MATCHUPS_RATINGS <- file.path(tmp_dir, "ratings.rds")
  mu_env$CACHE_MATCHUPS <- file.path(tmp_dir, "matchups_cache.rds")
  mu_env$WEB_JSON_MATCHUPS_SLATES <- file.path(tmp_dir, "matchups_slates.json")
  # Without this the build overwrites the tracked web/public/data/forecast_factors.json with fixture rows (WNBA#412).
  mu_env$WEB_JSON_FORECAST_FACTORS <- file.path(tmp_dir, "forecast_factors.json")

  capture.output(mu_env$build_matchups_dataset())

  raw_mu <- paste(readLines(file.path(tmp_dir, "matchups_slates.json"), warn = FALSE), collapse = "\n")
  expect_false(grepl('"NA"', raw_mu, fixed = TRUE))

  payload <- jsonlite::fromJSON(raw_mu, simplifyVector = FALSE)
  expect_length(payload$weeks, 2L)

  # Week 1: ungraded -> 0 games, null metrics, tp + tn == 0
  wk1 <- payload$weeks[[1]]
  expect_equal(wk1$graded_games, 0L)
  expect_equal(wk1$classification$games, 0L)
  expect_equal(wk1$classification$matrix$tp + wk1$classification$matrix$tn, 0L)
  expect_null(wk1$classification$metrics$accuracy)
  expect_null(wk1$classification$metrics$precision)

  # Week 2: 2 graded games (MIN won with p=0.70 -> TP; SEA lost with p=0.60 -> FP; synthetic IND dropped)
  wk2 <- payload$weeks[[2]]
  expect_equal(wk2$graded_games, 2L)
  expect_equal(wk2$classification$games, wk2$graded_games)
  expect_equal(wk2$classification$matrix$tp + wk2$classification$matrix$tn, wk2$correct_games)
  expect_equal(wk2$classification$matrix$tp, 1L)
  expect_equal(wk2$classification$matrix$fp, 1L)
  expect_equal(col(wk2$classification$breakdowns$period, "label"), "Week 2")

  # Summary matches all graded games across the season
  expect_equal(payload$summary$classification$games, payload$summary$graded_games)
  expect_equal(
    payload$summary$classification$matrix$tp + payload$summary$classification$matrix$tn,
    payload$summary$correct_games
  )
})

test_that("format_classification_line and notify_pipeline_ops format metrics alongside accuracy", {
  expect_equal(
    format_classification_line(r),
    "Forecast metrics (home wins): precision 75.0% | recall 75.0% | specificity 50.0% | F1 75.0%"
  )

  h <- compute_classification_report(c(0.6, 0.7), c(1L, 1L), c("A", "A"), c("B", "B"), c("P1", "P1"))
  expect_equal(
    format_classification_line(h),
    "Forecast metrics (home wins): precision 100.0% | recall 100.0% | specificity not available | F1 100.0%"
  )
  expect_null(format_classification_line(NULL))

  old_lib <- if (exists("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv(), inherits = FALSE)) {
    get("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
  } else NULL
  assign("NOTIFY_OPS_LIBRARY_ONLY", TRUE, envir = globalenv())
  on.exit({
    if (is.null(old_lib)) rm("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
    else assign("NOTIFY_OPS_LIBRARY_ONLY", old_lib, envir = globalenv())
  }, add = TRUE)

  ops_env <- new.env(parent = globalenv())
  source(file.path(.repo_root, "notify_pipeline_ops.R"), local = ops_env)

  gov_obj <- list(
    total_games = 6L,
    su_accuracy = 0.6667,
    rolling_su_accuracy = 0.6667,
    brier_score = 0.2100,
    brier_skill_score_tossup = 0.1600,
    log_loss = 0.6100,
    ece = 0.0500,
    classification = r
  )
  desc <- ops_env$build_health_description(gov_obj)
  expect_true(grepl("Straight-Up Accuracy:", desc, fixed = TRUE))
  expect_true(grepl(
    "Forecast metrics (home wins): precision 75.0% | recall 75.0% | specificity 50.0% | F1 75.0%",
    desc,
    fixed = TRUE
  ))

  gov_no_cls <- gov_obj
  gov_no_cls$classification <- NULL
  desc_no_cls <- ops_env$build_health_description(gov_no_cls)
  expect_false(grepl("Forecast metrics", desc_no_cls, fixed = TRUE))
})

test_that("accuracy_governance populates gov$classification in accuracy_governance.rds", {
  old_skip <- Sys.getenv("WNBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
  Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
  on.exit({
    if (is.na(old_skip)) Sys.unsetenv("WNBA_SKIP_STAGE_AUTORUN") else Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = old_skip)
  }, add = TRUE)

  tmp_cache <- tempfile("wnba_gov_cache_")
  dir.create(tmp_cache, recursive = TRUE)
  on.exit(unlink(tmp_cache, recursive = TRUE), add = TRUE)

  calib_df <- data.frame(
    season = vec_int(2024L, 2024L, 2025L, 2025L),
    game_date = as.Date(c("2024-06-01", "2024-07-01", "2025-06-01", "2025-07-01")),
    home_team = c("NY", "LV", "MIN", "SEA"),
    away_team = c("ATL", "CON", "PHX", "CHI"),
    .pred_Win = vec_num(0.75, 0.30, 0.65, 0.80),
    target_home_win = c("Win", "Loss", "Win", "Loss"),
    stringsAsFactors = FALSE
  )
  saveRDS(calib_df, file.path(tmp_cache, "model_calibration_input.rds"))

  gov_env <- new.env(parent = globalenv())
  source(file.path(.repo_root, "accuracy_governance.R"), local = gov_env)
  gov_env$CACHE_DIR <- tmp_cache

  gov <- NULL
  capture.output({
    gov <- gov_env$run_wnba_accuracy_governance()
  })
  expect_false(is.null(gov$classification))
  expect_equal(gov$classification$games, 4L)
  expect_equal(gov$classification$metrics$accuracy, gov$su_accuracy)

  saved <- readRDS(file.path(tmp_cache, "accuracy_governance.rds"))
  expect_false(is.null(saved$classification))
  expect_equal(saved$classification$games, 4L)
})
