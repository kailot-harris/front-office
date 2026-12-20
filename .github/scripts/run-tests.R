# Run this repo's own R test scripts and aggregate the results.
#
# Shaped after NBA Analytics/.github/scripts/run-tests.R -- one process per file,
# so one file's global state cannot leak into the next -- but it CANNOT be that
# file verbatim, for two reasons:
#
#   1. There is no testthat suite here. `tests/testthat/` does not exist and
#      there is not one `test_that()` call in the repo. The tests are 7
#      standalone scripts under tools/, each printing its own [PASS]/[FAIL]
#      lines and exiting non-zero on failure. They are run by path.
#
#   2. Three of those 7 cannot run as a gate on a hosted runner. Running them anyway
#      would produce a permanently red gate, which is a gate everybody learns
#      to ignore. They are listed below with a reason each, and the list is
#      enforced: an unclassified tools/test_*.R fails this script rather than
#      being silently skipped.
#
# Counting note for anyone reconciling this against the planning docs: the
# "14 files / 17 assertions" figure in NEXT_AGENT_PRIORITIES_20261026.md came
# from grepping `test_that(`, of which this repo has ZERO. The real assertion
# count is whatever the scripts' own [PASS]/[FAIL] lines report, which this
# script totals.

# ------------------------------------------------------------------ policy ---

# Runs on a hosted Ubuntu runner. Verified green locally on main @ 8a98d89,
# 2026-10-26, each in a clean process: 74 assertions across the four.
RUN <- c(
  "tools/test_pure_functions.R",
  "tools/test_phase4_foundation.R",
  "tools/test_logging_fault_injection.R",
  "tools/test_db_logs.R",
  "tests/unit/test_schedule_completed_reconcile.R"
)

# Scripts under tests/ that run on a hosted runner too. Listed by path, not
# globbed: most of tests/unit/ uses testthat, which is not in
# .github/r-dependencies.txt. These are base R + jsonlite, print the same
# [PASS]/[FAIL] lines and exit non-zero on failure. Each must exist on disk.
#   WNBA#250: off-season lifecycle scoping of publish_web.R F/I + assertion L,
#             and tools/freeze_season.R freeze/thaw.
#   Publish push step: fetch, rebase onto origin, retry once (throwaway git repos).
#   front-office#240: landing digest updates after each game ends (slot B/C
#             refresh re-derives today, rolls over, honours the season freeze).
#   front-office#315: teams_index.json builder, shape, abbreviations, manifest entry.
#   front-office#384: R/standard_scores.R, the percentile and z-score helper,
#             and its use on the leader cards, the projection table and the
#             Clutch and Defense files.
#   front-office#401: R/live_wp.R parity with the shared live formula, the
#             possession reading and the per-game curve builder.
#   front-office#357: assertion V (the aggregator's ledger and WPA checks before
#             publish, restore and 30-day pruning of rejected copies) and the
#             vendored-copy manifest check. Both need node on PATH.
RUN_TESTS_DIR <- c(
  "tests/unit/test_offseason_lifecycle_gate.R",
  "tests/unit/test_season_lifecycle_freeze.R",
  "tests/unit/test_publish_push_rebase.R",
  "tests/unit/test_landing_digest_game_end.R",
  "tests/test_publish_gate_components.R",
  "tests/unit/test_variant_comparison.R",
  "tests/unit/test_model_benchmark_pergame.R",
  "tests/unit/test_teams_index.R",
  "tests/test_standard_scores.R",
  "tests/test_player_leaders_standard_scores.R",
  "tests/test_projection_standard_scores.R",
  "tests/test_clutch_defense_standard_scores.R",
  "tests/test_live_wp.R",
  "tests/test_wpa.R",
  "tests/test_publish_fo_contract_checks.R",
  "tests/test_fo_contract_checks_vendor.R",
  # tools/commit_history.R: history committed apart from the publish (throwaway git repos).
  "tests/test_commit_history.R",
  # WNBA#385: R/atomic_write.R and its call sites (temp folders only).
  "tests/test_atomic_write.R",
  "tests/test_home_advantage.R",   # WNBA#398 home advantage study helpers
  "tests/test_untracked_espn_pbp_cache.R", # WNBA#403: the raw play-by-play cache is not committed
  "tests/test_coaching_challenge.R",       # WNBA#407: no filled-in challenge rate on the coaching page
  # WNBA#405: as-of backtest look-ahead proofs and rolling window fixture (synthetic, no cache).
  "tests/unit/test_asof_rating_snapshot.R",
  "tests/unit/test_rolling_margin_window.R"
)

# Deliberately not run, and why. Every entry here is a measured reason, not a
# guess: each was read. Three odds/props-era scripts (test_phase4_pipeline.R,
# test_phase4_props.R, test_phase4_wave4_verification.R) were deleted with the
# odds and market wiring (WNBA#290-#292); they tested engines that no longer exist.
SKIP <- c(
  "tools/test_phase4_cleanup.R" =
    "spawns tools/ml_cv_benchmark.R, a full cross-validation run",
  "tools/test_db_embeddings.R" =
    "spawns python team_embeddings.py and reads logs/analytics.duckdb (gitignored, absent in a fresh clone)",
  "tools/test_pipeline_db.R" =
    "spawns Rscript run_full_pipeline.R and reads logs/analytics.duckdb"
)

# ------------------------------------------------------------------- guard ---

# Sys.glob, not `find` or git ls-files + a filter: tools/ cannot contain the
# 64 vendored third-party suites under renv/library/ or the agent worktree
# copies under .claude/, so the exclusion the brief asks for is structural
# here rather than a pattern someone has to remember to maintain.
present <- sort(c(Sys.glob(file.path("tools", "test_*.R")),
                  Sys.glob(file.path("tests", "unit", "test_schedule_completed_reconcile.R"))))

if (length(present) == 0L) {
  stop("No tools/test_*.R found - is this running from the repository root?")
}

classified <- c(RUN, names(SKIP))
unclassified <- setdiff(present, classified)
vanished     <- setdiff(classified, present)

if (length(unclassified)) {
  stop(sprintf(
    paste("These test files are new and not classified in .github/scripts/run-tests.R:\n  %s\n",
          "Add each to RUN (if it is safe on a hosted runner) or to SKIP with a reason.",
          "Failing here is deliberate: a new test that silently never runs is worse",
          "than no test."),
    paste(unclassified, collapse = "\n  ")))
}
if (length(vanished)) {
  stop(sprintf("Classified but missing from disk - remove from this script:\n  %s",
               paste(vanished, collapse = "\n  ")))
}
missing_tests_dir <- RUN_TESTS_DIR[!file.exists(RUN_TESTS_DIR)]
if (length(missing_tests_dir)) {
  stop(sprintf("RUN_TESTS_DIR lists files missing from disk:\n  %s",
               paste(missing_tests_dir, collapse = "\n  ")))
}
RUN <- c(RUN, RUN_TESTS_DIR)

# ------------------------------------------------------------------- run -----

# logs/ is gitignored, so a fresh clone has no such directory and every
# logging_utils.R call prints "[LOG DB ERROR] init failed: ... No such file or
# directory" before degrading. The degradation is correct behaviour; the noise
# is not informative. A developer machine always has this directory.
dir.create("logs", showWarnings = FALSE)

rscript <- file.path(R.home("bin"), "Rscript")
results <- data.frame(file = RUN, status = NA_integer_, pass = NA_integer_,
                      fail = NA_integer_, stringsAsFactors = FALSE)

for (i in seq_along(RUN)) {
  f <- RUN[[i]]
  cat(sprintf("\n================ %s ================\n", f))
  out <- suppressWarnings(system2(rscript, shQuote(f), stdout = TRUE, stderr = TRUE))
  st  <- attr(out, "status")
  cat(paste(out, collapse = "\n"), "\n")

  results$status[[i]] <- if (is.null(st)) 0L else as.integer(st)
  # The scripts do not share a harness, but they do share the [PASS]/[FAIL]
  # line prefix, which is the only assertion signal there is to count.
  results$pass[[i]] <- sum(grepl("[PASS]", out, fixed = TRUE))
  results$fail[[i]] <- sum(grepl("[FAIL]", out, fixed = TRUE))
}

failed <- results[results$status != 0L, , drop = FALSE]

lines <- c(
  sprintf("### R tests: %d of %d file(s) run, %d assertion(s) passed, %d failed, %d file-level failure(s)",
          nrow(results), length(present) + length(RUN_TESTS_DIR), sum(results$pass), sum(results$fail), nrow(failed)),
  "",
  "| test file | exit code | [PASS] | [FAIL] |",
  "| --- | --- | --- | --- |",
  sprintf("| `%s` | %s | %d | %d |", results$file,
          ifelse(results$status == 0L, "0 (pass)", paste0(results$status, " (fail)")),
          results$pass, results$fail),
  "",
  sprintf("%d file(s) are deliberately not run on a hosted runner:", length(SKIP)),
  "",
  "| test file | why not |",
  "| --- | --- |",
  sprintf("| `%s` | %s |", names(SKIP), gsub("\n", " ", SKIP))
)

summary_path <- Sys.getenv("GITHUB_STEP_SUMMARY")
if (nzchar(summary_path)) {
  cat(paste(lines, collapse = "\n"), "\n", file = summary_path, append = TRUE)
}
cat("\n", paste(lines, collapse = "\n"), "\n", sep = "")

if (nrow(failed)) quit(status = 1L)
