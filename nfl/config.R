# ==============================================================================
# NFL Analytics Pipeline - Global Configuration
# Path: config.R
#
# Ported from the WNBA Analytics repo's config.R (itself ported from an NBA Analytics
# repo) - see that repo's config.R header and its Finding C-1 for the class of bug this
# structure exists to prevent: a modeling constant silently drifting between config.R and
# call sites because it was hardcoded a second place instead of only living here. Every
# other script in THIS repo must source() this file and reference these constants directly
# - never re-type a literal value that already has a name here.
#
# All empirically-derived constants below (NFL_MARGIN_SIGMA, NFL_HCA) were computed from
# REAL nflreadr::load_schedules() data on 2026-09-16 by tools/derive_nfl_constants.R - see
# that script for full methodology, window rationale, and per-season breakdown. Structural
# facts (roster limits, season length, playoff format, team abbreviations) were verified via
# live web search / nflreadr::load_teams() on 2026-09-16, not recalled from training data.
# Re-run the derivation script and re-verify structural facts at the start of each new
# season before trusting downstream modeling.
# ==============================================================================

# Working and Cache Directories
# ------------------------------------------------------------------------------------------
# PROJECT_DIR is the ONE definition of the project root in this repo's pipeline scripts
# (GitHub issue #43). It is deliberately NOT an absolute path.
#
# PREVIOUS BEHAVIOR (through 2026-10-23): this line hardcoded the absolute path of the
# author's main checkout (the "front-office/nfl analytics" directory named in this file's
# `# Path:` header above), and the same absolute literal was re-typed in
# run_full_pipeline.R, logging_utils.R,
# market_odds_engine.R and bet_tracker.r (that last copy pointing at the PRE-MOVE
# "NFL Analytics" location, i.e. already stale and silently no-op'd by its dir.exists()
# guard). Because CACHE_DIR - and therefore every CACHE_* constant - hangs off this value,
# any run from a different checkout of this repo (most importantly a git worktree, which is
# how subagent work is isolated here) read and WROTE the MAIN tree's cache/ instead of its
# own. That made worktree work unverifiable: during Phase 1b it was impossible to
# demonstrate the cache-to-JSON link by editing a cache file, because the exporter was
# reading a different file than the one being edited. It also left config.R internally
# inconsistent, since the newer WEB_* path constants near the bottom of this file are
# already correctly relative for exactly this reason.
#
# NOW: the root is the working directory the code is actually running in. Every script in
# this flat repo is run with the repo root as its cwd (run_full_pipeline.R setwd()s there
# before sourcing anything, and run_stage() source()s siblings by bare filename), and both
# Task Scheduler wrappers `cd /d` to the root before calling Rscript - so getwd() is the
# root by construction, and a worktree run now resolves its own cache/.
#
# NFL_PROJECT_DIR is an escape hatch (empty-string default, same pattern as DISCORD_WEBHOOK
# below) for a caller that genuinely cannot set its working directory. Nothing in this repo
# sets it today; it exists so such a caller never needs to re-introduce a literal here.
.nfl_project_dir_env <- Sys.getenv("NFL_PROJECT_DIR", "")
PROJECT_DIR <- normalizePath(
  if (nzchar(.nfl_project_dir_env)) .nfl_project_dir_env else getwd(),
  winslash = "/", mustWork = FALSE
)
rm(.nfl_project_dir_env)
# Atomic file writes (NFL_analytics#416, after NBA_analytics#514): write_atomic(),
#   write_rds_atomic(), write_json_atomic(), write_lines_atomic(), write_csv_atomic(),
#   append_csv_rows_atomic(), and for the prediction log read_prediction_log() and
#   write_prediction_log_atomic(). `local = TRUE` puts them wherever config.R itself is
#   being loaded (the global env in the pipeline, a private env under sys.source()).
#   Files that can run without config.R source it themselves.
if (file.exists(file.path(PROJECT_DIR, "R", "atomic_write.R"))) {
  source(file.path(PROJECT_DIR, "R", "atomic_write.R"), local = TRUE)
}
# Local record of when each undated published file was last rebuilt (NFL_analytics#456):
#   rebuild_record_note(), rebuild_record_read(), rebuild_record_path(). Read by gate H.
if (file.exists(file.path(PROJECT_DIR, "R", "rebuild_record.R"))) {
  source(file.path(PROJECT_DIR, "R", "rebuild_record.R"), local = TRUE)
}
# When a single-season play-by-play or player-stats copy may be reused (NFL_analytics#555):
#   load_season_games(), finished_game_ids().
if (file.exists(file.path(PROJECT_DIR, "R", "season_cache.R"))) {
  source(file.path(PROJECT_DIR, "R", "season_cache.R"), local = TRUE)
}
# Oldest such copy a builder may reuse, in hours, even when it holds every finished game. These are
# the limits the builders already had as literals: passing, clutch, coaching and league leaders; player DNA.
SEASON_COPY_MAX_AGE_HOURS     <- 12
DNA_SEASON_COPY_MAX_AGE_HOURS <- 24
CACHE_DIR   <- file.path(PROJECT_DIR, "cache")
if (!dir.exists(CACHE_DIR)) dir.create(CACHE_DIR, recursive = TRUE)

# ------------------------------------------------------------------------------------------
# NFL-specific structural constants
# ------------------------------------------------------------------------------------------
# Verified via live web search on 2026-09-16 (Giants.com/ESPN/CBS Sports 2026 roster-cutdown
# coverage): each of the 32 teams carries a 53-man active roster during the regular season.
# Only 47 (or 48, if a team dresses an 8th offensive lineman) of those 53 may actually dress
# and play on a given gameday - the rest are healthy scratches. Both numbers are kept below;
# use NFL_ROSTER_MAX for roster-construction/depth-chart logic and NFL_GAMEDAY_ACTIVE_MAX for
# anything modeling who can actually play in a given game.
NFL_ROSTER_MAX          <- 53  # regular-season active roster cap per team
NFL_GAMEDAY_ACTIVE_MAX  <- 48  # max players a team may dress for a given game (47 if only 7 OL dressed)
NFL_PRACTICE_SQUAD_SIZE <- 16  # standard 2026 practice squad size (not part of the 53-man cap)

NFL_GAME_MINUTES <- 60   # 4x15-minute quarters (regulation; overtime is separate/sport-specific)

# Current official NFL regular-season game count per team. Verified via live web search on
# 2026-09-16: the league expanded from 16 to 17 games per team starting with the 2021 season
# (approved March 2021) - the first change to season length since 1978. Re-verify if the
# league ever moves to an 18-game season (has been publicly discussed but not adopted as of
# this verification date).
NFL_SEASON_GAMES       <- 17
NFL_SEASON_GAMES_SINCE <- 2021L  # first season the 17-game schedule applied

# Centralized NFL franchise list - single source of truth for team abbreviations/names.
# Verified empirically via nflreadr::load_teams(current = TRUE) on 2026-09-16 (data as
# nflverse last updated 2026-03-27) - all 32 abbreviations/names below are a direct dump of
# that call's output, not typed from memory. This deliberately uses nflverse's own
# abbreviation conventions (e.g. "LA" = Rams, "LAC" = Chargers, "LV" = Raiders, "WAS" =
# Commanders) so joins against nflreadr-sourced data (schedules, pbp, rosters, etc.) work
# without a remapping step. Every other script in this repo must reference NFL_TEAMS rather
# than hardcoding its own copy of this list (per the WNBA repo's risk-mitigation precedent).
#
# NOTE FOR FUTURE AGENTS: re-run nflreadr::load_teams(current = TRUE) at the start of each new
# season and diff against this list before trusting it - franchise relocations/renames (e.g.
# the Washington franchise's multiple name changes, prior Raiders/Chargers/Rams relocations)
# have happened before and are exactly the kind of stale-constant bug this file exists to avoid.
NFL_TEAMS <- c(
  ARI = "Arizona Cardinals",
  ATL = "Atlanta Falcons",
  BAL = "Baltimore Ravens",
  BUF = "Buffalo Bills",
  CAR = "Carolina Panthers",
  CHI = "Chicago Bears",
  CIN = "Cincinnati Bengals",
  CLE = "Cleveland Browns",
  DAL = "Dallas Cowboys",
  DEN = "Denver Broncos",
  DET = "Detroit Lions",
  GB  = "Green Bay Packers",
  HOU = "Houston Texans",
  IND = "Indianapolis Colts",
  JAX = "Jacksonville Jaguars",
  KC  = "Kansas City Chiefs",
  LA  = "Los Angeles Rams",
  LAC = "Los Angeles Chargers",
  LV  = "Las Vegas Raiders",
  MIA = "Miami Dolphins",
  MIN = "Minnesota Vikings",
  NE  = "New England Patriots",
  NO  = "New Orleans Saints",
  NYG = "New York Giants",
  NYJ = "New York Jets",
  PHI = "Philadelphia Eagles",
  PIT = "Pittsburgh Steelers",
  SEA = "Seattle Seahawks",
  SF  = "San Francisco 49ers",
  TB  = "Tampa Bay Buccaneers",
  TEN = "Tennessee Titans",
  WAS = "Washington Commanders"
)
NFL_TEAM_COUNT <- length(NFL_TEAMS)  # 32 as of the 2026 season (16 per conference, 8 divisions)

# ------------------------------------------------------------------------------------------
# Playoff Format / Bracket Structure
# ------------------------------------------------------------------------------------------
# Verified via live web search on 2026-09-16: the 14-team format (expanded from 12) has been
# in place since the 2020 season and remains current. 7 teams per conference (4 division
# winners seeded 1-4, 3 wild cards seeded 5-7). Only the #1 seed in each conference earns a
# first-round bye - re-verify if the league ever changes bye allocation (e.g. proposals to
# expand to 16 teams / remove byes entirely have been floated but not adopted as of this date).
NFL_PLAYOFF_FIELD          <- 14L  # total playoff teams league-wide
NFL_PLAYOFF_TEAMS_PER_CONF <- 7L   # per conference (AFC/NFC)
NFL_PLAYOFF_DIVISION_WINNERS_PER_CONF <- 4L  # seeds 1-4
NFL_PLAYOFF_WILDCARDS_PER_CONF        <- 3L  # seeds 5-7
NFL_PLAYOFF_BYES_PER_CONF             <- 1L  # only the #1 seed per conference
NFL_PLAYOFF_ROUNDS <- c("wild_card", "divisional", "conference_championship", "super_bowl")

# Added by playoff_simulator.R (Phase 4, task P4-A) per docs/task_assignments_phase3.md's
# "Constants note" pattern - same narrowly-scoped, documented exception as CACHE_EPA_METRICS /
# CACHE_TEAM_RATINGS / CACHE_FATIGUE_METRICS above (playoff_simulator.R does not own config.R;
# it owns only this new team->conference/division mapping).
#
# Verified via live web search on 2026-09-16 (ESPN/vsporto/sportDA 2026 team-by-division
# coverage, cross-checked against NFL_TEAMS above): the current 8-division / 32-team structure
# has been in place since the 2002 realignment (see MODERN_ERA_START_SEASON) and is confirmed
# UNCHANGED for the 2026 season - no team relocated or changed divisions this offseason. Each
# entry maps an NFL_TEAMS abbreviation to "CONF North/South/East/West" (4 teams per division,
# 4 divisions per conference, 8 divisions total). Re-verify at the start of each future season -
# realignment has happened before (most recently 2002) and is exactly the class of structural
# fact this repo re-checks rather than assumes.
NFL_DIVISIONS <- c(
  BUF = "AFC East",  MIA = "AFC East",  NE  = "AFC East",  NYJ = "AFC East",
  BAL = "AFC North", CIN = "AFC North", CLE = "AFC North", PIT = "AFC North",
  HOU = "AFC South", IND = "AFC South", JAX = "AFC South", TEN = "AFC South",
  DEN = "AFC West",  KC  = "AFC West",  LV  = "AFC West",  LAC = "AFC West",
  DAL = "NFC East",  PHI = "NFC East",  WAS = "NFC East",  NYG = "NFC East",
  CHI = "NFC North", DET = "NFC North", GB  = "NFC North", MIN = "NFC North",
  ATL = "NFC South", CAR = "NFC South", NO  = "NFC South", TB  = "NFC South",
  ARI = "NFC West",  LA  = "NFC West",  SF  = "NFC West",  SEA = "NFC West"
)

# ------------------------------------------------------------------------------------------
# Data Horizons
# ------------------------------------------------------------------------------------------
# Verified empirically via nflreadr::load_schedules() on 2026-09-16: the earliest season
# available is 1999. HISTORICAL_SEASONS below is intentionally narrower than "all available
# history" - see tools/derive_nfl_constants.R for the full rationale (2002 league realignment
# to the current 32-team / 8-division structure is treated as the start of the "modern era"
# for modeling purposes; pre-2002 games reflect a genuinely different league shape).
EARLIEST_AVAILABLE_SEASON <- 1999L  # nflreadr::load_schedules()/load_pbp() floor, verified 2026-09-16
MODERN_ERA_START_SEASON   <- 2002L  # post-realignment, current 32-team structure

HISTORICAL_SEASONS <- MODERN_ERA_START_SEASON:2025L
CURRENT_SEASON      <- 2026L  # in progress as of this file's creation (2026-09-16); partial
                               # schedule data only - exclude from any mean/variance derivation
                               # until the season completes (see derive_nfl_constants.R's
                               # has_na_by_season completeness check for why)
ALL_SEASONS         <- MODERN_ERA_START_SEASON:CURRENT_SEASON

# ------------------------------------------------------------------------------------------
# Margin -> Win-Probability Sigma (pnorm()-style win-probability / spread-to-prob conversions)
# ------------------------------------------------------------------------------------------
# EMPIRICALLY DERIVED - see tools/derive_margin_sigma.R for the full script and methodology.
# This is the SINGLE SOURCE for this constant; per the WNBA repo's Finding C-1 (a hardcoded
# sigma silently drifted between config.R and a live call site until it implied a wildly wrong
# win-probability curve), no other script in this repo may restate this literal.
#
# Derivation run 2026-11-30 via tools/derive_margin_sigma.R against completed non-tie games
# (seasons 2003-2025, n = 5,535) using the live 2-model production margin (0.5 * ridge_margin +
# 0.5 * elo_margin + QB-backup shift):
#   - Previously set to 14.60 from unconditional sd(home_score - away_score) (2002-2025, n = 6,499;
#     see tools/derive_nfl_constants.R), which overstated residual dispersion around projected_margin
#     and produced under-confident win probabilities.
#   - Expanding-window out-of-sample log-loss fits (fit on seasons < S, scored on S for 2016-2025)
#     stay tightly clustered in 12.37..12.73 (yearly: 12.64, 12.42, 12.43, 12.37, 12.40, 12.38,
#     12.60, 12.60, 12.73, 12.66). Full-history 2003-2025 fit = 12.60.
#   - Expanding-window OOS (2016-2025, n = 2,672): Brier 0.22283 -> 0.22239 (-0.00044),
#     LogLoss 0.63618 -> 0.63511 (-0.00107).
#   - CURRENT_SEASON (2026, n = 177 completed non-tie games): Brier 0.21911 -> 0.21858 (-0.00054),
#     LogLoss 0.62640 -> 0.62393 (-0.00247).
NFL_MARGIN_SIGMA <- 12.60

# ------------------------------------------------------------------------------------------
# Home-Field Advantage (points added to the home side's projected margin)
# ------------------------------------------------------------------------------------------
# EMPIRICALLY DERIVED - see tools/derive_nfl_constants.R. SINGLE SOURCE; do not restate.
#
# Derivation run 2026-09-16: mean(home_score - away_score) shows real, sustained downward
# drift across the modern era's per-season breakdown (script output: 2002-2025 full-window
# mean = 2.29, but the per-season table trends lower in recent years - widely attributed
# league-wide to reduced/normalized crowd-noise effects, more accurate officiating via
# expanded replay review, and increased short-week/travel parity). Recent-season figures are
# accordingly compressed relative to the long-run average:
#   recent 10 seasons (2016-2025, n = 2,761 games) = 1.93  <- USED BELOW
#   recent 5 seasons  (2021-2025, n = 1,424 games) = 2.25  (secondary/comparison figure -
#                                                            noisier, smaller sample, but
#                                                            directionally consistent)
#   full modern era   (2002-2025, n = 6,499 games) = 2.29  (NOT used - overstates current HCA)
# The recent-10-season figure is used as the config default: large enough sample to be stable,
# recent enough to reflect the current (compressed) HCA regime rather than the 2000s-era level.
NFL_HCA <- 1.93

# ------------------------------------------------------------------------------------------
# Relocated clubs: schedule code at the time -> code used today
# ------------------------------------------------------------------------------------------
# CACHE_SCHEDULES keeps the code of the season (OAK through 2019, SD through 2016, STL through
# 2015); CACHE_EPA_METRICS and pbp posteam use today's code for every season. Look ratings up
# through current_team_code(): without it every home and away game of these clubs in those
# seasons finds no rating and drops out of the walk-forward table (NFL_analytics#488).
RELOCATED_TEAM_CODES <- c(OAK = "LV", SD = "LAC", STL = "LA")
current_team_code <- function(team) {
  team <- as.character(team)
  ifelse(team %in% names(RELOCATED_TEAM_CODES), unname(RELOCATED_TEAM_CODES[team]), team)
}

# ------------------------------------------------------------------------------------------
# Neutral-site games: neither forecast half gives the listed home team a home term
# ------------------------------------------------------------------------------------------
# 20 games the schedule source labels location = "Home" that were played outside the club's home
# area (NFL_analytics#498; compiled 2026-12-26, window 2002-2025). Source: the schedule's own
# stadium field, committed in docs/research/home_advantage_study_games.csv; the 2005 Saints sites
# were also checked against https://en.wikipedia.org/wiki/2005_New_Orleans_Saints_season.
# Not listed: 2010_15_CHI_MIN, moved to another stadium in the same city.
NEUTRAL_SITE_GAME_IDS <- c(
  # Chicago at Champaign, 2002 (home stadium being rebuilt)
  "2002_01_MIN_CHI", "2002_03_NO_CHI", "2002_05_GB_CHI", "2002_09_PHI_CHI",
  "2002_10_NE_CHI", "2002_12_DET_CHI", "2002_15_NYJ_CHI", "2002_17_TB_CHI",
  # New Orleans after Hurricane Katrina, 2005: East Rutherford, San Antonio (3), Baton Rouge (4)
  "2005_02_NYG_NO", "2005_04_BUF_NO", "2005_06_ATL_NO", "2005_16_DET_NO",
  "2005_08_MIA_NO", "2005_09_CHI_NO", "2005_13_TB_NO", "2005_15_CAR_NO",
  # Buffalo in Toronto, 2009-2012
  "2009_13_NYJ_BUF", "2010_09_CHI_BUF", "2011_08_WAS_BUF", "2012_15_SEA_BUF"
)

# One TRUE/FALSE per schedule row. Neutral = the schedule says so, the game is on the list above,
# or it is a Super Bowl (owner, 2026-12-27: always neutral). An unknown location is not neutral.
# A table with no `location` column gets no neutral games at all: finished studies and the running
# forward log drop that column on purpose, to keep the rule they were registered with.
neutral_site_flags <- function(games) {
  if (!"location" %in% names(games)) return(rep(FALSE, nrow(games)))
  neutral <- games$location %in% "Neutral"
  if ("game_id" %in% names(games)) neutral <- neutral | games$game_id %in% NEUTRAL_SITE_GAME_IDS
  if ("game_type" %in% names(games)) neutral <- neutral | games$game_type %in% "SB"
  neutral
}

# ------------------------------------------------------------------------------------------
# Salary-Cap Ceiling (per-club CURRENT_SEASON cap limit, $ millions)
# ------------------------------------------------------------------------------------------
# SINGLE SOURCE; do not restate this literal at a call site. Moved here 2026-10-24 (issue #46)
# out of export_web_datasets.R, where it lived as a bare, undocumented local
# `NFL_CAP_CEILING_2026 <- 301.2` inside the salary-cap payload builder - exactly the
# duplicated-constant pattern CLAUDE.md forbids and that the WNBA sibling repo's Finding C-1
# documents as a real, result-corrupting bug.
#
# Derivation / provenance: administrative league-announced figure, not estimated from
# game data. On February 27, 2026, the NFL and NFLPA officially announced the 2026
# league-wide salary cap at $301.2 million per club (up $22.0M from $279.2M in 2025):
# https://www.nfl.com/news/nfl-announces-2026-salary-cap-set-at-301-2-million-per-team
# Value 301.2 verified against the Feb 27, 2026 NFL/NFLPA cap announcement (refs #252).
#
# Why no year in the name: the cap ceiling is re-announced every league year, so a
# `NFL_CAP_CEILING_2026`-style name guarantees a stale symbol the moment CURRENT_SEASON is
# bumped (the same trap issue #46 fixed in the exporter's literal `2026` filters). The name is
# season-agnostic and the VALUE is what must be re-derived per season.
#
# ACTION REQUIRED EACH LEAGUE YEAR: when CURRENT_SEASON is bumped, update this value to the
# newly announced per-club cap and record the source and date here. A cap ceiling left at a
# prior season's number silently overstates every team's estimated_cap_space in
# web/public/data/salary_cap_profiles.json without erroring.
NFL_CAP_CEILING <- 301.2

# Minimum passing-attempt qualification floor for publishing individual QB EPA/CPOE
# in player_qb_profiles.json (matches PlayersClient's 35-attempt leaderboard threshold).
# Not a prior: QBs with >= 35 attempts in CURRENT_SEASON publish 2026 figures; else
# QBs with >= 35 attempts in 2024:CURRENT_SEASON publish career figures; else null.
NFL_QB_MIN_ATTEMPTS <- 35L

# ------------------------------------------------------------------------------------------
# Rolling Window & Modeling Hyperparameters
# ------------------------------------------------------------------------------------------
# Carried over as reasonable Phase 0 starting defaults, sport-agnostic pending real
# out-of-sample tuning against NFL data (analogous to the WNBA repo's later Phase 2 sweep -
# NOT yet performed here; a future agent should re-run an equivalent window sweep before
# relying on this number for anything high-stakes). NFL's 17-game season is far shorter than
# WNBA's 44 or NBA's 82, so a proportionally much smaller window is a reasonable starting
# placeholder, not a validated value.
ROLLING_WINDOW_SIZE <- 4
OFFSEASON_METHOD    <- "reset"  # "reset", "mean_regress", or "decay" - not yet re-benchmarked for NFL
REST_DAYS_CAP       <- 14       # NFL byes/short weeks span a wider range than WNBA's back-to-backs
N_SIMULATIONS       <- 10000

# Added per docs/SPEC_playoff_odds_table.md decision #3 (GitHub issue #11, "Playoff Odds 1" -
# first slice of the playoff-clinching probability feature, issues #11-#16). Number of Monte
# Carlo trials for the NEW full-season-to-playoff-odds simulation (the future
# playoff_odds_engine.R, issue #12): each trial simulates every remaining regular-season game
# for all 32 teams, then runs the real tiebreaker procedure (nfl_tiebreakers.R) to resolve
# seeding/playoff berths. Deliberately a SEPARATE constant from N_SIMULATIONS above, not a
# reuse of it - N_SIMULATIONS backs playoff_simulator.R's much cheaper bracket-only sim (32
# teams already seeded, single-elimination bracket draws only), whereas this constant's trials
# each do far more work (full remaining-schedule simulation + real standings/tiebreaker logic),
# so the two are independently tunable and must not be conflated even though both are "some
# number of Monte Carlo trials" (same discipline as RATING_SHRINKAGE_GAMES_K vs.
# things).
#
# EMPIRICALLY DERIVED 2026-10-05 - see tools/time_playoff_odds_engine.R (GitHub issue #16,
# "Playoff Odds 6") for the full timing/stability harness this value and its evidence below
# came from. Run against the REAL CACHE_SCHEDULES/CACHE_TEAM_RATINGS snapshot already in
# cache/ on this machine, not a synthetic benchmark.
#
# TIMING TABLE (trial count -> wall-clock seconds):
#   n=30    -> 8.54 sec   (0.2846 sec/trial)              [DIRECTLY MEASURED, this run]
#   n=50    -> 16.78 sec  (0.3356 sec/trial)               [DIRECTLY MEASURED, this run]
#   n=1000  -> 204.94 sec (run A) / 308.54 sec (run B)     [DIRECTLY MEASURED, this run -
#                                                            two full run_playoff_odds_engine()
#                                                            calls; the ~100 sec spread between
#                                                            run A and run B at the SAME n is
#                                                            itself evidence of real machine-
#                                                            load variance, not a bug]
#   n=1000  -> 362.58 sec (0.363 sec/trial)                [DIRECTLY MEASURED separately, issue
#                                                            #13's own verification run, prior
#                                                            data point - consistent order of
#                                                            magnitude with the two runs above]
#   n=200   -> ~62 sec (~1.0 min)                          [EXTRAPOLATED: avg 0.3101 sec/trial
#                                                            from the n=30/n=50 direct
#                                                            measurements x 200]
#   n=500   -> ~155 sec (~2.6 min)                         [EXTRAPOLATED, same method x 500]
#   n=2000  -> ~620 sec (~10.3 min)                        [EXTRAPOLATED, same method x 2000]
# Extrapolation is valid here because .simulate_one_season() (playoff_odds_engine.R) is a
# fresh, independent computation on every call - it re-reads both caches from disk each trial
# and keeps no shared state/memoization across trials - so per-trial cost does not change with
# trial count; only wall-clock scales linearly.
#
# STABILITY CHECK: ran run_playoff_odds_engine() twice in a row at n=1000 against the IDENTICAL
# cache snapshot (same tools/time_playoff_odds_engine.R run) and diffed playoff_prob for all 32
# NFL_TEAMS. Max abs diff across all 32 teams = 0.052 (DEN: 0.631 vs 0.579); mean abs diff =
# 0.009. TOLERANCE: +/-0.06 (6 percentage points) per team, chosen because this number is read
# by humans on Discord as a rounded percentage, not used as a precision-critical input - the
# observed 5.2-point max swing (DEN, a near-50/50 team where variance is structurally highest)
# sits inside that tolerance, and the binomial standard-error formula sqrt(p*(1-p)/n) confirms
# this is consistent with ordinary Monte Carlo noise at n=1000, not an instability: worst-case
# SE (p=0.5) = sqrt(0.25/1000) = 0.0158, so a ~2-3 SE swing on one trial pair is unsurprising;
# teams at extreme probabilities (JAX/MIA at 0.000-1.000, SEA/MIN near 0.998) showed zero or
# near-zero diff, exactly as the same formula predicts (SE shrinks toward 0 as p -> 0 or 1).
#
# DECISION: kept at 1000 (not changed from the prior starting value - re-confirmed via real
# measurement rather than kept by default without evidence). Reasoning: this stage runs once per DAILY
# run_full_pipeline.R run alongside other stages (see that file's header), so a ~3.5-5 min cost
# at n=1000 is comfortably affordable; n=2000 would roughly double that (~10 min) for a modest
# noise reduction (SE ~0.0158 -> ~0.0112, worst case) that is not needed given the n=1000
# stability check above already lands inside the stated tolerance; n=500 would roughly halve
# runtime but increase worst-case SE to ~0.0224, close enough to the observed 5.2-point max diff
# at n=1000 that halving n risks pushing real swings outside the stated tolerance rather than
# comfortably inside it. 1000 is the point in the timing table that balances both constraints.
N_SEASON_SIMULATIONS <- 1000

# Added by team_ratings_engine.R (Phase 8, task P8-A) per docs/task_assignments_phase7.md's
# "Constants note" pattern - a narrowly-scoped, documented exception (team_ratings_engine.R does
# not own config.R; it owns only this one new constant). Controls how heavily a team's blended
# power rating leans on its prior-season final rating vs. its real current-season EPA, via
# weight = games_played / (games_played + RATING_SHRINKAGE_GAMES_K).
#
# EMPIRICALLY BACKTESTED 2026-09-17 - see tools/backtest_shrinkage_optimizer.R (walk-forward,
# out-of-sample; each game's rating built only from EPA data strictly before that game's week -
# no lookahead) and cache/phase8_constant_backtest.rds for the full run. Objective: minimize
# Brier score of home_win_prob vs. real game outcomes, seasons 2003-2025 (n=5,548 games),
# optimized via stats::optimize() (golden-section search, not a grid search) over K in [0.1, 30].
#   Optimizer result: K = 3.56 -> Brier = 0.245643
#   Prior starting heuristic (K = 4): Brier = 0.245698 (already within 0.00006 of optimal)
#   Naive baseline K->Inf (pure prior-season rating, never shrinks toward current form): Brier = 0.290935
#   Naive baseline K->0   (pure current-season rating, no shrinkage at all):             Brier = 0.255067
# The starting K=4 heuristic turned out to be nearly optimal - kept at the backtested value
# (rounded to 1 decimal place, not the raw optimizer float, since the objective surface is
# essentially flat near the optimum and a 2-sig-fig value is more honest about precision than a
# spurious 3.56). Re-run the backtest script whenever CACHE_EPA_METRICS gains a new completed
# season and update this value/comment if the recommendation shifts materially.
RATING_SHRINKAGE_GAMES_K <- 3.6

# HISTORICAL / SUPERSEDED (Issue #137, 2026-11-11): market_odds_engine.R was deleted as part of
# the zero-betting-data removal (Phase 1, Issue #13) and is not called anywhere in
# run_full_pipeline.R's DAG. Neither constant documented below is read by any live code path -
# there is no `MARKET_BLEND_WEIGHT <-` (or equivalent) assignment anywhere in this file. The two
# comment blocks that follow are kept only for their empirical-derivation research value (real
# backtests run against real historical closing lines); do not mistake them for live
# configuration. The real, live ensemble (team_ratings_engine.R) is a pure endogenous blend -
# 50% Ridge-Massey margin + 50% Elo margin (100% Ridge when Elo is unavailable) - with no market
# term of any kind.
#
# Added by market_odds_engine.R (Phase 8, task P8-B) per docs/task_assignments_phase7.md's
# "Constants note" pattern - a narrowly-scoped, documented exception (market_odds_engine.R does
# not own config.R; it owns only this one new constant). Distinct from RATING_SHRINKAGE_GAMES_K
# above - that constant shapes the rating BLEND (prior-season vs. current-season weighting);
# this one gates STAKING only (whether a real bankroll recommendation is ever issued for a game),
# and the two must not be conflated into a single constant even though both are "some number of
# games" (per the Constraints section of docs/task_assignments_phase7.md). When either team in a
# market_odds_engine.R forces Bankroll_Rec to 0 and marks the row's Status as an insufficient-
# sample flag, regardless of how large the model's computed EV looks - a well-calibrated model
# still should not drive a real stake off 1-2 games of noisy current-season data.
#
# EMPIRICALLY BACKTESTED 2026-09-17 - see tools/backtest_shrinkage_optimizer.R and
# cache/phase8_constant_backtest.rds for the full run. Objective: maximize the Sharpe ratio
# (mean / sd of per-bet pct return) of a real quarter-Kelly staking simulation, RATING_
# SHRINKAGE_GAMES_K applied, run against REAL historical Vegas closing moneylines already
# present in CACHE_SCHEDULES (seasons 2010-2025 only - reliable moneyline coverage; sparse/
# absent 2002-2009, excluded), n=4,009 games with real odds, optimized via stats::optimize()
# (golden-section search, not a grid search) over the threshold in [0, 12].
#   Optimizer result: tau=9  -> n_bets=1,749  Sharpe=-0.0119  cumulative pct return = -62.9%
#   Prior starting heuristic (tau=3): n_bets=3,088  Sharpe=-0.0296  cumulative pct return = -270.6%
#   No gate at all (tau=0):           n_bets=3,755  Sharpe=-0.0134  cumulative pct return = -152.0%
#
# IMPORTANT - READ BEFORE STAKING REAL MONEY: Sharpe is NEGATIVE at every threshold tested,
# including tau=9. This backtest does NOT show a profitable staking strategy at any gate value -
# it only shows that gating out low-sample-size games meaningfully reduces the model's historical
# losses against real closing lines (tau=9 loses ~4x less cumulative % than tau=3, and ~2.4x less
# than no gate). Raising this constant to 9 is the empirically-best MITIGATION found among the
# options tested, not a validated edge. The underlying rating model (EPA-differential power
# rating, see team_ratings_engine.R) has not been shown to beat the closing line historically -
# that is a modeling problem this constant cannot fix, and real-money staking should stay paused
# (per docs/HANDOFF.md Known Issue #5) until a model revision is separately backtested to
# real, positive Sharpe against closing lines, not just re-tuned on this one threshold.

# Added by team_ratings_engine.R (Phase 9/model-quality remediation, "Phase 1" of
# docs/HANDOFF.md's post-backtest roadmap) - a narrowly-scoped, documented exception
# (team_ratings_engine.R does not own config.R; it owns only these two new constants).
# Weight given to devigged historical market probability when blended with the EPA
# directly (market_odds_engine.R's consumption contract - "home_win_prob is the sole model-
# probability source" - is unchanged; the blend happens upstream, not in that file).
#
# EMPIRICALLY DERIVED 2026-09-17 - see tools/derive_market_blend_weight.R and
# cache/market_blend_weight_derivation.rds for the full run. (That script was later removed
# and the .rds is no longer committed, NFL_analytics#450: the figures in this comment are the
# record; the file itself is only in git history.) Walk-forward, out-of-sample,
# optimized via stats::optimize() (golden-section search, not a grid search) minimizing Brier
# score, seasons 2010-2025 (n=4,009 games) - restricted to this window because real historical
# closing moneylines only exist in CACHE_SCHEDULES from 2010 onward (unlike RATING_SHRINKAGE_
# GAMES_K/QB_INJURY_RATING_PENALTY_PTS's full 2003-2025 window - do not silently widen this
# constant's derivation window without a real historical odds source for 2003-2009).
#   Model only  (w=0): Brier = 0.243271
#   Market only (w=1): Brier = 0.210505
#   Optimizer result:  w=0.969 -> Brier = 0.210472
# The optimizer found the market alone (w~0.97) is very close to optimal - consistent with the
# sports-forecasting literature (Wunderlich & Memmert 2018, PLOS ONE) finding the market is
# close to a "sufficient statistic" once it's in a blend. This means the EPA model contributes
# very little on top of the market by itself - see QB_INJURY_RATING_PENALTY_PTS below for the
# piece expected to carry genuine incremental signal instead of re-deriving what the market
# already prices.
#
# RE-CHECKED AGAINST A SHARPE OBJECTIVE 2026-09-17 (tools/derive_market_blend_weight_sharpe.R) -
# this constant was only ever optimized for Brier/calibration, never for staking profitability,
# and this session's Phase 4/5 findings (situational EPA, Kalman state-space) both showed Brier
# improvements can come with Sharpe REGRESSIONS - so the question was worth asking directly
# against the deployed ensemble_ridge_elo formula and its real staking gates
# ENTIRE [0, 1] weight grid (walk-forward, 2010-2025, n=4,009 games with real moneylines) -
# roughly -0.05 to -0.06 for w in [0, 0.9], degrading further as w -> 1 (n=0 bets at w=1.00 - a
# model identical to the market has no edge over its own devigged price, so no positive-EV bet
# is ever found). The Sharpe-optimal weight (w=0.748, Sharpe=-0.0506, n=1,197 bets) is a real but
# modest per-bet improvement over w=0.97's Sharpe=-0.0909, but it comes from staking on ~25x more
# games - LOWERING the weight would mean much larger ABSOLUTE cumulative losses (-80% vs. -0.6%
# over this window), not a fix. NOT changed as a result of this check: w=0.97's very thin bet
# volume is arguably the safer property given no real edge exists at any weight, not a flaw to
# correct. Real-money staking should stay paused regardless (Known Issue #4).

# QB-injury/backup-starter rating adjustment: rating points subtracted from a team's power
# rating (added to its opponent's relative margin) when tools/qb_injury_features.R's real,
# no-lookahead depth-chart data shows a backup QB started that week instead of the team's own
# "primary" QB (as of that week). See tools/qb_injury_features.R's header for why this needed
# no nflreadr::load_ff_playerids() crosswalk (depth charts are already gsis_id-keyed, same as
# CACHE_ROSTERS/CACHE_INJURY_DATA - no ID-scheme mixing to reconcile at this join point,
# verified live rather than assumed).
#
# EMPIRICALLY DERIVED 2026-09-17 - see tools/derive_qb_injury_penalty.R and
# cache/qb_injury_penalty_derivation.rds for the full run. Walk-forward, out-of-sample,
# optimized via stats::optimize() (golden-section search, not a grid search) minimizing Brier
# score, seasons 2003-2025 (n=5,548 games; 774 home-team and 777 away-team backup-QB games;
# 499 games had an unknown backup-QB flag and received zero adjustment rather than a guess).
#   No adjustment (penalty=0):        Brier = 0.245644
#   Optimizer result: penalty=1.56 pts -> Brier = 0.245437
QB_INJURY_RATING_PENALTY_PTS <- 1.6

# Data-quality limits for the depth-chart reader in tools/qb_injury_features.R (NFL_analytics#489).
# Not model settings: they decide when a chart is too old or too much is missing. The age limit also
# applies to live forecasts (#490): a team without a recent chart gets no quarterback adjustment.
# - A dated snapshot older than this at kickoff cannot stand in for the week. In the 2025 file the
#   snapshot used was 6 to 19 hours old for all 544 regular-season team-weeks (checked 2026-12-26).
QB_DEPTH_SNAPSHOT_MAX_AGE_DAYS <- 7
# - Stop when a season has a starter for less than this share of its scheduled team-weeks.
#   A judgement call: the thinnest season of 2002-2025 is 2013 at 97.3% (498 of 512), and 2025
#   has all 544 (checked 2026-12-26).
QB_DEPTH_MIN_COVERAGE <- 0.95

# What a live forecast does when this season's depth chart is empty or cannot be read (NFL_analytics#491):
# - "hold_back": no quarterback adjustment for any team in that run. What the code did before the setting.
# - "reuse_last_good": use the last chart that could be read (CACHE_QB_DEPTH_LAST_GOOD). The age limit
#   above still applies; past it, or without a saved chart, the adjustment is held back.
# Either way the run logs a warning that says which one happened. Owner's choice, 2026-12-30: reuse.
QB_DEPTH_CHART_UNAVAILABLE_ACTION <- "reuse_last_good"
stopifnot(QB_DEPTH_CHART_UNAVAILABLE_ACTION %in% c("hold_back", "reuse_last_good"))

# Added by tools/elo_model.R (Phase 3, model-quality remediation) - a narrowly-scoped,
# documented exception (tools/elo_model.R does not own config.R; it owns only this one
# constant plus three literature-reference constants kept LOCAL to that file - see its own
# header for why ELO_HCA_POINTS/ELO_MOV_C/ELO_POINTS_PER_MARGIN_PT are NOT here: they are
# taken directly from FiveThirtyEight's public NFL Elo methodology rather than independently
# re-derived, a deliberate, documented deviation from this file's usual derive-everything
# convention, not an oversight). ELO_K_FACTOR controls how sharply a team's Elo rating moves
# after each game (rating_shift = K * mov_multiplier * (actual_outcome - predicted_prob)).
#
# EMPIRICALLY DERIVED 2026-09-17 - see tools/derive_elo_k.R and cache/elo_k_derivation.rds.
# Walk-forward, out-of-sample (Elo's own sequential game-by-game updates make this
# automatically no-lookahead - each game's prediction only ever uses ratings as they stood
# strictly before that game), optimized via stats::optimize() (golden-section search, not a
# grid search) minimizing Brier score, seasons 2003-2025 (2002 = Elo's own "burn-in" season,
# every team starts at ELO_INITIAL_RATING with no real history yet - not scored, same role
# 2002 already plays for RATING_SHRINKAGE_GAMES_K's prior-season fallback).
#   Optimizer result: K=28.31 -> Brier = 0.220483
# For comparison: this Elo candidate (with tools/elo_model.R's fatigue-as-additive-margin
# covariate folded in) scored BETTER than both the original baseline (Brier 0.2456) and the
# Phase 2 ridge candidate ALONE (Brier 0.2317) on this same metric, using no market data at
# all - see tools/model_backtest_harness.R's comparison table for the full picture including
# how it stacks against the market-blended candidates.
ELO_K_FACTOR <- 28

# Added by market_odds_engine.R (model-quality remediation, investigation of docs/HANDOFF.md
# Known Issue #5) - a narrowly-scoped, documented exception (market_odds_engine.R does not own
# config.R; it owns only this one new constant). Caps staking to bets whose decimal odds on the
# picked side are <= this value - i.e. gates OUT long-shot underdog prices beyond this point,
# regardless of how large the model's computed EV looks for them.
#
# ROOT CAUSE this mitigates (see tools/investigate_ev_clustering.R's output, run 2026-09-17):
# of model_prob to the SAME game's own devigged market probability used to derive decimal_odds
# here, apparent EV is driven almost entirely by the model's remaining 3% disagreement with the
# market - a roughly fixed absolute probability delta. decimal_odds scales inversely with market
# probability, so that same fixed delta produces a small EV% at short (favorite) odds and an
# explosive EV% at long (underdog) odds - an artifact of the EV formula's odds-scaling, not
# genuine model skill. Confirmed empirically against the production ensemble_ridge_elo formula:
# 100% (124/124, pre-fix run) of Kelly-positive bets were on the underdog side, and mean EV%
# was strictly DECREASING as model probability rose (2.26% in the [0,0.1] bin down to 0.46% in
# the (0.4,0.5] bin) - the "edge" gets larger, not smaller, the longer the odds, concentrated in
# exactly the noisiest games (backup QBs, rested starters, clinched-playoff-seed week-17 games -
# 29% of all Kelly-positive bets fell in week 17 alone in that same run).
#
# NOTE ON REPRODUCIBILITY: tools/ridge_massey_model.R's cv.glmnet() call had no fixed seed
# before this same investigation found and fixed it (see that file's own comment) - CV-fold
# randomness alone swung n_bets 124 -> 56 and Sharpe -0.08 -> -0.15 between two runs of the
# IDENTICAL formula/data. This constant's derivation below was run only after that fix, so its
# figures are reproducible run-to-run (re-verified twice, both giving n=56, Sharpe=-0.1461 at
# no cap) - but this means any EARLIER Brier/Sharpe figure in docs/HANDOFF.md that used the
# ridge model (ridge_only/ridge_phase1_combined/ensemble_ridge_elo) was computed under the old
# non-deterministic behavior and should be re-verified, not assumed exact, before being cited.
#
# EMPIRICALLY BACKTESTED 2026-09-17 - see tools/derive_longshot_odds_cap.R and
# cache/longshot_odds_cap_derivation.rds. (That script was later removed and the .rds is
# no longer committed, NFL_analytics#450: the figures in this comment are the record; the
# file itself is only in git history.) Walk-forward, out-of-sample, quarter-Kelly staking
# applied, production ensemble_ridge_elo formula, seasons 2010-2025 (same window as
# n=56 Kelly-positive bets at this staking gate before any odds cap, optimized via
# stats::optimize() (golden-section search, not a grid search) maximizing Sharpe over the cap
# in [1.5, 15] decimal odds.
#   No cap (tau=9 gate only, current production behavior): n=56  Sharpe=-0.1461  cum%=-1.1%
#   Optimizer result: cap=9.68 -> n=48  Sharpe=-0.0809  cum%=-0.6%
#   Grid reference (see the derivation script's own printed table): Sharpe is NEGATIVE at
#   every cap tested from 3.5 to 15 except a thin, low-n (n=13) local bump at cap=4.0
#   (Sharpe=+0.0069) that is not distinguishable from noise at that sample size.
#
# IMPORTANT - READ BEFORE STAKING REAL MONEY: same honesty discipline as
# MITIGATION (removes the odds range where the EV formula's own artifact concentrates,
# roughly halving cumulative loss vs. no cap) not a validated edge. Real-money staking should
# stay paused (docs/HANDOFF.md Known Issue #4) regardless of this constant's value.

# ------------------------------------------------------------------------------------------
# Situational EPA Feature Thresholds (Phase 4 model-quality remediation: situational-feature
# engineering, docs/HANDOFF.md's "situational EPA splits" roadmap item)
# ------------------------------------------------------------------------------------------
# NOT locally derived/backtested from this repo's own data - these are standard, widely-cited
# sabermetric convention thresholds (same status as team_ratings_engine.R's own
# .PYTHAGOREAN_EXPONENT <- 2.37: carried over from public research as a reasonable starting
# definition, not tuned against this repo's outcomes). A future agent revisiting Phase 4/5
# should treat these as candidates to sweep/validate, not settled values.
#   - RED_ZONE_YARDLINE_MAX: nflverse's own `yardline_100` is always measured as "yards to the
#     opponent's end zone" regardless of possession side, so `yardline_100 <= 20` is the
#     league's own standard red-zone definition (no ambiguity/derivation needed here, unlike
#     the two below).
#   - EXPLOSIVE_PASS_YARDS / EXPLOSIVE_RUSH_YARDS: the common nflfastR-community explosive-play
#     convention (10+ yard rush, 15+ yard pass) - see e.g. rbsdm.com/stats and widely-used EPA
#     write-ups; not the only convention in public use, but the most common one.
#   - MONEY_DOWN_MIN: down >= 3 (3rd/4th down), the standard "passing down" / conversion-
#     pressure split used throughout public NFL analytics.
#   - GARBAGE_TIME_ABS_SCORE_DIFF: |score_differential| > 16 in the 4th quarter (or OT) is a
#     common nflfastR-community garbage-time heuristic; used here only to EXCLUDE plays from
#     situational EPA/PROE aggregates, never to drop plays from the base off_epa_per_play/
#     def_epa_per_play_allowed aggregates in epa_metrics_engine.R (those stay full-game, matching
#     their existing validated behavior - narrowing scope only for the new situational columns).
RED_ZONE_YARDLINE_MAX      <- 20
EXPLOSIVE_PASS_YARDS       <- 15
EXPLOSIVE_RUSH_YARDS       <- 10
MONEY_DOWN_MIN             <- 3
GARBAGE_TIME_ABS_SCORE_DIFF <- 16

# Single source of truth for the situational rolling-column NAMES epa_metrics_engine.R computes
# (CACHE_EPA_METRICS) and tools/backtest_common.R's build_week_snapshot()/build_walkforward_
# games() carry through into the walk-forward game table - avoids the two files' column lists
# silently drifting apart (this repo's CLAUDE.md constants-drift lesson applied to a column-name
# list, not just a numeric literal).
SITUATIONAL_EPA_ROLL_COLS <- c(
  "off_epa_early_down_roll", "off_success_early_down_roll",
  "off_epa_money_down_roll", "off_success_money_down_roll",
  "off_redzone_success_rate_roll", "off_explosive_rate_roll", "off_proe_roll",
  "def_epa_early_down_allowed_roll", "def_success_early_down_allowed_roll",
  "def_epa_money_down_allowed_roll", "def_success_money_down_allowed_roll",
  "def_redzone_success_rate_allowed_roll", "def_explosive_rate_allowed_roll", "def_proe_allowed_roll"
)

# ------------------------------------------------------------------------------------------
# Kalman State-Space Model Hyperparameters (Phase 5, model-quality remediation)
# ------------------------------------------------------------------------------------------
# EMPIRICALLY DERIVED - see tools/derive_kalman_params.R (stats::optim(), method = "L-BFGS-B",
# box-constrained joint search over all four params, walk-forward Brier minimization - same
# discipline as ELO_K_FACTOR's tools/derive_elo_k.R, generalized from one parameter to four).
# Derivation run 2026-09-17 against real CACHE_SCHEDULES data, seasons 2002-2025 (2002 burn-in,
# scored 2003-2025, n=6,499 games): Brier at optimum = 0.2202 (vs. 0.2225 at literature-informed
# starting values - KALMAN_INITIAL_VARIANCE/KALMAN_OBSERVATION_VARIANCE started near
# NFL_MARGIN_SIGMA^2, KALMAN_SEASON_CARRYOVER started at ELO_SEASON_CARRYOVER's 2/3 literature
# value, KALMAN_PROCESS_VARIANCE started at a small placeholder - see that script's header for
# the full starting-value rationale). See tools/kalman_state_space_model.R's header for what
# each parameter means (initial/process/observation variance of the per-team Gaussian random
# walk, and the season-boundary carryover fraction).
KALMAN_INITIAL_VARIANCE     <- 213.1376
KALMAN_PROCESS_VARIANCE     <- 0.5596
KALMAN_OBSERVATION_VARIANCE <- 149.6345
KALMAN_SEASON_CARRYOVER     <- 0.7169

# ------------------------------------------------------------------------------------------
# Cache Filepaths
# ------------------------------------------------------------------------------------------
CACHE_PBP             <- file.path(CACHE_DIR, "pbp_cache.rds")
CACHE_SCHEDULES       <- file.path(CACHE_DIR, "schedules_cache.rds")
CACHE_ROSTERS         <- file.path(CACHE_DIR, "rosters_cache.rds")
CACHE_INJURY_DATA     <- file.path(CACHE_DIR, "injury_data_cache.rds")
# First-listed quarterbacks from the last depth chart that could be read; a fetched table, never committed.
CACHE_QB_DEPTH_LAST_GOOD <- file.path(CACHE_DIR, "qb_depth_chart_last_good.rds")
CACHE_PARTICIPATION   <- file.path(CACHE_DIR, "participation_cache.rds")
# Added for Issue #104 (Phase 1 Tier 1a - game details builder and box score ingest)
CACHE_TEAM_STATS      <- file.path(CACHE_DIR, "team_stats_cache.rds")
CACHE_PLAYER_STATS    <- file.path(CACHE_DIR, "player_stats_cache.rds")
CACHE_SNAP_COUNTS     <- file.path(CACHE_DIR, "snap_counts_cache.rds")
# Added by tools/participation_features.R (Known Issue #7 pickup, 2026-09-17) - a
# tools/-only, backtest-only historical feature pipeline, deliberately NOT part of
# run_full_pipeline.R's DAG. See that file's header for why: nflreadr::load_participation()
# is 2016+ only and, per this repo's earlier live verification (CLAUDE.md / docs/
# NFL_REPLICATION_PLAN.md), 2023+ data is FTN-sourced and released only AFTER the current
# season's postseason completes - LIVE-RE-VERIFIED 2026-09-17: load_participation(seasons=2026)
# returns a real 404 (0 rows) against the current in-progress season, confirming this is a hard
# data-availability wall, not a stale claim. CACHE_PARTICIPATION_FEATURES is the derived
# per-team-per-game rolling table (personnel/box-count/pressure features), analogous to
# CACHE_EPA_METRICS but for a fundamentally backtest-only, never-live-usable feature set.
# The file is not committed (NFL_analytics#450): build it with tools/participation_features.R
# before running tools/model_backtest_harness.R, which stops when it is missing.
CACHE_PARTICIPATION_FEATURES <- file.path(CACHE_DIR, "participation_features.rds")
PARTICIPATION_MIN_SEASON <- 2016L  # nflreadr::load_participation()'s own hard floor, verified live
CACHE_NEXTGEN_STATS   <- file.path(CACHE_DIR, "nextgen_stats_cache.rds")
# /dna (build_player_dna_dataset.R, front-office NFL_analytics #78/#79): current-season-only
# inputs, selected by EXACT filename built from CURRENT_SEASON (never a glob, never another
# season). The builder may download exactly this season via nflreadr when a file is missing.
# nfl_pbp_<season>.rds is the same file build_clutch_dataset.R saves for CURRENT_SEASON.
CACHE_DNA_PBP           <- file.path(CACHE_DIR, sprintf("nfl_pbp_%d.rds", CURRENT_SEASON))
CACHE_DNA_PLAYER_STATS  <- file.path(CACHE_DIR, sprintf("nfl_player_stats_%d.rds", CURRENT_SEASON))
CACHE_DNA_SCHEDULES     <- file.path(CACHE_DIR, sprintf("nfl_schedules_%d.rds", CURRENT_SEASON))
CACHE_DNA_NGS_PASSING   <- file.path(CACHE_DIR, sprintf("nfl_ngs_passing_%d.rds", CURRENT_SEASON))
CACHE_DNA_NGS_RUSHING   <- file.path(CACHE_DIR, sprintf("nfl_ngs_rushing_%d.rds", CURRENT_SEASON))
CACHE_PLAYER_DNA_PROFILES <- file.path(CACHE_DIR, "player_dna_profiles.rds")
# /coaching (build_coaching_dataset.R, NFL_analytics#171): nflverse schedules from 1999 (the first
# season nflverse covers) through CURRENT_SEASON, saved by the builder so the offline tests can
# check the published head coaches against the schedule. Gitignored via cache/nfl_schedules_*.rds.
CACHE_COACHING_SCHEDULES <- file.path(CACHE_DIR, sprintf("nfl_schedules_coaching_1999_%d.rds", CURRENT_SEASON))
# /dna null / comparison thresholds (documented in build_player_dna_dataset.R's header). Each
# player has 5 skill dimensions: overallRating needs at least DNA_MIN_DIMS_OVERALL non-null
# dimensions; two players are compared only on dimensions both have, and only when at least
# DNA_MIN_SHARED_DIMS are shared. Each player gets the top DNA_PEER_COUNT peers.
DNA_MIN_DIMS_OVERALL <- 3L
DNA_MIN_SHARED_DIMS  <- 4L
DNA_PEER_COUNT       <- 5L
CACHE_PLAYER_PROPS    <- file.path(CACHE_DIR, "latest_player_props.rds")
# Added by player_id_crosswalk.R's load_player_id_crosswalk() (cross-source NFL player-ID
# crosswalk, nflreadr::load_ff_playerids() - see that file's header for the live-verified
# schema/quirks). A narrow documented exception, same pattern as CACHE_EPA_METRICS etc. below
# (player_id_crosswalk.R does not own config.R; it owns only this one constant).
CACHE_PLAYER_ID_CROSSWALK <- file.path(CACHE_DIR, "player_id_crosswalk.rds")
# Added by epa_metrics_engine.R (Phase 2, task P2-A) per docs/task_assignments_phase2.md's
# "Constants note" - a narrowly-scoped, documented exception to that script's single-file
# ownership (epa_metrics_engine.R does not own config.R; it owns only this one new constant).
CACHE_EPA_METRICS     <- file.path(CACHE_DIR, "team_epa_metrics.rds")
# Added by team_ratings_engine.R (Phase 2, task P2-B) per docs/task_assignments_phase2.md's
# "Constants note" - same narrowly-scoped, documented exception pattern as CACHE_EPA_METRICS
# above (team_ratings_engine.R does not own config.R; it owns only these two new constants).
CACHE_TEAM_RATINGS        <- file.path(CACHE_DIR, "team_ratings.rds")
CACHE_PROJECTED_MATCHUPS  <- file.path(CACHE_DIR, "projected_matchups.rds")
# Added by fatigue_engine.R (Phase 3, task P3-A) per docs/task_assignments_phase2.md's
# "Constants note" pattern - same narrowly-scoped, documented exception as CACHE_EPA_METRICS /
# CACHE_TEAM_RATINGS above (fatigue_engine.R does not own config.R; it owns only this constant).
CACHE_FATIGUE_METRICS <- file.path(CACHE_DIR, "fatigue_metrics.rds")
# Added by playoff_simulator.R (Phase 4, task P4-A) per docs/task_assignments_phase3.md's
# "Constants note" pattern - same narrowly-scoped, documented exception as CACHE_EPA_METRICS /
# CACHE_TEAM_RATINGS / CACHE_FATIGUE_METRICS above (playoff_simulator.R does not own config.R;
# it owns only this constant and NFL_DIVISIONS above).
CACHE_PLAYOFF_SIMULATION <- file.path(CACHE_DIR, "playoff_simulation.rds")
# Added by risk_management_engine.R (Phase 5, task P5-A) per docs/task_assignments_phase4.md's
# "Constants note" pattern - same narrowly-scoped, documented exception as CACHE_EPA_METRICS /
# CACHE_TEAM_RATINGS / CACHE_FATIGUE_METRICS / CACHE_PLAYOFF_SIMULATION above
# (risk_management_engine.R does not own config.R; it owns only this one new constant).
CACHE_RISK_STATE <- file.path(CACHE_DIR, "risk_state.rds")
# Added by market_odds_engine.R (Phase 6, task P6-A) per docs/task_assignments_phase5.md's
# "Constants note" pattern - same narrowly-scoped, documented exception as CACHE_EPA_METRICS /
# CACHE_TEAM_RATINGS / CACHE_FATIGUE_METRICS / CACHE_PLAYOFF_SIMULATION / CACHE_RISK_STATE above
# (market_odds_engine.R does not own config.R; it owns only these two new constants).
# Added by bet_tracker.r (model-quality remediation, Known Issue #2) - a narrowly-scoped,
# documented exception (bet_tracker.r does not own config.R; it owns only this one new
# constant). Per risk_management_engine.R's own header comment (written when it was built,
# before a real ledger existed): "the placeholder path ... should become a real
# that promised follow-through, not a new decision. risk_management_engine.R's
# load_real_ledger()/run_risk_management() now read this constant instead of a literal
# "cache/betting_ledger.rds" string.
# Added per docs/SPEC_accuracy_trajectory_monitoring.md decision #6 (GitHub issue #4,
# "Accuracy Tracker 2") - prep infrastructure for the future accuracy_tracker.R pipeline stage
# (issue #5) and its grading logic (issue #2's grade_walkforward_games()). A narrowly-scoped,
# init/append helpers in tools/backtest_common.R do not own config.R; they own only this one
# new constant).
#
# Purpose: persisted season-to-date accuracy history across runs of accuracy_tracker.R, so the
# model's prediction accuracy trajectory can be posted to Discord and inspected over time
# (unlike tools/weekly_accuracy_report.R's CACHE_WEEKLY_ACCURACY_REPORT-style caches, which
# overwrite in place on every run with no history). Per decision #5, one row is appended per
# *run that detects newly-completed/graded games* (not one row per NFL week) - a run that finds
# nothing new graded since the last row is a no-op and appends nothing.
#
# Row schema (one row per data.frame row, `newly_graded_games` a list-column holding a
# data.frame of that run's newly-graded games - usually 1 row, but >1 when multiple games
# complete between runs, e.g. a full Sunday slate graded in one pass):
#   run_timestamp      <POSIXct> - wall-clock time this row was appended (Sys.time())
#   season             <integer> - NFL season these games belong to (CURRENT_SEASON)
#   newly_graded_games <list>    - one data.frame per row, columns:
#       game_id              <character> - nflverse game_id, joins back to CACHE_SCHEDULES
#       matchup              <character> - "AWAY @ HOME" display string
#       predicted_winner     <character> - team abbreviation the model favored pre-game
#       actual_winner        <character> - team abbreviation that actually won
#       correct              <logical>   - predicted_winner == actual_winner (both this and
#                                          actual_winner are NA for a tied game, #460)
#       predicted_win_prob   <numeric>   - model's pre-game home_win_prob (or winner-side prob)
#   overall_accuracy   <numeric> - cumulative season-to-date accuracy across ALL graded games
#                                  for `season` as of this run (not just newly_graded_games)
#   overall_brier      <numeric> - cumulative season-to-date Brier score, same scope as above
#   overall_logloss    <numeric> - cumulative season-to-date log-loss, same scope as above
#   n_games_graded     <integer> - total count of games underlying the three cumulative metrics
#                                  above (grade_walkforward_games()'s n_graded for `season`, as
#                                  of this run). Tied games are left out (#460).
#   ties_left_out      <character> - game_keys of the season's ties so far, joined by ";"
#   tie_correction     <character> - NA, or how a row from before the tie rule was corrected
#                                  (see tools/accuracy_history_ties.R)
# This shape is designed to hold whatever issue #2's grade_walkforward_games() eventually
# returns (documented there as list(per_game, by_week, overall_accuracy, overall_brier,
# overall_logloss)) without needing a schema change once that function exists.
CACHE_ACCURACY_HISTORY <- file.path(CACHE_DIR, "accuracy_history.rds")

# Added per NFL Matchup Game Detail Plan v2 (Section 5.2 & 5.3, Issue #111 / 2-2).
# Persisted unplayed game forecasts, points waterfall step values, ridge coefficients,
# sigma, and entering power ratings before kickoff, ensuring logged pregame rows are immutable.
CACHE_PREDICTION_ACCURACY_LOG <- file.path(CACHE_DIR, "prediction_accuracy_log.rds")

# Added per NFL Matchup Game Detail Plan v2 (Section 5.4, Issue #113 / 2-4).
# Secondary XGBoost feature fusion model and per-game TreeSHAP explanations.
CACHE_XGBOOST_MODEL <- file.path(CACHE_DIR, "xgboost_shap_model.rds")
CACHE_XGBOOST_SHAP  <- file.path(CACHE_DIR, "xgboost_game_shap_2026.rds")
# Added per docs/SPEC_playoff_odds_table.md decision #5 (GitHub issue #11, "Playoff Odds 1" -
# first slice of the playoff-clinching probability feature, issues #11-#16) - prep
# infrastructure for the future playoff_odds_engine.R pipeline stage (issue #12). A narrowly-
# scoped, documented exception, same pattern as CACHE_EPA_METRICS / CACHE_PLAYOFF_SIMULATION /
# CACHE_ACCURACY_HISTORY above (playoff_odds_engine.R does not own config.R; it will own only
# this one new constant once it exists).
#
# Purpose: persisted output of the new N_SEASON_SIMULATIONS-trial full-season Monte Carlo
# simulation - per-team playoff-clinching/seeding probabilities, distinct from
# CACHE_PLAYOFF_SIMULATION above (that cache holds playoff_simulator.R's cheaper bracket-only
# sim output, seeded teams only; this one will hold the heavier regular-season-to-playoff-odds
# sim's output, computed for all 32 teams including those not yet clinched/eliminated).
# Row schema is not yet defined - that is left to issue #12 (playoff_odds_engine.R itself),
# not decided here; this slice only reserves the constant/filepath so later issues in the
# chain can reference CACHE_PLAYOFF_ODDS from the start rather than hardcoding a path string.
CACHE_PLAYOFF_ODDS <- file.path(CACHE_DIR, "playoff_odds.rds")

# Added per docs/task_assignments_phase8.md Wave 0 (Phase 9 visualization-GIF build, GitHub
# issues #18/#19). Narrowly-scoped documented exceptions, same pattern as CACHE_PLAYOFF_ODDS
# above: tools/playoff_odds_history_backfill.R and tools/turnover_margin_history.R each own
# exactly one of these constants' producing script, not config.R itself.
#
# CACHE_PLAYOFF_ODDS_HISTORY: one row per (week, team) - columns week, team,
# division_win_prob, playoff_prob, bye_prob. Same per-team fields CACHE_PLAYOFF_ODDS already
# produces for "now", snapshotted across every historical week instead of just the latest.
CACHE_PLAYOFF_ODDS_HISTORY <- file.path(CACHE_DIR, "playoff_odds_history.rds")
# CACHE_PLAYOFF_ODDS_HISTORY_META: gitignored sidecar JSON ({season, max_week, built_at}) naming
# the season CACHE_PLAYOFF_ODDS_HISTORY was built for (#194). Missing or a different season
# than CURRENT_SEASON -> tools/playoff_odds_history_backfill.R rebuilds every week.
CACHE_PLAYOFF_ODDS_HISTORY_META <- file.path(CACHE_DIR, "playoff_odds_history_meta.json")
# CACHE_TURNOVER_HISTORY: one row per (week, team) - columns week, team, takeaways,
# giveaways, turnover_margin, cumulative_margin. No turnover data existed anywhere in this
# repo's caches before this phase (issue #19).
CACHE_TURNOVER_HISTORY <- file.path(CACHE_DIR, "turnover_margin_history.rds")

# ------------------------------------------------------------------------------------------
# Web application export paths (web/public/...)
# ------------------------------------------------------------------------------------------
# Added by export_web_datasets.R when it was promoted from a detached tools/ one-off into a
# real terminal stage of run_full_pipeline.R's DAG. A narrowly-scoped, documented exception to
# that script's single-file ownership, exactly the pattern CACHE_EPA_METRICS /
# CACHE_TEAM_RATINGS / CACHE_PLAYOFF_ODDS above already follow (export_web_datasets.R does not
# own config.R; it owns only these constants).
#
# Why these live here at all: the exporter previously hardcoded
#   PROJECT_ROOT <- "<absolute path of the author's main checkout>"; setwd(PROJECT_ROOT)
# and then rebuilt its own file.path(PROJECT_ROOT, "web", "public", "data") literals at the
# call site. That is the exact class of duplicated-constant drift CLAUDE.md forbids (sibling
# WNBA repo Finding C-1: a hardcoded home-court-advantage constant silently diverged from
# config.R's value), and the absolute PROJECT_ROOT additionally made the script unrunnable
# from any other checkout - including a git worktree. Paths are therefore RELATIVE here, same
# as CACHE_DIR above, because every script in this flat repo is run with the repo root as the
# working directory (run_full_pipeline.R's run_stage() source()s siblings by bare filename).
#
# WEB_DATA_FILES is the list of published datasets the daily pipeline regenerates on every
# run. tools/publish_web.R checks each one (Assertion A: mtime after run start; Assertion F:
# embedded `generated_at` at or after run start), so a member that is not refreshed blocks the
# publish. run_full_pipeline.R declares each of these files as the output of exactly one stage,
# the one that writes it (tests/test_stage_outputs.R).
#
# WEB_JSON_COACHING_PROFILES is a member since NFL_analytics#171. coaching_profiles.json used
# to be a hand-typed file the exporter republished verbatim; it is now written on every run by
# build_coaching_dataset.R (Stage 14.4), measured from nflverse data, with `generated_at` as
# its first key. The exporter no longer touches it.
#
# Caveat that applies to one file that IS listed: salary_cap_profiles.json is normally
# derived live (nflreadr::load_contracts()), but falls back to a verbatim republish if that
# fetch is unavailable or fails. On a fallback run its mtime still advances, so C-2 cannot
# detect it either - the exporter's log_warn() in that tryCatch() handler is the real
# staleness signal for that file, not this assertion.
WEB_PUBLIC_DIR   <- file.path("web", "public")
WEB_DATA_DIR     <- file.path(WEB_PUBLIC_DIR, "data")
WEB_ANIM_DIR     <- file.path(WEB_PUBLIC_DIR, "animations")
# GIF_RERENDER_DAYS (front-office weekly GIF re-render, 2026-11-21 design): render_weekly_gifs.R
# re-runs tools/gif_*.R in season once the last successful render is this many days old. The render time is
# the older of last_success_at in cache/gif_render_status.json and the newest cache/gif_*.gif mtime; the
# copies in WEB_ANIM_DIR are never used, because a git checkout resets their mtime (NFL_analytics#245).
# 6, not 7, so a weekly re-render lands before the landing slideshow's 7-day window drops the
# previous set. Override for manual runs with FO_FORCE_GIF_RENDER=1.
GIF_RERENDER_DAYS <- 6
# PLAYOFF_ODDS_HISTORY_TIMEOUT_SEC (#194): timeout for tools/playoff_odds_history_backfill.R when
# render_weekly_gifs.R runs it as a history builder (other builders and GIF scripts keep the
# stage's 600 s). Measured 2026-11-21 on the scheduler laptop, N_SEASON_SIMULATIONS = 1000:
# one incremental week (week 10, weeks 1-9 cached) took 114 s end to end; a full rebuild from an
# empty cache (new season or missing sidecar; weeks 1-10) took 1166 s, 105-149 s per week.
# A full 18-week regular season would take about 18 x 117 s = ~35 min, over the 600 s stage
# timeout, so this builder gets 3600 s rather than fewer trials.
PLAYOFF_ODDS_HISTORY_TIMEOUT_SEC <- 3600

# MEDIA_GIF_MAX_AGE_DAYS: the web gallery only shows a GIF whose cache/ file was
# modified within this many days (rule in web_media_filter.R, applied by
# export_web_datasets.R). 8 days keeps a weekly-regenerated GIF visible for a full week
# plus a day of slack, and hides one that stopped updating.
MEDIA_GIF_MAX_AGE_DAYS <- 8

# PIPELINE_OUTPUT_DIRS: the ONE list of directories the daily pipeline writes and the
# publish step commits. tools/publish_web.R uses it for assertion C and for `git add`;
# tools/publish_guard.R (called by schedule_publish.bat) uses it to leave these paths
# alone when it stashes unrelated dirty files. Both read this vector so they cannot drift.
PIPELINE_OUTPUT_DIRS <- c(WEB_DATA_DIR, WEB_ANIM_DIR)

# PIPELINE_OUTPUT_FILES: individual tracked files outside PIPELINE_OUTPUT_DIRS that
# the daily pipeline updates and tools/publish_web.R commits (e.g. ratings history for
# landing_digest.json movers, NFL_analytics#185). tools/publish_guard.R keeps these
# alongside PIPELINE_OUTPUT_DIRS so schedule_publish.bat does not stash them.
# FORWARD_LOG_QB_CHANGE: append-only forward log written by tools/log_qb_change_forward.R
# (issue #220 follow-up). One row per team per as-of date, recorded BEFORE the team's next
# game; tools/score_forward_log.R scores it later. Tracked in git, committed by publish_web.R.
FORWARD_LOG_QB_CHANGE <- file.path("data", "history", "qb_change_forward_log.csv")
# MOMENTUM_RANK_HISTORY: weekly Momentum Board rank snapshots (NFL_analytics#226), one row per
# team per window per completed week, appended by build_momentum_board.R and never rewritten.
# Tracked in git, committed by publish_web.R.
MOMENTUM_RANK_HISTORY <- file.path("data", "history", "momentum_rank_history.csv")
PIPELINE_OUTPUT_FILES <- c(file.path("data", "history", "ratings_history.csv"), FORWARD_LOG_QB_CHANGE,
                           MOMENTUM_RANK_HISTORY)
# Defence deterrence and contest (front-office#339, NF-1), written by build_defence_deterrence.R
# (Stage 14.4e). Kept in a subfolder of WEB_DATA_DIR, like games/ and week_attribution/: it is
# published with PIPELINE_OUTPUT_DIRS but is not (yet) a WEB_DATA_FILES / data_manifest member.
WEB_DEFENCE_DIR <- file.path(WEB_DATA_DIR, "defence")
WEB_JSON_DEFENCE_DETERRENCE <- file.path(WEB_DEFENCE_DIR, "defence_deterrence.json")
WEB_GAMES_DIR    <- file.path(WEB_DATA_DIR, "games")
WEB_ATTRIBUTION_DIR <- file.path(WEB_DATA_DIR, "week_attribution")

WEB_JSON_VISUAL_MEDIA_INDEX    <- file.path(WEB_DATA_DIR, "visual_media_index.json")
WEB_JSON_STANDINGS_PROJECTIONS <- file.path(WEB_DATA_DIR, "standings_projections.json")
WEB_JSON_MATCHUPS_CURRENT_WEEK <- file.path(WEB_DATA_DIR, "matchups_current_week.json")
WEB_JSON_TEAM_EPA_PROFILES     <- file.path(WEB_DATA_DIR, "team_epa_profiles.json")
WEB_JSON_PLAYOFF_PICTURE       <- file.path(WEB_DATA_DIR, "playoff_picture.json")
WEB_JSON_PLAYER_QB_PROFILES       <- file.path(WEB_DATA_DIR, "player_qb_profiles.json")
WEB_JSON_PLAYER_DNA_PROFILES      <- file.path(WEB_DATA_DIR, "player_dna_profiles.json")
WEB_JSON_PASSING_INDEX            <- file.path(WEB_DATA_DIR, "passing_index.json")
WEB_JSON_PASSING_METADATA         <- file.path(WEB_DATA_DIR, "passing_metadata.json")
WEB_JSON_CLUTCH_LEVERAGE_METRICS  <- file.path(WEB_DATA_DIR, "clutch_leverage_metrics.json")
WEB_JSON_MODEL_DIAGNOSTICS        <- file.path(WEB_DATA_DIR, "model_diagnostics.json")
WEB_JSON_VARIANT_COMPARISON       <- file.path(WEB_DATA_DIR, "variant_comparison.json")
WEB_JSON_SALARY_CAP_PROFILES      <- file.path(WEB_DATA_DIR, "salary_cap_profiles.json")
WEB_JSON_COACHING_PROFILES        <- file.path(WEB_DATA_DIR, "coaching_profiles.json")
# League leaders panel on /players (NFL_analytics#230), written by build_player_leaders.R
# (Stage 14.4b) and rebuilt, non-model cards only, by tools/refresh_live_results.R in the
# evening refreshes. It carries a top-level generated_at, so it is a WEB_DATA_FILES member:
# the publish gate (Assertions A and F) blocks a copy the pipeline did not rewrite.
WEB_JSON_PLAYER_LEADERS           <- file.path(WEB_DATA_DIR, "player_leaders.json")
# Momentum Board data layer (NFL_analytics#226), written by build_momentum_board.R (Stage 14.4c).
# It carries a top-level generated_at, so it is a WEB_DATA_FILES member: the publish gate
# (Assertions A and F) blocks a copy the pipeline did not rewrite.
WEB_JSON_MOMENTUM_BOARD           <- file.path(WEB_DATA_DIR, "momentum_board.json")
# Momentum Board methodology (NFL_analytics#226, /momentum/methodology): a static research
# artifact extracted from the rolling-window and momentum measures study results files by
# tools/publish_momentum_methodology.R. That script is NOT a run_full_pipeline.R stage; it
# runs only when a study is re-run, so the file is deliberately NOT a WEB_DATA_FILES member
# (the publish gate requires every member to be rewritten each run). data_manifest.json marks
# it static (tools/write_data_manifest.R).
WEB_JSON_MOMENTUM_METHODOLOGY     <- file.path(WEB_DATA_DIR, "momentum_methodology.json")

# ------------------------------------------------------------------------------------------
# In-game companion: live parameters and ESPN <-> nflverse team crosswalk (NFL_analytics#268)
# ------------------------------------------------------------------------------------------
# Both files are written by export_live_params.R (Stage 14.0b) on every run and carry a
# top-level generated_at, so both are WEB_DATA_FILES members: the publish gate (Assertions A
# and F) blocks a copy the pipeline did not rewrite. The browser live layer reads its model
# constants from live_params.json (no literals in TypeScript) and joins ESPN's scoreboard to
# the pipeline's game_id through nfl_team_crosswalk.json.
WEB_JSON_LIVE_PARAMS     <- file.path(WEB_DATA_DIR, "live_params.json")
WEB_JSON_TEAM_CROSSWALK  <- file.path(WEB_DATA_DIR, "nfl_team_crosswalk.json")
WEB_LIVE_LAYER_FILES     <- c(WEB_JSON_LIVE_PARAMS, WEB_JSON_TEAM_CROSSWALK)
LIVE_PARAMS_SCHEMA_VERSION   <- 1L
TEAM_CROSSWALK_SCHEMA_VERSION <- 1L
# Public model accountability (NFL_analytics#306), mirroring NBA's
# LIVE_ACCOUNTABILITY_START_DATE. The live companion grades the model only from this
# date onward, and only on rows the prediction log wrote as LOGGED_PREGAME, so a bad
# stretch is shown publicly and a backfill can never be mixed into live accuracy.
#
# 2026-11-16 is the first LOGGED_PREGAME gameday in cache/prediction_accuracy_log.rds;
# everything earlier in that log is BACKTEST_PREWEEK, which is not a live forecast.
LIVE_ACCOUNTABILITY_START_DATE <- "2026-11-16"
WEB_JSON_LIVE_ACCOUNTABILITY <- file.path(WEB_DATA_DIR, "live_accountability.json")
LIVE_ACCOUNTABILITY_SCHEMA_VERSION <- 1L
# Forecast ledger (NFL_analytics#338, Brief SB-3 of front-office#297; schema owner SB-1,
# front-office#298). One append-only row per game per kind ("genuine" | "backtest") with the
# pre-game home win probability, written by export_forecast_ledger.R (Stage 14.0e). The four
# sports publish the same shape, so the field names below are the shared contract, not ours.
#   FORECAST_LEDGER_SCHEMA_VERSION: contract version (SB-1 v1, schemas/forecast_ledger.schema.json
#     in front-office-aggregator).
#   FORECAST_LEDGER_PREGAME_WINDOW_HOURS: a game that has not kicked off gets its genuine row
#     only once kickoff is within this many hours of the run. The ledger keeps the first
#     forecast it records and never rewrites it, while the prediction log keeps refreshing an
#     unplayed game's forecast until kickoff; without a window the ledger would freeze, say, a
#     week-18 game's forecast in week 14. 24 h means the game-day run (the 05:15 scheduled run
#     is 8-15 h before any Thursday/Sunday/Monday kickoff) records it, so the ledger and the
#     log's final pre-kickoff forecast normally agree. A game that kicks off with no ledger row
#     (missed run) is carried over afterwards from the log, still "genuine" if the log's
#     refreshed_at precedes kickoff (owner rule 2026-12-08: genuine on the timestamp alone).
#   FORECAST_LEDGER_PRIOR_GAMES: baseline_home_record shrinkage. Each team's record before the
#     game gets this many extra wins AND this many extra losses (proposed shared definition,
#     front-office#297: "add 5 wins and 5 losses"). Not derived here: it must be identical in
#     all four sports, so it is the contract's value (owner confirmed 2026-12-09).
#   LEDGER_ARCHIVE_DIR: one season per published file (SB-1 rule 5). When a new season starts,
#     export_forecast_ledger.R first copies the previous season's ledger, unchanged, to
#     forecast_ledger_<season>.json here (owner confirmed 2026-12-09). Committed, not published
#     (so not under web/public), and never overwritten with different content: the aggregator's
#     season-rollover gate (front-office scripts/forecast_ledger_check.mjs) reads it from
#     <repo>/data/forecast_ledger_archive/. Relative to the repo root like data/history above.
WEB_JSON_FORECAST_LEDGER <- file.path(WEB_DATA_DIR, "forecast_ledger.json")
FORECAST_LEDGER_SCHEMA_VERSION <- 1L
FORECAST_LEDGER_PREGAME_WINDOW_HOURS <- 24
FORECAST_LEDGER_PRIOR_GAMES <- 5
LEDGER_ARCHIVE_DIR <- file.path("data", "forecast_ledger_archive")

# Postseason page (front-office#287): the real playoff bracket for CURRENT_SEASON, written by
# export_postseason.R (Stage 14.0f) from CACHE_SCHEDULES, forecast_ledger.json and
# playoff_picture.json. Declared as that stage's own strict output, not a WEB_DATA_FILES member.
WEB_JSON_POSTSEASON <- file.path(WEB_DATA_DIR, "postseason.json")
# The field as it would stand if the season ended now (NFL_analytics#507), for the bracket drawn
# before the league schedules games. Written by run_export_projected_field() in the same script
# (Stage 14.0f2), always a separate file: no game ids, no forecasts, never graded.
WEB_JSON_POSTSEASON_PROJECTED <- file.path(WEB_DATA_DIR, "postseason_projected_field.json")
# Offseason page (front-office#292): pending free agents, next-season cap commitments,
# first-round draft order and offseason trades, written by export_offseason.R (Stage 14.0g).
# Declared as that stage's own strict output, not a WEB_DATA_FILES member.
WEB_JSON_OFFSEASON <- file.path(WEB_DATA_DIR, "offseason.json")
# No cache snapshot of load_contracts()/load_trades(): when a fetch fails, export_offseason.R
# carries that section forward from the previously published offseason.json, with its original
# fetched_at stamp, so the page shows how old it is.
# OverTheCap's `team` field (nflreadr::load_contracts(), nflreadr 1.5.1) is the nickname, not
# the nflverse abbreviation. Also used by export_web_datasets.R for salary_cap_profiles.json.
# Verified 2026-12-10: every active contract's `team` is one of these 32 nicknames or a multi-team label, which is dropped.
OTC_TEAM_ABBR <- c(
  "Cardinals" = "ARI", "Falcons" = "ATL", "Ravens" = "BAL", "Bills" = "BUF",
  "Panthers" = "CAR", "Bears" = "CHI", "Bengals" = "CIN", "Browns" = "CLE",
  "Cowboys" = "DAL", "Broncos" = "DEN", "Lions" = "DET", "Packers" = "GB",
  "Texans" = "HOU", "Colts" = "IND", "Jaguars" = "JAX", "Chiefs" = "KC",
  "Raiders" = "LV", "Chargers" = "LAC", "Rams" = "LA", "Dolphins" = "MIA",
  "Vikings" = "MIN", "Patriots" = "NE", "Saints" = "NO", "Giants" = "NYG",
  "Jets" = "NYJ", "Eagles" = "PHI", "Steelers" = "PIT", "49ers" = "SF",
  "Seahawks" = "SEA", "Buccaneers" = "TB", "Titans" = "TEN", "Commanders" = "WAS"
)
# Per-club salary cap for CURRENT_SEASON + 1, $ millions. NA until the NFL and NFLPA announce it
# (the 2026 figure was announced 2026-02-27; see NFL_CAP_CEILING). While NA, offseason.json
# publishes next-season commitments but no cap space. ACTION REQUIRED: set it, with the source
# and date, the day the next league year's cap is announced.
OFFSEASON_NEXT_CAP_CEILING <- NA_real_
# Pending free agents listed per team on the Offseason page (highest APY first); every
# team's full count and APY total are published regardless.
OFFSEASON_FA_PER_TEAM <- 15L
# League-wide pending free agents listed in the page's headline table (highest APY first).
OFFSEASON_FA_LEAGUE_TOP <- 25L
# Identifier of the production pre-game model whose constants live_params.json exports: the
# ensemble of the Ridge-Massey margin and the Elo margin built in team_ratings_engine.R (the
# name the backtests in this file already use for it). live_params.json pairs it with the git
# commit the export ran from, so a code change to the model shows as a new model_version.
NFL_PREGAME_MODEL_ID <- "ensemble_ridge_elo"
# ESPN team ids and abbreviations for every nflverse team (names(NFL_TEAMS)). Verified
# 2026-12-04 by a read-only GET of
#   https://site.api.espn.com/apis/site/v2/sports/football/nfl/teams
# (32 teams), and spot-checked against an event summary (event 401872657 = nflverse
# 2026_01_SF_LA: home id 14 "LAR", away id 25 "SF"). Only two abbreviations differ:
# nflverse LA = ESPN LAR (Rams) and nflverse WAS = ESPN WSH (Commanders). ESPN ids are kept as
# strings because ESPN's JSON carries them as strings. Re-verify with NFL_TEAMS each season;
# tests/test_live_params_export.R fails on a missing, extra or duplicated team.
NFL_ESPN_TEAM_CROSSWALK <- data.frame(
  nflverse_abbr = c("ARI", "ATL", "BAL", "BUF", "CAR", "CHI", "CIN", "CLE", "DAL", "DEN", "DET",
                    "GB",  "HOU", "IND", "JAX", "KC",  "LA",  "LAC", "LV",  "MIA", "MIN", "NE",
                    "NO",  "NYG", "NYJ", "PHI", "PIT", "SEA", "SF",  "TB",  "TEN", "WAS"),
  espn_abbr     = c("ARI", "ATL", "BAL", "BUF", "CAR", "CHI", "CIN", "CLE", "DAL", "DEN", "DET",
                    "GB",  "HOU", "IND", "JAX", "KC",  "LAR", "LAC", "LV",  "MIA", "MIN", "NE",
                    "NO",  "NYG", "NYJ", "PHI", "PIT", "SEA", "SF",  "TB",  "TEN", "WSH"),
  espn_team_id  = c("22",  "1",   "33",  "2",   "29",  "3",   "4",   "5",   "6",   "7",   "8",
                    "9",   "34",  "11",  "30",  "12",  "14",  "24",  "13",  "15",  "16",  "17",
                    "18",  "19",  "20",  "21",  "23",  "26",  "25",  "27",  "10",  "28"),
  stringsAsFactors = FALSE
)

# ------------------------------------------------------------------------------------------
# Momentum Board settings (NFL_analytics#226)
# ------------------------------------------------------------------------------------------
# The owner set every value below on 2026-11-25 (issue #226 comment "Board settings: owner
# decisions", https://github.com/kailot-harris/NFL_analytics/issues/226#issuecomment-7166362267)
# after reviewing the rolling-window study (NFL_analytics#227, merged in #228;
# tools/rolling_window_study.R, docs/research/rolling_window_study.md). Definitions (form,
# carry-over, the four components and their standardisation) are the study's; the weights are
# its best held-out weights under mean_regress (study Table 10, target next-game margin beyond
# Elo). The score surface is flat: every weighting tested sits inside the best one's 95%
# interval, and no weighting predicts beyond Elo. NEVER refit these in the nightly build;
# re-run the study each offseason, in a PR, and change them only with a new owner decision.
# The board's own constants: ROLLING_WINDOW_SIZE and OFFSEASON_METHOD above are NOT used by
# the board and are not changed by it (owner decision 7).
MOMENTUM_BOARD_STUDY_COMMIT <- "4ac7997efcd51d9173e24ed893b2a681d98d4d78"   # rolling-window study (#227)
# Momentum measures study (#221, merge commit) - source of the starting-QB change definition.
MOMENTUM_BOARD_MEASURES_STUDY_COMMIT <- "3173e3e2a396f7eab12755fd2912af67fffb576f"
MOMENTUM_BOARD_SETTINGS_URL <- "https://github.com/kailot-harris/NFL_analytics/issues/226#issuecomment-7166362267"
# Windows (owner decision 1): 3, 6 and 9 games; 9 replaces season-to-date. 3 is the short
# "recent games" view and is labelled the noisiest (the study does not support it predictively).
MOMENTUM_BOARD_WINDOWS         <- c(3L, 6L, 9L)
MOMENTUM_BOARD_NOISIEST_WINDOW <- 3L
# Season start (owner decision 2): carry last season's games across the boundary with the
# study's mean_regress: each carried game's value -> season league average +
# MOMENTUM_BOARD_REGRESS_KEEP^(seasons back) x (value - average). Study REGRESS_KEEP = 0.5.
MOMENTUM_BOARD_CARRY_METHOD  <- "mean_regress"
MOMENTUM_BOARD_REGRESS_KEEP  <- 0.5
# Combined-score weights (owner decision 3), form / trend / residual / Elo change, per window.
MOMENTUM_BOARD_WEIGHTS <- list(
  "3" = c(form = 0.45, trend = 0.00, residual = 0.00, elo_change = 0.55),
  "6" = c(form = 0.40, trend = 0.00, residual = 0.00, elo_change = 0.60),
  "9" = c(form = 0.25, trend = 0.25, residual = 0.00, elo_change = 0.50)
)
# Per-week standardisation needs at least this many teams (study MIN_Z_TEAMS).
MOMENTUM_BOARD_MIN_Z_TEAMS <- 10L
# Flag definitions (study section 9, Table 11): one-score games are decided by at most this
# many points, blowouts by at least this many; Pythagorean exponent. No flag carries a
# significance badge at any window (owner decision 4): none reaches 80% simulated detection.
MOMENTUM_BOARD_ONE_SCORE_MARGIN <- 8L
MOMENTUM_BOARD_BLOWOUT_MARGIN   <- 17L
MOMENTUM_BOARD_PYTH_EXPONENT    <- 2.37
MOMENTUM_BOARD_DETECTION_POWER  <- 0.8
# Key players missing (owner decision 5 / design decision 6): positions with no offensive or
# defensive snaps (special teams only) have no key player.
MOMENTUM_BOARD_KEY_EXCLUDED_POSITIONS <- c("K", "P", "LS")

# ------------------------------------------------------------------------------------------
# League leaders qualifying minimums (NFL_analytics#230)
# ------------------------------------------------------------------------------------------
# The owner set every number below on 2026-11-25 (issue #230 comment "Leader minimums: owner
# decisions") after reviewing the reliability curves of the leader reliability study
# (NFL_analytics#229, draft PR #233, docs/research/leader_reliability_study.md). The study
# measured reliability only; it did not choose these numbers. Each is the FULL-SEASON bar and
# scales linearly with the games played by the player's current team:
#   required = minimum * team_games_played / LEADERS_FULL_SEASON_GAMES
# e.g. after 12 team games the passing-rate bar is 250 * 12 / 17 = ~176 dropbacks.
# Do not edit a minimum without a new owner decision.
#
# Season totals (passing touchdowns, receptions, sacks, interceptions, tackles for loss,
# pressures, total EPA) have NO minimum by owner decision, so they have no constant here.
# Sack rate and interception rate: the lowest figure leads (build_player_leaders.R).
LEADERS_STUDY_SOURCE_COMMIT <- "75998e2d55f705d76f4ee4530829d01f81122894"
# The owner's bars are 17-game bars. Kept separate from NFL_SEASON_GAMES on purpose: if the
# schedule length changed, these bars would need a new owner decision, not a silent rescale.
LEADERS_FULL_SEASON_GAMES   <- 17L
# Passing, rushing and receiving yards per game: games played.
LEADERS_MIN_GAMES_YARDS_PER_GAME <- 8L
# Passing rates (EPA per dropback, completion % over expected, dropback success rate,
# sack rate, interception rate): dropbacks.
LEADERS_MIN_DROPBACKS_PASSING_RATES <- 250L
# Rushing rates (EPA per carry, rushing success rate, yards after contact per carry):
# designed carries.
LEADERS_MIN_DESIGNED_CARRIES_RUSHING_RATES <- 100L
# Receiving rates (EPA per target, catch rate): targets.
LEADERS_MIN_TARGETS_RECEIVING_RATES <- 80L
# nflverse players table (pfr_id -> gsis_id link for snap counts and Pro Football Reference
# rows, as in the study), refreshed by build_player_leaders.R at most once a day.
CACHE_LEADERS_PLAYERS <- file.path(CACHE_DIR, "leaders_players.rds")

# ------------------------------------------------------------------------------------------
# Defence deterrence and contest (front-office#339, NF-1; build_defence_deterrence.R)
# ------------------------------------------------------------------------------------------
# Pass grid: pass_location (left/middle/right) x pass_length (short/deep), as charted in the
# nflverse play-by-play. Run lanes: run_location with run_gap, middle is one lane.
DETERRENCE_PASS_DIRECTIONS <- c("left", "middle", "right")
DETERRENCE_PASS_DEPTHS     <- c("short", "deep")
DETERRENCE_PASS_CELLS <- as.vector(t(outer(DETERRENCE_PASS_DEPTHS, DETERRENCE_PASS_DIRECTIONS, paste, sep = "_")))
DETERRENCE_RUN_LANES  <- c("left_end", "left_tackle", "left_guard", "middle",
                           "right_guard", "right_tackle", "right_end")
# Reliability rule (owner, 2026-12-09, front-office#339): ranked and flaggable at split-half
# agreement >= 0.7; 0.5-0.7 shown greyed, unranked, "early read" with its sample count; below
# 0.5 hidden. These are owner numbers, not derived; do not edit without a new owner decision.
DETERRENCE_RANK_AT  <- 0.7
DETERRENCE_EARLY_AT <- 0.5
# Minimum samples are NOT set here: build_defence_deterrence.R derives them each run with the
# leader reliability study's method (tools/leader_reliability_study.R, NFL_analytics#229, which
# repeats NBA_analytics#253): odd/even games split, first n units of each half, Pearson across
# teams, Spearman-Brown to 2n, first grid point reaching the bar. The settings below are the
# study's own settings carried over (MIN_PLAYERS = 30 per curve point, 1000 bootstrap
# resamples); the grids are in plays per half and stop near the largest half a 17-game season
# can hold.
DETERRENCE_MIN_TEAMS_PER_POINT <- 30L
DETERRENCE_N_BOOT    <- as.integer(Sys.getenv("DETERRENCE_N_BOOT", "1000"))
DETERRENCE_SEED      <- 339L
DETERRENCE_GRID_FAMILY_PLAYS <- c(25, seq(50, 300, 25))  # deterrence: all opponent passes / runs
DETERRENCE_GRID_CELL_PLAYS   <- c(5, seq(10, 150, 10))   # contest: opponent plays in the cell/lane
# Coarser groupings (front-office#358, NF-1b). The 6-cell grid and 7 lanes hold too few plays
# per defence for most figures to pass the reliability bars by mid-season, so each family is
# also grouped more coarsely and each grouping goes through the same split-half check:
#   pass_direction: pass_location alone (left, middle, right); passes with a charted direction.
#   pass_depth:     pass_length alone (short, deep); passes with a charted depth.
#   run_direction:  run_location alone (left, middle, right); designed runs with a direction.
#   run_inside_outside: inside = middle and the guard gaps (A and B gaps), outside = the tackle
#     and end gaps (off tackle and wide); designed runs with a recorded gap (or middle).
# Order within each family is finest first; the page default is the finest grouping where most
# of the grouping's figures (all teams, cells and statistics) are shown (ranked or early read).
# The owner bars above are unchanged by this.
DETERRENCE_PASS_DIRECTION_CATS <- DETERRENCE_PASS_DIRECTIONS
DETERRENCE_PASS_DEPTH_CATS     <- DETERRENCE_PASS_DEPTHS
DETERRENCE_RUN_DIRECTION_CATS  <- c("left", "middle", "right")
DETERRENCE_RUN_IO_CATS         <- c("inside", "outside")
DETERRENCE_RUN_INSIDE_GAPS     <- c("guard")      # plus run_location == "middle"
DETERRENCE_RUN_OUTSIDE_GAPS    <- c("tackle", "end")
DETERRENCE_VIEWS <- list(
  pass_grid          = list(family = "pass", cats = DETERRENCE_PASS_CELLS,          detail = TRUE,  label = "Grid: direction by depth"),
  pass_direction     = list(family = "pass", cats = DETERRENCE_PASS_DIRECTION_CATS, detail = FALSE, label = "Direction"),
  pass_depth         = list(family = "pass", cats = DETERRENCE_PASS_DEPTH_CATS,     detail = FALSE, label = "Depth"),
  run_lanes          = list(family = "run",  cats = DETERRENCE_RUN_LANES,           detail = TRUE,  label = "Seven lanes"),
  run_direction      = list(family = "run",  cats = DETERRENCE_RUN_DIRECTION_CATS,  detail = FALSE, label = "Direction"),
  run_inside_outside = list(family = "run",  cats = DETERRENCE_RUN_IO_CATS,         detail = FALSE, label = "Inside or outside"))

# ------------------------------------------------------------------------------------------
# Rusher run direction (front-office#340, NF-2; build_rusher_lanes.R)
# ------------------------------------------------------------------------------------------
# Lanes: the same seven lanes as the defence view above (DETERRENCE_RUN_LANES, from
# run_location with run_gap; middle is one lane). Tiers use the same owner bars
# (DETERRENCE_RANK_AT / DETERRENCE_EARLY_AT). Minimum carries are NOT set here: the builder
# derives them each run with the leader reliability study's split-half method
# (tools/leader_reliability_study.R, NFL_analytics#229), across rushers, current season only.
# The settings are the study's own: MIN_PLAYERS = 30 rushers per curve point and its carries
# grid GRID_CARRIES for the all-lanes figure; the per-lane grid starts lower because a lane
# holds a fraction of a rusher's carries.
RUSH_LANES_MIN_RUSHERS_PER_POINT <- 30L
RUSH_LANES_N_BOOT    <- as.integer(Sys.getenv("RUSH_LANES_N_BOOT", "1000"))
RUSH_LANES_SEED      <- 340L
RUSH_LANES_GRID_OVERALL_CARRIES <- c(10, seq(20, 160, 10))   # = study GRID_CARRIES, per half
RUSH_LANES_GRID_LANE_CARRIES    <- c(5, seq(10, 80, 5))      # carries in one lane, per half
# Published like passing/ + passing_index.json, but in one subfolder of WEB_DATA_DIR (as
# defence/ for #339): one file per rusher plus rushing/rushing_index.json. Published with
# PIPELINE_OUTPUT_DIRS; not a WEB_DATA_FILES / data_manifest member.
WEB_RUSHING_DIR         <- file.path(WEB_DATA_DIR, "rushing")
WEB_JSON_RUSHING_INDEX  <- file.path(WEB_RUSHING_DIR, "rushing_index.json")

# Note: WEB_JSON_PASSING_INDEX, WEB_JSON_PASSING_METADATA,
# WEB_JSON_CLUTCH_LEVERAGE_METRICS, and WEB_JSON_PLAYER_DNA_PROFILES are
# intentionally excluded from WEB_DATA_FILES because tools/publish_web.R's
# Assertion F scans every WEB_DATA_FILES member for top-level `"generated_at"`,
# whereas their .strict() Zod schemas use array/updated_at/generatedAt shapes.
# Stages 14.1-14.3 declare them directly via run_stage(..., output = ...) in
# run_full_pipeline.R, and PIPELINE_OUTPUT_DIRS publishes all WEB_DATA_DIR JSONs.
WEB_DATA_FILES <- c(
  WEB_JSON_VISUAL_MEDIA_INDEX,
  WEB_JSON_STANDINGS_PROJECTIONS,
  WEB_JSON_MATCHUPS_CURRENT_WEEK,
  WEB_JSON_TEAM_EPA_PROFILES,
  WEB_JSON_PLAYOFF_PICTURE,
  WEB_JSON_PLAYER_QB_PROFILES,
  WEB_JSON_MODEL_DIAGNOSTICS,
  WEB_JSON_VARIANT_COMPARISON,
  WEB_JSON_SALARY_CAP_PROFILES,
  WEB_JSON_COACHING_PROFILES,
  WEB_JSON_PLAYER_LEADERS,
  WEB_JSON_MOMENTUM_BOARD,
  WEB_JSON_LIVE_PARAMS,
  WEB_JSON_TEAM_CROSSWALK
)

# ------------------------------------------------------------------------------------------
# Data-file lifecycle (NFL_analytics#214, shared four-sport design)
# ------------------------------------------------------------------------------------------
# Every top-level web/public/data/*.json entry in data_manifest.json carries a
# `lifecycle` field in WEB_DATA_LIFECYCLES. In season, every file is "live";
# freeze/off-season scoping (season_final / archived) arrives at season end via
# the shared design. tools/publish_web.R's assertion L fails on any file with a
# missing or unknown lifecycle.
WEB_DATA_LIFECYCLES <- c("live", "season_final", "archived")

# Lifecycle per file name: a named list, file -> list(lifecycle, ...).
nfl_data_lifecycle <- function(files) {
  files <- basename(files)
  out <- lapply(files, function(f) list(lifecycle = "live"))
  names(out) <- files
  out
}

# Content hash used for frozen_sha256: sha256 of the file's bytes with CRLF normalised to
# LF, so a checkout with a different core.autocrlf does not read as a changed file.
nfl_lifecycle_sha256 <- function(path) {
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

# ------------------------------------------------------------------------------------------
# API Throttling & Rate-Limiting (sport-agnostic starting defaults)
# ------------------------------------------------------------------------------------------
RATE_LIMIT_SLEEP_SEC <- 1.5
MAX_RETRIES          <- 3

# ------------------------------------------------------------------------------------------
# Secrets / Webhooks
# ------------------------------------------------------------------------------------------
# NEVER hardcode a webhook URL here (see WNBA repo's config.R / REPO_MAP.md for the class of
# issue this avoids: a live credential checked into a plaintext file). Set NFL_DISCORD_WEBHOOK
# as a real environment variable (e.g. in a .Renviron file or the OS user environment - NOT
# committed to this repo) before notification scripts need it. Sys.getenv() below returns ""
# until that is done; downstream scripts must treat "" as a "webhook not configured" no-op.
#
# Deliberately namespaced NFL_DISCORD_WEBHOOK, NOT the plain DISCORD_WEBHOOK name the WNBA
# repo's config.R uses - both repos' Sys.getenv() calls can share one machine's environment
# (a single user-level .Renviron), and a plain DISCORD_WEBHOOK name would silently let one
# one real Odds API account/key - that collision is intentional, not a bug.
NFL_DISCORD_WEBHOOK <- Sys.getenv("NFL_DISCORD_WEBHOOK", "")

# ------------------------------------------------------------------------------------------
# Live QB change (#282)
# ------------------------------------------------------------------------------------------
# In-game quarterback-change detection for the live companion (kailot-harris/NFL_analytics#282).
# One rule, used both in R (tools/live_qb_change/qb_change_rule.R, history) and in the browser
# (web/lib/live/qbChange.ts, live): a change for a team is ACTIVE once a quarterback on that
# team's roster who is not the pre-game starter has thrown LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES
# consecutive pass attempts for the team and the starter has not thrown since; it clears when
# the starter throws again. Only thrown passes count (no sacks, scrambles, spikes, two-point
# tries or plays wiped out by a penalty); a pass by a non-quarterback (trick play) is ignored
# and neither extends nor breaks a streak. While active, the client lowers that team's
# pre-game margin by the fitted margin_shift_pts (tools/live_qb_change/backtest_qb_change.R),
# which ships only if its own back-test gate passes (docs/live_qb_change_backtest.md).
# This is separate from the PRE-game QB_INJURY_RATING_PENALTY_PTS above: the live adjustment
# only fires on an in-game change away from the starter the team-ratings engine assumed, never
# when the backup started the game, so the two are never applied for the same quarterback.
#
# Consecutive pass attempts by one non-starting quarterback that switch the change on. Spec
# value from issue #282 ("2+ consecutive passes"): one pass is too often a single trick or
# emergency snap; two in a row is the smallest run that marks a real hand-over.
LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES <- 2L
# Seasons. History is fitted on MODERN_ERA_START_SEASON onward (the shared nflverse extract
# starts there); rolling-origin evaluation seasons are 2018-2025 (each fitted on seasons before
# it only), and the gate season is CURRENT_SEASON to date, fitted on seasons before it only.
LIVE_QB_CHANGE_FIRST_TRAIN_SEASON <- MODERN_ERA_START_SEASON
LIVE_QB_CHANGE_CV_SEASONS         <- 2018:2025
LIVE_QB_CHANGE_TEST_SEASON        <- CURRENT_SEASON
# Game-clustered bootstrap of the per-play log-loss difference on the gate season: resamples
# (issue #282 asks for at least 1000) and the fixed seed that makes the interval repeatable.
LIVE_QB_CHANGE_BOOTSTRAP_N    <- 2000L
LIVE_QB_CHANGE_BOOTSTRAP_SEED <- 282L
# Probabilities are clipped to [eps, 1 - eps] before log loss so a settled-looking late state
# cannot produce an infinite loss. Same for shifted and unshifted, so it does not favour either.
LIVE_QB_CHANGE_LOGLOSS_EPS <- 1e-9
# Overtime period length (seconds) used by the live formula's remaining-time fraction. Mirrors
# web/lib/live/liveClock.ts OT_PERIOD_SEC (regular-season overtime is 10 minutes), so the R
# back-test evaluates the exact formula the browser runs. Regulation length is NFL_GAME_MINUTES.
LIVE_QB_CHANGE_OT_PERIOD_SEC <- 600L
# Roster statuses (nflverse load_rosters() `status`) that mean the player is no longer with
# the team: cut, retired, traded away. Every other status (ACT, RES, INA, DEV, ...) stays in the
# exported quarterback list, since an inactive or practice-squad passer can still be elevated.
LIVE_QB_CHANGE_EXCLUDED_ROSTER_STATUSES <- c("CUT", "RET", "TRD")
# Environment variable naming the read-only folder with the nflverse play-by-play extract
# (pbp_<season>.rds, rosters_2002_2026.rds) the back-test reads. Never copied into the repo.
LIVE_QB_CHANGE_DATA_DIR_ENV <- "NFL_LIVE_WP_DATA_DIR"
# Back-test output the daily export reads (fitted shift, gate verdict); written only by
# tools/live_qb_change/backtest_qb_change.R, committed with the report.
LIVE_QB_CHANGE_FIT_FILE <- file.path("tools", "live_qb_change", "qb_change_fit.json")
LIVE_QB_CHANGE_REPORT   <- file.path("docs", "live_qb_change_backtest.md")
# The browser file (contract section 5), written by export_live_qb_rosters.R every pipeline
# run. It is declared as that stage's own strict output in run_full_pipeline.R.
WEB_JSON_LIVE_QB_ROSTERS        <- file.path(WEB_DATA_DIR, "live_qb_rosters.json")
LIVE_QB_ROSTERS_SCHEMA_VERSION  <- 1L

# ------------------------------------------------------------------------------------------
# Live season lines (#307) — the season norm the companion's Hot & cold tab compares to
# ------------------------------------------------------------------------------------------
# web/public/data/live_season_lines.json, written by export_live_season_lines.R every pipeline
# run (Stage 14.4d). One season total line per offensive player, keyed by ESPN athlete id,
# because that is the only player id ESPN's live box score returns. Declared as that stage's
# own strict output (not a WEB_DATA_FILES member), the same way live_qb_rosters.json is.
WEB_JSON_LIVE_SEASON_LINES         <- file.path(WEB_DATA_DIR, "live_season_lines.json")
LIVE_SEASON_LINES_SCHEMA_VERSION   <- 1L
# Season type the lines cover. The live companion compares tonight's box score with a
# regular-season norm; mixing postseason games into the same average would change the
# denominator mid-January without the UI saying so.
LIVE_SEASON_LINES_SEASON_TYPE      <- "REG"
# A player is exported only with at least one of passing attempts, carries or targets on the
# season: those are the three categories the tab compares, and a line of all zeros would make
# every snap look like a career night. Kickers, punters and pure defenders are therefore absent.
LIVE_SEASON_LINES_MIN_TOUCHES      <- 1L
# gsis_id -> espn_id comes from nflreadr::load_players() (CACHE_LEADERS_PLAYERS), with
# nflreadr::load_ff_playerids() (player_id_crosswalk.R) as the fallback for the few rows it
# misses. Measured 2026-12-06 on the 2026 regular season: 1884/1887 players (99.8%) matched
# through load_players() alone, 83.7% through the ff crosswalk alone. The export stop()s below
# this rate rather than publishing a mostly-unjoinable file, since the UI fails silently (a
# player with no line is simply not graded) and would otherwise hide the breakage.
LIVE_SEASON_LINES_MIN_MATCH_RATE   <- 0.95

# ------------------------------------------------------------------------------------------
# Player names table (NFL_analytics#433)
# ------------------------------------------------------------------------------------------
# web/public/data/player_names.json, written by export_player_names.R: one row per player with the
# canonical full name and the GSIS, ESPN and PFR ids. The Play Style, Momentum and rushing builders
# read it to write full names ("Trevor Lawrence", not "T.Lawrence"). It is this stage's own strict
# output, not a WEB_DATA_FILES member (the same way live_season_lines.json is).
# Measured 2026-12-16 on the 2026 table: every stats player has a load_players() name, and 99.0%
# of rows cross to an ESPN athlete id. The floors below stop the export instead of publishing a
# table the builders cannot join; they sit under the measured rates the way
# LIVE_SEASON_LINES_MIN_MATCH_RATE does.
WEB_JSON_PLAYER_NAMES              <- file.path(WEB_DATA_DIR, "player_names.json")
PLAYER_NAMES_SCHEMA_VERSION        <- 1L
PLAYER_NAMES_MIN_ESPN_RATE         <- 0.95
PLAYER_NAMES_MIN_STATS_RATE        <- 0.99

# ------------------------------------------------------------------------------------------
# Live WP model (#281)
# ------------------------------------------------------------------------------------------
# Situation-aware live win probability (score, clock, possession, down, distance, field
# position, timeouts, our own pre-game margin), researched by tools/live_wp_model/run_bakeoff.R:
# 4-family bake-off on rolling-origin folds, one scoring of the current season against the
# score-and-clock model in web/lib/live/liveWp.ts, and a non-inferiority ship gate. The export
# contract is docs/live_wp_model_contract.md; the results are docs/live_wp_model_bakeoff.md.
# None of these values is fitted from data: they are research design choices (fold layout,
# grids, seeds), written down here once so the R code, the tests and the report share them.
#
# Shared nflverse play-by-play (pbp_<season>.rds, read-only, outside the repo) is located through
# this environment variable; the script stops if it is unset or a season file is missing.
LIVE_WP_DATA_DIR_ENV <- "NFL_LIVE_WP_DATA_DIR"
# Output payload (contract section 4) and its schema version.
WEB_JSON_LIVE_WP_MODEL   <- file.path(WEB_DATA_DIR, "live_wp_model.json")
LIVE_WP_SCHEMA_VERSION   <- 1L
# Intermediate tables (margins, play table, fold audit); gitignored.
LIVE_WP_CACHE_DIR        <- file.path(CACHE_DIR, "live_wp")
# Seasons: training starts at the modern era; 8 rolling-origin folds train on
# LIVE_WP_TRAIN_FIRST_SEASON..s-1 and score s for each s in LIVE_WP_CV_SEASONS; the final test
# (scored once) is the current season, which no fold ever touches.
LIVE_WP_TRAIN_FIRST_SEASON <- MODERN_ERA_START_SEASON
LIVE_WP_CV_SEASONS         <- 2018:2025
LIVE_WP_TEST_SEASON        <- CURRENT_SEASON
LIVE_WP_FAMILIES           <- c("logistic", "gam", "xgboost", "nnet")
# frac_eps in lead_scaled = lead / sqrt(frac_left + frac_eps): 18 seconds of game time over
# 3600, so the scaled lead stays finite at 0:00 (|lead_scaled| <= ~14 * |lead|).
LIVE_WP_FRAC_EPS <- 0.005
# Expected-points table grid (contract section 3): EP is fitted per down from nflfastR `ep` on
# training seasons only (an mgcv tensor smooth of ydstogo x yardline_100) and tabulated at
# these breaks; the client interpolates bilinearly and clamps inputs to the break range.
# Written as seq() runs: 1..10, 12, 15, 20..30 by 5 (yards to go) and 1..3, 5, 7, 10..95 by 5,
# 99 (yards to the end zone).
LIVE_WP_EP_YDSTOGO_BREAKS  <- c(1:10, seq(12, 15, by = 3), seq(20, 30, by = 5))
LIVE_WP_EP_YARDLINE_BREAKS <- c(1:3, seq(5, 7, by = 2), seq(10, 95, by = 5), 99)
# Rows per down used to fit the EP smooth (random sample of training plays, LIVE_WP_SEED).
LIVE_WP_EP_FIT_ROWS <- 150000L
# GAM export grids: smooth1d over lead_scaled uses this many training-quantile knots; smooth2d
# grids over frac_left (denser in the last minutes), lead, ep_home and timeouts_diff.
LIVE_WP_GAM_1D_POINTS    <- 201L
LIVE_WP_GAM_FRAC_GRID    <- c(seq(0, 0.05, by = 0.0025), seq(0.0625, 1, by = 0.0125))
LIVE_WP_GAM_LEAD_GRID    <- seq(-35, 35, by = 1)
LIVE_WP_GAM_EP_GRID      <- seq(-7, 7, by = 0.5)
LIVE_WP_GAM_TO_GRID      <- seq(-3, 3, by = 1)
# xgboost: fixed grid tuned inside each fold (inner split: train LIVE_WP_TRAIN_FIRST_SEASON..s-2,
# validate s-1, early stopping on validation log loss), then refit on ..s-1 at the chosen depth
# and round count. Round cap keeps the exported tree dump small enough for the browser.
LIVE_WP_XGB_GRID <- expand.grid(max_depth = c(4L, 6L), min_child_weight = c(50, 200))
LIVE_WP_XGB_ETA         <- 0.1
LIVE_WP_XGB_MAX_ROUNDS  <- 250L
LIVE_WP_XGB_EARLY_STOP  <- 20L
LIVE_WP_XGB_SUBSAMPLE   <- 0.8
# nnet (single hidden layer, logistic output, entropy fit): fixed grid tuned with the same inner
# split. Fitted on a random subsample of training plays (runtime cut, see the report).
LIVE_WP_NNET_GRID <- expand.grid(size = c(6L, 12L), decay = c(0.001, 0.01))
LIVE_WP_NNET_MAXIT      <- 250L
LIVE_WP_NNET_TRAIN_ROWS <- 100000L
# Ship gate: game-clustered bootstrap of the per-play log-loss difference (new - old),
# LIVE_WP_BOOTSTRAP_N resamples at LIVE_WP_SEED; calibration error = ECE over
# LIVE_WP_ECE_BINS equal-count bins of the predicted probability. Probabilities are clipped to
# [LIVE_WP_PROB_CLIP, 1 - LIVE_WP_PROB_CLIP] before any log loss (both models alike), because
# the score-and-clock model settles to exactly 0 or 1 at 0:00.
LIVE_WP_BOOTSTRAP_N <- 2000L
LIVE_WP_SEED        <- 281L
LIVE_WP_ECE_BINS    <- 10L
LIVE_WP_PROB_CLIP   <- 1e-6
# Number of parity states written to the export for the TypeScript evaluator's parity test.
LIVE_WP_PARITY_N    <- 200L
# Game-clock structure used by the canonical features (contract section 2: sec_left =
# (4 - period) * 900 + clockSec in regulation, frac_left = sec_left / 3600) and by the
# score-and-clock baseline, which mirrors web/lib/live/liveClock.ts (REGULATION_PERIODS,
# REGULATION_PERIOD_SEC, OT_PERIOD_SEC: regular-season overtime is one 10-minute period).
LIVE_WP_REG_PERIODS    <- 4L
LIVE_WP_PERIOD_SEC     <- 900
LIVE_WP_GAME_SEC       <- LIVE_WP_REG_PERIODS * LIVE_WP_PERIOD_SEC
LIVE_WP_OT_PERIOD_SEC  <- 600
# Relocated-franchise codes in the schedules cache (old-city codes) -> the current codes used by
# CACHE_EPA_METRICS and pbp posteam. The margin rebuild maps schedule teams through this before
# the ratings lookup; without it every OAK/SD/STL game finds no ratings row (verified 2026-12-04:
# ~45 games a season through 2015 fell back to Elo alone). Same map as build_momentum_board.R.
LIVE_WP_FRANCHISE_MAP  <- RELOCATED_TEAM_CODES
# Significant digits for every number written to live_wp_model.json. Each fitted spec is
# written and read back at this precision before it is scored, so the CV, the final test and
# the parity sample all describe the rounded model that ships. 10 digits keep xgboost's 32-bit
# split thresholds exact (they need 9) and keep the file compact.
LIVE_WP_JSON_DIGITS    <- 10L
# GAM basis sizes (mgcv k): s(lead_scaled), and the frac_left / lead / ep_home / timeouts_diff
# margins of the te() surfaces. Chosen small for fit time on ~900k plays; the exported grids
# are much finer than the bases, so the grid error (reported) stays small.
LIVE_WP_GAM_K <- list(lead_scaled = 20L, frac = 8L, lead = 8L, ep = 6L, timeouts = 4L)
# Rows sampled to check an exported spec against its native model (GAM grid error, xgboost
# and nnet weight extraction); the errors are written to the report.
LIVE_WP_GRID_CHECK_ROWS <- 20000L
# xgboost base_score (probability). 0.5 makes the dumped trees' base margin logit(0.5) = 0;
# the exported base_margin is still measured from the fitted model, not assumed.
LIVE_WP_XGB_BASE_SCORE <- 0.5
# nnet weight cap (nnet's MaxNWts); the largest grid point has far fewer weights.
LIVE_WP_NNET_MAX_WEIGHTS <- 5000L
# nnet tuning runtime cut (deadline): each grid point is fitted on LIVE_WP_NNET_TUNE_ROWS plays
# sampled from the inner-training seasons, for at most LIVE_WP_NNET_TUNE_MAXIT iterations; only the
# refit of the picked point uses LIVE_WP_NNET_TRAIN_ROWS / LIVE_WP_NNET_MAXIT. One full-size fit took
# ~20 min per variant per fold, which would not fit the deadline over 9 fits x 2 variants.
LIVE_WP_NNET_TUNE_ROWS  <- 40000L
LIVE_WP_NNET_TUNE_MAXIT <- 150L

# ------------------------------------------------------------------------------------------
# Coverage defenders (front-office#341, NF-3; build_coverage_defenders.R)
# ------------------------------------------------------------------------------------------
# Player-level read for corners and safeties from Pro Football Reference weekly advanced
# defence stats (nflreadr::load_pfr_advstats(stat_type = "def"): targets, completions and
# yards allowed, as charted by PFR) and nflverse snap counts (CACHE_SNAP_COUNTS). There is no
# coverage-snap count in either source, so the deterrence denominator is ESTIMATED defensive
# snaps on pass plays: the player's defensive snaps in a game times the share of that game's
# opponent plays that were dropbacks (current-season play-by-play, CACHE_DNA_PBP).
# Tiers use the owner bars DETERRENCE_RANK_AT / DETERRENCE_EARLY_AT. Minimum samples are NOT
# set here: the builder derives them each run with the leader reliability study's split-half
# method (tools/leader_reliability_study.R, NFL_analytics#229), across players, current season
# only. The settings are the study's own: MIN_PLAYERS = 30 players per curve point, its
# defensive-snap grid GRID_DEF_SNAPS (here in estimated pass snaps) and its targets grid
# GRID_TARGETS, both per half; 1000 bootstrap resamples.
COVERAGE_MIN_PLAYERS_PER_POINT <- 30L
COVERAGE_N_BOOT    <- as.integer(Sys.getenv("COVERAGE_N_BOOT", "1000"))
COVERAGE_SEED      <- 341L
COVERAGE_GRID_PASS_SNAPS <- c(25, seq(50, 550, 50))   # = study GRID_DEF_SNAPS, per half
COVERAGE_GRID_TARGETS    <- seq(5, 80, 5)             # = study GRID_TARGETS, per half
# Snap-count positions that make a coverage defender, and the group each joins for its
# position norm. A generic "DB" takes the nflverse players table position (CB, or SAF / FS / SS
# / S for safety); a DB the table does not resolve is left out and counted.
COVERAGE_POSITION_GROUPS <- list(CB = "CB", S = c("S", "SAF", "FS", "SS"))
# pfr_id -> gsis_id link rate (players table) below which the stage stops instead of writing:
# the same bar as the live season lines export.
COVERAGE_MIN_ID_MATCH_RATE <- LIVE_SEASON_LINES_MIN_MATCH_RATE
# Published like rushing/ for #340: one file per player plus coverage/coverage_index.json, in a
# subfolder of WEB_DATA_DIR published with PIPELINE_OUTPUT_DIRS; not a WEB_DATA_FILES member.
WEB_COVERAGE_DIR        <- file.path(WEB_DATA_DIR, "coverage")
WEB_JSON_COVERAGE_INDEX <- file.path(WEB_COVERAGE_DIR, "coverage_index.json")

# ------------------------------------------------------------------------------------------
# Season Win Probability Added (front-office#400, WP-2; contract front-office#342)
# ------------------------------------------------------------------------------------------
# Built by build_wpa_dataset.R (Stage 14.4h) from the published game-flow archives
# (web/public/data/flow/<espn event id>.json, every play with the site's own situation-model
# home win probability, homeWp). No new model is fitted. None of these values is fitted from
# data: they are the contract's proposals (front-office docs/win-probability-added.md) and the
# owner's bars, written once here so the stage and its tests share them.
WPA_SCHEMA_VERSION    <- 1L
WPA_NEUTRAL_FLOOR     <- 0.1   # contract proposal: smallest importance used as a divisor
WPA_TOP_GAMES         <- 5L    # contract proposal: top_games per player
WPA_DIGITS            <- 4L    # contract rounding of published values
WPA_WP_DIGITS         <- 6L    # curve values in the game files
WPA_SAMPLE_UNIT       <- "plays"   # issue #400: plays on which the player is credited
# Reliability (owner rule 2026-12-09): ranked at split-half 0.7, early read at 0.5. Same
# split-half method and 30-player floor as tools/leader_reliability_study.R (#229) and the NBA
# build (front-office#343). Grid in credited plays per half.
WPA_RELIABILITY_RANKED     <- 0.7
WPA_RELIABILITY_EARLY_READ <- 0.5
WPA_MIN_PLAYERS_PER_POINT  <- 30L
WPA_GRID_PLAYS             <- seq(10, 300, by = 10)
# Players whose ESPN athlete id (flow files) does not map to a GSIS id (the id the site's
# player pages use) keep the ESPN id; below this rate the stage stops instead of writing.
WPA_MIN_ID_MATCH_RATE <- LIVE_SEASON_LINES_MIN_MATCH_RATE
WEB_JSON_PLAYER_WPA <- file.path(WEB_DATA_DIR, "player_wpa.json")
# One file per final game, in a subfolder of WEB_DATA_DIR published with PIPELINE_OUTPUT_DIRS
# (like defence/ and coverage/); not a WEB_DATA_FILES member.
WEB_WPA_GAMES_DIR   <- file.path(WEB_DATA_DIR, "wpa_games")
