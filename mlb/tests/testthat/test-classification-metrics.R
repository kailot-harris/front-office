library(testthat)

if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else {
    stop("Cannot locate project root", call. = FALSE)
  }
  setwd(proj_dir)
}

source("classification_metrics.R")
source("diagnostics_builder.R")

fx <- jsonlite::fromJSON("tests/fixtures/classification_fixture.json")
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

test_that("build_mlb_diagnostics attaches classification matching overallAccuracy and zero NA strings", {
  n <- 60L
  # Put May before Apr in row order to verify chronological %b %Y ordering
  dates <- c(rep("2026-05-10", 30L), rep("2026-04-10", 30L))
  elo_hist <- data.frame(
    game_date      = as.Date(dates),
    home_team_name = rep(c("Milwaukee Brewers", "Tampa Bay Rays", "Los Angeles Dodgers"), 20L),
    away_team_name = rep(c("Chicago Cubs", "Boston Red Sox", "San Diego Padres"), 20L),
    home_win_prob  = c(rep(0.62, 30L), rep(0.42, 30L)),
    home_won       = c(rep(1L, 22L), rep(0L, 8L), rep(0L, 18L), rep(1L, 12L)),
    stringsAsFactors = FALSE
  )

  d <- build_mlb_diagnostics(elo_hist)
  expect_false(is.null(d$classification))
  expect_equal(d$classification$games, n)
  expect_equal(d$classification$excluded, 0L)
  expect_equal(d$classification$metrics$accuracy, d$overallAccuracy)
  expect_equal(col(d$classification$breakdowns$period, "label"), c("Apr 2026", "May 2026"))
  expect_true(length(d$classification$breakdowns$team) == 6L)

  raw_json <- jsonlite::toJSON(d, auto_unbox = TRUE, na = "null")
  expect_false(grepl('"NA"', raw_json, fixed = TRUE))
})

test_that("build_mlb_diagnostics unavailable input gives 0-game classification and zero NA strings", {
  for (x in list(data.frame(), data.frame(home_win_prob = rep(0.6, 50), home_won = rep(1L, 50)))) {
    d <- build_mlb_diagnostics(x)
    expect_false(is.null(d$classification))
    expect_identical(d$classification$games, 0L)
    expect_identical(d$classification$excluded, 0L)
    expect_true(all(is.na(unlist(d$classification$metrics))))
    raw_json <- jsonlite::toJSON(d, auto_unbox = TRUE, na = "null")
    expect_false(grepl('"NA"', raw_json, fixed = TRUE))
  }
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

test_that("accuracy_governance attaches classification and notify_pipeline_ops appends classification line", {
  old_skip <- Sys.getenv("MLB_SKIP_STAGE_AUTORUN", unset = NA_character_)
  Sys.setenv(MLB_SKIP_STAGE_AUTORUN = "1")
  on.exit({
    if (is.na(old_skip)) Sys.unsetenv("MLB_SKIP_STAGE_AUTORUN") else Sys.setenv(MLB_SKIP_STAGE_AUTORUN = old_skip)
  }, add = TRUE)

  tmp_cache <- tempfile("mlb_cls_cache_")
  dir.create(file.path(tmp_cache, "ratings"), recursive = TRUE)
  on.exit(unlink(tmp_cache, recursive = TRUE), add = TRUE)

  elo_hist <- data.frame(
    game_date      = as.Date("2026-04-01") + 0:5,
    home_team_name = c("A", "C", "A", "B", "A", "D"),
    away_team_name = c("B", "D", "C", "D", "D", "A"),
    home_win_prob  = c(0.70, 0.55, 0.30, 0.15, 0.50, 0.80),
    home_won       = c(1L, 0L, 1L, 0L, 1L, 1L),
    stringsAsFactors = FALSE
  )
  hist_rds <- file.path(tmp_cache, "ratings", "mlb_elo_history.rds")
  out_rds <- file.path(tmp_cache, "accuracy_governance.rds")
  saveRDS(elo_hist, hist_rds)

  gov_env <- new.env(parent = globalenv())
  gov_env$CACHE_DIR <- tmp_cache
  source("accuracy_governance.R", local = gov_env)
  gov <- gov_env$run_mlb_accuracy_governance(history_file = hist_rds, out_rds = out_rds)
  expect_false(is.null(gov$classification))
  expect_equal(gov$classification$games, 6L)
  expect_equal(gov$classification$metrics$accuracy, gov$su_accuracy)

  rds_gov <- readRDS(out_rds)
  expect_false(is.null(rds_gov$classification))

  old_lib <- if (exists("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv(), inherits = FALSE)) {
    get("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
  } else NULL
  assign("NOTIFY_OPS_LIBRARY_ONLY", TRUE, envir = globalenv())
  on.exit({
    if (is.null(old_lib)) {
      rm("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
    } else {
      assign("NOTIFY_OPS_LIBRARY_ONLY", old_lib, envir = globalenv())
    }
  }, add = TRUE)

  ops_env <- new.env(parent = globalenv())
  source("notify_pipeline_ops.R", local = ops_env)

  desc <- ops_env$build_health_description(rds_gov)
  expect_true(grepl("Straight-Up Accuracy:", desc, fixed = TRUE))
  expect_true(grepl(
    "Forecast metrics (home wins): precision 75.0% | recall 75.0% | specificity 50.0% | F1 75.0%",
    desc,
    fixed = TRUE
  ))

  gov_no_cls <- rds_gov
  gov_no_cls$classification <- NULL
  desc_no_cls <- ops_env$build_health_description(gov_no_cls)
  expect_false(grepl("Forecast metrics", desc_no_cls, fixed = TRUE))
})
