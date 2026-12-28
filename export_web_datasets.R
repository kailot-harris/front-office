# ==============================================================================
# export_web_datasets.R
# NFL Analytics Web Application - Data Export Bridge
#
# Reads production pipeline cache outputs (cache/*.rds) and generates
# type-safe, validated JSON datasets in config.R's WEB_DATA_DIR for the Next.js
# frontend. Also copies animation GIFs/PNGs from CACHE_DIR to WEB_ANIM_DIR.
#
# Promoted from tools/export_web_datasets.R (a detached one-off) into a real
# terminal stage of run_full_pipeline.R's DAG, so that a successful pipeline run
# always leaves the published JSON datasets freshly regenerated and run_stage()'s
# C-2 staleness assertion (.check_stage_output()) covers the published JSON.
#
# Exposes a single callable run_export_web_datasets() - deliberately NO top-level
# auto-run guard of the frame-depth or non-interactive-session kind, per this
# repo's established call_fn convention (see accuracy_tracker.R / notify_bets.R for the same pattern).
# source()ing this file from the orchestrator must never silently no-op by
# virtue of frame depth, and must have no side effects at all: nothing below is
# executed until run_export_web_datasets() is called.
#
# All output paths come from config.R (WEB_DATA_DIR, WEB_ANIM_DIR, the
# WEB_JSON_* constants and the WEB_DATA_FILES aggregate). This script no longer
# hardcodes a PROJECT_ROOT absolute path nor calls setwd().
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
  library(dplyr)
})

source("config.R")
source("web_media_filter.R")
source("R/gif_duration.R")
source("R/media_generated_at.R")
source("web_media_index.R")
source("backtest_summary.R")
source("classification_metrics.R")
source("variant_comparison.R")
source("tools/accuracy_history_ties.R")

# log_warn()/log_info() live in logging_utils.R. run_full_pipeline.R already source()s it
# before any stage runs, so this guard only fires when the exporter is invoked directly
# (e.g. Rscript -e 'source("export_web_datasets.R"); run_export_web_datasets()'). Sourcing
# logging_utils.R only defines functions - it writes nothing until a log_*() call.
if (!exists("log_warn", mode = "function")) source("logging_utils.R")
if (!exists("build_game_details", mode = "function")) source("tools/game_details_builder.R")
if (!exists("regular_season_games", mode = "function")) source("R/regular_season.R")

# Team standard scores (front-office#479, NFL_analytics#436) are attached in
# sections 2 and 4 below, so their functions must be loaded before the export
# runs. Until NFL_analytics#458 this file was sourced only near the end of the
# run, behind `if (exists(...))` guards, so both steps were skipped silently on
# every pipeline run. A missing file is an error, not a skip.
local({
  roots <- unique(c(if (exists("PROJECT_DIR")) PROJECT_DIR, getwd()))
  for (nm in c("standard_scores.R", "team_standard_scores.R")) {
    f <- file.path(roots, "R", nm)
    f <- f[file.exists(f)]
    if (!length(f)) stop("export_web_datasets.R: cannot find R/", nm, call. = FALSE)
    if (nm == "standard_scores.R" && exists("standard_scores", mode = "function")) next
    sys.source(f[1], envir = globalenv())
  }
})

# .build_pred_block_classification() lives in classification_metrics.R (sourced above) so
# tools/refresh_live_results.R can rebuild the same blocks without dplyr (NFL_analytics#392).

# Winner and grade of one finished game for matchups_current_week.json. A tie has no winner and
# is ungraded, so both are NULL (NFL_analytics#460), as in .rlr_grade(). So is a missing score.
grade_matchup_result <- function(h_score, a_score, h_name, a_name, proj_margin, pred_winner) {
  if (!isTRUE(h_score != a_score)) return(list(actual_winner = NULL, prediction_correct = NULL))
  winner <- if (h_score > a_score) h_name else a_name
  list(actual_winner = winner,
       prediction_correct = if (!is.null(proj_margin)) (proj_margin > 0) == (winner == h_name) else winner == pred_winner)
}

# n_games, accuracy, Brier and log loss cover graded games only. A tie is ungraded
# (NFL_analytics#460), as in forecast_ledger.json; classification$excluded counts the ties.
build_prediction_track_record_blocks <- function(pred_log_df) {
  is_tie <- function(rows) rows$home_score == rows$away_score
  genuine_block <- if (!is.null(pred_log_df) && nrow(pred_log_df) > 0) {
    g_rows <- pred_log_df[pred_log_df$log_source == "LOGGED_PREGAME" &
                          !is.na(pred_log_df$home_score) &
                          !is.na(pred_log_df$away_score), , drop = FALSE]
    g_all <- g_rows  # with ties, so classification can count them as excluded
    g_rows <- g_rows[!is_tie(g_rows), , drop = FALSE]
    if (nrow(g_rows) > 0) {
      h_win <- as.integer(g_rows$home_score > g_rows$away_score)
      p <- pmin(pmax(as.numeric(g_rows$home_win_prob), 1e-6), 1 - 1e-6)
      list(
        n_games        = as.integer(nrow(g_rows)),
        accuracy       = round(mean(as.integer(g_rows$prediction_correct)) * 100, 1),
        brier          = round(mean(as.numeric(g_rows$brier_score)), 4),
        logloss        = round(-mean(h_win * log(p) + (1 - h_win) * log(1 - p)), 4),
        classification = .build_pred_block_classification(g_all)
      )
    } else {
      list(
        n_games        = 0L,
        accuracy       = NULL,
        brier          = NULL,
        logloss        = NULL,
        classification = .build_pred_block_classification(g_all)
      )
    }
  } else {
    list(
      n_games        = 0L,
      accuracy       = NULL,
      brier          = NULL,
      logloss        = NULL,
      classification = .build_pred_block_classification(NULL)
    )
  }

  backtest_block <- if (!is.null(pred_log_df) && nrow(pred_log_df) > 0) {
    b_rows <- pred_log_df[pred_log_df$log_source == "BACKTEST_PREWEEK" &
                          !is.na(pred_log_df$home_score) &
                          !is.na(pred_log_df$away_score), , drop = FALSE]
    b_all <- b_rows
    b_rows <- b_rows[!is_tie(b_rows), , drop = FALSE]
    if (nrow(b_rows) > 0) {
      h_win <- as.integer(b_rows$home_score > b_rows$away_score)
      p <- pmin(pmax(as.numeric(b_rows$home_win_prob), 1e-6), 1 - 1e-6)
      list(
        n_games        = as.integer(nrow(b_rows)),
        accuracy       = round(mean(as.integer(b_rows$prediction_correct)) * 100, 1),
        brier          = round(mean(as.numeric(b_rows$brier_score)), 4),
        logloss        = round(-mean(h_win * log(p) + (1 - h_win) * log(1 - p)), 4),
        classification = .build_pred_block_classification(b_all)
      )
    } else {
      list(
        n_games            = 0L,
        accuracy           = NA_real_,
        brier              = NA_real_,
        logloss            = NA_real_,
        unavailable_reason = "No backtest-graded games in prediction accuracy log",
        classification     = .build_pred_block_classification(b_all)
      )
    }
  } else {
    list(
      n_games            = 0L,
      accuracy           = NA_real_,
      brier              = NA_real_,
      logloss            = NA_real_,
      unavailable_reason = "Prediction accuracy log cache not found",
      classification     = .build_pred_block_classification(NULL)
    )
  }

  list(
    genuine_pregame     = genuine_block,
    historical_backtest = backtest_block
  )
}

run_export_web_datasets <- function() {

  if (!dir.exists(WEB_DATA_DIR)) dir.create(WEB_DATA_DIR, recursive = TRUE)
  if (!dir.exists(WEB_ANIM_DIR)) dir.create(WEB_ANIM_DIR, recursive = TRUE)

  cat(">>> [EXPORT WEB] Initializing NFL Web Data Export Bridge...
")

  # Helper to safely serialize JSON with pretty formatting
  write_json_clean <- function(data, filename, na = "null") {
    target_file <- file.path(WEB_DATA_DIR, filename)
    # `na` is only forwarded when given (the media index needs NA -> null); every other
    # export keeps jsonlite's per-type default.
    json_args <- list(data, pretty = TRUE, auto_unbox = TRUE, null = "null", digits = 4)
    if (!is.null(na)) json_args$na <- na
    json_text <- do.call(jsonlite::toJSON, json_args)
    writeLines(json_text, target_file, useBytes = TRUE)
    cat(sprintf("  OK Exported: %s (%.1f KB)
", filename, file.size(target_file) / 1024))
  }

  # Republish an already-correct file verbatim (byte-identical) so that its mtime
  # advances on every run. Only salary_cap_profiles.json still needs this, when its
  # live nflreadr::load_contracts() fetch is unavailable or fails. (coaching_profiles.json
  # used to be republished here as a hand-typed file; since NFL_analytics#171 it is
  # built from nflverse data by build_coaching_dataset.R and this script no longer
  # touches it.)
  #
  # IMPORTANT, and the reason `reason` is mandatory: run_stage()'s declared
  # `output = WEB_DATA_FILES` staleness check (finding C-2) compares mtimes only, so a
  # republished file ALWAYS looks fresh and the C-2 assertion is structurally blind to
  # it. A republish is therefore a silent fallback unless it announces itself - hence the
  # log_warn() below, which puts the filename and the reason in logs/nfl_pipeline.log
  # where an operator reviewing a run can actually see it.
  #
  # Verbatim bytes, never a re-serialization - round-tripping these through
  # fromJSON()/toJSON() would reshape nested arrays and break the JSON contract the
  # Next.js app and its vitest tests consume.
  republish_json_verbatim <- function(filename, reason) {
    target_file <- file.path(WEB_DATA_DIR, filename)
    if (!file.exists(target_file)) {
      cat(sprintf("  -- Skipped republish (absent): %s
", filename))
      log_warn(sprintf("export_web_datasets: cannot republish %s - file absent from %s (reason: %s)",
                       filename, WEB_DATA_DIR, reason))
      return(invisible(FALSE))
    }
    raw_bytes <- readBin(target_file, what = "raw", n = file.size(target_file))
    writeBin(raw_bytes, target_file)
    cat(sprintf("  OK Republished unchanged: %s (%.1f KB)
", filename, file.size(target_file) / 1024))
    log_warn(sprintf("export_web_datasets: republished %s VERBATIM rather than regenerating it (reason: %s). Its mtime advanced, so run_stage()'s C-2 staleness check cannot flag this file - treat this warning as the staleness signal.",
                     filename, reason))
    invisible(TRUE)
  }

  # ------------------------------------------------------------------------------
  # 1. Copy Animated GIFs and Heatmaps to config.R's WEB_ANIM_DIR
  # ------------------------------------------------------------------------------
  cat(">>> [1/8] Syncing visual media artifacts...\n")
  generated_at_utc <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  gif_files <- list.files(CACHE_DIR, pattern = "\\.(gif|png)$", full.names = TRUE)
  media_index <- list()

  media_metadata <- list(
    "gif_division_standings_race.gif" = list(title = "Division Standings Race", category = "standings", desc = "Animated weekly race tracking wins and division standings across all 8 divisions."),
    "gif_point_diff_race.gif"         = list(title = "Point Differential Race", category = "standings", desc = "Cumulative point differential progression week-over-week."),
    "gif_division_pd_area.gif"        = list(title = "Division Point Diff Area", category = "standings", desc = "Stacked area timeline of division point differential dynamics."),
    "gif_qb_epa_race.gif"             = list(title = "Quarterback EPA/Play Race", category = "players", desc = "Top NFL passers ranked by EPA per play across weeks."),
    "gif_rookie_snap_race.gif"        = list(title = "Rookie Snap Share Ramp", category = "players", desc = "Rookie offensive snap-share evolution from Week 1 onward."),
    "gif_epa_quadrant_scatter.gif"    = list(title = "EPA Quadrant Dynamics", category = "epa", desc = "Animated trajectory of offensive vs defensive EPA per play."),
    "gif_epa_net_race.gif"            = list(title = "Net EPA Performance Race", category = "epa", desc = "Net EPA per play rankings trajectory over the season."),
    "gif_elo_delta_race.gif"          = list(title = "Elo Rating Delta Race", category = "elo", desc = "Largest rating gainers and fallers relative to preseason expectations."),
    "gif_elo_rank_bump.gif"           = list(title = "Elo Power Rank Bump Chart", category = "elo", desc = "Weekly bump chart of all 32 franchises ranked by Elo power rating."),
    "gif_elo_volatility_race.gif"     = list(title = "Elo Rating Volatility", category = "elo", desc = "Week-to-week Elo volatility and rating swings."),
    "gif_pf_pa_scatter_elo.gif"       = list(title = "Points For vs Against Scatter", category = "standings", desc = "Points scored vs points allowed with Elo color mapping."),
    "gif_playoff_prob_bump.gif"       = list(title = "Playoff Probability Trajectory", category = "standings", desc = "Weekly probability of clinching a playoff spot for all 32 teams."),
    "gif_sos_adjusted_winrace.gif"    = list(title = "SOS-Adjusted Win Race", category = "standings", desc = "Strength of schedule adjusted expected wins."),
    "gif_turnover_margin_race.gif"    = list(title = "Turnover Margin Trajectory", category = "epa", desc = "Cumulative turnover differential across weeks."),
    "gif_upset_timeline.gif"          = list(title = "Upset Timeline & Leverage", category = "standings", desc = "Timeline of the biggest upsets measured against the model's pre-game win probability."),
    "elo_scatter_animation.gif"       = list(title = "Elo Rating Distribution", category = "elo", desc = "Scatter animation of current team Elo ratings."),
    "elo_current_rating.png"          = list(title = "Current Elo Ratings by Conference", category = "elo", desc = "Bar chart of every team's current Elo rating, ranked within the AFC and NFC and colored by division, with a dashed line at the 1500 league average."),
    "elo_avg_opponent.png"            = list(title = "Average Opponent Elo by Conference", category = "elo", desc = "Bar chart of the average pre-game Elo of each team's opponents so far, ranked within the AFC and NFC and colored by division, with a dashed line at 1500."),
    "elo_sos_scatter.png"             = list(title = "Elo vs Strength of Schedule", category = "elo", desc = "Scatter of each team's current Elo rating against the average pre-game Elo of its opponents, with dashed lines at 1500 splitting teams into four quadrants."),
    "elo_trajectory.png"              = list(title = "Elo Rating Trajectories by Division", category = "elo", desc = "Week-by-week pre-game Elo rating for every team, one panel per division, with the last point being the current rating and a dashed line at 1500."),
    "gif_elo_heatmap.png"             = list(title = "Elo Rating Matrix Heatmap", category = "heatmaps", desc = "Full-season matrix heatmap of weekly Elo ratings across all franchises."),
    "gif_playoff_odds_heatmap.png"    = list(title = "Playoff Odds Heatmap", category = "heatmaps", desc = "Weekly probability heatmap of playoff qualification.")
  )

  # Per-week projection charts (week<N>_projections.png) get a caption derived from N.
  for (wf in basename(gif_files)) {
    wk_m <- regmatches(wf, regexec("^week([0-9]+)_projections\\.png$", wf))[[1]]
    if (length(wk_m) == 2L) {
      media_metadata[[wf]] <- list(
        title = sprintf("Week %s Model Projections", wk_m[2]),
        category = "general",
        desc = sprintf("One row per Week %s matchup (away @ home): the home team's win probability as a dot either side of the 50%% line, with the favored team and predicted margin beside it.", wk_m[2]))
    }
  }

  # Files with no metadata entry are logged and left out (never a placeholder item).
  media_index <- withCallingHandlers(
    build_media_index(gif_files, media_metadata, published_dir = WEB_ANIM_DIR),
    warning = function(w) {
      log_warn(conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  # copy.date = TRUE: the published file keeps the cache render time (never the copy time).
  # A file whose gif script failed this run is not copied (see gif_cache_copy_ok), and a
  # byte-identical published file is left untouched.
  outcome_path <- file.path(CACHE_DIR, "gif_render_outcome.json")
  for (m in media_index) {
    src <- file.path(CACHE_DIR, m$filename)
    dst <- file.path(WEB_ANIM_DIR, m$filename)
    dec <- gif_cache_copy_ok(m$filename, src, outcome_path)
    if (!dec$copy) {
      log_warn(sprintf("media %s not refreshed: %s", m$filename, dec$reason))
      next
    }
    if (file.exists(dst) && file.size(dst) == file.size(src) &&
        identical(readBin(dst, "raw", file.size(dst)), readBin(src, "raw", file.size(src)))) next
    file.copy(src, dst, overwrite = TRUE, copy.date = TRUE)
  }
  write_json_clean(media_index, "visual_media_index.json", na = "null")
  # NFL_analytics#467: the catalog's own stamp is its newest item (a content
  # time), so gate H's clock check reads when it was last written from here.
  if (exists("rebuild_record_note", mode = "function"))
    rebuild_record_note(file.path(WEB_DATA_DIR, "visual_media_index.json"))

  # ------------------------------------------------------------------------------
  # 2. Season Standings & Projections (standings_projections.json)
  # ------------------------------------------------------------------------------
  cat(">>> [2/8] Exporting season standings & projections...\n")
  ratings_df <- readRDS(CACHE_TEAM_RATINGS)
  playoff_odds_obj <- readRDS(CACHE_PLAYOFF_ODDS)
  playoff_sim_obj <- readRDS(CACHE_PLAYOFF_SIMULATION)

  playoff_field_odds <- playoff_odds_obj$field
  sim_field <- playoff_sim_obj$field

  # Filter to current active 32 NFL franchises (exclude historical OAK, SD, STL)
  ratings_df <- ratings_df[ratings_df$team %in% names(NFL_TEAMS), ]

  missing_total_cols <- setdiff(c("reg_games_played", "reg_points_for", "reg_points_against"), names(ratings_df))
  if (length(missing_total_cols) > 0) {
    stop(sprintf("CACHE_TEAM_RATINGS is missing %s - re-run run_team_ratings() before exporting.",
                 paste(missing_total_cols, collapse = ", ")))
  }

  # Compute true forward projected wins: current completed wins + remaining scheduled win probabilities
  sch_raw <- readRDS(CACHE_SCHEDULES)
  sch_current <- sch_raw[sch_raw$season == CURRENT_SEASON, ]
  # Same definition of "a completed game" as the schedule_games_completed derivation below
  # (see this file's sched_completed_df block): CURRENT_SEASON regular-season rows only, with
  # BOTH scores present. Without the game_type guard, postseason wins would be folded into
  # "current wins" while games_played stays regular-season-scoped; without the away_score
  # guard, a half-scored in-progress row would count as a decided game.
  completed_games <- sch_current[
    sch_current$game_type == "REG" &
      !is.na(sch_current$home_score) &
      !is.na(sch_current$away_score),
  ]

  home_w <- aggregate(home_score > away_score ~ home_team, data = completed_games, sum)
  names(home_w) <- c("team", "w_h")
  away_w <- aggregate(away_score > home_score ~ away_team, data = completed_games, sum)
  names(away_w) <- c("team", "w_a")
  curr_wins_df <- merge(home_w, away_w, by = "team", all = TRUE)
  curr_wins_df[is.na(curr_wins_df)] <- 0
  curr_wins_df$current_wins <- curr_wins_df$w_h + curr_wins_df$w_a

  # The projections cache also holds unplayed postseason games (export_postseason.R
  # reads them); a regular-season win total must not add them (NFL_analytics#506).
  matchups_raw <- regular_season_rows(readRDS(CACHE_PROJECTED_MATCHUPS), sch_raw)
  # Once the last regular-season game is played nothing remains to add, and
  # aggregate() stops on an empty table.
  if (nrow(matchups_raw) > 0) {
    rem_h <- aggregate(home_win_prob ~ home_team, data = matchups_raw, sum)
    names(rem_h) <- c("team", "w_rem_h")
    rem_a <- aggregate((1 - home_win_prob) ~ away_team, data = matchups_raw, sum)
    names(rem_a) <- c("team", "w_rem_a")
    rem_wins_df <- merge(rem_h, rem_a, by = "team", all = TRUE)
    rem_wins_df[is.na(rem_wins_df)] <- 0
    rem_wins_df$rem_expected_wins <- rem_wins_df$w_rem_h + rem_wins_df$w_rem_a
  } else {
    rem_wins_df <- data.frame(team = character(), rem_expected_wins = numeric())
  }

  forward_wins_df <- merge(curr_wins_df[, c("team", "current_wins")], rem_wins_df[, c("team", "rem_expected_wins")], by = "team", all = TRUE)
  forward_wins_df[is.na(forward_wins_df)] <- 0
  forward_wins_df$total_proj_wins <- round(forward_wins_df$current_wins + forward_wins_df$rem_expected_wins, 1)

  # Sort by power rating descending
  ratings_df <- ratings_df[order(-ratings_df$power_rating), ]
  ratings_df$rank <- seq_len(nrow(ratings_df))

  # Playoff, division-title, bye, conference-title and Super Bowl probabilities (issue #251).
  # Every value is published exactly as the seeded simulations computed it - no rescaling,
  # spacing, capping or redistribution:
  #   - playoff_prob, division_title_prob, first_round_bye_prob, wins_p10, wins_p90: from
  #     run_playoff_odds_engine() (CACHE_PLAYOFF_ODDS), which simulates the rest of the regular
  #     season N_SEASON_SIMULATIONS times and tallies, per trial, the 14-team field, each
  #     division winner, each conference's #1 seed and every team's final win total.
  #   - conf_champ_prob, super_bowl_prob: from run_playoff_simulator()
  #     (CACHE_PLAYOFF_SIMULATION), which simulates the bracket for the current 14-team field.
  #     A team outside that field never appears in the simulated bracket, so its simulated
  #     probability is 0 and that is what is published.
  required_odds_cols <- c("playoff_prob", "division_win_prob", "bye_prob", "wins_p10", "wins_p25", "wins_p75", "wins_p90")
  missing_odds_cols <- setdiff(required_odds_cols, names(playoff_field_odds))
  if (length(missing_odds_cols) > 0) {
    stop(sprintf("CACHE_PLAYOFF_ODDS is missing %s - re-run run_playoff_odds_engine() before exporting.",
                 paste(missing_odds_cols, collapse = ", ")))
  }

  all_tms <- ratings_df$team
  standings_calc_df <- data.frame(
    team = all_tms,
    division = unname(NFL_DIVISIONS[all_tms]),
    stringsAsFactors = FALSE
  )
  standings_calc_df$conference <- ifelse(grepl("^AFC", standings_calc_df$division), "AFC", "NFC")

  po_idx <- match(standings_calc_df$team, playoff_field_odds$team)
  standings_calc_df$raw_po <- ifelse(!is.na(po_idx), playoff_field_odds$playoff_prob[po_idx], NA_real_)
  standings_calc_df$playoff_prob <- standings_calc_df$raw_po
  standings_calc_df$playoff_prob_unavailable_reason <- ifelse(
    is.na(po_idx),
    "Team absent from CACHE_PLAYOFF_ODDS simulation field",
    NA_character_
  )
  standings_calc_df$division_title_prob <- playoff_field_odds$division_win_prob[po_idx]
  standings_calc_df$first_round_bye_prob <- playoff_field_odds$bye_prob[po_idx]
  standings_calc_df$wins_p10 <- playoff_field_odds$wins_p10[po_idx]
  standings_calc_df$wins_p25 <- playoff_field_odds$wins_p25[po_idx]
  standings_calc_df$wins_p75 <- playoff_field_odds$wins_p75[po_idx]
  standings_calc_df$wins_p90 <- playoff_field_odds$wins_p90[po_idx]

  ps_idx <- match(standings_calc_df$team, sim_field$team)
  standings_calc_df$conf_champ_prob <- ifelse(!is.na(ps_idx), sim_field$conference_championship_win_prob[ps_idx], 0)
  standings_calc_df$super_bowl_prob <- ifelse(!is.na(ps_idx), sim_field$super_bowl_win_prob[ps_idx], 0)

  prob_map <- setNames(split(standings_calc_df, seq_len(nrow(standings_calc_df))), standings_calc_df$team)

  # ---- Schedule-derived completed-game count (issue #44) ----
  # schedule_games_completed: how many CURRENT_SEASON regular-season games each of the 32
  # NFL_TEAMS has actually finished, counted straight off CACHE_SCHEDULES (a game counts once
  # both final scores are non-NA; postseason rows are excluded via game_type == "REG" so the
  # value stays comparable to games_played, which is regular-season-scoped).
  #
  # Why this is published at all: `games_played` below arrives via ratings_df out of
  # team_ratings_engine.R, i.e. through the model's team-stats path. The web contract tests
  # (web/tests/contracts/) can only read web/public/data/*.json - they cannot open cache/*.rds -
  # so without a schedule-derived figure in the payload they had no ground truth to check
  # games_played against, and had to fall back on a league-wide spread heuristic that byes and
  # in-progress weeks make unreliable later in the season.
  #
  # This is deliberately a SECOND, INDEPENDENT derivation, not a copy of games_played: the two
  # must agree exactly, and invariants.test.ts asserts that per team. A mismatch means one of the
  # upstream caches is stale relative to the other (e.g. ratings exported from last week's run
  # against this week's schedule), which is precisely the data-freshness defect that must block
  # the daily 09:00 redeploy.
  sched_completed_df <- sch_raw[
    sch_raw$season == CURRENT_SEASON &
      sch_raw$game_type == "REG" &
      !is.na(sch_raw$home_score) &
      !is.na(sch_raw$away_score),
  ]
  sched_completed_counts <- table(c(sched_completed_df$home_team, sched_completed_df$away_team))
  # Every team in NFL_TEAMS gets an entry; a team with no completed games (preseason, or a
  # franchise on a week-1 bye in a hypothetical format) must publish 0, not go missing.
  sched_games_lookup <- setNames(
    as.integer(sched_completed_counts[names(NFL_TEAMS)]),
    names(NFL_TEAMS)
  )
  sched_games_lookup[is.na(sched_games_lookup)] <- 0L


  standings_list <- list()
  for (i in seq_len(nrow(ratings_df))) {
    row <- ratings_df[i, ]
    tm <- row$team
    full_name <- as.character(NFL_TEAMS[tm])
    div <- as.character(NFL_DIVISIONS[tm])
    conf <- if (grepl("^AFC", div)) "AFC" else "NFC"
  
    pm <- prob_map[[tm]]
    playoff_prob <- pm$playoff_prob[1]
    div_prob <- pm$division_title_prob[1]
    bye_prob <- pm$first_round_bye_prob[1]
    conf_prob <- pm$conf_champ_prob[1]
    sb_prob <- pm$super_bowl_prob[1]

    # Forward projected wins from completed + remaining matchups (null with reason if absent)
    fw_match <- forward_wins_df[forward_wins_df$team == tm, ]
    proj_wins <- if (nrow(fw_match) > 0) fw_match$total_proj_wins[1] else NA_real_
    proj_wins_reason <- if (is.na(proj_wins)) "No completed or projected matchup rows for team" else NULL
    po_reason <- if (is.na(playoff_prob)) pm$playoff_prob_unavailable_reason[1] else NULL
    # 10th / 25th / 75th / 90th percentiles of this team's simulated final win totals (issue #251).
    p10_wins <- round(pm$wins_p10[1], 1)
    p25_wins <- round(pm$wins_p25[1], 1)
    p75_wins <- round(pm$wins_p75[1], 1)
    p90_wins <- round(pm$wins_p90[1], 1)
  
    row_obj <- list(
      team                = tm,
      team_name           = full_name,
      conference          = conf,
      division            = div,
      rank                = row$rank,
      games_played        = as.integer(row$reg_games_played),
      schedule_games_completed = as.integer(sched_games_lookup[[tm]]),
      power_rating        = round(row$power_rating, 2),
      prior_season_rating = round(row$prior_season_rating, 2),
      off_epa_roll        = round(row$off_epa_per_play_roll, 3),
      def_epa_roll        = round(row$def_epa_per_play_allowed_roll, 3),
      net_epa_roll        = round(row$off_epa_per_play_roll - row$def_epa_per_play_allowed_roll, 3),
      points_for          = as.integer(row$reg_points_for),
      points_against      = as.integer(row$reg_points_against),
      point_diff          = as.integer(row$reg_points_for - row$reg_points_against),
      projected_wins      = proj_wins,
      wins_p10            = p10_wins,
      wins_p25            = p25_wins,
      wins_p75            = p75_wins,
      wins_p90            = p90_wins,
      playoff_prob        = if (!is.na(playoff_prob)) round(playoff_prob, 3) else NA_real_,
      division_title_prob = if (!is.na(div_prob)) round(div_prob, 3) else NA_real_,
      first_round_bye_prob= if (!is.na(bye_prob)) round(bye_prob, 3) else NA_real_,
      conf_champ_prob     = round(conf_prob, 4),
      super_bowl_prob     = round(sb_prob, 4)
    )
    if (!is.null(proj_wins_reason)) row_obj$projected_wins_unavailable_reason <- proj_wins_reason
    if (!is.null(po_reason)) row_obj$playoff_prob_unavailable_reason <- po_reason
    standings_list[[length(standings_list) + 1]] <- row_obj
  }

  standings_data <- list(
    generated_at = generated_at_utc,
    season       = CURRENT_SEASON,
    total_teams  = length(standings_list),
    teams        = standings_list
  )
  # A failure leaves the file without the fields and says so loudly (NFL_analytics#458).
  standings_data <- tryCatch(attach_standings_standard_scores(standings_data), error = function(e) {
    log_warn(sprintf("[TEAM STANDARD SCORES] standings_projections.json: fields not added (%s)", conditionMessage(e)),
             script = "export_web_datasets")
    standings_data
  })
  write_json_clean(standings_data, "standings_projections.json")

  # ------------------------------------------------------------------------------
  # 3. Weekly Matchup Projections (matchups_current_week.json)
  # ------------------------------------------------------------------------------
  cat(">>> [3/8] Exporting weekly matchup projections (full season & historical)...\n")
  matchups_df <- readRDS(CACHE_PROJECTED_MATCHUPS)
  schedules_df <- if (file.exists(CACHE_SCHEDULES)) readRDS(CACHE_SCHEDULES) else data.frame()
  fatigue_df <- if (file.exists(CACHE_FATIGUE_METRICS)) readRDS(CACHE_FATIGUE_METRICS) else data.frame()
  acc_obj <- if (file.exists(CACHE_ACCURACY_HISTORY)) readRDS(CACHE_ACCURACY_HISTORY) else NULL
  pred_log_df <- if (file.exists(CACHE_PREDICTION_ACCURACY_LOG)) {
    tryCatch(readRDS(CACHE_PREDICTION_ACCURACY_LOG), error = function(e) NULL)
  } else {
    NULL
  }

  # Build prediction accuracy log map for entering power ratings and forecast provenance
  pred_log_map <- list()
  if (!is.null(pred_log_df) && nrow(pred_log_df) > 0) {
    for (pi in seq_len(nrow(pred_log_df))) {
      pgid <- as.character(pred_log_df$game_id[pi])
      pred_log_map[[pgid]] <- pred_log_df[pi, ]
    }
  }

  # Build historical graded predictions map
  graded_map <- list()
  if (!is.null(acc_obj) && "newly_graded_games" %in% names(acc_obj)) {
    all_graded <- do.call(rbind, acc_obj[["newly_graded_games"]])
    if (!is.null(all_graded) && nrow(all_graded) > 0) {
      for (gi in seq_len(nrow(all_graded))) {
        gkey <- as.character(all_graded$game_key[gi])
        graded_map[[gkey]] <- all_graded[gi, ]
      }
    }
  }

  # Regular season only (NFL_analytics#506): active_week, available_weeks,
  # total_games, the matchup rows and the game files all follow from s26.
  s26 <- regular_season_games(schedules_df)
  s26 <- s26[s26$season == CURRENT_SEASON, ]

  # ----------------------------------------------------------------------------
  # Determine the active (currently-in-progress / next-up) NFL week.
  #
  # RULE: the lowest CURRENT_SEASON week in CACHE_SCHEDULES whose LAST scheduled
  # gameday has not yet passed (max(gameday) >= today). If every week's slate is
  # already in the past (the regular season is over), fall back to the final
  # scheduled week.
  #
  # Why not the previous rule, min(CACHE_PROJECTED_MATCHUPS$week): that cache
  # holds only remaining/unplayed games, so min(week) is a *proxy* for "earliest
  # unplayed week" that collapses as soon as one single early game is postponed,
  # rescheduled or simply left ungraded - one stale row pins the entire published
  # site to a week that finished weeks ago (observed defect: the site published
  # active_week = 6 well into week 7). The same fragility applies to any
  # "lowest week that still has an unplayed game" rule read off the schedule.
  #
  # The rule used here is purely calendar-based, off CACHE_SCHEDULES' real
  # `gameday` column, so a single lingering unplayed or postponed game in an
  # otherwise-finished week cannot hold the site back: that week's max(gameday)
  # is in the past, so the week is skipped regardless of its results. Using
  # max(gameday) rather than min(gameday) keeps the week "active" across its own
  # Thursday-through-Monday slate instead of flipping forward mid-week.
  # ----------------------------------------------------------------------------
  active_week <- local({
    wk <- as.integer(s26$week)
    gd <- as.Date(as.character(s26$gameday))
    ok <- !is.na(wk) & !is.na(gd)
    if (!any(ok)) {
      return(if (nrow(matchups_df) > 0) min(as.integer(matchups_df$week), na.rm = TRUE) else NA_integer_)
    }
    wk <- wk[ok]
    gd <- gd[ok]
    last_gameday <- as.Date(tapply(gd, wk, max), origin = "1970-01-01")
    weeks <- as.integer(names(last_gameday))
    not_finished <- weeks[last_gameday >= Sys.Date()]
    if (length(not_finished) > 0) min(not_finished) else max(weeks)
  })
  available_weeks <- sort(unique(as.integer(s26$week)))

  # ----------------------------------------------------------------------------
  # 1b. Gallery freshness rule (needs active_week, hence after section 3's derivation).
  # Per-week PNGs (week<N>_*.png) are shown only for the active week; GIFs only if their
  # cache/ file was modified within MEDIA_GIF_MAX_AGE_DAYS. Rule lives in
  # web_media_filter.R. Excluded files are dropped from the index AND deleted from
  # WEB_ANIM_DIR so the deployed bundle matches the index (assets contract test).
  # ----------------------------------------------------------------------------
  if (length(media_index) > 0L) {
    media_names <- vapply(media_index, function(m) m$filename, character(1))
    media_sel <- select_publishable_media(media_names,
                                          file.mtime(file.path(CACHE_DIR, media_names)),
                                          active_week, Sys.time(), MEDIA_GIF_MAX_AGE_DAYS)
    for (k in which(!media_sel$keep)) {
      log_info(sprintf("export_web_datasets: gallery excludes %s (%s)",
                       media_sel$filename[k], media_sel$reason[k]))
      stale_dest <- file.path(WEB_ANIM_DIR, media_sel$filename[k])
      if (file.exists(stale_dest)) unlink(stale_dest)
    }
    media_index <- media_index[media_sel$keep]
    write_json_clean(media_index, "visual_media_index.json", na = "null")
    if (exists("rebuild_record_note", mode = "function"))   # NFL_analytics#467, as above
      rebuild_record_note(file.path(WEB_DATA_DIR, "visual_media_index.json"))
  }

  all_matchups_list <- list()

  for (i in seq_len(nrow(s26))) {
    gid <- as.character(s26$game_id[i])
    wk <- as.integer(s26$week[i])
    ht <- as.character(s26$home_team[i])
    at <- as.character(s26$away_team[i])
  
    gday <- if (!is.na(s26$gameday[i])) as.character(s26$gameday[i]) else "TBD"
    wday <- if (!is.na(s26$weekday[i])) as.character(s26$weekday[i]) else NA_character_
    gtime <- if (!is.na(s26$gametime[i])) as.character(s26$gametime[i]) else NA_character_
    kickoff_reason <- if (is.na(wday) || is.na(gtime)) "Kickoff day/time not yet scheduled" else NULL
  
    h_score <- s26$home_score[i]
    a_score <- s26$away_score[i]
    is_done <- !is.na(h_score) && !is.na(a_score)
  
    h_name <- as.character(NFL_TEAMS[ht])
    a_name <- as.character(NFL_TEAMS[at])
  
    # Fatigue details (null with reason if missing from CACHE_FATIGUE_METRICS)
    h_fat <- fatigue_df[fatigue_df$game_id == gid & fatigue_df$team == ht, ]
    a_fat <- fatigue_df[fatigue_df$game_id == gid & fatigue_df$team == at, ]
    h_rest <- if (nrow(h_fat) > 0 && !is.na(h_fat$rest_days[1])) as.integer(h_fat$rest_days[1]) else NA_integer_
    a_rest <- if (nrow(a_fat) > 0 && !is.na(a_fat$rest_days[1])) as.integer(a_fat$rest_days[1]) else NA_integer_
    h_miles <- if (nrow(h_fat) > 0 && !is.na(h_fat$travel_miles[1])) as.integer(h_fat$travel_miles[1]) else NA_integer_
    a_miles <- if (nrow(a_fat) > 0 && !is.na(a_fat$travel_miles[1])) as.integer(a_fat$travel_miles[1]) else NA_integer_
    rest_travel_reason <- if (is.na(h_rest) || is.na(a_rest) || is.na(h_miles) || is.na(a_miles)) {
      "Rest/travel metrics unavailable for this matchup"
    } else NULL
  
    # Check if in future projected matchups
    proj_match <- matchups_df[matchups_df$game_id == gid, ]
  
    # Check if in historical graded map: target key: "<CURRENT_SEASON>|wk|away_name|home_name"
    hist_key <- paste0(CURRENT_SEASON, "|", wk, "|", a_name, "|", h_name)
    hist_record <- graded_map[[hist_key]]
    log_record <- pred_log_map[[gid]]
  
    if (nrow(proj_match) > 0 && !is_done) {
      has_proj <- TRUE
      proj_margin <- round(proj_match$projected_margin[1], 1) + 0
      h_win_prob <- round(proj_match$home_win_prob[1], 3)
      a_win_prob <- round(1 - h_win_prob, 3)
      h_pwr <- round(proj_match$home_power_rating[1], 2)
      a_pwr <- round(proj_match$away_power_rating[1], 2)
      act_winner <- NULL
      pred_correct <- NULL
    } else {
      if (!is.null(log_record) || !is.null(hist_record)) {
        has_proj <- TRUE
        proj_margin <- if (!is.null(log_record) && !is.na(log_record[["projected_margin"]])) {
          round(as.numeric(log_record[["projected_margin"]]), 1) + 0
        } else if (!is.null(hist_record[["projected_margin"]]) && !is.na(hist_record[["projected_margin"]])) {
          round(as.numeric(hist_record[["projected_margin"]]), 1) + 0
        } else {
          NULL
        }

        pred_prob <- if (!is.null(log_record) && !is.na(log_record$home_win_prob)) {
          as.numeric(log_record$home_win_prob)
        } else {
          as.numeric(hist_record$predicted_win_prob)
        }
        h_win_prob <- round(pred_prob, 3)
        a_win_prob <- round(1 - h_win_prob, 3)

        pred_winner <- if (!is.null(proj_margin)) {
          if (proj_margin > 0) h_name else a_name
        } else if (!is.null(log_record) && !is.na(log_record$predicted_winner)) {
          as.character(NFL_TEAMS[as.character(log_record$predicted_winner)])
        } else {
          as.character(hist_record$predicted_winner)
        }

        graded <- grade_matchup_result(h_score, a_score, h_name, a_name, proj_margin, pred_winner)
        act_winner <- graded$actual_winner
        pred_correct <- graded$prediction_correct

        # Look up entering power ratings from prediction accuracy log, eliminating 0.0
        if (!is.null(log_record) && !is.na(log_record$home_power_rating) && !is.na(log_record$away_power_rating)) {
          h_pwr <- round(as.numeric(log_record$home_power_rating), 2)
          a_pwr <- round(as.numeric(log_record$away_power_rating), 2)
        } else {
          h_pwr <- NULL
          a_pwr <- NULL
        }
      } else {
        has_proj <- FALSE
        if (is_done) {
          if (h_score > a_score) {
            act_winner <- h_name
          } else if (a_score > h_score) {
            act_winner <- a_name
          } else {
            act_winner <- NULL
          }
        } else {
          act_winner <- NULL
        }
        pred_correct <- NULL
        proj_margin <- NULL
        h_win_prob <- NULL
        a_win_prob <- NULL
        h_pwr <- NULL
        a_pwr <- NULL
      }
    }

    matchup_obj <- list(
      game_id           = gid,
      season            = CURRENT_SEASON,
      week              = wk,
      gameday           = gday,
      weekday           = wday,
      gametime          = gtime,
      home_team         = ht,
      home_team_name    = h_name,
      away_team         = at,
      away_team_name    = a_name,
      home_power_rating = h_pwr,
      away_power_rating = a_pwr,
      has_projection    = has_proj,
      projected_margin  = proj_margin,
      home_win_prob     = h_win_prob,
      away_win_prob     = a_win_prob,
      home_rest_days    = h_rest,
      away_rest_days    = a_rest,
      rest_diff         = if (!is.na(h_rest) && !is.na(a_rest)) h_rest - a_rest else NA_integer_,
      home_travel_miles = h_miles,
      away_travel_miles = a_miles,
      is_completed      = is_done,
      has_box_score     = FALSE,
      has_game_detail   = FALSE,
      home_score        = if (is_done) as.integer(h_score) else NULL,
      away_score        = if (is_done) as.integer(a_score) else NULL,
      actual_winner     = act_winner,
      prediction_correct= pred_correct
    )
    if (!is.null(kickoff_reason)) matchup_obj$kickoff_unavailable_reason <- kickoff_reason
    if (!is.null(rest_travel_reason)) matchup_obj$rest_travel_unavailable_reason <- rest_travel_reason
    all_matchups_list[[length(all_matchups_list) + 1]] <- matchup_obj
  }

  # Build/update per-game detail JSON files using the in-memory slate forecast
  # (Single-run pipeline guarantee: game files built before final flags & slate serialization)
  build_game_details(matchups_list = all_matchups_list)

  # Set has_box_score and has_game_detail based on game files present after builder run
  for (i in seq_along(all_matchups_list)) {
    gid <- all_matchups_list[[i]]$game_id
    game_file_exists <- file.exists(file.path(WEB_GAMES_DIR, paste0(gid, ".json")))
    all_matchups_list[[i]]$has_box_score <- game_file_exists
    all_matchups_list[[i]]$has_game_detail <- game_file_exists
  }

  matchups_data <- list(
    generated_at    = generated_at_utc,
    active_week     = active_week,
    available_weeks = available_weeks,
    total_games     = length(all_matchups_list),
    matchups        = all_matchups_list
  )
  write_json_clean(matchups_data, "matchups_current_week.json")

  # ------------------------------------------------------------------------------
  # 4. Team EPA & Efficiency Profiles (team_epa_profiles.json)
  # ------------------------------------------------------------------------------
  cat(">>> [4/8] Exporting team EPA efficiency profiles...\n")
  epa_df <- readRDS(CACHE_EPA_METRICS)

  # Get the latest rolling row per team
  epa_split <- split(epa_df, epa_df$team)
  team_epa_list <- list()

  for (tm in names(NFL_TEAMS)) {
    div <- as.character(NFL_DIVISIONS[tm])
    conf <- if (grepl("^AFC", div)) "AFC" else "NFC"
  
    if (tm %in% names(epa_split)) {
      sub <- epa_split[[tm]]
      # Latest available row
      last_row <- sub[nrow(sub), ]
    
      epa_na <- function(val, digits, scale = 1) {
        if (!is.na(val)) round(val * scale, digits) else NA_real_
      }
      epa_reasons <- list()
      check_epa <- function(field, val) {
        if (is.na(val)) epa_reasons[[field]] <<- "Insufficient play-by-play sample in rolling window"
      }
      check_epa("off_cpoe", last_row$off_cpoe_roll)
      check_epa("off_early_down_epa", last_row$off_epa_early_down_roll)
      check_epa("off_money_down_epa", last_row$off_epa_money_down_roll)
      check_epa("def_early_down_epa", last_row$def_epa_early_down_allowed_roll)
      check_epa("def_money_down_epa", last_row$def_epa_money_down_allowed_roll)
      check_epa("off_redzone_success", last_row$off_redzone_success_rate_roll)
      check_epa("def_redzone_success", last_row$def_redzone_success_rate_allowed_roll)
      check_epa("off_explosive_rate", last_row$off_explosive_rate_roll)
      check_epa("def_explosive_rate", last_row$def_explosive_rate_allowed_roll)

      epa_obj <- list(
        generated_at         = generated_at_utc,
        team                 = tm,
        team_name            = as.character(NFL_TEAMS[tm]),
        conference           = conf,
        division             = div,
        games_in_sample      = as.integer(last_row$games_in_window),
        off_epa_per_play     = round(last_row$off_epa_per_play_roll, 3),
        def_epa_per_play     = round(last_row$def_epa_per_play_allowed_roll, 3),
        net_epa_per_play     = round(last_row$off_epa_per_play_roll - last_row$def_epa_per_play_allowed_roll, 3),
        off_success_rate     = round(last_row$off_success_rate_roll * 100, 1),
        def_success_rate     = round(last_row$def_success_rate_allowed_roll * 100, 1),
        off_cpoe             = epa_na(last_row$off_cpoe_roll, 2),
        off_early_down_epa   = epa_na(last_row$off_epa_early_down_roll, 3),
        off_money_down_epa   = epa_na(last_row$off_epa_money_down_roll, 3),
        def_early_down_epa   = epa_na(last_row$def_epa_early_down_allowed_roll, 3),
        def_money_down_epa   = epa_na(last_row$def_epa_money_down_allowed_roll, 3),
        off_redzone_success  = epa_na(last_row$off_redzone_success_rate_roll, 1, 100),
        def_redzone_success  = epa_na(last_row$def_redzone_success_rate_allowed_roll, 1, 100),
        off_explosive_rate   = epa_na(last_row$off_explosive_rate_roll, 1, 100),
        def_explosive_rate   = epa_na(last_row$def_explosive_rate_allowed_roll, 1, 100)
      )
      if (length(epa_reasons) > 0) epa_obj$unavailable_reasons <- epa_reasons
      team_epa_list[[length(team_epa_list) + 1]] <- epa_obj
    }
  }
  # A failure leaves team_epa_profiles.json without the fields, does not
  # rewrite the sidecar, and says so loudly (NFL_analytics#458).
  ep_ss <- tryCatch(attach_team_epa_standard_scores(team_epa_list, CURRENT_SEASON), error = function(e) {
    log_warn(sprintf("[TEAM STANDARD SCORES] team_epa_profiles.json: fields and sidecar not written (%s)", conditionMessage(e)),
             script = "export_web_datasets")
    NULL
  })
  if (!is.null(ep_ss)) {
    team_epa_list <- ep_ss$rows
    write_json_clean(ep_ss$block, "team_epa_profiles.standard_scores.json")
    # Gate H ages this undated file by when it was rebuilt (NFL_analytics#456).
    if (exists("rebuild_record_note", mode = "function"))
      rebuild_record_note(file.path(WEB_DATA_DIR, "team_epa_profiles.standard_scores.json"))
  }
  write_json_clean(team_epa_list, "team_epa_profiles.json")

  # ------------------------------------------------------------------------------
  # 5. Playoff Picture & 14-Team Bracket (playoff_picture.json)
  # ------------------------------------------------------------------------------
  cat(">>> [5/8] Exporting playoff picture & bracket simulation...\n")
  afc_field <- sim_field[sim_field$conference == "AFC", ]
  nfc_field <- sim_field[sim_field$conference == "NFC", ]

  format_seed_list <- function(df) {
    df <- df[order(df$seed), ]
    res <- list()
    for (i in seq_len(nrow(df))) {
      row <- df[i, ]
      tm <- row$team
      # All four round probabilities share one precision: rounding them
      # differently let a later round read higher than an earlier one
      # (CLE 2026-11-23: conference showed 0, Super Bowl 0.0001).
      res[[length(res) + 1]] <- list(
        seed                 = as.integer(row$seed),
        team                 = tm,
        team_name            = as.character(NFL_TEAMS[tm]),
        division             = as.character(row$division),
        role                 = as.character(row$role),
        win_pct              = round(row$win_pct, 3),
        power_rating         = round(row$power_rating, 2),
        wild_card_win_prob   = if (is.na(row$wild_card_win_prob)) 1.0 else round(row$wild_card_win_prob, 4),
        divisional_win_prob  = round(row$divisional_win_prob, 4),
        conf_champ_win_prob  = round(row$conference_championship_win_prob, 4),
        super_bowl_win_prob  = round(row$super_bowl_win_prob, 4)
      )
    }
    res
  }

  # Bubble teams: teams not in the current 14-team field, sorted by simulated playoff probability
  seeded_teams <- sim_field$team
  non_seeded <- standings_calc_df[!standings_calc_df$team %in% seeded_teams, ]
  non_seeded <- non_seeded[order(-non_seeded$playoff_prob), ]

  afc_bubble <- list()
  nfc_bubble <- list()
  for (i in seq_len(nrow(non_seeded))) {
    r <- non_seeded[i, ]
    entry <- list(
      team         = r$team,
      team_name    = as.character(NFL_TEAMS[r$team]),
      division     = as.character(r$division),
      playoff_prob = round(r$playoff_prob, 3)
    )
    if (r$conference == "AFC" && length(afc_bubble) < 4) {
      afc_bubble[[length(afc_bubble) + 1]] <- entry
    } else if (r$conference == "NFC" && length(nfc_bubble) < 4) {
      nfc_bubble[[length(nfc_bubble) + 1]] <- entry
    }
  }

  playoff_data <- list(
    generated_at   = generated_at_utc,
    season         = playoff_sim_obj$season,
    n_simulations  = playoff_sim_obj$n_simulations,
    seeding_method = playoff_sim_obj$seeding_method,
    afc_seeds      = format_seed_list(afc_field),
    nfc_seeds      = format_seed_list(nfc_field),
    afc_bubble     = afc_bubble,
    nfc_bubble     = nfc_bubble
  )
  write_json_clean(playoff_data, "playoff_picture.json")

  # ------------------------------------------------------------------------------
  # 6. Player & QB Composite Profiles (player_qb_profiles.json)
  # ------------------------------------------------------------------------------
  cat(">>> [6/8] Exporting QB & player composite profiles (individual passer stats)...\n")
  rosters_df <- if (file.exists(CACHE_ROSTERS)) readRDS(CACHE_ROSTERS) else data.frame()

  qb_list <- list()
  if (nrow(rosters_df) > 0) {
    # Filter QBs with ACT or INA status (includes rostered starters who are temporarily inactive)
    qbs <- rosters_df[rosters_df$position == "QB" & rosters_df$status %in% c("ACT", "INA"), ]
    # Deduplicate by full name / team
    qbs <- qbs[!duplicated(qbs[, c("team", "full_name")]), ]
  
    # Load player-level stats for accurate individual QB EPA and CPOE
    ps_all <- tryCatch({
      if (requireNamespace("nflreadr", quietly = TRUE)) {
        as.data.frame(nflreadr::load_player_stats(seasons = 2024:CURRENT_SEASON))
      } else {
        data.frame()
      }
    }, error = function(e) {
      data.frame()
    })
  
    # Prepare aggregated stats maps
    qb26_map <- list()
    qb_hist_map <- list()
  
    if (nrow(ps_all) > 0) {
      ps_qb <- ps_all[ps_all$position == "QB" & ps_all$season_type == "REG", ]
    
      # 2026 Season Stats
      ps26 <- ps_qb[ps_qb$season == CURRENT_SEASON, ]
      if (nrow(ps26) > 0) {
        pids26 <- unique(ps26$player_id)
        for (pid in pids26) {
          sub <- ps26[ps26$player_id == pid, ]
          att <- sum(sub$attempts, na.rm = TRUE)
          comp <- sum(sub$completions, na.rm = TRUE)
          p_epa <- sum(sub$passing_epa, na.rm = TRUE)
          r_epa <- sum(sub$rushing_epa, na.rm = TRUE)
          carries <- sum(sub$carries, na.rm = TRUE)
          tot_plays <- att + carries
          epa_play <- if (tot_plays > 0) (p_epa + r_epa) / tot_plays else NA_real_
          cpoe_val <- if (att > 0 && any(!is.na(sub$passing_cpoe))) {
            weighted.mean(sub$passing_cpoe, sub$attempts, na.rm = TRUE)
          } else {
            NA_real_
          }
          qb26_map[[pid]] <- list(
            attempts = att,
            completions = comp,
            epa_per_play = epa_play,
            cpoe = cpoe_val
          )
        }
      }
    
      # Career Multi-Season Stats (2024-2026)
      pids_tot <- unique(ps_qb$player_id)
      for (pid in pids_tot) {
        sub <- ps_qb[ps_qb$player_id == pid, ]
        att <- sum(sub$attempts, na.rm = TRUE)
        p_epa <- sum(sub$passing_epa, na.rm = TRUE)
        r_epa <- sum(sub$rushing_epa, na.rm = TRUE)
        carries <- sum(sub$carries, na.rm = TRUE)
        tot_plays <- att + carries
        epa_play <- if (tot_plays > 0) (p_epa + r_epa) / tot_plays else NA_real_
        cpoe_val <- if (att > 0 && any(!is.na(sub$passing_cpoe))) {
          weighted.mean(sub$passing_cpoe, sub$attempts, na.rm = TRUE)
        } else {
          NA_real_
        }
        qb_hist_map[[pid]] <- list(
          attempts = att,
          epa_per_play = epa_play,
          cpoe = cpoe_val
        )
      }
    }
  
    # Identify primary starter per franchise
    team_starter_map <- list()
    for (tm in unique(qbs$team)) {
      tm_qbs <- qbs[qbs$team == tm, ]
      best_name <- tm_qbs$full_name[1]
      max_att <- -1
      max_exp <- -1
      for (ki in seq_len(nrow(tm_qbs))) {
        q_row <- tm_qbs[ki, ]
        pid <- as.character(q_row$gsis_id)
        att <- if (!is.null(qb26_map[[pid]])) qb26_map[[pid]]$attempts else 0
        exp <- if (!is.na(q_row$years_exp)) as.integer(q_row$years_exp) else 0
        if (att > max_att || (att == max_att && exp > max_exp)) {
          max_att <- att
          max_exp <- exp
          best_name <- q_row$full_name
        }
      }
      team_starter_map[[tm]] <- best_name
    }
  
    for (i in seq_len(nrow(qbs))) {
      q <- qbs[i, ]
      tm <- q$team
      full_name <- q$full_name
      pid <- as.character(q$gsis_id)
      headshot <- if (!is.na(q$headshot_url) && nchar(q$headshot_url) > 5) q$headshot_url else paste0("https://a.espncdn.com/i/headshots/nfl/players/full/", q$espn_id, ".png")
    
      is_starter <- (full_name == team_starter_map[[tm]])
      years <- if (!is.na(q$years_exp)) as.integer(q$years_exp) else 0L

      s26 <- qb26_map[[pid]]
      s_hist <- qb_hist_map[[pid]]
      att26 <- if (!is.null(s26)) s26$attempts else 0L
      att_tot <- if (!is.null(s_hist)) s_hist$attempts else 0L

      # Publish raw season (CURRENT_SEASON) or raw career (2024:CURRENT_SEASON) figures
      # subject to the NFL_QB_MIN_ATTEMPTS qualification floor (no priors).
      if (att26 >= NFL_QB_MIN_ATTEMPTS) {
        epa_val <- s26$epa_per_play
        cpoe_val <- s26$cpoe
        stat_basis <- "2026"
      } else if (att_tot >= NFL_QB_MIN_ATTEMPTS) {
        epa_val <- s_hist$epa_per_play
        cpoe_val <- s_hist$cpoe
        stat_basis <- "2024-2026"
      } else {
        epa_val <- NA_real_
        cpoe_val <- NA_real_
        stat_basis <- NA_character_
      }

      jersey_num <- if (!is.na(q$jersey_number)) as.integer(q$jersey_number) else NA_integer_
      epa_out <- if (!is.na(epa_val)) round(epa_val, 3) else NA_real_
      cpoe_out <- if (!is.na(cpoe_val)) round(cpoe_val, 2) else NA_real_
      qb_obj <- list(
        generated_at    = generated_at_utc,
        player_name     = full_name,
        team            = tm,
        jersey_number   = jersey_num,
        years_exp       = years,
        college         = if (!is.na(q$college)) as.character(q$college) else "N/A",
        depth_position  = if (!is.na(q$depth_chart_position)) as.character(q$depth_chart_position) else "QB",
        headshot_url    = headshot,
        off_epa_roll    = epa_out,
        off_cpoe_roll   = cpoe_out,
        status          = as.character(q$status),
        is_starter      = is_starter,
        attempts_2026   = as.integer(att26),
        attempts_career = as.integer(att_tot),
        stat_basis      = stat_basis
      )
      below_floor_reason <- sprintf(
        "Fewer than %d pass attempts in 2026 and 2024-2026 (n=%d)",
        NFL_QB_MIN_ATTEMPTS,
        as.integer(att_tot)
      )
      if (is.na(jersey_num)) qb_obj$jersey_unavailable_reason <- "Jersey number not listed in roster cache"
      if (is.na(epa_out)) {
        qb_obj$epa_unavailable_reason <- if (is.na(stat_basis)) below_floor_reason else "No passing or rushing plays recorded"
      }
      if (is.na(cpoe_out)) {
        qb_obj$cpoe_unavailable_reason <- if (is.na(stat_basis)) below_floor_reason else "No passing attempts with CPOE recorded"
      }
      qb_list[[length(qb_list) + 1]] <- qb_obj
    }
  }
  write_json_clean(qb_list, "player_qb_profiles.json")
  # Percentile and z-score fields (front-office#386): added to the file just
  # written; existing keys are never changed. A failure leaves the file as written.
  local({
    f <- file.path(unique(c(if (exists("PROJECT_DIR")) PROJECT_DIR, getwd())), "R", "players_standard_scores.R")
    f <- f[file.exists(f)]
    if (length(f)) {
      sys.source(f[1], envir = globalenv())
      ps_attach_published("qb_profiles", file.path(WEB_DATA_DIR, "player_qb_profiles.json"))
    } else log_warn("[STANDARD SCORES] R/players_standard_scores.R not found; player_qb_profiles.json fields not added",
                    script = "export_web_datasets")
  })

  # ------------------------------------------------------------------------------
  # 7. Model Diagnostics & Reliability (model_diagnostics.json)
  # ------------------------------------------------------------------------------
  cat(">>> [7/8] Exporting model diagnostics & calibration data...\n")
  acc_obj <- readRDS(CACHE_ACCURACY_HISTORY)

    # Dynamic calibration curve from graded outcomes (DATA-3)
    calib_curve <- list()
    if ("newly_graded_games" %in% names(acc_obj)) {
      all_g <- do.call(rbind, acc_obj[["newly_graded_games"]])
      all_g <- all_g[!is.na(all_g$actual_winner), , drop = FALSE]  # a tie has no winner (#460)
      if (!is.null(all_g) && nrow(all_g) > 0) {
        parts <- strsplit(as.character(all_g$game_key), "\\|")
        all_g$home_team_name <- sapply(parts, function(p) p[4])
        all_g$home_win <- ifelse(all_g$actual_winner == all_g$home_team_name, 1, 0)
      
        breaks <- seq(0.0, 1.0, by = 0.1)
        all_g$bin_idx <- findInterval(all_g$predicted_win_prob, breaks, rightmost.closed = TRUE, all.inside = TRUE)
      
        for (b in 1:10) {
          low <- breaks[b]
          high <- breaks[b + 1]
          sub_g <- all_g[all_g$bin_idx == b, ]
          cnt <- nrow(sub_g)
          mid <- round((low + high) / 2, 2)
          win_rate <- if (cnt > 0) round(mean(sub_g$home_win), 2) else NA_real_
          calib_curve[[b]] <- list(
            bin = sprintf("%.1f - %.1f", low, high),
            predicted_mid = mid,
            actual_win_rate = win_rate,
            count = cnt
          )
        }
      }
    }
    calib_unavailable_reason <- if (length(calib_curve) == 0) {
      "No graded games available to build calibration curve"
    } else {
      NULL
    }

  # Owner Decision D1: Strict separation between genuine pregame headline forecasts
  # (log_source == "LOGGED_PREGAME") and historical backtest records
  # (log_source == "BACKTEST_PREWEEK").
  track_blocks <- build_prediction_track_record_blocks(regular_season_rows(pred_log_df, schedules_df))
  genuine_block <- track_blocks$genuine_pregame
  backtest_block <- track_blocks$historical_backtest

  diagnostics_data <- list(
    generated_at        = generated_at_utc,
    season              = acc_obj$season,
    last_evaluated      = as.character(acc_obj$run_timestamp),
    n_games_graded      = as.integer(acc_obj$n_games_graded),
    # Ties behind the latest row, by game id (#460). completed games = graded + these.
    ties_left_out       = as.list(ties_left_out_game_ids(tail(acc_obj$ties_left_out, 1), schedules_df)),
    overall_accuracy    = round(acc_obj$overall_accuracy * 100, 1),
    overall_brier       = round(acc_obj$overall_brier, 4),
    overall_logloss     = round(acc_obj$overall_logloss, 4),
    brier_baseline      = 0.2500, # 50/50 naive guessing benchmark
    brier_improvement   = round((0.2500 - acc_obj$overall_brier) / 0.2500 * 100, 2),
    margin_sigma        = NFL_MARGIN_SIGMA,
    home_field_adv      = NFL_HCA,
    # Pure endogenous ensemble (see team_ratings_engine.R's projected_margin calc): 50% Ridge-Massey
    # margin + 50% Elo margin when live Elo is available for both teams, falling back to 100% Ridge
    # when it is not.
    ensemble_weights    = list(
      ridge_massey          = 0.50,
      elo_dynamic           = 0.50,
      ridge_massey_fallback = 1.00
    ),
    calibration_curve   = calib_curve,
    genuine_pregame     = genuine_block,
    historical_backtest = backtest_block
  )
  if (!is.null(calib_unavailable_reason)) {
    diagnostics_data$calibration_unavailable_reason <- calib_unavailable_reason
  }
  # Assigning NULL adds no key: the pages read an absent block as not available.
  diagnostics_data$production_backtest <- production_backtest_block(
    read_production_backtest(file.path(CACHE_DIR, "model_comparison_backtest.rds")))
  write_json_clean(diagnostics_data, "model_diagnostics.json")

  write_nfl_variant_comparison(
    pergame_path = file.path(CACHE_DIR, "model_comparison_pergame.rds"),
    out_path     = WEB_JSON_VARIANT_COMPARISON,
    generated_at = generated_at_utc
  )
  cat(sprintf("  OK Exported: variant_comparison.json (%.1f KB)\n",
              file.size(WEB_JSON_VARIANT_COMPARISON) / 1024))

  # ------------------------------------------------------------------------------
  # 8. Salary Cap & Contract Data (salary_cap_profiles.json)
  # ------------------------------------------------------------------------------
  cat(">>> [8/8] Exporting salary cap profiles & contract allocations...\n")
  tryCatch({
    if (requireNamespace("nflreadr", quietly = TRUE)) {
      contracts_raw <- nflreadr::load_contracts()
      # OTC_TEAM_ABBR (config.R): OverTheCap nickname -> nflverse abbreviation.
      otc_team_map <- OTC_TEAM_ABBR
      c_active <- contracts_raw[contracts_raw$is_active == TRUE, ]
      c_active$team_clean <- otc_team_map[c_active$team]
      c_active <- c_active[!is.na(c_active$team_clean), ]

      position_group <- function(pos) {
        pos <- toupper(trimws(pos))
        if (pos %in% c("QB")) return("Quarterback")
        if (pos %in% c("RB", "FB")) return("Running Back")
        if (pos %in% c("WR")) return("Wide Receiver")
        if (pos %in% c("TE")) return("Tight End")
        if (pos %in% c("T", "OT", "LT", "RT", "G", "OG", "LG", "RG", "C", "OL")) return("Offensive Line")
        if (pos %in% c("ED", "EDGE", "DE", "DL", "DT", "NT", "IDL")) return("Defensive Line / Edge")
        if (pos %in% c("LB", "ILB", "OLB", "MLB")) return("Linebacker")
        if (pos %in% c("CB", "S", "FS", "SS", "DB")) return("Secondary")
        if (pos %in% c("K", "P", "LS")) return("Special Teams")
        return("Other")
      }
      c_active$pos_group <- sapply(c_active$position, position_group)

      top_contracts <- head(c_active[order(-as.numeric(c_active$apy)), ], 100)
      top_contracts_list <- lapply(1:nrow(top_contracts), function(i) {
        row <- top_contracts[i, ]
        val_num <- round(as.numeric(row$value), 2)
        guar_num <- round(pmin(as.numeric(row$guaranteed), val_num), 2)
        list(
          player = as.character(row$player),
          position = as.character(row$position),
          pos_group = as.character(row$pos_group),
          team = as.character(row$team_clean),
          value = val_num,
          apy = round(as.numeric(row$apy), 2),
          guaranteed = guar_num,
          apy_cap_pct = round(as.numeric(row$apy_cap_pct) * 100, 2),
          years = as.integer(row$years),
          year_signed = as.integer(row$year_signed)
        )
      })

      all_teams <- sort(unique(unname(otc_team_map)))

      teams_cap_list <- lapply(all_teams, function(tm) {
        tm_contracts <- c_active[c_active$team_clean == tm, ]
        total_active_apy <- sum(tm_contracts$apy, na.rm = TRUE)
        total_guaranteed <- sum(tm_contracts$guaranteed, na.rm = TRUE)

        groups <- c("Quarterback", "Wide Receiver", "Offensive Line", "Defensive Line / Edge", "Secondary", "Linebacker", "Running Back", "Tight End", "Special Teams")
        pos_breakdown <- list()
        for (grp in groups) {
          grp_c <- tm_contracts[tm_contracts$pos_group == grp, ]
          grp_apy <- sum(grp_c$apy, na.rm = TRUE)
          pos_breakdown[[grp]] <- list(
            apy = round(grp_apy, 2),
            pct = round(if (total_active_apy > 0) (grp_apy / total_active_apy) * 100 else 0, 1),
            count = nrow(grp_c)
          )
        }

        top_tm <- head(tm_contracts[order(-as.numeric(tm_contracts$apy)), ], 3)
        top_paid <- lapply(1:nrow(top_tm), function(j) {
          list(
            player = as.character(top_tm$player[j]),
            position = as.character(top_tm$position[j]),
            apy = round(as.numeric(top_tm$apy[j]), 2),
            guaranteed = round(as.numeric(top_tm$guaranteed[j]), 2)
          )
        })

        # NOTE (issue #48): `dead_money`, `estimated_cap_space` and `cap_health_rating`
        # used to be published here. `dead_money` was an unseeded `runif(1, 8.5, 28.0)`
        # draw and the other two were derived from it, so the payload changed on every
        # run and asserted figures about real teams that no input data supported.
        # They were removed rather than re-derived: nflreadr 1.5.1's `load_contracts()`
        # exposes no dead-money or void-year charge (see this task's investigation
        # notes), and its nested `season_history$cap_number` cannot distinguish a
        # release-triggered dead charge from an expired contract's final-year cap
        # number - summing inactive contracts' current-season `cap_number` yields
        # $420M-$1.02B per team, i.e. every historical contract, not dead money.
        # Do not reintroduce these fields without a real per-team dead-money source.
        list(
          team = tm,
          total_active_contracts = nrow(tm_contracts),
          total_active_apy = round(total_active_apy, 1),
          total_guaranteed = round(total_guaranteed, 1),
          positional_spending = pos_breakdown,
          top_paid_players = top_paid
        )
      })

      salary_cap_data <- list(
        generated_at = generated_at_utc,
        season = CURRENT_SEASON,
        cap_ceiling = NFL_CAP_CEILING,
        source = "OverTheCap (OTC) via nflreadr",
        last_updated = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
        teams = teams_cap_list,
        top_league_contracts = top_contracts_list
      )
      write_json_clean(salary_cap_data, "salary_cap_profiles.json")
    } else {
      log_warn("export_web_datasets: salary_cap_profiles.json NOT refreshed - package nflreadr is not installed, so load_contracts() could not be called. Falling back to republishing the previously published file.")
      republish_json_verbatim("salary_cap_profiles.json",
                              reason = "nflreadr not available for load_contracts()")
    }
  }, error = function(e) {
    cat("  !! Failed to refresh salary cap data:", conditionMessage(e), "\n")
    log_warn(sprintf("export_web_datasets: salary_cap_profiles.json NOT refreshed - nflreadr::load_contracts() export failed: %s. Falling back to republishing the previously published file, which may now be stale.",
                     conditionMessage(e)))
    republish_json_verbatim("salary_cap_profiles.json",
                            reason = sprintf("load_contracts() export failed: %s", conditionMessage(e)))
  })

  # coaching_profiles.json is not exported here: build_coaching_dataset.R (pipeline
  # Stage 14.4) builds it from nflverse data (NFL_analytics#171).

  cat(sprintf("\n>>> [SUCCESS] Web datasets successfully exported to %s/!\n", WEB_DATA_DIR))
  invisible(TRUE)
}
