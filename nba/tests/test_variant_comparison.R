# ==============================================================================
# test_variant_comparison.R — Base-R unit tests for variant_comparison.R
# (runs cleanly in Rscript without testthat, matching NBA CI's run-tests.R)
# ==============================================================================

.repo_root <- if (file.exists("variant_comparison.R")) {
  normalizePath(".", winslash = "/")
} else if (file.exists("../variant_comparison.R")) {
  normalizePath("..", winslash = "/")
} else {
  stop("Cannot locate project root", call. = FALSE)
}

source(file.path(.repo_root, "classification_metrics.R"))
source(file.path(.repo_root, "variant_comparison.R"))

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

assert_error <- function(expr, pattern) {
  res <- tryCatch(
    {
      force(expr)
      list(errored = FALSE, msg = "")
    },
    error = function(e) list(errored = TRUE, msg = conditionMessage(e))
  )
  res$errored && grepl(pattern, res$msg, fixed = FALSE)
}

fx <- jsonlite::fromJSON(file.path(.repo_root, "tests", "fixtures", "variant_comparison_fixture.json"))
prod_meta <- list(id = "prod", name = "Production", family = NULL)
pop_meta <- list(id = "pop", label = "Fixture", note = NA_character_)
variant_of <- function(rows, provenance = "component_signal") {
  list(id = "v1", name = "Variant one", family = NULL, provenance = provenance,
       game_id = rows$game_id, p_home = rows$p_home)
}
run_fx <- function(v_rows = fx$variant, provenance = "component_signal") {
  compute_variant_comparison(list(variant_of(v_rows, provenance)), fx$production, pop_meta, prod_meta)
}

cat("\n== 1. Wilson interval ==\n")
w46 <- wilson_interval(4, 6)
w36 <- wilson_interval(3, 6)
w55 <- wilson_interval(5, 5)
ok("wilson_interval(4, 6) matches 0.3 / 0.9032",
   near_eq(w46$low, 0.3) && near_eq(w46$high, 0.9032))
ok("wilson_interval(3, 6) matches 0.1876 / 0.8124",
   near_eq(w36$low, 0.1876) && near_eq(w36$high, 0.8124))
ok("wilson_interval(5, 5) matches 0.5655 / 1",
   near_eq(w55$low, 0.5655) && near_eq(w55$high, 1))
ok("wilson_interval(0, 0) returns NA", identical(wilson_interval(0, 0), NA))
ok("wilson_interval(7, 6) errors loudly",
   assert_error(wilson_interval(7, 6), "correct must be between 0 and n"))

cat("\n== 2. compute_variant_comparison() on shared fixture ==\n")
pop <- run_fx()
p <- pop$variants[[1]]
ok("population has 6 games and 2 variants", identical(pop$games, 6L) && length(pop$variants) == 2L)
ok("production row is first and matches hand count",
   identical(p$provenance, "production") &&
     identical(p$classification$matrix$tp, 3L) &&
     identical(p$classification$matrix$fp, 1L) &&
     identical(p$classification$matrix$fn, 1L) &&
     identical(p$classification$matrix$tn, 1L) &&
     near_eq(p$classification$metrics$accuracy, 0.6667) &&
     identical(p$accuracyInterval, wilson_interval(4, 6)))

v <- pop$variants[[2]]
ok("variant is aligned by game id and p=0.5 grades as home forecast",
   identical(v$id, "v1") &&
     identical(v$provenance, "component_signal") &&
     is.na(v$family) &&
     identical(v$classification$matrix$tp, 2L) &&
     identical(v$classification$matrix$fp, 1L) &&
     identical(v$classification$matrix$fn, 2L) &&
     identical(v$classification$matrix$tn, 1L) &&
     near_eq(v$classification$metrics$accuracy, 0.5) &&
     identical(v$accuracyInterval, wilson_interval(3, 6)) &&
     identical(v$classification$games, 6L))

shifted <- fx$variant
shifted$game_id[1] <- "g7"
dup <- fx$variant
dup$game_id[1] <- "g5"
ok("variant with shifted game id stops the build",
   assert_error(run_fx(shifted), "not graded on the production games"))
ok("variant with missing row stops the build",
   assert_error(run_fx(fx$variant[1:5, ]), "not graded on the production games"))
ok("variant with duplicate game id stops the build",
   assert_error(run_fx(dup), "not graded on the production games"))
ok("unknown provenance stops the build",
   assert_error(run_fx(provenance = "made_up"), "unknown provenance"))

cat("\n== 3. read_pwp_weights() and build_nba_variant_comparison() ==\n")
pwp_path <- file.path(.repo_root, "tools", "project_week_predictions.R")
w <- read_pwp_weights(pwp_path)
ok("read_pwp_weights() reads positive weights summing to 1 from project_week_predictions.R",
   length(w) == 4L && all(w > 0) && near_eq(sum(w), 1.0))

sig <- 12
hca <- 2.4
# Pure component differences (unweighted): row 1 has +bottom_up, row 2 has NA schedule,
# row 3 is pre-cutoff (excluded), row 4 is BACKTEST_SEEDED (excluded), row 5 is PENDING (excluded).
bu_raw <- vec_num(5, -6, 4, 4, 4)
ra_raw <- vec_num(-2, -1, 4, 4, 4)
sf_raw <- vec_num(1, -2, 4, 4, 4)
em_raw <- vec_num(-4, -3, 4, 4, 4)

sched_vals <- vec_num(0.5, NA_real_, 0, 0, 0)
sched_eff <- ifelse(is.na(sched_vals), 0, sched_vals)
margin_bu <- bu_raw + hca + sched_eff
margin_ens <- w[["bottom_up"]] * bu_raw + w[["rapm"]] * ra_raw +
  w[["shot_fatigue"]] * sf_raw + w[["embeddings"]] * em_raw + hca + sched_eff
p_ens <- stats::pnorm(margin_ens / sig)

synth_log <- data.frame(
  game_id = c("nba_g1", "nba_g2", "nba_old", "nba_bt", "nba_pend"),
  game_date = as.Date(c("2026-11-20", "2026-12-01", "2026-11-10", "2026-11-20", "2026-12-05")),
  home_team = c("BOS", "NYK", "BOS", "BOS", "MIA"),
  away_team = c("MIA", "CHI", "CHI", "MIA", "CHI"),
  predicted_home_win_prob = p_ens,
  actual_winner = c("BOS", "CHI", "BOS", "BOS", NA_character_),
  status = c("RESOLVED", "RESOLVED", "RESOLVED", "RESOLVED", "PENDING"),
  log_source = c("LOGGED_PREGAME", "LOGGED_PREGAME", "LOGGED_PREGAME", "BACKTEST_SEEDED", "LOGGED_PREGAME"),
  prediction_timestamp = as.POSIXct(c(
    "2026-11-18 12:00:00",
    "2026-11-30 12:00:00",
    "2026-11-09 12:00:00",
    "2026-11-18 12:00:00",
    "2026-12-01 12:00:00"
  ), tz = "UTC"),
  comp_bottom_up    = w[["bottom_up"]]    * bu_raw,
  comp_rapm         = w[["rapm"]]         * ra_raw,
  comp_shot_fatigue = w[["shot_fatigue"]] * sf_raw,
  comp_embeddings   = w[["embeddings"]]   * em_raw,
  comp_home_court   = rep(hca, 5L),
  comp_schedule     = sched_vals,
  sigma_game        = rep(sig, 5L),
  stringsAsFactors  = FALSE
)

nba_out <- build_nba_variant_comparison(synth_log, generated_at = "2026-12-04T00:00:00Z", weights = w)
ok("NBA builder yields 1 population with only the 2 vouched resolved genuine rows",
   length(nba_out$populations) == 1L && identical(nba_out$populations[[1]]$games, 2L))

nba_pop <- nba_out$populations[[1]]
ok("Production row is first and all 4 component signals share the component_signal provenance",
   identical(nba_pop$variants[[1]]$provenance, "production") &&
     length(nba_pop$variants) == 5L &&
     all(vapply(nba_pop$variants[-1], function(x) identical(x$provenance, "component_signal"), logical(1))))

# On row 1: bu_raw=5, margin_bu=7.9 >= 0 -> home (BOS, won -> TP).
# On row 2: bu_raw=-6, hca=2.4, sched=0 -> margin_bu=-3.6 < 0 -> away (CHI, won -> TN).
bu_entry <- Filter(function(x) identical(x$id, "component_bottom_up"), nba_pop$variants)[[1]]
ok("Bottom-up signal reconstructs margin (including NA schedule as 0) accurately",
   near_eq(bu_entry$classification$metrics$accuracy, 1.0) &&
     identical(bu_entry$classification$matrix$tp, 1L) &&
     identical(bu_entry$classification$matrix$tn, 1L))

ok("Period breakdown is chronological (Nov 2026 then Dec 2026)",
   identical(vapply(bu_entry$classification$breakdowns$period, `[[`, "", "label"),
             c("Nov 2026", "Dec 2026")))

ok("Population note mentions 2 of 3 resolved genuine games, cutoff, and 1 NA schedule game",
   grepl("2 of 3", nba_pop$note, fixed = TRUE) &&
     grepl("2026-11-15", nba_pop$note, fixed = TRUE) &&
     grepl("1 of these 2", nba_pop$note, fixed = TRUE))

cat("\n== 4. Backtest-only log yields no populations ==\n")
bt_only <- synth_log[synth_log$log_source == "BACKTEST_SEEDED", , drop = FALSE]
ok("Backtest-only log leaves populations empty",
   length(build_nba_variant_comparison(bt_only, weights = w)$populations) == 0L)

cat(sprintf("\n%d checks, %d failure(s).\n", n_checks, n_fail))
if (n_fail > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
