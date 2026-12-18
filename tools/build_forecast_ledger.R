# ==============================================================================
# tools/build_forecast_ledger.R -- MLB forecast ledger (MLB-Analytics#217)
#
# Writes web/public/data/forecast_ledger.json, the per-sport ledger behind the
# Four-Model Scoreboard (front-office#297; schema owner front-office#298). One
# row per game per kind:
#
#   genuine   the forecast the site PUBLISHED before first pitch. Logged by the
#             normal update run from the weekly matchup files the exporter just
#             wrote (web/public/data/matchups/week-NN.json), stamped with the
#             time they were written (matchups_index.json generated_at). Only
#             games that have not started, whose start is after that stamp and
#             within LEDGER_GENUINE_HORIZON_HOURS of it.
#   backtest  a forecast reconstructed after the fact. Written only by
#             --backfill-season: completed games of that season, using the
#             walk-forward Elo probability the matchup files publish (regular
#             season) or the end-of-regular-season Elo forecast (postseason).
#             Stamped with the backfill run time, so every backtest row has
#             forecast_generated_at after game_start by construction.
#
# Append-only: an existing row never changes except home_won (null -> result)
# and, for a postponed game, game_start/game_date while the forecast still
# precedes the new start (otherwise the row is left and a [WARN] is logged). A
# rerun before the game keeps the first forecast.
#
# Inputs (read-only): matchups_index.json + matchups/week-NN.json (forecast,
# teams, result) and the cached season schedule CACHE_MLB_SCHEDULE(season)
# (first-pitch time, UTC). Neither is modified.
#
# Usage (repo root):
#   Rscript --vanilla tools/build_forecast_ledger.R             # update (pipeline / off-season run)
#   Rscript --vanilla tools/build_forecast_ledger.R --backfill-season 2026
#   Rscript --vanilla tools/build_forecast_ledger.R --dry-run [--out f.json]
#   Rscript --vanilla tools/build_forecast_ledger.R --report    # skill vs baselines
#   Rscript --vanilla tools/build_forecast_ledger.R --derive-home-rate 2026
# Options: --now <UTC ISO> (run time), --data-dir <dir>, --schedule <rds>,
#   --ledger <path> (existing ledger to merge into; default the published one).
#
# Regenerating the backfill: docs/contracts/forecast_ledger.md.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

.fl_project_root <- function() {
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1 && nzchar(f) && file.exists(f)) {
    cand <- normalizePath(dirname(dirname(f)), winslash = "/", mustWork = FALSE)
    if (file.exists(file.path(cand, "config.R"))) return(cand)
  }
  d <- normalizePath(getwd(), winslash = "/", mustWork = FALSE)
  for (i in 1:6) {
    if (file.exists(file.path(d, "config.R"))) return(d)
    p <- dirname(d)
    if (identical(p, d)) break
    d <- p
  }
  NA_character_
}

if (!exists("WEB_JSON_FORECAST_LEDGER") || !exists("log_info", mode = "function")) {
  .fl_root <- .fl_project_root()
  if (is.na(.fl_root)) stop("build_forecast_ledger.R: cannot locate the project root (no config.R).")
  setwd(.fl_root)
  if (!exists("log_info", mode = "function")) source("logging_utils.R")
  source("config.R")
}
# Atomic writes (MLB-Analytics#292). config.R loads them; this covers a caller
# that defined the config globals without it. Paths are relative to the repo
# root, as for config.R above.
if (!exists("write_atomic", mode = "function")) source(file.path("R", "atomic_write.R"))
.FL_LOG_SCRIPT <- "tools/build_forecast_ledger.R"

FL_SPORT <- "mlb"
FL_ROW_FIELDS <- c("game_id", "game_date", "game_start", "home_team", "away_team", "kind",
                   "forecast_generated_at", "home_win_probability", "baseline_coin_flip",
                   "baseline_home_record", "home_won")
FL_KINDS <- c("genuine", "backtest")
FL_FINAL_STATES <- c("Final", "Completed Early", "Game Over")

.fl_fmt_utc <- function(t) format(t, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
.fl_parse_utc <- function(x) {
  x <- as.character(x)
  as.POSIXct(substr(x, 1L, 19L), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
}
.fl_is_utc_iso <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) &&
    grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", x) &&
    !is.na(.fl_parse_utc(x))
}
.fl_or <- function(a, b) if (is.null(a)) b else a

# ------------------------------------------------------------------------------
# Inputs
# ------------------------------------------------------------------------------

#' Published matchup forecasts: matchups_index.json plus every week file
#'
#' @return list(season, forecast_time (POSIXct, the index's generated_at), games data.frame)
fl_read_matchups <- function(data_dir = WEB_DATA_DIR) {
  idx_path <- file.path(data_dir, "matchups_index.json")
  if (!file.exists(idx_path)) stop("fl_read_matchups(): missing ", idx_path)
  idx <- jsonlite::fromJSON(idx_path, simplifyVector = FALSE)
  forecast_time <- .fl_parse_utc(.fl_or(idx$generated_at, NA_character_))
  if (is.na(forecast_time)) stop("fl_read_matchups(): matchups_index.json has no UTC generated_at")
  weeks <- vapply(.fl_or(idx$available_weeks, list()), function(w) as.integer(w$week), integer(1))
  cols <- c("game_pk", "game_date", "game_type", "status_detail", "home_team", "away_team",
            "is_completed", "home_win_prob", "projection_source", "home_score", "away_score")
  parts <- lapply(weeks, function(wk) {
    f <- file.path(data_dir, "matchups", sprintf("week-%02d.json", wk))
    if (!file.exists(f)) stop("fl_read_matchups(): index lists week ", wk, " but ", f, " is missing")
    d <- jsonlite::fromJSON(f, simplifyVector = TRUE)
    if (!is.data.frame(d) || !nrow(d)) return(NULL)
    for (cn in setdiff(cols, names(d))) d[[cn]] <- NA
    d[, cols, drop = FALSE]
  })
  games <- do.call(rbind, Filter(Negate(is.null), parts))
  if (is.null(games)) games <- as.data.frame(setNames(replicate(length(cols), logical(0), simplify = FALSE), cols))
  games$game_pk <- as.integer(games$game_pk)
  games <- games[!duplicated(games$game_pk), , drop = FALSE]
  list(season = as.integer(.fl_or(idx$season, NA_integer_)), forecast_time = forecast_time, games = games)
}

#' First-pitch time per game from the cached season schedule
#'
#' One row per game_pk among MATCHUP_GAME_TYPES. A postponed game and its makeup
#' share a game_pk; the played (or still scheduled) row wins, as in
#' tools/export_web_data.R's dedupe_schedule_games(), so game_start is the time
#' the game was (or is now) actually set to start.
fl_schedule_starts <- function(schedule) {
  s <- as.data.frame(schedule, stringsAsFactors = FALSE)
  s <- s[as.character(s$game_type) %in% MATCHUP_GAME_TYPES, , drop = FALSE]
  st <- as.character(s$status_detailed_state)
  rank <- ifelse(st %in% c("Final", "Completed Early"), 1L,
          ifelse(st == "Scheduled", 2L, ifelse(st == "Postponed", 3L, 4L)))
  s <- s[order(s$game_pk, rank), , drop = FALSE]
  s <- s[!duplicated(s$game_pk), , drop = FALSE]
  data.frame(game_pk = as.integer(s$game_pk),
             game_start = .fl_parse_utc(s$game_date),
             schedule_status = as.character(s$status_detailed_state),
             stringsAsFactors = FALSE)
}

#' Join published forecasts to first-pitch times
fl_games <- function(matchups_games, starts) {
  g <- merge(matchups_games, starts, by = "game_pk", all.x = FALSE, all.y = FALSE)
  g$home_won <- ifelse(isTRUE_vec(g$is_completed) & !is.na(g$home_score) & !is.na(g$away_score),
                       g$home_score > g$away_score, NA)
  g$season <- as.integer(substr(as.character(g$game_date), 1L, 4L))
  g[order(g$game_start, g$game_pk), , drop = FALSE]
}
isTRUE_vec <- function(x) !is.na(x) & as.logical(x)

# ------------------------------------------------------------------------------
# baseline_home_record (owner proposal, front-office#297; identical in all sports)
#   1. each team's record before the game, shrunk toward .500 by +5 W and +5 L;
#   2. log5 of the two shrunk rates -> neutral-site home probability;
#   3. shifted in log-odds by logit(previous regular season's league home win rate).
# "Before the game" = results of the same season whose first pitch is at least
# LEDGER_RESULT_BUFFER_HOURS before the cutoff, where the cutoff is
# min(forecast_generated_at, game_start). Regular season and postseason games
# both count, as both appear in the published record.
# ------------------------------------------------------------------------------

#' League home win rate for a season, from config.R's pinned table
fl_league_home_rate <- function(season, table = MLB_LEAGUE_HOME_WIN_RATE) {
  e <- table[[as.character(season)]]
  if (is.null(e)) {
    stop(sprintf(paste0("No league home win rate for %s in config.R MLB_LEAGUE_HOME_WIN_RATE. ",
                        "Add it (Rscript tools/build_forecast_ledger.R --derive-home-rate %s) ",
                        "before logging %s games."), season, season, as.integer(season) + 1L))
  }
  e$home_wins / e$games
}

#' Recompute a season's league home win rate from its cached schedule
fl_derive_home_rate <- function(schedule) {
  s <- as.data.frame(schedule, stringsAsFactors = FALSE)
  s <- s[s$game_type == "R" & s$status_detailed_state %in% c("Final", "Completed Early") &
           !is.na(s$home_score) & !is.na(s$away_score) & s$home_score != s$away_score, , drop = FALSE]
  s <- s[!duplicated(s$game_pk), , drop = FALSE]
  list(home_wins = sum(s$home_score > s$away_score), games = nrow(s))
}

fl_clamp <- function(p, lim = LEDGER_PROB_CLAMP) pmin(pmax(p, lim[1]), lim[2])

fl_log5 <- function(a, b) (a - a * b) / (a + b - 2 * a * b)

#' baseline_home_record for target games
#'
#' @param targets data.frame with game_pk, home_team, away_team, season, cutoff (POSIXct)
#' @param results data.frame of completed games: home_team, away_team, season, game_start, home_won
#' @return numeric vector, rounded to 4 dp
baseline_home_record <- function(targets, results,
                                 shrink = LEDGER_RECORD_SHRINK_GAMES,
                                 buffer_hours = LEDGER_RESULT_BUFFER_HOURS,
                                 home_rate_fn = fl_league_home_rate) {
  if (!nrow(targets)) return(numeric(0))
  results <- results[!is.na(results$home_won), , drop = FALSE]
  done_by <- results$game_start + buffer_hours * 3600
  rec <- function(team, season, cutoff) {
    k <- results$season == season & done_by <= cutoff
    home <- k & results$home_team == team
    away <- k & results$away_team == team
    w <- sum(results$home_won[home]) + sum(!results$home_won[away])
    l <- sum(!results$home_won[home]) + sum(results$home_won[away])
    (w + shrink) / (w + l + 2 * shrink)
  }
  vapply(seq_len(nrow(targets)), function(i) {
    t <- targets[i, ]
    ph <- rec(t$home_team, t$season, t$cutoff)
    pa <- rec(t$away_team, t$season, t$cutoff)
    neutral <- fl_log5(ph, pa)
    h <- home_rate_fn(t$season - 1L)
    fl_clamp(round(stats::plogis(stats::qlogis(neutral) + stats::qlogis(h)), 4))
  }, numeric(1))
}

# ------------------------------------------------------------------------------
# Candidate rows
# ------------------------------------------------------------------------------
.fl_real_team <- function(x) !is.na(x) & grepl("^[A-Z]{2,4}$", x) & x != "MLB"

fl_make_rows <- function(g, kind, forecast_time, results) {
  if (!nrow(g)) return(list())
  cutoff <- if (identical(kind, "genuine")) pmin(rep(forecast_time, nrow(g)), g$game_start) else g$game_start
  attributes(cutoff) <- attributes(g$game_start)
  base <- baseline_home_record(
    data.frame(game_pk = g$game_pk, home_team = g$home_team, away_team = g$away_team,
               season = g$season, stringsAsFactors = FALSE) |> transform(cutoff = cutoff),
    results)
  lapply(seq_len(nrow(g)), function(i) {
    list(
      game_id               = as.character(g$game_pk[i]),
      game_date             = as.character(g$game_date[i]),
      game_start            = .fl_fmt_utc(g$game_start[i]),
      home_team             = as.character(g$home_team[i]),
      away_team             = as.character(g$away_team[i]),
      kind                  = kind,
      forecast_generated_at = .fl_fmt_utc(forecast_time),
      home_win_probability  = fl_clamp(round(as.numeric(g$home_win_prob[i]), 4)),
      baseline_coin_flip    = 0.5,
      baseline_home_record  = base[i],
      home_won              = if (is.na(g$home_won[i])) NA else as.logical(g$home_won[i])
    )
  })
}

#' Genuine candidates: published before first pitch, game not started at run time
fl_genuine_candidates <- function(games, forecast_time, run_time,
                                  horizon_hours = LEDGER_GENUINE_HORIZON_HOURS) {
  st <- as.character(games$schedule_status)
  keep <- !isTRUE_vec(games$is_completed) &
    !is.na(games$game_start) & !is.na(games$home_win_prob) &
    !(st %in% c(FL_FINAL_STATES, "In Progress", "Postponed", "Cancelled", "Suspended")) &
    .fl_real_team(games$home_team) & .fl_real_team(games$away_team) &
    forecast_time < games$game_start &
    run_time < games$game_start &
    games$game_start <= forecast_time + horizon_hours * 3600
  games[keep, , drop = FALSE]
}

#' Backtest candidates: completed games of one season with a pre-game forecast.
#' Regular season: the walk-forward Elo probability. Postseason: the forecast from
#' end-of-regular-season Elo (projection_source "current_elo"; the Elo engine does
#' not update during the postseason, so it uses no postseason result).
fl_backtest_candidates <- function(games, season) {
  ok_src <- games$projection_source == "walk_forward" |
    (games$game_type != "R" & games$projection_source == "current_elo")
  keep <- games$season == season & !is.na(games$home_won) & !is.na(games$home_win_prob) &
    !is.na(games$game_start) & ok_src %in% TRUE &
    .fl_real_team(games$home_team) & .fl_real_team(games$away_team)
  games[keep, , drop = FALSE]
}

# ------------------------------------------------------------------------------
# Merge (append-only)
# ------------------------------------------------------------------------------
.fl_key <- function(r) paste(r$game_id, r$kind, sep = "|")

#' Merge candidate rows into existing ones under the append-only rules
#'
#' @return list(rows, added, filled, moved, flags)
fl_merge <- function(existing, candidates, games) {
  rows <- existing
  keys <- vapply(rows, .fl_key, character(1))
  by_pk <- split(seq_len(nrow(games)), as.character(games$game_pk))
  filled <- 0L; moved <- 0L; flags <- character(0)
  for (i in seq_along(rows)) {
    r <- rows[[i]]
    gi <- by_pk[[r$game_id]]
    if (is.null(gi)) next
    g <- games[gi[1], ]
    if (is.null(r$home_won) || is.na(r$home_won)) {
      new_start <- g$game_start
      if (!is.na(new_start) && !identical(.fl_fmt_utc(new_start), r$game_start)) {
        if (.fl_parse_utc(r$forecast_generated_at) < new_start || identical(r$kind, "backtest")) {
          rows[[i]]$game_start <- .fl_fmt_utc(new_start)
          rows[[i]]$game_date  <- as.character(g$game_date)
          moved <- moved + 1L
        } else {
          flags <- c(flags, sprintf("game %s (%s) moved to %s, not after its forecast %s; row left as is",
                                    r$game_id, r$kind, .fl_fmt_utc(new_start), r$forecast_generated_at))
        }
      }
      if (!is.na(g$home_won)) {
        rows[[i]]$home_won <- as.logical(g$home_won)
        filled <- filled + 1L
      } else {
        rows[[i]]$home_won <- NA
      }
    }
  }
  added <- 0L
  for (cand in candidates) {
    k <- .fl_key(cand)
    if (k %in% keys) next
    rows[[length(rows) + 1L]] <- cand
    keys <- c(keys, k)
    added <- added + 1L
  }
  ord <- order(vapply(rows, function(r) r$game_start, character(1)),
               vapply(rows, function(r) r$game_id, character(1)),
               vapply(rows, function(r) r$kind, character(1)))
  list(rows = rows[ord], added = added, filled = filled, moved = moved, flags = flags)
}

# ------------------------------------------------------------------------------
# Validation (contract v1, front-office#297) -- stops before anything is written
# ------------------------------------------------------------------------------
validate_forecast_ledger <- function(ledger) {
  p <- character(0)
  top <- c("schema_version", "sport", "season", "generated_at", "rows")
  if (!identical(names(ledger), top)) p <- c(p, sprintf("top-level keys must be %s", paste(top, collapse = ", ")))
  if (!identical(as.integer(ledger$schema_version), LEDGER_SCHEMA_VERSION)) p <- c(p, "schema_version != 1")
  if (!identical(ledger$sport, FL_SPORT)) p <- c(p, "sport != mlb")
  if (!is.character(ledger$season) || length(ledger$season) != 1L || !grepl("^[0-9]{4}$", ledger$season)) p <- c(p, "season must be a 4-digit string")
  if (!.fl_is_utc_iso(ledger$generated_at)) p <- c(p, "generated_at not UTC ISO 8601")
  gen_at <- if (.fl_is_utc_iso(ledger$generated_at)) .fl_parse_utc(ledger$generated_at) else NA
  keys <- character(0)
  for (r in ledger$rows) {
    id <- .fl_or(r$game_id, "?")
    if (!identical(names(r), FL_ROW_FIELDS)) { p <- c(p, sprintf("%s: fields/order differ from contract", id)); next }
    if (!is.character(r$game_id) || !nzchar(r$game_id)) p <- c(p, sprintf("%s: game_id must be a non-empty string", id))
    if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", .fl_or(r$game_date, "")) || is.na(as.Date(r$game_date, "%Y-%m-%d"))) {
      p <- c(p, sprintf("%s: bad game_date", id))
    } else if (!identical(substr(r$game_date, 1L, 4L), ledger$season)) {
      p <- c(p, sprintf("%s: game_date %s is outside season %s (one season per file)", id, r$game_date, ledger$season))
    }
    for (f in c("home_team", "away_team")) if (!is.character(r[[f]]) || !grepl("^[A-Z]{2,4}$", r[[f]])) p <- c(p, sprintf("%s: %s must be 2-4 capital letters", id, f))
    if (identical(r$home_team, r$away_team)) p <- c(p, sprintf("%s: home_team equals away_team", id))
    if (.fl_is_utc_iso(r$forecast_generated_at) && !is.na(gen_at) && .fl_parse_utc(r$forecast_generated_at) > gen_at) {
      p <- c(p, sprintf("%s: forecast_generated_at after the file's generated_at", id))
    }
    for (f in c("game_start", "forecast_generated_at")) if (!.fl_is_utc_iso(r[[f]])) p <- c(p, sprintf("%s: %s not UTC ISO 8601", id, f))
    if (!r$kind %in% FL_KINDS) p <- c(p, sprintf("%s: kind %s", id, r$kind))
    for (f in c("home_win_probability", "baseline_home_record")) {
      v <- r[[f]]
      if (!is.numeric(v) || length(v) != 1L || is.na(v) || v <= 0 || v >= 1) p <- c(p, sprintf("%s: %s not strictly inside (0, 1)", id, f))
    }
    if (!identical(as.numeric(r$baseline_coin_flip), 0.5)) p <- c(p, sprintf("%s: baseline_coin_flip must be exactly 0.5", id))
    if (!(length(r$home_won) == 1L && (is.na(r$home_won) || is.logical(r$home_won)))) p <- c(p, sprintf("%s: home_won must be true/false/null", id))
    if (identical(r$kind, "genuine") && .fl_is_utc_iso(r$forecast_generated_at) && .fl_is_utc_iso(r$game_start) &&
        !(.fl_parse_utc(r$forecast_generated_at) < .fl_parse_utc(r$game_start))) {
      p <- c(p, sprintf("%s: genuine row not generated before game_start", id))
    }
    keys <- c(keys, .fl_key(r))
  }
  if (anyDuplicated(keys)) p <- c(p, sprintf("duplicate (game_id, kind): %s", paste(unique(keys[duplicated(keys)]), collapse = ", ")))
  if (length(p)) stop("forecast ledger fails the contract:\n  ", paste(utils::head(p, 20), collapse = "\n  "), call. = FALSE)
  invisible(TRUE)
}

#' Fail when an existing row changed other than the allowed transitions
fl_assert_append_only <- function(before, after) {
  a <- after; names(a) <- vapply(after, .fl_key, character(1))
  p <- character(0)
  for (r in before) {
    k <- .fl_key(r); n <- a[[k]]
    if (is.null(n)) { p <- c(p, sprintf("%s disappeared", k)); next }
    for (f in setdiff(FL_ROW_FIELDS, c("home_won", "game_start", "game_date"))) {
      if (!identical(r[[f]], n[[f]])) p <- c(p, sprintf("%s: %s changed", k, f))
    }
    if (!is.na(r$home_won) && !identical(r$home_won, n$home_won)) p <- c(p, sprintf("%s: resolved home_won changed", k))
  }
  if (length(p)) stop("append-only violation:\n  ", paste(utils::head(p, 20), collapse = "\n  "), call. = FALSE)
  invisible(TRUE)
}

# ------------------------------------------------------------------------------
# Read / write. One row per line so a diff shows exactly which rows moved.
# ------------------------------------------------------------------------------
fl_read_ledger <- function(path) {
  if (!file.exists(path)) return(NULL)
  j <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  j$rows <- lapply(.fl_or(j$rows, list()), function(r) {
    r <- r[FL_ROW_FIELDS]
    names(r) <- FL_ROW_FIELDS
    if (is.null(r$home_won)) r$home_won <- NA
    for (f in c("home_win_probability", "baseline_coin_flip", "baseline_home_record")) r[[f]] <- as.numeric(r[[f]])
    r
  })
  j
}

fl_ledger_json <- function(ledger) {
  enc <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, na = "null", null = "null", digits = NA))
  head <- sprintf('{\n  "schema_version": %d,\n  "sport": %s,\n  "season": %s,\n  "generated_at": %s,\n  "rows": [',
                  as.integer(ledger$schema_version), enc(ledger$sport), enc(ledger$season), enc(ledger$generated_at))
  body <- if (length(ledger$rows)) paste0("\n    ", vapply(ledger$rows, enc, character(1)), collapse = ",") else ""
  paste0(head, body, if (length(ledger$rows)) "\n  ]\n}\n" else "]\n}\n")
}

# The ledger text written as-is (no trailing newline added), through
# R/atomic_write.R's write_atomic(). `con_writer(txt, tmp)` is a test seam.
.fl_write_text <- function(txt, tmp) {
  con <- file(tmp, open = "wb")
  on.exit(close(con))
  writeChar(txt, con, eos = NULL)
}
.fl_rows_of <- function(j) length(j$rows)

#' Write the published ledger atomically (MLB-Analytics#292).
#'
#' Append-only: the new file may not hold fewer rows than the file it replaces,
#' and an existing file that cannot be read is never overwritten (restore it
#' from backup or git instead). The one intended shrink is a season rollover:
#' when the existing file is a different season, build_forecast_ledger() has
#' already archived it (fl_archive_season()), and the new season starts over.
#' The shrink is allowed only if that archive is really there:
#' `<archive_dir>/forecast_ledger_<old season>.json` must read back with at
#' least as many rows as the file being replaced. Otherwise (for example a CLI
#' run with `--ledger` pointing at a missing file, so nothing was archived) the
#' write stops and the file is left unchanged.
fl_write_ledger <- function(ledger, path, con_writer = .fl_write_text, archive_dir = LEDGER_ARCHIVE_DIR) {
  validate_forecast_ledger(ledger)
  txt <- fl_ledger_json(ledger)
  min_rows <- NULL
  if (file.exists(path)) {
    old <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE),
                    warning = function(w) NULL, error = function(e) NULL)
    old_season <- as.character(old$season)
    if (length(old_season) == 1L && !identical(old_season, as.character(ledger$season))) {
      n_old <- length(old$rows)
      arch <- file.path(archive_dir, sprintf("forecast_ledger_%s.json", old_season))
      n_arch <- if (file.exists(arch)) {
        tryCatch(length(jsonlite::fromJSON(arch, simplifyVector = FALSE)$rows),
                 warning = function(w) NA_integer_, error = function(e) NA_integer_)
      } else NA_integer_
      if (is.na(n_arch) || n_arch < n_old) {
        why <- if (!file.exists(arch)) "does not exist" else if (is.na(n_arch)) "cannot be read" else
          sprintf("holds only %d rows", n_arch)
        stop(sprintf(paste0("forecast ledger: %s is season %s (%d rows) and the new ledger is season %s, ",
                            "but the archive %s %s. Refusing to start the new season over the old one ",
                            "before it is archived. The file was left unchanged."),
                     path, old_season, n_old, as.character(ledger$season), arch, why), call. = FALSE)
      }
      min_rows <- length(ledger$rows)
    }
  }
  write_atomic(path, function(tmp) con_writer(txt, tmp), check = "json",
               append_only = TRUE, min_rows = min_rows, count_rows = .fl_rows_of)
}

#' Season rollover (front-office#298 rule 5): keep the finished season's rows in
#' LEDGER_ARCHIVE_DIR before the published file starts over. Never overwrites a
#' different archive. Written atomically and append-only (MLB-Analytics#292):
#' an existing archive that cannot be read is never overwritten.
fl_archive_season <- function(existing, archive_dir = LEDGER_ARCHIVE_DIR, con_writer = .fl_write_text) {
  dir.create(archive_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(archive_dir, sprintf("forecast_ledger_%s.json", existing$season))
  txt <- fl_ledger_json(existing)
  if (file.exists(path)) {
    old <- fl_read_ledger(path)
    if (length(old$rows) > length(existing$rows)) {
      stop("forecast ledger archive ", path, " has more rows than the ledger being archived; refusing to overwrite")
    }
  }
  write_atomic(path, function(tmp) con_writer(txt, tmp), check = "json",
               append_only = TRUE, count_rows = .fl_rows_of)
  log_info(sprintf("Forecast ledger: season %s (%d rows) archived to %s; starting a new season file.",
                   existing$season, length(existing$rows), path), script = .FL_LOG_SCRIPT)
  path
}

# ------------------------------------------------------------------------------
# Build
# ------------------------------------------------------------------------------

#' Build the next ledger from the published matchups, the schedule and the existing ledger
#'
#' @param run_time POSIXct; stamps the file, and the backtest rows of a backfill
#' @param backfill_season integer season to add backtest rows for, or NULL
#' @param schedule schedule data.frame, or NULL to read CACHE_MLB_SCHEDULE(season)
#' @return list(ledger, stats)
build_forecast_ledger <- function(run_time = Sys.time(),
                                  data_dir = WEB_DATA_DIR,
                                  existing = fl_read_ledger(WEB_JSON_FORECAST_LEDGER),
                                  schedule = NULL,
                                  backfill_season = NULL,
                                  archive_dir = LEDGER_ARCHIVE_DIR) {
  run_time <- as.POSIXct(run_time, tz = "UTC")
  m <- fl_read_matchups(data_dir)
  season <- if (!is.null(backfill_season)) as.integer(backfill_season) else m$season
  if (is.null(schedule)) {
    sp <- CACHE_MLB_SCHEDULE(season)
    if (file.exists(sp)) schedule <- readRDS(sp)
  }
  if (!is.null(backfill_season) && !identical(as.integer(backfill_season), m$season)) {
    stop(sprintf("--backfill-season %s: the published matchup files are season %s", backfill_season, m$season))
  }
  rows_before <- .fl_or(existing$rows, list())
  rolled <- NULL
  if (!is.null(existing) && !identical(as.character(existing$season), as.character(m$season))) {
    if (as.integer(existing$season) > m$season) {
      stop(sprintf("forecast ledger is season %s but the published matchups are season %s; season may never go backwards",
                   existing$season, m$season))
    }
    rolled <- fl_archive_season(existing, archive_dir)
    rows_before <- list()
  }
  if (is.null(schedule)) {
    # No first-pitch times: nothing new can be logged or moved. Results still fill.
    log_warn(sprintf("forecast ledger: schedule cache for %s absent; no new rows, results only", season),
             script = .FL_LOG_SCRIPT)
    games <- m$games
    games$game_start <- as.POSIXct(rep(NA_real_, nrow(games)), origin = "1970-01-01", tz = "UTC")
    games$schedule_status <- NA_character_
    games$home_won <- ifelse(isTRUE_vec(games$is_completed) & !is.na(games$home_score), games$home_score > games$away_score, NA)
    games$season <- as.integer(substr(as.character(games$game_date), 1L, 4L))
    candidates <- list()
  } else {
    games <- fl_games(m$games, fl_schedule_starts(schedule))
    results <- games[!is.na(games$home_won), c("home_team", "away_team", "season", "game_start", "home_won")]
    gen <- fl_genuine_candidates(games, m$forecast_time, run_time)
    candidates <- fl_make_rows(gen, "genuine", m$forecast_time, results)
    if (!is.null(backfill_season)) {
      bt <- fl_backtest_candidates(games, season)
      candidates <- c(candidates, fl_make_rows(bt, "backtest", run_time, results))
    }
  }
  merged <- fl_merge(rows_before, candidates, games)
  fl_assert_append_only(rows_before, merged$rows)
  for (f in merged$flags) log_warn(paste("forecast ledger:", f), script = .FL_LOG_SCRIPT)
  ledger <- list(
    schema_version = LEDGER_SCHEMA_VERSION,
    sport          = FL_SPORT,
    season         = as.character(m$season),
    generated_at   = .fl_fmt_utc(run_time),
    rows           = merged$rows
  )
  validate_forecast_ledger(ledger)
  list(ledger = ledger,
       stats = list(archived = rolled, rows = length(merged$rows), added = merged$added, filled = merged$filled,
                    moved = merged$moved, flags = merged$flags,
                    genuine = sum(vapply(merged$rows, function(r) r$kind == "genuine", logical(1))),
                    backtest = sum(vapply(merged$rows, function(r) r$kind == "backtest", logical(1)))))
}

# ------------------------------------------------------------------------------
# Skill report: Brier and log loss of the model and both baselines, per kind
# ------------------------------------------------------------------------------
fl_skill <- function(rows) {
  out <- list()
  for (k in FL_KINDS) {
    rr <- Filter(function(r) identical(r$kind, k) && !is.na(r$home_won), rows)
    y <- as.numeric(vapply(rr, function(r) isTRUE(r$home_won), logical(1)))
    sc <- function(f) {
      p <- vapply(rr, function(r) as.numeric(r[[f]]), numeric(1))
      pc <- pmin(pmax(p, 1e-6), 1 - 1e-6)
      c(brier = if (length(y)) round(mean((p - y)^2), 4) else NA_real_,
        log_loss = if (length(y)) round(-mean(y * log(pc) + (1 - y) * log(1 - pc)), 4) else NA_real_,
        accuracy = if (length(y)) round(mean((p > 0.5) == (y == 1)), 4) else NA_real_)
    }
    out[[k]] <- list(n = length(rr),
                     model = sc("home_win_probability"),
                     coin_flip = sc("baseline_coin_flip"),
                     home_record = sc("baseline_home_record"))
  }
  out
}

fl_print_skill <- function(sk) {
  cat(sprintf("%-9s %6s  %-12s %7s %9s %9s\n", "kind", "n", "forecast", "Brier", "log loss", "accuracy"))
  for (k in names(sk)) for (nm in c("model", "coin_flip", "home_record")) {
    v <- sk[[k]][[nm]]
    cat(sprintf("%-9s %6d  %-12s %7.4f %9.4f %9.4f\n", k, sk[[k]]$n, nm, v[["brier"]], v[["log_loss"]], v[["accuracy"]]))
  }
}

# ------------------------------------------------------------------------------
# Pipeline entry point (run_full_pipeline.R stage 14e; schedule_weekly_offseason.bat step 2b)
# ------------------------------------------------------------------------------
run_forecast_ledger_update <- function(run_time = Sys.time(), out = WEB_JSON_FORECAST_LEDGER,
                                       archive_dir = LEDGER_ARCHIVE_DIR, ...) {
  res <- build_forecast_ledger(run_time = run_time, existing = fl_read_ledger(out), archive_dir = archive_dir, ...)
  fl_write_ledger(res$ledger, out, archive_dir = archive_dir)
  s <- res$stats
  log_info(sprintf("Forecast ledger: %d rows (%d genuine, %d backtest); +%d new, %d results filled, %d moved, %d flagged.",
                   s$rows, s$genuine, s$backtest, s$added, s$filled, s$moved, length(s$flags)),
           script = .FL_LOG_SCRIPT)
  invisible(res)
}

.fl_arg <- function(args, name, default = NULL) {
  i <- match(name, args)
  if (is.na(i) || i == length(args)) default else args[i + 1L]
}

# CLI only when this file is the Rscript entry point (keyed off commandArgs, not
# frame depth, as tools/publish_web.R explains); sourcing defines functions only.
.fl_is_cli <- function() {
  f <- sub("^--file=", "", grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE))
  length(f) == 1L && grepl("build_forecast_ledger[.]R$", f)
}

if (.fl_is_cli()) {
  args <- commandArgs(trailingOnly = TRUE)
  now <- .fl_arg(args, "--now")
  run_time <- if (is.null(now)) Sys.time() else .fl_parse_utc(now)
  if (is.na(run_time)) stop("--now must be UTC ISO 8601, e.g. 2026-12-08T15:00:00Z")
  data_dir <- .fl_arg(args, "--data-dir", WEB_DATA_DIR)
  ledger_in <- .fl_arg(args, "--ledger", WEB_JSON_FORECAST_LEDGER)
  sched_arg <- .fl_arg(args, "--schedule")
  schedule <- if (is.null(sched_arg)) NULL else readRDS(sched_arg)

  if ("--derive-home-rate" %in% args) {
    s <- as.integer(.fl_arg(args, "--derive-home-rate"))
    sch <- if (!is.null(schedule)) schedule else readRDS(CACHE_MLB_SCHEDULE(s))
    d <- fl_derive_home_rate(sch)
    pinned <- MLB_LEAGUE_HOME_WIN_RATE[[as.character(s)]]
    cat(sprintf("%d regular season from cache: %d home wins / %d games = %.4f; pinned in config.R: %s\n",
                s, d$home_wins, d$games, d$home_wins / d$games,
                if (is.null(pinned)) "none" else sprintf("%d / %d", pinned$home_wins, pinned$games)))
    quit(status = 0)
  }
  if ("--report" %in% args) {
    l <- fl_read_ledger(ledger_in)
    if (is.null(l)) stop("no ledger at ", ledger_in)
    fl_print_skill(fl_skill(l$rows))
    quit(status = 0)
  }

  backfill <- .fl_arg(args, "--backfill-season")
  dry <- "--dry-run" %in% args
  out <- .fl_arg(args, "--out", if (dry) tempfile("forecast_ledger_", fileext = ".json") else WEB_JSON_FORECAST_LEDGER)
  res <- build_forecast_ledger(run_time = run_time, data_dir = data_dir,
                               existing = fl_read_ledger(ledger_in), schedule = schedule,
                               backfill_season = if (is.null(backfill)) NULL else as.integer(backfill))
  fl_write_ledger(res$ledger, out)
  s <- res$stats
  cat(sprintf("[INFO] %s%s: %d rows (%d genuine, %d backtest); +%d new, %d results filled, %d moved, %d flagged\n",
              if (dry) "DRY RUN wrote " else "wrote ", out, s$rows, s$genuine, s$backtest,
              s$added, s$filled, s$moved, length(s$flags)))
  for (f in s$flags) cat("[FLAG] ", f, "\n", sep = "")
  if (!dry) log_info(sprintf("Forecast ledger written: %d rows, +%d new, %d filled.", s$rows, s$added, s$filled),
                     script = .FL_LOG_SCRIPT)
}
