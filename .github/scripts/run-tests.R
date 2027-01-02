# Run this repo's own R test scripts and aggregate the results.
#
# Shaped after NBA Analytics/.github/scripts/run-tests.R -- one process per file,
# so one file's global state cannot leak into the next. The files are standalone
# scripts or testthat files, run by path.
#
# Every test_*.R in the repo is either run or listed in SKIP with a reason
# (test-classification.R); a new one that is in neither fails this script.
# A run file also fails if it prints a failure, asserts nothing, or changes a
# repo file (runner-rules.R).

# ------------------------------------------------------------------ policy ---

# Runs on the CI runner (Linux; vars.CI_RUNNER or ubuntu-latest).
RUN <- c(
  "tools/test_pure_functions.R",
  "tools/test_phase4_foundation.R",
  "tools/test_logging_fault_injection.R",
  "tools/test_db_logs.R",
  "tests/unit/test_schedule_completed_reconcile.R"
)

# Scripts under tests/ and elsewhere that run too. Listed by path, not globbed.
# Each must exist on disk.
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
  "tests/test_momentum_measures_lookahead.R",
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
  "tests/test_clutch_defense_reliability.R",  # front-office#384 study helpers (synthetic data, no cache)
  "tests/test_live_wp.R",
  "tests/test_wpa.R",
  "tests/test_flow_athlete_check.R",   # WNBA#421 flow athlete id guard (temp folders only)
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
  "tests/unit/test_rolling_margin_window.R",
  # WNBA#412: files that were in neither list. Temp-folder or fixture based, no
  # network call. Production scripts with a command-line entry point are loaded
  # with tests/helpers/source_without_entry.R.
  "tests/test_axis_breaks.R",
  "tests/test_gif_duration.R",
  "tests/test_media_generated_at.R",        # throwaway git repos
  "tests/test_player_leaders.R",
  "tests/test_playoff_team_standard_scores.R",
  "tests/test_readable_team_color.R",
  "tests/test_render_weekly_gifs.R",        # spawns throwaway child scripts, incl. one that hangs on purpose (~10 s)
  "tests/test_visual_media_index.R",        # throwaway git repos
  "tests/test_web_deps_guard.R",            # fake installer, no npm
  "tests/unit/test_classification_metrics.R",
  "tests/unit/test_data_manifest_and_lag_gate.R",
  "tests/unit/test_diagnostics_no_placeholders.R",
  "tests/unit/test_finals_backtest_stage.R", # parses run_full_pipeline.R; one child Rscript probe, stages never run
  "tests/unit/test_forecast_ledger.R",
  "tests/unit/test_ingest_freshness.R",
  "tests/unit/test_landing_digest.R",
  "tests/unit/test_offseason_dag_end_to_end.R", # the git show checks skip on a shallow clone
  "tests/unit/test_offseason_edition_cadence.R",
  "tests/unit/test_offseason_ingestion.R",
  "tests/unit/test_offseason_memo_milestones_encoding.R",
  "tests/unit/test_offseason_memo_render.R",
  "tests/unit/test_offseason_milestone_status.R",
  "tests/unit/test_offseason_preseason_trigger.R",
  "tests/unit/test_offseason_reconciliation.R",
  "tests/unit/test_offseason_sentiment_pulse.R", # needs udpipe, sentimentr, lexicon and data/udpipe/
  "tools/offseason/test_regex_extraction.R",
  "tests/unit/test_pipeline_stage_registry.R",
  "tests/unit/test_wire_items_schema.R",
  "tests/unit/test_wnba_cache_refresh.R",   # engines loaded with their auto-run footer cut off; sandboxed caches
  # The rule itself (.github/scripts/test-classification.R).
  "tests/test_run_tests_classification.R"
)

# Deliberately not run, and why. Every entry here is a measured reason, not a
# guess: each was read. Three odds/props-era scripts (test_phase4_pipeline.R,
# test_phase4_props.R, test_phase4_wave4_verification.R) were deleted with the
# odds and market wiring (WNBA#290-#292); they tested engines that no longer exist.
SKIP <- c(
  "tests/test_gallery_viz.R" =
    "runs every real gallery chart script, which reads cache/ and deletes and rewrites cache/*.gif and *.png (a cache rebuild)",
  "tools/test_phase4_cleanup.R" =
    "spawns tools/ml_cv_benchmark.R, a full cross-validation run",
  "tools/test_db_embeddings.R" =
    "spawns python team_embeddings.py and reads logs/analytics.duckdb (gitignored, absent in a fresh clone)",
  "tools/test_pipeline_db.R" =
    "spawns Rscript run_full_pipeline.R and reads logs/analytics.duckdb"
)

# ------------------------------------------------------------------- guard ---

# The rules live in their own files so a test can exercise them.
source(".github/scripts/test-classification.R")
source(".github/scripts/runner-rules.R")
if (requireNamespace("testthat", quietly = TRUE)) {
  too_old <- testthat_problem(as.character(utils::packageVersion("testthat")))
  if (!is.null(too_old)) stop(too_old)
}
present <- list_test_files(".")

if (length(present) == 0L) {
  stop("No test files found - is this running from the repository root?")
}

cls <- check_test_classification(present, c(RUN, RUN_TESTS_DIR), names(SKIP))

if (length(cls$unclassified)) {
  stop(sprintf(
    paste("These test files are new and not classified in .github/scripts/run-tests.R:\n  %s\n",
          "Add each to RUN / RUN_TESTS_DIR (if it is safe on a hosted runner) or to SKIP with a reason.",
          "Failing here is deliberate: a new test that silently never runs is worse",
          "than no test."),
    paste(cls$unclassified, collapse = "\n  ")))
}
if (length(cls$vanished)) {
  stop(sprintf("Classified but missing from disk - remove from this script:\n  %s",
               paste(cls$vanished, collapse = "\n  ")))
}
if (length(cls$duplicated)) {
  stop(sprintf("Classified more than once (or in both RUN and SKIP):\n  %s",
               paste(cls$duplicated, collapse = "\n  ")))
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
                      fail = NA_integer_, skip = NA_integer_, problem = "",
                      stringsAsFactors = FALSE)

tree <- snapshot_tree(".")

for (i in seq_along(RUN)) {
  f <- RUN[[i]]
  cat(sprintf("\n================ %s ================\n", f))
  out <- suppressWarnings(system2(rscript, shQuote(f), stdout = TRUE, stderr = TRUE))
  st  <- attr(out, "status")
  cat(paste(out, collapse = "\n"), "\n")

  results$status[[i]] <- if (is.null(st)) 0L else as.integer(st)
  n <- count_results(out)
  results$pass[[i]] <- n[["pass"]]
  results$fail[[i]] <- n[["fail"]]
  results$skip[[i]] <- n[["skip"]]
  after <- snapshot_tree(".")
  problem <- file_problem(results$status[[i]], n[["pass"]], n[["fail"]], changed_paths(tree, after))
  tree <- after
  if (!is.null(problem)) {
    results$problem[[i]] <- problem
    cat(sprintf(">>> %s FAILS: %s\n", f, problem))
  }
}

failed <- results[nzchar(results$problem), , drop = FALSE]

lines <- c(
  sprintf("### R tests: %d of %d file(s) run, %d assertion(s) passed, %d failed, %d file-level failure(s)",
          nrow(results), length(present), sum(results$pass), sum(results$fail), nrow(failed)),
  "",
  "| test file | result | passed | failed | skipped blocks |",
  "| --- | --- | --- | --- | --- |",
  sprintf("| `%s` | %s | %d | %d | %d |", results$file,
          ifelse(nzchar(results$problem), paste("FAIL:", results$problem), "pass"),
          results$pass, results$fail, results$skip),
  "",
  sprintf("%d file(s) are deliberately not run:", length(SKIP)),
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
