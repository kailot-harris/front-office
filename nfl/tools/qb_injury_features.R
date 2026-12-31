# ==============================================================================
# QB-Injury / Backup-Starter Feature Builder (Phase 1, model-quality remediation)
# Path: tools/qb_injury_features.R
#
# First player-level data join in this repo (CLAUDE.md flags this as the highest
# join-mismatch risk area - four competing NFL player-ID schemes exist). VERIFIED
# LIVE 2026-09-17: nflreadr::load_depth_charts() is gsis_id-keyed (same primary key
# CACHE_ROSTERS/CACHE_INJURY_DATA already use), and is available back to season 2003
# (checked: load_depth_charts(seasons=2003) returns real rows), unlike
# nflreadr::load_injuries() (2009+ only, checked live: seasons < 2009 error
# "seasons >= 2009 are not all TRUE"). Since this feature is built ENTIRELY from
# load_depth_charts() (no injuries-cache join needed - see methodology below), no
# nflreadr::load_ff_playerids() crosswalk step is required here: there is no
# ID-scheme mixing to reconcile, which is itself a verified conclusion (not a
# skipped check) per CLAUDE.md's instruction to add a match-rate assertion at any
# join point that DOES mix schemes.
#
# METHODOLOGY: rather than relying on injury-report text (report_status is often a
# practice-participation label, not a clean game-status - see injury_scraper.R's
# coalesce(report_status, practice_status) - and only covers 2009+), this defines
# "backup QB started" directly and only from real depth-chart data: for team T in
# week W of season S, take the depth_team=="1" QB as that week's ACTUAL starter, and
# compare it to T's "primary QB as of week W" - the mode starter among T's OWN
# depth-chart rows strictly BEFORE week W this season (falling back to ALL of
# season S-1 if week W is T's first game of the season, e.g. week 1). Both windows
# are strictly in the past relative to week W - no lookahead. A mismatch means a
# real backup (for any reason - injury, benching, bye-adjacent rest) started that
# week; this is the decision-relevant signal for a rating adjustment regardless of
# the specific cause, and it is available pre-game in real time (depth charts are
# published before kickoff) so it is usable for live inference, not just backtesting.
#
# No top-level side effects beyond function definitions - safe to source() from any
# script (derive_qb_injury_penalty.R, model_backtest_harness.R, and
# team_ratings_engine.R's live QB-adjustment step all reuse these functions
# rather than each re-deriving their own version).
# ==============================================================================

# ------------------------------------------------------------------------------------------
# get_qb_starter_table(): one row per (season, week, team) = that week's listed starting QB,
# regular season only. Used by the backtest and derivation scripts. nflverse changed the
# depth-chart file in 2025 (NFL_analytics#489), so each season is read by its own layout:
#   weekly layout (seasons through 2024): season, week, club_code, position, depth_team,
#     game_type. The starter is the week's first depth_team == "1" QB row. club_code uses the
#     same abbreviations as config.R's NFL_TEAMS (checked 2026-09-17).
#   dated layout (2025 on): one full snapshot of every team per `dt` (UTC), with team, pos_abb,
#     pos_rank, and no season or week. The starter for a team's game is the pos_rank 1 QB in
#     that team's last snapshot listing one, STRICTLY BEFORE its own kickoff (gameday +
#     gametime, Eastern).
#     A snapshot taken at or after kickoff is never used: it may already show who played.
#     A snapshot older than QB_DEPTH_SNAPSHOT_MAX_AGE_DAYS at kickoff counts as missing.
# `schedule` lists the games to cover (season, week, game_type, gameday, gametime, home_team,
# away_team); pass completed games, since a game far in the future has no snapshot yet.
# Stops, never returns a short table, when a season has no games in the schedule, no QB rows, an
# unknown layout, starters for less than QB_DEPTH_MIN_COVERAGE of its scheduled team-weeks, or
# none at all for some week or team.
# ------------------------------------------------------------------------------------------
get_qb_starter_table <- function(seasons, schedule,
                                 load_fn = function(season) nflreadr::load_depth_charts(seasons = season)) {
  schedule <- as.data.frame(schedule)
  parts <- lapply(seasons, function(s) {
    games <- schedule[schedule$season %in% s & schedule$game_type %in% "REG", ]
    if (nrow(games) == 0L) stop(sprintf("get_qb_starter_table(): the schedule has no regular-season games for %d.", s))
    # as.data.frame() forces materialization, see qb_starters_weekly_layout().
    dc <- as.data.frame(load_fn(s))
    if (all(c("season", "week", "club_code", "position", "depth_team", "game_type", "gsis_id") %in% names(dc))) {
      starters <- qb_starters_weekly_layout(dc[dc$season %in% s, ])
    } else if (all(c("dt", "team", "gsis_id", "pos_abb", "pos_rank") %in% names(dc))) {
      starters <- qb_starters_dated_layout(dc, games)
    } else {
      stop(sprintf("get_qb_starter_table(): the %d depth-chart file has an unknown layout (columns: %s).",
                   s, paste(names(dc), collapse = ", ")))
    }
    check_qb_starter_coverage(starters, games, s)
    starters
  })
  dplyr::bind_rows(parts) |> dplyr::arrange(team, season, week)
}

qb_starters_weekly_layout <- function(dc) {
  # as.data.frame() forces materialization out of whatever backend object nflreadr/duckdb
  # returns (observed live: a lazy/data.table-flavored object that made dplyr::filter()'s NSE
  # resolve `position` as a missing standalone variable instead of a column reference when
  # called from inside a source()'d function - reproducible from team_ratings_engine.R's live
  # call path, not from a bare top-level script). Fully-qualified dplyr:: calls are defensive
  # against any filter()/arrange() masking from other packages this repo's stage scripts load
  # (e.g. market_odds_engine.R's library(tidyr)/library(stringr)).
  as.data.frame(dc) |>
    dplyr::filter(position == "QB", depth_team == "1", game_type == "REG") |>
    dplyr::distinct(season, week, club_code, .keep_all = TRUE) |>
    dplyr::transmute(season, week, team = club_code, gsis_id) |>
    dplyr::arrange(team, season, week)
}

qb_starters_dated_layout <- function(dc, games) {
  kickoff <- as.POSIXct(paste(games$gameday, games$gametime), format = "%Y-%m-%d %H:%M", tz = "America/New_York")
  if (anyNA(kickoff)) {
    stop(sprintf("qb_starters_dated_layout(): %d scheduled game(s) have no readable kickoff time.", sum(is.na(kickoff))))
  }
  qb <- dc[dc$pos_abb %in% "QB" & dc$pos_rank %in% 1L, c("dt", "team", "gsis_id")]
  qb$taken <- as.POSIXct(qb$dt, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  if (anyNA(qb$taken)) {
    stop(sprintf("qb_starters_dated_layout(): %d QB row(s) have an unreadable snapshot time.", sum(is.na(qb$taken))))
  }
  qb <- unique(qb)
  if (anyDuplicated(qb[c("team", "dt")])) {
    stop("qb_starters_dated_layout(): a snapshot lists two different starting QBs for one team.")
  }
  qb <- qb[order(qb$taken), ]

  team_weeks <- data.frame(season = rep(games$season, 2L), week = rep(games$week, 2L),
                           team = c(games$home_team, games$away_team), stringsAsFactors = FALSE)
  kickoff <- rep(kickoff, 2L)
  team_weeks$gsis_id <- vapply(seq_len(nrow(team_weeks)), function(i) {
    age_days <- as.numeric(difftime(kickoff[i], qb$taken, units = "days"))
    usable <- which(qb$team == team_weeks$team[i] & age_days > 0 & age_days <= QB_DEPTH_SNAPSHOT_MAX_AGE_DAYS)
    if (length(usable) == 0L) NA_character_ else as.character(qb$gsis_id[max(usable)])
  }, character(1))
  # A team-week with no usable snapshot gets no row, as in the weekly layout.
  team_weeks[!is.na(team_weeks$gsis_id), ] |> dplyr::arrange(team, season, week)
}

# Stops when a season's table is empty, far short of its schedule, or has nothing at all for a
# scheduled week or team. Matched on week and team, so a row for a team on its bye, or a team
# code the schedule does not know, never counts as coverage.
check_qb_starter_coverage <- function(starters, games, season) {
  known <- starters[!is.na(starters$gsis_id), ]
  if (nrow(known) == 0L) {
    stop(sprintf("get_qb_starter_table(): the %d depth-chart file gave no starting-quarterback rows.", season))
  }
  week <- rep(games$week, 2L)
  team <- c(games$home_team, games$away_team)
  covered <- paste(week, team) %in% paste(known$week, known$team)
  if (sum(covered) < QB_DEPTH_MIN_COVERAGE * length(covered)) {
    stop(sprintf("get_qb_starter_table(): %d has a starting quarterback for only %d of %d scheduled team-weeks.",
                 season, sum(covered), length(covered)))
  }
  empty <- c(paste("week", setdiff(week, week[covered]), recycle0 = TRUE), setdiff(team, team[covered]))
  if (length(empty) > 0L) {
    stop(sprintf("get_qb_starter_table(): %d has no starting quarterback at all for %s.", season, paste(empty, collapse = ", ")))
  }
  if (!all(covered)) {
    message(sprintf("get_qb_starter_table(): %d has no starting quarterback for %d of %d scheduled team-weeks; they get no adjustment.",
                    season, sum(!covered), length(covered)))
  }
  invisible(sum(covered))
}

# ------------------------------------------------------------------------------------------
# get_qb_starter_table_weekly_only(): the reader as it was before NFL_analytics#489. It returns
# no rows for 2025 and later, silently. ONLY the daily grading path uses it
# (tools/backtest_common.R, tools/backfill_prediction_log.R): moving that path to
# get_qb_starter_table() changes published accuracy figures, which is the owner's decision
# (owner, 2026-12-26: backtest only for now). Do not use it anywhere else.
# ------------------------------------------------------------------------------------------
get_qb_starter_table_weekly_only <- function(seasons,
                                             load_fn = function(seasons) nflreadr::load_depth_charts(seasons = seasons)) {
  qb_starters_weekly_layout(load_fn(seasons))
}

# ------------------------------------------------------------------------------------------
# compute_qb_backup_flags(): adds primary_qb_asof (mode of the team's own starts strictly
# before this week, falling back to the entirety of the prior season) and qb_backup_started
# (this week's actual starter != primary_qb_asof) to a get_qb_starter_table() output.
# Deliberately a plain per-team loop, not a vectorized window function - the data is small
# (~32 teams x ~18 weeks x ~23 seasons, a few thousand rows) and the loop keeps the "strictly
# before this row" windowing unambiguous and easy to audit for lookahead bugs, which matters
# more here than micro-performance (see this repo's no-lookahead-audit convention).
# ------------------------------------------------------------------------------------------
compute_qb_backup_flags <- function(starter_tbl) {
  if (nrow(starter_tbl) == 0L) {
    return(data.frame(season = integer(0), week = integer(0), team = character(0),
                      gsis_id = character(0), primary_qb_asof = character(0),
                      qb_backup_started = logical(0), stringsAsFactors = FALSE))
  }
  teams <- unique(starter_tbl$team)
  out <- vector("list", length(teams))

  for (ti in seq_along(teams)) {
    t <- teams[ti]
    sub <- starter_tbl |> dplyr::filter(team == t) |> dplyr::arrange(season, week)
    n <- nrow(sub)
    primary <- character(n)
    backup_started <- rep(NA, n)

    for (i in seq_len(n)) {
      s <- sub$season[i]; w <- sub$week[i]
      window <- sub[sub$season == s & sub$week < w, ]
      if (nrow(window) == 0) window <- sub[sub$season == s - 1L, ]

      if (nrow(window) == 0 || is.na(sub$gsis_id[i])) {
        primary[i] <- NA_character_
        backup_started[i] <- NA
      } else {
        tab <- sort(table(window$gsis_id), decreasing = TRUE)
        primary[i] <- names(tab)[1]
        backup_started[i] <- sub$gsis_id[i] != primary[i]
      }
    }

    sub$primary_qb_asof <- primary
    sub$qb_backup_started <- backup_started
    out[[ti]] <- sub
  }

  bind_rows(out)
}

# ------------------------------------------------------------------------------------------
# Live use of the same rule (NFL_analytics#490), called by team_ratings_engine.R's
# get_live_qb_backup_flags().
# live_qb_charts(): the first-listed quarterbacks in the charts published by `at`, without the rows the
#   reader stop()s on. A backtest should stop there; a live forecast should lose one chart, not every
#   team's adjustment. A row with no readable time or no team is left out. A chart listing two
#   different starters for a team counts as naming none (id NA), like a first-listed row without an id.
# qb_starters_finished_games(): starters for a season's finished regular-season games. A game
#   with no week or kickoff time, or a team without a usable chart before its game, is left out: the rule
#   then uses that team's other games this season, or last season if there are none, because that is what
#   compute_qb_backup_flags() does. (A backtest stops earlier if a team has no start all season:
#   check_qb_starter_coverage().) `note` is called with a message naming whatever either function leaves out.
# qb_starters_now(): each NFL_TEAMS team's starter if it kicked off at `at`, so the reader's rules hold
#   (last snapshot before `at`, no older than QB_DEPTH_SNAPSHOT_MAX_AGE_DAYS). No row = not known.
# live_qb_backup_flags(): adds the current starters as one more week after the finished games in
#   `starts` and lets compute_qb_backup_flags() decide, so the live rule cannot drift from the
#   backtested one. One flag per NFL_TEAMS abbreviation, NA where no starter is known.
# Playoff games: the usual starter is still the regular season's. The backtest has no playoff rows.
# check_qb_starter_coverage() is not used here: it stop()s for the whole league, which is right for
# a backtest, while a live forecast should lose the adjustment only for the team without a starter.
# ------------------------------------------------------------------------------------------
# depth_chart_problem(): why a loaded depth chart cannot be used, or NULL if it can (NFL_analytics#491).
#   nflreadr does not fail when it cannot download a file: it returns a table with no rows and no columns.
# ------------------------------------------------------------------------------------------
depth_chart_problem <- function(charts) {
  need <- c("dt", "team", "gsis_id", "pos_abb", "pos_rank")
  if (!is.data.frame(charts)) return("it is not a table")
  if (nrow(charts) == 0L) return("the source returned an empty table (0 rows), as it does when the file cannot be downloaded")
  lacking <- setdiff(need, names(charts))
  if (length(lacking) > 0L) return(paste("it lacks columns:", paste(lacking, collapse = ", ")))
  if (!any(charts$pos_abb %in% "QB" & charts$pos_rank %in% 1L)) return("it names no first-listed quarterback")
  NULL
}

live_qb_charts <- function(charts, at, season, note = message) {
  qb <- charts[charts$pos_abb %in% "QB" & charts$pos_rank %in% 1L, c("dt", "team", "gsis_id", "pos_abb", "pos_rank")]
  taken <- as.POSIXct(qb$dt, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  lost <- is.na(taken) | is.na(qb$team)
  if (any(lost)) {
    note(sprintf("%d starting-quarterback row(s) in the %d depth charts have no readable time or no team and are left out (teams: %s).",
                 sum(lost), season, paste(unique(qb$team[lost]), collapse = ", ")))
  }
  qb <- unique(qb[!lost & taken <= at, ])
  key <- paste(qb$team, qb$dt)
  clash <- key %in% key[duplicated(key)]
  if (any(clash)) {
    dts <- tapply(qb$dt[clash], qb$team[clash], function(d) sprintf("(%d, latest %s)", length(unique(d)), max(d)))
    note(sprintf("Depth charts for %d that list two different starting quarterbacks count as naming none: %s.",
                 season, paste(names(dts), dts, collapse = ", ")))
    qb$gsis_id[clash] <- NA
  }
  unique(qb)
}

finished_season_games <- function(sch, season) {
  games <- as.data.frame(sch)
  games[games$season %in% season & games$game_type %in% "REG" & !is.na(games$home_score) & !is.na(games$away_score), ]
}

qb_starters_finished_games <- function(charts, sch, season, teams = names(NFL_TEAMS), note = message) {
  absent <- setdiff(c("season", "week", "game_type", "gameday", "gametime", "home_team", "away_team", "home_score", "away_score"), names(sch))
  if (length(absent) > 0L) stop("the schedule lacks: ", paste(absent, collapse = ", "))
  games <- finished_season_games(sch, season)
  games <- games[games$home_team %in% teams | games$away_team %in% teams, ]
  kickoff <- as.POSIXct(paste(games$gameday, games$gametime), format = "%Y-%m-%d %H:%M", tz = "America/New_York")
  lost <- is.na(kickoff) | is.na(games$week)
  if (any(lost)) {
    note(sprintf("Finished %d games with no week or no readable kickoff time are left out of the quarterback comparison: %s.",
                 season, paste0(games$away_team[lost], " at ", games$home_team[lost], " (week ", games$week[lost], ")", collapse = ", ")))
  }
  games <- games[!lost, ]
  starts <- qb_starters_dated_layout(charts, games)

  played <- data.frame(week = rep(games$week, 2L), team = c(games$home_team, games$away_team), stringsAsFactors = FALSE)
  gap <- played[played$team %in% teams & !paste(played$team, played$week) %in% paste(starts$team, starts$week), ]
  if (nrow(gap) > 0L) {
    weeks <- tapply(gap$week, gap$team, function(w) paste0(if (length(w) > 1L) "weeks " else "week ", paste(sort(w), collapse = ", ")))
    note(sprintf("No usable depth chart before these finished %d games, which are left out of the quarterback comparison: %s.",
                 season, paste(names(weeks), weeks, collapse = "; ")))
  }
  starts
}

qb_starters_now <- function(charts, season, week, at) {
  teams <- names(NFL_TEAMS)
  home <- seq_len(length(teams) / 2)
  # The reader's kickoff times are whole minutes: round up, so a chart from seconds ago counts
  # (live_qb_charts() has already dropped anything later than `at`).
  at <- as.POSIXct(ceiling(as.numeric(at) / 60) * 60, origin = "1970-01-01", tz = "UTC")
  qb_starters_dated_layout(charts, data.frame(
    season = season, week = week, gameday = format(at, "%Y-%m-%d", tz = "America/New_York"),
    gametime = format(at, "%H:%M", tz = "America/New_York"),
    home_team = teams[home], away_team = teams[-home], stringsAsFactors = FALSE))
}

live_qb_backup_flags <- function(starts, charts, season, at) {
  next_week <- max(c(0, starts$week)) + 1
  flags <- compute_qb_backup_flags(rbind(starts, qb_starters_now(charts, season, next_week, at)))
  flags <- flags[flags$season == season & flags$week == next_week, ]
  setNames(flags$qb_backup_started[match(names(NFL_TEAMS), flags$team)], names(NFL_TEAMS))
}
