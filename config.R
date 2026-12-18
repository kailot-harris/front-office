# ==============================================================================
# WNBA Analytics Pipeline - Global Configuration
# Path: <project root>/config.R (PROJECT_DIR is derived portably via here::here(), not hardcoded)
#
# Ported from the NBA Analytics repo's config.R (see REPO_MAP.md / WNBA_REPLICATION_PLAN.md
# in this folder for full context). This is Phase 0 (T0) of the WNBA replication project —
# every other script in this repo sources this file.
#
# All season-range constants below were validated empirically against live `wehoop` data
# on 2026-09-12 (see PHASE0_VALIDATION_NOTES.md for the full methodology, row counts, and
# caveats). Do NOT blindly widen/narrow these ranges without re-running that validation.
# ==============================================================================

# Working and Cache Directories
# Derived portably via here::here() (infers the project root from the nearest .git directory/
# file or other rprojroot marker) instead of a hardcoded absolute path, so this repo runs on
# any machine without manual editing (GitHub issue #2).
if (!requireNamespace("here", quietly = TRUE)) {
  stop("Package 'here' is required to derive PROJECT_DIR portably. Install it with install.packages('here').")
}
PROJECT_DIR <- here::here()
# Atomic file writes (WNBA_analytics#385, ported from NBA_analytics#514):
#   write_atomic(), write_rds_atomic(), write_json_atomic(), write_lines_atomic(),
#   write_csv_atomic() and write_rds_csv_pair_atomic(). `local = TRUE` puts them
#   wherever config.R itself is being loaded (the global env in the pipeline, a
#   private env under sys.source()). Files that can run without config.R source
#   it themselves.
if (file.exists(file.path(PROJECT_DIR, "R", "atomic_write.R"))) {
  source(file.path(PROJECT_DIR, "R", "atomic_write.R"), local = TRUE)
}
CACHE_DIR   <- file.path(PROJECT_DIR, "cache")
if (!dir.exists(CACHE_DIR)) dir.create(CACHE_DIR, recursive = TRUE)

# ------------------------------------------------------------------------------------------
# WNBA-specific structural constants (no NBA equivalent, or different from NBA's values)
# ------------------------------------------------------------------------------------------
WNBA_ROSTER_MAX   <- 12   # WNBA active roster cap (vs NBA's 15-man active roster)
WNBA_GAME_MINUTES <- 40   # 4x10-minute quarters (vs NBA's 4x12 = 48)

# Current official WNBA regular-season game count per team. This has changed across recent
# seasons (34 -> 36 -> 40 -> 44) as the league has expanded its schedule. Verified via web
# search on 2026-09-12: the 2026 season (WNBA's 30th) is 44 games/team (22 home, 22 away).
# Re-verify at the start of each new season before trusting downstream schedule math
# (roster_bottom_up_engine.R's games_per_opponent, zero-sum standings invariant, etc.).
WNBA_SEASON_GAMES <- 44

# Centralized WNBA franchise list (per WNBA_REPLICATION_PLAN.md §(e) risk #5: the NBA repo
# scatters its 30-team list across multiple files via ad hoc `case_when` blocks; that is a
# known risk-mitigation item this repo must NOT repeat, especially given the WNBA's active
# expansion). This is the single source of truth for team abbreviations/names — every other
# script (sync_rosters.R, ARENA_DB, synthetic roster generators, etc.)
# must reference WNBA_TEAMS rather than hardcoding its own copy.
#
# Verified via (a) web search on 2026-09-12 (15 teams for the 2026 season, including the
# Toronto Tempo and Portland Fire expansion franchises that joined in 2026), and (b)
# cross-checked empirically against wehoop::load_wnba_team_box(seasons = 2026)'s actual
# distinct team_abbreviation values (after excluding non-franchise All-Star/exhibition rows
# — see PHASE0_VALIDATION_NOTES.md). Both sources agree on this 15-team list as of 2026-09-12.
#
# NOTE FOR FUTURE AGENTS: the WNBA has publicly announced further expansion (Cleveland 2028,
# Detroit 2029, Philadelphia 2030) - re-verify this vector at the start of each new season.
WNBA_TEAMS <- c(
  ATL = "Atlanta Dream",
  CHI = "Chicago Sky",
  CON = "Connecticut Sun",
  DAL = "Dallas Wings",
  GS  = "Golden State Valkyries",
  IND = "Indiana Fever",
  LV  = "Las Vegas Aces",
  LA  = "Los Angeles Sparks",
  MIN = "Minnesota Lynx",
  NY  = "New York Liberty",
  PHX = "Phoenix Mercury",
  POR = "Portland Fire",
  SEA = "Seattle Storm",
  TOR = "Toronto Tempo",
  WSH = "Washington Mystics"
)
WNBA_TEAM_COUNT <- length(WNBA_TEAMS)  # 15 as of the 2026 season

# 2026 WNBA CBA cap-structure constants (in millions of USD unless noted). Moved here from a
# local block in build_cba_cap_dataset.R:34-39 on 2026-11-02 (issue #137) per this file's own
# rule that every structural constant has a single definition site — build_cba_cap_dataset.R
# now sources these rather than redefining them.
#
# PROVENANCE: WNBA CBA cap-structure constants reconciled against the ratified 2026 WNBA CBA
# (Issue #140). Verified from primary CBA term sheets and reporting (Sportico, Swish Appeal,
# Rotowire, Her Hoop Stats, accessed Nov 2026). Figures expressed in millions ($M):
# - Team Hard Salary Cap: $7.000M (raised from prior-CBA $1.5M scale)
# - Minimum Team Payroll Floor: $5.859M (83.7% of cap floor)
# - Supermax Salary Ceiling: $1.400M (20% of cap; MVP/All-WNBA qualifying criteria)
# - Regular Veteran Max: $1.190M (17.0% of cap; All-WNBA 1st/2nd team criteria)
# - 10+ Year Veteran Minimum: $0.300M ($300,000 floor for 10+ year veterans)
# - Rookie Minimum Scale: $0.270M ($270,000 floor for 0-2 year service tier)
WNBA_HARD_CAP   <- 7.000       # $7,000,000 Hard Cap
WNBA_CAP_FLOOR  <- 5.859       # $5,859,000 Minimum Floor (83.7%)
WNBA_SUPERMAX   <- 1.400       # $1,400,000 Supermax
WNBA_VET_MAX    <- 1.190       # $1,190,000 Regular Veteran Max
WNBA_MIN_VET    <- 0.300       # $300,000 10+ Year Vet Minimum
WNBA_MIN_ROOKIE <- 0.270       # $270,000 0-2 Year Minimum

# Rotation depth (top-N players per team used for team-rating/props aggregation).
# Originally defined only inside roster_bottom_up_engine.R (T2); centralized here
# during T4 (wnba_betting_market_agent) because player_props_engine.R also needs
# the exact same number for consistency (per task_assignments.md's T4 brief:
# "match whatever T2 chose for its rotation depth ... use the same number for
# consistency"). Value (8) and rationale unchanged from T2's original choice -
# see task_assignments.md's T2 Handoff Notes: chosen over 7 for one extra buffer
# rotation player against injury/foul trouble, shallower than NBA's top-9 given
# WNBA's 12-player active roster cap (vs NBA's 15). NOT yet validated against
# real WNBA per-player minutes distributions - a good next step for whoever
# revisits this constant.
WNBA_ROTATION_SIZE <- 8

# ------------------------------------------------------------------------------------------
# GIF_RERENDER_DAYS (front-office weekly GIF re-render, 2026-11-21 design): render_weekly_gifs.R
# re-runs tools/gif_*.R in season once the last successful render (cache/gif_render_status.json)
# is this many days old. 6, not 7, so a weekly re-render lands before the landing slideshow's
# 7-day window drops the previous set. Override for manual runs with FO_FORCE_GIF_RENDER=1.
GIF_RERENDER_DAYS <- 6

# Data Horizons
# ------------------------------------------------------------------------------------------
# These were validated empirically (not assumed) against wehoop::load_wnba_team_box()/
# load_wnba_player_box() for seasons 2019-2026 on 2026-09-12. Full methodology, row counts,
# and per-season caveats (All-Star/exhibition noise rows, the 2020 bubble season's short
# 22-game schedule, evolving ESPN schema column counts) are in PHASE0_VALIDATION_NOTES.md.
#
# IMPORTANT CAVEAT carried forward from that validation: raw wehoop team/player box data for
# every season includes extra non-franchise "team" rows for All-Star-game draft squads and
# Team USA exhibitions (e.g. STE/WIL/USA/WNBASTARS/CLA/COL/COOP/SPO depending on season).
# Any script that loads box data MUST filter to `team_abbreviation %in% names(WNBA_TEAMS)`
# (or the historical equivalent for that season) before aggregating - this was NOT needed for
# hoopR/NBA and is a real behavioral difference, not a copy-paste artifact.
HISTORICAL_SEASONS <- 2019:2025
TEST_SEASON        <- 2026
CURRENT_SEASON      <- 2026  # 2026 season data was live/partial at validation time (max
                              # game_date observed: 2026-08-30, season_type == regular season
                              # only - playoffs not yet reflected in the feed as of validation)
ALL_SEASONS        <- 2019:2026
SIMULATION_SEASON  <- 2027

# ------------------------------------------------------------------------------------------
# Rolling Window & Modeling Hyperparameters
# ------------------------------------------------------------------------------------------
# NBA used ROLLING_WINDOW_SIZE <- 18 out of an 82-game season (~22%). The original proportional
# placeholder here was 9 (18 * 44/82 ~= 9.66 -> 9). Per WNBA_REPLICATION_PLAN.md §(b)/(d), this
# WAS actually re-tested on real WNBA data (not just assumed) in WNBA_Analysis_Project.Rmd. An
# initial narrow sweep {5,7,9,11,13} looked monotonically improving and produced ROLLING_WINDOW_SIZE
# <- 13, but that was an artifact of only sampling odd points on a noisier curve - re-run with the
# full 3-25 sweep (matching the NBA baseline's own tested range) on 2026-09-12 against the same
# real box_scores_cache.rds/293 held-out CURRENT_SEASON games. Full result in
# WNBA_Analysis_Project.Rmd and `data/window_sweep_3_25_results.csv` — that CSV is the
# AUTHORITATIVE artifact for this sweep (FINDING L-2: this comment previously cited only
# `cache/window_sweep_3_25_results.rds`, wrong directory *and* wrong extension). A
# `cache/window_sweep_3_25_results.rds` does also exist; verified 2026-09-16 that the two hold
# identical numbers for all 23 window sizes, differing only in column naming (`ROC-AUC` in the
# .rds vs `ROC.AUC` after CSV round-tripping). Prefer the CSV; the .rds is a redundant copy.
# The curve is genuinely
# non-monotonic (e.g. window=5 dips below window=3/4). Peak: window=12 -> Accuracy 0.645 / ROC-AUC
# 0.678 / Brier 0.225, narrowly ahead of window=13 (0.663 AUC) and window=15 (0.675 AUC), with no
# further improvement out to window=25 (oscillates 0.65-0.67 AUC).
# Updated to 12 based on this real, wider result. CAVEAT: windows 12/13/15 differ by only
# 0.003-0.015 ROC-AUC on a 293-game test set - plausibly within sampling noise from a single
# train/test split (set.seed(42), not cross-validated). Treat 12 as "best point in this specific
# sweep," not a statistically confirmed global optimum; a leave-one-season-out CV re-selection
# (as already used for the final model benchmark in ML_BENCHMARK_REPORT.md) would be the more
# rigorous next step before relying on this number for anything high-stakes.
ROLLING_WINDOW_SIZE <- 12

# Carried over from NBA as reasonable starting defaults - these are largely sport-agnostic
# per WNBA_REPLICATION_PLAN.md. Re-tune later if WNBA-specific behavior (e.g. much shorter
# season, longer offseason) suggests they should differ.
OFFSEASON_METHOD <- "reset"  # "reset", "mean_regress", or "decay"
# RE-BENCHMARKED for WNBA (T2 / WNBA_Analysis_Project.Rmd), not just carried over on
# assumption. Contrary to the plan's speculation that a shorter WNBA season might favor a
# continuity-weighted method, "reset" actually won on real 2026-season out-of-sample data
# (window_size=13, RF classifier): reset AUC 0.660/Brier 0.227, mean_regress AUC 0.632/Brier
# 0.235, decay AUC 0.657/Brier 0.230. mean_regress edged out reset on raw accuracy (0.612 vs
# 0.604) but lost on both AUC and Brier, which weight probability quality more directly - kept
# "reset" as the default. Single train/test split, not cross-validated; re-run if the box score
# cache grows substantially or behavior seems off.
#
# STALENESS FLAG (FINDING L-2, 2026-09-16) — RESOLVED 2026-09-24: the benchmark above was originally
# run at window_size = 13, before ROLLING_WINDOW_SIZE was lowered to 12 by the wider 3-25 sweep.
# `WNBA_Analysis_Project.Rmd`'s offseason-transition section has since re-run the three-method
# comparison at the live ROLLING_WINDOW_SIZE (=12 at the time of that re-run): reset AUC 0.672/Brier
# 0.226, mean_regress AUC 0.658/Brier 0.232, decay AUC 0.656/Brier 0.233 — "reset" won again on both
# AUC and Brier, same ranking as the window_size=13 run. Still a single train/test split, not
# cross-validated. If ROLLING_WINDOW_SIZE changes again, re-run that Rmd section (read the constant,
# do not hardcode a window size) rather than assuming this ranking still holds.
REST_DAYS_CAP  <- 7
N_SIMULATIONS  <- 10000

# ------------------------------------------------------------------------------------------
# Margin -> Win-Probability Sigma (roster_bottom_up_engine.R / playoff-style pnorm() calls)
# ------------------------------------------------------------------------------------------
# The NBA repo hardcodes 11.8 (roster_bottom_up_engine.R) / 11.2 (market_odds_engine.R) — two
# slightly different, never-reconciled sigma constants fit to NBA score-margin variance (see
# REPO_MAP.md §9). WNBA_REPLICATION_PLAN.md §(b) Tier 3 explicitly warns not to reuse either
# blindly: WNBA games are 40 min (not 48) with different pace, so margin variance differs.
#
# UNLIKE the plan's worst-case assumption ("you likely do not have real WNBA game margins
# loaded yet"), T1's `box_scores_cache.rds` (3,906 real team-game rows, 2019-2026) was already
# available at Phase 2 time, so this was actually empirically derived rather than left as a
# bare TODO:
#   home_rows   <- box_scores_cache |> filter(team_home_away == "home")
#   margin      <- home_rows$team_score - home_rows$opponent_team_score
#   sd(margin)  == 14.01  (n = 1,953 real home team-games, 2019-2026; per-season sd ranged
#                          12.7-15.0, no season is a wild outlier - see per-season table in
#                          task_assignments.md T2 Handoff Notes)
# Rounded to 14.0. This IS a real empirically-derived WNBA constant, not an NBA number dressed
# up as validated - re-run the same sd() computation once more current-season games accumulate
# in the cache to keep it current (WNBA margins run wider than NBA's ~11.8-11.2 because there
# are fewer possessions per game to regress extreme quarters back toward the mean).
WNBA_MARGIN_SIGMA <- 14.0

# ------------------------------------------------------------------------------------------
# Offensive/Defensive BPM split (GitHub issue #64)
# ------------------------------------------------------------------------------------------
# roster_bottom_up_engine.R::get_player_bpm_ratings() derives per-player Off_Rating/Def_Rating
# components downstream of player_metrics.R's existing (unmodified) BPM box-score weights by
# splitting the single `rebounds` box-score term into its offensive/defensive rebound shares
# (`offensive_rebounds` / `defensive_rebounds`, both already present in CACHE_PLAYER_BOX's raw
# wehoop schema). This constant is ONLY the fallback used when a player's aggregated
# offensive_rebounds + defensive_rebounds totals zero (so the split would otherwise be 0/0) -
# it is not used for any player with real rebound totals, who get their own actual split.
# Empirically derived from CACHE_PLAYER_BOX (all seasons, 2026-10-05):
#   sum(offensive_rebounds) == 32541, sum(defensive_rebounds) == 101164,
#   sum(rebounds) == 133705 == oreb+dreb exactly (no team-rebound discrepancy in this feed).
#   share = 32541 / (32541 + 101164) = 0.2434, rounded to 0.24.
WNBA_OFF_REB_SHARE <- 0.24

# ------------------------------------------------------------------------------------------
# Home-Court Advantage (points added to the home side's projected margin)
# ------------------------------------------------------------------------------------------
# FINDING C-1 (docs/SECURITY_TECHNICAL_REVIEW.md): this value was previously restated as a bare
# literal at eight call sites. Seven of them said 2.40; market_odds_engine.R's LIVE code path had
# drifted to 11.6 (apparently the NBA original's ~11.2-family *sigma* constant pasted into the HCA
# slot) while its own comment three lines above still documented 2.40 — and
# tools/backtest_margin_hyperparams.R had since enshrined 11.6 as ground truth. At hca=11.6 with
# WNBA_MARGIN_SIGMA=14 the model implies a 79.6% home win rate for two identical teams (real WNBA
# is ~55-58%), which turned the bet recommender into an "always bet the home team at max Kelly
# stake" machine. This constant is now the SINGLE SOURCE — no script may restate the literal.
#
# PROVENANCE: 2.40 was NBA-inherited per T2's note. Re-derived on WNBA seasons for the in-game
# win probability (front-office#401, tools/derive_live_wp.R, 2026-12-10): mean of (final home
# margin - pre-game rolling rating difference) over 907 games of 2019 and 2021-2023 (2020, the
# Bradenton bubble, left out: no home court) = 2.38 points, SE 0.46. 2.40 sits well inside that,
# so it stays, and the in-game curves start exactly at the published pre-game probability.
# Re-run that script once a season (docs/live_wp_calibration.md).
WNBA_HCA <- 2.40

# ------------------------------------------------------------------------------------------
# In-game win probability: possession term (front-office#401, R/live_possession.R)
# ------------------------------------------------------------------------------------------
# The live formula (R/live_wp.R) adds half a possession's value to the team with the ball, less
# after a miss while the rebound is loose. Both inputs read from the ESPN play-by-play of the
# 2019-2023 training seasons with R/live_possession.R (tools/derive_live_wp.R, 1,079 games):
#   points per possession  = all points / possessions = 1.0107 (160.2 possessions a game, both teams)
#   offensive rebound rate = offensive / all rebounds after a missed shot = 0.2902 (86,524)
# Exported in web/public/data/live_params.json. Re-derive once a season with that script.
WNBA_LIVE_POINTS_PER_POSSESSION <- 1.011
WNBA_LIVE_OFFENSIVE_REBOUND_RATE <- 0.290

# Season Win Probability Added (front-office#402, R/wpa.R): on a play that names a defender
# (steal, block, defensive rebound, foul), the named defenders get this share of the defending
# team's change and the five on the floor share the rest. 0.5 is NBA's clutch hybrid split
# (NBA config.R CLUTCH_HYBRID_EVENT_WEIGHT), used for NBA's season WPA (front-office#343);
# a PROPOSED method choice awaiting the owner, published in wpa_methodology.json.
WNBA_WPA_EVENT_WEIGHT <- 0.5

# ------------------------------------------------------------------------------------------
# Cache Filepaths (mirrors NBA config.R's constants 1:1, repointed at this project's folder)
# ------------------------------------------------------------------------------------------
# NOTE (tidy-up pass, 2026-09-12): these five used to be bare PROJECT_DIR-root files.
# They now live in data/ (see docs/task_assignments_phase2.md's tidy-up section) — updated
# here so every reader/writer of these constants continues to resolve to a real file.
CACHE_TEAM_BOX     <- file.path(PROJECT_DIR, "data", "box_scores_cache.rds")
CACHE_PLAYER_BOX   <- file.path(CACHE_DIR, "player_box_scores_cache.rds")
CACHE_FEATURES     <- file.path(CACHE_DIR, "features_cache.rds")
CACHE_EMBEDDINGS   <- file.path(PROJECT_DIR, "data", "team_embeddings.csv")
CACHE_SIMILARITY   <- file.path(PROJECT_DIR, "data", "team_similarity_matrix.csv")
CACHE_INJURY_DATA  <- file.path(CACHE_DIR, "injury_data_cache.rds")
CACHE_PLAYER_PROPS <- file.path(CACHE_DIR, "latest_player_props.rds")
CACHE_PLAYER_ID_CROSSWALK <- file.path(CACHE_DIR, "player_id_crosswalk.rds")
CACHE_RAPM_RATINGS        <- file.path(CACHE_DIR, "rapm_ratings.rds")

# Promoted from pbp_engine.R's bare literals (2026-09-17): now a two-consumer path
# (pbp_engine.R writer + run_full_pipeline.R stage + app.R's "Clutch & Shot Profile"
# tab reader), which crosses this repo's own stated threshold for centralizing a
# cache literal here rather than leaving it repeated across files.
CACHE_PBP_RAW               <- file.path(CACHE_DIR, "wnba_espn_pbp_cache.rds")
CACHE_PLAYER_PBP_FEATURES   <- file.path(CACHE_DIR, "player_pbp_features.rds")

# Schedule cache (GitHub issue #93), added 2026-10-24.
#
# DERIVATION / WHY THIS PATH AND NOT A BARE LITERAL:
#   * Content: one row per TEAM per SCHEDULED GAME (long form, 2x the game count) for
#     CURRENT_SEASON, written by daily_ingest.R's daily_schedule_ingest() from
#     wehoop::load_wnba_schedule(seasons = CURRENT_SEASON). Unlike CACHE_TEAM_BOX it
#     includes games that have NOT been played yet (`status_type_completed == FALSE`),
#     which is the entire point: rest/back-to-back for an unplayed game cannot be
#     derived from box scores, only from a schedule.
#   * Lives in CACHE_DIR (runtime-generated, re-fetched daily, disposable) rather than
#     data/ (loose hand-curated artifacts), matching CACHE_PBP_RAW's placement rule.
#   * Filename deliberately differs from wehoop's own `wnba_schedule` object name so a
#     stale cache is never confused with a live fetch in a log line.
#   * Consumers (fatigue_travel_engine.R's real/unplayed-slate path) must read this
#     constant, never the literal "wnba_schedule_cache.rds".
CACHE_WNBA_SCHEDULE         <- file.path(CACHE_DIR, "wnba_schedule_cache.rds")
# Per-game Matchups dataset backing web/app/matchups (GitHub issue #74). Written by
# build_matchups_dataset.R, which joins CACHE_WNBA_SCHEDULE (spine) to CACHE_TEAM_BOX
# (final scores) and cache/prediction_accuracy_log.rds (model predictions and grades).
# One row per game for CURRENT_SEASON, not per team per game - unlike CACHE_WNBA_SCHEDULE,
# which is long format. The .rds is the debugging artifact; the page reads the JSON.
CACHE_MATCHUPS              <- file.path(CACHE_DIR, "matchups_cache.rds")
# Current-season playoff bracket with per-series model predictions (GitHub issue #92).
# Derivation of the filename: it is NOT the `playoff_bracket_results_<year>.rds` family
# written by tools/generate_historical_season_snapshots.R. Those hold resolved actuals ONLY,
# one file per completed historical season (2022-2025), and are consumed by
# export_web_json.R's `historicalBrackets` payload. This artifact is a different thing: a
# single CURRENT_SEASON file that carries the resolved series AND, per series, the prediction
# the model made (or can reconstruct) for it — so the name says "bracket" (the whole
# prediction-plus-result object) rather than "bracket_results" (actuals only), and pins the
# season explicitly because the prediction half's provenance is season-specific and does not
# generalize backwards (there is no archived prediction record for any season before 2026).
# Written by build_playoff_bracket_2026.R; read by export_web_json.R.
# Year is interpolated from CURRENT_SEASON rather than written as a literal 2026, so the
# constant tracks config.R's own season pointer instead of drifting from it.
CACHE_PLAYOFF_BRACKET_CURRENT <- file.path(
  CACHE_DIR, sprintf("playoff_bracket_%d.rds", CURRENT_SEASON)
)
# Finals-only per-game predictions for the current season (GitHub issue #94).
#
# DERIVATION / WHY A SEPARATE ARTIFACT FROM CACHE_PLAYOFF_BRACKET_CURRENT:
#   * Different grain. CACHE_PLAYOFF_BRACKET_CURRENT is one row per SERIES across every
#     round; this is one row per GAME (1..7) of a single series. Folding a 7-row game
#     table into that artifact's `prediction` list-column would make one payload carry
#     two grains, and would mean the Finals row shipped a per-game table while every
#     other round's row shipped an empty one.
#   * Different inputs. This artifact is the only consumer of CACHE_WNBA_SCHEDULE on the
#     prediction side (rest/back-to-back for games that have NOT been played cannot come
#     from box scores), and the only place the series-length DP's per-game breakdown --
#     attr(series_length_distribution(...), "per_game") -- is materialised.
#   * Different volatility. The series-series artifact's archived Semifinal values are
#     frozen by design; this one is a LIVE forecast that moves every time a Finals game
#     resolves, so it is rebuilt on its own cadence without touching the frozen record.
#   * Lives in CACHE_DIR (runtime-generated, derived, disposable) per CACHE_PBP_RAW's rule.
#   * Season is interpolated from CURRENT_SEASON rather than written as a literal, the same
#     way CACHE_PLAYOFF_BRACKET_CURRENT above does it, so the constant tracks config.R's
#     season pointer instead of drifting from it.
#   * Written by build_finals_game_predictions.R; read by export_web_json.R. Consumers must
#     read this constant, never the literal filename.
CACHE_FINALS_GAME_PREDICTIONS <- file.path(
  CACHE_DIR, sprintf("finals_game_predictions_%d.rds", CURRENT_SEASON)
)

# Walk-forward Finals SERIES-level forecast reconstruction.
# DERIVATION / WHY A THIRD FINALS ARTIFACT, distinct from the two above:
#   * Different unit. CACHE_PLAYOFF_BRACKET_CURRENT is one row per series across every
#     round; CACHE_FINALS_GAME_PREDICTIONS is one row per GAME of the Finals; this is one
#     row per INFORMATION SET -- the series-level forecast as it stood before G1, then
#     after each played game. The same series is re-forecast N+1 times, which neither of
#     the other two artifacts can express.
#   * Different epistemic status, and this is the load-bearing reason it is not folded
#     into the bracket artifact. Its rows are RECONSTRUCTIONS, computed after the fact
#     from a date-cutoff information set -- NOT archived contemporaneous forecasts. The
#     bracket's Finals row is deliberately prediction$available = FALSE because no Finals
#     forecast was ever logged (cache/series_length_predictions.rds has finals = NULL),
#     and that honest gap must survive. Consumers must label these as reconstructions,
#     the same way build_playoff_bracket_2026.R labels its Round 1 rows.
#   * Lives in CACHE_DIR (runtime-generated, derived, disposable) per CACHE_PBP_RAW's rule,
#     with the season interpolated from CURRENT_SEASON rather than written as a literal.
#   * Written by tools/finals_series_backtest.R; read by export_web_json.R. Consumers must
#     read this constant, never the literal filename.
CACHE_FINALS_SERIES_BACKTEST <- file.path(
  CACHE_DIR, sprintf("finals_series_backtest_%d.rds", CURRENT_SEASON)
)

# ------------------------------------------------------------------------------------------
# Generated web MEDIA artifacts (GitHub issue #96), added 2026-10-25.
# ------------------------------------------------------------------------------------------
# These are the only non-JSON artifacts this pipeline ships to the site. Every other web
# artifact is JSON written by export_web_json.R into web/public/data/; a raster animation
# cannot go through that path, so it gets its own directory and its own constants here.
#
# DERIVATION / WHY THESE ARE CONSTANTS AND NOT BARE LITERALS:
#   * WEB_MEDIA_DIR is a SOURCE-CONTROLLED, SERVED directory, not a cache. It is deliberately
#     NOT under CACHE_DIR: Next.js's `output: 'export'` only copies what is inside web/public/
#     at build time, so an artifact written to cache/ would never reach the deployed site.
#     That also means these files are committed, unlike everything under CACHE_DIR.
#   * Season is interpolated from CURRENT_SEASON rather than written as a literal, matching
#     CACHE_FINALS_SERIES_BACKTEST and CACHE_PBP_RAW's rule.
#   * The GIF and the PNG are a PAIR and must stay one: the PNG is the final frame of the
#     same render, served to readers whose browser reports `prefers-reduced-motion: reduce`
#     (a looping GIF has no pause control, so there must be a still to fall back to). A
#     writer that produces one without the other leaves the site showing a broken image to
#     exactly the readers who asked for less motion, so the generator writes both or neither.
#   * NOT created on source() the way CACHE_DIR is. config.R is sourced by every script in
#     the repo, including ones that never touch the web tree, and an empty web/public/media/
#     materializing as a side effect of loading constants would be a surprise. The generator
#     creates the directory itself before writing.
#
# Written by tools/build_net_rating_trajectory_gif.R; read by web/app/postseason/page.tsx
# (as a served URL under Next's basePath, not as a filesystem path). Consumers must read
# these constants, never the literal filenames.
WEB_MEDIA_DIR <- file.path(PROJECT_DIR, "web", "public", "media")

MEDIA_NET_RATING_TRAJECTORY_GIF <- file.path(
  WEB_MEDIA_DIR, sprintf("net_rating_trajectory_%d.gif", CURRENT_SEASON)
)
MEDIA_NET_RATING_TRAJECTORY_PNG <- file.path(
  WEB_MEDIA_DIR, sprintf("net_rating_trajectory_%d.png", CURRENT_SEASON)
)

# ------------------------------------------------------------------------------------------
# Published web data artifacts (web/public/data) -- GitHub issue, 2026-10-26
# ------------------------------------------------------------------------------------------
# WEB_DATA_FILES is the set of JSON artifacts that EVERY in-season pipeline run is expected
# to regenerate. It is the list tools/publish_web.R's assertion A walks.
#
# DERIVATION / WHY THESE EIGHTEEN AND NOT A HAND-TYPED GUESS:
#   * The first ten are export_web_json.R's own writes (export_web_json.R:1198-1245).
#   * The other eight are the `output =` fields that pipeline_stages.R already declares
#     for the build_*_dataset.R stages (pipeline_stages.R:545-653). Those declarations
#     were, until this block existed, the only place the names appeared -- as
#     file.path("web", "public", "data", "...") expressions built fresh at each stage.
#     They now name these constants instead, so a renamed artifact cannot be renamed in
#     one of the two places.
#   * Nothing is excluded. Unlike the NBA and MLB siblings, every JSON in
#     web/public/data here is written by a stage this pipeline runs: the shot-chart
#     builder IS a registered stage (it is not, in NBA), and offseason_transactions.json
#     IS a declared output (it is an input catalog, in NBA). The two repos look alike
#     and their contracts differ; this comment exists so the next port does not assume
#     otherwise.
#
# The three season-keyed filenames track their cache artifacts' own basenames, the same
# rule export_web_json.R:1204-1213 uses and for the same reason: the season appears once,
# in CURRENT_SEASON, and never as a literal year inside a filename.
WEB_PUBLIC_DIR <- file.path(PROJECT_DIR, "web", "public")
WEB_DATA_DIR   <- file.path(WEB_PUBLIC_DIR, "data")

WEB_JSON_PROJECTIONS_SEASON_TEAMS    <- file.path(WEB_DATA_DIR, "projections_season_teams.json")
WEB_JSON_PROJECTIONS_SEASON_PLAYERS  <- file.path(WEB_DATA_DIR, "projections_season_players.json")
WEB_JSON_PROJECTIONS_MODELS_METADATA <- file.path(WEB_DATA_DIR, "projections_models_metadata.json")
WEB_JSON_PROJECTIONS_DIAGNOSTICS     <- file.path(WEB_DATA_DIR, "projections_diagnostics.json")
WEB_JSON_PLAYOFF_SERIES_MATCHUPS     <- file.path(WEB_DATA_DIR, "playoff_series_matchups.json")
WEB_JSON_PLAYOFF_BRACKET_CURRENT     <- file.path(
  WEB_DATA_DIR, sub("\\.rds$", ".json", basename(CACHE_PLAYOFF_BRACKET_CURRENT)))
WEB_JSON_FINALS_GAME_PREDICTIONS     <- file.path(
  WEB_DATA_DIR, sub("\\.rds$", ".json", basename(CACHE_FINALS_GAME_PREDICTIONS)))
WEB_JSON_FINALS_SERIES_BACKTEST      <- file.path(
  WEB_DATA_DIR, sub("\\.rds$", ".json", basename(CACHE_FINALS_SERIES_BACKTEST)))
WEB_JSON_SHOTS_INDEX                 <- file.path(WEB_DATA_DIR, "shots_index.json")
WEB_JSON_SHOTS_METADATA              <- file.path(WEB_DATA_DIR, "shots_metadata.json")
WEB_JSON_OFFSEASON_TRANSACTIONS      <- file.path(WEB_DATA_DIR, "offseason_transactions.json")
WEB_JSON_OFFSEASON_TEAMS             <- file.path(WEB_DATA_DIR, "offseason_teams.json")
WEB_JSON_OFFSEASON_DRAFT             <- file.path(WEB_DATA_DIR, "offseason_draft.json")
WEB_JSON_COACHING_METRICS            <- file.path(WEB_DATA_DIR, "coaching_metrics.json")
WEB_JSON_DEFENSIVE_METRICS           <- file.path(WEB_DATA_DIR, "defensive_metrics.json")
WEB_JSON_PLAYER_DNA_PROFILES         <- file.path(WEB_DATA_DIR, "player_dna_profiles.json")
WEB_JSON_CLUTCH_LEVERAGE_METRICS     <- file.path(WEB_DATA_DIR, "clutch_leverage_metrics.json")
WEB_JSON_CBA_CAP_SHEET               <- file.path(WEB_DATA_DIR, "cba_cap_sheet.json")
# Named `matchups_slates.json` to match the NBA sibling's payload of the same shape,
# so the two sports' Matchups pages stay portable between repos. The "slates" in the
# name are the week-of-season buckets build_matchups_dataset.R derives; there is no
# per-day slate in this repo.
WEB_JSON_MATCHUPS_SLATES             <- file.path(WEB_DATA_DIR, "matchups_slates.json")
# "Why the model said this" (front-office#321): the terms each matchups_slates.json
# forecast adds up from, one entry per forecast game. Written by build_matchups_dataset.R
# in the same run (forecast_factors.R), so it is a season file like matchups_slates.json.
WEB_JSON_FORECAST_FACTORS            <- file.path(WEB_DATA_DIR, "forecast_factors.json")
# In-game win probability (front-office#401). build_live_wp_curves.R writes one curve per final
# game to flow/<game_id>.json (NBA's flow-archive shape) and the model settings to
# live_params.json; tools/derive_live_wp.R writes the held-out validation.
WEB_FLOW_DIR                         <- file.path(WEB_DATA_DIR, "flow")
WEB_JSON_LIVE_PARAMS                 <- file.path(WEB_DATA_DIR, "live_params.json")
WEB_JSON_LIVE_WP_VALIDATION          <- file.path(WEB_DATA_DIR, "live_wp_validation.json")
# Season Win Probability Added (front-office#402), written by build_wpa_dataset.R from the
# flow archives: the season tally, one file per final game, and the reliability study.
WEB_JSON_PLAYER_WPA                  <- file.path(WEB_DATA_DIR, "player_wpa.json")
WEB_JSON_WPA_METHODOLOGY             <- file.path(WEB_DATA_DIR, "wpa_methodology.json")
WEB_WPA_GAMES_DIR                    <- file.path(WEB_DATA_DIR, "wpa_games")
# League leaders panel on /players (WNBA_analytics#268), written by build_player_leaders.R
# and patched with new box scores by tools/refresh_live_results.R.
WEB_JSON_PLAYER_LEADERS              <- file.path(WEB_DATA_DIR, "player_leaders.json")
# Plan C per-variant grading across the LOSO and holdout populations (WNBA_analytics#294).
WEB_JSON_VARIANT_COMPARISON          <- file.path(WEB_DATA_DIR, "variant_comparison.json")
# Append-only forecast ledger (front-office forecast-ledger contract v1), written by
# build_forecast_ledger.R: one row per game per kind ("genuine" = written before the tip,
# "backtest" = reconstructed later). Live all year, so it is in WEB_DATA_FILES and
# WEB_DATA_FILES_OFFSEASON and deliberately NOT a season file (see WEB_DATA_SEASON_FILES).
WEB_JSON_FORECAST_LEDGER             <- file.path(WEB_DATA_DIR, "forecast_ledger.json")
# Season rollover (owner 2026-12-09): a finished season's ledger is copied here,
# byte for byte, as forecast_ledger_<season>.json before the published file
# starts the new season. Tracked in git; not under web/public.
FORECAST_LEDGER_ARCHIVE_DIR          <- file.path(PROJECT_DIR, "data", "forecast_ledger_archive")
# Team crosswalk for My Teams (front-office#315 / #312): one row per WNBA_TEAMS franchise with
# name, short_name and ESPN's abbreviation, written by tools/build_teams_index.R. Live all year
# like the forecast ledger: in WEB_DATA_FILES and WEB_DATA_FILES_OFFSEASON, never a season file.
WEB_JSON_TEAMS_INDEX                 <- file.path(WEB_DATA_DIR, "teams_index.json")
# Percentile and z-score sidecars (ZS-1, front-office#384): the `standard_scores` block of a
# published file that is a top-level array lives beside it as <name>.standard_scores.json
# (the aggregator's gate 7 reads it). Written by the same stage as the data file
# (export_web_json.R, build_clutch_dataset.R, build_defense_dataset.R), so each is a season
# file like its data file (WEB_DATA_SEASON_FILES below), not a separate WEB_DATA_FILES entry.
WEB_JSON_PROJECTIONS_SEASON_PLAYERS_SS <- file.path(WEB_DATA_DIR, "projections_season_players.standard_scores.json")
WEB_JSON_CLUTCH_LEVERAGE_METRICS_SS    <- file.path(WEB_DATA_DIR, "clutch_leverage_metrics.standard_scores.json")
WEB_JSON_DEFENSIVE_METRICS_SS          <- file.path(WEB_DATA_DIR, "defensive_metrics.standard_scores.json")
WEB_DATA_STANDARD_SCORES_SIDECARS <- c(
  WEB_JSON_PROJECTIONS_SEASON_PLAYERS_SS,
  WEB_JSON_CLUTCH_LEVERAGE_METRICS_SS,
  WEB_JSON_DEFENSIVE_METRICS_SS
)

WEB_DATA_FILES <- c(
  WEB_JSON_PROJECTIONS_SEASON_TEAMS,
  WEB_JSON_PROJECTIONS_SEASON_PLAYERS,
  WEB_JSON_PROJECTIONS_MODELS_METADATA,
  WEB_JSON_PROJECTIONS_DIAGNOSTICS,
  WEB_JSON_PLAYOFF_SERIES_MATCHUPS,
  WEB_JSON_PLAYOFF_BRACKET_CURRENT,
  WEB_JSON_FINALS_GAME_PREDICTIONS,
  WEB_JSON_FINALS_SERIES_BACKTEST,
  WEB_JSON_SHOTS_INDEX,
  WEB_JSON_SHOTS_METADATA,
  WEB_JSON_COACHING_METRICS,
  WEB_JSON_DEFENSIVE_METRICS,
  WEB_JSON_PLAYER_DNA_PROFILES,
  WEB_JSON_CLUTCH_LEVERAGE_METRICS,
  WEB_JSON_MATCHUPS_SLATES,
  WEB_JSON_FORECAST_FACTORS,
  WEB_JSON_PLAYER_LEADERS,
  WEB_JSON_VARIANT_COMPARISON,
  WEB_JSON_FORECAST_LEDGER,
  WEB_JSON_TEAMS_INDEX
)

# ------------------------------------------------------------------------------------------
# League leaders qualifying minimums (WNBA_analytics#268)
# ------------------------------------------------------------------------------------------
# Owner-approved qualifying minimums after reviewing the WNBA leader reliability study
# (WNBA_analytics#267, PR #271); the study measured reliability only and did not choose them.
# Each is the FULL-SEASON (44-game) bar and scales linearly with the player's current team's
# games played: required = minimum * team_games_played / LEADERS_FULL_SEASON_GAMES.
# Do not edit a minimum without a new owner decision. The RAPM leaderboard rule in
# rapm_engine.R (RAPM_LEADERBOARD_MIN_POSS_PER_SIDE) is separate and unchanged.
LEADERS_STUDY_SOURCE_COMMIT <- "70a56bb4863b62e26d7e68aef54997fce02b059e"
LEADERS_FULL_SEASON_GAMES   <- 44L
# Counting stats, by games played.
LEADERS_MIN_GAMES_PTS  <- 6L
LEADERS_MIN_GAMES_REB  <- 6L
LEADERS_MIN_GAMES_AST  <- 6L
LEADERS_MIN_GAMES_OREB <- 10L
LEADERS_MIN_GAMES_FG3M <- 10L
LEADERS_MIN_GAMES_BLK  <- 10L
LEADERS_MIN_GAMES_TOV  <- 10L
# Turnovers per game also need minutes, so low-minute players with 0 turnovers
# don't lead the card: 450 minutes, scaled.
LEADERS_MIN_MINUTES_TOV_PER_GAME <- 450L
LEADERS_MIN_GAMES_STL  <- 15L
# Shooting, by attempts of that shot type.
LEADERS_MIN_FGA_FG_PCT   <- 150L
LEADERS_MIN_FG3A_FG3_PCT <- 80L
LEADERS_MIN_FTA_FT_PCT   <- 100L
# Rates, by minutes.
LEADERS_MIN_MINUTES_USG_PCT <- 150L
LEADERS_MIN_MINUTES_AST_PCT <- 150L
LEADERS_MIN_MINUTES_ORB_PCT <- 200L
LEADERS_MIN_MINUTES_DRB_PCT <- 200L
LEADERS_MIN_MINUTES_TOV_PCT <- 450L
LEADERS_MIN_MINUTES_EFG_PCT <- 450L
LEADERS_MIN_MINUTES_TS_PCT  <- 450L
# RAPM (offensive, defensive, total), by possessions on EACH side.
LEADERS_MIN_POSS_PER_SIDE_RAPM <- 1000L
# The RAPM cards use their own current-season fit, written here by
# build_player_leaders.R. The ensemble's cache/rapm_ratings.rds (fit by
# rapm_engine.R) is separate and unchanged.
LEADERS_RAPM_CACHE_FILE <- "rapm_ratings_leaders.rds"

# ------------------------------------------------------------------------------------------
# Offseason Dynamics Monitor Artifacts (Issue #121 / Blueprint Â§6 & Â§7)
# ------------------------------------------------------------------------------------------
WEB_JSON_OFFSEASON_MONITOR <- file.path(WEB_DATA_DIR, "offseason_monitor.json")

# The active off-season JSON artifacts asserted by tools/publish_web.R --mode=offseason
# (cba_cap_sheet.json and offseason_*.json archived under Issue #141)
WEB_DATA_FILES_OFFSEASON <- c(
  WEB_JSON_OFFSEASON_MONITOR,
  # Rebuilt weekly too (schedule_weekly_offseason.bat), so its generated_at stays fresh.
  WEB_JSON_FORECAST_LEDGER,
  # Team crosswalk (front-office#315), restamped by the same weekly run.
  WEB_JSON_TEAMS_INDEX
)

# ------------------------------------------------------------------------------------------
# Data-file lifecycle (WNBA#250, shared four-sport design)
# ------------------------------------------------------------------------------------------
# Every top-level web/public/data/*.json is in exactly one lifecycle, recorded on its
# data_manifest.json entry by tools/write_data_manifest.R:
#
#   live          rebuilt by the runs that publish now. Off-season that is
#                 WEB_DATA_FILES_OFFSEASON; a season file that has NOT been frozen is also
#                 live, so the off-season gate keeps checking it in full (and blocks) until
#                 someone freezes it. Nothing is skipped by default.
#   season_final  a finished season's file, frozen by tools/freeze_season.R after it was
#                 verified to reach the season's last game. Carries season,
#                 final_through_date, frozen_sha256 and frozen_at. Off-season, publish_web.R
#                 checks it by content hash only; any byte change fails the gate.
#   archived      a static snapshot no stage rebuilds (WNBA#141/#212), or an old season's
#                 file moved here by `tools/freeze_season.R --thaw`.
#
# The freeze/thaw state lives in WEB_DATA_LIFECYCLE_REGISTRY (tracked), written only by
# tools/freeze_season.R. A registry entry overrides the defaults below. A file that is in
# none of these lists and not in the registry has NO lifecycle, and publish_web.R's
# assertion L fails on it in both modes: a new payload has to be classified here first.
WEB_DATA_LIFECYCLES         <- c("live", "season_final", "archived")
WEB_DATA_LIFECYCLE_REGISTRY <- file.path(PROJECT_DIR, "data", "season_lifecycle.json")

# The season-scoped payloads: everything the in-season pipeline rebuilds. WEB_DATA_FILES
# plus the two in-season outputs it does not list (run_full_pipeline.R's landing_digest
# stage and export_visual_media_index.R). These are what freeze_season.R freezes.
# The forecast ledger is left out: it is append-only across seasons and runs, so it is
# never frozen; it stays live through WEB_DATA_FILES_OFFSEASON. teams_index.json (a team
# crosswalk, not season data) is left out for the same reason.
WEB_DATA_SEASON_FILES <- c(
  setdiff(basename(WEB_DATA_FILES), basename(c(WEB_JSON_FORECAST_LEDGER, WEB_JSON_TEAMS_INDEX))),
  "landing_digest.json",
  "visual_media_index.json",
  basename(WEB_DATA_STANDARD_SCORES_SIDECARS)
)

# Season files whose content covers the REGULAR season only, so their coverage ends at
# the season's last completed regular-season game, not at the last playoff game.
# freeze_season.R requires each of these to reach (and records as final_through_date)
# the last regular-season game instead of the season's last game. player_leaders.json:
# build_player_leaders.R aggregates regular-season games only (season_type 2), so its
# through_date is the last regular-season game by design, not a stale file. Every entry
# must also be in WEB_DATA_SEASON_FILES.
WEB_DATA_REGULAR_SEASON_FILES <- basename(WEB_JSON_PLAYER_LEADERS)

# Archived static snapshots (the files tools/write_data_manifest.R marks static). The two
# in-game win-probability files are model settings and their validation: no pipeline stage
# rebuilds them; they change only when the model is refit (front-office#401). The season WPA
# files (front-office#402) cover the finished 2026 season and are not a pipeline stage yet:
# when the 2027 season starts and the curve and WPA builders run daily, move them to
# WEB_DATA_SEASON_FILES.
WEB_DATA_ARCHIVED_FILES <- basename(c(
  WEB_JSON_CBA_CAP_SHEET,
  WEB_JSON_OFFSEASON_DRAFT,
  WEB_JSON_OFFSEASON_TEAMS,
  WEB_JSON_OFFSEASON_TRANSACTIONS,
  WEB_JSON_LIVE_PARAMS,
  WEB_JSON_LIVE_WP_VALIDATION,
  WEB_JSON_PLAYER_WPA,
  WEB_JSON_WPA_METHODOLOGY
))

wnba_read_lifecycle_registry <- function(path = WEB_DATA_LIFECYCLE_REGISTRY) {
  empty <- list(schema_version = 1L, sport = "wnba", files = list())
  if (is.null(path) || !file.exists(path)) return(empty)
  r <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE),
                error = function(e) stop("lifecycle registry unreadable: ", path, ": ", conditionMessage(e)))
  if (is.null(r$files)) r$files <- list()
  r
}

# Lifecycle per file name: a named list, file -> list(lifecycle, [season,
# final_through_date, frozen_sha256, frozen_at]) or NULL when nothing assigns one.
wnba_data_lifecycle <- function(files,
                                registry = wnba_read_lifecycle_registry(),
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

# Content hash used for frozen_sha256: sha256 of the file's bytes with CRLF normalised to
# LF, so a checkout with a different core.autocrlf does not read as a changed file.
wnba_lifecycle_sha256 <- function(path) {
  if (!file.exists(path)) return(NA_character_)
  b <- readBin(path, "raw", n = file.info(path)$size)
  cr <- which(b == as.raw(13L))
  if (length(cr)) {
    crlf <- cr[cr < length(b) & b[pmin(cr + 1L, length(b))] == as.raw(10L)]
    if (length(crlf)) b <- b[-crlf]
  }
  unname(as.character(tools::sha256sum(bytes = b)))
}

OFFSEASON_FA_BURST_WINDOW <- NULL

# Weekly edition cadence for build_offseason_monitor.R, as an ISO weekday (1 = Monday).
# Matches the weekly scheduled run (Mondays 09:00 local). A "cadence week" runs from this
# weekday through the day before the next one: a run in a later cadence week than the latest
# edition publishes the next week number, a re-run in the same cadence week replaces it, and
# nextEdition.projectedPublishDate is the first such weekday strictly after the latest edition.
OFFSEASON_CADENCE_WEEKDAY <- 1L
# Example format once announced: c(start = "YYYY-MM-DD", end = "YYYY-MM-DD")

# ------------------------------------------------------------------------------------------
# Media Sentiment Pulse (Issue #156) — bounds on the weekly beat-feed sentiment pass
# ------------------------------------------------------------------------------------------
# tools/offseason/sentiment_pulse.R scores the beat_feeds wire items already ingested by
# tools/offseason/ingest_sources.R, optionally enriching each with a scraped article body.
# The scrape is pure upside: every failure falls back to the item's RSS title+description.
# These bounds exist so the weekly job's runtime stays predictable even when outlets hang.
#
# Cap on how many beat items get a live HTTP body fetch per run. DEFAULT_BEAT_SOURCES holds
# 6 outlets; their RSS windows run ~10-25 items each, so an uncapped run could issue >100
# sequential requests. 25 covers roughly the newest week of cross-outlet coverage (the memo's
# own max_display_items is 25) while bounding worst-case scrape time to
# 25 * OFFSEASON_SENTIMENT_SCRAPE_TIMEOUT_SEC = 200s. Items beyond the cap are still scored,
# just from their RSS text rather than a scraped body, so no article is silently dropped.
OFFSEASON_SENTIMENT_MAX_ARTICLES <- 25L

# Per-request timeout (seconds) for one article body fetch. Matches the "a slow outlet must
# not stall the weekly publish" requirement; 8s is comfortably above observed first-byte
# latency for the six beat outlets while keeping the capped worst case under ~3.5 minutes.
OFFSEASON_SENTIMENT_SCRAPE_TIMEOUT_SEC <- 8L

# Number of bing-lexicon words reported per polarity in the memo's word breakdown. 8 keeps
# the rendered block to two readable one-line lists; it has no effect on any score.
OFFSEASON_SENTIMENT_TOP_WORDS <- 8L

# Minimum character length for a scraped body to be preferred over the item's RSS text.
# Below this, the "body" is almost always a paywall/consent interstitial or a nav-only shell
# rather than article prose, which would bias polarity toward 0. 400 chars is ~60-70 words,
# i.e. longer than any RSS description this pipeline sees, so the longer text always wins.
OFFSEASON_SENTIMENT_MIN_BODY_CHARS <- 400L

# Minimum word count for an item to be eligible as the week's most-positive/most-negative
# extreme. The score is a per-word mean, so short texts have high-variance normalized scores
# and win the extremes on noise: the 2026-11-07 live run (70 beat items, the first real run
# of this path) published a 9-word RSS title at +0.1278/word as "most positive", while no
# full-length article can reach that magnitude. Derivation: syuzhet's per-word polarity tops
# out near 1.0, so a single strong word in a 40-word item moves the normalized score by at
# most ~0.025 -- the same order as the observed weekly mean (+0.0282) rather than 5x it.
# Measured on that run's items: word counts ran 7 / 39 / 257 (min/median/max), so 40 keeps
# roughly the longer half of RSS-only items plus every scraped body. The floor applies ONLY
# to extreme selection; every relevant item still contributes to the mean, and if no item
# clears the floor the extremes fall back to the full set with eligibleForExtremes reported
# so the memo can say so.
OFFSEASON_SENTIMENT_MIN_EXTREME_WORDS <- 40L

# ------------------------------------------------------------------------------------------
# RAPM & Opponent Adjustments (GitHub issues #71, #76, #77, #78, #79, #82)
# ------------------------------------------------------------------------------------------
# Ridge regression penalty parameter (lambda) for possession-level RAPM.
# Defaults to 900 (coarse-grid baseline); 5-fold cross-validation via tune_lambda_cv()
# on the 2019-2025 pooled dataset identifies 5000 as the out-of-sample MSE minimum.
# Can be overridden via RAPM_LAMBDA environment variable or tuned via RAPM_TUNE_LAMBDA=TRUE.
RAPM_LAMBDA      <- as.numeric(Sys.getenv("RAPM_LAMBDA", "900"))
RAPM_TUNE_LAMBDA <- isTRUE(as.logical(Sys.getenv("RAPM_TUNE_LAMBDA", "FALSE")))

# Low-sample-size honesty flag (rapm_engine.R::fit_rapm_ratings() -> `low_sample_flag`):
# WNBA's ~44-game seasons and 12-player rosters mean far fewer possessions per player than
# NBA over the same calendar span. Flag (not drop) the noisiest ratings so downstream
# consumers/humans know which ones not to trust.
#
# RULE CHANGED from a raw possession count to a SHRINKAGE rule (issue #71, fix A).
#
# The old `(n_off_poss + n_def_poss) < 300` cut flagged 63 of 430 players (14.7%) and caught
# NONE of the low-exposure players topping the Total RAPM leaderboard -- Dungee (391
# combined), Nivar (561), Clouden (1,662), Jaquez (1,931), Park (2,207) all ranked 3rd-10th
# league-wide while unflagged. But raising the count is the wrong instrument, and the
# intuition behind it ("low exposure = noisy") is empirically BACKWARDS here: measured sd of
# total_rapm by combined-possession band is 1.48 (<500), 2.51 (500-1k), 2.87 (1-2k), 3.29
# (2-3k), 2.71 (>5k). The LOWEST-exposure band is the LEAST variable, because ridge shrinks
# it hardest. Shrinkage dominates MORE at low exposure, not less. A count-based cut also
# lands arbitrarily: the league median combined exposure is 2,597, so any threshold near
# 2,500 flags ~half the league by construction rather than by evidence.
#
# What actually matters is HOW MUCH OF A RATING IS DATA vs. PRIOR. Ridge shrinks each
# coefficient by roughly s_i = n_i / (n_i + lambda), so `1 - s_i` is the fraction of the
# reported number contributed by the shrinkage prior rather than by the player's own
# possessions. Flag a player when the weaker of their two sides is more than two-thirds
# prior (s < 1/3, i.e. fewer than lambda/2 possessions on that side). This is why Dungee
# ranks 5th at +6.19 on 194 offensive possessions: she is 82% prior, shrunk ~5x toward zero
# and still top-five, so her unshrunk signal is ~+34/100 -- lineup luck, not a player effect.
# Measured: flags 124 of 430 (28.8%), catching Dungee (82% prior) and Nivar (76%).
#
# Kept as the expression `1 / 3`, not a rounded decimal: the rule is "more than two-thirds
# prior", and expressing it against `lambda` rather than a hardcoded possession count means
# it stays correct if lambda is ever re-tuned (see RAPM_LAMBDA above -- issue #78). Flag,
# never drop.
RAPM_MIN_DATA_SHARE <- 1 / 3

# Leaderboard rank-eligibility cut (rapm_engine.R::fit_rapm_ratings() ->
# `leaderboard_eligible`).
#
# RETIRED CONSUMER (2026-10-23): the second constant below,
# RAPM_MIN_POSS_PER_SIDE_DEFAULT, existed because the WNBA summary app's Tab 6 "Minimum
# possessions" UI default read THIS constant rather than restating the number, so the two
# could never drift apart again -- the duplication issue #82 exists to kill. That Tab 6 UI,
# and the whole app it belonged to, has now retired to a sibling repository
# (`kailot-harris/DATA-607-Agentic_Coding-WNBA-Summary`); this repo's stale fork of that app
# has been deleted. So RAPM_MIN_POSS_PER_SIDE_DEFAULT currently has no caller in this repo.
#
# Precisely who still reads it, verified 2026-10-23 -- the two are NOT the same thing:
#   - The frozen retirement snapshot at <workspace>/_retired/
#     wnba_summary_app_upstream/ DOES read this constant; its app.R lifts it out of a
#     private config_env. That snapshot carries its own frozen copy of this file, though,
#     so editing the value here does not reach it.
#   - The live sibling repo (`kailot-harris/DATA-607-Agentic_Coding-WNBA-Summary`) does
#     NOT read it. It never adopted #82; its app.R:446 defines its own local
#     `RAPM_MIN_POSSESSIONS_DEFAULT <- 2500`, a COMBINED two-sided cut -- the pre-#71
#     semantics this repo deliberately replaced, since a combined cut lets a one-sided
#     garbage-time row through. If that app is ever folded back in, this is the number to
#     reconcile, and 2500-combined is the stale side of the disagreement, not this one.
#
# KEEP IT ANYWAY: it records the real empirical derivation below (1,000 per side leaves
# 242 of 430 rows eligible), and it was centralized by issue #82 deliberately. Deleting it
# would re-open the duplication that #82 closed the moment any UI default comes back.
#
# Eligibility is a SEPARATE mechanism from the honesty flag above (issue #71, fix A).
# `low_sample_flag` answers "how much of this one number is prior?"; eligibility answers
# "should this row compete for a top-N rank at all?". Conflating them into one boolean was
# what forced the earlier 48.8% flag rate -- a dataset-level claim that half the league is
# untrustworthy, in order to clean a presentation-level ranking.
#
# Require >= 1,000 possessions on BOTH sides (not combined, which lets a one-sided specialist
# through on garbage-time minutes; the previous combined default of 2,500 was also doing the
# same job as the dataset-level low_sample_flag). Measured: 242 of 430 eligible, and the
# resulting top ten is Parker, Delle Donne, Park, Prince, Jones, Gray, Miles, Diggins-Smith,
# Burton, Clark -- no sub-1,000-possession row. Consumers that rank or sort should filter on
# this column; consumers that display a single player's rating should use `low_sample_flag`
# instead. Integer (`L`) on purpose, compared against integer possession counts.
RAPM_LEADERBOARD_MIN_POSS_PER_SIDE <- 1000L
RAPM_MIN_POSS_PER_SIDE_DEFAULT     <- 1000L

# Fractional change in a player's projected mean per +1.00 of opponent team
# possession-weighted `drapm` (Finding M-4). DERIVED EMPIRICALLY, not asserted:
#
#   Within-player fixed-effects regression on the real cache/player_box_scores_cache.rds,
#   seasons 2024-2026, 16,657 player-games / 267 players with >= 5 games. Response is
#   each player's points minus their own mean (so player quality is differenced out);
#   regressor is the opponent's possession-weighted team drapm, centred on the league
#   team mean.
#
#   RE-DERIVED 2026-10-23 against the post-#76 caches. Reproduce with
#   tools/rederive_m4_slope.R, which prints all five figures below plus a
#   significance-gated verdict:
#
#     absolute scale   : -0.4987 pts per +1 drapm  (SE 0.0634, |t| = 7.86, p = 3.9e-15)
#     + minutes control: -0.5475  (SE 0.0588, |t| = 9.31, p = 1.4e-20)
#                                 (so it is not a playing-time artifact)
#     / mean points 8.768                        -> -0.0569 fractional per unit
#     direct within-player FRACTIONAL regression : -0.0504 per unit
#                                                  (SE 0.0096, |t| = 5.26, p = 1.5e-07)
#     season-2026-only absolute slope            : -0.4355 (|t| = 4.60, p = 4.3e-06,
#                                                  n = 5,910) -- same sign
#
#   Team-level corroboration (2026, points allowed per game vs. def_rapm):
#     slope -3.55 pts allowed per +1 def_rapm, r = -0.579 (n = 15 teams).
#
#   NEGATIVE because `drapm` is a defensive IMPACT measure (issue #79: higher =
#   better defender), so facing a higher-drapm opponent SUPPRESSES a player's output.
#   The signs flipped at #79; the magnitudes did not flip with them -- they GREW.
#
#   SUPERSEDED FIGURES, kept so each change stays auditable. Two generations now:
#
#     gen 1, original derivation: -0.2591 absolute / -0.0296 via mean points /
#       -0.0256 direct fractional / -0.2598 for 2026 alone / -2.26 and r = -0.675 at
#       team level (written up with the opposite signs, pre-#79).
#     gen 2, re-derived 2026-10-22 on the post-#79/#81 cache: -0.4159 / -0.0474 /
#       -0.0409 / -0.3676 / -3.13 and r = -0.652. Adopted at 03bb12e. That drift was
#       NOT a convention or cache artifact -- the identical regression against the
#       pre-#79, pre-centring cache also returned |0.4160|, so it was accumulated
#       2026 data since gen 1.
#
#   Gen 3 (above) has a DIFFERENT cause, and it is worth not conflating them: the
#   data is unchanged from gen 2 (same 16,657 player-games, same mean points 8.768),
#   but issue #76 centred the ridge target, which re-split every player's O/D rating
#   by exposure and so MOVED THE REGRESSOR ITSELF.
#
#   We take the direct fractional estimate, -0.0504, since it is the estimand that
#   matches the multiplicative form actually used. The absolute-scale estimate
#   (-0.0569) is the corroborating upper bound; both are the same sign at p < 1e-7.
#   Adopting -0.0504 over -0.0409 moves a projection by at most 1.14% on a single
#   team (Dallas Wings, the league's weakest defence on the post-#76 aggregates) and
#   leaves the clamp binding for 0 of 15 teams, so no projection is clamp-limited by
#   the change. NOTE that tools/rederive_m4_slope.R's own gate reads "within 25% of
#   shipped; no action indicated" at this ratio -- adoption here was a deliberate
#   owner decision to keep the constant matched to the post-#76 regressor rather
#   than a threshold firing.
OPP_DEF_MU_SLOPE <- -0.0504

# Multiplier clamp bounds (+/- 15%) for adjust_mu_for_opponent().
# Re-measured 2026-10-23 under the -0.0504 slope and the post-#76 cache: the unclamped
# estimate spans 0.95x (Washington Mystics, the strongest defense) to 1.06x (Dallas Wings,
# the weakest) across the 15 real 2026 team aggregates, so the clamp still does not bind on
# real data for any team -- it exists purely so that a future degenerate RAPM cache cannot
# swing a projection arbitrarily (the OLD formula's raw ratio spanned roughly 0x to 2.2x and
# would have flipped a projection's sign outright on a negative team aggregate).
OPP_DEF_MU_CLAMP <- c(0.85, 1.15)

# ------------------------------------------------------------------------------------------
# Reproducibility Seeds (GitHub issue #154)
# ------------------------------------------------------------------------------------------
# These are NOT modelling hyperparameters — no value in this block changes what any model
# means. They exist so that every stochastic stage reached by the publishing path draws the
# SAME sequence on every run, which is the precondition for the "two consecutive runs produce
# byte-identical JSON" acceptance criterion the audit tickets rely on (#144-#152, #141).
#
# Derivation: a seed has no empirical optimum — any fixed integer is as correct as any other,
# and the only property that matters is that it is fixed, centralized, and never re-rolled.
# The values below are therefore chosen for continuity with the seeds this repo already had
# in place, so that landing #154 does not gratuitously move published numbers that were
# already stable:
#   - 42 matches the seeds already in build_coaching_dataset.R:69, shot_quality_engine.R:137
#     and export_web_json.R's per-pair series Monte Carlo (`set.seed(42 + ...)`), which is the
#     pattern issue #154 explicitly names as the model to follow.
#   - Once a published artifact has been generated under a given seed, CHANGING these values
#     is a published-value change, not a refactor. Treat them as frozen.

# Torch/NumPy seed for team_embeddings.py's entity-embedding net. The 16-dim embedding is
# trained from a RANDOM weight initialization (nn.Embedding/nn.Linear draw from torch's global
# RNG) for 120 Adam epochs, so without a fixed seed the fitted embedding differs every run even
# on byte-identical input (confirmed: two back-to-back runs of team_embeddings.py on an unchanged
# cache/games_for_embeddings.csv produced different data/team_embeddings.csv). That CSV feeds
# export_web_json.R's `emb_adj`/`emb_wins` variant, which carries 0.20 weight in the published
# ensemble — this was the root cause of #154's projections drift.
# team_embeddings.py is Python and cannot read this file; run_full_pipeline.R's run_stage()
# exports this value to the child process as the WNBA_EMBEDDING_SEED environment variable, and
# the script's own fallback default is the same literal so that a standalone
# `python team_embeddings.py` is reproducible too. This constant is the single source of truth.
WNBA_EMBEDDING_SEED <- 42L

# Seed for playoff_simulator.R's best-of-N series Monte Carlo (10,000 simulated series per
# matchup). Unseeded, it rewrote cache/playoff_series_wnba_demo.rds with different scoreline
# probabilities on every run. Nothing under web/public/data/ consumes that cache today, but it
# is a tracked artifact and the same class of defect as the embeddings one, so it is seeded
# here rather than left as a latent reproducibility bug for whoever wires it to a payload next.
WNBA_PLAYOFF_SIM_SEED <- 42L

# Seed for run_full_pipeline.R's future.apply parallel group ("Latent Engines"). That call used
# `future.seed = TRUE`, whose comment claims the per-worker L'Ecuyer-CMRG streams are "derived
# reproducibly from the parent's RNG state" — true only if the parent's RNG state is itself
# fixed, which it was not (R seeds from the clock/PID at startup). So each worker got a
# different stream on every run. No engine in that group currently draws from it without first
# calling its own set.seed(), which is why the bisect found rapm_ratings.rds /
# team_shot_quality.rds byte-stable — but the guarantee the comment asserts did not actually
# hold, and any future RNG added to one of those engines would silently become irreproducible.
# Passing a fixed integer instead of TRUE makes the documented behaviour real.
WNBA_PARALLEL_STREAM_SEED <- 42L

# ------------------------------------------------------------------------------------------
# API Throttling & Rate-Limiting (carried over from NBA as reasonable starting defaults -
# sport-agnostic, per WNBA_REPLICATION_PLAN.md)
# ------------------------------------------------------------------------------------------
RATE_LIMIT_SLEEP_SEC <- 1.5
MAX_RETRIES          <- 3
