# ==============================================================================
# Shared Walk-Forward Game-Table Builder (Phase A, model-quality remediation)
# Path: tools/backtest_common.R
#
# Extracted from tools/backtest_shrinkage_optimizer.R (2026-09-17) so a second
# consumer (tools/model_backtest_harness.R) can reuse the exact same no-lookahead
# walk-forward data assembly instead of a second, independently-typed copy of it
# (the class of drift this repo's CLAUDE.md warns about). backtest_shrinkage_
# optimizer.R itself was refactored in the same commit to call build_walkforward_
# games() below instead of its old inline loop - its own output (Brier/Sharpe
# figures) is unchanged by this refactor (verified by re-running it - see that
# script's own header/commit message).
#
# Assumes the CALLER has already done: source("config.R"); library(dplyr);
# source("team_ratings_engine.R") (for compute_power_rating_points());
# source("tools/forecast_engine.R") (for compute_game_forecast()). This file
# defines no top-level side effects beyond function definitions - safe to source()
# from any script.
#
# LOOKAHEAD-BIAS NOTE (unchanged from the original script): for every
# (season, week) snapshot, each team's rating is built ONLY from EPA rows dated
# strictly before that week's earliest game - a team's own same-week game can
# never leak into its own pre-game rating.
# ==============================================================================

# Atomic writes (NFL_analytics#416) for the accuracy-history helpers below: config.R loads
# them; loaded here too (function definitions only) when config.R ran from another folder.
if (!exists("write_rds_atomic", mode = "function")) {
  for (.aw in file.path(c(if (exists("PROJECT_DIR")) PROJECT_DIR, ".", ".."), "R", "atomic_write.R")) {
    if (file.exists(.aw)) { source(.aw, local = TRUE); break }
  }
  rm(.aw)
}

# ------------------------------------------------------------------------------------------
# Prior-season-final rating for every team, identical formula/inputs to team_ratings_engine.R's
# own prior_epa_ratings block. Cached per season by the caller if called in a loop (this function
# itself does no caching - callers should call it once per distinct season, not once per game).
# ------------------------------------------------------------------------------------------
build_prior_season_ratings <- function(epa, season, avg_plays_per_game) {
  prior_epa <- epa |>
    filter(season == !!(season - 1L)) |>
    arrange(team, game_date, week) |>
    group_by(team) |>
    slice_tail(n = 1) |>
    ungroup() |>
    select(team, off_epa_per_play_roll, def_epa_per_play_allowed_roll)

  if (nrow(prior_epa) == 0) return(data.frame(team = character(0), prior_season_rating = numeric(0)))

  league_avg_off_prior <- mean(prior_epa$off_epa_per_play_roll, na.rm = TRUE)
  league_avg_def_prior <- mean(prior_epa$def_epa_per_play_allowed_roll, na.rm = TRUE)

  prior_epa |>
    mutate(
      prior_season_rating = compute_power_rating_points(
        off_epa_per_play_roll, def_epa_per_play_allowed_roll,
        league_avg_off_prior, league_avg_def_prior, avg_plays_per_game
      )
    ) |>
    select(team, prior_season_rating)
}

# ------------------------------------------------------------------------------------------
# Every team's as-of "current_raw_rating" and real current-season games_played, using ONLY EPA
# rows strictly before cutoff_date (no lookahead).
#
# Also carries each team's latest as-of value of every column in config.R's
# SITUATIONAL_EPA_ROLL_COLS (Phase 4 model-quality remediation, situational-feature engineering)
# straight through, unchanged - these are NOT run through compute_power_rating_points() like
# off_epa_per_play_roll/def_epa_per_play_allowed_roll are (they aren't point-margin-scale
# ratings, just situational rates/EPA splits), just carried as their own as-of snapshot values
# for a candidate model's own feature engineering to use downstream.
# ------------------------------------------------------------------------------------------
build_week_snapshot <- function(epa, season, cutoff_date, avg_plays_per_game) {
  asof <- epa |> filter(game_date < cutoff_date)

  latest_asof <- asof |>
    arrange(team, game_date, week) |>
    group_by(team) |>
    slice_tail(n = 1) |>
    ungroup() |>
    select(team, off_epa_per_play_roll, def_epa_per_play_allowed_roll,
           dplyr::all_of(SITUATIONAL_EPA_ROLL_COLS))

  if (nrow(latest_asof) == 0) return(NULL)

  league_avg_off <- mean(latest_asof$off_epa_per_play_roll, na.rm = TRUE)
  league_avg_def <- mean(latest_asof$def_epa_per_play_allowed_roll, na.rm = TRUE)

  latest_asof <- latest_asof |>
    mutate(
      current_raw_rating = compute_power_rating_points(
        off_epa_per_play_roll, def_epa_per_play_allowed_roll,
        league_avg_off, league_avg_def, avg_plays_per_game
      )
    )

  games_played <- asof |>
    filter(season == !!season) |>
    count(team, name = "games_played")

  latest_asof |>
    left_join(games_played, by = "team") |>
    mutate(games_played = ifelse(is.na(games_played), 0L, games_played)) |>
    select(team, current_raw_rating, games_played, dplyr::all_of(SITUATIONAL_EPA_ROLL_COLS))
}

# ------------------------------------------------------------------------------------------
# build_walkforward_games(): the full walk-forward per-game table, K-independent (raw/prior
# ratings + games_played + actual outcome + moneylines), built ONCE and reused across every
# candidate a caller wants to compare - only the cheap blend/pnorm/metric math re-runs per
# candidate, not this data assembly.
#
# `epa` = CACHE_EPA_METRICS (readRDS + as.Date(game_date)); `completed` = CACHE_SCHEDULES filtered
# to non-NA home_score/away_score. `calibration_seasons` = integer vector of seasons to walk
# forward across (each must have a prior season present in `epa` for build_prior_season_ratings()
# to find real data, else that team falls back to prior_season_rating = 0 same as the live
# pipeline's own fallback).
#
# Adds `home_margin` (home_score - away_score) alongside the existing `home_win` (0/1) column -
# a strict superset of the original backtest_shrinkage_optimizer.R game table shape, needed by
# tools/derive_qb_injury_penalty.R's residual-based derivation (see that script). Existing
# consumers that only read home_win/home_ml/away_ml are unaffected.
#
# Ratings are looked up by the club's current code (config.R current_team_code()); the output keeps
# the schedule's own codes, for later joins. A team code with no ratings in any season stops the
# build. A game played before a team's first rating is left out, and those games are counted by
# season and team in a message, never dropped silently (NFL_analytics#488).
#
# `neutral` = config.R neutral_site_flags(); the ridge prediction reads it.
# ------------------------------------------------------------------------------------------
build_walkforward_games <- function(epa, completed, calibration_seasons, avg_plays_per_game) {
  game_rows <- list()
  row_i <- 0L

  completed$neutral <- neutral_site_flags(completed)
  in_range <- completed$season %in% calibration_seasons
  codes <- unique(c(completed$home_team[in_range], completed$away_team[in_range]))
  unknown <- codes[!current_team_code(codes) %in% epa$team]
  if (length(unknown) > 0L) {
    stop("build_walkforward_games: no ratings in any season for team code(s) ",
         paste(sort(unknown), collapse = ", "), call. = FALSE)
  }
  left_out <- list()

  for (s in calibration_seasons) {
    prior_ratings <- build_prior_season_ratings(epa, s, avg_plays_per_game)
    season_games  <- completed |> filter(season == s)
    weeks_this_season <- sort(unique(season_games$week))

    for (w in weeks_this_season) {
      week_games <- season_games |> filter(week == w)
      cutoff <- min(week_games$gameday, na.rm = TRUE)
      snap <- build_week_snapshot(epa, s, cutoff, avg_plays_per_game)
      if (is.null(snap)) {
        left_out[[length(left_out) + 1L]] <- data.frame(season = s, game_id = week_games$game_id, team = "every team")
        next
      }

      snap <- snap |> left_join(prior_ratings, by = "team") |>
        mutate(prior_season_rating = ifelse(is.na(prior_season_rating), 0, prior_season_rating))

      rating_lu       <- setNames(snap$current_raw_rating, snap$team)
      prior_lu        <- setNames(snap$prior_season_rating, snap$team)
      games_played_lu <- setNames(snap$games_played, snap$team)
      # Phase 4 (situational-feature engineering): one named lookup vector per
      # SITUATIONAL_EPA_ROLL_COLS column, built once per (season, week) snapshot - avoids
      # rebuilding these inside the per-game loop below.
      situational_lu <- setNames(
        lapply(SITUATIONAL_EPA_ROLL_COLS, function(cn) setNames(snap[[cn]], snap$team)),
        SITUATIONAL_EPA_ROLL_COLS
      )

      for (i in seq_len(nrow(week_games))) {
        g <- week_games[i, ]
        h <- g$home_team; a <- g$away_team
        hc <- current_team_code(h); ac <- current_team_code(a)
        unrated <- c(h, a)[is.na(rating_lu[c(hc, ac)])]
        if (length(unrated) > 0L) {
          left_out[[length(left_out) + 1L]] <- data.frame(season = s, game_id = g$game_id, team = unrated)
          next
        }

        row_i <- row_i + 1L
        row <- data.frame(
          season = s, week = w, game_id = g$game_id, gameday = g$gameday,
          home_team = h, away_team = a, neutral = g$neutral,
          home_raw = unname(rating_lu[hc]),   away_raw = unname(rating_lu[ac]),
          home_prior = unname(prior_lu[hc]),  away_prior = unname(prior_lu[ac]),
          home_gp = unname(games_played_lu[hc]), away_gp = unname(games_played_lu[ac]),
          home_win = as.integer(g$home_score > g$away_score),
          home_margin = g$home_score - g$away_score,
          home_ml = g$home_moneyline, away_ml = g$away_moneyline,
          stringsAsFactors = FALSE
        )
        # Phase 4: attach home_<col>/away_<col> for every situational rolling column.
        for (cn in SITUATIONAL_EPA_ROLL_COLS) {
          row[[paste0("home_", cn)]] <- unname(situational_lu[[cn]][hc])
          row[[paste0("away_", cn)]] <- unname(situational_lu[[cn]][ac])
        }
        game_rows[[row_i]] <- row
      }
    }
  }

  if (length(left_out) > 0L) {
    left_out <- bind_rows(left_out)
    for (s in unique(left_out$season)) {
      x <- left_out[left_out$season == s, ]
      n <- length(unique(x$game_id)); by_team <- table(x$team)
      message(sprintf("[build_walkforward_games] season %s: %d game%s left out, played before a team's first rating (%s)",
                      s, n, if (n == 1L) "" else "s", paste(names(by_team), by_team, collapse = ", ")))
    }
  }

  bind_rows(game_rows)
}

# ------------------------------------------------------------------------------------------
# Accuracy-History Cache Helpers (prep infra for accuracy_tracker.R, GitHub issue #4 /
# docs/SPEC_accuracy_trajectory_monitoring.md decision #6)
#
# These helpers own CACHE_ACCURACY_HISTORY's on-disk schema (see config.R's constant comment
# for the authoritative row-schema documentation - do not restate/duplicate it here, only
# reference it, same "single source of truth" discipline CLAUDE.md requires for constants).
# Assumes the caller has already done source("config.R"); library(dplyr). No top-level side
# effects beyond function definitions - safe to source() from any script, same convention as
# the rest of this file.
# ------------------------------------------------------------------------------------------

# Empty, correctly-typed accuracy-history data.frame (zero rows) - the shape every init/append
# call below conforms to. Exists as its own function (rather than inlined) so init and append
# can both build from the identical column-type definition instead of risking two independently-
# typed copies drifting apart.
empty_accuracy_history <- function() {
  data.frame(
    run_timestamp  = as.POSIXct(character(0)),
    season         = integer(0),
    overall_accuracy = numeric(0),
    overall_brier    = numeric(0),
    overall_logloss  = numeric(0),
    n_games_graded   = integer(0),
    ties_left_out    = character(0),
    tie_correction   = character(0),
    stringsAsFactors = FALSE
  ) |>
    dplyr::mutate(newly_graded_games = list())
}

# init_accuracy_history(): creates (and persists) an empty CACHE_ACCURACY_HISTORY cache file if
# one does not already exist. Idempotent - if a file already exists at that path this is a no-op
# that just returns it unchanged (does NOT overwrite/truncate real history). Returns the
# (possibly just-created) data.frame.
init_accuracy_history <- function() {
  if (file.exists(CACHE_ACCURACY_HISTORY)) {
    return(read_accuracy_history_file(CACHE_ACCURACY_HISTORY))
  }
  hist <- empty_accuracy_history()
  write_rds_atomic(hist, CACHE_ACCURACY_HISTORY)
  hist
}

# read_accuracy_history_file(): readRDS() of an existing history file, but a file that cannot
# be read stops with an error that names it and says to restore it (NFL_analytics#416). It is
# never replaced: append_accuracy_history() writes only through write_rds_atomic(append_only =
# TRUE), which also refuses to overwrite an unreadable file.
read_accuracy_history_file <- function(path) {
  tryCatch(readRDS(path), error = function(e) {
    stop(sprintf(paste0("accuracy history %s exists but cannot be read (%s). Restore it from the newest ",
                        "good copy in <BackupRoot>/nfl/<date>/ (tools/backup_accumulated_cache.ps1); ",
                        "do not delete it, a missing history restarts empty and its dated rows are lost."),
                 path, conditionMessage(e)), call. = FALSE)
  })
}

# load_accuracy_history(): reads the existing cache, or initializes+returns an empty one if this
# is the very first run (file doesn't exist yet) - the read-side counterpart callers should use
# instead of readRDS(CACHE_ACCURACY_HISTORY) directly, so "no history yet" never has to be
# special-cased by every caller.
load_accuracy_history <- function() {
  if (!file.exists(CACHE_ACCURACY_HISTORY)) return(init_accuracy_history())
  read_accuracy_history_file(CACHE_ACCURACY_HISTORY)
}

# append_accuracy_history(): appends one new row to CACHE_ACCURACY_HISTORY and persists the
# result, per decision #5/#6 - one row per run that detects newly-completed/graded games.
# Callers that detect nothing new graded since the last row should simply not call this (a
# true no-op run appends nothing, per decision #4's idempotency requirement) - this function
# itself always appends exactly one row when called.
#
# `newly_graded_games` = a data.frame for THIS run's newly-graded games only, with columns
# game_id/matchup/predicted_winner/actual_winner/correct/predicted_win_prob (see config.R's
# CACHE_ACCURACY_HISTORY comment for the full column-type spec) - typically 1 row, but may be
# >1 (e.g. a full Sunday slate graded in one pass).
# `overall_accuracy`/`overall_brier`/`overall_logloss`/`n_games_graded` = the CUMULATIVE
# season-to-date figures across all graded games for `season` as of this run, not just the
# incremental newly_graded_games rows - matches issue #2's grade_walkforward_games() output
# shape (overall_accuracy/overall_brier/overall_logloss scoped to all graded games so far).
#
# `ties_left_out` = game_keys of the season's tied games so far, joined by ";" ("" = none).
#
# Returns the full updated history data.frame (existing rows + the new one), already persisted
# to CACHE_ACCURACY_HISTORY.
append_accuracy_history <- function(season,
                                     newly_graded_games,
                                     overall_accuracy,
                                     overall_brier,
                                     overall_logloss,
                                     n_games_graded,
                                     run_timestamp = Sys.time(),
                                     ties_left_out = "") {
  existing <- load_accuracy_history()

  new_row <- data.frame(
    run_timestamp    = as.POSIXct(run_timestamp),
    season           = as.integer(season),
    overall_accuracy = as.numeric(overall_accuracy),
    overall_brier    = as.numeric(overall_brier),
    overall_logloss  = as.numeric(overall_logloss),
    n_games_graded   = as.integer(n_games_graded),
    ties_left_out    = as.character(ties_left_out),
    tie_correction   = NA_character_,
    stringsAsFactors = FALSE
  )
  new_row$newly_graded_games <- list(newly_graded_games)

  updated <- dplyr::bind_rows(existing, new_row)
  # Atomic and append-only (NFL_analytics#416): a failed write leaves the old file unchanged,
  # and a history with fewer rows than the file it replaces is refused.
  write_rds_atomic(updated, CACHE_ACCURACY_HISTORY, append_only = TRUE)
  updated
}

# summarise_graded_games(): the season's figures from its forecast games, one row per
# completed game (week, away_full, home_full, home_win_prob_prod, home_margin, ...).
#
# A tied game is left out of accuracy, Brier and log loss (NFL_analytics#460, owner
# decision 2026-12-21). It stays in per_game with actual_winner and correct NA, so a caller
# can still see that it was played. `n_graded` is the number of games behind the figures:
# use it, not nrow(per_game).
summarise_graded_games <- function(games) {
  games <- games |>
    mutate(
      home_win = ifelse(home_margin == 0, NA_integer_, as.integer(home_margin > 0)),
      predicted_home_win = home_win_prob_prod > 0.5,
      correct = as.integer(predicted_home_win == (home_win == 1L)),
      actual_winner = ifelse(home_win == 1L, home_full, away_full),
      predicted_winner = ifelse(predicted_home_win, home_full, away_full)
    )

  per_game <- games |>
    arrange(week, desc(home_win_prob_prod)) |>
    select(week, away_full, home_full, home_win_prob_prod, projected_margin, predicted_winner, actual_winner, correct, home_margin, ridge_fallback)

  graded <- games |> filter(!is.na(home_win))
  by_week <- graded |>
    group_by(week) |>
    summarise(
      n = dplyr::n(),
      accuracy = mean(correct),
      brier = mean((home_win_prob_prod - home_win)^2),
      .groups = "drop"
    )

  figure <- function(x) if (nrow(graded) == 0L) NA_real_ else mean(x)
  p <- pmin(pmax(graded$home_win_prob_prod, 1e-6), 1 - 1e-6)

  list(
    per_game = per_game, by_week = by_week, n_graded = nrow(graded),
    overall_accuracy = figure(graded$correct),
    overall_brier = figure((graded$home_win_prob_prod - graded$home_win)^2),
    overall_logloss = figure(-(graded$home_win * log(p) + (1 - graded$home_win) * log(1 - p)))
  )
}

# grade_walkforward_games(): full walk-forward grading of a season's completed games against
# the PRODUCTION ensemble formula (ridge Massey + Elo, QB-injury-adjusted, market-blended).
#
# Extracted verbatim (2026-10) from tools/weekly_accuracy_report.R's former inline body
# (~lines 64-148 as of that extraction) so a second consumer (the planned accuracy_tracker.R,
# issue #5) can call the exact same no-lookahead grading logic instead of a second,
# independently-typed copy of it (the class of drift this repo's CLAUDE.md warns about).
# weekly_accuracy_report.R itself is NOT yet wired to call this function (see issue #3 / 1b,
# a separate follow-up) — this extraction is a pure relocation, zero behavior change.
#
# FORMULA PARITY WITH PRODUCTION (must be kept in sync with team_ratings_engine.R's run_team_
# ratings() inner loop, ~lines 519-576, if that formula ever changes): Variant 1 (Issue #110,
# Owner Decision D2) computes 50% Ridge margin + 50% Elo margin (or 100% Ridge if Elo unavailable)
# via compute_game_forecast() from tools/forecast_engine.R, with zero fatigue term. Each margin
# includes the QB-injury penalty (config.R's QB_INJURY_RATING_PENALTY_PTS), margins are averaged,
# and home win probability is computed once via pnorm(projected_margin / NFL_MARGIN_SIGMA).
# Neutral games (config.R neutral_site_flags()) get no home term in either margin.
#
# Assumes the CALLER has already done everything build_walkforward_games() above assumes, PLUS:
# source("market_odds_engine.R") (american_to_prob()), source("tools/qb_injury_features.R")
# (get_qb_starter_table_weekly_only()/compute_qb_backup_flags()), source("tools/ridge_massey_model.R")
# (predict_ridge_massey_walkforward()), source("tools/elo_model.R") (run_elo_walkforward()).
#
# Args: `epa` = CACHE_EPA_METRICS (readRDS + as.Date(game_date)); `sch` = CACHE_SCHEDULES
# (readRDS + as.Date(gameday)), NOT pre-filtered to completed games (this function does that
# filtering itself, exactly as the original inline code did); `fatigue` = CACHE_FATIGUE_METRICS
# (readRDS, no transform); `season` = single integer season to grade (e.g. CURRENT_SEASON).
#
# Returns list(per_game, by_week, n_graded, overall_accuracy, overall_brier, overall_logloss),
# ties left out of the figures (see summarise_graded_games()) — the
# proposed shape from GitHub issue #2, used by the planned accuracy_tracker.R (issue #5).
# ------------------------------------------------------------------------------------------
grade_walkforward_games <- function(epa, sch, fatigue, season) {
  completed <- sch |> filter(!is.na(home_score), !is.na(away_score))
  avg_plays_per_game <- mean(epa$n_off_plays, na.rm = TRUE)

  # Include historical seasons strictly before `season` so predict_ridge_massey_walkforward()
  # has sufficient training history (>= 100 rows) instead of silently falling back to the
  # shrinkage blend for every game of the target season.
  first_hist_season <- MODERN_ERA_START_SEASON + 1L
  cal_seasons <- if (season > first_hist_season) first_hist_season:season else season

  all_games <- build_walkforward_games(epa, completed, calibration_seasons = cal_seasons, avg_plays_per_game)

  if (nrow(all_games) == 0) {
    return(list(
      per_game = all_games, by_week = data.frame(), n_graded = 0L, overall_accuracy = NA_real_,
      overall_brier = NA_real_, overall_logloss = NA_real_
    ))
  }

  # QB-backup flags (as-of, no lookahead — get_qb_starter_table_weekly_only()/compute_qb_backup_flags() only
  # use each team's OWN starts strictly before the week in question, per tools/qb_injury_
  # features.R's own header).
  starter_tbl <- get_qb_starter_table_weekly_only(MODERN_ERA_START_SEASON:season)
  qb_flags <- compute_qb_backup_flags(starter_tbl) |> select(season, week, team, qb_backup_started)
  all_games <- all_games |>
    left_join(qb_flags |> rename(home_qb_backup = qb_backup_started), by = c("season", "week", "home_team" = "team")) |>
    left_join(qb_flags |> rename(away_qb_backup = qb_backup_started), by = c("season", "week", "away_team" = "team"))

  # Devigged market odds removed per Phase 0/4 delinking
  # all_games$market_prob removed
  all_games$market_prob <- NA_real_

  # Elo run sequentially across full history THROUGH `season` (unlike model_backtest_harness.R's
  # historical-calibration run, which stops at season - 1 on purpose) so its sequential state is
  # properly warmed up including this season's own completed weeks.
  # NOTE: `.env$season` disambiguates the function argument from sch's own `season` column inside
  # this data-masked filter() — without it, `season <= season` would silently compare the column
  # to itself instead of to the function argument.
  elo_full_history <- sch |>
    filter(!is.na(home_score), !is.na(away_score),
           season >= MODERN_ERA_START_SEASON, season <= .env$season)
  elo_results <- run_elo_walkforward(elo_full_history, fatigue, ELO_K_FACTOR) |>
    select(game_id, elo_margin_pts, fatigue_adj)
  all_games <- all_games |> left_join(elo_results, by = "game_id")

  home_adj <- ifelse(is.na(all_games$home_qb_backup), 0, as.integer(all_games$home_qb_backup))
  away_adj <- ifelse(is.na(all_games$away_qb_backup), 0, as.integer(all_games$away_qb_backup))

  ridge_wf <- predict_ridge_massey_walkforward(all_games, return_fallback_flag = TRUE)
  all_games$ridge_margin_raw <- ridge_wf$margin
  all_games$ridge_fallback <- ridge_wf$used_fallback

  qb_shift <- -QB_INJURY_RATING_PENALTY_PTS * home_adj + QB_INJURY_RATING_PENALTY_PTS * away_adj
  ridge_margin <- all_games$ridge_margin_raw + qb_shift
  elo_margin   <- all_games$elo_margin_pts + qb_shift  # Fatigue term removed per Owner Decision D2
  elo_avail    <- !is.na(all_games$elo_margin_pts)

  if (!exists("compute_game_forecast", mode = "function")) {
    source("tools/forecast_engine.R")
  }
  forecast <- compute_game_forecast(
    ridge_margin  = ridge_margin,
    elo_margin    = elo_margin,
    elo_available = elo_avail
  )
  all_games$projected_margin   <- forecast$projected_margin
  all_games$home_win_prob_prod <- forecast$home_win_prob

  # Filter down to the target season's regular-season games for grading and reporting.
  # Postseason games still train the models above; their forecasts are graded on the
  # Postseason page (NFL_analytics#506).
  if (!exists("regular_season_rows", mode = "function")) source("R/regular_season.R")
  games <- regular_season_rows(all_games |> filter(season == .env$season), sch)

  if (nrow(games) == 0) {
    return(list(
      per_game = games, by_week = data.frame(), n_graded = 0L, overall_accuracy = NA_real_,
      overall_brier = NA_real_, overall_logloss = NA_real_
    ))
  }

  summarise_graded_games(
    games |> mutate(home_full = NFL_TEAMS[home_team], away_full = NFL_TEAMS[away_team])
  )
}
