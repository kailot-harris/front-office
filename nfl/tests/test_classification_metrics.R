library(testthat)

.repo_root <- if (file.exists("classification_metrics.R")) "." else ".."

source(file.path(.repo_root, "classification_metrics.R"))
fx <- jsonlite::fromJSON(file.path(.repo_root, "tests/fixtures/classification_fixture.json"))
r <- compute_classification_report(fx$p_home, fx$home_won, fx$home_team, fx$away_team, fx$period)
col <- function(rows, k) unlist(lapply(rows, `[[`, k))

test_that("matrix and metrics match the hand count", {
  expect_equal(c(r$games, r$excluded), c(6L, 1L))
  expect_equal(unlist(r$matrix), c(tp = 3L, fp = 1L, fn = 1L, tn = 1L))
  expect_equal(
    unlist(r$metrics),
    c(
      accuracy = 0.6667,
      precision = 0.75,
      recall = 0.75,
      specificity = 0.5,
      f1 = 0.75,
      precisionAwayForecast = 0.5
    )
  )
})

test_that("breakdowns match the hand count", {
  expect_equal(col(r$breakdowns$confidence, "label"), c("50-60%", "60-70%", "70-80%", "80%+"))
  expect_equal(col(r$breakdowns$confidence, "games"), c(2L, 0L, 2L, 2L))
  expect_equal(col(r$breakdowns$confidence, "accuracy"), c(0.5, NA_real_, 0.5, 1))
  expect_equal(col(r$breakdowns$side, "label"), c("Home team forecast to win", "Away team forecast to win"))
  expect_equal(col(r$breakdowns$side, "games"), c(4L, 2L))
  expect_equal(col(r$breakdowns$side, "accuracy"), c(0.75, 0.5))
  expect_equal(col(r$breakdowns$team, "label"), c("C", "A", "D", "B"))
  expect_equal(col(r$breakdowns$period, "label"), c("P1", "P2"))
  expect_true(all(col(r$breakdowns$team, "smallSample")))
})

test_that("0.50 threshold predicts home and confidence rounding places boundaries in higher band", {
  p_vals <- c(0.50, 0.30, 0.20, 0.40)
  won_vals <- c(1L, 1L, 0L, 0L)
  rep_edge <- compute_classification_report(
    p_vals,
    won_vals,
    c("H1", "H2", "H3", "H4"),
    c("A1", "A2", "A3", "A4"),
    c("P1", "P1", "P1", "P1")
  )
  expect_equal(rep_edge$matrix$tp, 1L)
  expect_equal(col(rep_edge$breakdowns$confidence, "games"), c(1L, 1L, 1L, 1L))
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

.load_exporter_env <- function(tmp_dir) {
  old_wd <- getwd()
  old_proj <- Sys.getenv("NFL_PROJECT_DIR", unset = NA_character_)
  Sys.setenv(NFL_PROJECT_DIR = tmp_dir)
  setwd(.repo_root)
  on.exit({
    setwd(old_wd)
    if (is.na(old_proj)) Sys.unsetenv("NFL_PROJECT_DIR") else Sys.setenv(NFL_PROJECT_DIR = old_proj)
  }, add = TRUE)

  exp_env <- new.env(parent = globalenv())
  source("export_web_datasets.R", local = exp_env)
  exp_env
}

test_that("export_web_datasets attaches classification only inside genuine_pregame and historical_backtest", {
  tmp_dir <- tempfile("nfl_cls_exp_")
  dir.create(tmp_dir, recursive = TRUE)
  on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)

  exp_env <- .load_exporter_env(tmp_dir)

  # Out-of-order weeks + tie in backtest + pending ungraded row
  pred_df <- data.frame(
    game_id = c("g1", "g2", "g3", "b1", "b2", "b3", "p1"),
    week = c(12L, 10L, 10L, 5L, 1L, 5L, 13L),
    home_team = c("KC", "BUF", "PHI", "WAS", "SF", "DAL", "DET"),
    away_team = c("LV", "MIA", "DAL", "NYG", "ARI", "PHI", "GB"),
    log_source = c(
      "LOGGED_PREGAME", "LOGGED_PREGAME", "LOGGED_PREGAME",
      "BACKTEST_PREWEEK", "BACKTEST_PREWEEK", "BACKTEST_PREWEEK",
      "LOGGED_PREGAME"
    ),
    home_win_prob = c(0.75, 0.60, 0.40, 0.47, 0.80, 0.30, 0.65),
    home_score = c(28L, 20L, 17L, 27L, 31L, 14L, NA_integer_),
    away_score = c(17L, 24L, 21L, 27L, 10L, 24L, NA_integer_),
    prediction_correct = c(TRUE, FALSE, TRUE, FALSE, TRUE, TRUE, NA),
    brier_score = c(0.0625, 0.36, 0.16, 0.2209, 0.04, 0.09, NA_real_),
    stringsAsFactors = FALSE
  )

  blocks <- exp_env$build_prediction_track_record_blocks(pred_df)
  diag_payload <- list(
    overall_accuracy = 62.0,
    genuine_pregame = blocks$genuine_pregame,
    historical_backtest = blocks$historical_backtest
  )

  raw_txt <- as.character(jsonlite::toJSON(
    diag_payload, pretty = TRUE, auto_unbox = TRUE, null = "null", na = "null", digits = 4
  ))
  expect_false(grepl('"NA"', raw_txt, fixed = TRUE))

  parsed <- jsonlite::fromJSON(raw_txt, simplifyVector = FALSE)
  expect_null(parsed$classification)
  expect_false(is.null(parsed$genuine_pregame$classification))
  expect_false(is.null(parsed$historical_backtest$classification))

  gen_cls <- parsed$genuine_pregame$classification
  bt_cls <- parsed$historical_backtest$classification

  # n_games counts graded games; the tie b1 is only in classification$excluded (#460).
  expect_equal(gen_cls$games, parsed$genuine_pregame$n_games)
  expect_equal(bt_cls$games, parsed$historical_backtest$n_games)
  expect_equal(parsed$historical_backtest$n_games, 2L)
  expect_equal(parsed$historical_backtest$accuracy, 100)
  expect_equal(parsed$historical_backtest$brier, 0.065)
  expect_equal(parsed$historical_backtest$logloss, 0.2899)
  expect_equal(round(bt_cls$metrics$accuracy * 100, 1), parsed$historical_backtest$accuracy)
  expect_equal(gen_cls$excluded, 0L)
  expect_equal(bt_cls$excluded, 1L)
  expect_equal(round(gen_cls$metrics$accuracy * 100, 1), parsed$genuine_pregame$accuracy)

  # Ascending week order for periods
  expect_equal(col(gen_cls$breakdowns$period, "label"), c("Week 10", "Week 12"))
  expect_equal(col(bt_cls$breakdowns$period, "label"), c("Week 1", "Week 5"))

  # Empty block and NULL pred_log_df still include 0-game classification with null metrics
  empty_blocks <- exp_env$build_prediction_track_record_blocks(NULL)
  empty_txt <- as.character(jsonlite::toJSON(
    empty_blocks, pretty = TRUE, auto_unbox = TRUE, null = "null", na = "null", digits = 4
  ))
  expect_false(grepl('"NA"', empty_txt, fixed = TRUE))
  empty_parsed <- jsonlite::fromJSON(empty_txt, simplifyVector = FALSE)
  expect_equal(empty_parsed$genuine_pregame$n_games, 0L)
  expect_equal(empty_parsed$genuine_pregame$classification$games, 0L)
  expect_equal(empty_parsed$genuine_pregame$classification$excluded, 0L)
  expect_null(empty_parsed$genuine_pregame$classification$metrics$accuracy)
  expect_equal(empty_parsed$historical_backtest$n_games, 0L)
  expect_equal(empty_parsed$historical_backtest$classification$games, 0L)
  expect_null(empty_parsed$historical_backtest$classification$metrics$precision)
})

test_that("a tied genuine forecast is ungraded in the exporter, whatever the log stored for it (#460)", {
  tmp_dir <- tempfile("nfl_cls_tie_")
  dir.create(tmp_dir, recursive = TRUE)
  on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)
  exp_env <- .load_exporter_env(tmp_dir)

  row <- function(id, p, hs, as_, ok, brier) data.frame(
    game_id = id, week = 15L, home_team = "PIT", away_team = "BAL", log_source = "LOGGED_PREGAME",
    home_win_prob = p, home_score = hs, away_score = as_, prediction_correct = ok,
    brier_score = brier, stringsAsFactors = FALSE)
  played <- rbind(row("a", 0.7, 24L, 10L, TRUE, 0.09), row("b", 0.6, 10L, 24L, FALSE, 0.36))
  without <- exp_env$build_prediction_track_record_blocks(played)$genuine_pregame
  for (tie in list(row("t", 0.656, 13L, 13L, NA, NA_real_), row("t", 0.656, 13L, 13L, FALSE, 0.0243))) {
    with_tie <- exp_env$build_prediction_track_record_blocks(rbind(played, tie))$genuine_pregame
    f <- c("n_games", "accuracy", "brier", "logloss")
    expect_equal(with_tie[f], without[f])
    expect_equal(with_tie$n_games, 2L)
    expect_equal(with_tie$classification$excluded, 1L)
  }
  # Only a tie so far: no graded games, metrics null, the tie still counted.
  only <- exp_env$build_prediction_track_record_blocks(row("t", 0.656, 13L, 13L, NA, NA_real_))$genuine_pregame
  expect_equal(only$n_games, 0L)
  expect_null(only$accuracy)
  expect_equal(only$classification$excluded, 1L)

  g <- exp_env$grade_matchup_result
  expect_null(g(13L, 13L, "Pittsburgh Steelers", "Baltimore Ravens", 5.1, "Pittsburgh Steelers")$actual_winner)
  expect_null(g(13L, 13L, "Pittsburgh Steelers", "Baltimore Ravens", 5.1, "Pittsburgh Steelers")$prediction_correct)
  # A missing score is ungraded, not an error.
  expect_equal(g(NA_integer_, 13L, "H", "A", 5.1, "H"), list(actual_winner = NULL, prediction_correct = NULL))
  expect_equal(g(20L, 13L, "H", "A", 5.1, "H"), list(actual_winner = "H", prediction_correct = TRUE))
  expect_equal(g(13L, 20L, "H", "A", 5.1, "H"), list(actual_winner = "A", prediction_correct = FALSE))
  expect_equal(g(13L, 20L, "H", "A", NULL, "A"), list(actual_winner = "A", prediction_correct = TRUE))
})

test_that("fixture prediction_accuracy_log grades every game but the tie", {
  fixture_rds <- file.path(.repo_root, "tests/fixtures/prediction_accuracy_log_fixture.rds")
  skip_if_not(file.exists(fixture_rds), "prediction_accuracy_log_fixture.rds not present")

  tmp_dir <- tempfile("nfl_cls_fixrds_")
  dir.create(tmp_dir, recursive = TRUE)
  on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)
  exp_env <- .load_exporter_env(tmp_dir)

  pred_log <- readRDS(fixture_rds)
  blocks <- exp_env$build_prediction_track_record_blocks(pred_log)

  expect_equal(blocks$genuine_pregame$n_games, 0L)
  expect_equal(blocks$genuine_pregame$classification$games, 0L)

  bt <- blocks$historical_backtest
  expect_equal(bt$n_games, 148L)
  expect_equal(bt$classification$games, 148L)
  expect_equal(bt$classification$excluded, 1L)
  expect_equal(bt$classification$games, bt$n_games)
  expect_equal(
    col(bt$classification$breakdowns$period, "label"),
    sprintf("Week %d", 1:10)
  )
})

test_that("format_classification_line formats metrics and handles NA or NULL", {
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
})

test_that("accuracy_governance and notify_pipeline_ops use genuine pre-game block for classification line", {
  old_skip <- Sys.getenv("NFL_SKIP_STAGE_AUTORUN", unset = NA_character_)
  Sys.setenv(NFL_SKIP_STAGE_AUTORUN = "1")
  old_lib <- if (exists("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv(), inherits = FALSE)) {
    get("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
  } else NULL
  assign("NOTIFY_OPS_LIBRARY_ONLY", TRUE, envir = globalenv())
  on.exit({
    if (is.na(old_skip)) Sys.unsetenv("NFL_SKIP_STAGE_AUTORUN") else Sys.setenv(NFL_SKIP_STAGE_AUTORUN = old_skip)
    if (is.null(old_lib)) {
      rm("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
    } else {
      assign("NOTIFY_OPS_LIBRARY_ONLY", old_lib, envir = globalenv())
    }
  }, add = TRUE)

  tmp_cache <- tempfile("nfl_ops_cache_")
  dir.create(tmp_cache, recursive = TRUE)
  on.exit(unlink(tmp_cache, recursive = TRUE), add = TRUE)

  # Accuracy governance computes gov$classification from LOGGED_PREGAME rows only
  gov_env <- new.env(parent = globalenv())
  old_wd <- getwd()
  setwd(.repo_root)
  on.exit(setwd(old_wd), add = TRUE)
  source("accuracy_governance.R", local = gov_env)
  gov_env$CACHE_DIR <- tmp_cache
  gov_env$CACHE_ACCURACY_HISTORY <- file.path(tmp_cache, "accuracy_history.rds")

  acc_hist <- list(
    newly_graded_games = list(
      data.frame(
        # Two ties, both left out (NFL_analytics#460): one already without a winner, one
        # still credited to the away team, as in a history not corrected yet.
        game_key = c("2026|10|Miami Dolphins|Buffalo Bills", "2026|10|Las Vegas Raiders|Kansas City Chiefs",
                     "2026|10|NYG|WAS", "2026|10|Baltimore Ravens|Pittsburgh Steelers"),
        predicted_win_prob = c(0.7, 0.8, 0.9, 0.6),
        actual_winner = c("Buffalo Bills", "Kansas City Chiefs", NA, "Baltimore Ravens"),
        stringsAsFactors = FALSE
      )
    )
  )
  saveRDS(acc_hist, gov_env$CACHE_ACCURACY_HISTORY)
  gov_env$CACHE_SCHEDULES <- file.path(tmp_cache, "schedules.rds")
  saveRDS(data.frame(game_id = c("2026_10_BAL_PIT", "2026_10_MIA_BUF", "2026_10_LV_KC", "2026_01_ARI_SF"),
                     game_type = "REG", season = 2026L, week = c(10L, 10L, 10L, 1L),
                     away_team = c("BAL", "MIA", "LV", "ARI"), home_team = c("PIT", "BUF", "KC", "SF"),
                     home_score = c(13L, NA, NA, NA), away_score = c(13L, NA, NA, NA)), gov_env$CACHE_SCHEDULES)

  pred_log <- data.frame(
    game_id = c("2026_10_MIA_BUF", "2026_10_LV_KC", "2026_01_ARI_SF"),
    week = c(10L, 10L, 1L),
    home_team = c("BUF", "KC", "SF"),
    away_team = c("MIA", "LV", "ARI"),
    log_source = c("LOGGED_PREGAME", "LOGGED_PREGAME", "BACKTEST_PREWEEK"),
    home_win_prob = c(0.7, 0.4, 0.9),
    home_score = c(24L, 17L, 10L),
    away_score = c(17L, 20L, 24L),
    stringsAsFactors = FALSE
  )
  capture.output({
    gov_res <- gov_env$run_nfl_accuracy_governance(log_df = pred_log)
  })
  expect_equal(gov_res$total_games, 2L)
  expect_equal(gov_res$su_accuracy, 1)
  expect_equal(gov_res$brier_score, mean(c(0.3, 0.2)^2))
  expect_false(is.null(gov_res$classification))
  expect_equal(gov_res$classification$games, 2L)
  expect_equal(gov_res$classification$matrix$tp, 1L)
  expect_equal(gov_res$classification$matrix$tn, 1L)

  # Notification dispatcher includes classification line beside Straight-Up Accuracy
  ops_env <- new.env(parent = globalenv())
  source("notify_pipeline_ops.R", local = ops_env)
  ops_env$CACHE_DIR <- tmp_cache

  desc <- ops_env$build_health_description(gov_res)
  expect_true(grepl("Straight-Up Accuracy:", desc, fixed = TRUE))
  expect_true(grepl(
    "Forecast metrics (home wins): precision 100.0% | recall 100.0% | specificity 100.0% | F1 100.0%",
    desc,
    fixed = TRUE
  ))

  gov_no_cls <- gov_res
  gov_no_cls$classification <- NULL
  desc_no_cls <- ops_env$build_health_description(gov_no_cls)
  expect_false(grepl("Forecast metrics", desc_no_cls, fixed = TRUE))

  # Helper ignores BACKTEST_PREWEEK rows when extracting genuine classification from log
  gen_cls <- ops_env$.genuine_classification_from_log(pred_log)
  expect_equal(gen_cls$games, 2L)
})
