# ==============================================================================
# build_forecast_ledger.R
#
# Writes web/public/data/forecast_ledger.json: one row per game per kind, where
# kind is "genuine" (the forecast was written down before the game started) or
# "backtest" (the forecast was reconstructed after the fact). Contract v1, shared
# with the NBA, NFL and MLB repos:
#
#   { schema_version: 1, sport: "wnba", season: "2026", generated_at: "...Z",
#     rows: [ { game_id, game_date, game_start, home_team, away_team, kind,
#               forecast_generated_at, home_win_probability, baseline_coin_flip,
#               baseline_home_record, home_won } ] }
#
# RULES (do not relax any of them):
#   * genuine only if forecast_generated_at < game_start, and the time was
#     actually recorded. A row whose game_start is unknown can never be genuine.
#   * Append-only. A row, once written, keeps every field except home_won, which
#     may move from null to true/false once. home_win_probability and
#     forecast_generated_at are never rewritten: the FIRST forecast stays.
#   * One row per (game_id, kind).
#   * A postponed game keeps its row. Its game_start (and game_date) move only
#     when the row is genuine and its forecast still precedes the new start;
#     otherwise the row is left alone and the game is reported in `flags`.
#   * Every time is UTC ISO 8601 ("%Y-%m-%dT%H:%M:%SZ").
#
# SOURCES (read-only):
#   * web/public/data/matchups_slates.json - the season spine: game ids, teams,
#     dates, final scores, and the current forecast for every unplayed game.
#   * cache/prediction_accuracy_log.rds - forecasts logged by
#     prediction_accuracy_logger.R with their real logging time
#     (prediction_timestamp). The earliest non-synthetic entry per game becomes a
#     genuine row when it precedes the tip.
#   * data/box_scores_cache.rds - played games, fed to the pre-game
#     rolling-margin model (rolling_margin_model.R) to reconstruct one backtest
#     forecast per played game of CURRENT_SEASON, and used for the previous
#     season's home advantage.
#   * Game start times: the schedule cache's game_start_utc (daily_ingest.R),
#     then the start already stored in the ledger, then one
#     wehoop::load_wnba_schedule() call for whatever is still missing.
#
# The input root defaults to the working directory. WNBA_LEDGER_INPUT_ROOT points
# reads (never writes) at another checkout's untracked caches, e.g. from a git
# worktree. WNBA_LEDGER_NO_FETCH=1 skips the wehoop start-time fetch.
#
# Usage:
#   Rscript build_forecast_ledger.R          # builds and writes the ledger
#   source("build_forecast_ledger.R")        # functions only (pipeline call_fn)
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

if (!exists("log_info", mode = "function")) source("logging_utils.R")
if (!exists("WEB_JSON_FORECAST_LEDGER")) source("config.R")
if (!exists("rolling_margin_game_predictions", mode = "function")) source("rolling_margin_model.R")
# Atomic writes (WNBA_analytics#385); config.R loads them, this covers a caller
# that defined WEB_JSON_FORECAST_LEDGER without it.
if (!exists("write_json_atomic", mode = "function")) source(file.path("R", "atomic_write.R"))

FL_SCHEMA_VERSION <- 1L
FL_SPORT          <- "wnba"
FL_KINDS          <- c("genuine", "backtest")
FL_ROW_FIELDS     <- c("game_id", "game_date", "game_start", "home_team", "away_team", "kind",
                       "forecast_generated_at", "home_win_probability", "baseline_coin_flip",
                       "baseline_home_record", "home_won")
FL_PROB_DIGITS    <- 4L
# Shared schema (front-office#298): probabilities strictly inside (0, 1).
FL_PROB_CLAMP     <- c(0.001, 0.999)
# Same file prediction_accuracy_logger.R writes; see the note on MATCHUPS_PRED_LOG in
# build_matchups_dataset.R for why this path is restated rather than a config constant.
FL_PRED_LOG       <- file.path(CACHE_DIR, "prediction_accuracy_log.rds")

# ------------------------------------------------------------------------------
# Time helpers. Every stored time is a UTC ISO 8601 string.
# ------------------------------------------------------------------------------
fl_format_utc <- function(x) {
  out <- format(as.POSIXct(x), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  out[is.na(x)] <- NA_character_
  out
}

fl_parse_utc <- function(x) {
  x <- as.character(x)
  out <- as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  short <- is.na(out) & !is.na(x)
  # wehoop's schedule `date` column carries no seconds: "2026-05-08T23:30Z".
  out[short] <- as.POSIXct(x[short], format = "%Y-%m-%dT%H:%MZ", tz = "UTC")
  out
}

# ------------------------------------------------------------------------------
# baseline_home_record: the shared record-based baseline (identical definition in
# the NBA, NFL, MLB and WNBA repos).
#   1. Each team's record before the game, shrunk toward .500 by adding
#      `shrink_games` wins and `shrink_games` losses: (W + 5) / (W + L + 10).
#   2. log5 of the two shrunk rates: a neutral-site home win probability.
#   3. Shift by the league's home advantage from the previous season, in log-odds.
# The inputs must use only information available before the game; the callers
# below guarantee that. Vectorised over games.
# ------------------------------------------------------------------------------
baseline_home_record_probability <- function(home_wins, home_losses, away_wins, away_losses,
                                             home_advantage_log_odds = 0,
                                             shrink_games = 5) {
  p_home <- (home_wins + shrink_games) / (home_wins + home_losses + 2 * shrink_games)
  p_away <- (away_wins + shrink_games) / (away_wins + away_losses + 2 * shrink_games)
  neutral <- (p_home * (1 - p_away)) / (p_home * (1 - p_away) + p_away * (1 - p_home))
  stats::plogis(stats::qlogis(neutral) + home_advantage_log_odds)
}

#' League home advantage in log-odds for one season: qlogis of the home win rate
#' across that season's completed regular-season games (box season_type 2).
#' Returns NA when the season has no such games; the caller falls back to 0.
league_home_advantage_log_odds <- function(box, season) {
  if (is.null(box) || nrow(box) == 0) return(NA_real_)
  b <- box[!is.na(box$season) & as.integer(box$season) == as.integer(season) &
             box$team_home_away == "home" & !is.na(box$team_winner), , drop = FALSE]
  if ("season_type" %in% names(b)) b <- b[as.integer(b$season_type) == 2L, , drop = FALSE]
  b <- b[!duplicated(b$game_id), , drop = FALSE]
  if (nrow(b) == 0) return(NA_real_)
  stats::qlogis(mean(as.logical(b$team_winner)))
}

#' Pre-game records for each spine game: wins and losses of each side over the
#' same season's completed REGULAR-SEASON games dated strictly before this
#' game's date. Playoff games never add to a record, so a playoff game carries
#' each team's regular-season record (owner decision 2026-12-09). Basketball
#' has no ties; home_won is TRUE/FALSE, so the shared rule "a tie is half a win"
#' never applies here.
pregame_records <- function(spine) {
  done <- spine[!is.na(spine$home_won), , drop = FALSE]
  if ("is_playoff" %in% names(done)) done <- done[!(done$is_playoff %in% TRUE), , drop = FALSE]
  rec <- function(team, date) {
    prior <- done[done$game_date < date & (done$home_team == team | done$away_team == team), ,
                  drop = FALSE]
    won <- ifelse(prior$home_team == team, prior$home_won, !prior$home_won)
    c(sum(won), sum(!won))
  }
  hw <- hl <- aw <- al <- integer(nrow(spine))
  for (i in seq_len(nrow(spine))) {
    h <- rec(spine$home_team[i], spine$game_date[i])
    a <- rec(spine$away_team[i], spine$game_date[i])
    hw[i] <- h[1]; hl[i] <- h[2]; aw[i] <- a[1]; al[i] <- a[2]
  }
  data.frame(game_id = spine$game_id, home_wins = hw, home_losses = hl,
             away_wins = aw, away_losses = al, stringsAsFactors = FALSE)
}

# ------------------------------------------------------------------------------
# Spine and sources
# ------------------------------------------------------------------------------

#' One row per game from matchups_slates.json's `matchups` array.
#' home_won: TRUE/FALSE for a completed game with a winner, else NA.
fl_spine_from_matchups <- function(matchups) {
  m <- as.data.frame(matchups, stringsAsFactors = FALSE)
  col <- function(n, d) if (n %in% names(m)) m[[n]] else rep(d, nrow(m))
  completed <- as.logical(col("is_completed", FALSE))
  winner <- as.character(col("actual_winner", NA_character_))
  home_won <- ifelse(completed & !is.na(winner),
                     winner == as.character(m$home_team), NA)
  data.frame(
    game_id   = as.character(m$game_id),
    game_date = as.Date(as.character(m$game_date)),
    home_team = as.character(m$home_team),
    away_team = as.character(m$away_team),
    is_completed = completed %in% TRUE,
    home_won  = as.logical(home_won),
    home_win_prob = suppressWarnings(as.numeric(col("home_win_prob", NA_real_))),
    is_playoff = tolower(as.character(col("season_type", "regular"))) %in% c("postseason", "playoffs", "3"),
    stringsAsFactors = FALSE
  )
}

#' Earliest recorded, non-synthetic logged forecast per spine game. The log has
#' its own hex game ids, so it is matched to the spine on (game_date, home, away).
fl_logged_forecasts <- function(pred_log, spine) {
  empty <- data.frame(game_id = character(), forecast_at = as.POSIXct(character(), tz = "UTC"),
                      prob = numeric(), stringsAsFactors = FALSE)
  if (is.null(pred_log) || nrow(pred_log) == 0) return(empty)
  l <- as.data.frame(pred_log, stringsAsFactors = FALSE)
  need <- c("game_date", "home_team", "away_team", "prediction_timestamp", "predicted_home_win_prob")
  if (!all(need %in% names(l))) return(empty)
  if ("is_synthetic" %in% names(l)) l <- l[!(l$is_synthetic %in% TRUE), , drop = FALSE]
  l <- l[!is.na(l$prediction_timestamp) & !is.na(l$predicted_home_win_prob), , drop = FALSE]
  if (nrow(l) == 0) return(empty)
  l$key <- paste(as.Date(l$game_date), l$home_team, l$away_team)
  l <- l[order(l$key, as.numeric(as.POSIXct(l$prediction_timestamp))), , drop = FALSE]
  l <- l[!duplicated(l$key), , drop = FALSE]
  skey <- paste(spine$game_date, spine$home_team, spine$away_team)
  idx <- match(l$key, skey)
  l <- l[!is.na(idx), , drop = FALSE]
  idx <- idx[!is.na(idx)]
  data.frame(game_id = spine$game_id[idx],
             forecast_at = as.POSIXct(l$prediction_timestamp),
             prob = as.numeric(l$predicted_home_win_prob),
             stringsAsFactors = FALSE)
}

#' Start times by game id from the schedule cache's game_start_utc column.
fl_starts_from_schedule <- function(sched) {
  if (is.null(sched) || !"game_start_utc" %in% names(sched)) return(setNames(character(), character()))
  s <- sched[!is.na(sched$game_start_utc), , drop = FALSE]
  s <- s[!duplicated(as.character(s$game_id)), , drop = FALSE]
  setNames(fl_format_utc(fl_parse_utc(s$game_start_utc)), as.character(s$game_id))
}

#' Start times by game id from wehoop. Returns an empty vector on any failure.
fl_fetch_starts_wehoop <- function(season) {
  out <- tryCatch({
    sched <- suppressMessages(wehoop::load_wnba_schedule(seasons = season))
    starts <- fl_format_utc(fl_parse_utc(sched$date))
    setNames(starts, as.character(sched$game_id))
  }, error = function(e) {
    log_warn(sprintf("forecast ledger: wehoop start-time fetch failed (%s)", conditionMessage(e)))
    setNames(character(), character())
  })
  out[!is.na(out)]
}

# ------------------------------------------------------------------------------
# Candidates and the append-only merge
# ------------------------------------------------------------------------------

fl_empty_rows <- function() {
  data.frame(game_id = character(), game_date = character(), game_start = character(),
             home_team = character(), away_team = character(), kind = character(),
             forecast_generated_at = character(), home_win_probability = numeric(),
             baseline_coin_flip = numeric(), baseline_home_record = numeric(),
             home_won = logical(), stringsAsFactors = FALSE)
}

#' New rows this run could add, before the merge.
#'
#' @param spine fl_spine_from_matchups() output.
#' @param starts named character vector game_id -> UTC ISO start.
#' @param logged fl_logged_forecasts() output (recorded pre-game forecasts).
#' @param backtest data frame game_id, prob (reconstructed forecasts).
#' @param now POSIXct run time.
#' @param home_advantage_log_odds scalar, previous season's league home advantage.
fl_candidate_rows <- function(spine, starts, logged, backtest, now, home_advantage_log_odds) {
  now_chr <- fl_format_utc(now)
  start_of <- function(ids) unname(starts[as.character(ids)])

  rec <- pregame_records(spine)
  spine$baseline <- round(baseline_home_record_probability(
    rec$home_wins, rec$home_losses, rec$away_wins, rec$away_losses,
    home_advantage_log_odds), FL_PROB_DIGITS)

  make <- function(ids, kind, forecast_at, prob) {
    if (length(ids) == 0) return(fl_empty_rows())
    s <- spine[match(ids, spine$game_id), , drop = FALSE]
    data.frame(game_id = s$game_id, game_date = format(s$game_date, "%Y-%m-%d"),
               game_start = start_of(s$game_id), home_team = s$home_team,
               away_team = s$away_team, kind = kind, forecast_generated_at = forecast_at,
               home_win_probability = round(pmin(pmax(prob, FL_PROB_CLAMP[1]), FL_PROB_CLAMP[2]), FL_PROB_DIGITS), baseline_coin_flip = 0.5,
               baseline_home_record = s$baseline, home_won = s$home_won,
               stringsAsFactors = FALSE)
  }

  # Genuine, from the accuracy log: the recorded logging time must precede the tip.
  lg <- logged[!is.na(start_of(logged$game_id)), , drop = FALSE]
  lg <- lg[lg$forecast_at < fl_parse_utc(start_of(lg$game_id)), , drop = FALSE]
  g_logged <- make(lg$game_id, "genuine", fl_format_utc(lg$forecast_at), lg$prob)

  # Genuine, logged now: every unplayed game with a current forecast and a known
  # start still in the future. The stamp is this run's time.
  up <- spine[!spine$is_completed & !is.na(spine$home_win_prob), , drop = FALSE]
  up_start <- fl_parse_utc(start_of(up$game_id))
  up <- up[!is.na(up_start) & now < up_start, , drop = FALSE]
  g_now <- make(up$game_id, "genuine", rep(now_chr, nrow(up)), up$home_win_prob)

  # Backtest: reconstructed now, only for games already started. A reconstruction
  # stamped before the tip would claim a foresight it never had, so it is dropped.
  bt <- backtest[backtest$game_id %in% spine$game_id & !is.na(backtest$prob), , drop = FALSE]
  bt_start <- fl_parse_utc(start_of(bt$game_id))
  bt <- bt[!is.na(bt_start) & bt_start <= now, , drop = FALSE]
  b_rows <- make(bt$game_id, "backtest", rep(now_chr, nrow(bt)), bt$prob)

  # Logged first, so a game with both a recorded and a fresh forecast keeps the
  # recorded (earlier) one when duplicates are dropped below.
  out <- rbind(g_logged, g_now, b_rows)
  out[!duplicated(paste(out$game_id, out$kind)), , drop = FALSE]
}

#' Append-only merge of the existing ledger rows with this run's candidates.
#'
#' Existing rows keep every field except: home_won may go from NA to a result;
#' a genuine row's game_start/game_date follow a postponement only while its
#' forecast still precedes the new start. Candidates for a (game_id, kind)
#' already present are ignored. Returns list(rows, flags).
merge_forecast_ledger <- function(existing, candidates, spine, starts) {
  existing <- if (is.null(existing) || nrow(existing) == 0) fl_empty_rows() else existing
  flags <- character()
  if (nrow(existing) > 0) {
    sidx <- match(existing$game_id, spine$game_id)
    for (i in seq_len(nrow(existing))) {
      j <- sidx[i]
      if (is.na(j)) next
      res <- spine$home_won[j]
      if (is.na(existing$home_won[i]) && !is.na(res)) {
        existing$home_won[i] <- res
      } else if (!is.na(existing$home_won[i]) && !is.na(res) && existing$home_won[i] != res) {
        flags <- c(flags, sprintf("%s %s: stored home_won=%s, source now says %s; kept the stored value",
                                  existing$game_id[i], existing$kind[i], existing$home_won[i], res))
      }
      new_start <- unname(starts[existing$game_id[i]])
      if (!is.na(new_start) && !is.na(existing$game_start[i]) &&
          !identical(new_start, existing$game_start[i])) {
        movable <- existing$kind[i] == "genuine" &&
          fl_parse_utc(existing$forecast_generated_at[i]) < fl_parse_utc(new_start)
        if (movable) {
          existing$game_start[i] <- new_start
          existing$game_date[i] <- format(spine$game_date[j], "%Y-%m-%d")
        } else {
          flags <- c(flags, sprintf("%s %s: start moved %s -> %s; row left unchanged",
                                    existing$game_id[i], existing$kind[i],
                                    existing$game_start[i], new_start))
        }
      }
    }
  }
  key_old <- paste(existing$game_id, existing$kind)
  fresh <- candidates[!paste(candidates$game_id, candidates$kind) %in% key_old, , drop = FALSE]
  rows <- rbind(existing[, FL_ROW_FIELDS], fresh[, FL_ROW_FIELDS])
  rows <- rows[order(rows$game_start, rows$game_id, rows$kind), , drop = FALSE]
  rownames(rows) <- NULL
  list(rows = rows, flags = flags, added = nrow(fresh))
}

# ------------------------------------------------------------------------------
# Read / write
# ------------------------------------------------------------------------------

fl_read_existing <- function(path) {
  if (!file.exists(path)) return(fl_empty_rows())
  p <- tryCatch(jsonlite::fromJSON(path, simplifyVector = TRUE), error = function(e) NULL)
  if (is.null(p) || is.null(p$rows) || length(p$rows) == 0) {
    if (is.null(p)) stop(sprintf("forecast ledger at %s is not valid JSON; refusing to overwrite an append-only file", path))
    return(fl_empty_rows())
  }
  r <- as.data.frame(p$rows, stringsAsFactors = FALSE)
  missing <- setdiff(FL_ROW_FIELDS, names(r))
  if (length(missing) > 0) {
    stop(sprintf("forecast ledger at %s lacks fields %s; refusing to overwrite an append-only file",
                 path, paste(missing, collapse = ", ")))
  }
  r$home_won <- as.logical(r$home_won)
  r$home_win_probability <- as.numeric(r$home_win_probability)
  r$baseline_home_record <- as.numeric(r$baseline_home_record)
  r$baseline_coin_flip <- as.numeric(r$baseline_coin_flip)
  r[, FL_ROW_FIELDS]
}

#' Season rollover. Each published ledger holds one season. When the file on
#' disk is for an earlier season than `season`, copy it byte for byte to
#' <archive_dir>/forecast_ledger_<old season>.json and return TRUE: the caller
#' then starts the new season from no rows. The aggregator's gate refuses a
#' season change unless that archive holds every deployed row unchanged.
#' Refuses (stop) when the file is for a LATER season, or when an archive for
#' that season already exists with different content that is not an earlier
#' state of this file (a row missing, or changed beyond home_won filling in).
fl_rollover_season <- function(path, season = CURRENT_SEASON,
                               archive_dir = FORECAST_LEDGER_ARCHIVE_DIR) {
  if (!file.exists(path)) return(FALSE)
  p <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(p)) stop(sprintf("forecast ledger at %s is not valid JSON; refusing to roll it over", path))
  old <- suppressWarnings(as.integer(p$season %||% NA))
  if (is.na(old)) stop(sprintf("forecast ledger at %s has no season; refusing to roll it over", path))
  if (old == as.integer(season)) return(FALSE)
  if (old > as.integer(season)) {
    stop(sprintf("forecast ledger at %s is season %d but this run is season %d; season may never go backwards",
                 path, old, as.integer(season)))
  }
  dest <- file.path(archive_dir, sprintf("forecast_ledger_%d.json", old))
  if (file.exists(dest)) {
    prev <- fl_read_existing(dest)
    cur <- fl_read_existing(path)
    key <- function(r) paste(r$game_id, r$kind)
    fixed <- setdiff(FL_ROW_FIELDS, "home_won")
    m <- match(key(prev), key(cur))
    same <- !anyNA(m) && all(vapply(fixed, function(f) identical(prev[[f]], cur[[f]][m]), logical(1))) &&
      all(is.na(prev$home_won) | (!is.na(cur$home_won[m]) & prev$home_won == cur$home_won[m]))
    if (!same) {
      stop(sprintf("forecast ledger archive %s differs from the ledger being archived; refusing to overwrite it",
                   dest))
    }
  }
  dir.create(archive_dir, recursive = TRUE, showWarnings = FALSE)
  if (!file.copy(path, dest, overwrite = TRUE)) stop("forecast ledger: could not write archive ", dest)
  log_info(sprintf("forecast ledger: season %d archived to %s; starting season %d", old, dest,
                   as.integer(season)))
  TRUE
}

#' Write the ledger. Atomic and append-only (R/atomic_write.R, WNBA_analytics#385):
#' a failed write leaves the published ledger unchanged, and the new file may not
#' hold fewer rows than the one it replaces. The one intended shrink is a season
#' rollover, whose ledger starts over after the old one is archived; that caller
#' passes min_rows (the rows it is writing).
fl_write_ledger <- function(rows, path, now, season = CURRENT_SEASON, min_rows = NULL) {
  payload <- list(
    schema_version = FL_SCHEMA_VERSION,
    sport = FL_SPORT,
    season = as.character(season),
    generated_at = fl_format_utc(now),
    rows = rows
  )
  write_json_atomic(payload, path, pretty = TRUE, auto_unbox = TRUE, na = "null",
                    null = "null", digits = NA, dataframe = "rows",
                    append_only = TRUE, min_rows = min_rows,
                    count_rows = function(j) length(j$rows))
  invisible(payload)
}

#' Pure core: everything but file I/O. Used by run_forecast_ledger() and the tests.
build_forecast_ledger_rows <- function(existing, spine, starts, logged, backtest, now,
                                       home_advantage_log_odds) {
  cand <- fl_candidate_rows(spine, starts, logged, backtest, now, home_advantage_log_odds)
  merge_forecast_ledger(existing, cand, spine, starts)
}

#' Pipeline entry point (call_fn). Reads the sources, merges, writes the ledger.
run_forecast_ledger <- function(out_path = WEB_JSON_FORECAST_LEDGER,
                                input_root = Sys.getenv("WNBA_LEDGER_INPUT_ROOT", "."),
                                now = Sys.time(),
                                fetch_starts = !nzchar(Sys.getenv("WNBA_LEDGER_NO_FETCH")),
                                archive_dir = FORECAST_LEDGER_ARCHIVE_DIR,
                                season = CURRENT_SEASON) {
  # config.R paths are absolute under PROJECT_DIR; re-root them for a read-only
  # input root such as the primary checkout.
  inp <- function(p) {
    if (identical(input_root, ".") || !nzchar(input_root)) return(p)
    root <- paste0(normalizePath(PROJECT_DIR, winslash = "/", mustWork = FALSE), "/")
    full <- normalizePath(p, winslash = "/", mustWork = FALSE)
    if (!startsWith(full, root)) return(p)
    file.path(input_root, substring(full, nchar(root) + 1L))
  }
  # A new season starts from no rows once the finished one is archived; the
  # archived copy is what keeps those rows, so the read below sees none.
  rolled <- fl_rollover_season(out_path, season, archive_dir)
  if (rolled) {
    fl_write_ledger(fl_empty_rows(), out_path, now, season, min_rows = 0L)
  }
  matchups_path <- inp(WEB_JSON_MATCHUPS_SLATES)
  if (!file.exists(matchups_path)) {
    log_warn(sprintf("forecast ledger: %s missing; keeping the existing ledger and refreshing its stamp only",
                     matchups_path))
    existing <- fl_read_existing(out_path)
    fl_write_ledger(existing, out_path, now, season)
    return(invisible(list(rows = existing, flags = character(), added = 0L)))
  }
  mj <- jsonlite::fromJSON(matchups_path, simplifyVector = TRUE)
  spine <- fl_spine_from_matchups(mj$matchups)
  # One season per file: a WNBA season sits inside one calendar year, so drop
  # any matchup row from another year (e.g. last season's slate still published
  # on the first run after the rollover).
  spine <- spine[format(spine$game_date, "%Y") == as.character(season), , drop = FALSE]

  pred_log <- if (file.exists(inp(FL_PRED_LOG))) readRDS(inp(FL_PRED_LOG)) else NULL
  if (is.null(pred_log)) log_warn("forecast ledger: prediction_accuracy_log.rds missing; no logged genuine rows this run")
  logged <- fl_logged_forecasts(pred_log, spine)

  box <- if (file.exists(inp(CACHE_TEAM_BOX))) readRDS(inp(CACHE_TEAM_BOX)) else NULL
  backtest <- data.frame(game_id = character(), prob = numeric(), stringsAsFactors = FALSE)
  hfa <- NA_real_
  if (is.null(box)) {
    log_warn("forecast ledger: box_scores_cache.rds missing; no backtest rows this run, home advantage 0")
  } else {
    preds <- rolling_margin_game_predictions(box[as.integer(box$season) == season, , drop = FALSE])
    backtest <- data.frame(game_id = as.character(preds$game_id), prob = preds$.pred_Win,
                           stringsAsFactors = FALSE)
    hfa <- league_home_advantage_log_odds(box, season - 1L)
  }
  if (is.na(hfa)) {
    log_warn(sprintf("forecast ledger: no %d regular-season games for home advantage; using 0 (no shift)",
                     season - 1L))
    hfa <- 0
  }

  existing <- fl_read_existing(out_path)
  sched <- if (file.exists(inp(CACHE_WNBA_SCHEDULE))) readRDS(inp(CACHE_WNBA_SCHEDULE)) else NULL
  starts <- fl_starts_from_schedule(sched)
  have <- setNames(existing$game_start, existing$game_id)
  have <- have[!is.na(have) & !names(have) %in% names(starts)]
  starts <- c(starts, have[!duplicated(names(have))])
  # Unplayed games only from yesterday on: a long-postponed game with no row
  # cannot get a genuine row, so fetching its start every week is pointless.
  upcoming <- !spine$is_completed & !is.na(spine$home_win_prob) &
    spine$game_date >= as.Date(fl_format_utc(now)) - 1
  needed <- unique(c(logged$game_id, backtest$game_id, spine$game_id[upcoming]))
  needed <- intersect(needed, spine$game_id)
  if (fetch_starts && any(!needed %in% names(starts))) {
    fetched <- fl_fetch_starts_wehoop(season)
    starts <- c(starts, fetched[!names(fetched) %in% names(starts)])
  }

  res <- build_forecast_ledger_rows(existing, spine, starts, logged, backtest, now, hfa)
  fl_write_ledger(res$rows, out_path, now, season)
  for (f in res$flags) log_warn(paste("forecast ledger:", f))
  log_info(sprintf("forecast ledger: %d rows (%d genuine, %d backtest), %d added this run, %d flagged -> %s",
                   nrow(res$rows), sum(res$rows$kind == "genuine"), sum(res$rows$kind == "backtest"),
                   res$added, length(res$flags), out_path))
  invisible(res)
}

# Self-run only as a top-level Rscript. run_stage() source()s inside a function
# (sys.nframe() > 0), so the pipeline registers this with call_fn and it runs once.
if (!interactive() && sys.nframe() == 0) {
  run_forecast_ledger()
}
