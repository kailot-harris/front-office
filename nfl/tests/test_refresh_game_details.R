# ==============================================================================
# tests/test_refresh_game_details.R
# Offline tests for NFL_analytics#289 (nightly close-out + preliminary ESPN
# box scores + two-writer rule + morning overwrite).
#
# Zero network calls: uses committed ESPN summary fixture
# (web/tests/fixtures/live/espn_summary_kc_la_final.json) and injected fetchers.
# ==============================================================================

suppressWarnings(suppressPackageStartupMessages({
  library(jsonlite)
}))

source("config.R")
source("tools/refresh_game_details.R")
source("tools/refresh_live_results.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) {
    cat(sprintf("[PASS] %s%s\n", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  } else {
    cat(sprintf("[FAIL] %s%s\n", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
    failures <<- failures + 1L
  }
}

cat("=== NFL Analytics Nightly Close-Out & Preliminary Box Score Tests ===\n\n")

fixture_path <- file.path("web", "tests", "fixtures", "live", "espn_summary_kc_la_final.json")
ok("FIXTURE-1 ESPN summary fixture exists", file.exists(fixture_path), fixture_path)
espn_fixture <- jsonlite::fromJSON(fixture_path, simplifyVector = FALSE)

# ------------------------------------------------------------------------------
# Section 1: Pure transform ESPN summary -> GameDetailEnvelope
# ------------------------------------------------------------------------------
cat("\n--- Section 1: ESPN summary -> GameDetailEnvelope transform ---\n")

matchup_row <- data.frame(
  game_id = "2026_10_KC_LA",
  season = 2026L,
  game_type = "REG",
  week = 10L,
  gameday = "2026-11-15",
  weekday = "Sunday",
  gametime = "16:25",
  home_team = "LA",
  home_team_name = "Los Angeles Rams",
  away_team = "KC",
  away_team_name = "Kansas City Chiefs",
  home_power_rating = 2.4,
  away_power_rating = 4.1,
  has_projection = TRUE,
  projected_margin = -1.7,
  home_win_prob = 0.453,
  away_win_prob = 0.547,
  home_rest_days = 7L,
  away_rest_days = 7L,
  rest_diff = 0L,
  home_travel_miles = 0,
  away_travel_miles = 1363,
  is_completed = TRUE,
  has_box_score = FALSE,
  has_game_detail = FALSE,
  home_score = 24L,
  away_score = 21L,
  actual_winner = "Los Angeles Rams",
  prediction_correct = FALSE,
  stringsAsFactors = FALSE
)

env <- espn_summary_to_game_detail_envelope(
  summary      = espn_fixture,
  matchup_row  = matchup_row,
  generated_at = "2026-11-16T01:15:00Z"
)

ok("XFORM-1 Envelope built and carries source = espn_preliminary",
   !is.null(env) && identical(env$source, "espn_preliminary"))

ok("XFORM-2 Envelope top-level metadata matches schema",
   identical(env$schema_version, "1.0") &&
     identical(env$sport, "nfl") &&
     identical(env$endpoint, "game_detail") &&
     identical(env$game_id, "2026_10_KC_LA") &&
     identical(env$season, 2026L) &&
     identical(env$season_label, "2026-2027"))

ok("XFORM-3 ESPN LAR maps to nflverse LA and scores/winners match",
   identical(env$data$home_team$teamAbbr, "LA") &&
     identical(env$data$away_team$teamAbbr, "KC") &&
     identical(env$data$home_team$score, 24L) &&
     identical(env$data$away_team$score, 21L) &&
     isTRUE(env$data$home_team$is_winner) &&
     identical(env$data$away_team$is_winner, FALSE))

ok("XFORM-4 Forecast copied untouched from matchup row",
   !is.null(env$data$forecast) &&
     identical(env$data$forecast$projected_margin, -1.7) &&
     identical(env$data$forecast$home_win_prob, 0.453) &&
     identical(env$data$forecast$away_win_prob, 0.547) &&
     identical(env$data$forecast$prediction_correct, FALSE))

ok("XFORM-5 Overnight-unavailable sections are NULL",
   is.null(env$data$efficiency_factors) &&
     is.null(env$data$injury_designations) &&
     is.null(env$data$explainability))

# Round-trip JSON serialization and verify player-to-team reconciliation
roundtrip <- jsonlite::fromJSON(
  jsonlite::toJSON(env, auto_unbox = TRUE, pretty = 2, null = "null"),
  simplifyVector = FALSE
)

away_p <- roundtrip$data$box_score$away_players
home_p <- roundtrip$data$box_score$home_players
ts_map <- setNames(roundtrip$data$team_stats, vapply(roundtrip$data$team_stats, `[[`, character(1), "stat_key"))

sum_p <- function(players, field) {
  sum(vapply(players, function(p) if (is.null(p[[field]])) 0L else as.integer(p[[field]]), integer(1)))
}

ok("XFORM-6 Box score has players for both teams (incl. LAR -> LA)",
   length(away_p) > 0L && length(home_p) > 0L,
   sprintf("away=%d, home=%d", length(away_p), length(home_p)))

ok("XFORM-7 Player-to-team passing/rushing/total yards reconcile exactly",
   identical(sum_p(away_p, "passing_yards"), as.integer(ts_map$passing_yards$away_value)) &&
     identical(sum_p(home_p, "passing_yards"), as.integer(ts_map$passing_yards$home_value)) &&
     identical(sum_p(away_p, "rushing_yards"), as.integer(ts_map$rushing_yards$away_value)) &&
     identical(sum_p(home_p, "rushing_yards"), as.integer(ts_map$rushing_yards$home_value)) &&
     identical(as.integer(ts_map$total_yards$away_value),
               as.integer(ts_map$passing_yards$away_value) + as.integer(ts_map$rushing_yards$away_value)) &&
     identical(as.integer(ts_map$total_yards$home_value),
               as.integer(ts_map$passing_yards$home_value) + as.integer(ts_map$rushing_yards$home_value)))

ok("XFORM-8 Player-to-team completions/attempts reconcile exactly",
   identical(sprintf("%d/%d", sum_p(away_p, "completions"), sum_p(away_p, "attempts")),
             ts_map$completions_attempts$away_value) &&
     identical(sprintf("%d/%d", sum_p(home_p, "completions"), sum_p(home_p, "attempts")),
               ts_map$completions_attempts$home_value))

ok("XFORM-9 Leaders populated for both teams",
   length(roundtrip$data$leaders) >= 6L,
   sprintf("%d leader rows", length(roundtrip$data$leaders)))

# ------------------------------------------------------------------------------
# Section 2: Grading immutability + preliminary write + flag reconciliation
# ------------------------------------------------------------------------------
cat("\n--- Section 2: refresh_live_results() grading + preliminary box score ---\n")

tmp_dir <- file.path(tempdir(), "test_nfl_289_closeout")
if (dir.exists(tmp_dir)) unlink(tmp_dir, recursive = TRUE)
dir.create(tmp_dir, recursive = TRUE, showWarnings = FALSE)
on.exit(if (dir.exists(tmp_dir)) unlink(tmp_dir, recursive = TRUE), add = TRUE)

games_dir <- file.path(tmp_dir, "games")
dir.create(games_dir, recursive = TRUE, showWarnings = FALSE)

matchups_path <- file.path(tmp_dir, "matchups_current_week.json")
diag_path <- file.path(tmp_dir, "model_diagnostics.json")
crosswalk_path <- file.path(tmp_dir, "nfl_team_crosswalk.json")

# Pre-game matchup (uncompleted) + already morning-finalized game
initial_matchups <- list(
  generated_at = "2026-11-15T14:00:00Z",
  active_week = 10L,
  available_weeks = list(10L),
  total_games = 2L,
  matchups = list(
    list(
      game_id = "2026_10_KC_LA",
      season = 2026L,
      game_type = "REG",
      week = 10L,
      gameday = "2026-11-15",
      weekday = "Sunday",
      gametime = "16:25",
      home_team = "LA",
      home_team_name = "Los Angeles Rams",
      away_team = "KC",
      away_team_name = "Kansas City Chiefs",
      home_power_rating = 2.4,
      away_power_rating = 4.1,
      has_projection = TRUE,
      projected_margin = -1.7,
      home_win_prob = 0.453,
      away_win_prob = 0.547,
      home_rest_days = 7L,
      away_rest_days = 7L,
      rest_diff = 0L,
      home_travel_miles = 0,
      away_travel_miles = 1363,
      is_completed = FALSE,
      has_box_score = FALSE,
      has_game_detail = FALSE,
      home_score = NULL,
      away_score = NULL,
      actual_winner = NULL,
      prediction_correct = NULL
    ),
    list(
      game_id = "2026_10_BUF_NYJ",
      season = 2026L,
      game_type = "REG",
      week = 10L,
      gameday = "2026-11-15",
      weekday = "Sunday",
      gametime = "13:00",
      home_team = "NYJ",
      home_team_name = "New York Jets",
      away_team = "BUF",
      away_team_name = "Buffalo Bills",
      home_power_rating = -1.2,
      away_power_rating = 4.5,
      has_projection = TRUE,
      projected_margin = -6.5,
      home_win_prob = 0.32,
      away_win_prob = 0.68,
      home_rest_days = 7L,
      away_rest_days = 7L,
      rest_diff = 0L,
      home_travel_miles = 0,
      away_travel_miles = 350,
      is_completed = TRUE,
      has_box_score = TRUE,
      has_game_detail = TRUE,
      home_score = 12L,
      away_score = 31L,
      actual_winner = "Buffalo Bills",
      prediction_correct = TRUE
    )
  )
)
writeLines(jsonlite::toJSON(initial_matchups, auto_unbox = TRUE, pretty = TRUE, null = "null"),
           matchups_path, useBytes = TRUE)

initial_diag <- list(
  generated_at = "2026-11-15T14:00:00Z",
  season = 2026L,
  last_evaluated = list("2026-11-15 14:00:00"),
  n_games_graded = list(1L),
  overall_accuracy = list(100.0),
  overall_brier = list(0.1024),
  overall_logloss = list(0.3857),
  brier_baseline = 0.25,
  brier_improvement = list(59.04),
  margin_sigma = 14.6,
  home_field_adv = 2.0,
  ensemble_weights = list(ridge_massey = 0.5, elo_dynamic = 0.5),
  calibration_curve = list(),
  genuine_pregame = list(n_games = 0L, accuracy = NULL, brier = NULL, logloss = NULL),
  historical_backtest = list(n_games = 100L, accuracy = 65.0, brier = 0.21, logloss = 0.61)
)
writeLines(jsonlite::toJSON(initial_diag, auto_unbox = TRUE, pretty = TRUE, null = "null"),
           diag_path, useBytes = TRUE)

crosswalk_data <- list(
  games = list(
    list(game_id = "2026_10_KC_LA", espn_event_id = "401872999",
         home_team = "LA", away_team = "KC", home_espn_abbr = "LAR", away_espn_abbr = "KC"),
    list(game_id = "2026_10_BUF_NYJ", espn_event_id = "401872998",
         home_team = "NYJ", away_team = "BUF", home_espn_abbr = "NYJ", away_espn_abbr = "BUF")
  )
)
writeLines(jsonlite::toJSON(crosswalk_data, auto_unbox = TRUE, pretty = TRUE, null = "null"),
           crosswalk_path, useBytes = TRUE)

# Seed a morning-finalized file (NO `source` field) for 2026_10_BUF_NYJ
morning_final_path <- file.path(games_dir, "2026_10_BUF_NYJ.json")
morning_final_env <- list(
  schema_version = "1.0",
  generated_at = "2026-11-16T09:00:00Z",
  sport = "nfl",
  endpoint = "game_detail",
  season = 2026L,
  season_label = "2026-2027",
  game_id = "2026_10_BUF_NYJ",
  data = list(
    game_id = "2026_10_BUF_NYJ",
    is_completed = TRUE,
    has_box_score = TRUE,
    box_score = list(away_players = list(), home_players = list())
  )
)
morning_bytes_before <- as.character(jsonlite::toJSON(morning_final_env, auto_unbox = TRUE, pretty = 2, null = "null"))
writeLines(morning_bytes_before, morning_final_path, useBytes = TRUE)

fake_csv_reader <- function(u) {
  data.frame(
    game_id = c("2026_10_KC_LA", "2026_10_BUF_NYJ"),
    season = c(2026L, 2026L),
    home_score = c(24L, 12L),
    away_score = c(21L, 31L),
    stringsAsFactors = FALSE
  )
}

fetch_calls <- character(0)
fake_summary_fetcher <- function(espn_id) {
  fetch_calls <<- c(fetch_calls, as.character(espn_id))
  if (identical(as.character(espn_id), "401872999")) return(espn_fixture)
  stop("unexpected fetch for ", espn_id)
}

res1 <- refresh_live_results(
  season           = 2026L,
  matchups_path    = matchups_path,
  diagnostics_path = diag_path,
  csv_reader       = fake_csv_reader,
  games_dir        = games_dir,
  crosswalk_path   = crosswalk_path,
  summary_fetcher  = fake_summary_fetcher
)

patched_payload <- jsonlite::fromJSON(matchups_path, simplifyVector = TRUE)
kc_row <- patched_payload$matchups[patched_payload$matchups$game_id == "2026_10_KC_LA", , drop = FALSE]

ok("GRADE-1 Finished game graded accurately",
   isTRUE(kc_row$is_completed) &&
     identical(as.integer(kc_row$home_score), 24L) &&
     identical(as.integer(kc_row$away_score), 21L) &&
     identical(kc_row$actual_winner, "Los Angeles Rams") &&
     identical(kc_row$prediction_correct, FALSE))

ok("GRADE-2 Grading changed zero prediction or probability fields",
   identical(as.numeric(kc_row$projected_margin), -1.7) &&
     identical(as.numeric(kc_row$home_win_prob), 0.453) &&
     identical(as.numeric(kc_row$away_win_prob), 0.547) &&
     identical(as.numeric(kc_row$home_power_rating), 2.4) &&
     identical(as.numeric(kc_row$away_power_rating), 4.1) &&
     isTRUE(kc_row$has_projection))

prelim_path <- file.path(games_dir, "2026_10_KC_LA.json")
ok("BOX-1 Preliminary ESPN box score file written with source = espn_preliminary",
   file.exists(prelim_path) &&
     identical(jsonlite::fromJSON(prelim_path, simplifyVector = FALSE)$source, "espn_preliminary"))

ok("BOX-2 matchups_current_week.json flags reconciled (has_box_score & has_game_detail = TRUE)",
   isTRUE(kc_row$has_box_score) && isTRUE(kc_row$has_game_detail))

morning_bytes_after <- paste(readLines(morning_final_path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
ok("TWOWRITER-1 Night job never overwrites morning-finalized file (no source field)",
   identical(trimws(morning_bytes_before), trimws(morning_bytes_after)) &&
     identical(res1$details$skipped_finalized, 1L) &&
     !("401872998" %in% fetch_calls))

# Re-run idempotency
res2 <- refresh_live_results(
  season           = 2026L,
  matchups_path    = matchups_path,
  diagnostics_path = diag_path,
  csv_reader       = fake_csv_reader,
  games_dir        = games_dir,
  crosswalk_path   = crosswalk_path,
  summary_fetcher  = fake_summary_fetcher
)

ok("IDEMP-1 Re-run writes 0 score changes and 0 preliminary box rewrites",
   identical(res2$n_changed, 0L) &&
     identical(res2$details$written, 0L) &&
     identical(res2$details$skipped_unchanged, 1L) &&
     identical(res2$details$skipped_finalized, 1L))

# ------------------------------------------------------------------------------
# Section 3: Morning run overwrites espn_preliminary and clears source
# ------------------------------------------------------------------------------
cat("\n--- Section 3: Morning build_game_details() overwrites espn_preliminary ---\n")

has_dplyr <- requireNamespace("dplyr", quietly = TRUE)
if (has_dplyr) {
  source("tools/game_details_builder.R")

  sched_one <- data.frame(
    game_id = "2026_10_KC_LA",
    season = 2026L,
    game_type = "REG",
    week = 10L,
    gameday = "2026-11-15",
    weekday = "Sunday",
    gametime = "16:25",
    away_team = "KC",
    home_team = "LA",
    away_score = 21L,
    home_score = 24L,
    stringsAsFactors = FALSE
  )

  # 3a. Before nflverse caches have this game's stats, preliminary source stays intact
  morning_before_stats <- build_game_details(
    out_dir           = games_dir,
    sched_df_override = sched_one,
    ts_df_override    = data.frame(),
    ps_df_override    = data.frame(),
    sc_df_override    = data.frame(),
    ros_df_override   = data.frame(),
    matchups_path     = matchups_path
  )
  env_still_prelim <- jsonlite::fromJSON(prelim_path, simplifyVector = FALSE)
  ok("MORNING-1 Preliminary source preserved when nflverse stats not yet in cache",
     identical(env_still_prelim$source, "espn_preliminary"))

  # 3b. Once nflverse caches have this game's stats, morning run overwrites and clears source
  ts_one <- data.frame(
    game_id = c("2026_10_KC_LA", "2026_10_KC_LA"),
    team = c("KC", "LA"),
    passing_yards = c(315L, 126L),
    rushing_yards = c(84L, 110L),
    completions = c(28L, 14L),
    attempts = c(43L, 22L),
    passing_interceptions = c(2L, 0L),
    fumbles_lost_total = c(0L, 0L),
    penalties = c(7L, 5L),
    penalty_yards = c(83L, 45L),
    passing_first_downs = c(17L, 8L),
    rushing_first_downs = c(5L, 6L),
    sacks_suffered = c(0L, 3L),
    sack_yards_lost = c(0L, 24L),
    stringsAsFactors = FALSE
  )

  ps_one <- data.frame(
    game_id = c("2026_10_KC_LA", "2026_10_KC_LA"),
    team = c("KC", "LA"),
    player_id = c("00-0033873", "00-0026498"),
    player_name = c("P.Mahomes", "M.Stafford"),
    player_display_name = c("Patrick Mahomes", "Matthew Stafford"),
    position = c("QB", "QB"),
    completions = c(28L, 14L),
    attempts = c(43L, 22L),
    passing_yards = c(315L, 126L),
    passing_tds = c(0L, 1L),
    passing_interceptions = c(2L, 0L),
    sacks_suffered = c(0L, 3L),
    sack_yards_lost = c(0L, 24L),
    passing_epa = c(1.2, 4.5),
    passing_cpoe = c(2.1, 3.4),
    carries = c(0L, 0L),
    rushing_yards = c(0L, 0L),
    rushing_tds = c(0L, 0L),
    rushing_fumbles = c(0L, 0L),
    rushing_fumbles_lost = c(0L, 0L),
    rushing_first_downs = c(0L, 0L),
    rushing_epa = c(NA_real_, NA_real_),
    receptions = c(0L, 0L),
    targets = c(0L, 0L),
    receiving_yards = c(0L, 0L),
    receiving_tds = c(0L, 0L),
    receiving_fumbles = c(0L, 0L),
    receiving_fumbles_lost = c(0L, 0L),
    receiving_first_downs = c(0L, 0L),
    receiving_epa = c(NA_real_, NA_real_),
    def_tackles_solo = c(0L, 0L),
    def_tackle_assists = c(0L, 0L),
    def_tackles_for_loss = c(0L, 0L),
    def_sacks = c(0, 0),
    def_qb_hits = c(0L, 0L),
    def_interceptions = c(0L, 0L),
    def_pass_defended = c(0L, 0L),
    def_fumbles_forced = c(0L, 0L),
    fg_made = c(0L, 0L),
    fg_att = c(0L, 0L),
    fg_long = c(NA_integer_, NA_integer_),
    pat_made = c(0L, 0L),
    pat_att = c(0L, 0L),
    stringsAsFactors = FALSE
  )

  morning_after_stats <- build_game_details(
    out_dir           = games_dir,
    sched_df_override = sched_one,
    ts_df_override    = ts_one,
    ps_df_override    = ps_one,
    sc_df_override    = data.frame(),
    ros_df_override   = data.frame(),
    matchups_path     = matchups_path
  )
  env_finalized <- jsonlite::fromJSON(prelim_path, simplifyVector = FALSE)
  ok("MORNING-2 Morning run overwrites espn_preliminary and clears source",
     identical(as.integer(morning_after_stats$written), 1L) &&
       is.null(env_finalized$source) &&
       is_morning_finalized_game_detail(prelim_path))
} else {
  cat("[SKIP] Section 3 skipped: dplyr not installed\n")
}

# ------------------------------------------------------------------------------
# Section 4: A box-score refresh keeps pipeline-written pregame fields
# ------------------------------------------------------------------------------
cat("\n--- Section 4: refresh keeps explainability already in a preliminary file ---\n")

keep_dir <- file.path(tmp_dir, "keep_fields")
dir.create(keep_dir, recursive = TRUE, showWarnings = FALSE)
keep_path <- file.path(keep_dir, "2026_10_KC_LA.json")

seed_env <- espn_summary_to_game_detail_envelope(
  summary      = espn_fixture,
  matchup_row  = matchup_row,
  generated_at = "2026-11-16T01:15:00Z"
)
seed_env$data["explainability"] <- list(list(
  method = "frozen_pregame",
  entering_baselines = list(list(team = "KC", value = 1.5))
))
seed_env$data["injury_designations"] <- list(list(
  list(team = "LA", player = "Test Player", status = "Out")
))
writeLines(as.character(jsonlite::toJSON(seed_env, auto_unbox = TRUE, pretty = 2, null = "null")),
           keep_path, useBytes = TRUE)

keep_res <- refresh_game_details(
  matchups       = matchup_row,
  games_dir      = keep_dir,
  crosswalk_path = NULL,
  crosswalk      = list(games = list(list(
    game_id = "2026_10_KC_LA", espn_event_id = "401872999",
    home_team = "LA", away_team = "KC", home_espn_abbr = "LAR", away_espn_abbr = "KC"
  ))),
  fetch_summary  = function(espn_id) espn_fixture
)
keep_after <- jsonlite::fromJSON(keep_path, simplifyVector = FALSE)

ok("KEEP-1 Refresh ran without errors", length(keep_res$errors) == 0L,
   paste(keep_res$errors, collapse = "; "))
ok("KEEP-2 Explainability already in the file survives the refresh",
   identical(keep_after$data$explainability$method, "frozen_pregame") &&
     identical(keep_after$data$explainability$entering_baselines[[1]]$value, 1.5))
ok("KEEP-3 Injury designations already in the file survive the refresh",
   identical(keep_after$data$injury_designations[[1]]$player, "Test Player"))
ok("KEEP-4 Fields the file never had stay null",
   is.null(keep_after$data$efficiency_factors))
ok("KEEP-5 File is still preliminary", identical(keep_after$source, "espn_preliminary"))

cat(sprintf("\n=== Summary: %d failure(s) ===\n", failures))
if (failures > 0L) quit(status = 1L)
