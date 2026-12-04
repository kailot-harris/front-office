# ==============================================================================
# test_classification_metrics.R — Base-R unit, governance export, and ops alert
# tests for classification diagnostics (runs cleanly in Rscript without testthat)
# ==============================================================================

.repo_root <- if (file.exists("accuracy_governance.R")) "." else ".."

source(file.path(.repo_root, "classification_metrics.R"))
fx <- jsonlite::fromJSON(file.path(.repo_root, "tests/fixtures/classification_fixture.json"))
r <- compute_classification_report(fx$p_home, fx$home_won, fx$home_team, fx$away_team, fx$period)

col <- function(rows, k) unlist(lapply(rows, `[[`, k))
vec_num <- function(...) as.numeric(unlist(list(...)))
vec_int <- function(...) as.integer(unlist(list(...)))
near_eq <- function(a, b, tol = 1e-6) !is.na(a) && !is.na(b) && abs(a - b) <= tol

n_checks <- 0L
n_fail <- 0L
ok <- function(desc, expr) {
  n_checks <<- n_checks + 1L
  if (isTRUE(expr)) {
    cat(sprintf("  PASS  %s\n", desc))
  } else {
    n_fail <<- n_fail + 1L
    cat(sprintf("  FAIL  %s\n", desc))
  }
}

cat("\n== 1. Shared 7-row fixture matrix, metrics, and breakdowns ==\n")
ok("fixture games == 6L and excluded == 1L", identical(r$games, 6L) && identical(r$excluded, 1L))
ok("fixture confusion matrix matches tp=3 fp=1 fn=1 tn=1",
   identical(r$matrix$tp, 3L) &&
     identical(r$matrix$fp, 1L) &&
     identical(r$matrix$fn, 1L) &&
     identical(r$matrix$tn, 1L))
ok("fixture metrics match hand counts",
   near_eq(r$metrics$accuracy, 0.6667) &&
     near_eq(r$metrics$precision, 0.75) &&
     near_eq(r$metrics$recall, 0.75) &&
     near_eq(r$metrics$specificity, 0.5) &&
     near_eq(r$metrics$f1, 0.75) &&
     near_eq(r$metrics$precisionAwayForecast, 0.5))

ok("confidence breakdown labels and counts match fixture",
   identical(col(r$breakdowns$confidence, "label"), c("50-60%", "60-70%", "70-80%", "80%+")) &&
     identical(as.integer(col(r$breakdowns$confidence, "games")), vec_int(2L, 0L, 2L, 2L)) &&
     identical(as.numeric(col(r$breakdowns$confidence, "accuracy")), vec_num(0.5, NA_real_, 0.5, 1)))

ok("side breakdown labels, counts, and accuracies match fixture",
   identical(col(r$breakdowns$side, "label"), c("Home team forecast to win", "Away team forecast to win")) &&
     identical(as.integer(col(r$breakdowns$side, "games")), c(4L, 2L)) &&
     identical(as.numeric(col(r$breakdowns$side, "accuracy")), c(0.75, 0.5)))

ok("team breakdown sorted small-sample ascending accuracy then games/label",
   identical(col(r$breakdowns$team, "label"), c("C", "A", "D", "B")) &&
     all(col(r$breakdowns$team, "smallSample")))

ok("period breakdown preserves first-appearance order",
   identical(col(r$breakdowns$period, "label"), c("P1", "P2")))

cat("\n== 2. Threshold edges, missing/one-sided metrics, and smallSample ==\n")
p_vals <- vec_num(0.50, 0.30, 0.20, 0.40)
won_vals <- vec_int(1L, 1L, 0L, 0L)
rep_edge <- compute_classification_report(
  p_vals,
  won_vals,
  c("H1", "H2", "H3", "H4"),
  c("A1", "A2", "A3", "A4"),
  c("P1", "P1", "P1", "P1")
)
ok("0.50 threshold predicts home and confidence rounding places 0.60/0.70/0.80 in higher bands",
   identical(rep_edge$matrix$tp, 1L) &&
     identical(as.integer(col(rep_edge$breakdowns$confidence, "games")), vec_int(1L, 1L, 1L, 1L)))

h <- compute_classification_report(c(0.6, 0.7), c(1L, 0L), c("A", "A"), c("B", "B"), c("P1", "P1"))
ok("one-sided home forecasts leave precisionAwayForecast NA and specificity 0",
   is.na(h$metrics$precisionAwayForecast) && near_eq(h$metrics$specificity, 0))

all_home_wins <- compute_classification_report(c(0.6, 0.4), c(1L, 1L), c("A", "A"), c("B", "B"), c("P1", "P1"))
ok("zero actual away wins leaves specificity NA", is.na(all_home_wins$metrics$specificity))

e <- compute_classification_report(numeric(), integer(), character(), character(), character())
ok("empty input gives 0 games, 0 excluded, and all NA metrics",
   identical(e$games, 0L) && identical(e$excluded, 0L) && all(is.na(unlist(e$metrics))))

z <- compute_classification_report(c(0.6, 0.4), c(0L, 0L), c("A", "A"), c("B", "B"), c("P1", "P1"))
ok("zero TP with FP > 0 gives f1 = 0, not NA", near_eq(z$metrics$f1, 0))

s <- compute_classification_report(rep(0.6, 20), rep(1L, 20), rep("A", 20), rep("B", 20), rep("P1", 20))
ok("20 games is not flagged smallSample",
   !isTRUE(s$breakdowns$period[[1]]$smallSample) && !isTRUE(s$breakdowns$team[[1]]$smallSample))

p_mix <- c(rep(0.6, 20), 0.6, 0.6)
w_mix <- c(rep(1L, 20), 0L, 0L)
ht_mix <- c(rep("A", 20), "C", "C")
at_mix <- c(rep("B", 20), "D", "D")
pd_mix <- rep("P1", 22)
mixed <- compute_classification_report(p_mix, w_mix, ht_mix, at_mix, pd_mix)
ok("team breakdown places 20+ game groups before small samples",
   identical(col(mixed$breakdowns$team, "label"), c("A", "B", "C", "D")) &&
     identical(as.logical(col(mixed$breakdowns$team, "smallSample")), c(FALSE, FALSE, TRUE, TRUE)))

cat("\n== 3. accuracy_governance.R export & BACKTEST_PREWEEK isolation ==\n")
old_skip <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")

gov_env <- new.env(parent = globalenv())
source(file.path(.repo_root, "accuracy_governance.R"), local = gov_env)

mk_log <- function(n, src, prob, home_wins, dates, season) {
  actual <- ifelse(seq_len(n) <= home_wins, "BOS", "MIA")
  data.frame(
    game_id = paste0(src, "_", seq_len(n)),
    game_date = as.Date(dates),
    season = rep(as.integer(season), n),
    home_team = rep("BOS", n),
    away_team = rep("MIA", n),
    prediction_timestamp = as.POSIXct("2026-10-20 08:00:00"),
    predicted_home_win_prob = rep(prob, n),
    actual_winner = actual,
    status = rep("RESOLVED", n),
    log_source = rep(src, n),
    stringsAsFactors = FALSE
  )
}

gen_dates <- c("2026-11-05", "2026-11-02", "2026-10-28", "2026-10-25", "2026-10-22")
bt_2025 <- mk_log(4L, "BACKTEST_SEEDED", 0.75, 3L, as.Date("2025-01-10") + 0:3, 2025L)
bt_2024 <- mk_log(4L, "BACKTEST_SEEDED", 0.75, 3L, as.Date("2024-01-10") + 0:3, 2024L)
log_df <- rbind(
  mk_log(5L, "LOGGED_PREGAME", 0.80, 4L, gen_dates, 2027L),
  mk_log(3L, "BACKTEST_PREWEEK", 0.95, 0L, as.Date("2026-10-20") + 0:2, 2027L),
  bt_2025,
  bt_2024
)

tmp_dir <- tempfile("cls_gov_")
dir.create(tmp_dir, recursive = TRUE)
tmp_rds <- file.path(tmp_dir, "accuracy_governance.rds")

capture.output({
  gov_res <- gov_env$run_nba_accuracy_governance(
    log_df = log_df,
    out_rds = tmp_rds,
    web_data_dir = tmp_dir,
    persist = TRUE
  )
})

raw_txt <- paste(readLines(file.path(tmp_dir, "projections_diagnostics.json"), warn = FALSE), collapse = "\n")
ok("exported diagnostics JSON contains zero NA strings", !grepl('"NA"', raw_txt, fixed = TRUE))

diag <- jsonlite::fromJSON(raw_txt, simplifyVector = FALSE)
ok("classification present on headline, genuineForecast, and historicalBacktest with matching games and isolated BACKTEST_PREWEEK",
   !is.null(diag$classification) &&
     !is.null(diag$genuineForecast$classification) &&
     !is.null(diag$historicalBacktest$classification) &&
     identical(as.integer(diag$genuineForecast$classification$games), 5L) &&
     identical(as.integer(diag$classification$games), 5L) &&
     identical(as.integer(diag$historicalBacktest$classification$games), 8L))

ok("classification metrics$accuracy equals overallAccuracy on all blocks",
   near_eq(diag$classification$metrics$accuracy, diag$overallAccuracy) &&
     near_eq(diag$genuineForecast$classification$metrics$accuracy, diag$genuineForecast$overallAccuracy) &&
     near_eq(diag$historicalBacktest$classification$metrics$accuracy, diag$historicalBacktest$overallAccuracy))

gen_periods <- unlist(lapply(diag$genuineForecast$classification$breakdowns$period, `[[`, "label"))
bt_periods <- unlist(lapply(diag$historicalBacktest$classification$breakdowns$period, `[[`, "label"))
ok("periods sorted chronologically (Oct/Nov 2026 and 2024/2025)",
   identical(gen_periods, c("Oct 2026", "Nov 2026")) &&
     identical(bt_periods, c("2024", "2025")))

rds_gov <- readRDS(tmp_rds)
ok("accuracy_governance.rds carries classification for notify_pipeline_ops.R",
   !is.null(rds_gov$classification) && identical(as.integer(rds_gov$classification$games), 5L))

unlink(tmp_dir, recursive = TRUE)
if (is.na(old_skip)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN") else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old_skip)

cat("\n== 4. format_classification_line & notify_pipeline_ops.R ==\n")
ok("format_classification_line formats fixture percentages",
   identical(
     format_classification_line(r),
     "Forecast metrics (home wins): precision 75.0% | recall 75.0% | specificity 50.0% | F1 75.0%"
   ))
ok("format_classification_line prints not available for NA metrics",
   identical(
     format_classification_line(compute_classification_report(c(0.6, 0.7), c(1L, 1L), c("A", "A"), c("B", "B"), c("P1", "P1"))),
     "Forecast metrics (home wins): precision 100.0% | recall 100.0% | specificity not available | F1 100.0%"
   ))
ok("format_classification_line returns NULL for NULL input", is.null(format_classification_line(NULL)))

old_lib <- if (exists("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv(), inherits = FALSE)) {
  get("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv())
} else NULL
assign("NOTIFY_OPS_LIBRARY_ONLY", TRUE, envir = globalenv())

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
gov_no_cls <- gov_obj
gov_no_cls$classification <- NULL
desc_no_cls <- ops_env$build_health_description(gov_no_cls)

ok("notify_pipeline_ops build_health_description appends classification line only when present",
   grepl("Straight-Up Accuracy:", desc, fixed = TRUE) &&
     grepl("Forecast metrics (home wins): precision 75.0% | recall 75.0% | specificity 50.0% | F1 75.0%", desc, fixed = TRUE) &&
     !grepl("Forecast metrics", desc_no_cls, fixed = TRUE))

if (is.null(old_lib)) rm("NOTIFY_OPS_LIBRARY_ONLY", envir = globalenv()) else assign("NOTIFY_OPS_LIBRARY_ONLY", old_lib, envir = globalenv())

cat(sprintf("\n%d checks, %d failure(s)\n", n_checks, n_fail))
if (n_fail > 0L) quit(status = 1L)
