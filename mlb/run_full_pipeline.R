# ==============================================================================
# run_full_pipeline.R — MLB Analytics Pipeline Orchestrator (Phase 1 Skeleton)
# Path: run_full_pipeline.R
#
# Orchestrates the staged execution of the MLB quantitative analytics pipeline.
#
# Architectural principles (docs/MLB_IMPLEMENTATION_PLAN.md Phase 1 / Issue #14):
#   - Fail-safe execution: Each stage script runs wrapped in `run_stage()` with
#     inner withCallingHandlers() for deep stack-trace capture and outer tryCatch()
#     to ensure a failure in one stage logs cleanly without crashing subsequent stages.
#   - Output staleness assertion (C-2): Verifies declared stage cache outputs exist
#     and were updated on or after the stage start time, catching silent no-ops.
#   - Single source of truth: All cache paths and configurations are derived directly
#     from config.R via cache_path().
#   - Explicit invocation: Scripts expose exactly one callable runner function
#     invoked via `call_fn` (no fragile `sys.nframe() == 0` auto-run guards).
#   - Extensible DAG structure: Clean extension points for Phase 2+ stages
#     (ratings, fatigue, projections, market odds, risk management, Discord alerts).
# ==============================================================================

if (!exists("PROJECT_DIR", inherits = FALSE)) {
  PROJECT_DIR <- if (exists("MLB_ROOT_DIR", inherits = FALSE)) MLB_ROOT_DIR else getwd()
}
if (dir.exists(PROJECT_DIR)) setwd(PROJECT_DIR)

# Sourced first so logging and single-source-of-truth constants are always live
source("logging_utils.R")
source("config.R")
.LOG_SCRIPT <- "run_full_pipeline.R"

# Stage tracking registry
.pipeline_stages_run <- list()

#' Staleness & Existence Validator for Declared Stage Outputs (C-2)
#'
#' @param script_name Name of the stage script
#' @param description Stage description
#' @param output Vector of expected output file paths
#' @param start POSIXct timestamp when the stage began
#' @param require_fresh Logical; if TRUE, warns if output was not updated during stage run
#' @param strict Logical; if TRUE (front-office#210), a missing or not-rewritten output is a
#'   stage FAILURE (">>> [FAIL]", run_stage() returns FALSE) instead of a WARN. Never stops the pipeline.
.check_stage_output <- function(script_name, description, output, start, require_fresh = FALSE,
                                strict = FALSE) {
  if (is.null(output) || length(output) == 0) return(invisible(NULL))
  for (path in output) {
    if (!file.exists(path)) {
      if (isTRUE(strict)) {
        stop(sprintf(">>> [FAIL] %s: declared output %s does not exist after the stage ran.",
                     script_name, path), call. = FALSE)
      }
      message(sprintf(">>> [WARN] %s: declared output %s does not exist after stage ran.",
                      script_name, path))
      log_warn(sprintf("Declared stage output missing: %s", path),
               script = .LOG_SCRIPT, stage = script_name,
               description = description, output = path)
      next
    }
    mt <- tryCatch(file.info(path)$mtime, error = function(e) NA)
    if (length(mt) != 1 || is.na(mt)) next
    if ((require_fresh || isTRUE(strict)) && as.numeric(difftime(mt, start, units = "secs")) < -1) {
      age_h <- as.numeric(difftime(Sys.time(), mt, units = "hours"))
      if (isTRUE(strict)) {
        stop(sprintf(">>> [FAIL] %s: declared output %s was NOT rewritten (mtime %s, %.1f hours old).",
                     script_name, path, format(mt, "%Y-%m-%d %H:%M:%S"), age_h), call. = FALSE)
      }
      message(sprintf(
        ">>> [WARN] %s reported success but declared output %s was NOT rewritten (mtime %s, %.1f hours old). Possible silent no-op.",
        script_name, basename(path), format(mt, "%Y-%m-%d %H:%M:%S"), age_h))
      log_warn(sprintf("Stale stage output (possible silent no-op): %s", path),
               script = .LOG_SCRIPT, stage = script_name, description = description,
               output = path, output_mtime = format(mt, "%Y-%m-%d %H:%M:%S"),
               stage_start = format(start, "%Y-%m-%d %H:%M:%S"),
               hours_stale = round(age_h, 2))
    } else {
      status_tag <- if (as.numeric(difftime(mt, start, units = "secs")) >= -1) "FRESH" else "CACHED"
      message(sprintf(">>> [%s] %s -> %s (mtime %s)", status_tag, script_name, basename(path),
                      format(mt, "%Y-%m-%d %H:%M:%S")))
    }
  }
  invisible(NULL)
}

#' Run a Single Pipeline Stage with Fail-Safe Try/Catch and Deep Stack-Trace Capture
#'
#' @param script_name Filename of the stage script to source
#' @param description Human-readable description of the stage
#' @param call_fn Name of the function to invoke in .GlobalEnv after sourcing
#' @param output Vector of declared output file paths to validate
#' @param require_fresh If TRUE, requires outputs to be rewritten during this run
#' @param strict_output If TRUE (front-office#210), a missing or not-rewritten declared output
#'   makes the stage FAIL (">>> [FAIL]", returns FALSE); it still never stop()s the pipeline.
#' @param ... Optional arguments passed to call_fn
#' @return Logical TRUE if stage succeeded, FALSE if it failed
run_stage <- function(script_name, description, call_fn = NULL, output = NULL, require_fresh = FALSE,
                      strict_output = FALSE, ...) {
  message(sprintf("\n>>> [STAGE] %s (%s)...", description, script_name))
  
  if (!file.exists(script_name)) {
    warning(sprintf("Script %s not found in working directory. Skipping.", script_name))
    log_warn(sprintf("Stage script not found, skipping: %s", script_name),
             script = .LOG_SCRIPT, stage = script_name, description = description)
    .pipeline_stages_run[[length(.pipeline_stages_run) + 1]] <<- list(
      stage = script_name, desc = description, status = "SKIPPED", elapsed = 0
    )
    return(FALSE)
  }
  
  start <- Sys.time()
  captured_calls <- NULL
  fn_args <- list(...)
  
  result <- tryCatch({
    withCallingHandlers({
      source(script_name, local = FALSE)
      
      if (!is.null(call_fn)) {
        if (exists(call_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)) {
          fn <- get(call_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)
          if (length(fn_args) > 0) {
            do.call(fn, fn_args)
          } else {
            fn()
          }
        } else {
          warning(sprintf("call_fn '%s' not found as a function after sourcing %s.", call_fn, script_name))
        }
      }
      
      # Validate declared outputs
      .check_stage_output(script_name, description, output, start, require_fresh = require_fresh,
                          strict = strict_output)
      
      elapsed <- as.numeric(difftime(Sys.time(), start, units = "secs"))
      message(sprintf(">>> [COMPLETED] %s in %.2f seconds.", script_name, elapsed))
      log_info(sprintf("Stage completed: %s", script_name), script = .LOG_SCRIPT,
               stage = script_name, description = description, elapsed_sec = round(elapsed, 2))
      
      .pipeline_stages_run[[length(.pipeline_stages_run) + 1]] <<- list(
        stage = script_name, desc = description, status = "OK", elapsed = elapsed
      )
      TRUE
    }, error = function(e) {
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
    
    elapsed <- as.numeric(difftime(Sys.time(), start, units = "secs"))
    log_error(
      sprintf("Stage failed: %s (%s)", script_name, description),
      condition = e,
      script = .LOG_SCRIPT,
      stage = script_name,
      stack_trace = stack_trace
    )
    warning(sprintf(">>> [FAILED] %s: %s", script_name, e$message))
    
    .pipeline_stages_run[[length(.pipeline_stages_run) + 1]] <<- list(
      stage = script_name, desc = description, status = "FAILED", elapsed = elapsed
    )
    FALSE
  })
  
  # Force garbage collection between stages to keep memory bounded
  gc(verbose = FALSE)
  
  result
}

#' Run the Complete MLB Analytics Pipeline
#'
#' @param season Current season integer (defaults to 2026 or current year)
#' @param force_refresh If TRUE, forces re-fetching all data stages bypassing caches
#' @return A summary data.frame of all stage runs and their statuses
run_full_pipeline <- function(season = MLB_CURRENT_SEASON, force_refresh = FALSE) {
  pipeline_start_time <- Sys.time()
  .pipeline_stages_run <<- list()
  
  message("==================================================================")
  message(sprintf(">>> MLB QUANTITATIVE ENGINE STARTED: %s", format(pipeline_start_time, "%Y-%m-%d %H:%M:%S")))
  message(sprintf(">>> Season: %d | Force Refresh: %s", season, force_refresh))
  message("==================================================================")
  log_info(sprintf("Pipeline run started (season=%d, force_refresh=%s).", season, force_refresh),
           script = .LOG_SCRIPT)
  
  # Strict stages (strict_output = TRUE) that failed; re-reported at the end of the run.
  strict_failures <- character(0)

  # ----------------------------------------------------------------------------
  # Stage 1: Official Game Schedules & Box Scores (MLB Stats API + Statcast)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_ingest.R",
    description   = "Ingest MLB Schedules, Box Scores & Statcast Pitches",
    call_fn       = "run_mlb_ingest",
    output        = c(
      cache_path("ingest", sprintf("mlb_schedule_%d.rds", season), create = FALSE),
      cache_path("ingest", sprintf("mlb_boxscores_%d.rds", season), create = FALSE)
    ),
    require_fresh = force_refresh,
    season        = season,
    force_refresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 2: FanGraphs Advanced Metrics & Park Factors Sync
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_stats_sync.R",
    description   = "Sync FanGraphs Batter/Pitcher Leaders & Park Factors",
    call_fn       = "run_stats_sync",
    output        = c(
      cache_path("stats_sync", "fg_batters.rds", create = FALSE),
      cache_path("stats_sync", "fg_pitchers.rds", create = FALSE),
      cache_path("stats_sync", "fg_park.rds", create = FALSE)
    ),
    require_fresh = force_refresh,
    seasons       = c(season),
    force_refresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 3: ESPN MLB Injury Feed Scraper
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_injury_scraper.R",
    description   = "Scrape ESPN MLB Injuries (with Player-Card ID Parsing)",
    call_fn       = "run_injury_scraper",
    output        = cache_path("injury", "mlb_injuries.rds", create = FALSE),
    require_fresh = force_refresh,
    force_refresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 4: Cross-Vendor Master Player-ID Crosswalk
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_id_crosswalk.R",
    description   = "Build/Update 5-Way Player ID Crosswalk (MLBAM/FG/BRef/Retro/ESPN)",
    call_fn       = "run_id_crosswalk",
    output        = cache_path("id_crosswalk", "mlb_id_crosswalk.rds", create = FALSE),
    require_fresh = force_refresh,
    force_refresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 5: Pythagorean Win Expectation Baseline (Pythagenpat)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_pythag_baseline.R",
    description   = "Compute Pythagorean Win-Expectation Baseline (Pythagenpat)",
    call_fn       = "run_pythag_baseline",
    output        = cache_path("pythag", "mlb_pythag_standings.rds", create = FALSE),
    require_fresh = force_refresh,
    season        = season,
    force_refresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 6: Team Elo Rating Engine (w/ Starting-Pitcher & Rest Adjustments)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_elo_engine.R",
    description   = "Compute Team Elo Ratings with Starting-Pitcher Adjustment",
    call_fn       = "run_elo_engine",
    output        = cache_path("ratings", "mlb_team_ratings.rds", create = FALSE),
    require_fresh = force_refresh,
    season        = season,
    force_refresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 7: Tom Tango's Marcel Projection System (Benchmark Baseline)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_marcel_baseline.R",
    description   = "Generate Marcel 3-Year Baseline Projections (Batters & Pitchers)",
    call_fn       = "run_marcel_baseline",
    output        = c(
      cache_path("specialty", sprintf("marcel_batters_%d.rds", season + 1L), create = FALSE),
      cache_path("specialty", sprintf("marcel_pitchers_%d.rds", season + 1L), create = FALSE)
    ),
    require_fresh = force_refresh,
    target_season = season + 1L,
    force_refresh = force_refresh
  )

  # ----------------------------------------------------------------------------
  # Stage 8: Hierarchical Empirical Bayes Partial Pooling (Issue #25)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_bayes_pooling.R",
    description   = "Compute Hierarchical Empirical Bayes Partial Pooling (Batters/Pitchers/Teams)",
    call_fn       = "run_bayes_pooling",
    output        = c(
      cache_path("specialty", "bayes_pooled_batters.rds", create = FALSE),
      cache_path("specialty", "bayes_pooled_pitchers.rds", create = FALSE),
      cache_path("specialty", "bayes_team_talent.rds", create = FALSE)
    ),
    require_fresh = force_refresh,
    seasons       = c(season),
    force_refresh = force_refresh
  )

  # ----------------------------------------------------------------------------
  # Stage 9: Bullpen Workload & High-Leverage Fatigue Diagnostic Engine
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_bullpen_fatigue.R",
    description   = "Compute Relief-Pitcher Fatigue & Bullpen Workload Diagnostics",
    call_fn       = "run_bullpen_fatigue",
    output        = c(
      cache_path("specialty", "bullpen_fatigue_daily.rds", create = FALSE),
      cache_path("specialty", "bullpen_team_status.rds", create = FALSE)
    ),
    require_fresh = force_refresh,
    season        = season,
    force_refresh = force_refresh
  )

  # ----------------------------------------------------------------------------
  # Stage 9b: Rotation & Bullpen page (mlb_rotation_bullpen.R, front-office#290). Reads the
  # Stage 1 schedule cache and the Stage 2 FanGraphs pitcher cache, so it runs after both.
  # Fetches only box scores / play-by-play not already in its own cache. strict_output: a
  # failed or no-op export is re-reported as ">>> [FAIL]" (never stop(), exit code unchanged).
  # ----------------------------------------------------------------------------
  if (!run_stage(
    script_name   = "mlb_rotation_bullpen.R",
    description   = "Export Rotation, Bullpen Roles & Lineups (rotation_bullpen.json)",
    call_fn       = "run_export_rotation_bullpen",
    output        = WEB_JSON_ROTATION_BULLPEN,
    strict_output = TRUE,
    season        = season
  )) strict_failures <- c(strict_failures, "mlb_rotation_bullpen.R")

  # ----------------------------------------------------------------------------
  # Stage 10: 12-Team Postseason Monte Carlo Bracket Simulator
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_postseason_simulator.R",
    description   = "Simulate 12-Team MLB Postseason Bracket (WC/DS/LCS/WS)",
    call_fn       = "run_postseason_simulator",
    output        = c(
      cache_path("postseason", sprintf("postseason_sim_results_%d.rds", season), create = FALSE),
      cache_path("postseason", "postseason_team_probabilities.rds", create = FALSE)
    ),
    require_fresh = force_refresh,
    season        = season,
    n_sims        = 10000,
    force_refresh = force_refresh
  )

  # Stages 11-13 (market odds, risk management, notify bets) pruned per Phase 1 (Issue #14).
  # ----------------------------------------------------------------------------
  # Stage 13.5: Forecast Accuracy Governance Engine (accuracy_governance.R)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "accuracy_governance.R",
    description   = "Compute Model Forecast Governance and Calibration Metrics",
    call_fn       = "run_mlb_accuracy_governance",
    output        = file.path(CACHE_DIR, "accuracy_governance.rds")
  )

  # ----------------------------------------------------------------------------
  # Stage 14: Next.js Web Dashboard JSON Exporter (tools/export_web_data.R)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "tools/export_web_data.R",
    description   = "Export Next.js Web Dashboard JSON Artifacts (web/public/data)",
    call_fn       = "run_web_export",
    # Named from config.R's WEB_* constants, never rebuilt from string parts:
    # tools/publish_web.R asserts over the same WEB_DATA_FILES aggregate, and a
    # path assembled twice is a path free to drift.
    output        = c(
      WEB_JSON_PROJECTIONS_SEASON_TEAMS,
      WEB_JSON_PROJECTIONS_SEASON_PLAYERS,
      WEB_JSON_PROJECTIONS_MODELS_METADATA,
      WEB_JSON_PROJECTIONS_DIAGNOSTICS,
      WEB_JSON_PROJECTIONS_POSTSEASON_OPS
    ),
    require_fresh = force_refresh,
    season        = season
  )

  # ----------------------------------------------------------------------------
  # Stage 14a: My Teams team list (tools/build_teams_index.R, front-office#316).
  # Reads the team reference table Stage 14 uses and checks it against the
  # projections_season_teams.json Stage 14 just wrote, so it runs after it.
  # Also rebuilt by the off-season run (Step 2c); never frozen.
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "tools/build_teams_index.R",
    description   = "Publish My Teams Team List (teams_index.json)",
    call_fn       = "run_build_teams_index",
    output        = WEB_JSON_TEAMS_INDEX,
    require_fresh = TRUE
  )

  # ----------------------------------------------------------------------------
  # Stage 14c: Coaching staffs (build_coaching_dataset.R, front-office#291).
  # MLB Stats API staff listings, results and box scores (cache/coaching/);
  # reads the team reference table Stage 14 uses, so it runs after Stage 14a.
  # Also rebuilt by the off-season run (Step 2d); never frozen.
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "build_coaching_dataset.R",
    description   = "Publish Coaching Staffs and Manager Records (coaching_staffs.json)",
    call_fn       = "run_export_coaching",
    output        = WEB_JSON_COACHING_STAFFS,
    require_fresh = TRUE,
    strict_output = TRUE,
    season        = season
  )

  # ----------------------------------------------------------------------------
  # Stage 14b: Empirical Player Spatial Maps Exporter (tools/export_player_spatial_maps.R)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "tools/export_player_spatial_maps.R",
    description   = "Export Empirical Player Spatial Maps & Prune Stale Files",
    call_fn       = "export_player_spatial_maps",
    output        = WEB_JSON_SPATIAL_INDEX,
    require_fresh = force_refresh,
    season        = season
  )

  # ----------------------------------------------------------------------------
  # Stage 14c: Front-office landing digest (tools/export_landing_digest.R)
  # Reads the matchups written by stage 14, so it must run after it.
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "tools/export_landing_digest.R",
    description   = "Export Landing Digest (today / yesterday / record / calibration / movers)",
    call_fn       = "run_landing_digest_export",
    output        = WEB_JSON_LANDING_DIGEST,
    require_fresh = force_refresh,
    season        = season
  )

  # ----------------------------------------------------------------------------
  # Stage 14d: League leaders panel (build_player_leaders.R, MLB-Analytics#163)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "build_player_leaders.R",
    description   = "Build League Leaders Panel (162G owner minimums)",
    call_fn       = "build_player_leaders",
    output        = WEB_JSON_PLAYER_LEADERS,
    require_fresh = force_refresh,
    season        = season
  )

  # ----------------------------------------------------------------------------
  # Stage 14e: Forecast ledger (tools/build_forecast_ledger.R, MLB-Analytics#217)
  # Runs after Stage 14 so it logs the matchup forecasts this run just published
  # (genuine rows for games not yet started) and fills in finished results.
  # Append-only; it never rewrites an earlier forecast.
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "tools/build_forecast_ledger.R",
    description   = "Append Forecast Ledger (pre-game forecasts + results)",
    call_fn       = "run_forecast_ledger_update",
    output        = WEB_JSON_FORECAST_LEDGER,
    require_fresh = TRUE
  )

  # ----------------------------------------------------------------------------
  # Stage 15: Front-Office Operations Alert Dispatcher (notify_pipeline_ops.R)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "notify_pipeline_ops.R",
    description   = "Dispatch Front-Office Operations & Calibration Telemetry",
    call_fn       = "run_notify_pipeline_ops"
  )
  
  # ----------------------------------------------------------------------------
  # Stage 15: Interactive Playoff Series Matchup Simulator Catalog
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_series_simulator.R",
    description   = "Simulate 3/5/7-Game Postseason Series Matchups Catalog",
    call_fn       = "run_mlb_series_simulator",
    output        = WEB_JSON_PLAYOFF_SERIES_MATCHUPS,
    require_fresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 16: Player DNA - current-season skill percentiles & same-season peer
  # comps. On failure the engine logs a ">>> [FAIL] [PLAYER DNA]" line and returns
  # without writing; it never calls stop(), so the pipeline exit code is untouched.
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_player_dna_engine.R",
    description   = "Compute Skill Percentiles & Same-Season Peer Comps",
    call_fn       = "run_mlb_player_dna_engine",
    output        = WEB_JSON_PLAYER_DNA_PROFILES,
    require_fresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 17: True Clutch & Leverage Index Engine (Tango LI, WPA, Firemen)
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_clutch_leverage_engine.R",
    description   = "Compute Tango Leverage Index, WPA & Reliever Fireman Ratings",
    call_fn       = "run_mlb_clutch_engine",
    output        = WEB_JSON_CLUTCH_LEVERAGE_METRICS,
    require_fresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 18: Competitive Balance Tax (CBT) & Salary Payroll Architect Engine
  # ----------------------------------------------------------------------------
  run_stage(
    script_name   = "mlb_cbt_payroll_engine.R",
    description   = "Compute 30-Team CBT Luxury Tax, Payrolls & Contract Surplus",
    call_fn       = "run_mlb_cbt_payroll_engine",
    output        = WEB_JSON_CBT_PAYROLL_SHEET,
    require_fresh = force_refresh
  )
  
  # ----------------------------------------------------------------------------
  # Stage 18b: Weekly GIF re-render (front-office weekly GIF design, 2026-11-21). Runs the
  # scheduled tools/gif_*.R scripts (each in its own R process, 10-min timeout, process tree
  # killed on timeout) when in season (landing_digest.json season_state, stage 14c) and the
  # last successful render is GIF_RERENDER_DAYS+ days old (FO_FORCE_GIF_RENDER=1 forces it);
  # off-season it logs the skip and renders nothing. Must run immediately before the index
  # stage below. Its status file is rewritten on every run except a total failure, so
  # strict_output reports "every script failed" as FAIL (exit code unchanged, never stop()).
  # ----------------------------------------------------------------------------
  if (!run_stage(
    script_name   = "render_weekly_gifs.R",
    description   = "Re-render Weekly GIFs (tools/gif_*.R, in season, every 6+ days)",
    call_fn       = "run_render_weekly_gifs",
    output        = file.path(MLB_CACHE_ROOT, "gif_render_status.json"),
    strict_output = TRUE
  )) strict_failures <- c(strict_failures, "render_weekly_gifs.R")

  # ----------------------------------------------------------------------------
  # Stage 19: Visual media index (front-office#210). Scans web/public/media (the GIFs and
  # PNGs rendered by tools/gif_*.R) and writes web/public/data/visual_media_index.json:
  # per-file generated_at (media_generated_at(): mtime if re-rendered, else last commit time), GIF loop duration_ms. The Gallery page reads it at build
  # time and the landing slideshow in the browser. strict_output: a failed or no-op export is
  # re-reported as ">>> [FAIL]" at the end (never stop(), exit code unchanged).
  # ----------------------------------------------------------------------------
  if (!run_stage(
    script_name   = "export_visual_media_index.R",
    description   = "Publish Visual Media Index (Gallery + Landing Slideshow)",
    call_fn       = "run_export_visual_media_index",
    output        = file.path(WEB_DATA_DIR, "visual_media_index.json"),
    strict_output = TRUE
  )) strict_failures <- c(strict_failures, "export_visual_media_index.R")

  pipeline_total_time <- as.numeric(difftime(Sys.time(), pipeline_start_time, units = "secs"))
  
  # Build execution summary
  summary_df <- if (length(.pipeline_stages_run) > 0) {
    dplyr::bind_rows(lapply(.pipeline_stages_run, as.data.frame))
  } else {
    data.frame(stage = character(), desc = character(), status = character(), elapsed = numeric())
  }
  
  message("\n==================================================================")
  message(sprintf(">>> FULL MLB PIPELINE EXECUTED IN %.2f SECONDS", pipeline_total_time))
  message("------------------------------------------------------------------")
  for (i in seq_len(nrow(summary_df))) {
    message(sprintf("  [%s] %-25s : %-40s (%.2fs)",
                    summary_df$status[i], summary_df$stage[i], summary_df$desc[i], summary_df$elapsed[i]))
  }
  message("==================================================================")
  
  log_info(
    sprintf("Pipeline run finished in %.2f seconds (%d/%d stages succeeded).",
            pipeline_total_time, sum(summary_df$status == "OK"), nrow(summary_df)),
    script = .LOG_SCRIPT,
    total_elapsed = round(pipeline_total_time, 2),
    stages_ok = sum(summary_df$status == "OK"),
    stages_total = nrow(summary_df)
  )

  # Strict-stage failures must not change the exit code. Each is re-emitted in the
  # ">>> [FAIL] <script>: ..." shape so the ops alert lists it.
  for (.sf in strict_failures) {
    message(sprintf(">>> [FAIL] %s: strict stage failed (missing or stale output); its file keeps the previous published copy. Other stages ran and the run exits 0.", .sf))
  }
  
  invisible(summary_df)
}

# Auto-run if executed directly via Rscript run_full_pipeline.R
if (sys.nframe() == 0) {
  run_full_pipeline()
}
