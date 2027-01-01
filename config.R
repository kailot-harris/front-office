# ==============================================================================
# NBA Analytics Pipeline - Global Configuration
# Path: config.R
# ==============================================================================

# Working and Cache Directories
#   Derived from this file's own location rather than hardcoded, so the repo works
#   from any checkout path (it has been relocated once already) and so a git
#   worktree stays self-contained. Falls back to the working directory when the
#   source file's path is unavailable (e.g. pasted into a console).
PROJECT_DIR <- local({
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (is.null(ofile)) getwd() else dirname(ofile)
  normalizePath(base, winslash = "/", mustWork = FALSE)
})
# Atomic file writes (NBA_analytics#514): write_atomic(), write_rds_atomic(),
#   write_json_atomic(), write_lines_atomic(), write_csv_atomic() and
#   write_rds_csv_pair_atomic(). `local = TRUE` puts them wherever config.R
#   itself is being loaded (the global env in the pipeline, a private env under
#   sys.source()). Files that can run without config.R source it themselves.
if (file.exists(file.path(PROJECT_DIR, "R", "atomic_write.R"))) {
  source(file.path(PROJECT_DIR, "R", "atomic_write.R"), local = TRUE)
}
# Local record of when each undated published file was last rebuilt (NBA_analytics#583):
#   rebuild_record_note(), rebuild_record_read(), rebuild_record_path(). Read by gate H.
if (file.exists(file.path(PROJECT_DIR, "R", "rebuild_record.R"))) {
  source(file.path(PROJECT_DIR, "R", "rebuild_record.R"), local = TRUE)
}

CACHE_DIR   <- file.path(PROJECT_DIR, "cache")
if (!dir.exists(CACHE_DIR)) dir.create(CACHE_DIR, recursive = TRUE)

# Public web data directory served by the Next.js app. Pipeline stages publish
# their frontend JSON here directly -- there is no manual copy step (issue #18).
WEB_DATA_DIR <- file.path(PROJECT_DIR, "web", "public", "data")
if (!dir.exists(WEB_DATA_DIR)) dir.create(WEB_DATA_DIR, recursive = TRUE)

# GIF_RERENDER_DAYS (front-office weekly GIF re-render, 2026-11-21 design): render_weekly_gifs.R
# re-runs tools/gif_*.R in season once the last successful render (cache/gif_render_status.json)
# is this many days old. 6, not 7, so a weekly re-render lands before the landing slideshow's
# 7-day window drops the previous set. Override for manual runs with FO_FORCE_GIF_RENDER=1.
GIF_RERENDER_DAYS <- 6

# Data Horizons
HISTORICAL_SEASONS <- 2019:2025
TEST_SEASON        <- 2026
CURRENT_SEASON     <- 2027
ALL_SEASONS        <- 2019:2027
SIMULATION_SEASON  <- 2027

# hoopR end-year numbering: 2027 === the 2026-27 season. The label is derived from
# CURRENT_SEASON, never typed (front-office#191).
season_label <- function(end_year = CURRENT_SEASON) {
  sprintf("%d-%02d", as.integer(end_year) - 1L, as.integer(end_year) %% 100L)
}

# Derive hoopR end-year season integer from game_date (NBA season runs Oct-Jun;
# month >= 7 belongs to year + 1L, month <= 6 belongs to year).
# Falls back to fallback_season when game_date is missing/NA.
nba_season_end_year <- function(game_date, fallback_season = CURRENT_SEASON) {
  gd <- suppressWarnings(as.Date(game_date))
  yr <- suppressWarnings(as.integer(format(gd, "%Y")))
  mo <- suppressWarnings(as.integer(format(gd, "%m")))
  derived <- yr + ifelse(mo >= 7L, 1L, 0L)
  if (!is.null(fallback_season)) {
    fb <- suppressWarnings(as.integer(fallback_season))
    if (length(fb) == 1L) fb <- rep(fb, length(derived))
    derived <- ifelse(is.na(derived), fb, derived)
  }
  as.integer(derived)
}

# Current-season cache inputs (front-office#191). Missing file => stop(), never a
# fallback to another season.
current_season_cache <- function(kind = c("pbp", "player_box")) {
  kind <- match.arg(kind)
  path <- file.path(CACHE_DIR, sprintf("nba_%s_%d.rds", kind, CURRENT_SEASON))
  if (!file.exists(path)) {
    stop(sprintf("Missing current-season (%s) input: %s", season_label(), path), call. = FALSE)
  }
  path
}

# Latest game_date actually present in a PBP frame, as "YYYY-MM-DD".
pbp_through_date <- function(pbp) {
  d <- suppressWarnings(max(as.Date(pbp$game_date), na.rm = TRUE))
  if (!is.finite(as.numeric(d))) stop("PBP input has no valid game_date; cannot derive throughDate.", call. = FALSE)
  format(d, "%Y-%m-%d")
}

# throughDate for the pbp + player-box builders: the earlier of the two max dates, so the
# stated window is never wider than the data behind it (front-office#191).
data_through_date <- function(pbp, box) {
  p <- pbp_through_date(pbp)
  b <- pbp_through_date(box)
  if (b < p) {
    message(sprintf(">>> [WARN] player box ends %s, behind play-by-play (%s); throughDate = %s.", b, p, b))
  }
  min(p, b)
}

# Rolling Window & Modeling Hyperparameters
ROLLING_WINDOW_SIZE <- 18
OFFSEASON_METHOD    <- "reset"  # "reset", "mean_regress", or "decay"
# Combined Momentum Board score weights (commit 45108448,
# docs/research/combined_weights_study.md). The study found no weighting that
# beat the others on held-out seasons; giving residual weight 0 lets teams
# without enough residual data still get a combined score.
MOMENTUM_COMBINED_WEIGHTS <- c(form = 7 / 9, trend = 1 / 9, residual = 0, elo = 1 / 9)
REST_DAYS_CAP       <- 7
# Games listed under one bar of the Diagnostics page's residual distribution
# (accuracy_governance.R writes them into projections_diagnostics.json). A
# display cap, not a modeling figure: the bucket's own count is still the full
# population, and the list shows the largest misses in it.
RESIDUAL_TOP_GAMES  <- 5L
N_SIMULATIONS       <- 10000

# Margin-to-Win-Probability Scale Factor (Conditional Standard Deviation)
# In modern NBA basketball (higher pace, ~112-115 possessions per 48 min), the empirical residual
# standard deviation of final score margin conditional on expected spread is ~11.8 (documented in
# Wayne Winston, Hal Stern, and FiveThirtyEight CARMELO/RAPTOR literature).
# Used across models for margin -> win probability conversion via pnorm(margin / MARGIN_SIGMA).
MARGIN_SIGMA        <- 11.8
HCA_POINTS          <- 2.40  # Home-court advantage in points (matches prediction_accuracy_logger.R / matchups / momentum)
# Live win probability possession term (in-game companion; R/live_possession.R,
# web/lib/live/possession.ts). Derived by tools/derive_live_possession.R from the
# 2025-26 play-by-play (cache/nba_pbp_2026.rds, 1,325 games, run 2026-12-04):
#   points per possession = all points / possessions read from the plays = 1.117
#     (200.3 possessions per game, both teams)
#   offensive rebound rate = offensive / all rebounds after a missed shot = 0.305
#     (132,042 rebounds, team rebounds included, as ESPN's live feed sends them)
# Back-tested on 2026-27 games to date against the score-only formula; the report
# is docs/live_possession_backtest.md. Re-run the script each season.
LIVE_POINTS_PER_POSSESSION <- 1.117
LIVE_OFFENSIVE_REBOUND_RATE <- 0.305
# Live injury adjustment attenuation (NBA_analytics#352): fraction of a missing
# player's RAPM-above-replacement impact retained after minutes redistribute to
# teammates. Exported via tools/export_live_params.R into live_params.json.
LIVE_INJURY_ATTENUATION <- 0.75
# Start date for public live model accountability (NBA_analytics#350 / #353).
LIVE_ACCOUNTABILITY_START_DATE <- "2026-12-04"
# Engine/model version. The one copy: run_full_pipeline.R's ">>> NBA QUANTITATIVE ENGINE
# v<MODEL_VERSION> STARTED" banner and live_params.json (NBA_analytics#350) both read it.
MODEL_VERSION       <- "5.0"

# Clutch Defensive WPA (c-dWPA) Hyperparameters (R/clutch_dwpa.R)
CLUTCH_DEF_MIN_GAMES_FLOOR <- 5L
CLUTCH_DEF_SEASON_SHARE    <- 0.15
CLUTCH_DWPA_EB_PRIOR_GAMES <- 8L
CLUTCH_WP_POSS_PTS         <- 0.55      # +/- 0.55 pts = 1.10-pt possession swing
CLUTCH_HYBRID_EVENT_WEIGHT <- 0.50
CLUTCH_BLOCK_STOP_SHARE    <- 0.50
CLUTCH_CI_Z_95             <- 1.959964

# Cache Filepaths
CACHE_TEAM_BOX     <- file.path(PROJECT_DIR, "box_scores_cache.rds")
CACHE_PLAYER_BOX   <- file.path(CACHE_DIR, "player_box_scores_cache.rds")
CACHE_FEATURES     <- file.path(CACHE_DIR, "features_cache.rds")
CACHE_EMBEDDINGS   <- file.path(PROJECT_DIR, "team_embeddings.csv")
CACHE_SIMILARITY   <- file.path(PROJECT_DIR, "team_similarity_matrix.csv")
CACHE_INJURY_DATA  <- file.path(CACHE_DIR, "injury_data_cache.rds")
CACHE_ACTIVE_ROSTERS <- file.path(CACHE_DIR, "active_rosters_cache.rds")
CACHE_PREDICTION_LOG <- file.path(CACHE_DIR, "prediction_accuracy_log.rds")
CACHE_COACHING_REGISTRY <- file.path(CACHE_DIR, "coaching_staff_registry.rds")
CACHE_COACHING_METRICS  <- file.path(CACHE_DIR, "coaching_metrics.rds")
CACHE_PLAYOFF_SERIES    <- file.path(CACHE_DIR, "playoff_series_cache.rds")
CACHE_CBA_CAP_SHEET     <- file.path(CACHE_DIR, "cba_cap_sheet_cache.rds")
CACHE_MATCHUPS          <- file.path(CACHE_DIR, "matchups_cache.rds")
# Target season for the Matchups page, in hoopR's season numbering (the season's
# END year: 2027 is the 2026-27 season). Deliberately SEPARATE from
# CURRENT_SEASON, and that separation is load-bearing -- build_matchups_dataset.R
# documents at length why the matchups spine must not follow CURRENT_SEASON's
# numbering convention. Moved here from that builder on 2026-10-26 because
# tools/publish_web.R has to read the same schedule cache to cross-check the
# published slate, and a switch that lives inside the script under test is not
# something a gate can read without sourcing it.
# The NBA_MATCHUPS_SEASON environment override is preserved.
MATCHUPS_HOOPR_SEASON <- {
  env <- Sys.getenv("NBA_MATCHUPS_SEASON", unset = "")
  if (nzchar(env)) as.integer(env) else 2027L
}
# Human-facing label: hoopR season 2027 -> "2026-2027".
MATCHUPS_SEASON_LABEL <- sprintf("%d-%d", MATCHUPS_HOOPR_SEASON - 1L,
                                 MATCHUPS_HOOPR_SEASON)

# Season-keyed hoopR pulls backing the Matchups page. The season number is hoopR's
# (end-year) numbering, which is NOT the same as CURRENT_SEASON's - see the
# SEASON SCOPE note at the top of build_matchups_dataset.R.
CACHE_MATCHUPS_SCHEDULE <- function(season) file.path(CACHE_DIR, sprintf("matchups_schedule_%d.rds", season))
CACHE_MATCHUPS_TEAM_BOX <- function(season) file.path(CACHE_DIR, sprintf("matchups_team_box_%d.rds", season))
CACHE_MATCHUPS_PLAYER_BOX <- function(season) file.path(CACHE_DIR, sprintf("nba_player_box_%d.rds", as.integer(season)))
CACHE_XGBOOST_SHAP_MODEL <- file.path(CACHE_DIR, "xgboost_shap_model.rds")
CACHE_XGBOOST_GAME_SHAP <- function(season = MATCHUPS_HOOPR_SEASON) file.path(CACHE_DIR, sprintf("xgboost_game_shap_%d.rds", as.integer(season)))

# Pipeline run log. schedule_daily.bat redirects run_full_pipeline.R's stdout and
# stderr here, so it is where the ">>> NBA QUANTITATIVE ENGINE ... STARTED: <ts>"
# banner lands. tools/publish_web.R parses that banner to find the run start it
# asserts against -- this repo has no structured logger (no logging_utils.R, unlike
# its MLB and WNBA siblings), so the banner is the only machine-readable run marker
# there is. Named here rather than rebuilt in the gate and in the .bat separately.
LOG_FILE <- file.path(PROJECT_DIR, "pipeline_execution.log")

# API Throttling & Rate-Limiting
RATE_LIMIT_SLEEP_SEC <- 1.5
MAX_RETRIES          <- 3

# DISCORD_WEBHOOK is read from the environment (set via .Renviron, not committed to git).
# See .Renviron.example for the expected format.

# ---------------------------------------------------------------------------
# Published web artifacts (web/public/data)
# ---------------------------------------------------------------------------
# WEB_DATA_FILES is the set of JSON artifacts that EVERY pipeline run is
# expected to regenerate. It is the list tools/publish_web.R's assertion A
# walks. Added 2026-10-26 with that gate; before it, these paths were built
# ad hoc at each writer -- several as bare relative strings
# ("web/public/data/clutch_leverage_metrics.json" in build_clutch_dataset.R,
# build_defense_dataset.R and build_player_dna_dataset.R), which is the
# constant duplication CLAUDE.md treats as a bug rather than a style nit. Each
# writer now names its output from here.
#
# Membership rule: written by a stage that run_full_pipeline.R actually runs.
# (projections_diagnostics.json is written on every run by accuracy_governance.R,
# so it is registered in WEB_DATA_FILES under #194.)
# Deliberate NON-members, each for a stated reason:
#   * offseason_transactions.json -- an INPUT, not an output. It is the
#     canonical hand-curated transaction catalog that
#     build_offseason_dataset.R reads and validates (and refuses to shrink,
#     build_offseason_dataset.R:70). Asserting that a run rewrites it would be
#     asserting the opposite of the contract.
#   * trade_catalog.json -- an INPUT: the in-season move catalog (#690), changed
#     only when a move is recorded and checked by tools/validate_trade_catalog.R.
#   * shots_index.json, shots_metadata.json and the shots/ tree -- written by
#     build_shot_chart_dataset.R, which is NOT one of run_full_pipeline.R's
#     stages. They are refreshed out of band, so a run-start mtime assertion
#     over them would be red on a healthy pipeline.
#   * momentum_methodology.json -- a frozen research artifact behind the
#     /momentum/methodology page: the momentum measures study's results file
#     plus provenance, copied (never recomputed) by
#     tools/publish_momentum_methodology.R. That script is NOT a
#     run_full_pipeline.R stage; it runs only when the study is re-run, so a
#     run-start mtime assertion over it would be red on a healthy pipeline.
#     data_manifest.json marks it static (tools/write_data_manifest.R).
#   * leader_methodology.json -- a frozen research artifact behind the
#     /players/leaders/methodology page: the leader reliability study's
#     results combined with the owner minimums in config.R, built by
#     tools/build_leader_methodology.R. Not a run_full_pipeline.R stage;
#     data_manifest.json marks it static.
#   * halftime_comebacks.json -- a frozen research artifact behind the
#     Halftime comebacks section of /methodology (front-office#380): the
#     halftime comeback study's results, built by
#     tools/build_halftime_comebacks.R. Not a run_full_pipeline.R stage;
#     data_manifest.json marks it static.
WEB_PUBLIC_DIR <- file.path(PROJECT_DIR, "web", "public")

WEB_JSON_PROJECTIONS_SEASON_TEAMS    <- file.path(WEB_DATA_DIR, "projections_season_teams.json")
WEB_JSON_PROJECTIONS_SEASON_PLAYERS  <- file.path(WEB_DATA_DIR, "projections_season_players.json")
WEB_JSON_PROJECTIONS_MODELS_METADATA <- file.path(WEB_DATA_DIR, "projections_models_metadata.json")
WEB_JSON_PROJECTIONS_DIAGNOSTICS     <- file.path(WEB_DATA_DIR, "projections_diagnostics.json")
WEB_JSON_VARIANT_COMPARISON          <- file.path(WEB_DATA_DIR, "variant_comparison.json")
# Append-only forecast ledger for the Four-Model Scoreboard (one row per game per
# kind, genuine vs backtest), written every run by tools/build_forecast_ledger.R.
WEB_JSON_FORECAST_LEDGER             <- file.path(WEB_DATA_DIR, "forecast_ledger.json")
# Finished seasons of the ledger (owner, 2026-12-09): copied here unchanged at
# season rollover and committed by publish_web.R; never under web/public.
FORECAST_LEDGER_ARCHIVE_DIR          <- file.path(PROJECT_DIR, "data", "forecast_ledger_archive")
WEB_JSON_OFFSEASON_TEAMS             <- file.path(WEB_DATA_DIR, "offseason_teams.json")
WEB_JSON_OFFSEASON_DRAFT             <- file.path(WEB_DATA_DIR, "offseason_draft.json")
WEB_JSON_COACHING_METRICS            <- file.path(WEB_DATA_DIR, "coaching_metrics.json")
WEB_JSON_CBA_CAP_SHEET               <- file.path(WEB_DATA_DIR, "cba_cap_sheet.json")
WEB_JSON_PLAYER_DNA_PROFILES         <- file.path(WEB_DATA_DIR, "player_dna_profiles.json")
WEB_JSON_DEFENSIVE_METRICS           <- file.path(WEB_DATA_DIR, "defensive_metrics.json")
WEB_JSON_CLUTCH_LEVERAGE_METRICS     <- file.path(WEB_DATA_DIR, "clutch_leverage_metrics.json")
WEB_JSON_MATCHUPS_SLATES             <- file.path(WEB_DATA_DIR, "matchups_slates.json")
WEB_GAMES_DIR                        <- file.path(WEB_DATA_DIR, "games")
WEB_JSON_PLAYOFF_SERIES_MATCHUPS     <- file.path(WEB_DATA_DIR, "playoff_series_matchups.json")
# Postseason page (front-office#288): the real play-in and playoff bracket for
# MATCHUPS_HOOPR_SEASON with frozen series predictions, written by export_postseason.R
# (Stage 8.53). Declared as that stage's own strict output, not a WEB_DATA_FILES member.
WEB_JSON_POSTSEASON                  <- file.path(WEB_DATA_DIR, "postseason.json")
WEB_JSON_LANDING_DIGEST              <- file.path(WEB_DATA_DIR, "landing_digest.json")
WEB_JSON_MOMENTUM_BOARD              <- file.path(WEB_DATA_DIR, "momentum_board.json")
# League leaders panel on /players (NBA_analytics#254), written by build_player_leaders.R
# and patched with new box scores by tools/refresh_live_results.R.
WEB_JSON_PLAYER_LEADERS              <- file.path(WEB_DATA_DIR, "player_leaders.json")
# Change board page, written by build_change_board.R in its own isolated stage;
# not a WEB_DATA_FILES member (like player_wpa.json).
WEB_JSON_CHANGE_BOARD                <- file.path(WEB_DATA_DIR, "change_board.json")
# In-game companion inputs (NBA_analytics#350), written every run by
# tools/export_live_params.R: model constants for the browser's live win
# probability, and the ESPN <-> pipeline team crosswalk (NBA_TEAM_CROSSWALK below).
WEB_JSON_LIVE_PARAMS                 <- file.path(WEB_DATA_DIR, "live_params.json")
WEB_JSON_TEAM_CROSSWALK              <- file.path(WEB_DATA_DIR, "team_crosswalk.json")
# My Teams index (front-office#313, MT-2): one row per team (team, name, short_name,
# espn_abbr), derived from team_crosswalk.json plus NBA_TEAM_FULL_NAMES below by
# tools/export_teams_index.R. The shared team picker reads it from every sport app.
WEB_JSON_TEAMS_INDEX                 <- file.path(WEB_DATA_DIR, "teams_index.json")
# Weekly momentum rank snapshots (NBA_analytics#237), tracked in git like
# data/history/ratings_history.csv; written by build_momentum_dataset.R.
MOMENTUM_RANK_HISTORY <- file.path(PROJECT_DIR, "data", "history", "momentum_rank_history.csv")
# Forward log of the Momentum Board (append-only, tracked in git, never gitignored);
# written by tools/log_momentum_forward.R, scored by tools/score_forward_log.R.
MOMENTUM_FORWARD_LOG <- file.path(PROJECT_DIR, "data", "history", "momentum_forward_log.csv")
# Non-members (see above), named so no caller re-types them.
WEB_JSON_OFFSEASON_TRANSACTIONS      <- file.path(WEB_DATA_DIR, "offseason_transactions.json")
WEB_JSON_TRADE_CATALOG               <- file.path(WEB_DATA_DIR, "trade_catalog.json")
WEB_JSON_SHOTS_INDEX                 <- file.path(WEB_DATA_DIR, "shots_index.json")
WEB_JSON_SHOTS_METADATA              <- file.path(WEB_DATA_DIR, "shots_metadata.json")
WEB_JSON_MOMENTUM_METHODOLOGY        <- file.path(WEB_DATA_DIR, "momentum_methodology.json")
WEB_JSON_LEADER_METHODOLOGY          <- file.path(WEB_DATA_DIR, "leader_methodology.json")
WEB_JSON_HALFTIME_COMEBACKS          <- file.path(WEB_DATA_DIR, "halftime_comebacks.json")

WEB_DATA_FILES <- c(
  WEB_JSON_PROJECTIONS_SEASON_TEAMS,
  WEB_JSON_PROJECTIONS_SEASON_PLAYERS,
  WEB_JSON_PROJECTIONS_MODELS_METADATA,
  WEB_JSON_PROJECTIONS_DIAGNOSTICS,
  WEB_JSON_VARIANT_COMPARISON,
  WEB_JSON_FORECAST_LEDGER,
  WEB_JSON_OFFSEASON_TEAMS,
  WEB_JSON_OFFSEASON_DRAFT,
  WEB_JSON_COACHING_METRICS,
  WEB_JSON_CBA_CAP_SHEET,
  WEB_JSON_PLAYER_DNA_PROFILES,
  WEB_JSON_DEFENSIVE_METRICS,
  WEB_JSON_CLUTCH_LEVERAGE_METRICS,
  WEB_JSON_MATCHUPS_SLATES,
  WEB_JSON_PLAYOFF_SERIES_MATCHUPS,
  WEB_JSON_LANDING_DIGEST,
  WEB_JSON_MOMENTUM_BOARD,
  WEB_JSON_PLAYER_LEADERS,
  WEB_JSON_LIVE_PARAMS,
  WEB_JSON_TEAM_CROSSWALK,
  WEB_JSON_TEAMS_INDEX
)

# ---------------------------------------------------------------------------
# League leaders qualifying minimums (NBA_analytics#254)
# ---------------------------------------------------------------------------
# The owner set every number below after reviewing the reliability curves of the
# leader reliability study (NBA_analytics#253, draft PR #256); the study measured
# reliability only and did not choose them. Except for the per-game cards (70%
# rule, below), each is the FULL-SEASON (82-game) bar and scales linearly with the
# player's current team's games played:
#   required = minimum * team_games_played / LEADERS_FULL_SEASON_GAMES
# Do not edit a minimum without a new owner decision. The RAPM leaderboard rule in
# rapm_engine.R (RAPM_LEADERBOARD_MIN_POSS_PER_SIDE) is separate and unchanged.
LEADERS_STUDY_SOURCE_COMMIT <- "d340cfdf247cb4876228d7a5f917cac0cba60de9"
LEADERS_FULL_SEASON_GAMES   <- 82L
# Counting stats (per-game cards), by games played: the NBA 70% rule (owner
# decision, 2026-12-07). A player qualifies once he has played in at least 70% of
# his current team's games: required = LEADERS_MIN_GAMES_SHARE_PCT / 100 *
# team_games_played (58 of 82 over a full season). This replaces the scaled
# per-stat game bars below for the leaders panel.
LEADERS_MIN_GAMES_SHARE_PCT <- 70L
# The per-stat game bars the owner set from the reliability study (#253). They no
# longer qualify leaders (the 70% rule above does); they stay because the frozen
# methodology page (tools/build_leader_methodology.R) reports the study's
# reliability at these sample sizes.
LEADERS_MIN_GAMES_PTS  <- 10L
LEADERS_MIN_GAMES_REB  <- 10L
LEADERS_MIN_GAMES_AST  <- 10L
LEADERS_MIN_GAMES_TOV  <- 20L
# Turnovers per game also need minutes, so low-minute players with 0 turnovers
# don't lead the card (owner decision, 2026-11-25): 1,000 minutes, scaled. This
# floor still applies on top of the 70% games rule.
LEADERS_MIN_MINUTES_TOV_PER_GAME <- 1000L
LEADERS_MIN_GAMES_FG3M <- 20L
LEADERS_MIN_GAMES_OREB <- 20L
LEADERS_MIN_GAMES_BLK  <- 20L
LEADERS_MIN_GAMES_STL  <- 30L
# Shooting, by attempts of that shot type.
LEADERS_MIN_FTA_FT_PCT   <- 250L
LEADERS_MIN_FGA_FG_PCT   <- 250L
LEADERS_MIN_FG3A_FG3_PCT <- 150L
# Rates, by minutes.
LEADERS_MIN_MINUTES_USG_PCT <- 250L
LEADERS_MIN_MINUTES_AST_PCT <- 250L
LEADERS_MIN_MINUTES_ORB_PCT <- 400L
LEADERS_MIN_MINUTES_DRB_PCT <- 400L
LEADERS_MIN_MINUTES_TOV_PCT <- 1000L
LEADERS_MIN_MINUTES_EFG_PCT <- 1000L
LEADERS_MIN_MINUTES_TS_PCT  <- 1000L
# RAPM (offensive, defensive, total), by possessions on EACH side.
LEADERS_MIN_POSS_PER_SIDE_RAPM <- 2000L
# The RAPM cards use their own current-season fit, written here by
# build_player_leaders.R. The ensemble's cache/rapm_ratings.rds (fit by
# rapm_engine.R, RAPM_SEASON) is separate and unchanged.
LEADERS_RAPM_CACHE_FILE <- "rapm_ratings_leaders.rds"

# ---------------------------------------------------------------------------
# Rotation analysis (NBA_analytics#294 epic; constants added by #295)
# ---------------------------------------------------------------------------
# Owner decisions from the rotation design interview. The JSON contract these
# feed is docs/rotations_contract.md; the web tests mirror these values in
# web/tests/contracts/rotations.contract.test.ts, so change both together.
#
# ROTATION_ALL_TEAMS: the 30 team codes used across the site (web/lib/teams.ts,
#   teamEnum in web/tests/contracts/schemas.ts), in the order index.json lists
#   them. The one hand-typed copy; build_rotation_cards.R and
#   rotation_file_checks.R fall back to the same list only when sourced without
#   this file, and tests/test_rotation_file_checks.R checks those copies match.
ROTATION_ALL_TEAMS <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
                        "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
                        "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS")
# NBA_TEAM_CROSSWALK (NBA_analytics#350): ESPN team id and ESPN abbreviation for
#   every pipeline team code (ROTATION_ALL_TEAMS) and the short franchise nickname
#   the prediction log and schedule spine key on (team_name_resolver.R,
#   `team_short_display_name`). ESPN ids/abbreviations are those of
#   site.api.espn.com/apis/site/v2/sports/basketball/nba/teams (checked
#   2026-12-04; same ids as load_embeddings.R's fallback table); the six
#   abbreviations ESPN spells differently are build_game_details.R's
#   ESPN_ABBR_FIXUPS. Checked by tests/test_team_crosswalk.R.
NBA_TEAM_CROSSWALK <- data.frame(
  team = c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
           "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
           "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS"),
  espn_id = c("1", "2", "17", "30", "4", "5", "6", "7", "8", "9",
              "10", "11", "12", "13", "29", "14", "15", "16", "3", "18",
              "25", "19", "20", "21", "22", "23", "24", "28", "26", "27"),
  espn_abbr = c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GS",
                "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NO", "NY",
                "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SA", "TOR", "UTAH", "WSH"),
  short_display_name = c("Hawks", "Celtics", "Nets", "Hornets", "Bulls", "Cavaliers",
                         "Mavericks", "Nuggets", "Pistons", "Warriors", "Rockets",
                         "Pacers", "Clippers", "Lakers", "Grizzlies", "Heat", "Bucks",
                         "Timberwolves", "Pelicans", "Knicks", "Thunder", "Magic",
                         "76ers", "Suns", "Trail Blazers", "Kings", "Spurs", "Raptors",
                         "Jazz", "Wizards"),
  stringsAsFactors = FALSE
)
# NBA_TEAM_FULL_NAMES (front-office#313, MT-2): full team name per pipeline team code,
#   the `name` field of teams_index.json. Same names as web/lib/teams.ts
#   NBA_TEAMS_METADATA[*].fullName (web/tests/contracts/teams_index.contract.test.ts
#   checks they agree); tests/test_teams_index_export.R checks every crosswalk team has one.
NBA_TEAM_FULL_NAMES <- c(
  ATL = "Atlanta Hawks",          BOS = "Boston Celtics",         BKN = "Brooklyn Nets",
  CHA = "Charlotte Hornets",      CHI = "Chicago Bulls",          CLE = "Cleveland Cavaliers",
  DAL = "Dallas Mavericks",       DEN = "Denver Nuggets",         DET = "Detroit Pistons",
  GSW = "Golden State Warriors",  HOU = "Houston Rockets",        IND = "Indiana Pacers",
  LAC = "LA Clippers",            LAL = "Los Angeles Lakers",     MEM = "Memphis Grizzlies",
  MIA = "Miami Heat",             MIL = "Milwaukee Bucks",        MIN = "Minnesota Timberwolves",
  NOP = "New Orleans Pelicans",   NYK = "New York Knicks",        OKC = "Oklahoma City Thunder",
  ORL = "Orlando Magic",          PHI = "Philadelphia 76ers",     PHX = "Phoenix Suns",
  POR = "Portland Trail Blazers", SAC = "Sacramento Kings",       SAS = "San Antonio Spurs",
  TOR = "Toronto Raptors",        UTA = "Utah Jazz",              WAS = "Washington Wizards"
)
# ROTATION_PILOT_TEAMS: teams with live rotation pages (pilot_active in
#   rotations/index.json). The name is kept from the two-team pilot so the JSON
#   contract does not change; the owner signed off on all 30 teams.
ROTATION_PILOT_TEAMS <- ROTATION_ALL_TEAMS
# ROTATION_FLOOR_MINUTES_DEFAULT: minimum shared minutes for a pair before any
#   card can be shown, used for every stat until the per-stat reliability study
#   (#302) sets its own floors. A quick study on net rating found it near noise
#   under 300 minutes.
ROTATION_FLOOR_MINUTES_DEFAULT <- 300
# ROTATION_FLOOR_MINUTES_MIN: no per-stat floor may be set below this, whatever
#   the reliability study finds.
ROTATION_FLOOR_MINUTES_MIN <- 100
# ROTATION_FLOOR_MINUTES_<STAT>: per-stat minimum shared minutes, set by the
#   split-half reliability study (#302) on 2025-26 stints for all 30 teams;
#   method, tables and rule in docs/rotation_floor_study.md, reproduced with
#   tools/rotation_floor_study.R. Rule: the lowest band edge from which
#   full-season (Spearman-Brown) reliability stays >= 0.50; if a stat never
#   gets there, >= 0.25 but not below ROTATION_FLOOR_MINUTES_DEFAULT; if not
#   even that, the top band edge (800). "rel" below is that band's reliability.
ROTATION_FLOOR_MINUTES_NET_RATING  <- 450 # rel 0.34 at 450-600; never 0.50 (doc table)
ROTATION_FLOOR_MINUTES_OFF_RATING  <- 450 # rel 0.36 at 450-600; never 0.50 (doc table)
ROTATION_FLOOR_MINUTES_DEF_RATING  <- 450 # rel 0.25 at 450-600; never 0.50 (doc table)
ROTATION_FLOOR_MINUTES_AST_RATE    <- 450 # rel 0.57 at 450-600, 0.61 at 800+ (doc table)
ROTATION_FLOOR_MINUTES_TS_PCT      <- 800 # rel 0.247 at 800+, its best band; never 0.25 (doc table)
ROTATION_FLOOR_MINUTES_SHOT_MIX    <- 100 # rel 0.55 at 100-200, 0.77 at 800+ (doc table)
ROTATION_FLOOR_MINUTES_TOV_RATE    <- 300 # rel 0.33 at 300-450; never 0.50 in every band above (doc table)
ROTATION_FLOOR_MINUTES_OREB_RATE   <- 450 # rel 0.53 at 450-600, 0.58 at 800+ (doc table)
ROTATION_FLOOR_MINUTES_DREB_RATE   <- 450 # rel 0.29 at 450-600; never 0.50 (doc table)
ROTATION_FLOOR_MINUTES_USAGE       <- 200 # rel 0.60 at 200-300, 0.83 at 800+ (doc table)
ROTATION_FLOOR_MINUTES_OPP_EFG_PCT <- 450 # rel 0.27 at 450-600; never 0.50 (doc table)
# ROTATION_FDR_Q: false discovery rate across one team's Impact tests (qualified
#   pair x Impact-stat tests, #317), controlled with ROTATION_FDR_METHOD. A card
#   needs an adjusted p <= this AND an interval excluding zero.
ROTATION_FDR_Q <- 0.10
# ROTATION_FDR_METHOD: p.adjust() method for that correction. Benjamini-Hochberg
#   ("BH") over the team's Impact tests only; Style tests are not corrected and
#   never become cards (#317). Owner decision (#317), replacing
#   Benjamini-Yekutieli ("BY") over all 11 stats (#297). Reason: BY is strict
#   (about q / 6.8 at ~495 tests), so real findings rarely pass, and Style
#   stats need no card. Since #318 the p-values are calibrated (jackknife SE,
#   t reference with G - 1 df, weak player priors): under no effect the share
#   of p < 0.01 is 0.008-0.011 for every stat (usage was 0.038). Measured on
#   300 no-effect synthetic seeds (200 refits;
#   tools/study_rotation_pvalue_calibration.R), the share of seeds with any
#   false card is 0.077 [0.049, 0.113] for BH on Impact (0.260 before #318),
#   within the nominal 0.10: about 1 team in 13 with no real effects would show
#   a false card.
ROTATION_FDR_METHOD <- "BH"
# ROTATION_BOOTSTRAP_N: game-level bootstrap refits of the ridge model used for
#   each card's interval.
ROTATION_BOOTSTRAP_N <- 1000
# ROTATION_STAT_CATEGORY_<STAT>: the category of each stat (#317).
#   "impact": the stat has a better direction, so a card says whether the team
#   is better or worse with the pair together. Only Impact stats are tested and
#   carded. "style": no better direction; Style stats are not tested, get no
#   cards and stay in the explorer. Read through rotation_stat_category() in
#   build_rotation_cards.R, which sets the test family; every stat needs one.
ROTATION_STAT_CATEGORY_NET_RATING  <- "impact" # higher is better
ROTATION_STAT_CATEGORY_OFF_RATING  <- "impact" # higher is better
ROTATION_STAT_CATEGORY_DEF_RATING  <- "impact" # lower is better
ROTATION_STAT_CATEGORY_AST_RATE    <- "style"  # how shots are created; neither direction is better
ROTATION_STAT_CATEGORY_TS_PCT      <- "impact" # higher is better
ROTATION_STAT_CATEGORY_SHOT_MIX    <- "style"  # where shots come from; neither direction is better
ROTATION_STAT_CATEGORY_TOV_RATE    <- "impact" # lower is better
ROTATION_STAT_CATEGORY_OREB_RATE   <- "impact" # higher is better
ROTATION_STAT_CATEGORY_DREB_RATE   <- "impact" # higher is better
ROTATION_STAT_CATEGORY_USAGE       <- "style"  # who uses the plays; neither direction is better
ROTATION_STAT_CATEGORY_OPP_EFG_PCT <- "impact" # lower is better
# ROTATION_MAX_CARDS: cards shown per team; every card is an Impact finding
#   (#317). The rest that passed go to the "Also passed" list.
ROTATION_MAX_CARDS <- 9
# ROTATION_MAX_CARDS_PER_PAIR: (Impact) cards any one pair can take, so one duo
#   cannot fill the page.
ROTATION_MAX_CARDS_PER_PAIR <- 3
# ROTATION_ESTIMATE_MINUTES_OPTIONS: the "minutes together" choices of the
#   ranked estimates list (#294 ranked-estimates spec). For each option the
#   stage fits the models once more with that many shared minutes as the floor
#   of every stat (never under ROTATION_FLOOR_MINUTES_MIN) and writes every
#   tested pairing to <team>_estimates.json. ROTATION_ESTIMATE_MINUTES_DEFAULT
#   is the option a page opens on; it must be one of the options. Mirrored in
#   web/lib/rotationsConfig.ts (checked by web/tests/unit/rotationEstimatesConfig.test.ts).
ROTATION_ESTIMATE_MINUTES_LOW  <- 100
ROTATION_ESTIMATE_MINUTES_MID  <- 250
ROTATION_ESTIMATE_MINUTES_HIGH <- 450
ROTATION_ESTIMATE_MINUTES_OPTIONS <- c(ROTATION_ESTIMATE_MINUTES_LOW, ROTATION_ESTIMATE_MINUTES_MID,
                                       ROTATION_ESTIMATE_MINUTES_HIGH)
ROTATION_ESTIMATE_MINUTES_DEFAULT <- ROTATION_ESTIMATE_MINUTES_MID
# ROTATION_SMALL_SAMPLE_MINUTES: explorer sample tiers. Under this many minutes a
#   split is greyed as "mostly noise"; from here up to the stat's floor it is
#   labelled "small sample"; at or above the floor it is shown normally.
ROTATION_SMALL_SAMPLE_MINUTES <- 100

# CACHE_COACHING_JSON, CACHE_CBA_JSON, CACHE_MATCHUPS_JSON and
# CACHE_PLAYOFF_MATCHUPS are the ORIGINAL names for four of the paths listed
# here, kept as aliases so existing call sites keep working. They are
# misnamed -- they are published web artifacts, not caches -- and the WEB_JSON_*
# names are the ones new code should use. Defined as aliases rather than
# duplicated literals so the two names can never point at different files.
CACHE_COACHING_JSON    <- WEB_JSON_COACHING_METRICS
CACHE_CBA_JSON         <- WEB_JSON_CBA_CAP_SHEET
CACHE_MATCHUPS_JSON    <- WEB_JSON_MATCHUPS_SLATES
CACHE_PLAYOFF_MATCHUPS <- WEB_JSON_PLAYOFF_SERIES_MATCHUPS

# ---------------------------------------------------------------------------
# Data-file lifecycle (NBA_analytics#235, shared four-sport design)
# ---------------------------------------------------------------------------
# Every top-level web/public/data/*.json entry in data_manifest.json carries
# `lifecycle`, one of WEB_DATA_LIFECYCLES ("live", "season_final", "archived").
# In season, every published payload is "live"; freeze and off-season scoping
# arrive at season end via the shared freeze_season.R design.
WEB_DATA_LIFECYCLES <- c("live", "season_final", "archived")

# Lifecycle per file name: a named list mapping basename -> list(lifecycle = "live")
# for every file in season.
nba_data_lifecycle <- function(files) {
  files <- basename(files)
  out <- lapply(files, function(f) list(lifecycle = "live"))
  names(out) <- files
  out
}

# Content hash used for frozen_sha256: sha256 of the file's bytes with CRLF
# normalised to LF, so a checkout with a different core.autocrlf does not read
# as a changed file.
nba_lifecycle_sha256 <- function(path) {
  if (!file.exists(path)) return(NA_character_)
  sz <- file.info(path)$size
  b <- if (is.na(sz) || sz == 0) raw(0) else readBin(path, "raw", n = sz)
  cr <- which(b == as.raw(13L))
  if (length(cr)) {
    crlf <- cr[cr < length(b) & b[pmin(cr + 1L, length(b))] == as.raw(10L)]
    if (length(crlf)) b <- b[-crlf]
  }
  unname(as.character(tools::sha256sum(bytes = b)))
}
# ---------------------------------------------------------------------------
# Game-day forecast logging (NBA_analytics#515). ON from 2027-01-01 (owner's
# go-ahead 2026-12-22; until then the weekly path runs exactly as before).
#
# Today the prediction log is filled once a week: on Tuesdays,
# log_todays_predictions() runs tools/project_week_predictions.R for the whole
# Tuesday->Monday week. The game-day path (tools/daily_forecast_logger.R) logs
# each game from its own game day's morning ratings instead.
#
# The game-day path runs only when BOTH hold:
#   * NBA_DAILY_FORECAST_ENABLED is TRUE (flipping it needs the owner's yes), and
#   * the run's date is on or after NBA_DAILY_FORECAST_START.
# While it is FALSE nothing about the weekly path changes, whatever the date.
# To undo: set it back to FALSE (and revert the weekly-page line in
# web/components/GameDayForecastNote.tsx). Rows already logged stay.
NBA_DAILY_FORECAST_ENABLED <- TRUE
NBA_DAILY_FORECAST_START   <- as.Date("2027-01-01")
# A forecast is refused when the run is less than this many minutes before
# game_start (or after it).
NBA_DAILY_FORECAST_CUTOFF_MINS <- 15
# Game day is the date of game_start in this time zone.
NBA_DAILY_FORECAST_TZ <- "America/New_York"

# Only the 09:00 daily run may log on the game-day path (#600). The 02:00 and
# 18:00 refresh slots run the same schedule_daily.bat, so the entry point that
# starts the 09:00 run (the aggregator's tools/run_slot_a.ps1) marks its child
# processes with this environment variable. Missing or any other value: the
# game-day path logs nothing and says why.
NBA_DAILY_FORECAST_SLOT_ENV <- "FRONT_OFFICE_SLOT"
NBA_DAILY_FORECAST_SLOT     <- "A"
# The run must also start, and log, between 08:00 and 12:59 US Eastern: the same
# morning window the shadow test uses (SHADOW_WINDOW_HOURS_ET). A daily run
# started by hand in the afternoon therefore logs nothing.
NBA_DAILY_FORECAST_WINDOW_HOURS_ET <- 8:12

# Today's date for forecasts: US Eastern, whatever the machine's time zone.
nba_forecast_today <- function(now = Sys.time()) {
  as.Date(format(now, "%Y-%m-%d", tz = NBA_DAILY_FORECAST_TZ))
}

nba_daily_forecast_active <- function(today = nba_forecast_today(),
                                      enabled = NBA_DAILY_FORECAST_ENABLED,
                                      start = NBA_DAILY_FORECAST_START) {
  today <- as.Date(today)
  isTRUE(enabled) && length(today) == 1L && !is.na(today) &&
    !is.na(start) && today >= as.Date(start)
}

# ---------------------------------------------------------------------------
# This season's games in the player ratings (NBA_analytics#637). OFF.
#
# The player ratings in roster_bottom_up_engine.R use past seasons only. When
# this is on, this season's regular-season games before the forecast date are
# added at the weight below (past seasons count 1.0 or 1.5). The change passed
# its test on 2024-25 and 2025-26; the weight was fixed before that test, so do
# not retune it here. It moves game forecasts and season projections alike.
#
# On only when BOTH hold: the flag is TRUE (flipping it needs the owner's yes)
# and the run's date is on or after the start date. To undo: set it to FALSE.
NBA_IN_SEASON_RATINGS_ENABLED <- FALSE
NBA_IN_SEASON_RATINGS_START   <- as.Date("2027-01-15")
NBA_IN_SEASON_RATINGS_WEIGHT  <- 12

nba_in_season_ratings_active <- function(today = nba_forecast_today(),
                                         enabled = NBA_IN_SEASON_RATINGS_ENABLED,
                                         start = NBA_IN_SEASON_RATINGS_START) {
  nba_daily_forecast_active(today, enabled = enabled, start = start)
}

# Date the daily picture draws by default: the forecast date (US Eastern) once
# game-day logging is on, the machine's own date until then.
nba_picture_today <- function(now = Sys.time()) {
  et <- nba_forecast_today(now)
  if (isTRUE(nba_daily_forecast_active(et))) et else Sys.Date()
}
