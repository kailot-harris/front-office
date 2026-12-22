# ==============================================================================
# run_full_pipeline.R
# Master Production Quantitative Pipeline (Phases 1 through 5)
# ==============================================================================

pipeline_start_time <- Sys.time()
# config.R first: the banner's version is config.R's MODEL_VERSION (NBA_analytics#350).
source("config.R")
message("==================================================================")
message(sprintf(">>> NBA QUANTITATIVE ENGINE v%s STARTED: %s", MODEL_VERSION, format(pipeline_start_time, "%Y-%m-%d %H:%M:%S")))
message("==================================================================")

# .check_stage_output() — output-staleness assertion (Finding C-2, ported from NFL/WNBA sibling
# repos). After each stage completes, checks that every declared output file's mtime is at or
# after the stage's own start time. A silent no-op (e.g. a dead auto-run guard — the exact bug
# from issue #1) leaves the file untouched; this surfaces it immediately rather than letting
# the pipeline log "COMPLETED" and carry stale data silently.
# WARN by default (fail-safe: report and continue). Critical stages pass strict = TRUE to turn
# a missing/stale output into a hard stage failure (issue #18).
.check_stage_output <- function(script_name, description, output, start, strict = FALSE) {
  if (is.null(output) || length(output) == 0) return(invisible(NULL))
  problems <- character(0)
  for (path in output) {
    if (!file.exists(path)) {
      problems <- c(problems, sprintf("declared output '%s' does not exist after the stage ran", path))
      next
    }
    mt <- tryCatch(file.info(path)$mtime, error = function(e) NA)
    if (length(mt) != 1 || is.na(mt)) next
    if (as.numeric(difftime(mt, start, units = "secs")) < -1) {
      age_h <- as.numeric(difftime(Sys.time(), mt, units = "hours"))
      problems <- c(problems, sprintf(
        "declared output '%s' was NOT rewritten (mtime %s, %.1f h old). Possible silent no-op — see issue #1 / finding C-2",
        path, format(mt, "%Y-%m-%d %H:%M:%S"), age_h))
    } else {
      message(sprintf(">>> [FRESH] %s -> %s (mtime %s)",
                      script_name, path, format(mt, "%Y-%m-%d %H:%M:%S")))
    }
  }
  if (length(problems) > 0) {
    msg <- sprintf(">>> [%s] %s: %s", if (isTRUE(strict)) "FAIL" else "WARN",
                   script_name, paste(problems, collapse = "; "))
    if (isTRUE(strict)) stop(msg, call. = FALSE)
    message(msg)
  }
  invisible(NULL)
}

run_stage <- function(script_name, description, call_fn = NULL, output = NULL,
                      strict_output = FALSE) {
  message(sprintf("\n>>> [STAGE] %s (%s)...", description, script_name))
  if (!file.exists(script_name)) {
    warning(sprintf("Script %s not found in working directory. Skipping.", script_name))
    return(FALSE)
  }
  start <- Sys.time()
  tryCatch({
    source(script_name, local = FALSE)
    if (!is.null(call_fn)) {
      if (exists(call_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)) {
        get(call_fn, envir = .GlobalEnv, mode = "function", inherits = FALSE)()
      } else {
        warning(sprintf(">>> [WARN] call_fn '%s' not found as a function after sourcing %s.", call_fn, script_name))
      }
    }
    # Output-staleness check (Finding C-2, ported from NFL/WNBA Analytics sibling repos).
    # A stage that silently no-ops (e.g. a broken auto-run guard) will leave its declared
    # output file untouched; mtime < stage start exposes it rather than logging "COMPLETED".
    .check_stage_output(script_name, description, output, start, strict = strict_output)
    elapsed <- as.numeric(difftime(Sys.time(), start, units = "secs"))
    message(sprintf(">>> [COMPLETED] %s in %.2f seconds.", script_name, elapsed))
    return(TRUE)
  }, error = function(e) {
    warning(sprintf(">>> [FAILED] %s: %s", script_name, e$message))
    return(FALSE)
  })
}


# ------------------------------------------------------------------------------
# Chronological Execution Sequence
# ------------------------------------------------------------------------------

# 1. Official Data Feed & Ingestion
# daily_ingest.R runs FIRST: it is the only stage that pulls new box scores from the
# hoopR API, and every downstream stage (ratings, reconciliation, bet grading) reads
# CACHE_TEAM_BOX. It was previously absent from this orchestrator and from
# schedule_daily.bat, so ingestion never ran on a scheduled run and the box-score cache
# sat frozen at the end of the prior season while the models kept re-running over it.
# No `output =` declared on purpose: daily_box_ingest() deliberately skips the write when
# there are no new records ("Cache is already up to date"), so a declared output would
# trip .check_stage_output's staleness WARN on every quiet day. It self-executes on
# source(), so it needs no call_fn.
run_stage("daily_ingest.R", "Ingest New Official Box Scores (hoopR)")
run_stage("sync_rosters.R",  "Sync Active 556-Player Rosters & Mid-Season Trades",
          output = file.path(CACHE_DIR, "active_rosters_cache.rds"))
run_stage("injury_scraper.R", "Scrape Official Injury Scratches & Availability Updates")
# Dated copies of the roster and injury inputs for backtests (#515). Warns, never fails.
run_stage("tools/save_daily_inputs.R", "Save Dated Roster & Injury Copies (data/history)",
          call_fn = "run_save_daily_inputs_rosters_injuries")

# 2. Physics & Biometric Latent Engines (Phase 5)
run_stage("shot_quality_engine.R", "Calculate 15-Game Spatial Shot Quality (xeFG%) & Luck")
# fatigue_travel_engine.R is a library (calculate_travel_fatigue / ARENA_DB), sourced by
# by the matchups builder and tools/project_week_predictions.R; it is no longer a stage (#155).

# 3. Microstructure & Player Valuation Engines (Phase 4)
# Play-by-play extraction must precede the engines that consume it:
# build_coaching_dataset.R measures ATO PPP and challenge overturn rate from
# pbp_timeout_cache.rds. If that cache is missing it uses neutral league-average
# baselines with an "unobserved" provenance tag (or stops when
# STRICT_COACHING_PROVENANCE is set); it never generates synthetic per-coach bands.
# A stale cache is used as-is.
#
# rapm_engine.R no longer reads stint_lineups.rds -- it fits a possession-level
# design on hoopR's published possession table instead, which is what makes ORAPM
# and DRAPM separable (see that file's header). The stint stage is kept because the
# stint table is still the only on/off and lineup-synergy dataset in the repo, but
# nothing downstream of it runs today, so a failure here no longer breaks RAPM.
run_stage("build_stint_dataset.R", "Extract Stint-Level Lineups from Play-by-Play",
          output = file.path(CACHE_DIR, "stint_lineups.rds"))
# 3.1. Rotation analysis (NBA_analytics#305): per-team stints, cards and map for
# all 30 teams (ROTATION_PILOT_TEAMS), plus rotations/index.json, under web/public/data/rotations/.
# ISOLATED: run_rotation_dataset() never throws. Each team is built and checked in a
# temporary directory and replaces its published files only as a whole; a team that
# fails keeps its last good files and logs ">>> [ROTATION-FAILED] <unit>: <reason>",
# which publish_web.R assertion D reports but never treats as fatal. No `output =`
# on purpose: kept files and the unchanged previous-season stints would read as stale.
run_stage("build_rotation_dataset.R", "Build Rotation Stints, Cards & Map (all teams, isolated)",
          call_fn = "run_rotation_dataset")
run_stage("rapm_engine.R", "Estimate Possession-Level ORAPM/DRAPM (L2 Ridge Regression)",
          output = file.path(CACHE_DIR, "rapm_ratings.rds"))
run_stage("roster_bottom_up_engine.R", "Generate 30-Team Bottom-Up Standings & Fair Spreads")
run_stage("build_tactical_events_dataset.R", "Extract After-Timeout Possessions & Challenge Outcomes",
          output = file.path(CACHE_DIR, "pbp_timeout_cache.rds"))

# 3.9. Refresh the season schedule cache BEFORE the first stage that reads it (issue #273).
# The simulator, the prediction logger and TreeSHAP read cache/matchups_schedule_<season>.rds,
# which was previously refreshed only by stage 9, so games added that day were missed.
run_stage("tools/refresh_matchups_schedule.R",
          "Refresh Season Schedule Ahead of Simulation & TreeSHAP",
          call_fn = "run_refresh_matchups_schedule",
          output = CACHE_MATCHUPS_SCHEDULE(MATCHUPS_HOOPR_SEASON))

# Season-long projections (issue #18). This stage consumes the shot-quality,
# RAPM, and bottom-up engines above and writes BOTH cache/ and web/public/data/.
# Every projection-dependent stage below (coaching, clutch, defense, DNA,
# playoffs, matchups) reads web/public/data/projections_*.json, so this must run
# before them. strict_output turns a missing/stale artifact into a hard failure,
# and a failed run aborts the pipeline rather than letting those stages publish
# pages built from older projections.
if (!run_stage(
  "season_simulator.R",
  "Simulate 1,000-Season Team & Player Projections and Publish to web/public/data",
  output = c(
    file.path(CACHE_DIR, "projections_season_teams.json"),
    file.path(CACHE_DIR, "projections_season_players.json"),
    file.path(CACHE_DIR, "projections_models_metadata.json"),
    file.path(WEB_DATA_DIR, "projections_season_teams.json"),
    file.path(WEB_DATA_DIR, "projections_season_players.json"),
    file.path(WEB_DATA_DIR, "projections_models_metadata.json")
  ),
  strict_output = TRUE
)) {
  stop("season_simulator.R failed or did not republish projections; aborting before projection-dependent stages so no page can read stale projections.",
       call. = FALSE)
}
run_stage("tools/save_daily_inputs.R", "Save Dated Rating Disagreement SD (data/history)",
          call_fn = "run_save_daily_inputs_rating_sd")

# Offseason profiles. These were absent from the pipeline entirely, so the daily
# run refreshed projections_season_teams while offseason_teams kept the previous
# day's baseline_wins -- the mismatch the cross-dataset check in
# web/tests/contracts/referential.test.ts catches. Order matters: the sync owns
# baseline_wins (build_offseason_dataset.R deliberately preserves whatever is
# already in the file, per the issue #19 contract), so it must run first, and
# both must run after season_simulator.R above.
run_stage("scripts/sync_offseason_wins.R", "Sync Offseason baseline_wins to Current Projections",
          output = file.path(WEB_DATA_DIR, "offseason_teams.json"))
run_stage("build_offseason_dataset.R", "Rebuild Offseason Team Profiles & Draft Models from the Transaction Catalog",
          output = c(
            file.path(WEB_DATA_DIR, "offseason_teams.json"),
            file.path(WEB_DATA_DIR, "offseason_draft.json")
          ))

run_stage("build_coaching_dataset.R", "Compile Coaching Staff Registry, Tactical ATOs & CVA Impact",
          output = file.path(CACHE_DIR, "coaching_metrics.rds"))
# Basketball-Reference cap-data automation (issue #101, Phase 4): refresh the
# BBRef per-player contracts cache and derive the per-team active-roster
# payroll aggregate BEFORE build_cba_cap_dataset.R runs, so it can read
# current data instead of a hardcoded snapshot. Each of these three scripts
# auto-runs its top-level fetch/derive function on source (no NBA_SKIP_STAGE_AUTORUN
# set here), matching run_stage()'s "source(script_name, local = FALSE)" pattern used
# everywhere else in this file. A failure in any of the three is caught by run_stage()
# and logged as a [FAILED] stage warning (not an aborted pipeline run) --
# build_cba_cap_dataset.R itself is responsible for falling back gracefully
# if its upstream caches end up missing/stale as a result (see that file's
# own header comment and cap_data_phase3_findings.md).
run_stage("tools/fetch_bbref_player_contracts.R", "Fetch Basketball-Reference Player Contracts",
          output = file.path(CACHE_DIR, "bbref_player_contracts.rds"))
run_stage("tools/fetch_bbref_salary_cap_history.R", "Fetch Basketball-Reference Salary Cap History",
          output = file.path(CACHE_DIR, "bbref_salary_cap_history.rds"))
# ISOLATED, like rotations: a bad contracts row fails only the cap sheet. The
# last good cba_cap_sheet.json stays in place, and publish_web.R does not block
# the other pages when it sees ">>> [CAP-SHEET-FAILED]".
tryCatch({
  message("\n>>> [STAGE] BBRef team payrolls and CBA cap sheets...")
  source("tools/derive_team_payroll_from_bbref.R", local = FALSE)
  source("build_cba_cap_dataset.R", local = FALSE)
  message(">>> [COMPLETED] CBA cap sheet.")
}, error = function(e) {
  message(sprintf(">>> [CAP-SHEET-FAILED] keeping the last good cba_cap_sheet.json: %s",
                  gsub("[\r\n]+", " ", conditionMessage(e))))
})
# These three stages are strict (a missing current-season cache or a stale output is a
# hard stage failure) but must not stop the rest of the pipeline: a failure is recorded in
# strict_failures, every later stage still runs, and the failures are re-reported as [FAIL] lines at the bottom (exit code unchanged).
strict_failures <- character(0)
# Defense must precede DNA: build_player_dna_dataset.R reads cache/defensive_metrics.rds.
if (!run_stage("build_defense_dataset.R", "Compute Positional Versatility Entropy & Rim Deterrence Residuals",
               output = c(file.path(CACHE_DIR, "defensive_metrics.rds"),
                          file.path(WEB_DATA_DIR, "defensive_metrics.json")),
               strict_output = TRUE)) strict_failures <- c(strict_failures, "build_defense_dataset.R")
if (!run_stage("build_player_dna_dataset.R", "Embed 15-D Player DNA Vectors & Current-Season Peer Comps",
               output = c(file.path(CACHE_DIR, "player_dna_profiles.rds"),
                          file.path(WEB_DATA_DIR, "player_dna_profiles.json")),
               strict_output = TRUE)) strict_failures <- c(strict_failures, "build_player_dna_dataset.R")
if (!run_stage("build_clutch_dataset.R", "Analyze Leverage Index Filtering & Unassisted Shot Creation (USCI)",
               output = c(file.path(CACHE_DIR, "clutch_leverage_metrics.rds"),
                          file.path(WEB_DATA_DIR, "clutch_leverage_metrics.json")),
               strict_output = TRUE)) strict_failures <- c(strict_failures, "build_clutch_dataset.R")

# Shot Charts & 14-Zone Telemetry (NBA_analytics#192). Must run AFTER both
# shot_quality_engine.R (which writes cache/nba_shots_<season>.rds) and
# season_simulator.R (which writes projections_season_players.json).
run_stage("build_shot_chart_dataset.R",
          "Build 14-Zone Player Shot Charts & Spatial Telemetry Catalog",
          output = c(file.path(WEB_DATA_DIR, "shots_index.json"),
                     file.path(WEB_DATA_DIR, "shots_metadata.json")))

# 7. Postseason Simulation
run_stage("playoff_simulator.R", "Execute 8-Man Playoff Series Monte Carlo (10,000 Iterations)")

# 8. Forecast Accuracy Governance & Logging (betting stages pruned per Phase 1, Issue #15)
run_stage("prediction_accuracy_logger.R", "Reconcile Outcomes & Log Pre-Game Win Probabilities",
          output = file.path(CACHE_DIR, "prediction_accuracy_log.rds"))

# 8.5. Forecast Accuracy Governance & Calibration Engine (Issue #17)
run_stage("accuracy_governance.R", "Compute Forecast Accuracy Governance & Calibration Diagnostics",
          output = file.path(CACHE_DIR, "accuracy_governance.rds"))

# 8.52. Append-only forecast ledger (Four-Model Scoreboard). Reads the prediction
# log the logger just reconciled (8) and the schedule cache refreshed at 3.9; keeps
# every existing row of web/public/data/forecast_ledger.json and only adds new games
# and fills in results. Kind uses the same log_source split as 8.5.
run_stage("tools/build_forecast_ledger.R", "Append Forecast Ledger (genuine vs backtest, baselines)",
          call_fn = "run_build_forecast_ledger",
          output = WEB_JSON_FORECAST_LEDGER)

# 8.53. Postseason bracket (export_postseason.R, front-office#288). Must run after
# the schedule refresh (3.9), playoff_simulator.R (7: playoff_series_matchups.json team
# profiles) and the forecast ledger (8.52: play-in games are graded on genuine rows).
# Series predictions are recorded only before Game 1 and carried forward unchanged.
run_stage("export_postseason.R", "Export Postseason Bracket (postseason.json)",
          call_fn = "run_export_postseason",
          output = WEB_JSON_POSTSEASON, strict_output = TRUE)

# 8.55. Refresh the season team-box cache BEFORE TreeSHAP (issue #171). The SHAP engine
# computes prior-games counts from cache/matchups_team_box_<season>.rds, which was
# previously refreshed only by stage 9 (after SHAP), leaving SHAP one day stale.
run_stage("tools/refresh_matchups_team_box.R",
          "Refresh Season Team Box Scores Ahead of TreeSHAP",
          call_fn = "run_refresh_matchups_team_box",
          output = CACHE_MATCHUPS_TEAM_BOX(MATCHUPS_HOOPR_SEASON))

# 8.6. Secondary XGBoost Feature Fusion & TreeSHAP Explanations (Issue #124)
run_stage("xgboost_shap_engine.R",
          "Compute XGBoost Feature Fusion Predictions & TreeSHAP Explanations",
          output = CACHE_XGBOOST_GAME_SHAP(MATCHUPS_HOOPR_SEASON))

# 9. Web-Facing Per-Game Slates (must run AFTER prediction_accuracy_logger.R, which
# writes the graded prediction log this stage reads, and after the box-score cache
# ingestion that supplies the real final scores it joins on game_id.)
run_stage("build_matchups_dataset.R", "Assemble Weekly Matchup Slates, Projections & Graded Results",
          output = file.path(CACHE_DIR, "matchups_cache.rds"))

# 9.1. Momentum Board data layer (NBA_analytics#237). Must run AFTER the team-box
# refresh (8.55), the prediction log (8), the matchups schedule cache (9) and the
# PBP / shots / player-box caches written by the ingest and shot-quality stages.
# Writes momentum_board.json, the persisted Elo series and the weekly rank history.
run_stage("build_momentum_dataset.R", "Build Momentum Board (Rolling Windows, Elo Series, Flags)",
          output = c(WEB_JSON_MOMENTUM_BOARD,
                     file.path(CACHE_DIR, sprintf("elo_daily_%d.rds", MATCHUPS_HOOPR_SEASON))))

# 9.15. Momentum forward log. Reads momentum_board.json as the stage above just
# wrote it and appends one row per team for today only (key: as-of date + team) to
# data/history/momentum_forward_log.csv, which publish_web.R stages. Non-fatal: a
# missing or stale board is a [WARN] line with nothing written, and any error is
# caught by run_stage() as a [FAILED] warning; the pipeline and publish continue.
# No `output =` declared: a re-run on the same date appends nothing by design.
run_stage("tools/log_momentum_forward.R", "Append Momentum Board Forward Log (today's rows only)",
          call_fn = "run_log_momentum_forward")

# 9.17. League leaders panel (NBA_analytics#254). Reads the current-season player
# box (ingest), the team box refreshed at 8.55 and cache/rapm_ratings.rds (stage 3);
# writes web/public/data/player_leaders.json. Minimums live in config.R (LEADERS_*).
# A missing box-score input stops the stage; run_stage() catches that as [FAILED]
# and the pipeline continues. Self-executes on source(), so no call_fn.
run_stage("build_player_leaders.R", "Build League Leaders Panel (scaled owner minimums)",
          output = WEB_JSON_PLAYER_LEADERS)

# 9.175. Hot Players board. Reads the current-season player box (ingest) and writes
# web/public/data/hot_players.json: last 5, 9 and 18 games against the league.
# ISOLATED, like the cap sheet: on a failure the last good file stays, and
# publish_web.R does not block the other pages when it sees ">>> [HOT-PLAYERS-FAILED]".
# Its own tryCatch, not run_stage(): run_stage() would also log ">>> [FAILED]",
# which assertion D counts as fatal under --strict-warnings.
tryCatch({
  message("\n>>> [STAGE] Hot Players board (build_hot_players.R)...")
  source("build_hot_players.R", local = FALSE)
  message(">>> [COMPLETED] Hot Players board.")
}, error = function(e) {
  message(sprintf(">>> [HOT-PLAYERS-FAILED] keeping the last good hot_players.json: %s",
                  gsub("[\r\n]+", " ", conditionMessage(e))))
})

# 9.177. Change board. Reads the current-season player box (ingest) and writes
# web/public/data/change_board.json: players whose per-minute level over their last
# 9 or 18 games differs from their own earlier games by more than chance explains.
# ISOLATED like Hot Players: on a failure the last good file stays, and
# publish_web.R does not block the other pages when it sees ">>> [CHANGE-BOARD-FAILED]".
# Its own tryCatch, not run_stage(), for the same reason as the stage above.
tryCatch({
  message("\n>>> [STAGE] Change board (build_change_board.R)...")
  source("build_change_board.R", local = FALSE)
  message(">>> [COMPLETED] Change board.")
}, error = function(e) {
  message(sprintf(">>> [CHANGE-BOARD-FAILED] keeping the last good change_board.json: %s",
                  gsub("[\r\n]+", " ", conditionMessage(e))))
})

# 9.18. Season win probability added (front-office#343, WP-1). Reads only the
# published game-flow archives (web/public/data/flow/) and box scores (games/);
# writes player_wpa.json, wpa_games/<id>.json and wpa_methodology.json. Also run
# nightly by .github/workflows/archive-flow.yml after new flow files land. A
# failure is caught by run_stage() as [FAILED]; the pipeline continues.
run_stage("build_wpa_dataset.R", "Build Season Win Probability Added (offence, defence, neutral)",
          output = file.path(WEB_DATA_DIR, "player_wpa.json"))

# 9.19. Team defensive shot chart (front-office#337 DS-1, team level). Reads the
# current-season play-by-play cache (ingest stage) and the RS-1 minimums in
# leader_methodology.json; writes web/public/data/team_shot_defence/ (one file
# per team plus index.json). A failure is caught by run_stage() as [FAILED];
# the pipeline continues. Self-executes on source(), so no call_fn.
run_stage("build_team_shot_defence.R", "Build Team Defensive Shot Chart (share shift, contest, RS-1 tiers)",
          output = file.path(WEB_DATA_DIR, "team_shot_defence", "index.json"))

# 9.2. Landing digest (front-office#200). Reads the matchups payload written just
# above plus the schedule and ensemble-ratings caches; appends today's ratings to
# data/history/ratings_history.csv (tracked) and writes web/public/data/landing_digest.json.
run_stage("tools/build_landing_digest.R", "Write Landing Digest (today, yesterday, record, calibration, movers)",
          call_fn = "run_build_landing_digest")

# 9.5. Daily Predictions Image (issue #130, part 1). Draws today's (Sys.Date())
# nba_predictions_<date>.png/.gif and the canonical nba_predictions_today.png/.gif
# from the prediction log written by prediction_accuracy_logger.R above, into cache/
# and web/public/media/ (publish_web.R then stages web/public/media). On a date with
# no games it writes a "No Games Scheduled" card for that date instead of another
# day's slate. A missing/unreadable prediction log makes the script stop(); run_stage()
# catches that as a [FAILED] stage warning and the pipeline continues, so a plotting
# failure never aborts the stages below. It self-executes on source(), so no call_fn.
run_stage("tools/plot_today_predictions.R", "Render Daily Predictions Image (or No-Games Card)",
          output = c(file.path(CACHE_DIR, "nba_predictions_today.png"),
                     file.path(CACHE_DIR, "nba_predictions_today.gif")))

# 9.55. Weekly GIF re-render (front-office weekly GIF design, 2026-11-21). Runs the scheduled
# tools/gif_*.R scripts (each in its own R process, 10-min timeout, process tree killed on
# timeout) when in season and the last successful render is GIF_RERENDER_DAYS+ days old
# (FO_FORCE_GIF_RENDER=1 forces it). Must run immediately before the index stage below. Its
# status file is rewritten on every run except a total failure, so strict_output reports
# "every script failed" as FAIL (exit code unchanged, never stop()).
if (!run_stage("render_weekly_gifs.R", "Re-render Weekly GIFs (tools/gif_*.R, in season, every 6+ days)",
               call_fn = "run_render_weekly_gifs",
               output = file.path(CACHE_DIR, "gif_render_status.json"),
               strict_output = TRUE)) strict_failures <- c(strict_failures, "render_weekly_gifs.R")

# 9.6. Visual media index (front-office#210). Scans web/public/media (the GIFs and PNGs
# rendered above and by the tools/gif_*.R scripts) and writes
# web/public/data/visual_media_index.json: per-file mtime as generated_at, GIF loop
# duration_ms. The Gallery page reads it at build time and the landing slideshow in the
# browser. strict_output: a failed or no-op export is re-reported as ">>> [FAIL]" at the
# bottom (exit code unchanged, never stop()) and the board keeps its previous index.
if (!run_stage("export_visual_media_index.R", "Publish Visual Media Index (Gallery + Landing Slideshow)",
               call_fn = "run_export_visual_media_index",
               output = file.path("web", "public", "data", "visual_media_index.json"),
               strict_output = TRUE)) strict_failures <- c(strict_failures, "export_visual_media_index.R")

# 9.7. Live parameters + ESPN team crosswalk (NBA_analytics#350). Reads only config.R and
# R/elo.R objects and writes web/public/data/live_params.json and team_crosswalk.json, the
# browser's in-game inputs. No cache inputs, so it cannot go stale; strict_output reports
# a failed or no-op export as ">>> [FAIL]" at the bottom (exit code unchanged).
if (!run_stage("tools/export_live_params.R", "Export Live Parameters & ESPN Team Crosswalk",
               call_fn = "run_export_live_params",
               output = c(WEB_JSON_LIVE_PARAMS, WEB_JSON_TEAM_CROSSWALK),
               strict_output = TRUE)) strict_failures <- c(strict_failures, "tools/export_live_params.R")

# 9.8. My Teams index (front-office#313, MT-2). Reads the team_crosswalk.json written just
# above plus config.R NBA_TEAM_FULL_NAMES and writes web/public/data/teams_index.json, the
# team list the shared My Teams picker reads. No cache inputs; strict_output as above.
if (!run_stage("tools/export_teams_index.R", "Export My Teams Index",
               call_fn = "run_export_teams_index",
               output = WEB_JSON_TEAMS_INDEX,
               strict_output = TRUE)) strict_failures <- c(strict_failures, "tools/export_teams_index.R")

# 10. Front-Office Operations Alert Dispatcher (Issue #18)
run_stage("notify_pipeline_ops.R", "Dispatch Front-Office Operations & Calibration Telemetry",
          call_fn = "run_notify_pipeline_ops")

# Final projection publish guard (issue #18). Every page above reads these three
# files; assert the scheduled run actually left fresh copies and that the
# metadata's generated_at/season_label describe this run -- not a previous one.
projection_web_json <- file.path(
  WEB_DATA_DIR,
  c("projections_season_teams.json",
    "projections_season_players.json",
    "projections_models_metadata.json")
)
missing_projections <- projection_web_json[!file.exists(projection_web_json)]
if (length(missing_projections) > 0) {
  stop(sprintf("Pipeline finished without publishing projection artifact(s): %s",
               paste(missing_projections, collapse = ", ")), call. = FALSE)
}
projection_mtimes <- file.info(projection_web_json)$mtime
stale_projections <- projection_web_json[
  is.na(projection_mtimes) |
    as.numeric(difftime(projection_mtimes, pipeline_start_time, units = "secs")) < -1
]
if (length(stale_projections) > 0) {
  stop(sprintf("Pipeline finished with projection artifact(s) older than the run: %s",
               paste(stale_projections, collapse = ", ")), call. = FALSE)
}
projection_meta <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "projections_models_metadata.json"))
projection_generated_at <- as.POSIXct(
  projection_meta$generated_at,
  format = "%Y-%m-%dT%H:%M:%SZ",
  tz = "UTC"
)
expected_season_label <- sprintf("%d-%d", CURRENT_SEASON - 1L, CURRENT_SEASON)
if (is.na(projection_generated_at) ||
    as.numeric(difftime(projection_generated_at, pipeline_start_time, units = "secs")) < -2 ||
    !identical(projection_meta$season_label, expected_season_label)) {
  stop(sprintf(
    "Projection publish guard failed: generated_at=%s season_label=%s (expected %s or newer).",
    projection_meta$generated_at, projection_meta$season_label, expected_season_label
  ), call. = FALSE)
}
message(sprintf(">>> [CONTRACT] Projections published by this run: %s (%s)",
                projection_meta$generated_at, projection_meta$season_label))

pipeline_total_time <- as.numeric(difftime(Sys.time(), pipeline_start_time, units = "secs"))
message("\n==================================================================")
message(sprintf(">>> FULL PIPELINE EXECUTED SUCCESSFULLY IN %.2f SECONDS", pipeline_total_time))
message("==================================================================")

# Strict-stage failures must not change the exit code: schedule_daily.bat only publishes
# when this script exits 0, so a non-zero exit would freeze every board. Instead each
# failure is re-emitted in the ">>> [FAIL] <script>: ..." shape that publish_web.R's
# assertion D scans for, so the #145 alert lists it (and it is fatal only in the
# --strict-warnings publish modes). Those boards keep their previous file, which shows its
# own throughDate.
for (.sf in strict_failures) {
  message(sprintf(">>> [FAIL] %s: strict stage failed (missing current-season cache or stale output); its board keeps the previous published file. Other stages ran and the run exits 0.", .sf))
}
if (length(strict_failures) > 0) {
  warning(sprintf("Strict stage(s) failed: %s", paste(strict_failures, collapse = ", ")), call. = FALSE)
}
