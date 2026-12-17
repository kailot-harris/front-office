# ==============================================================================
# export_postseason.R  (front-office#288, PA-2: NBA Postseason page)
#
# Writes web/public/data/postseason.json (WEB_JSON_POSTSEASON): the real NBA
# postseason for MATCHUPS_HOOPR_SEASON, read off the season schedule cache
# (CACHE_MATCHUPS_SCHEDULE, hoopR::load_nba_schedule): the play-in games
# (season_type 5) and the four best-of-7 rounds (season_type 3), with each
# series' state, the model's series prediction and, once a series ends, that
# prediction graded against the result.
#
# This is NOT the Playoff Simulator (/playoffs). That page simulates chosen
# matchups from the current team profiles. This file only ever holds games the
# NBA has actually scheduled; before the first play-in or playoff game is on the
# schedule, `status` is "not_set" and every round is empty.
#
# Rounds. ESPN's competition type on each game (type_abbreviation RD16, QTR,
# SEMI, FINAL) names the round. Where it is missing, the round is inferred: the
# series are taken in order of their first game, and a series is one round past
# the latest round either team has already played.
#
# Series predictions (frozen, append-only). The prediction is the Playoff
# Simulator's own best-of-7 Monte Carlo (simulate_matchup() in
# playoff_simulator.R, read out of that file and evaluated here, never edited)
# on the team profiles in playoff_series_matchups.json, with home court to the
# team hosting Game 1. It is recorded ONLY while every game of the series is
# still ahead (now < Game 1 tip-off). Every recorded prediction goes into
# `prediction_log`, which is read back from the previous postseason.json and
# carried forward unchanged: a prediction is never recomputed, replaced or
# dropped once written. A series whose Game 1 tipped off before any prediction
# was recorded is shown with prediction = null and is not graded.
#
# Play-in games are single games. Their forecast is the forecast ledger's
# "genuine" row (forecast_ledger.json, made before tip-off and itself
# append-only), so a play-in grade always agrees with the published ledger.
# A play-in game with no genuine row is shown but not graded.
#
# Sourcing defines functions only; run_full_pipeline.R calls
# run_export_postseason().
# ==============================================================================

if (!exists("WEB_JSON_POSTSEASON") || !exists("NBA_TEAM_CROSSWALK")) source("config.R")
if (!exists("write_atomic", mode = "function")) source(file.path("R", "atomic_write.R"))
if (!exists("log_warn", mode = "function")) {
  log_warn <- function(msg, ...) message("[WARN] ", msg)
}
`%||%` <- function(a, b) if (is.null(a)) b else a

POSTSEASON_SCHEMA_VERSION <- 1L
POSTSEASON_ROUNDS <- list(
  list(code = "R1",  key = "first_round",           label = "First Round",            espn = "RD16"),
  list(code = "R2",  key = "conference_semifinals", label = "Conference Semifinals",  espn = "QTR"),
  list(code = "CF",  key = "conference_finals",     label = "Conference Finals",      espn = "SEMI"),
  list(code = "FIN", key = "finals",                label = "NBA Finals",             espn = "FINAL")
)
POSTSEASON_SEASON_TYPE_PLAYOFF <- 3L
POSTSEASON_SEASON_TYPE_PLAY_IN <- 5L
POSTSEASON_WINS_TO_ADVANCE     <- 4L

.ps_iso <- function(t) if (length(t) != 1L || is.na(t)) NA_character_ else format(as.POSIXct(t), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
.ps_parse_utc <- function(x) {
  x <- as.character(x)
  out <- as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  miss <- is.na(out) & !is.na(x)
  if (any(miss)) out[miss] <- as.POSIXct(x[miss], format = "%Y-%m-%dT%H:%MZ", tz = "UTC")
  out
}

# ESPN abbreviation -> pipeline team code (GS -> GSW, NY -> NYK, ...), NA for a non-NBA side
# (All-Star teams, TBD placeholders).
ps_team_code <- function(espn_abbr, crosswalk = NBA_TEAM_CROSSWALK) {
  espn_abbr <- as.character(espn_abbr)
  out <- crosswalk$team[match(espn_abbr, crosswalk$espn_abbr)]
  direct <- is.na(out) & espn_abbr %in% crosswalk$team
  out[direct] <- espn_abbr[direct]
  out
}

# Normalise a hoopR schedule (CACHE_MATCHUPS_SCHEDULE) into one row per game with the
# columns this stage uses. Placeholder and non-NBA games are dropped.
ps_games <- function(sched, crosswalk = NBA_TEAM_CROSSWALK) {
  s <- as.data.frame(sched, stringsAsFactors = FALSE)
  col <- function(n, default = NA) if (n %in% names(s)) s[[n]] else rep(default, nrow(s))
  tip <- .ps_parse_utc(col("date", NA_character_))
  completed <- as.logical(col("status_type_completed", NA))
  state <- as.character(col("status_type_state", NA_character_))
  completed[is.na(completed)] <- state[is.na(completed)] %in% "post"
  g <- data.frame(
    game_id     = as.character(col("game_id", NA_character_)),
    season_type = as.integer(col("season_type", NA_integer_)),
    round_espn  = as.character(col("type_abbreviation", NA_character_)),
    notes       = as.character(col("notes_headline", "")),
    game_date   = as.character(col("game_date", NA_character_)),
    home        = ps_team_code(col("home_abbreviation", NA_character_), crosswalk),
    away        = ps_team_code(col("away_abbreviation", NA_character_), crosswalk),
    home_name   = as.character(col("home_display_name", NA_character_)),
    away_name   = as.character(col("away_display_name", NA_character_)),
    home_score  = suppressWarnings(as.integer(col("home_score", NA_integer_))),
    away_score  = suppressWarnings(as.integer(col("away_score", NA_integer_))),
    completed   = completed,
    espn_state  = state,
    stringsAsFactors = FALSE
  )
  g$tip <- tip
  g <- g[!is.na(g$home) & !is.na(g$away) & !is.na(g$game_id), , drop = FALSE]
  g$home_score[!g$completed] <- NA_integer_
  g$away_score[!g$completed] <- NA_integer_
  g[order(g$tip, g$game_id), , drop = FALSE]
}

ps_game_state <- function(completed, espn_state, tip, now) {
  if (isTRUE(completed)) return("final")
  if (identical(espn_state, "in")) return("in_progress")
  if (!is.na(tip) && as.numeric(now) >= as.numeric(tip)) return("in_progress")
  "scheduled"
}

ps_winner <- function(home, away, home_score, away_score) {
  if (is.na(home_score) || is.na(away_score) || home_score == away_score) return(NA_character_)
  if (home_score > away_score) home else away
}

# Regular-season W-L per team from completed regular-season games (the NBA Cup final,
# type CC, does not count in the standings).
ps_records <- function(games) {
  reg <- games[games$season_type %in% 2L & games$completed & !(games$round_espn %in% "CC"), , drop = FALSE]
  out <- list()
  for (t in sort(unique(c(reg$home, reg$away)))) {
    h <- reg[reg$home == t, , drop = FALSE]; a <- reg[reg$away == t, , drop = FALSE]
    w <- sum(h$home_score > h$away_score) + sum(a$away_score > a$home_score)
    l <- sum(h$home_score < h$away_score) + sum(a$away_score < a$home_score)
    out[[t]] <- sprintf("%d-%d", w, l)
  }
  out
}

ps_conference_of <- function(team, conferences) {
  v <- conferences[[team]]
  if (is.null(v) || is.na(v)) NA_character_ else as.character(v)
}

.ps_team <- function(team, names, records, conferences) {
  list(team = team,
       name = names[[team]] %||% team,
       conference = ps_conference_of(team, conferences),
       record = records[[team]] %||% NA_character_)
}

# Group playoff games into series (one per pair of teams) and assign each a round.
ps_series_frames <- function(po) {
  if (!nrow(po)) return(list())
  key <- ifelse(po$home < po$away, paste(po$home, po$away, sep = "_"), paste(po$away, po$home, sep = "_"))
  po$pair <- key
  firsts <- vapply(split(as.numeric(po$tip), po$pair), function(x) if (all(is.na(x))) Inf else min(x, na.rm = TRUE), 0)
  pairs <- names(sort(firsts))
  espn_round <- setNames(vapply(POSTSEASON_ROUNDS, `[[`, "", "espn"), vapply(POSTSEASON_ROUNDS, `[[`, "", "code"))
  team_round <- list()
  out <- list()
  for (p in pairs) {
    g <- po[po$pair == p, , drop = FALSE]
    g <- g[order(g$tip, g$game_id), , drop = FALSE]
    teams <- strsplit(p, "_", fixed = TRUE)[[1]]
    inferred <- max(team_round[[teams[1]]] %||% 0L, team_round[[teams[2]]] %||% 0L) + 1L
    labelled <- match(stats::na.omit(g$round_espn)[1], espn_round)
    rnd <- if (!is.na(labelled)) labelled else inferred
    team_round[[teams[1]]] <- rnd; team_round[[teams[2]]] <- rnd
    if (rnd > length(POSTSEASON_ROUNDS)) {
      log_warn(sprintf("export_postseason: series %s falls past the Finals; left out", p))
      next
    }
    out[[length(out) + 1L]] <- list(pair = p, round = as.integer(rnd), games = g)
  }
  out
}

.ps_read_json <- function(path) {
  if (is.null(path) || !file.exists(path)) return(NULL)
  tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) {
    log_warn(sprintf("export_postseason: %s could not be parsed (%s)", path, conditionMessage(e)))
    NULL
  })
}

.ps_ledger_genuine <- function(ledger) {
  out <- list()
  for (r in ledger$rows %||% list()) if (identical(r$kind, "genuine")) out[[as.character(r$game_id)]] <- r
  out
}

# Build the postseason list.
#   sched         hoopR schedule for `season` (CACHE_MATCHUPS_SCHEDULE)
#   previous      parsed previous postseason.json (or NULL): its prediction_log is carried forward
#   predict_fn    function(team_a, team_b) -> list(team_a_win_probability, expected_games) or NULL;
#                 team_a has home court. Called only for a series none of whose games has started.
#   ledger        parsed forecast_ledger.json (or NULL), for the play-in forecasts
#   conferences   named list team -> "East"/"West"
#   model_inputs_generated_at  generated_at of the team profiles predict_fn uses (recorded with
#                 each new prediction)
build_postseason <- function(sched, previous = NULL, predict_fn = NULL, ledger = NULL,
                             conferences = list(), model_inputs_generated_at = NA_character_,
                             season = MATCHUPS_HOOPR_SEASON, now = Sys.time()) {
  games <- ps_games(sched)
  names_map <- list()
  for (i in seq_len(nrow(games))) {
    if (!is.na(games$home_name[i])) names_map[[games$home[i]]] <- games$home_name[i]
    if (!is.na(games$away_name[i])) names_map[[games$away[i]]] <- games$away_name[i]
  }
  records <- ps_records(games)
  reg <- games[games$season_type %in% 2L & !(games$round_espn %in% "CC"), , drop = FALSE]
  play_in <- games[games$season_type %in% POSTSEASON_SEASON_TYPE_PLAY_IN, , drop = FALSE]
  po <- games[games$season_type %in% POSTSEASON_SEASON_TYPE_PLAYOFF, , drop = FALSE]
  team <- function(t) .ps_team(t, names_map, records, conferences)

  # --- prediction log: carried forward verbatim from the previous file (same season only) ---
  log_rows <- list()
  if (!is.null(previous) && identical(as.integer(previous$season %||% NA), as.integer(season))) {
    log_rows <- previous$prediction_log %||% list()
  }
  log_by_id <- list()
  for (r in log_rows) if (is.null(log_by_id[[r$series_id]])) log_by_id[[r$series_id]] <- r

  # --- play-in ----------------------------------------------------------------------------
  genuine <- .ps_ledger_genuine(ledger)
  pi_graded <- 0L; pi_correct <- 0L
  play_in_games <- lapply(seq_len(nrow(play_in)), function(i) {
    x <- play_in[i, , drop = FALSE]
    state <- ps_game_state(x$completed, x$espn_state, x$tip, now)
    winner <- if (state == "final") ps_winner(x$home, x$away, x$home_score, x$away_score) else NA_character_
    forecast <- NULL
    gr <- genuine[[x$game_id]]
    if (!is.null(gr) && identical(as.character(gr$home_team), x$home) &&
        !is.null(gr$home_win_probability) && !is.na(.ps_parse_utc(gr$forecast_generated_at)) &&
        (is.na(x$tip) || as.numeric(.ps_parse_utc(gr$forecast_generated_at)) < as.numeric(x$tip))) {
      forecast <- list(home_win_probability = as.numeric(gr$home_win_probability),
                       generated_at = as.character(gr$forecast_generated_at))
    }
    correct <- NA
    if (state == "final" && !is.na(winner) && !is.null(forecast)) {
      correct <- (forecast$home_win_probability >= 0.5) == (winner == x$home)
      pi_graded <<- pi_graded + 1L
      if (correct) pi_correct <<- pi_correct + 1L
    }
    h <- team(x$home); a <- team(x$away)
    list(game_id = x$game_id,
         conference = if (identical(h$conference, a$conference)) h$conference else NA_character_,
         game_date = x$game_date,
         tipoff = .ps_iso(x$tip),
         state = state,
         home = h, away = a,
         home_score = if (state == "final") x$home_score else NA_integer_,
         away_score = if (state == "final") x$away_score else NA_integer_,
         winner = winner,
         forecast = forecast %||% NA,
         forecast_correct = correct)
  })

  # --- series -----------------------------------------------------------------------------
  frames <- ps_series_frames(po)
  new_log <- list()
  s_graded <- 0L; s_correct <- 0L; s_complete <- 0L
  series_by_round <- lapply(seq_along(POSTSEASON_ROUNDS), function(i) list())
  for (fr in frames) {
    g <- fr$games
    team_a <- g$home[1]; team_b <- g$away[1]  # team_a hosts Game 1: home court
    first_tip <- g$tip[1]
    states <- vapply(seq_len(nrow(g)), function(i) ps_game_state(g$completed[i], g$espn_state[i], g$tip[i], now), "")
    wins_a <- 0L; wins_b <- 0L; winner <- NA_character_
    game_rows <- list()
    for (i in seq_len(nrow(g))) {
      x <- g[i, , drop = FALSE]
      w <- if (states[i] == "final") ps_winner(x$home, x$away, x$home_score, x$away_score) else NA_character_
      if (!is.na(winner)) {
        # Series already decided: an unplayed "if necessary" game left on the schedule is not shown.
        if (states[i] != "final") next
      }
      if (!is.na(w)) { if (w == team_a) wins_a <- wins_a + 1L else wins_b <- wins_b + 1L }
      game_rows[[length(game_rows) + 1L]] <- list(
        game_id = x$game_id, game_number = length(game_rows) + 1L, game_date = x$game_date,
        tipoff = .ps_iso(x$tip), state = states[i], home_team = x$home, away_team = x$away,
        home_score = if (states[i] == "final") x$home_score else NA_integer_,
        away_score = if (states[i] == "final") x$away_score else NA_integer_,
        winner = w)
      if (is.na(winner) && wins_a >= POSTSEASON_WINS_TO_ADVANCE) winner <- team_a
      if (is.na(winner) && wins_b >= POSTSEASON_WINS_TO_ADVANCE) winner <- team_b
    }
    started <- any(states != "scheduled")
    sid <- sprintf("%d_%s", as.integer(season), fr$pair)

    # Freeze: record a prediction only before Game 1, and only once.
    logged <- log_by_id[[sid]]
    if (is.null(logged) && !started && !is.na(first_tip) && as.numeric(now) < as.numeric(first_tip) &&
        is.function(predict_fn)) {
      p <- tryCatch(predict_fn(team_a, team_b), error = function(e) {
        log_warn(sprintf("export_postseason: no prediction for %s (%s)", sid, conditionMessage(e)))
        NULL
      })
      if (!is.null(p) && !is.null(p$team_a_win_probability) && is.finite(p$team_a_win_probability)) {
        logged <- list(series_id = sid, team_a = team_a, team_b = team_b,
                       team_a_win_probability = round(as.numeric(p$team_a_win_probability), 4),
                       expected_games = if (is.null(p$expected_games)) NA_real_ else round(as.numeric(p$expected_games), 2),
                       generated_at = .ps_iso(now),
                       first_game_tipoff = .ps_iso(first_tip),
                       model = "playoff_simulator",
                       model_inputs_generated_at = as.character(model_inputs_generated_at %||% NA_character_))
        log_by_id[[sid]] <- logged
        new_log[[length(new_log) + 1L]] <- logged
      }
    }
    prediction <- NULL
    if (!is.null(logged)) {
      pa <- as.numeric(logged$team_a_win_probability)
      if (!identical(as.character(logged$team_a), team_a)) pa <- 1 - pa
      gen <- .ps_parse_utc(logged$generated_at)
      before_tip <- !is.na(gen) && !is.na(first_tip) && as.numeric(gen) < as.numeric(first_tip)
      if (before_tip) {
        prediction <- list(team_a_win_probability = round(pa, 4),
                           expected_games = logged$expected_games %||% NA_real_,
                           generated_at = as.character(logged$generated_at))
      } else {
        log_warn(sprintf("export_postseason: logged prediction for %s is not before Game 1; not shown", sid))
      }
    }
    state <- if (!is.na(winner)) "complete" else if (started) "in_progress" else "scheduled"
    correct <- NA
    if (state == "complete") {
      s_complete <- s_complete + 1L
      if (!is.null(prediction)) {
        correct <- (prediction$team_a_win_probability >= 0.5) == (winner == team_a)
        s_graded <- s_graded + 1L
        if (correct) s_correct <- s_correct + 1L
      }
    }
    ta <- team(team_a); tb <- team(team_b)
    series_by_round[[fr$round]][[length(series_by_round[[fr$round]]) + 1L]] <- list(
      series_id = sid,
      conference = if (fr$round < length(POSTSEASON_ROUNDS) && identical(ta$conference, tb$conference)) ta$conference else NA_character_,
      state = state,
      team_a = ta, team_b = tb,
      wins_a = wins_a, wins_b = wins_b,
      winner = winner,
      first_game_tipoff = .ps_iso(first_tip),
      games = game_rows,
      prediction = prediction %||% NA,
      prediction_correct = correct)
  }

  rounds <- lapply(seq_along(POSTSEASON_ROUNDS), function(i) {
    rd <- POSTSEASON_ROUNDS[[i]]
    list(code = rd$code, key = rd$key, label = rd$label, series = series_by_round[[i]])
  })
  finals <- series_by_round[[length(POSTSEASON_ROUNDS)]]
  status <- if (!nrow(po) && !nrow(play_in)) "not_set"
            else if (length(finals) && all(vapply(finals, function(s) identical(s$state, "complete"), TRUE))) "complete"
            else "in_progress"
  n_series <- sum(lengths(series_by_round))
  list(schema_version = POSTSEASON_SCHEMA_VERSION,
       sport = "nba",
       season = as.integer(season),
       season_label = sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L),
       generated_at = .ps_iso(now),
       status = status,
       regular_season_complete = nrow(reg) > 0 && all(reg$completed),
       play_in = list(games = play_in_games),
       rounds = rounds,
       summary = list(play_in_games = length(play_in_games),
                      play_in_final = sum(vapply(play_in_games, function(x) identical(x$state, "final"), TRUE)),
                      play_in_graded = pi_graded, play_in_correct = pi_correct,
                      series_total = n_series, series_complete = s_complete,
                      series_graded = s_graded, series_correct = s_correct),
       prediction_log = c(log_rows, new_log))
}

# simulate_matchup() as defined in playoff_simulator.R, read out of that file without running
# the rest of the script (which rebuilds and rewrites the simulator's own outputs).
ps_load_simulate_matchup <- function(simulator_file = "playoff_simulator.R") {
  exprs <- parse(simulator_file, keep.source = FALSE)
  for (e in exprs) {
    if (is.call(e) && as.character(e[[1]]) %in% c("<-", "=") && identical(e[[2]], as.name("simulate_matchup"))) {
      env <- new.env(parent = globalenv())
      eval(e, envir = env)
      return(get("simulate_matchup", envir = env))
    }
  }
  stop("export_postseason: simulate_matchup() not found in ", simulator_file)
}

# A predict_fn over the simulator's team profiles. The global RNG state is restored afterwards:
# simulate_matchup() seeds it for reproducible series results.
ps_simulator_predict_fn <- function(profiles, simulate_matchup_fn) {
  function(team_a, team_b) {
    if (is.null(profiles[[team_a]]) || is.null(profiles[[team_b]])) return(NULL)
    had_seed <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
    old_seed <- if (had_seed) get(".Random.seed", envir = globalenv()) else NULL
    on.exit({
      if (had_seed) assign(".Random.seed", old_seed, envir = globalenv())
      else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) rm(".Random.seed", envir = globalenv())
    })
    res <- simulate_matchup_fn(team_a, team_b, team_a, profiles)
    if (is.null(res)) return(NULL)
    list(team_a_win_probability = res$winProbA, expected_games = res$avgGames)
  }
}

ps_to_json <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)

run_export_postseason <- function(out_file = WEB_JSON_POSTSEASON,
                                  schedule_file = CACHE_MATCHUPS_SCHEDULE(MATCHUPS_HOOPR_SEASON),
                                  profiles_file = WEB_JSON_PLAYOFF_SERIES_MATCHUPS,
                                  ledger_file = WEB_JSON_FORECAST_LEDGER,
                                  simulator_file = "playoff_simulator.R",
                                  season = MATCHUPS_HOOPR_SEASON,
                                  now = Sys.time()) {
  if (!file.exists(schedule_file)) stop("export_postseason: missing ", schedule_file)
  catalog <- .ps_read_json(profiles_file)
  profiles <- catalog$teams %||% list()
  conferences <- lapply(profiles, function(p) p$conference %||% NA_character_)
  predict_fn <- if (length(profiles)) ps_simulator_predict_fn(profiles, ps_load_simulate_matchup(simulator_file)) else NULL
  res <- build_postseason(readRDS(schedule_file),
                          previous = .ps_read_json(out_file),
                          predict_fn = predict_fn,
                          ledger = .ps_read_json(ledger_file),
                          conferences = conferences,
                          model_inputs_generated_at = catalog$generated_at %||% NA_character_,
                          season = season, now = now)
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  # Atomic (NBA_analytics#514): a failed or close-warned write stops here instead
  # of leaving a cut-off postseason.json behind an "OK wrote" line.
  write_lines_atomic(ps_to_json(res), out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (status %s, %d play-in game(s), %d series, %d graded, %d logged prediction(s))",
                  out_file, res$status, res$summary$play_in_games, res$summary$series_total,
                  res$summary$series_graded, length(res$prediction_log)))
  invisible(res)
}
