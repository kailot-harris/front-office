# ==============================================================================
# run_full_pipeline.R
# NFL Analytics Pipeline Orchestrator — Wave 1 Skeleton
# Path: run_full_pipeline.R
#
# Task P1-D (nfl_pipeline_skeleton_agent, docs/task_assignments_phase0.md). Per that file's
# Constraints section, this is deliberately a SKELETON sized to the three real Wave-1 ingestion
# stages (daily_ingest.R / sync_rosters.R / injury_scraper.R) — not a full later-phase DAG with
# stub stages bolted on for engines that don't exist yet (metrics/ratings/fatigue/embeddings/
# market/props/risk/notify per docs/NFL_REPLICATION_PLAN.md §1). Adding a fake run_stage() call
# for a script that doesn't exist would immediately fail with "script not found" — see the
# extension point comment near the bottom instead.
#
# `run_stage()` itself (including the C-2 `.check_stage_output()` staleness assertion and the
# withCallingHandlers/tryCatch stack-trace capture) is copied essentially verbatim from the WNBA
# Analytics sibling repo's run_full_pipeline.R — that is proven, hardened, sport-agnostic
# infrastructure, not something to rewrite from scratch here.
#
# All three Wave-1 scripts in THIS repo use the `call_fn` contract, never `entry_fn`: none of
# daily_ingest.R / sync_rosters.R / injury_scraper.R has a `sys.nframe() == 0` (or
# `!interactive()`) auto-run footer — per CLAUDE.md's "Process / conventions" section and
# docs/NFL_REPLICATION_PLAN.md §1, that guard class silently no-ops under source() while still
# reporting success (the exact bug the WNBA repo hit). Each of these three scripts instead
# exposes exactly one callable (run_daily_ingest() / run_sync_rosters() / run_injury_scraper(),
# per docs/task_assignments_phase0.md's Interface Contracts table) that this orchestrator must
# invoke explicitly — `entry_fn` (which only verifies a self-run function exists, never calls it)
# would leave every stage a no-op here.
# ==============================================================================

# ------------------------------------------------------------------------------------------
# Working-directory bootstrap (GitHub issue #43).
#
# This setwd() is load-bearing: run_stage() source()s every stage script by BARE FILENAME,
# so the repo root must be the working directory before the first source() below. It has to
# happen HERE, before config.R is sourced, which is why the root cannot simply be read from
# config.R's PROJECT_DIR at this point.
#
# PREVIOUSLY this block hardcoded the absolute path of the author's main checkout (the
# directory named in this file's `# Path:` header above) - a second copy of what was then
# config.R's hardcoded PROJECT_DIR, i.e. precisely the duplicated-constant pattern CLAUDE.md
# forbids. Worse, it meant that running this orchestrator from any other checkout silently
# jumped into the main tree and ran the main tree's code and caches instead of its own.
#
# NOW the root is derived from where this very script lives, so the orchestrator can be
# invoked by absolute path from any cwd (Task Scheduler's original action did exactly that,
# with an empty WorkingDirectory) and still lands in the checkout it was actually run from.
# NFL_PROJECT_DIR overrides it, same escape hatch config.R documents. The interactive
# fallback is getwd(), because commandArgs() carries no --file= under source().
# config.R then derives PROJECT_DIR (and all CACHE_* paths) from this working directory.
# ------------------------------------------------------------------------------------------
local({
  env_root <- Sys.getenv("NFL_PROJECT_DIR", "")
  file_arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
  root <- if (nzchar(env_root)) {
    env_root
  } else if (length(file_arg) == 1L) {
    dirname(normalizePath(sub("^--file=", "", file_arg), winslash = "/", mustWork = FALSE))
  } else {
    getwd()
  }
  if (!dir.exists(root)) {
    stop(sprintf("run_full_pipeline.R: resolved project root does not exist: %s", root))
  }
  setwd(root)
})

# Sourced before anything else so every stage's source()'d script can also call
# log_info()/log_warn()/log_error() if it has been wired to do so.
source("logging_utils.R")
# FINDING M-2 (docs/SECURITY_TECHNICAL_REVIEW.md, WNBA Analytics repo — same rationale applies
# here): an orchestrator that uses CACHE_DIR/CACHE_*-style constants without sourcing config.R
# itself only "works" if some other stage's script happens to source config.R first and leak the
# constants into .GlobalEnv as a side effect (run_stage() sources with local = FALSE). Since
# run_stage() deliberately swallows a stage failure and continues, a failing early stage would
# leave those constants undefined and kill the pipeline at top level, OUTSIDE any run_stage()
# protection — the fail-safe inverted. Constants are therefore an explicit dependency of the
# orchestrator, sourced here rather than relied upon as a side effect of a later source() call.
source("config.R")
.LOG_SCRIPT <- "run_full_pipeline.R"

pipeline_start_time <- Sys.time()
message("==================================================================")
message(sprintf(">>> NFL QUANTITATIVE ENGINE STARTED: %s", format(pipeline_start_time, "%Y-%m-%d %H:%M:%S")))
message("==================================================================")
log_info(sprintf("Pipeline run started."), script = "run_full_pipeline.R")

# run_stage() — fail-safe design ported from the WNBA Analytics repo: any stage script's error is
# caught, logged, and the pipeline continues to the next stage rather than aborting.
#
# Stack-trace capture technique: tryCatch() is an EXITING handler — by the time its `error =`
# function runs, R has already unwound the call stack back to the tryCatch() call itself, so
# sys.calls() inside that handler would only show this function's own frame, not the deeper
# call chain that actually failed. To capture the real call chain, an inner
# withCallingHandlers() (a NON-exiting handler, which runs at the point of the error signal,
# before any unwinding) records sys.calls() into `captured_calls` and then lets the condition
# propagate normally up to the outer tryCatch(), which does the actual logging + fail-safe
# continue.
#
# `call_fn` (optional) — the name of a function to invoke in .GlobalEnv after sourcing the stage
#   script. Used when the script deliberately does NOT auto-run on source() (this repo's
#   convention for all Wave-1 scripts — see header comment above).
# `entry_fn` (optional, mutually exclusive with call_fn) — the name of a function the stage
#   script is expected to auto-run itself on source(). run_stage() does NOT call it; it only
#   asserts the function exists in .GlobalEnv afterward and logs a WARN if it does not. Not used
#   by any stage in this skeleton (see above), kept for parity with the WNBA original's contract
#   so a future stage script that DOES self-run can opt into it without changing run_stage().
#
# TRUE when R/rebuild_record.R holds a note for `path` made at or after `start`. A missing or
# unreadable record is FALSE. The record keeps whole seconds, hence the same 1 s tolerance.
.noted_since <- function(path, start) {
  stamp <- rebuild_record_read()$files[[basename(path)]]
  if (!is.character(stamp) || length(stamp) != 1L) return(FALSE)
  at <- as.POSIXct(stamp, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  !is.na(at) && as.numeric(difftime(at, start, units = "secs")) > -1
}

# FINDING C-2 (docs/SECURITY_TECHNICAL_REVIEW.md, WNBA Analytics repo), staleness detector.
# Asserts that every output a stage DECLARES it produces has an mtime at or after that stage's
# own start time. A stage that no-ops (broken auto-run guard), or whose writer silently errored
# inside its own tryCatch, will leave a stale file behind and is reported here instead of being
# indistinguishable from success. WARN, never stop() — the repo's fail-safe principle is that the
# pipeline reports and continues. A 1-second tolerance absorbs filesystem mtime granularity.
.check_stage_output <- function(script_name, description, output, start, unchanged_ok = character(0)) {
  all_fresh <- TRUE
  if (is.null(output) || length(output) == 0) return(invisible(all_fresh))
  for (path in output) {
    if (!file.exists(path)) {
      message(sprintf(">>> [WARN] %s: declared output %s does not exist after the stage ran.",
                      script_name, path))
      log_warn(sprintf("Declared stage output missing: %s", path),
               script = "run_full_pipeline.R", stage = script_name,
               description = description, output = path)
      all_fresh <- FALSE
      next
    }
    mt <- tryCatch(file.info(path)$mtime, error = function(e) NA)
    if (length(mt) != 1 || is.na(mt)) next
    if (as.numeric(difftime(mt, start, units = "secs")) < -1) {
      # NFL_analytics#554: a write-on-change output is proved by this run's note instead.
      if (path %in% unchanged_ok && .noted_since(path, start)) {
        message(sprintf(">>> [UNCHANGED] %s -> %s (content unchanged, rebuild noted this run)",
                        script_name, path))
        log_info(sprintf("Stage output unchanged, rebuild noted this run: %s", path),
                 script = "run_full_pipeline.R", stage = script_name, output = path)
        next
      }
      age_h <- as.numeric(difftime(Sys.time(), mt, units = "hours"))
      message(sprintf(
        ">>> [WARN] %s reported success but its declared output %s was NOT rewritten (mtime %s, %.1f hours old). Possible silent no-op — see finding C-2.",
        script_name, path, format(mt, "%Y-%m-%d %H:%M:%S"), age_h))
      log_warn(sprintf("Stale stage output (possible silent no-op, C-2): %s", path),
               script = "run_full_pipeline.R", stage = script_name, description = description,
               output = path, output_mtime = format(mt, "%Y-%m-%d %H:%M:%S"),
               stage_start = format(start, "%Y-%m-%d %H:%M:%S"),
               hours_stale = round(age_h, 2))
      all_fresh <- FALSE
    } else {
      message(sprintf(">>> [FRESH] %s -> %s (mtime %s)", script_name, path,
                      format(mt, "%Y-%m-%d %H:%M:%S")))
    }
  }
  invisible(all_fresh)
}

# `unchanged_ok` (NFL_analytics#554): outputs whose writer leaves an identical file alone and calls
#   rebuild_record_note() after it. Such a file may keep its old mtime only if that note is from
#   this run; a stage that does nothing leaves no new note and still warns.
# `strict_output` (front-office#210 / weekly GIF render): when TRUE, a missing or not-rewritten
#   declared output makes the stage FAIL (">>> [FAIL]", returns FALSE). Still never stop()s.
run_stage <- function(script_name, description, call_fn = NULL, entry_fn = NULL, output = NULL,
                      strict_output = FALSE, unchanged_ok = character(0)) {
  message(sprintf("\n>>> [STAGE] %s (%s)...", description, script_name))
  if (!is.null(call_fn) && !is.null(entry_fn)) {
    stop("run_stage(): pass either call_fn (invoke) or entry_fn (verify), not both.")
  }
  if (!file.exists(script_name)) {
    warning(sprintf("Script %s not found in working directory. Skipping.", script_name))
    log_warn(sprintf("Stage script not found, skipping: %s", script_name),
             script = "run_full_pipeline.R", stage = script_name, description = description)
    return(FALSE)
  }
  start <- Sys.time()
  captured_calls <- NULL
  result <- tryCatch({
    withCallingHandlers({
      source(script_name, local = FALSE)
      if (!is.null(call_fn)) {
        if (exists(call_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)) {
          get(call_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)()
        } else {
          warning(sprintf("call_fn '%s' not found as a function after sourcing %s.", call_fn, script_name))
          log_warn(sprintf("Stage function not found, nothing was run: %s() in %s", call_fn, script_name),
                   script = "run_full_pipeline.R", stage = script_name, description = description)
        }
      }
      # C-2: declared-entry-point existence check (does not invoke — the script self-runs).
      if (!is.null(entry_fn) &&
          !exists(entry_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)) {
        message(sprintf(">>> [WARN] Declared entry point '%s()' not found after sourcing %s.",
                        entry_fn, script_name))
        log_warn(sprintf("Declared entry point '%s()' missing after sourcing %s.", entry_fn, script_name),
                 script = "run_full_pipeline.R", stage = script_name, entry_fn = entry_fn)
      }
      # C-2: declared-output freshness check.
      fresh <- .check_stage_output(script_name, description, output, start, unchanged_ok)
      if (strict_output && !isTRUE(fresh)) {
        message(sprintf(">>> [FAIL] %s: declared output missing or not rewritten (strict_output).", script_name))
        log_error(sprintf("Stage failed strict output check: %s", script_name),
                  script = "run_full_pipeline.R", stage = script_name, description = description)
        return(FALSE)
      }
      elapsed <- as.numeric(difftime(Sys.time(), start, units = "secs"))
      message(sprintf(">>> [COMPLETED] %s in %.2f seconds.", script_name, elapsed))
      log_info(sprintf("Stage completed: %s", script_name), script = "run_full_pipeline.R",
               stage = script_name, description = description, elapsed_sec = round(elapsed, 2))
      return(TRUE)
    }, error = function(e) {
      # Non-exiting: runs BEFORE stack unwind, so sys.calls() here is the real chain.
      captured_calls <<- sys.calls()
    })
  }, error = function(e) {
    stack_trace <- if (!is.null(captured_calls) && length(captured_calls) > 0) {
      trace_lines <- vapply(captured_calls, function(cl) {
        d <- tryCatch(paste(deparse(cl), collapse = " "), error = function(e2) "<unprintable call>")
        substr(d, 1, 200)
      }, character(1))
      paste(trace_lines, collapse = "  <-  ")
    } else {
      "<no call stack captured>"
    }
    log_error(
      sprintf("Stage failed: %s (%s)", script_name, description),
      condition = e,
      script = "run_full_pipeline.R",
      stage = script_name,
      stack_trace = stack_trace
    )
    # Fail-safe behavior: warn on console and let run_full_pipeline.R continue to the next
    # run_stage() call (do NOT stop() / re-throw here).
    warning(sprintf(">>> [FAILED] %s: %s", script_name, e$message))
    FALSE
  })

  # Memory-reduction Option 1 (docs/memory_optimization_plan.md): every stage runs source()'d
  # into this SAME long-lived R process (deliberate, per this file's own header - stages share
  # .GlobalEnv so later stages can read earlier ones' cache-writer functions). That means a
  # stage's large local objects (e.g. daily_ingest.R's pre-trim PBP data, team_ratings_engine.R's
  # historical walk-forward rebuild) are only eligible for garbage collection once R itself
  # decides to run one - not necessarily before the NEXT stage starts allocating its own large
  # objects. An explicit gc() here forces that reclaim between every stage rather than leaving it
  # to chance, directly targeting the cross-stage accumulation failure mode (as opposed to any
  # single stage's own peak usage, which Option 2's CACHE_PBP column-trim addresses instead).
  gc(verbose = FALSE)

  result
}

# ------------------------------------------------------------------------------
# Chronological Execution Sequence — Wave 1 (real ingestion stages only)
# ------------------------------------------------------------------------------
# Order: schedules/PBP ingestion, then rosters, then injuries. Nothing in this skeleton
# programmatically enforces the dependency, but injuries logically follow rosters (knowing which
# players/teams currently exist is a more natural precondition for an injury report than the
# reverse), and both follow the core schedule/PBP ingest that everything else in the eventual DAG
# will build on.

# 1. Play-by-play & schedule ingestion.
# Writes CACHE_PBP and CACHE_SCHEDULES (config.R) — two outputs from one stage, declared together
# per the WNBA repo's market_odds_engine.R multi-output-stage precedent.
run_stage("daily_ingest.R", "Ingest NFL Play-by-Play & Schedule Data (nflreadr)",
          call_fn = "run_daily_ingest",
          output   = c(CACHE_PBP, CACHE_SCHEDULES))

# 2. Roster synchronization.
# Writes CACHE_ROSTERS (config.R).
run_stage("sync_rosters.R", "Sync NFL Rosters (nflreadr::load_rosters)",
          call_fn = "run_sync_rosters",
          output   = CACHE_ROSTERS)

# 3. Injury report ingestion.
# Writes CACHE_INJURY_DATA (config.R). Placed after rosters (see ordering note above).
run_stage("injury_scraper.R", "Scrape NFL Injury Reports (nflreadr primary + ESPN live secondary)",
          call_fn = "run_injury_scraper",
          output   = CACHE_INJURY_DATA)

# 4. EPA/CPOE metrics engine (Phase 2, task P2-A).
# Writes CACHE_EPA_METRICS (config.R). Reads CACHE_PBP from stage 1 above.
run_stage("epa_metrics_engine.R", "Compute Rolling Team EPA/CPOE Metrics",
          call_fn = "run_epa_metrics",
          output   = CACHE_EPA_METRICS)

# 5. Team ratings & projected-matchup engine (Phase 2, task P2-B).
# Writes CACHE_TEAM_RATINGS and CACHE_PROJECTED_MATCHUPS (config.R) — two outputs from one stage,
# declared together per the daily_ingest.R stage's multi-output precedent above.
run_stage("team_ratings_engine.R", "Compute Team Power Ratings & Projected Matchups",
          call_fn = "run_team_ratings",
          output   = c(CACHE_TEAM_RATINGS, CACHE_PROJECTED_MATCHUPS))

# 5.1. Prediction accuracy logger (Issue #111 / Phase 2, Issue 2-2).
# Writes CACHE_PREDICTION_ACCURACY_LOG (config.R). Persists unplayed game forecasts,
# points waterfall step values, ridge coefficients, and power ratings before kickoff.
run_stage("prediction_accuracy_logger.R", "Log Unplayed Game Forecasts & Points Waterfall Steps",
          call_fn = "run_prediction_accuracy_logger",
          output   = CACHE_PREDICTION_ACCURACY_LOG)

# 5.2. Secondary XGBoost feature fusion & TreeSHAP engine (Issue #113 / Phase 2, Issue 2-4; #157).
# Rewrites CACHE_XGBOOST_SHAP (config.R) on every run with exact per-game TreeSHAP feature
# attributions and out-of-sample track record. CACHE_XGBOOST_MODEL is excluded from `output`
# because xgboost_shap_engine.R reuses the saved model across runs by design unless
# force_retrain = TRUE (issue #157).
run_stage("xgboost_shap_engine.R", "Extract Secondary Model TreeSHAP Feature Attributions",
          call_fn = "run_xgboost_shap_engine",
          output   = CACHE_XGBOOST_SHAP) # CACHE_XGBOOST_MODEL reused by design unless force_retrain = TRUE (#157)

# 6. Fatigue/travel & short-rest engine (Phase 3, task P3-B; engine itself built under P3-A).
# Writes CACHE_FATIGUE_METRICS (config.R). Reads CACHE_SCHEDULES from stage 1 above.
run_stage("fatigue_engine.R", "Compute Travel/Circadian & Short-Rest Fatigue Metrics",
          call_fn = "run_fatigue_engine",
          output   = CACHE_FATIGUE_METRICS)

# 7. Playoff bracket simulator (Phase 4, task P4-B; engine itself built under P4-A).
# Writes CACHE_PLAYOFF_SIMULATION (config.R). Reads CACHE_TEAM_RATINGS from stage 5 and
# CACHE_SCHEDULES from stage 1 above.
run_stage("playoff_simulator.R", "Simulate Full NFL Playoff Bracket (reseeding, Monte Carlo)",
          call_fn = "run_playoff_simulator",
          output   = CACHE_PLAYOFF_SIMULATION)

# 7.5. Playoff-clinching probability engine (issues #11-#14/#16; wired in under issue #15).
# Writes CACHE_PLAYOFF_ODDS (config.R). Reads CACHE_TEAM_RATINGS from stage 5
# (team_ratings_engine.R) and CACHE_SCHEDULES from stage 1 (daily_ingest.R) — exactly the same
# dependency shape as stage 7's playoff_simulator.R immediately above, which run_playoff_odds_
# engine() reuses (.seed_conference()) rather than duplicates (see this script's own header).
# There is no dependency between the two playoff-related stages ON EACH OTHER — either order
# relative to stage 7 would be correct — placed directly after it (not before) so the two
# playoff stages read as one grouped block in this file, matching docs/SPEC_playoff_odds_table.md
# decision #6's framing of it as "the other playoff-bracket stage." Runs every pipeline
# execution with no cadence gate (per spec decision #6 — unlike stage 9.5/11's bet-ledger/
# accuracy-tracker no-op days, run_playoff_odds_engine() always recomputes its
# N_SEASON_SIMULATIONS-trial Monte Carlo and always rewrites CACHE_PLAYOFF_ODDS). Also dispatches
# its own AFC/NFC two-field embed to NFL_DISCORD_WEBHOOK (issue #14) — a second real Discord post
# this pipeline run, independent of stage 10's notify_bets.R dispatch below.
run_stage("playoff_odds_engine.R", "Compute NFL Playoff-Clinching Probabilities (Monte Carlo season simulation)",
          call_fn = "run_playoff_odds_engine",
          output   = CACHE_PLAYOFF_ODDS)

# 8. Season-to-date model accuracy trajectory tracker (issue #7).
# Note: Betting stages (market_odds_engine, bet_tracker, risk_management_engine, notify_bets)
# pruned per Phase 1 (Issue #13).
run_stage("accuracy_tracker.R", "Track Season-to-Date Model Accuracy Trajectory",
          call_fn = "run_accuracy_tracker")
# 8.5. Forecast Accuracy Governance & Calibration Engine (Issue #17)
run_stage("accuracy_governance.R", "Compute Forecast Accuracy Governance & Calibration Diagnostics",
          call_fn = "run_nfl_accuracy_governance",
          output = file.path(CACHE_DIR, "accuracy_governance.rds"))


# ------------------------------------------------------------------------------
# Stage 14: Web data export (TERMINAL stage).
# ------------------------------------------------------------------------------
# Regenerates every JSON dataset the Next.js app under web/ consumes, from the caches the
# stages above just wrote. This was previously a detached tools/ one-off that only ever ran
# when invoked by hand, which meant a fully successful pipeline run could still leave the
# published site showing days-old numbers (observed: pipeline fresh, JSON four days stale,
# publishing a stale active_week). It must stay LAST: it is a pure consumer of every upstream
# cache and produces nothing any other stage reads.
#
# Unlike notify_bets.R / accuracy_tracker.R / bet_tracker.r above (which deliberately omit
# `output` because a day with nothing new is a legitimate no-op), this stage rewrites every
# file it declares on every run, so declaring them is right. WEB_DATA_FILES is config.R's
# single source of truth for that list - do not restate the paths here. Members written by a
# later stage (coaching, league leaders, momentum board, live layer) are excluded and declared
# by that stage alone: checked here they are still last run's file (NFL_analytics#554).
#
# Scope of the C-2 guarantee, stated precisely so nobody over-trusts it: .check_stage_output()
# compares mtimes only. It will WARN if a declared file is not touched at all - e.g. the
# exporter dies partway, or a numbered section is removed without updating the list. It CANNOT
# detect a file whose bytes were merely republished verbatim, because that still advances the
# mtime. That applies to salary_cap_profiles.json on a run where its live
# nflreadr::load_contracts() fetch fails and it falls back. For that path the exporter's own
# log_warn() in logs/nfl_pipeline.log - naming the file and the reason - is the staleness
# signal, not this assertion (the publish gate's Assertion F also catches it through the
# embedded generated_at). See config.R's WEB_* block for the full rationale.
# Stage 13.9: weekly GIF re-render (front-office weekly GIF design, 2026-11-21). Runs the
# scheduled tools/gif_*.R scripts (each in its own Rscript, 10-min timeout) and
# their history builders first (GIF_HISTORY_BUILDERS; the playoff-odds backfill has its own
# PLAYOFF_ODDS_HISTORY_TIMEOUT_SEC, 3600 s, since a full rebuild can take ~35 min) when in season and
# the last successful render (last_success_at in cache/gif_render_status.json, capped by the newest rendered cache/gif_*.gif mtime, which is the only input when that file is missing) is GIF_RERENDER_DAYS+ days old (FO_FORCE_GIF_RENDER=1 forces it).
# Must run immediately before the export below, which copies cache/ GIFs into
# web/public/animations and rebuilds visual_media_index.json. Its status file is rewritten on
# every run except a total failure, so strict_output reports "every script failed" as FAIL.
run_stage("render_weekly_gifs.R", "Re-render Weekly GIFs (tools/gif_*.R, in season, every 6+ days)",
          call_fn = "run_render_weekly_gifs",
          output = file.path(CACHE_DIR, "gif_render_status.json"),
          strict_output = TRUE)

run_stage("export_web_datasets.R", "Export Web Application JSON Datasets (web/public/data)",
          call_fn = "run_export_web_datasets",
          output = setdiff(WEB_DATA_FILES, c(WEB_JSON_COACHING_PROFILES, WEB_JSON_PLAYER_LEADERS,
                                             WEB_JSON_MOMENTUM_BOARD, WEB_LIVE_LAYER_FILES)))

# Stage 14.0b: In-game companion live parameters + ESPN <-> nflverse team crosswalk
# (export_live_params.R, NFL_analytics#268). Must run after daily_ingest.R (CACHE_SCHEDULES).
# Writes live_params.json (model constants read from config.R / tools/elo_model.R objects)
# and nfl_team_crosswalk.json; stop()s without writing if any CURRENT_SEASON game has an
# unmapped team. Both are WEB_DATA_FILES members (WEB_LIVE_LAYER_FILES), so the publish
# gate's Assertions A and F block a stale copy.
run_stage("export_live_params.R", "Export Live Parameters & ESPN Team Crosswalk (live_params.json, nfl_team_crosswalk.json)",
          call_fn = "run_export_live_params",
          output = WEB_LIVE_LAYER_FILES)

# Stage 14.0b2: My Teams team list (tools/build_teams_index.R, front-office#314).
# Must run after Stage 14.0b (reads nfl_team_crosswalk.json). Writes teams_index.json, the
# list the shared My Teams picker reads. Declared as this stage's own strict output (not a
# WEB_DATA_FILES member, like live_qb_rosters.json below).
run_stage(file.path("tools", "build_teams_index.R"), "Build My Teams Team List (teams_index.json)",
          call_fn = "run_build_teams_index",
          output = file.path(WEB_DATA_DIR, "teams_index.json"), strict_output = TRUE)

# Stage 14.0c: Live QB rosters + QB-change shift (export_live_qb_rosters.R, NFL_analytics#282).
# Must run after team_ratings_engine.R (the stage that decides each team's pre-game starter from
# the depth chart; this export reads the same latest pos_rank 1 QB) and daily_ingest.R
# (CACHE_ROSTERS, CACHE_SCHEDULES). Copies the back-test verdict from LIVE_QB_CHANGE_FIT_FILE.
# Declared as this stage's own strict output (not a WEB_DATA_FILES member).
run_stage("export_live_qb_rosters.R", "Export Live QB Rosters & QB-Change Shift (live_qb_rosters.json)",
          call_fn = "run_export_live_qb_rosters",
          output = WEB_JSON_LIVE_QB_ROSTERS, strict_output = TRUE)

# Stage 14.0d: Public model accountability (export_live_accountability.R, NFL_analytics#306).
# Must run after the stage that appends to CACHE_PREDICTION_ACCURACY_LOG, so a game graded on
# this run is in the file the live companion reads. Exports only LOGGED_PREGAME rows from
# LIVE_ACCOUNTABILITY_START_DATE onward: a back-test row is not a forecast and must never be
# counted in a public accuracy number. Declared as this stage's own strict output (not a
# WEB_DATA_FILES member, like live_qb_rosters.json above).
run_stage("export_live_accountability.R", "Export Model Accountability (live_accountability.json)",
          call_fn = "run_export_live_accountability",
          output = WEB_JSON_LIVE_ACCOUNTABILITY, strict_output = TRUE)

# Stage 14.0e: Forecast ledger (export_forecast_ledger.R, NFL_analytics#338 / front-office#297).
# Must run after the stage that appends to CACHE_PREDICTION_ACCURACY_LOG and after
# daily_ingest.R (CACHE_SCHEDULES: kickoff times, results, season records). Append-only: reads
# the previous forecast_ledger.json, keeps every row, adds new games, fills in home_won. Stops
# without writing if the previous ledger is unreadable or from a later season, so rows are never
# dropped by accident; a new season starts the file over (SB-1 rule 5). Declared as this stage's own strict output (not a WEB_DATA_FILES member).
run_stage("export_forecast_ledger.R", "Export Forecast Ledger (forecast_ledger.json)",
          call_fn = "run_export_forecast_ledger",
          output = WEB_JSON_FORECAST_LEDGER, strict_output = TRUE)

# Stage 14.0f: Postseason bracket (export_postseason.R, front-office#287). Must run after
# export_web_datasets.R (playoff_picture.json, standings_projections.json) and Stage 14.0e
# (forecast_ledger.json: a final game is graded only on its genuine pre-game ledger row).
run_stage("export_postseason.R", "Export Postseason Bracket (postseason.json)",
          call_fn = "run_export_postseason",
          output = WEB_JSON_POSTSEASON, strict_output = TRUE)

# Stage 14.0f2: Projected playoff field (NFL_analytics#507). Must run after export_web_datasets.R:
# the seeds, playoff probabilities and CACHE_SCHEDULES records have to come from the same run, and
# the exporter withholds the field when they do not match.
run_stage("export_postseason.R", "Export Projected Playoff Field (postseason_projected_field.json)",
          call_fn = "run_export_projected_field",
          output = WEB_JSON_POSTSEASON_PROJECTED, strict_output = TRUE)

# Stage 14.0g: Offseason page (export_offseason.R, front-office#292). Must run after daily_ingest.R
# (CACHE_SCHEDULES: season phase, draft order, Super Bowl date for the trades window). Fetches
# nflreadr::load_contracts() and load_trades() itself; a failed fetch carries that section forward
# from the previous offseason.json. Declared as this stage's own strict output (not a
# WEB_DATA_FILES member).
run_stage("export_offseason.R", "Export Offseason Page (offseason.json)",
          call_fn = "run_export_offseason",
          output = WEB_JSON_OFFSEASON, strict_output = TRUE)

# ------------------------------------------------------------------------------
# Stages 14.1–14.4: Specialty Web Dataset Builders
# ------------------------------------------------------------------------------
# Stage 14.0z: Player names table (export_player_names.R, NFL_analytics#433).
# Must run before Stage 14.3 (Play Style), Stage 14.4c (Momentum Board) and Stage 14.4f (rushing),
# which read player_names.json to write full names by id. Reads nflreadr::load_players()
# (refreshing CACHE_LEADERS_PLAYERS when it is over a day old), the roster and weekly stats caches
# and the ff crosswalk. stop()s without writing if too few players cross to an ESPN id or the
# table does not cover the stats players. Declared as this stage's own strict output (not a
# WEB_DATA_FILES member), the same way live_season_lines.json is.
run_stage("export_player_names.R", "Export Player Names (player_names.json)",
          call_fn = "run_export_player_names",
          output = WEB_JSON_PLAYER_NAMES, strict_output = TRUE)

# Stage 14.1: QB Passing Zone & Throw-Map Dataset (build_passing_dataset.R)
run_stage("build_passing_dataset.R", "Build QB Passing Zone & Throw-Map Dataset (web/public/data/passing)",
          call_fn = "run_build_passing_dataset",
          output = c(WEB_JSON_PASSING_INDEX, WEB_JSON_PASSING_METADATA))

# Stage 14.1b: QB-change forward log (tools/log_qb_change_forward.R, issue #220 follow-up).
# Must run after daily_ingest.R (schedules), team_ratings_engine.R (Elo stage) and Stage 14.1
# (refreshes CACHE_DNA_PBP, the play-by-play with dropbacks). Appends today's rows to the
# tracked FORWARD_LOG_QB_CHANGE. Optional: run_stage() turns any failure into a warning, so the
# pipeline and the publish step continue without it.
run_stage(file.path("tools", "log_qb_change_forward.R"), "Append QB-Change Forward Log Rows (pregame, today only)",
          call_fn = "run_qb_change_forward_logger")

# Stage 14.2: 4Q True Clutch & Leverage Index Dataset (build_clutch_dataset.R)
# Must run after Stage 14 (reads player_qb_profiles.json) and Stage 14.1 (shares CACHE_DNA_PBP).
run_stage("build_clutch_dataset.R", "Build 4Q True Clutch & Leverage Index Dataset",
          call_fn = "run_build_clutch_dataset",
          output = WEB_JSON_CLUTCH_LEVERAGE_METRICS)

# Stage 14.3: High-Dimensional Player DNA & Peer Comparables Dataset (build_player_dna_dataset.R)
run_stage("build_player_dna_dataset.R", "Build High-Dimensional Player DNA & Peer Comparables Dataset",
          call_fn = "run_build_player_dna_dataset",
          output = WEB_JSON_PLAYER_DNA_PROFILES)

# Stage 14.4: Head-Coach Decision Profiles (build_coaching_dataset.R, NFL_analytics#171)
# Measured from nflverse play-by-play (shares CACHE_DNA_PBP with Stage 14.2), schedules from
# 1999, FTN charting and nfl4th. Rewrites coaching_profiles.json on every run; the file is a
# WEB_DATA_FILES member, so the publish gate (Assertions A and F) blocks a stale copy.
run_stage("build_coaching_dataset.R", "Build Head-Coach Decision Profiles (coaching_profiles.json)",
          call_fn = "run_build_coaching_dataset",
          output = WEB_JSON_COACHING_PROFILES)

# Stage 14.4b: League leaders panel (build_player_leaders.R, NFL_analytics#230)
# Must run after Stage 14.1 (refreshes CACHE_DNA_PBP) and daily_ingest.R (snap counts).
# Reads the current season's play-by-play, player stats and snap counts, fetches the
# nflverse players table and Pro Football Reference weekly stats, and writes
# web/public/data/player_leaders.json with the owner's scaled minimums (config.R LEADERS_*).
# A WEB_DATA_FILES member, so the publish gate (Assertions A and F) blocks a stale copy.
run_stage("build_player_leaders.R", "Build League Leaders Panel (player_leaders.json)",
          call_fn = "run_build_player_leaders",
          output = WEB_JSON_PLAYER_LEADERS)

# Stage 14.4c: Momentum Board data layer (build_momentum_board.R, NFL_analytics#226)
# Must run after daily_ingest.R (schedules, CACHE_PBP EPA, snap counts), injury_scraper.R
# (CACHE_INJURY_DATA), team_ratings_engine.R (the Elo stage; the board re-runs the same
# production walk-forward from tools/elo_model.R) and Stage 14.1 (refreshes CACHE_DNA_PBP).
# Writes momentum_board.json (a WEB_DATA_FILES member, so the publish gate's Assertions A and
# F block a stale copy) and appends the completed week's ranks to MOMENTUM_RANK_HISTORY.
run_stage("build_momentum_board.R", "Build Momentum Board (windows 3/6/9, combined score, flags, rank history)",
          call_fn = "run_build_momentum_board",
          output = WEB_JSON_MOMENTUM_BOARD)

# Stage 14.4d: Live season lines (export_live_season_lines.R, NFL_analytics#307 phase 1).
# Must run after Stage 14.4b (build_player_leaders.R refreshes CACHE_DNA_PLAYER_STATS and
# CACHE_LEADERS_PLAYERS, this export's two inputs) and daily_ingest.R (CACHE_SCHEDULES, which
# dates the latest included game). Writes live_season_lines.json: one season total line per
# offensive player, keyed by ESPN athlete id, the season norm the companion's Hot & cold tab
# compares tonight's box score with. stop()s without writing if the gsis_id -> espn_id match
# rate falls below config.R LIVE_SEASON_LINES_MIN_MATCH_RATE. Declared as this stage's own
# strict output (not a WEB_DATA_FILES member), the same way live_qb_rosters.json is.
run_stage("export_live_season_lines.R", "Export Live Season Lines (live_season_lines.json)",
          call_fn = "run_export_live_season_lines",
          output = WEB_JSON_LIVE_SEASON_LINES, strict_output = TRUE)

# Stage 14.4e: Defence deterrence and contest (build_defence_deterrence.R, front-office#339).
# Must run after Stage 14.1 (refreshes CACHE_DNA_PBP, the current-season play-by-play it reads).
# Writes web/public/data/defence/defence_deterrence.json (a subfolder of WEB_DATA_DIR, published
# with PIPELINE_OUTPUT_DIRS; not a WEB_DATA_FILES member).
run_stage("build_defence_deterrence.R", "Build Defense Deterrence and Contest (defence/defence_deterrence.json)",
          call_fn = "run_build_defence_deterrence",
          output = WEB_JSON_DEFENCE_DETERRENCE)

# Stage 14.4f: Rusher run direction (build_rusher_lanes.R, front-office#340).
# Must run after Stage 14.1 (CACHE_DNA_PBP) and after the live season lines export above (names,
# teams and positions come from live_season_lines.json). Writes web/public/data/rushing/<id>.json
# per rusher and rushing/rushing_index.json (a subfolder of WEB_DATA_DIR, published with
# PIPELINE_OUTPUT_DIRS; not a WEB_DATA_FILES member), as Stage 14.4e does for defence/.
run_stage("build_rusher_lanes.R", "Build Rusher Run Direction (rushing/ + rushing/rushing_index.json)",
          call_fn = "run_build_rusher_lanes",
          output = WEB_JSON_RUSHING_INDEX)

# Stage 14.4g: Coverage defenders (build_coverage_defenders.R, front-office#341).
# Must run after Stage 14.1 (CACHE_DNA_PBP), Stage 14.4b (build_player_leaders.R refreshes
# CACHE_LEADERS_PLAYERS, the pfr -> gsis link) and daily_ingest.R (CACHE_SNAP_COUNTS); fetches
# Pro Football Reference defence stats itself. Writes web/public/data/coverage/<id>.json per
# corner or safety and coverage/coverage_index.json (a subfolder of WEB_DATA_DIR, published with
# PIPELINE_OUTPUT_DIRS; not a WEB_DATA_FILES member), as Stage 14.4e does for defence/.
run_stage("build_coverage_defenders.R", "Build Coverage Defenders (coverage/ + coverage/coverage_index.json)",
          call_fn = "run_build_coverage_defenders",
          output = WEB_JSON_COVERAGE_INDEX)

# Stage 14.4h: Season Win Probability Added (build_wpa_dataset.R, front-office#400).
# Reads the published game-flow archives (web/public/data/flow/, written by the archive-flow
# workflow with the site's own per-play win probability) and, for player ids, CACHE_LEADERS_PLAYERS
# (refreshed by Stage 14.4b) plus the ff crosswalk. Writes player_wpa.json and
# wpa_games/<game_id>.json (a subfolder of WEB_DATA_DIR published with PIPELINE_OUTPUT_DIRS; not a
# WEB_DATA_FILES member), both checked by the deploy's gate 6.
run_stage("build_wpa_dataset.R", "Build Season Win Probability Added (player_wpa.json + wpa_games/)",
          call_fn = "run_build_wpa_dataset",
          output = WEB_JSON_PLAYER_WPA, unchanged_ok = WEB_JSON_PLAYER_WPA)

# Stage 14.5: Landing digest (tools/build_landing_digest.R, NFL_analytics#182-#185)
# Must run after Stage 14 (reads matchups_current_week.json). Also appends today's
# power_rating rows to the tracked data/history/ratings_history.csv for movers.
run_stage(file.path("tools", "build_landing_digest.R"), "Build Landing Digest (landing_digest.json)",
          call_fn = "run_build_landing_digest",
          output = file.path(WEB_DATA_DIR, "landing_digest.json"))

# ------------------------------------------------------------------------------
# Stage 15: Front-Office Operations Alert Dispatcher (notify_pipeline_ops.R)
# ------------------------------------------------------------------------------
run_stage("notify_pipeline_ops.R", "Dispatch Front-Office Operations & Calibration Telemetry",
          call_fn = "run_notify_pipeline_ops")

# ------------------------------------------------------------------------------
# FUTURE STAGES — extension point, not yet implemented (see docs/task_assignments_phase0.md's
# Constraints section and docs/NFL_REPLICATION_PLAN.md §1's later-phase list). Per that
# Constraints note, this wave deliberately does NOT add stub run_stage() calls for scripts that
# don't exist yet — doing so would immediately fail with "script not found". A later wave should
# insert its own run_stage() calls HERE, in roughly this order, as each script is actually built:
#   embeddings (the fatigue/embeddings DAG node's other half, per REPLICATION_PLAN §1 — fatigue
#   itself is now wired in as stage 6 above) -> player props pricing (the market/props node's
#   other half, now that market odds is wired in as stage 9 above) -> live/dashboard.
# ------------------------------------------------------------------------------

pipeline_total_time <- as.numeric(difftime(Sys.time(), pipeline_start_time, units = "secs"))
message("\n==================================================================")
message(sprintf(">>> FULL NFL PIPELINE EXECUTED IN %.2f SECONDS", pipeline_total_time))
message("==================================================================")
log_info(sprintf("Pipeline run finished in %.2f seconds.", pipeline_total_time), script = "run_full_pipeline.R")
