# ==============================================================================
# export_forecast_ledger.R  (NFL_analytics#338, Brief SB-3 of front-office#297)
#
# Writes web/public/data/forecast_ledger.json (WEB_JSON_FORECAST_LEDGER): one row per game
# per kind with the model's pre-game home win probability, the time it was generated, two
# baselines (coin flip, "home team plus season record") and the result. The four sports
# publish the same shape (contract: front-office#297; schema owner SB-1, front-office#298).
#
# Source of the forecasts: CACHE_PREDICTION_ACCURACY_LOG, the same rows model_diagnostics.json
# grades (export_web_datasets.R build_prediction_track_record_blocks()):
#   * LOGGED_PREGAME   -> "genuine", but only when the stored forecast's own generation time
#                         (refreshed_at: the logger refreshes an unplayed game's forecast until
#                         kickoff and stamps each refresh) is known and precedes kickoff.
#                         Otherwise "backtest".
#   * BACKTEST_PREWEEK -> "backtest" (diagnostics' historical_backtest). production_backtest is
#                         the 2003-2025 walk-forward harness, not this season, so it adds no
#                         rows to a CURRENT_SEASON ledger.
#
# Append-only: the previous ledger is read first and every existing row is kept as it is. Only
# home_won may change (null -> true/false once the game is final), and game_start/game_date
# move for a postponed game only while the forecast still precedes the new start. New games
# are appended. A not-yet-started game gets its genuine row only once kickoff is within
# FORECAST_LEDGER_PREGAME_WINDOW_HOURS (config.R explains why); the first forecast recorded
# is then kept even if the model reruns before kickoff.
#
# Ties: home_won stays null and the game is ungraded (SB-1 rule 4, docs/forecast-ledger.md in
# the aggregator; owner confirmed 2026-12-09). Tied games are reported on stdout.
#
# Probabilities are clamped to [0.001, 0.999] (SB-1: strictly between 0 and 1). A new season
# starts the file over (SB-1 rule 5) after the previous season's ledger is copied, unchanged,
# to LEDGER_ARCHIVE_DIR/forecast_ledger_<season>.json (fl_archive_season(); owner confirmed
# 2026-12-09). A previous ledger from a later season stops the stage.
#
# Sourcing defines functions only; run_full_pipeline.R calls run_export_forecast_ledger().
# ==============================================================================

if (!exists("WEB_JSON_FORECAST_LEDGER") || !exists("FORECAST_LEDGER_PRIOR_GAMES") ||
    !exists("LEDGER_ARCHIVE_DIR")) source("config.R")
if (!exists("log_warn", mode = "function")) {
  log_warn <- function(msg, ...) message("[WARN] ", msg)
}
# Atomic writes (NFL_analytics#416): from config.R; loaded here when config.R was skipped.
if (!exists("write_lines_atomic", mode = "function")) {
  for (.aw in file.path(c(if (exists("PROJECT_DIR")) PROJECT_DIR, ".", ".."), "R", "atomic_write.R")) {
    if (file.exists(.aw)) { source(.aw, local = TRUE); break }
  }
  rm(.aw)
}

FORECAST_LEDGER_FIELDS <- c("game_id", "game_date", "game_start", "home_team", "away_team", "kind",
                            "forecast_generated_at", "home_win_probability", "baseline_coin_flip",
                            "baseline_home_record", "home_won")

.fl_iso <- function(t) ifelse(is.na(t), NA_character_,
                              format(as.POSIXct(t), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
.fl_parse_iso <- function(x) as.POSIXct(as.character(x), format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# Kickoff instant from the schedule's US Eastern gameday + gametime; NA when either is missing
# (no midnight fallback: a row needs a real game_start to be judged genuine).
fl_kickoff <- function(gameday, gametime) {
  ok <- !is.na(gameday) & !is.na(gametime) & nzchar(as.character(gametime))
  out <- rep(as.POSIXct(NA, tz = "UTC"), length(gameday))
  if (any(ok)) {
    tm <- as.character(gametime[ok])
    tm <- ifelse(nchar(tm) == 5L, paste0(tm, ":00"), tm)
    out[ok] <- as.POSIXct(paste(as.character(gameday[ok]), tm), format = "%Y-%m-%d %H:%M:%S",
                          tz = "America/New_York")
  }
  out
}

.fl_done <- function(s) !is.na(s$home_score) & !is.na(s$away_score)
.fl_neutral <- function(s) if ("location" %in% names(s)) !is.na(s$location) & s$location == "Neutral" else rep(FALSE, nrow(s))

FORECAST_LEDGER_PROB_CLAMP <- c(0.001, 0.999)
.fl_prob <- function(p) round(min(max(as.numeric(p), FORECAST_LEDGER_PROB_CLAMP[1]), FORECAST_LEDGER_PROB_CLAMP[2]), 6)

.fl_regular <- function(s) if ("game_type" %in% names(s)) !is.na(s$game_type) & s$game_type == "REG" else rep(TRUE, nrow(s))

# League home advantage from the previous season, in log-odds: the home share of wins in
# completed non-neutral regular-season games of season - 1 with a winner (ties left out, SB-1).
# NA when that season is absent.
fl_home_advantage_logit <- function(sched, season) {
  p <- sched[sched$season == season - 1L & .fl_done(sched) & !.fl_neutral(sched) & .fl_regular(sched), , drop = FALSE]
  p <- p[p$home_score != p$away_score, , drop = FALSE]
  if (!nrow(p)) return(NA_real_)
  stats::qlogis(mean(p$home_score > p$away_score))
}

# A team's record in `season_games` (completed, same season; regular season plus any playoff
# games so far) over games that kicked off before `game_start` (SB-1: "final before this game's
# game_start"): list(wins, games), a tie counted as half a win and half a loss. A missing
# kickoff time falls back to an earlier calendar date.
.fl_record <- function(season_games, team, game_start, game_date = NULL) {
  ko <- fl_kickoff(season_games$gameday, season_games$gametime)
  before <- if (!is.na(game_start)) !is.na(ko) & ko < game_start
            else as.character(season_games$gameday) < as.character(game_date)
  g <- season_games[(season_games$home_team == team | season_games$away_team == team) & before, , drop = FALSE]
  if (!nrow(g)) return(list(wins = 0, games = 0))
  pts_for <- ifelse(g$home_team == team, g$home_score, g$away_score)
  pts_vs  <- ifelse(g$home_team == team, g$away_score, g$home_score)
  list(wins = sum(ifelse(pts_for > pts_vs, 1, ifelse(pts_for == pts_vs, 0.5, 0))), games = nrow(g))
}

# baseline_home_record (shared definition, front-office#297; owner confirmed 2026-12-09):
#   1. each team's record before this game, shrunk toward .500 with `prior` wins and `prior`
#      losses added;
#   2. log5 of the two -> neutral-site home probability;
#   3. shifted in log-odds by the previous season's league home advantage, unless neutral.
fl_baseline_home_record <- function(season_games, home, away, game_start, neutral, hfa_logit,
                                    prior = FORECAST_LEDGER_PRIOR_GAMES, game_date = NULL) {
  rh <- .fl_record(season_games, home, game_start, game_date)
  ra <- .fl_record(season_games, away, game_start, game_date)
  ph <- (rh$wins + prior) / (rh$games + 2 * prior)
  pa <- (ra$wins + prior) / (ra$games + 2 * prior)
  p <- ph * (1 - pa) / (ph * (1 - pa) + pa * (1 - ph))
  if (!isTRUE(neutral) && !is.na(hfa_logit)) p <- stats::plogis(stats::qlogis(p) + hfa_logit)
  p
}

.fl_row <- function(game_id, game_date, game_start, home_team, away_team, kind, generated,
                    p_home, baseline, home_won) {
  list(game_id = game_id, game_date = game_date, game_start = game_start,
       home_team = home_team, away_team = away_team, kind = kind,
       forecast_generated_at = generated, home_win_probability = p_home,
       baseline_coin_flip = 0.5, baseline_home_record = baseline,
       home_won = if (is.null(home_won)) NA else home_won)
}

# TRUE/FALSE once final; NA before that and for a tie (ungraded, SB-1 rule 4).
.fl_home_won <- function(g) {
  if (!.fl_done(g) || g$home_score == g$away_score) return(NA)
  g$home_score > g$away_score
}

.fl_key <- function(r) paste(r$game_id, r$kind, sep = "|")

.fl_first_time <- function(...) {
  for (v in list(...)) if (!is.null(v) && length(v) && !is.na(v)) return(as.POSIXct(v))
  as.POSIXct(NA)
}

# Rows the log offers on this run (not yet merged). Returns a list of rows keyed game_id|kind.
fl_candidate_rows <- function(log, sched, season = CURRENT_SEASON, now = Sys.time(),
                              window_hours = FORECAST_LEDGER_PREGAME_WINDOW_HOURS,
                              prior = FORECAST_LEDGER_PRIOR_GAMES) {
  s <- sched[sched$season == season, , drop = FALSE]
  season_games <- s[.fl_done(s), , drop = FALSE]
  hfa <- fl_home_advantage_logit(sched, season)
  if (is.na(hfa)) log_warn(sprintf("export_forecast_ledger: no completed %d games in the schedule; baseline_home_record gets no home shift", season - 1L))
  lg <- log[log$season == season & !is.na(log$home_win_prob), , drop = FALSE]
  out <- list()
  for (i in seq_len(nrow(lg))) {
    r <- lg[i, , drop = FALSE]
    si <- match(r$game_id, s$game_id)
    if (is.na(si)) next
    ko <- fl_kickoff(s$gameday[si], s$gametime[si])
    if (is.na(ko)) {
      log_warn(sprintf("export_forecast_ledger: %s has no kickoff time yet; no ledger row", r$game_id))
      next
    }
    gen <- .fl_first_time(if ("refreshed_at" %in% names(r)) r$refreshed_at,
                          if ("logged_at" %in% names(r)) r$logged_at,
                          if ("log_timestamp" %in% names(r)) r$log_timestamp)
    genuine <- identical(as.character(r$log_source), "LOGGED_PREGAME") && !is.na(gen) && gen < ko
    if (genuine) {
      # Not started and outside the window: wait for a later run (the log keeps refreshing).
      if (now < ko && as.numeric(difftime(ko, now, units = "hours")) > window_hours) next
    } else if (is.na(gen)) {
      gen <- as.POSIXct(now)  # generation time unknown: this run is an upper bound
    }
    hw <- .fl_home_won(s[si, , drop = FALSE])
    row <- .fl_row(game_id = as.character(r$game_id),
                   game_date = as.character(s$gameday[si]),
                   game_start = .fl_iso(ko),
                   home_team = as.character(s$home_team[si]),
                   away_team = as.character(s$away_team[si]),
                   kind = if (genuine) "genuine" else "backtest",
                   generated = .fl_iso(gen),
                   p_home = .fl_prob(r$home_win_prob),
                   baseline = .fl_prob(fl_baseline_home_record(season_games, s$home_team[si], s$away_team[si],
                                                               ko, .fl_neutral(s[si, , drop = FALSE]),
                                                               hfa, prior)),
                   home_won = hw)
    out[[.fl_key(row)]] <- row
  }
  out
}

.fl_normalise_previous_row <- function(r) {
  .fl_row(r$game_id, r$game_date, r$game_start, r$home_team, r$away_team, r$kind,
          r$forecast_generated_at, r$home_win_probability, r$baseline_home_record,
          if (is.null(r$home_won)) NA else r$home_won)
}

# Merge the previous ledger with this run's candidates. Returns list(ledger, notes).
build_forecast_ledger <- function(log, sched, previous = NULL, season = CURRENT_SEASON,
                                  now = Sys.time(),
                                  window_hours = FORECAST_LEDGER_PREGAME_WINDOW_HOURS,
                                  prior = FORECAST_LEDGER_PRIOR_GAMES,
                                  archive_dir = LEDGER_ARCHIVE_DIR) {
  archived <- NULL
  if (!is.null(previous)) {
    prev_season <- suppressWarnings(as.integer(previous$season))
    if (is.na(prev_season) || prev_season > season)
      stop(sprintf("export_forecast_ledger: previous ledger is season %s, this run is %s; season may never go backwards",
                   as.character(previous$season), season))
    if (!identical(as.integer(previous$schema_version), as.integer(FORECAST_LEDGER_SCHEMA_VERSION)))
      stop("export_forecast_ledger: previous ledger schema_version differs; migrate it explicitly")
  }
  if (!is.null(previous) && as.integer(previous$season) < season) {
    # Archive first: if this stops (a different archive already exists), nothing is reset.
    archived <- fl_archive_season(previous, archive_dir)
    log_warn(sprintf("export_forecast_ledger: new season %d; season %s (%d rows) archived to %s; starting the ledger over (SB-1 rule 5)",
                     season, as.character(previous$season), length(previous$rows), archived))
    previous <- NULL
  }
  cand <- fl_candidate_rows(log, sched, season, now, window_hours, prior)
  s <- sched[sched$season == season, , drop = FALSE]
  notes <- list(postponed_kept = character(0), postponed_moved = character(0),
                result_conflicts = character(0), ties = character(0))
  rows <- list()
  for (r in previous$rows %||% list()) {
    r <- .fl_normalise_previous_row(r)
    si <- match(r$game_id, s$game_id)
    if (!is.na(si)) {
      ko <- fl_kickoff(s$gameday[si], s$gametime[si])
      new_start <- .fl_iso(ko)
      if (!is.na(ko) && !identical(new_start, r$game_start)) {
        if (.fl_parse_iso(r$forecast_generated_at) < ko) {
          r$game_start <- new_start
          r$game_date <- as.character(s$gameday[si])
          notes$postponed_moved <- c(notes$postponed_moved, r$game_id)
        } else {
          notes$postponed_kept <- c(notes$postponed_kept, r$game_id)
        }
      }
      if (.fl_done(s[si, , drop = FALSE])) {
        hw <- .fl_home_won(s[si, , drop = FALSE])
        if (is.na(r$home_won)) r$home_won <- hw
        else if (!identical(r$home_won, hw)) notes$result_conflicts <- c(notes$result_conflicts, r$game_id)
      }
    }
    rows[[.fl_key(r)]] <- r
  }
  for (k in setdiff(names(cand), names(rows))) rows[[k]] <- cand[[k]]
  rows <- unname(rows)
  if (length(rows)) {
    ord <- order(vapply(rows, `[[`, "", "game_start"), vapply(rows, `[[`, "", "game_id"),
                 vapply(rows, `[[`, "", "kind"))
    rows <- rows[ord]
  }
  tie_ids <- s$game_id[.fl_done(s) & s$home_score == s$away_score]
  notes$ties <- intersect(tie_ids, vapply(rows, `[[`, "", "game_id"))
  for (k in c("postponed_kept", "result_conflicts")) if (length(notes[[k]]))
    log_warn(sprintf("export_forecast_ledger: %s left unchanged: %s", k, paste(unique(notes[[k]]), collapse = ", ")))
  list(ledger = list(schema_version = FORECAST_LEDGER_SCHEMA_VERSION,
                     sport = "nfl",
                     season = as.character(season),
                     generated_at = .fl_iso(now),
                     rows = rows),
       notes = notes,
       archived = archived)
}

# Season rollover (SB-1 rule 5): copy the finished season's ledger, unchanged, to
# <archive_dir>/forecast_ledger_<season>.json before the published file starts over. The
# aggregator's rollover gate requires this file to hold every deployed row. An existing archive
# with the same content is left as it is; one with different content stops the stage (never
# overwritten). Returns the archive path. Ported from MLB fl_archive_season(), but stricter: MLB
# refuses only an archive with more rows, this refuses any difference.
fl_archive_season <- function(previous, archive_dir = LEDGER_ARCHIVE_DIR) {
  season <- as.character(previous$season)
  if (!length(season) || is.na(season) || !nzchar(season))
    stop("export_forecast_ledger: previous ledger has no season; cannot archive it")
  path <- file.path(archive_dir, sprintf("forecast_ledger_%s.json", season))
  txt <- as.character(fl_to_json(previous))
  if (file.exists(path)) {
    old <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
    new <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
    if (!identical(old, new))
      stop(sprintf("export_forecast_ledger: archive %s already exists with different content; refusing to overwrite it (the season %s ledger was not reset)",
                   path, season))
    message(sprintf("  archive %s already holds this season %s ledger; left unchanged", path, season))
    return(path)
  }
  dir.create(archive_dir, recursive = TRUE, showWarnings = FALSE)
  # Atomic (NFL_analytics#416): written to a temp file, checked to parse as JSON, then
  # renamed into place; a failed write or rename stops the stage before the ledger resets.
  write_lines_atomic(txt, path, useBytes = TRUE)
  message(sprintf("  archived season %s ledger (%d row(s)) to %s", season, length(previous$rows), path))
  path
}

`%||%` <- function(a, b) if (is.null(a)) b else a

fl_to_json <- function(ledger) {
  jsonlite::toJSON(ledger, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)
}

fl_read_previous <- function(path) {
  if (!file.exists(path)) return(NULL)
  # A ledger that exists but cannot be parsed stops the stage: rewriting it would drop rows.
  jsonlite::fromJSON(path, simplifyVector = FALSE)
}

run_export_forecast_ledger <- function(out_file = WEB_JSON_FORECAST_LEDGER,
                                       log_file = CACHE_PREDICTION_ACCURACY_LOG,
                                       schedule_file = CACHE_SCHEDULES,
                                       now = Sys.time()) {
  if (!file.exists(log_file)) stop("export_forecast_ledger: missing ", log_file)
  if (!file.exists(schedule_file)) stop("export_forecast_ledger: missing ", schedule_file)
  res <- build_forecast_ledger(as.data.frame(readRDS(log_file)), as.data.frame(readRDS(schedule_file)),
                               previous = fl_read_previous(out_file), now = now)
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  # Atomic and append-only (NFL_analytics#416): a failed write leaves the published ledger
  # unchanged, and a ledger with fewer rows than the one it replaces is refused. The one
  # intended shrink, a season rollover after the old season was archived, says so with
  # min_rows.
  write_lines_atomic(fl_to_json(res$ledger), out_file, useBytes = TRUE,
                     append_only = TRUE, count_rows = function(obj) length(obj$rows),
                     min_rows = if (!is.null(res$archived)) length(res$ledger$rows) else NULL)
  rows <- res$ledger$rows
  kinds <- vapply(rows, `[[`, "", "kind")
  message(sprintf("  OK wrote %s (%d row(s): %d genuine, %d backtest)", out_file, length(rows),
                  sum(kinds == "genuine"), sum(kinds == "backtest")))
  if (!is.null(res$archived)) message("  previous season archived: ", res$archived)
  if (length(res$notes$ties)) message("  ties (home_won = null, ungraded): ", paste(res$notes$ties, collapse = ", "))
  if (length(res$notes$postponed_moved)) message("  game_start moved (postponed): ", paste(res$notes$postponed_moved, collapse = ", "))
  invisible(res)
}
