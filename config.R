# config.R — MLB Analytics shared configuration
#
# Single source of truth for cache paths, the team/ID table, and WAR-source
# selection. This is Phase 1's shared prerequisite (issue #13): Wave 1's four
# ingestion scripts (mlb_ingest.R, mlb_stats_sync.R, mlb_injury_scraper.R,
# mlb_id_crosswalk.R) and Wave 2's run_full_pipeline.R skeleton (issue #14)
# all `source("config.R")`.
#
# Derived from docs/MLB_IMPLEMENTATION_PLAN.md Phase 1 and
# docs/MLB_REPLICATION_PLAN.md §1/§2 — read those before changing this file.
#
# Hard rule carried forward from both docs' "constants this plan explicitly
# refuses to finalize" sections: this file must never hardcode the Pythagorean
# exponent, any Elo constant (home-field advantage, travel-penalty coefficient,
# rest-point value, starting-pitcher blend coefficient, game-score weights),
# Marcel's weighting constants, run-environment sigma, or any roster-rule-
# derived pipeline constant. Every one of those appears below as an explicit
# placeholder (NULL / NA) naming the later script that must compute it from
# this repo's own ingested data — never a number copied from either doc or a
# sibling repo's config.R.

# ---------------------------------------------------------------------------
# 0. Packages
# ---------------------------------------------------------------------------
# baseballr is this repo's intended primary package for MLB Stats API /
# Statcast / FanGraphs access (MLB_REPLICATION_PLAN.md §2a), but it is not
# installed in this environment as of this writing. This file does not
# install packages (Tier 0/1 scope only). It prefers baseballr when available
# and falls back to a direct, documented call against the public MLB Stats
# API endpoint (statsapi.mlb.com/api/v1/teams), which §2b confirms is
# unauthenticated and publicFacing:true. jsonlite is used for that fallback
# and is already installed in this environment.
.mlb_has_baseballr <- requireNamespace("baseballr", quietly = TRUE)
.mlb_has_jsonlite <- requireNamespace("jsonlite", quietly = TRUE)

# ---------------------------------------------------------------------------
# 1. Paths
# ---------------------------------------------------------------------------
MLB_ROOT_DIR <- normalizePath(
  if (nzchar(Sys.getenv("MLB_ANALYTICS_ROOT"))) Sys.getenv("MLB_ANALYTICS_ROOT") else getwd(),
  winslash = "/", mustWork = FALSE
)

MLB_CACHE_ROOT <- file.path(MLB_ROOT_DIR, "cache")

# Cache-path convention for Wave 1's four ingestion scripts (issue #13):
# each script gets its own named stage and therefore its own cache
# subdirectory, so none of the four can collide on a shared file name.
# `cache_path(stage, ...)` is the one place that convention lives — scripts
# should call this helper rather than hand-building paths under
# MLB_CACHE_ROOT themselves.
MLB_CACHE_STAGES <- list(
  ingest        = "ingest",        # mlb_ingest.R         (schedule/box score/Statcast)
  stats_sync    = "stats_sync",    # mlb_stats_sync.R      (FanGraphs leaderboard sync)
  injury        = "injury",        # mlb_injury_scraper.R  (ESPN injuries feed)
  id_crosswalk  = "id_crosswalk",  # mlb_id_crosswalk.R    (cross-vendor ID join table)
  pythag        = "pythag",        # mlb_pythag_baseline.R (Pythagorean win expectation)
  ratings       = "ratings",       # mlb_elo_engine.R      (Elo ratings w/ pitcher adjustment)
  specialty     = "specialty",     # mlb_marcel_baseline.R, mlb_bullpen_fatigue.R
  postseason    = "postseason",    # mlb_postseason_simulator.R (Phase 4 bracket simulator)
  viz           = "viz",           # tools/viz_*.R (Phase 9 quantitative visualization suite)
  coaching      = "coaching"       # build_coaching_dataset.R (Stats API coaching staffs, front-office#291)
)

#' Build (and create, if needed) a cache path for one pipeline stage.
#'
#' @param stage One of names(MLB_CACHE_STAGES) — "ingest", "stats_sync",
#'   "injury", or "id_crosswalk". Each Wave 1 script should pass its own
#'   stage name so the four scripts never write into the same subdirectory.
#' @param ... Optional additional path segments (e.g. a filename) appended
#'   under that stage's subdirectory.
#' @param create If TRUE (default), creates the directory if it does not
#'   already exist.
#' @return A normalized file path string.
cache_path <- function(stage, ..., create = TRUE) {
  if (!stage %in% names(MLB_CACHE_STAGES)) {
    stop(sprintf(
      "cache_path(): unknown stage '%s' — must be one of: %s",
      stage, paste(names(MLB_CACHE_STAGES), collapse = ", ")
    ))
  }
  stage_dir <- file.path(MLB_CACHE_ROOT, MLB_CACHE_STAGES[[stage]])
  if (create && !dir.exists(stage_dir)) {
    dir.create(stage_dir, recursive = TRUE, showWarnings = FALSE)
  }
  extra <- c(...)
  if (length(extra) == 0) {
    return(normalizePath(stage_dir, winslash = "/", mustWork = FALSE))
  }
  normalizePath(file.path(stage_dir, do.call(file.path, as.list(extra))),
                winslash = "/", mustWork = FALSE)
}

# Atomic file writes (MLB-Analytics#292): write_atomic(), write_rds_atomic(),
#   write_json_atomic(), write_lines_atomic() and write_csv_atomic().
#   `local = TRUE` puts them wherever config.R itself is being loaded. Files
#   that can run without config.R source R/atomic_write.R themselves. Looked
#   up under MLB_ROOT_DIR first, then the working directory (a sandboxed
#   MLB_ANALYTICS_ROOT may not hold R/).
.mlb_aw_file <- unique(file.path(c(MLB_ROOT_DIR, getwd()), "R", "atomic_write.R"))
.mlb_aw_file <- .mlb_aw_file[file.exists(.mlb_aw_file)][1]
if (!is.na(.mlb_aw_file)) source(.mlb_aw_file, local = TRUE)
rm(.mlb_aw_file)

# ---------------------------------------------------------------------------
# 2. WAR source (Phase 1's one open decision this phase actually resolves)
# ---------------------------------------------------------------------------
# MLB_IMPLEMENTATION_PLAN.md Phase 1 / MLB_REPLICATION_PLAN.md §2a & §3:
# baseballr's Baseball-Reference-backed functions report live HTTP 403
# breakage, so there is no confirmed baseballr path to bWAR. fWAR (FanGraphs,
# via fg_batter_leaders()/fg_pitcher_leaders()) is the default WAR source.
# Do not average fWAR and bWAR or treat them as redundant (§1 failure mode 4).
MLB_WAR_SOURCE <- "fWAR"

# ---------------------------------------------------------------------------
# 3. Team / ID table — seeded from a live MLB Stats API call, not hand-typed
# ---------------------------------------------------------------------------
# Endpoint (confirmed unauthenticated/public, MLB_REPLICATION_PLAN.md §2b):
#   GET https://statsapi.mlb.com/api/v1/teams?sportId=1&activeStatus=Y
# Preferred accessor once baseballr is installed: baseballr::mlb_teams()
# (wraps the same /teams endpoint per §2a's function catalog).
#
# build_mlb_team_table() is the single documented seeding call for this
# table. It is called once below (guarded by tryCatch so a network-less
# environment still sources this file successfully — see success criterion
# 1) and the result is cached to disk via cache_path("id_crosswalk", ...) so
# later sources of this file do not require a live call every time.
build_mlb_team_table <- function() {
  if (.mlb_has_baseballr) {
    # Preferred path once baseballr is installed in this environment.
    return(baseballr::mlb_teams())
  }
  if (!.mlb_has_jsonlite) {
    stop("Neither baseballr nor jsonlite is available to seed the team table.")
  }
  # Documented fallback: direct call against the same public endpoint
  # baseballr::mlb_teams() itself wraps.
  resp <- jsonlite::fromJSON(
    "https://statsapi.mlb.com/api/v1/teams?sportId=1&activeStatus=Y"
  )
  resp$teams
}

.mlb_team_table_cache_file <- cache_path("id_crosswalk", "mlb_teams.rds")

#' Get the MLB team/ID table, loading from cache if present, otherwise
#' calling build_mlb_team_table() live and caching the result.
get_mlb_team_table <- function(refresh = FALSE) {
  if (!refresh && file.exists(.mlb_team_table_cache_file)) {
    return(readRDS(.mlb_team_table_cache_file))
  }
  teams <- build_mlb_team_table()
  tryCatch(
    saveRDS(teams, .mlb_team_table_cache_file),
    error = function(e) invisible(NULL)
  )
  teams
}

# Seed MLB_TEAMS now via the live/cached call above. Wrapped in tryCatch so
# sourcing this file never hard-fails in a network-less or baseballr-less
# environment (e.g. CI) — in that failure case MLB_TEAMS is an empty
# data.frame and a warning is raised naming the fallback endpoint to retry.
MLB_TEAMS <- tryCatch(
  get_mlb_team_table(),
  error = function(e) {
    warning(
      "config.R: could not seed MLB_TEAMS from a live call. ",
      "Retry via get_mlb_team_table(refresh = TRUE) once network/baseballr ",
      "is available. Documented source: GET https://statsapi.mlb.com/api/v1/",
      "teams?sportId=1&activeStatus=Y (or baseballr::mlb_teams()). ",
      "Original error: ", conditionMessage(e)
    )
    data.frame()
  }
)

# ---------------------------------------------------------------------------
# 4. Roster-rule & Postseason Facts (live-confirmed, structural)
# ---------------------------------------------------------------------------
# MLB_REPLICATION_PLAN.md §6 item 6: these three numbers are live-confirmed
# rule facts (not empirically-derived modeling constants) and may be used
# structurally (e.g. to validate roster size in mlb_ingest.R). Do NOT derive
# any additional pipeline-internal constant from them (e.g. an invented
# bullpen-usage denominator) — that would be exactly the kind of
# roster-rule-derived constant §3 of this file's placeholders section below
# reserves for Phase 2's tools/derive_mlb_constants.R.
MLB_ROSTER_RULES <- list(
  active_roster_max               = 26L,
  september_postseason_expansion  = 28L,
  offseason_roster_max            = 40L
)

# Postseason bracket and rule specifications (MLB_REPLICATION_PLAN.md §6 items 4 & 5):
#   - 12-team bracket: 6 per league (3 division winners seeded 1-3, 3 wild cards seeded 4-6).
#   - Seeds 1-2 receive first-round byes.
#   - Wild Card Round (WC): Best-of-3, hosted entirely by higher seed (3-0 format).
#   - Division Series (DS): Best-of-5, 2-2-1 home format.
#   - League Championship Series (LCS): Best-of-7, 2-3-2 home format.
#   - World Series (WS): Best-of-7, 2-3-2 home format (higher regular-season win% hosts).
#   - Manfred-man rule (automatic runner on 2nd in extra innings) applies ONLY
#     in regular season; postseason extra innings use traditional rules.
MLB_POSTSEASON_RULES <- list(
  teams_per_league   = 6L,
  total_teams        = 12L,
  series_length      = list(
    wild_card    = 3L,
    div_series   = 5L,
    champ_series = 7L,
    world_series = 7L
  ),
  home_format        = list(
    wild_card    = c("higher", "higher", "higher"),
    div_series   = c("higher", "higher", "lower", "lower", "higher"),
    champ_series = c("higher", "higher", "lower", "lower", "lower", "higher", "higher"),
    world_series = c("higher", "higher", "lower", "lower", "lower", "higher", "higher")
  ),
  ghost_runner_extra_innings = FALSE # Traditional rules in postseason
)

# ---------------------------------------------------------------------------
# 5. Placeholders for constants Phase 2+ must empirically derive
# ---------------------------------------------------------------------------
# None of the values below may ever be set to a number copied from
# MLB_IMPLEMENTATION_PLAN.md, MLB_REPLICATION_PLAN.md, or any sibling repo's
# config.R (e.g. 538's own 4.7 / 24 / 9.6 / -0.31 / 2.3 / 47.4 /
# 1.5/2/2/3/4, or Pythagorean exponents 2 / 1.83 / 0.287). Each is NULL (or a
# named NA inside a list) until the named derivation script actually computes
# it from this repo's own ingested data.

# Pythagorean win-expectation exponent.
# Empirically derived by: tools/derive_mlb_constants.R (2026-10-17, grid search across 2,432 games)
# Optimal fixed exponent = 1.79 (RMSE = 3.130 wins); Pythagenpat variable exponent remains default.
MLB_PYTHAG_EXPONENT <- 1.79

# Pythagenpat power z in exponent = ((RS + RA) / G)^z.
# Empirically derived by: tools/derive_mlb_constants.R (2026-12-04, grid search
# over z in [0.10, 0.50] on the 2024 schedule, 2,432 games, 30 teams)
# Best z = 0.268 (RMSE = 3.162 wins). Used by pythagenpat_win_pct(), which the
# walk-forward research backtest in variant_comparison.R calls.
MLB_PYTHAGENPAT_POWER <- 0.268

# Elo constants (FiveThirtyEight methodology).
# Travel, rest and the Game Score weights were typed in from 538's and Tango's
# published values, not derived; the engine applies the travel term as a fixed
# travel_coef * 500^(1/3) on every road team (no distance).
# tools/study_mlb_constants.R refits each one and grades typed vs refit out of
# sample: docs/MLB_CONSTANTS_STUDY.md.
#
# Game model settings shipped by MLB-Analytics#231 (owner decision 2026-12-09):
# Test A (rating carry-over, SB-8b) plus the SB-8c step 2 walk-forward settings.
# Evidence: regular-season Brier vs the previous production model -20.5e-4
# [-26.0, -15.0] over 8 walk-forward test seasons (2018, 2019, 2021-2026), and
# -4.2e-4 [-7.1, -1.5] vs Test A alone (docs/research/model_upgrade_sb8c.md and
# model_upgrade_sb8e.md on branch mlb-model-upgrade; summary in
# docs/MLB_CONSTANTS_STUDY.md section 8). Values before #231 are noted inline.
MLB_ELO_HOME_FIELD_ADVANTAGE        <- 20    # SB-8c step 2 (was 14.9, the 2024 home win rate)
MLB_ELO_TRAVEL_PENALTY_COEFFICIENT  <- -0.31 # 538 value; applied as -0.31 * 500^(1/3) to every road team
MLB_ELO_REST_POINT_VALUE            <- 2.3   # Rating points per day of rest (capped at 3 days)
MLB_ELO_STARTING_PITCHER_BLEND_COEF <- 3.5   # ratingAdj = 3.5 * (pitcher_rGS - team_rGS); SB-8c step 2 (was 4.7)
MLB_ELO_K_FACTOR                    <- 4     # Rating points per unit of surprise (kept by SB-8c step 2)
MLB_ELO_PITCHER_RGS_WEIGHT          <- 0.10  # Weight of each new start in a pitcher's rolling Game Score (kept)
MLB_ELO_TEAM_RGS_WEIGHT             <- 0.025 # Weight of each new start in a team's rolling Game Score; SB-8c step 2 (was 0.05)
# Test A: each season starts a team at 1500 + kept * (its final rating last
# season - last season's league mean). 0 = every team restarts at 1500 (the
# behaviour before #231).
MLB_ELO_CARRYOVER_KEPT              <- 0.5
# SB-8c pitcher prior: a starter's opening rolling Game Score is the
# 5/4/3-weighted mean of his Game Scores in seasons S-1..S-3, regressed to the
# league mean of those starts with R x 5 weighted starts of league average.
# Starters with no earlier start get no prior (team rGS until their first
# start). It replaces the FanGraphs-WAR seed (seed_pitcher_rgs()); NULL turns
# the prior off and restores that seed.
MLB_ELO_PITCHER_PRIOR_R             <- 10
MLB_ELO_PITCHER_PRIOR_WEIGHTS       <- c(5, 4, 3) # seasons S-1, S-2, S-3
# Earlier seasons run_elo_engine() replays before the target season so the
# carry-over and the pitcher prior have their inputs (S-4..S-1). The oldest one
# starts every team at 1500; with kept = 0.5 its effect on season S is small.
MLB_ELO_HISTORY_SEASONS             <- 4L
MLB_ELO_GAME_SCORE_WEIGHTS <- list(
  base       = 47.4, # Tangotiger modified Bill James base score
  strikeouts = 1.0,  # +1.0 per strikeout
  outs       = 1.5,  # +1.5 per out recorded (0.5 per out above base 1.0)
  walks      = -2.0, # -2.0 per walk
  hits       = -2.0, # -2.0 per hit
  runs       = -3.0, # -3.0 per run allowed
  homeruns   = -4.0  # -4.0 per home run allowed
)

# Park-factor normalization decision (Phase 2):
# Resolved by sourcing directly from FanGraphs' published park factor tables
# (cache/stats_sync/fg_park.rds, synced via baseballr::fg_park() in mlb_stats_sync.R).
# Sourced for all 30 active MLB ballparks, providing 1-year and 3-year venue adjustments.
MLB_PARK_FACTORS <- "FanGraphs"

# Marcel projection weighting constants.
# Batters: Tom Tango's published values (5/4/3 recency, 1200 PA regression,
# .003 / .006 age slopes). tools/study_mlb_constants.R refit them on 2024 and
# tested on 2025; the refit was not better by two standard errors, so these stay.
# Pitchers: refit by tools/study_mlb_constants.R (fit on 2024 ERA, tested on
# 2025: mean squared ERA error 0.197 lower than Tango's 3/2/1, 75 IP, 2.5
# standard errors; docs/MLB_CONSTANTS_STUDY.md section 5). Adopted 2026-12-04.
# The over-29 slope sits at its hard bound of 0 (no age decline in ERA).
MLB_MARCEL_WEIGHTS <- list(
  batter_recency_weights  = c(5, 4, 3),     # Most recent -> oldest
  regression_pa           = 1200,           # Weighted PA of league average blended in
  age_adjustment_over_29  = 0.003,          # Batters: (age - 29) * 0.003 decline per year
  age_adjustment_under_29 = 0.006,          # Batters: (29 - age) * 0.006 growth per year
  pitcher_recency_weights = c(1, 0.8, 0.7), # Most recent -> oldest
  pitcher_regression_ip   = 295,            # Weighted IP of league average blended in
  pitcher_age_adjustment_over_29  = 0,      # Pitchers: ERA change per year over 29
  pitcher_age_adjustment_under_29 = 0.018   # Pitchers: ERA change per year under 29
)

# Run-environment sigma (used in simulation / win-probability spread).
# Empirically derived by: tools/derive_mlb_constants.R (2026-10-17)
# sd(home_score - away_score) across 2,432 completed regular-season games.
MLB_RUN_ENVIRONMENT_SIGMA <- 4.416

# ---------------------------------------------------------------------------
# 5. Secrets / Webhooks
# ---------------------------------------------------------------------------
# Sourced from local .Renviron or environment variable.
# NEVER hardcode a webhook URL in tracked code.
# Downstream stages treat "" as a "webhook not configured" no-op.
MLB_DISCORD_WEBHOOK <- Sys.getenv("MLB_DISCORD_WEBHOOK", Sys.getenv("DISCORD_WEBHOOK_URL", ""))

# ---------------------------------------------------------------------------
# 6. Season scope
# ---------------------------------------------------------------------------
# The season the pipeline, the exporter and the publish gate all operate on.
# Added 2026-10-26: this number previously existed only as `season = 2026`,
# run_full_pipeline()'s default argument, and was re-typed at several other
# call sites. A constant that lives in a function signature is not a single
# source of truth -- tools/publish_web.R needs the same value to recompute a
# slate independently, and reading it out of another script's default argument
# would couple the gate to that script's interface. Bump this at the turn of
# each season; nothing else should carry a literal season number.
MLB_CURRENT_SEASON <- 2026L

# GIF_RERENDER_DAYS (front-office weekly GIF re-render, 2026-11-21 design): render_weekly_gifs.R
# re-runs tools/gif_*.R in season once the last successful render (cache/gif_render_status.json)
# is this many days old. 6, not 7, so a weekly re-render lands before the landing slideshow's
# 7-day window drops the previous set. Override for manual runs with FO_FORCE_GIF_RENDER=1.
GIF_RERENDER_DAYS <- 6

# Season schedule cache written by mlb_ingest.R. Promoted here from the
# `cache_path("ingest", sprintf("mlb_schedule_%d.rds", season))` expression that
# several stages build by hand, so the publish gate and the engines name the
# same file by the same symbol.
CACHE_MLB_SCHEDULE <- function(season = MLB_CURRENT_SEASON) {
  cache_path("ingest", sprintf("mlb_schedule_%d.rds", as.integer(season)))
}

# /player-dna inputs (mlb_player_dna_engine.R): read by these EXACT filenames, never a
# glob. The two FanGraphs leaderboards (written by mlb_stats_sync.R) may hold several
# seasons; the engine uses only their MLB_CURRENT_SEASON rows.
CACHE_DNA_FG_BATTERS  <- cache_path("stats_sync", "fg_batters.rds", create = FALSE)
CACHE_DNA_FG_PITCHERS <- cache_path("stats_sync", "fg_pitchers.rds", create = FALSE)
CACHE_DNA_SCHEDULE    <- cache_path("ingest", sprintf("mlb_schedule_%d.rds", MLB_CURRENT_SEASON), create = FALSE)

# Game types that make up a published slate: regular season plus the four
# postseason rounds (F wild card, D division, L league championship, W World
# Series). Spring training (S), the All-Star game (A) and exhibitions (E) are
# excluded -- they are scheduled but are not part of the season the site
# reports on. Previously a local constant inside tools/export_web_data.R;
# tools/publish_web.R has to filter the schedule the same way to recompute a
# game count, and a second copy of this vector is exactly the drift CLAUDE.md
# forbids. The gate reads this constant and reimplements the *logic*
# (dedupe + week arithmetic) independently -- that is what makes its
# cross-check a check rather than an echo.
MATCHUP_GAME_TYPES <- c("R", "F", "D", "L", "W")

# ---------------------------------------------------------------------------
# 7. Published web artifacts (web/public/data)
# ---------------------------------------------------------------------------
# WEB_DATA_FILES is the set of JSON artifacts that EVERY pipeline run is
# expected to regenerate. It is the list tools/publish_web.R's assertion A
# walks, and it is the aggregate that run_full_pipeline.R's web stages pass to
# run_stage()'s `output =`. Ported from NFL Analytics' config.R, which
# established the convention.
#
# Deliberate NON-members, each for a stated reason:
#   * statcast_spatial_analytics.json and player_spatial_maps.json -- written
#     by tools/export_spatial_analytics.R / tools/export_player_spatial_maps.R
#     behind a `file.exists()` test and a tryCatch that logs non-fatally
#     (tools/export_web_data.R:982-990). They are legitimately absent on a run
#     without Statcast caches, so a run-start mtime assertion over them would
#     be red on a healthy pipeline. Assertion D surfaces their failure instead.
#   * world_series.json -- not produced by the R pipeline at all. It is written
#     by tools/refresh_live_results.R, which runs on a hosted runner in
#     .github/workflows/refresh-results.yml, so its mtime has no relationship
#     to a local run start.
#   * matchups/week-NN.json -- one file per slate, a variable-length set rather
#     than a fixed manifest. matchups_index.json is written in the same step
#     and is the member that stands for them; WEB_MATCHUPS_DIR is published
#     alongside it by the gate's git add.
WEB_PUBLIC_DIR   <- file.path(MLB_ROOT_DIR, "web", "public")
WEB_DATA_DIR     <- file.path(WEB_PUBLIC_DIR, "data")
WEB_MATCHUPS_DIR <- file.path(WEB_DATA_DIR, "matchups")

WEB_JSON_PROJECTIONS_SEASON_TEAMS    <- file.path(WEB_DATA_DIR, "projections_season_teams.json")
WEB_JSON_PROJECTIONS_SEASON_PLAYERS  <- file.path(WEB_DATA_DIR, "projections_season_players.json")
WEB_JSON_PROJECTIONS_MODELS_METADATA <- file.path(WEB_DATA_DIR, "projections_models_metadata.json")
WEB_JSON_PROJECTIONS_DIAGNOSTICS     <- file.path(WEB_DATA_DIR, "projections_diagnostics.json")
WEB_JSON_PROJECTIONS_POSTSEASON_OPS  <- file.path(WEB_DATA_DIR, "projections_postseason_ops.json")
WEB_JSON_PLAYOFF_SERIES_MATCHUPS     <- file.path(WEB_DATA_DIR, "playoff_series_matchups.json")
WEB_JSON_PLAYER_DNA_PROFILES         <- file.path(WEB_DATA_DIR, "player_dna_profiles.json")
WEB_JSON_CLUTCH_LEVERAGE_METRICS     <- file.path(WEB_DATA_DIR, "clutch_leverage_metrics.json")
WEB_JSON_CBT_PAYROLL_SHEET           <- file.path(WEB_DATA_DIR, "cbt_payroll_sheet.json")
WEB_JSON_MATCHUPS_INDEX              <- file.path(WEB_DATA_DIR, "matchups_index.json")
WEB_JSON_PLAYER_LEADERS              <- file.path(WEB_DATA_DIR, "player_leaders.json")
# ZS-1 percentile / z-score block for projections_season_players.json (a
# top-level array, so the block sits beside it; front-office#385). Written by
# tools/export_web_data.R right after the projections file.
WEB_JSON_PROJECTIONS_SEASON_PLAYERS_SS <- file.path(WEB_DATA_DIR, "projections_season_players.standard_scores.json")
WEB_JSON_PROJECTIONS_SEASON_TEAMS_SS   <- file.path(WEB_DATA_DIR, "projections_season_teams.standard_scores.json")
# Per-variant grading for /variants (Plan C, MLB-Analytics#186), written by tools/export_web_data.R
WEB_JSON_VARIANT_COMPARISON          <- file.path(WEB_DATA_DIR, "variant_comparison.json")
# Forecast ledger (Four-Model Scoreboard, MLB-Analytics#217 / front-office#297),
# written by tools/build_forecast_ledger.R. Append-only within a season; one
# season per file (front-office#298 rule 5), the next season's first run starts it
# over after archiving the old rows. Rebuilt by both the in-season pipeline and the
# off-season run and never frozen as season_final (WEB_DATA_CROSS_SEASON_FILES).
WEB_JSON_FORECAST_LEDGER             <- file.path(WEB_DATA_DIR, "forecast_ledger.json")
# My Teams team list (front-office#316, MT-5), written by tools/build_teams_index.R from
# the pipeline's team reference table. Not season data: rebuilt by the in-season
# pipeline (Stage 14a) and the off-season run alike, and never frozen
# (WEB_DATA_CROSS_SEASON_FILES), like the forecast ledger.
WEB_JSON_TEAMS_INDEX                 <- file.path(WEB_DATA_DIR, "teams_index.json")
# Coaching staffs (front-office#291, PA-5), written by build_coaching_dataset.R from the
# MLB Stats API. Not season data: the staffs change in the off-season, so it is rebuilt
# by the in-season pipeline (Stage 14c) and the off-season run alike, and never frozen
# (WEB_DATA_CROSS_SEASON_FILES), like the team list.
WEB_JSON_COACHING_STAFFS             <- file.path(WEB_DATA_DIR, "coaching_staffs.json")
# Non-members of WEB_DATA_FILES (see above), named here so no caller re-types them.
WEB_JSON_STATCAST_SPATIAL_ANALYTICS  <- file.path(WEB_DATA_DIR, "statcast_spatial_analytics.json")
WEB_JSON_PLAYER_SPATIAL_MAPS         <- file.path(WEB_DATA_DIR, "player_spatial_maps.json")
WEB_JSON_SPATIAL_INDEX               <- file.path(WEB_DATA_DIR, "spatial_index.json")
WEB_DIR_SPATIAL                      <- file.path(WEB_DATA_DIR, "spatial")
WEB_JSON_WORLD_SERIES                <- file.path(WEB_DATA_DIR, "world_series.json")
WEB_JSON_OFFSEASON_MONITOR           <- file.path(WEB_DATA_DIR, "offseason_monitor.json")
# Front-office landing feed (front-office#200): written by tools/export_landing_digest.R
WEB_JSON_LANDING_DIGEST              <- file.path(WEB_DATA_DIR, "landing_digest.json")
# Older weekly editions, split out of offseason_monitor.json by build_offseason_monitor.R
# and fetched on demand by the site. Written only when an edition rolls into the archive,
# so it is NOT in WEB_DATA_FILES_OFFSEASON (assertion A would be red on a normal week).
# tools/publish_web.R stages it alongside those files whenever it exists.
WEB_JSON_OFFSEASON_ARCHIVE           <- file.path(WEB_DATA_DIR, "archive", "offseason_2026_editions.json")
# Rotation & Bullpen page (front-office#290): starting rotation, bullpen roles and lineups for one
# completed regular season, written by mlb_rotation_bullpen.R (Stage 9b) from MLB Stats API box
# scores and play-by-play plus FanGraphs gmLI. Declared as that stage's own strict output, not a
# WEB_DATA_FILES member; it is a season file (WEB_DATA_SEASON_FILES) covering the regular season
# only (WEB_DATA_REGULAR_SEASON_FILES).
WEB_JSON_ROTATION_BULLPEN            <- file.path(WEB_DATA_DIR, "rotation_bullpen.json")
ROTATION_BULLPEN_SEASON  <- MLB_CURRENT_SEASON  # the most recent season (2026 is complete)
ROTATION_MIN_STARTS      <- 5L   # starters listed in the rotation table
ROTATION_LONG_BREAK_DAYS <- 14L  # a gap longer than this (injured list, demotion) is not "rest"
BULLPEN_MIN_APPEARANCES  <- 10L  # relievers listed for a club
BULLPEN_CLOSER_MIN_SAVES <- 10L  # closer: the club's saves leader, if he has at least this many
BULLPEN_SETUP_MIN_HOLDS  <- 8L   # setup: holds leaders (not the closer) with at least this many
BULLPEN_SETUP_MAX        <- 2L   # at most this many setup men per club
LINEUP_TOP_N             <- 3L   # players listed per batting-order slot and per position

WEB_DATA_FILES <- c(
  WEB_JSON_PROJECTIONS_SEASON_TEAMS,
  WEB_JSON_PROJECTIONS_SEASON_PLAYERS,
  WEB_JSON_PROJECTIONS_MODELS_METADATA,
  WEB_JSON_PROJECTIONS_DIAGNOSTICS,
  WEB_JSON_PROJECTIONS_POSTSEASON_OPS,
  WEB_JSON_PLAYOFF_SERIES_MATCHUPS,
  WEB_JSON_PLAYER_DNA_PROFILES,
  WEB_JSON_CLUTCH_LEVERAGE_METRICS,
  WEB_JSON_CBT_PAYROLL_SHEET,
  WEB_JSON_MATCHUPS_INDEX,
  WEB_JSON_PLAYER_LEADERS,
  WEB_JSON_LANDING_DIGEST,
  WEB_JSON_VARIANT_COMPARISON,
  WEB_JSON_FORECAST_LEDGER,
  WEB_JSON_TEAMS_INDEX,
  WEB_JSON_COACHING_STAFFS
)

# ---------------------------------------------------------------------------
# 7a. Coaching staffs page (front-office#291, PA-5; build_coaching_dataset.R)
# ---------------------------------------------------------------------------
# Every figure comes from the MLB Stats API (statsapi.mlb.com/api/v1):
#   /teams/{id}/coaches[?season=Y | ?date=D]  staff listings (manager, coaches)
#   /schedule?sportId=1&season=Y&gameType=R   regular-season results per game
#   /game/{gamePk}/boxscore                   per-game pinch hitters, pitchers used,
#                                             intentional walks, sacrifice bunts, steals
MLB_COACHING_STATS_API <- "https://statsapi.mlb.com/api/v1"
# First season of the manager-record history. Records start here, so a manager whose
# first credited season is this one may have managed earlier (flagged in the payload).
MLB_COACHING_HISTORY_START <- 1990L
# Stats API job ids that run the team on the field: Manager and Interim Manager.
MLB_COACHING_MANAGER_JOB_IDS <- c("MNGR", "NTRM")
# When a season listing names more than one manager, or a date check disagrees with the
# listing, the dated listing is read on every Nth game date of that team-season and then
# on each date between two reads that differ, so each game is credited to the manager
# listed on its date.
MLB_COACHING_PROBE_STEP <- 7L
# A per-game tendency is shown only for a manager with at least this many games in the
# season (about one month of games); fewer shows "insufficient sample" with n.
MLB_COACHING_MIN_GAMES <- 20L

# ---------------------------------------------------------------------------
# 7b. League leaders panel minimums (MLB-Analytics#163, owner decisions)
# ---------------------------------------------------------------------------
# Full-season (162-game) qualifying bars set by the owner after reviewing the
# reliability study's curves (tools/leader_reliability_study.R, commit below).
# build_player_leaders.R scales each bar by the player's current team's games
# played:
#   required = minimum * team_games_played / LEADERS_FULL_SEASON_GAMES
# Changing a bar here updates the next pipeline build and the web contract test.
LEADERS_STUDY_SOURCE_COMMIT <- "fed327b554883807469ee381225145815f1fa1a3"
LEADERS_FULL_SEASON_GAMES   <- 162L

# Batting (plate appearances)
LEADERS_MIN_PA_AVG        <- 502L
LEADERS_MIN_PA_OBP        <- 502L
LEADERS_MIN_PA_SLG        <- 502L
LEADERS_MIN_PA_OPS        <- 502L
LEADERS_MIN_PA_WOBA       <- 502L
LEADERS_MIN_PA_HR         <- 502L
LEADERS_MIN_PA_K_PCT      <- 200L
LEADERS_MIN_PA_SB         <- 200L
LEADERS_MIN_PA_BB_PCT     <- 250L
LEADERS_MIN_PA_BARREL_PCT <- 250L

# Pitching (batters faced / appearances / relief appearances)
LEADERS_MIN_BF_ERA           <- 675L
LEADERS_MIN_BF_FIP           <- 675L
LEADERS_MIN_BF_WHIP          <- 675L
LEADERS_MIN_BF_K_PCT         <- 250L
LEADERS_MIN_BF_BB_PCT        <- 675L
LEADERS_MIN_APP_IP           <- 10L
LEADERS_MIN_RELIEF_APP_SAVES <- 15L

# ---------------------------------------------------------------------------
# 8. Off-season published web artifacts and burst windows
# ---------------------------------------------------------------------------
# Published data files monitored under tools/publish_web.R --mode=offseason
# cbt_payroll_sheet.json and projections_season_teams.json are deliberately NOT
# listed: the off-season run does not regenerate them, so Gate A would always
# mark them stale. Their committed copies stay in git and keep being served.
# teams_index.json (front-office#316) is listed for the same reason: the off-season
# run rebuilds it (Step 2c) and it is never frozen. coaching_staffs.json
# (front-office#291) likewise: the off-season run rebuilds it (Step 2d).
# forecast_ledger.json IS listed: it is never frozen, and the off-season run
# refreshes it (results fill-in, restamp) so it never goes stale.
WEB_DATA_FILES_OFFSEASON <- c(
  WEB_JSON_OFFSEASON_MONITOR,
  WEB_JSON_FORECAST_LEDGER,
  WEB_JSON_TEAMS_INDEX,
  WEB_JSON_COACHING_STAFFS
)

# ---------------------------------------------------------------------------
# 8b. Data-file lifecycle (MLB-Analytics#147, shared four-sport design)
# ---------------------------------------------------------------------------
# Every top-level web/public/data/*.json is in exactly one lifecycle, recorded
# on its data_manifest.json entry by tools/write_data_manifest.R:
#
#   live          rebuilt by the runs that publish now. Off-season that is
#                 WEB_DATA_FILES_OFFSEASON; a season file that has NOT been
#                 frozen is also live, so the off-season gate keeps checking
#                 it in full (and blocks) until someone freezes it. Nothing is
#                 skipped by default.
#   season_final  a finished season's file, frozen by tools/freeze_season.R
#                 after it was verified to reach the season's last game.
#                 Carries season, final_through_date, frozen_sha256 and
#                 frozen_at. Off-season, publish_web.R checks it by content
#                 hash only; any byte change fails the gate.
#   archived      a static snapshot no stage rebuilds, or an old season's file
#                 moved here by `tools/freeze_season.R --thaw`.
#
# The freeze/thaw state lives in WEB_DATA_LIFECYCLE_REGISTRY (tracked), written
# only by tools/freeze_season.R. A registry entry overrides the defaults below.
# A file that is in none of these lists and not in the registry has NO
# lifecycle, and publish_web.R's assertion M fails on it in both modes: a new
# payload has to be classified here first.
WEB_DATA_LIFECYCLES         <- c("live", "season_final", "archived")
WEB_DATA_LIFECYCLE_REGISTRY <- file.path(MLB_ROOT_DIR, "data", "season_lifecycle.json")

# The season-scoped payloads: everything the in-season pipeline (and live
# postseason results refresh) rebuilds. WEB_DATA_FILES plus the four in-season
# outputs it does not list (Stage 14b spatial_index.json, Stage 14 Statcast
# statcast_spatial_analytics.json, refresh/export world_series.json, and
# Stage 19 visual_media_index.json). These are what freeze_season.R freezes.
#
# Cross-season files must never be frozen: the forecast ledger
# (MLB-Analytics#217) is the same published path every season and the next
# season's run replaces its rows, so a season_final hash pin would block the next
# season's genuine forecasts. They are excluded here, and stay live through
# WEB_DATA_FILES_OFFSEASON.
WEB_DATA_CROSS_SEASON_FILES <- basename(c(WEB_JSON_FORECAST_LEDGER, WEB_JSON_TEAMS_INDEX,
                                         WEB_JSON_COACHING_STAFFS))
WEB_DATA_SEASON_FILES <- setdiff(c(
  basename(WEB_DATA_FILES),
  basename(c(
    WEB_JSON_SPATIAL_INDEX,
    WEB_JSON_STATCAST_SPATIAL_ANALYTICS,
    WEB_JSON_WORLD_SERIES,
    WEB_JSON_ROTATION_BULLPEN,
    WEB_JSON_PROJECTIONS_SEASON_PLAYERS_SS,
    WEB_JSON_PROJECTIONS_SEASON_TEAMS_SS
  )),
  "visual_media_index.json"
), WEB_DATA_CROSS_SEASON_FILES)

# Season files whose content covers the REGULAR season only. Their latest game
# date is the last regular-season game, not the last postseason game, so
# freeze_season.R checks them against (and records) the season's last completed
# regular-season game instead. player_leaders.json is built from regular-season
# game logs only (gameType R, build_player_leaders.R), so postseason games never
# appear in it. Every entry must also be in WEB_DATA_SEASON_FILES.
WEB_DATA_REGULAR_SEASON_FILES <- basename(c(WEB_JSON_PLAYER_LEADERS, WEB_JSON_ROTATION_BULLPEN))
stopifnot(all(WEB_DATA_REGULAR_SEASON_FILES %in% WEB_DATA_SEASON_FILES))

# Static snapshots that no pipeline stage rebuilds (empty today; old-season
# unique filenames also move here in WEB_DATA_LIFECYCLE_REGISTRY on `--thaw`).
WEB_DATA_ARCHIVED_FILES <- character(0)

mlb_read_lifecycle_registry <- function(path = WEB_DATA_LIFECYCLE_REGISTRY) {
  empty <- list(schema_version = 1L, sport = "mlb", files = list())
  if (is.null(path) || !file.exists(path)) return(empty)
  r <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE),
                error = function(e) stop("lifecycle registry unreadable: ", path, ": ", conditionMessage(e)))
  if (is.null(r$files)) r$files <- list()
  r
}

# Lifecycle per file name: a named list, file -> list(lifecycle, [season,
# final_through_date, frozen_sha256, frozen_at]) or NULL when nothing assigns one.
mlb_data_lifecycle <- function(files,
                               registry = mlb_read_lifecycle_registry(),
                               offseason_live = basename(WEB_DATA_FILES_OFFSEASON),
                               season_files = WEB_DATA_SEASON_FILES,
                               archived_files = WEB_DATA_ARCHIVED_FILES) {
  files <- basename(files)
  out <- lapply(files, function(f) {
    reg <- registry$files[[f]]
    if (!is.null(reg) && !is.null(reg$lifecycle)) return(reg)
    if (f %in% offseason_live) return(list(lifecycle = "live"))
    if (f %in% archived_files) return(list(lifecycle = "archived"))
    if (f %in% season_files) return(list(lifecycle = "live"))
    NULL
  })
  names(out) <- files
  out
}

# Content hash used for frozen_sha256: sha256 of the file's bytes with CRLF
# normalised to LF, so a checkout with a different core.autocrlf does not read
# as a changed file.
mlb_lifecycle_sha256 <- function(path) {
  if (!file.exists(path)) return(NA_character_)
  sz <- file.info(path)$size
  b <- if (is.na(sz) || sz <= 0) raw(0) else readBin(path, "raw", n = sz)
  cr <- which(b == as.raw(13L))
  if (length(cr)) {
    crlf <- cr[cr < length(b) & b[pmin(cr + 1L, length(b))] == as.raw(10L)]
    if (length(crlf)) b <- b[-crlf]
  }
  unname(as.character(tools::sha256sum(bytes = b)))
}

# ---------------------------------------------------------------------------
# 8c. Forecast ledger (MLB-Analytics#217, contract: front-office#297 / #298)
# ---------------------------------------------------------------------------
# tools/build_forecast_ledger.R writes WEB_JSON_FORECAST_LEDGER. Full rules and
# the regeneration recipe: docs/contracts/forecast_ledger.md.
LEDGER_SCHEMA_VERSION <- 1L

# One season per published file (front-office#298 rule 5). When the published
# matchups move to a new season, the old season's rows are copied here first
# (forecast_ledger_<season>.json; committed, not published, never overwritten).
LEDGER_ARCHIVE_DIR <- file.path(MLB_ROOT_DIR, "data", "forecast_ledger_archive")

# Probabilities in the ledger are strictly inside (0, 1) (log loss is undefined
# at the ends; front-office#298 change 4). Clamp to this range.
LEDGER_PROB_CLAMP <- c(0.001, 0.999)

# A `genuine` row is logged for a game only when the published forecast was
# written before first pitch AND the game starts within this many hours of that
# forecast. Without a horizon, the first run of a season would log every game of
# the season from opening-day ratings, and "keep the first forecast" would then
# pin all of them to that stale forecast. 36 h covers a daily run plus a missed one.
LEDGER_GENUINE_HORIZON_HOURS <- 36

# baseline_home_record counts a game's result only once its first pitch is at
# least this many hours before the cutoff (the forecast time, or first pitch for
# backtest rows). Results carry no end time; 4 h covers extra innings, so the
# baseline never sees a game that might still be in progress.
LEDGER_RESULT_BUFFER_HOURS <- 4

# Shrinkage for baseline_home_record: each team's record gets this many extra
# wins AND this many extra losses (owner proposal, front-office#297).
LEDGER_RECORD_SHRINK_GAMES <- 5L

# League home win rate per regular season, the "home advantage from the previous
# season" that baseline_home_record shifts by (logit of the rate). Pinned here so
# a backfill is reproducible offline. Source: MLB Stats API
# /api/v1/schedule?sportId=1&season=<S>&gameType=R, games Final or Completed Early
# with a winner, one row per gamePk; fetched 2026-12-08. 2024 matches the 52.14%
# behind MLB_ELO_HOME_FIELD_ADVANTAGE. Add the finished season here before the
# next season's first genuine row; tools/build_forecast_ledger.R
# --derive-home-rate <S> recomputes a season from its cached schedule.
MLB_LEAGUE_HOME_WIN_RATE <- list(
  "2024" = list(home_wins = 1267L, games = 2429L),
  "2025" = list(home_wins = 1319L, games = 2430L),
  "2026" = list(home_wins = 1284L, games = 2429L)
)

# Off-season burst windows for cadence escalation (blueprint §4)
MLB_OFFSEASON_BURST_WINDOWS <- list(
  # Nov 2: option deadline, QO deadline, and open market opening at 5pm ET.
  # Nov 17: QO accept/reject. Both are confirmed dates.
  option_qo_deadline = c(start = "2026-11-01", end = "2026-11-03"),
  qo_decisions       = c(start = "2026-11-16", end = "2026-11-18"),

  # PRIMARY: the pre-lockout surge. In 2021 more than $1.9B in contracts
  # were signed in this window, $1.4B of it on the final day.
  pre_lockout        = c(start = "2026-11-24", end = "2026-12-01"),

  # CONDITIONAL on no lockout. Guard each at runtime against
  # leagueOperatingStatus == 'NORMAL' before escalating cadence.
  winter_meetings    = c(start = "2026-12-07", end = "2026-12-09"),
  non_tender         = c(start = "2026-11-20", end = "2026-11-23"),
  arb_exchange       = c(start = "2027-01-08", end = "2027-01-12")
)

# ---------------------------------------------------------------------------
# 9. Projections Season Players Snapshot Reader & Validator (Issue #136)
# ---------------------------------------------------------------------------
# Reads `web/public/data/projections_season_players.json`, extracts its
# explicit `season` and `generated_at` (top-level or under `metadata`),
# validates that `season` matches `expected_season`, and returns a structured
# result list:
#   list(ok = TRUE/FALSE, players = <data.frame or NULL>,
#        season = <integer or NA_integer_>,
#        generated_at = <character or NA_character_>,
#        as_of_date = <character YYYY-MM-DD or NA_character_>,
#        reason = <character or NULL>)
#
# On missing file, parse error, missing metadata, or season mismatch, logs a
# `>>> [FAIL]` message and returns `ok = FALSE` so callers return cleanly
# (exit 0) without consuming a stale snapshot.
read_projections_season_players <- function(
  players_file,
  expected_season = MLB_CURRENT_SEASON,
  caller = "PROJECTIONS READER"
) {
  fail_res <- function(reason, season = NA_integer_, generated_at = NA_character_, as_of_date = NA_character_) {
    msg <- sprintf(">>> [FAIL] [%s] %s", caller, reason)
    message(msg)
    if (exists("log_warn", mode = "function")) {
      tryCatch(log_warn(msg, script = caller), error = function(e) NULL)
    }
    list(
      ok = FALSE,
      players = NULL,
      season = season,
      generated_at = generated_at,
      as_of_date = as_of_date,
      reason = reason
    )
  }

  if (!.mlb_has_jsonlite) {
    return(fail_res("jsonlite package is required to read projections_season_players.json."))
  }
  if (is.null(players_file) || !nzchar(players_file) || !file.exists(players_file)) {
    return(fail_res(sprintf("Missing projections file: %s", as.character(players_file))))
  }

  parsed <- tryCatch(
    jsonlite::fromJSON(players_file, simplifyDataFrame = TRUE),
    error = function(e) e
  )
  if (inherits(parsed, "error")) {
    return(fail_res(sprintf("Failed to parse %s: %s", basename(players_file), conditionMessage(parsed))))
  }

  snap_season <- NA_integer_
  snap_generated_at <- NA_character_
  snap_as_of_date <- NA_character_
  players_df <- NULL

  if (is.data.frame(parsed)) {
    return(fail_res(sprintf(
      "%s is missing explicit season/generated_at metadata (legacy bare array); refusing unstamped snapshot.",
      basename(players_file)
    )))
  } else if (is.list(parsed)) {
    meta <- if (!is.null(parsed$metadata) && is.list(parsed$metadata)) parsed$metadata else parsed
    raw_season <- if (!is.null(meta$season)) meta$season else parsed$season
    raw_gen <- if (!is.null(meta$generated_at)) meta$generated_at else parsed$generated_at
    raw_as_of <- if (!is.null(meta$as_of_date)) meta$as_of_date else parsed$as_of_date

    if (!is.null(raw_season) && length(raw_season) > 0L && !is.na(raw_season)) {
      snap_season <- suppressWarnings(as.integer(raw_season[[1L]]))
    }
    if (!is.null(raw_gen) && length(raw_gen) > 0L && !is.na(raw_gen) && nzchar(as.character(raw_gen[[1L]]))) {
      snap_generated_at <- as.character(raw_gen[[1L]])
    }
    if (!is.null(raw_as_of) && length(raw_as_of) > 0L && !is.na(raw_as_of) && nzchar(as.character(raw_as_of[[1L]]))) {
      snap_as_of_date <- as.character(raw_as_of[[1L]])
    } else if (!is.na(snap_generated_at) && grepl("^\\d{4}-\\d{2}-\\d{2}", snap_generated_at)) {
      snap_as_of_date <- substr(snap_generated_at, 1L, 10L)
    }

    if (!is.null(parsed$players)) {
      if (is.data.frame(parsed$players)) {
        players_df <- parsed$players
      } else if (is.list(parsed$players) && length(parsed$players) == 0L) {
        players_df <- data.frame(
          player_id = character(0),
          mlbam_id = character(0),
          player_name = character(0),
          player_type = character(0),
          team = character(0),
          position = character(0),
          stringsAsFactors = FALSE
        )
      }
    }
  } else {
    return(fail_res(sprintf("Unexpected JSON root type in %s.", basename(players_file))))
  }

  if (is.na(snap_season)) {
    return(fail_res(
      sprintf("%s is missing explicit season metadata; refusing unstamped snapshot.", basename(players_file)),
      generated_at = snap_generated_at,
      as_of_date = snap_as_of_date
    ))
  }

  exp_season <- suppressWarnings(as.integer(expected_season))
  if (!is.na(exp_season) && !identical(snap_season, exp_season)) {
    return(fail_res(
      sprintf("%s season mismatch: snapshot is %d, expected %d. Refusing stale snapshot.",
              basename(players_file), snap_season, exp_season),
      season = snap_season,
      generated_at = snap_generated_at,
      as_of_date = snap_as_of_date
    ))
  }

  if (is.na(snap_generated_at) || !nzchar(snap_generated_at)) {
    return(fail_res(
      sprintf("%s is missing generated_at timestamp metadata; refusing unstamped snapshot.", basename(players_file)),
      season = snap_season,
      as_of_date = snap_as_of_date
    ))
  }

  if (is.null(players_df) || !is.data.frame(players_df)) {
    return(fail_res(
      sprintf("%s has no valid players table.", basename(players_file)),
      season = snap_season,
      generated_at = snap_generated_at,
      as_of_date = snap_as_of_date
    ))
  }

  list(
    ok = TRUE,
    players = players_df,
    season = snap_season,
    generated_at = snap_generated_at,
    as_of_date = snap_as_of_date,
    reason = NULL
  )
}

# ---------------------------------------------------------------------------
# End of config.R
# ---------------------------------------------------------------------------
