# ==============================================================================
# tools/build_forecast_ledger.R - append-only forecast ledger (Four-Model Scoreboard)
#
# Writes web/public/data/forecast_ledger.json: one row per game per kind with the
# model's pre-game home win probability, the time that forecast was generated,
# two baselines (a coin flip and "home team plus season record") and, once the
# game is final, whether the home team won. The four sports publish the same
# shape (ledger contract v1; the aggregator's JSON Schema is the final word).
#
# SOURCE. cache/prediction_accuracy_log.rds - the same log, and the same
# `log_source` provenance, that accuracy_governance.R splits into the
# Diagnostics page's genuineForecast / historicalBacktest blocks. Tip-off times,
# ESPN event ids and final results come from the season schedule cache
# (CACHE_MATCHUPS_SCHEDULE), the spine matchups_slates.json is built on.
# Rows are the current season (MATCHUPS_HOOPR_SEASON) only: the ledger carries
# one top-level `season`.
#
# KIND (forecast_ledger_kind()). "genuine" only when the log says the row was
# logged before the game (log_source LOGGED_PREGAME, the population
# accuracy_governance.R headlines) AND its recorded prediction_timestamp is
# before the scheduled tip. Everything else is "backtest": BACKTEST_PREWEEK and
# BACKTEST_SEEDED rows were reconstructed after the fact, and their log
# timestamp is a data cutoff, not the time the row was written. A backtest
# row's forecast_generated_at is therefore the time the ledger first recorded
# it (never earlier than we can vouch for), so the timestamp rule alone
# (forecast_generated_at < game_start) never reads a backtest row as genuine.
#
# APPEND-ONLY (merge_forecast_ledger()). The previous ledger is read back and
# every existing row is kept byte-for-byte; the only edits ever made are
#   * home_won: null -> true/false once the game is final;
#   * game_start/game_date: moved for a rescheduled game, only if the row's
#     forecast still precedes the new tip. Otherwise the row is left alone and
#     the conflict is reported (stage output + `flags`).
# A re-run of the model before the game never replaces the first forecast.
#
# Usage:
#   Rscript tools/build_forecast_ledger.R        # writes the ledger
#   source("tools/build_forecast_ledger.R")      # defines functions only
# run_full_pipeline.R runs it as a stage (call_fn = "run_build_forecast_ledger").
# NBA_SKIP_STAGE_AUTORUN=1 also suppresses the write when run as a script.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

# Atomic writes (NBA_analytics#514). The pipeline has them from config.R; when
# this file is loaded on its own (source() or sys.source()), load
# R/atomic_write.R from the repo root, found from this file's own path, else
# the working directory.
if (!exists("write_atomic", mode = "function")) {
  .aw_file <- local({
    roots <- character(0)
    for (fr in sys.frames()) {
      # `ofile` is source()'s file; `file` is sys.source()'s.
      for (v in c("ofile", "file")) {
        o <- tryCatch(get(v, envir = fr, inherits = FALSE), error = function(e) NULL)
        if (is.character(o) && length(o) == 1L && nzchar(o) && grepl("\\.R$", o, ignore.case = TRUE)) {
          roots <- c(roots, dirname(o), dirname(dirname(o)))
        }
      }
    }
    hits <- file.path(c(roots, getwd()), "R", "atomic_write.R")
    hits[file.exists(hits)][1]
  })
  if (!is.na(.aw_file)) source(.aw_file, local = TRUE)
  rm(.aw_file)
}

FORECAST_LEDGER_SCHEMA_VERSION <- 1L
FORECAST_LEDGER_SPORT          <- "nba"
FORECAST_LEDGER_ROW_FIELDS <- c("game_id", "game_date", "game_start", "home_team", "away_team",
                                "kind", "forecast_generated_at", "home_win_probability",
                                "baseline_coin_flip", "baseline_home_record", "home_won")
FORECAST_LEDGER_KINDS <- c("genuine", "backtest")

# Baseline constants (owner proposal 2026-12-08, identical in all four sports).
BASELINE_PRIOR_WINS   <- 5L   # each team's record is shrunk toward .500 by
BASELINE_PRIOR_LOSSES <- 5L   # adding 5 wins and 5 losses
# A game's result counts toward a later as-of time only once it is surely over:
# tip + 3 hours (NBA games run about 2h15m; overtime rarely past 3h).
BASELINE_RESULT_KNOWN_AFTER_SECS <- 3 * 3600

`%||%` <- function(a, b) if (is.null(a)) b else a

.fl_utc <- function(x) format(x, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
.fl_parse_utc <- function(x) {
  x <- as.character(x)
  out <- as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  miss <- is.na(out) & !is.na(x)
  if (any(miss)) out[miss] <- as.POSIXct(x[miss], format = "%Y-%m-%dT%H:%MZ", tz = "UTC")
  out
}
.fl_logit <- function(p) log(p / (1 - p))
.fl_expit <- function(x) 1 / (1 + exp(-x))

# hoopR end-year season 2027 -> "2026-27".
forecast_ledger_season_label <- function(season_end_year) {
  sprintf("%d-%02d", as.integer(season_end_year) - 1L, as.integer(season_end_year) %% 100L)
}

# ------------------------------------------------------------------------------
# Kind. The same provenance accuracy_governance.R uses (log_source ==
# "LOGGED_PREGAME" is the genuine population), tightened by the ledger rule:
# the forecast's recorded time must precede the scheduled tip.
# ------------------------------------------------------------------------------
forecast_ledger_kind <- function(log_source, forecast_time, game_start) {
  genuine <- !is.na(log_source) & log_source == "LOGGED_PREGAME" &
    !is.na(forecast_time) & !is.na(game_start) &
    as.numeric(forecast_time) < as.numeric(game_start)
  ifelse(genuine, "genuine", "backtest")
}

# ------------------------------------------------------------------------------
# baseline_home_record - "home team plus season record". THE definition lives
# here and only here, so the owner can revise it in one place.
#
#   1. Each team's record from games whose result was known before `as_of`
#      (tip + BASELINE_RESULT_KNOWN_AFTER_SECS <= as_of), shrunk toward .500 by
#      adding `prior_wins` wins and `prior_losses` losses.
#   2. log5 of the two shrunk win percentages -> neutral-site probability.
#   3. Shifted in log-odds space by the league home advantage of the previous
#      season: logit(p) + logit(prev_home_win_rate).
#
# Vectorised over games. `results` is one row per final game this season with
# columns home_team, away_team, home_won (logical), game_start (POSIXct UTC).
# `as_of` is the information cutoff per game (POSIXct); the caller passes
# min(forecast_generated_at, game_start) so the baseline knows no more than the
# forecast did and never anything from the game itself.
# ------------------------------------------------------------------------------
baseline_home_record <- function(home_team, away_team, as_of, results, prev_home_win_rate,
                                 prior_wins = BASELINE_PRIOR_WINS,
                                 prior_losses = BASELINE_PRIOR_LOSSES,
                                 result_known_after_secs = BASELINE_RESULT_KNOWN_AFTER_SECS) {
  stopifnot(length(prev_home_win_rate) == 1L, is.finite(prev_home_win_rate),
            prev_home_win_rate > 0, prev_home_win_rate < 1)
  n <- length(home_team)
  if (n == 0L) return(numeric(0))
  as_of <- as.numeric(as_of)
  if (length(as_of) == 1L) as_of <- rep(as_of, n)
  known_at <- as.numeric(results$game_start) + result_known_after_secs
  r_home <- as.character(results$home_team)
  r_away <- as.character(results$away_team)
  r_hw   <- as.logical(results$home_won)

  shrunk_pct <- function(team, cutoff) {
    keep <- !is.na(known_at) & known_at <= cutoff & !is.na(r_hw)
    wins   <- sum(keep & ((r_home == team & r_hw) | (r_away == team & !r_hw)))
    losses <- sum(keep & ((r_home == team & !r_hw) | (r_away == team & r_hw)))
    (wins + prior_wins) / (wins + losses + prior_wins + prior_losses)
  }
  vapply(seq_len(n), function(i) {
    if (is.na(as_of[i])) return(NA_real_)
    pa <- shrunk_pct(home_team[i], as_of[i])
    pb <- shrunk_pct(away_team[i], as_of[i])
    neutral <- (pa - pa * pb) / (pa + pb - 2 * pa * pb)
    .fl_expit(.fl_logit(neutral) + .fl_logit(prev_home_win_rate))
  }, numeric(1))
}

# League home win share of the previous REGULAR season (owner definition,
# front-office docs/forecast-ledger.md, 2026-12-09): `season` is end-year
# numbered; `box` is the team box-score cache (CACHE_TEAM_BOX) with season,
# season_type, game_id, team_home_away, team_abbreviation,
# opponent_team_abbreviation and team_winner. Only season_type 2 (regular
# season: no play-in 5, no playoffs 3), only games between two NBA teams
# (`nba_abbr`, e.g. the crosswalk's espn_abbr; drops All-Star exhibitions), one
# row per game, ties (team_winner NA) excluded.
previous_season_home_win_rate <- function(box, season, nba_abbr) {
  prev_season <- as.integer(season) - 1L
  keep <- !is.na(box$season) & box$season == prev_season &
    !is.na(box$season_type) & as.integer(box$season_type) == 2L &
    box$team_home_away == "home" &
    box$team_abbreviation %in% nba_abbr & box$opponent_team_abbreviation %in% nba_abbr &
    !is.na(box$team_winner)
  prev <- box[keep, , drop = FALSE]
  prev <- prev[!duplicated(as.character(prev$game_id)), , drop = FALSE]
  if (nrow(prev) < 100L) {
    stop(sprintf("build_forecast_ledger: only %d %d regular-season games in the box-score cache; cannot set the home advantage",
                 nrow(prev), prev_season), call. = FALSE)
  }
  mean(as.logical(prev$team_winner))
}

# ------------------------------------------------------------------------------
# Schedule cache -> tip times, ESPN ids, pipeline team codes, final results.
# ------------------------------------------------------------------------------
forecast_ledger_schedule <- function(schedule, crosswalk) {
  abbr_to_team <- stats::setNames(crosswalk$team, crosswalk$espn_abbr)
  start <- .fl_parse_utc(schedule$start_date %||% schedule$date)
  completed <- if ("status_type_completed" %in% names(schedule)) {
    as.logical(schedule$status_type_completed)
  } else {
    schedule$status_type_name == "STATUS_FINAL"
  }
  data.frame(
    game_id    = as.character(schedule$id),
    game_date  = as.character(as.Date(schedule$game_date)),
    game_start = start,
    home_short = as.character(schedule$home_short_display_name),
    away_short = as.character(schedule$away_short_display_name),
    home_team  = unname(abbr_to_team[as.character(schedule$home_abbreviation)]),
    away_team  = unname(abbr_to_team[as.character(schedule$away_abbreviation)]),
    home_won   = ifelse(!is.na(completed) & completed, as.logical(schedule$home_winner), NA),
    stringsAsFactors = FALSE
  )
}

# Probabilities are strictly inside (0, 1) (SB-1 schema): clamped to
# [0.001, 0.999] and rounded to 4 dp.
FORECAST_LEDGER_PROB_BOUNDS <- c(0.001, 0.999)
forecast_ledger_clamp <- function(p) {
  round(pmin(pmax(as.numeric(p), FORECAST_LEDGER_PROB_BOUNDS[1]), FORECAST_LEDGER_PROB_BOUNDS[2]), 4)
}

# ------------------------------------------------------------------------------
# Candidate rows for this run, from the log. Pure: no file IO.
# `now` is the run time; it becomes forecast_generated_at for backtest rows.
# ------------------------------------------------------------------------------
build_forecast_ledger_candidates <- function(log_df, sched, season, prev_home_win_rate, now) {
  cur <- log_df[!is.na(log_df$season) & log_df$season == as.integer(season) &
                  !is.na(log_df$predicted_home_win_prob), , drop = FALSE]
  empty <- list(rows = list(), unmatched = character(0))
  if (nrow(cur) == 0L) return(empty)

  # Early-season log rows carry a content hash, not the ESPN id the site uses;
  # every row is addressed through the schedule by (date, home, away).
  key_s <- paste(sched$game_date, sched$home_short, sched$away_short)
  key_l <- paste(as.character(as.Date(cur$game_date)), cur$home_team, cur$away_team)
  m <- match(key_l, key_s)
  by_id <- match(as.character(cur$game_id), sched$game_id)
  m[is.na(m)] <- by_id[is.na(m)]
  unmatched <- as.character(cur$game_id[is.na(m)])
  cur <- cur[!is.na(m), , drop = FALSE]
  m <- m[!is.na(m)]
  if (nrow(cur) == 0L) return(list(rows = list(), unmatched = unmatched))

  s <- sched[m, , drop = FALSE]
  log_time <- as.POSIXct(cur$prediction_timestamp)
  kind <- forecast_ledger_kind(cur$log_source, log_time, s$game_start)
  generated <- ifelse(kind == "genuine", as.numeric(log_time), as.numeric(now))
  generated <- as.POSIXct(generated, origin = "1970-01-01", tz = "UTC")

  as_of <- pmin(as.numeric(generated), as.numeric(s$game_start))
  results <- sched[!is.na(sched$home_won), c("home_team", "away_team", "home_won", "game_start")]
  base <- baseline_home_record(s$home_team, s$away_team, as_of, results, prev_home_win_rate)

  resolved <- !is.na(cur$status) & cur$status == "RESOLVED" & !is.na(cur$actual_winner)
  home_won <- ifelse(resolved, cur$actual_winner == cur$home_team, s$home_won)

  rows <- lapply(seq_len(nrow(cur)), function(i) list(
    game_id               = s$game_id[i],
    game_date             = s$game_date[i],
    game_start            = .fl_utc(s$game_start[i]),
    home_team             = s$home_team[i],
    away_team             = s$away_team[i],
    kind                  = kind[i],
    forecast_generated_at = .fl_utc(generated[i]),
    home_win_probability  = forecast_ledger_clamp(cur$predicted_home_win_prob[i]),
    baseline_coin_flip    = 0.5,
    baseline_home_record  = forecast_ledger_clamp(base[i]),
    home_won              = as.logical(home_won[i])
  ))
  list(rows = rows, unmatched = unmatched)
}

# ------------------------------------------------------------------------------
# Append-only merge. `previous` and `candidates` are lists of row lists.
# Returns list(rows, added, filled, moved, flags).
# ------------------------------------------------------------------------------
.fl_key <- function(r) paste(r$game_id, r$kind, sep = "|")
.fl_is_null <- function(v) is.null(v) || (length(v) == 1L && is.na(v))

merge_forecast_ledger <- function(previous, candidates) {
  out <- previous
  keys <- vapply(out, .fl_key, character(1))
  added <- 0L; filled <- 0L; moved <- 0L; flags <- character(0)
  for (cand in candidates) {
    k <- .fl_key(cand)
    i <- match(k, keys)
    if (is.na(i)) {
      out[[length(out) + 1L]] <- cand
      keys <- c(keys, k)
      added <- added + 1L
      next
    }
    row <- out[[i]]
    unresolved <- .fl_is_null(row$home_won)
    if (.fl_is_null(row$home_won) && !.fl_is_null(cand$home_won)) {
      row$home_won <- cand$home_won
      filled <- filled + 1L
    } else if (!.fl_is_null(row$home_won) && !.fl_is_null(cand$home_won) &&
               !identical(as.logical(row$home_won), as.logical(cand$home_won))) {
      flags <- c(flags, sprintf("%s: source result (home_won=%s) disagrees with the ledger (%s); ledger kept",
                                k, cand$home_won, row$home_won))
    }
    if (!identical(row$game_start, cand$game_start)) {
      if (unresolved && .fl_parse_utc(row$forecast_generated_at) < .fl_parse_utc(cand$game_start)) {
        row$game_start <- cand$game_start
        row$game_date <- cand$game_date
        moved <- moved + 1L
      } else {
        why <- if (!unresolved) "the result is already recorded" else
          sprintf("that is not after forecast_generated_at %s", row$forecast_generated_at)
        flags <- c(flags, sprintf("%s: rescheduled to %s but %s; row left at game_start %s",
                                  k, cand$game_start, why, row$game_start))
      }
    }
    out[[i]] <- row
  }
  ord <- order(vapply(out, function(r) r$game_start, character(1)),
               vapply(out, function(r) r$game_id, character(1)),
               vapply(out, function(r) r$kind, character(1)))
  list(rows = out[ord], added = added, filled = filled, moved = moved, flags = flags)
}

# ------------------------------------------------------------------------------
# Validation: the contract, checked before anything is written.
# ------------------------------------------------------------------------------
validate_forecast_ledger <- function(payload) {
  problems <- character(0)
  rows <- payload$rows
  utc_re <- "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"
  if (!identical(payload$schema_version, 1L) && !identical(payload$schema_version, 1)) problems <- c(problems, "schema_version is not 1")
  if (!grepl("^[0-9]{4}-[0-9]{2}$", payload$season %||% "")) problems <- c(problems, "season is not YYYY-YY")
  if (!grepl(utc_re, payload$generated_at %||% "")) problems <- c(problems, "generated_at not UTC ISO 8601")
  file_time <- .fl_parse_utc(payload$generated_at)
  for (r in rows) {
    k <- .fl_key(r)
    if (!identical(names(r), FORECAST_LEDGER_ROW_FIELDS)) problems <- c(problems, sprintf("%s: fields %s", k, paste(names(r), collapse = ",")))
    if (!is.character(r$game_id) || length(r$game_id) != 1L || !nzchar(r$game_id) || nchar(r$game_id) > 64L)
      problems <- c(problems, sprintf("%s: game_id is not a 1-64 character string", k))
    if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", r$game_date %||% "")) problems <- c(problems, sprintf("%s: game_date not YYYY-MM-DD", k))
    for (f in c("home_team", "away_team")) {
      if (!is.character(r[[f]]) || is.na(r[[f]]) || !grepl("^[A-Z]{2,4}$", r[[f]])) problems <- c(problems, sprintf("%s: %s not a 2-4 letter code", k, f))
    }
    if (identical(r$home_team, r$away_team)) problems <- c(problems, sprintf("%s: home_team equals away_team", k))
    if (!identical(r$baseline_coin_flip, 0.5)) problems <- c(problems, sprintf("%s: baseline_coin_flip is not 0.5", k))
    if (!(length(r$home_won) == 1L && (is.na(r$home_won) || is.logical(r$home_won))))
      problems <- c(problems, sprintf("%s: home_won is not true/false/null", k))
    if (!is.na(file_time) && grepl(utc_re, r$forecast_generated_at) &&
        .fl_parse_utc(r$forecast_generated_at) > file_time)
      problems <- c(problems, sprintf("%s: forecast_generated_at is after the file's generated_at", k))
    if (!(r$kind %in% FORECAST_LEDGER_KINDS)) problems <- c(problems, sprintf("%s: kind %s", k, r$kind))
    for (f in c("game_start", "forecast_generated_at")) {
      if (!grepl(utc_re, r[[f]])) problems <- c(problems, sprintf("%s: %s not UTC ISO 8601", k, f))
    }
    for (f in c("home_win_probability", "baseline_coin_flip", "baseline_home_record")) {
      v <- r[[f]]
      if (!is.numeric(v) || length(v) != 1L || is.na(v) || v <= 0 || v >= 1) problems <- c(problems, sprintf("%s: %s not strictly inside (0,1)", k, f))
    }
    if (identical(r$kind, "genuine") &&
        !(.fl_parse_utc(r$forecast_generated_at) < .fl_parse_utc(r$game_start))) {
      problems <- c(problems, sprintf("%s: genuine row not generated before game_start", k))
    }
  }
  keys <- vapply(rows, .fl_key, character(1))
  if (anyDuplicated(keys)) problems <- c(problems, sprintf("duplicate rows: %s", paste(unique(keys[duplicated(keys)]), collapse = ", ")))
  if (length(problems)) {
    stop(sprintf("build_forecast_ledger: %d contract problem(s):\n  %s", length(problems),
                 paste(head(problems, 20), collapse = "\n  ")), call. = FALSE)
  }
  invisible(TRUE)
}

# Season of an existing ledger file (NULL when there is none).
read_forecast_ledger_season <- function(path) {
  if (!file.exists(path)) return(NULL)
  jsonlite::fromJSON(path, simplifyVector = FALSE)$season
}

# ------------------------------------------------------------------------------
# Season rollover (owner, 2026-12-09). The finished season's published file is
# copied byte-for-byte to <archive_dir>/forecast_ledger_<season>.json before the
# published file starts over; the aggregator deploy gate refuses a season change
# unless that archive holds every deployed row. An existing archive with more
# rows than the file being archived is never overwritten.
# ------------------------------------------------------------------------------
forecast_ledger_archive_season <- function(ledger_path, archive_dir) {
  season <- read_forecast_ledger_season(ledger_path)
  if (is.null(season)) stop("build_forecast_ledger: no ledger to archive at ", ledger_path, call. = FALSE)
  dir.create(archive_dir, recursive = TRUE, showWarnings = FALSE)
  dest <- file.path(archive_dir, sprintf("forecast_ledger_%s.json", season))
  if (file.exists(dest) &&
      length(read_forecast_ledger_rows(dest)) > length(read_forecast_ledger_rows(ledger_path))) {
    stop(sprintf("build_forecast_ledger: archive %s has more rows than the ledger being archived; refusing to overwrite",
                 dest), call. = FALSE)
  }
  if (!file.copy(ledger_path, dest, overwrite = TRUE, copy.date = TRUE)) {
    stop("build_forecast_ledger: could not write archive ", dest, call. = FALSE)
  }
  dest
}

# Rows as read back from JSON (null -> NA) so they re-serialize identically.
read_forecast_ledger_rows <- function(path) {
  if (!file.exists(path)) return(list())
  j <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  lapply(j$rows %||% list(), function(r) {
    r <- lapply(r, function(v) if (is.null(v)) NA else v)
    r[FORECAST_LEDGER_ROW_FIELDS]
  })
}

forecast_ledger_payload <- function(rows, season_label, generated_at) {
  list(
    schema_version = FORECAST_LEDGER_SCHEMA_VERSION,
    sport          = FORECAST_LEDGER_SPORT,
    season         = season_label,
    generated_at   = .fl_utc(generated_at),
    rows           = rows
  )
}

forecast_ledger_json_text <- function(payload) {
  as.character(jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE,
                                null = "null", na = "null", digits = NA))
}

# ------------------------------------------------------------------------------
# Stage entry point.
# ------------------------------------------------------------------------------
run_build_forecast_ledger <- function(root = ".", log_path = NULL, schedule_path = NULL,
                                      out_path = NULL, archive_dir = NULL, box_path = NULL,
                                      now = Sys.time()) {
  env <- new.env(parent = globalenv())
  sys.source(file.path(root, "config.R"), envir = env)
  season <- env$MATCHUPS_HOOPR_SEASON
  log_path      <- log_path      %||% file.path(env$CACHE_DIR, "prediction_accuracy_log.rds")
  schedule_path <- schedule_path %||% env$CACHE_MATCHUPS_SCHEDULE(season)
  out_path      <- out_path      %||% env$WEB_JSON_FORECAST_LEDGER
  box_path      <- box_path      %||% env$CACHE_TEAM_BOX
  for (p in c(log_path, schedule_path, box_path)) {
    if (!file.exists(p)) stop(sprintf("build_forecast_ledger: input not found: %s", p), call. = FALSE)
  }

  log_df <- readRDS(log_path)
  sched  <- forecast_ledger_schedule(readRDS(schedule_path), env$NBA_TEAM_CROSSWALK)
  prev_rate <- previous_season_home_win_rate(readRDS(box_path), season, env$NBA_TEAM_CROSSWALK$espn_abbr)

  cand <- build_forecast_ledger_candidates(log_df, sched, season, prev_rate, now)
  if (length(cand$unmatched)) {
    message(sprintf(">>> [WARN] build_forecast_ledger: %d log row(s) not on the schedule, skipped: %s",
                    length(cand$unmatched), paste(head(cand$unmatched, 10), collapse = ", ")))
  }
  # One season per file. When the season moves forward the finished season is
  # archived (committed, outside web/public) and the file starts over. Never backwards.
  season_label <- forecast_ledger_season_label(season)
  prev_season <- read_forecast_ledger_season(out_path)
  previous <- read_forecast_ledger_rows(out_path)
  season_rolled <- FALSE
  if (!is.null(prev_season) && !identical(prev_season, season_label)) {
    if (prev_season > season_label) {
      stop(sprintf("build_forecast_ledger: published ledger is season %s, newer than %s; refusing to go backwards",
                   prev_season, season_label), call. = FALSE)
    }
    archive <- forecast_ledger_archive_season(out_path, archive_dir %||% env$FORECAST_LEDGER_ARCHIVE_DIR)
    message(sprintf(">>> build_forecast_ledger: new season %s; %s ledger (%d rows) archived to %s",
                    season_label, prev_season, length(previous), archive))
    previous <- list()
    season_rolled <- TRUE
  }
  merged <- merge_forecast_ledger(previous, cand$rows)
  for (f in merged$flags) message(sprintf(">>> [WARN] build_forecast_ledger: %s", f))

  payload <- forecast_ledger_payload(merged$rows, season_label, now)
  validate_forecast_ledger(payload)
  # Append-only (NBA_analytics#514): atomic write, and the published ledger may
  # not lose rows. The one intended shrink is a new season, whose ledger starts
  # over after the old one is archived; it says so with min_rows.
  # config.R (sys.source'd into env) loads the helper; the copy loaded above
  # covers a config.R that could not find it.
  write_lines_fn <- if (exists("write_lines_atomic", envir = env, mode = "function")) {
    get("write_lines_atomic", envir = env, mode = "function")
  } else {
    write_lines_atomic
  }
  write_lines_fn(forecast_ledger_json_text(payload), out_path, useBytes = TRUE,
                 append_only = TRUE, min_rows = if (season_rolled) length(merged$rows) else NULL,
                 count_rows = function(j) length(j$rows))

  kinds <- vapply(merged$rows, function(r) r$kind, character(1))
  message(sprintf(paste0(">>> build_forecast_ledger: wrote %s - %d rows (%d genuine, %d backtest); ",
                         "%d added, %d results filled, %d rescheduled, %d flag(s); ",
                         "previous regular-season home win rate %.4f"),
                  out_path, length(kinds), sum(kinds == "genuine"), sum(kinds == "backtest"),
                  merged$added, merged$filled, merged$moved, length(merged$flags), prev_rate))
  invisible(list(path = out_path, rows = merged$rows, added = merged$added,
                 filled = merged$filled, moved = merged$moved, flags = merged$flags))
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("build_forecast_ledger\\.R$", f))) return(invisible(NULL))
  if (nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN", ""))) return(invisible(NULL))
  setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
  run_build_forecast_ledger()
})
