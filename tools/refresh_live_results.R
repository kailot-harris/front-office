# ==============================================================================
# tools/refresh_live_results.R - fill finished scores into the committed web JSON
#
# WHY THIS EXISTS, AND WHY IT IS NOT export_web_datasets.R
#
# export_web_datasets.R rebuilds all ten payloads from the pipeline caches
# (cache/schedules.rds, cache/team_ratings.rds, cache/accuracy_history.rds and
# the rest). This script does the one narrow job that has to happen several
# times a day during the season - "games finished, write their scores in" -
# using only the JSON already committed under web/public/data plus the public
# nflverse schedule file. No pipeline caches, no API key, no renv restore. That
# is what makes it runnable from a scheduled GitHub Action
# (.github/workflows/refresh-results.yml), which is the whole point: the full
# DAG runs once a day on one Windows box, and the site should not carry
# yesterday's scores for the other 23 hours.
#
# WHY nflverse games.csv AND NOT ESPN
#
# https://raw.githubusercontent.com/nflverse/nfldata/master/data/games.csv
# carries `game_id` in the EXACT format the payload already uses
# ("2026_08_PIT_NO"), so the join is an exact key match with no team-abbreviation
# crosswalk. ESPN's scoreboard would need one (WSH/WAS, LAR/LA), and every alias
# table is a second thing to drift. The file is plain CSV read by base R
# `read.csv` - not even jsonlite is needed to fetch it. nflverse is the same
# upstream the repo already ingests via nflreadr, just the cheap path to it.
#
# WHAT IT DELIBERATELY DOES NOT DO
#
#   * It never invents or alters a prediction. `home_win_prob`,
#     `projected_margin` and the rest of
#     the projection block are copied through untouched. It only GRADES them,
#     and grading here is a pure function of fields already committed in the
#     file (see .rlr_grade below) - not a recomputation from current ratings,
#     which would be hindsight grading.
#   * It never adds or removes games, and never touches `active_week`,
#     `available_weeks` or `total_games`. A schedule change needs a real
#     pipeline re-export, and `active_week` is asserted independently by
#     publish_web.R's assertion B against CACHE_SCHEDULES - a value this script
#     cannot see and must not contradict.
#   * It never marks a game complete in a week AFTER `active_week`. The web
#     contract suite asserts exactly that ("no game after the active week is
#     marked completed", tests/contracts/invariants.test.ts), so patching a
#     Thursday-night game of week N+1 before the pipeline has advanced
#     `active_week` would make publish_web.R's assertion G fail and block the
#     publish. Those finals are counted and reported as deferred; the next full
#     run picks them up.
#
# THE model_diagnostics.json COUPLING - READ THIS BEFORE EDITING
#
# matchups_current_week.json cannot be patched alone. The contract suite asserts
# that the number of completed matchups equals the LAST element of
# model_diagnostics.json's `n_games_graded` series plus the tied games it names in
# `ties_left_out` ("graded games reconcile with the diagnostics game count").
# Marking 14 new finals complete without touching the diagnostics breaks that
# assertion, and therefore the publish gate.
#
# That reconciliation is honourable to do here because the three season metrics
# are a pure function of the committed payload: every graded row carries
# `home_win_prob` and the final score, which is all accuracy, Brier and log loss
# need. Verified on the 2026-10-27 payload - 107 games, recomputed 62.6% /
# 0.2341 / 0.6633 against the committed 62.6 / 0.2341 / 0.6634 (log loss differs
# in the 4th decimal only, from accuracy_tracker.R's own clamping).
#
# The row is UPDATED IN PLACE, not appended: the series is one row per pipeline
# evaluation, and a cheap top-up is not an evaluation. The authoritative row is
# rebuilt from cache/accuracy_history.rds by export_web_datasets.R section 7 on
# the next full run, so anything written here is replaced rather than
# accumulated - this script writes no .rds and owns no history.
#
# LEAGUE LEADERS (NFL_analytics#230)
#
# After the scores, the non-model league leader cards in
# web/public/data/player_leaders.json are rebuilt from freshly fetched nflverse
# player data (play-by-play, weekly player stats, snap counts, the players table
# and Pro Football Reference weekly stats - the same release files
# nflreadr::load_*() read, downloaded with base R) using build_player_leaders.R's
# own functions. The total EPA card is model-based and is copied through; it
# updates in the 09:00 pipeline only. Fail-safe: this step runs after the score
# patching and can never undo it; if a fetch or the rebuild fails, the leaders
# file is left exactly as it was.
#
# PLAYOFF FINALS (NFL_analytics#516)
#
# Playoff games are not in matchups_current_week.json: that file is the 272-game
# regular season that the records and the diagnostics count. Their scores go into
# postseason.json, which the live wall, Live today, Matchups and /postseason read.
# This step changes nothing else, and like the leaders step it can never undo or
# stop the score patching.
#
# Run a full export_web_datasets.R pass whenever the pipeline is refreshed; this
# is a between-times top-up, not a replacement.
#
# Usage:
#   Rscript tools/refresh_live_results.R              # current season
#   Rscript tools/refresh_live_results.R 2026         # explicit season
# ==============================================================================

# ------------------------------------------------------------------------------
# Bootstrap: setwd() to this script's project root, then source siblings by bare
# filename (repo convention - the repo is deliberately flat). Same helper shape
# as tools/publish_web.R; kept local rather than shared because this script must
# stay runnable with jsonlite alone.
# ------------------------------------------------------------------------------
.rlr_project_root <- function() {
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
  stop("refresh_live_results.R: cannot locate the project root (no config.R found).")
}

local({
  root <- .rlr_project_root()
  if (!identical(normalizePath(getwd(), winslash = "/", mustWork = FALSE), root)) setwd(root)
})

suppressPackageStartupMessages(library(jsonlite))

# config.R only - NOT logging_utils.R. config.R loads no packages and its only
# side effect is dir.create() on the cache/web dirs, so it is safe under the
# jsonlite-only install the scheduled workflow sets up. logging_utils.R writes
# into logs/, which a CI runner has no reason to carry.
source("config.R")
# Track-block classification report (NFL_analytics#392): pure base R, no side effects.
source("classification_metrics.R")
# Landing digest helpers (NFL_analytics#183): jsonlite-only, no side effects.
source(file.path("tools", "build_landing_digest.R"))

# League leaders rebuild (NFL_analytics#230). build_player_leaders.R loads
# jsonlite and base R only and has no side effects when sourced. Loading is
# fail-safe: if it cannot be sourced, the leaders step is skipped with a
# message and score patching runs exactly as before.
.rlr_leaders_env <- local({
  env <- new.env(parent = globalenv())
  ok <- tryCatch({ sys.source("build_player_leaders.R", envir = env); TRUE },
                 error = function(e) {
                   message(sprintf("refresh_live_results: leaders rebuild unavailable (%s); scores only.",
                                   conditionMessage(e)))
                   FALSE
                 })
  if (ok) env else NULL
})

# Preliminary ESPN box score builder (NFL_analytics#289). Base R + jsonlite only,
# zero local nflverse caches. Fail-safe: if it cannot be sourced, score patching
# still completes cleanly.
.rlr_details_env <- local({
  env <- new.env(parent = globalenv())
  ok <- tryCatch({ sys.source(file.path("tools", "refresh_game_details.R"), envir = env); TRUE },
                 error = function(e) {
                   message(sprintf("refresh_live_results: game details refresh unavailable (%s).",
                                   conditionMessage(e)))
                   FALSE
                 })
  if (ok) env else NULL
})

#' Rebuild the non-model league leader cards (never raises)
#'
#' Called after score patching. Any failure is caught and reported, and the
#' leaders file is left unchanged. Absent leaders file -> nothing to rebuild.
#' @param fetch NULL for the live nflverse release download, or an injected
#'   function(release_path) -> data.frame, for tests.
#' @return list(status, file)
.rlr_refresh_leaders <- function(leaders_path, season, fetch = NULL) {
  if (is.null(.rlr_leaders_env)) return(list(status = "rebuild_unavailable", file = NULL))
  tryCatch({
    f <- fetch %||% .rlr_leaders_env$ldr_fetch_release_rds
    .rlr_leaders_env$ldr_refresh_leaders(leaders_path, season = season, fetch = f)
  }, error = function(e) list(status = sprintf("error: %s", conditionMessage(e)), file = NULL))
}

NFLVERSE_GAMES_CSV <-
  "https://raw.githubusercontent.com/nflverse/nfldata/master/data/games.csv"

# Local null-coalesce. This script never sources logging_utils.R, which owns the
# canonical %||%, so this stays private rather than becoming a second public copy.
`%||%` <- function(a, b) if (is.null(a)) b else a

# Vectorised isTRUE. `is_completed` round-trips as logical with NA possible on a
# payload that predates the field, and `rows[rows$is_completed, ]` would then
# silently produce NA-filled rows rather than dropping them.
.rlr_is_true <- function(x) !is.na(x) & x

# ------------------------------------------------------------------------------
# Fetch
# ------------------------------------------------------------------------------

#' Fetch finished-game results for a season from the nflverse schedule file
#'
#' @param season Season year.
#' @param csv_reader Injectable reader, for tests. Takes a URL, returns a data.frame.
#' @return data.frame of game_id, home_score, away_score - finals only.
fetch_season_results <- function(season = CURRENT_SEASON,
                                 csv_reader = function(u) {
                                   utils::read.csv(u, stringsAsFactors = FALSE)
                                 }) {
  raw <- csv_reader(NFLVERSE_GAMES_CSV)

  need <- c("game_id", "season", "home_score", "away_score")
  missing <- setdiff(need, names(raw))
  if (length(missing)) {
    stop(sprintf("fetch_season_results(): games.csv is missing column(s): %s",
                 paste(missing, collapse = ", ")))
  }

  raw <- raw[as.integer(raw$season) == as.integer(season), , drop = FALSE]
  hs <- suppressWarnings(as.integer(raw$home_score))
  as_ <- suppressWarnings(as.integer(raw$away_score))

  # A scored row IS a final here: nflverse leaves both score columns empty until
  # a game is over and never carries a partial score. There is no status column
  # to consult, so "both scores present" is the only completeness signal - which
  # is why apply_results() additionally refuses to touch a row that is already
  # complete, rather than trusting this to be monotonic.
  keep <- !is.na(hs) & !is.na(as_)

  data.frame(
    game_id    = as.character(raw$game_id[keep]),
    home_score = hs[keep],
    away_score = as_[keep],
    stringsAsFactors = FALSE
  )
}

# ------------------------------------------------------------------------------
# Patch
# ------------------------------------------------------------------------------

#' Grade one finished game from fields the payload already carries
#'
#' Mirrors the invariants the contract suite enforces, so the two read the same:
#'   * actual_winner is the FULL FRANCHISE NAME ("Seattle Seahawks"), never the
#'     2-3 letter code - mixing those two ID spaces in one row is the join
#'     hazard CLAUDE.md warns about.
#'   * a tie is credited to NEITHER team (NA), not silently to the away side.
#'   * prediction_correct is (projected_margin > 0) == (the home team won), the
#'     same expression tests/contracts/invariants.test.ts uses, and is NA for a
#'     tie because the projection took a side and neither side won.
.rlr_grade <- function(row, home_score, away_score) {
  if (home_score == away_score) {
    row$actual_winner <- NA_character_
    row$prediction_correct <- NA
    return(row)
  }
  home_won <- home_score > away_score
  row$actual_winner <- if (home_won) row$home_team_name else row$away_team_name
  if (is.null(row$projected_margin) || is.na(row$projected_margin) || identical(row$has_projection, FALSE)) {
    row$prediction_correct <- NA
  } else {
    row$prediction_correct <- ((row$projected_margin > 0) == home_won)
  }
  row
}

#' Patch finished results into committed matchup rows
#'
#' Only rows that are currently incomplete AND come back scored are touched, so
#' a re-run is a no-op and a partial upstream file can never blank out a score
#' that is already recorded.
#'
#' @param rows data.frame of matchup rows read from matchups_current_week.json
#' @param results data.frame from fetch_season_results()
#' @param active_week The payload's own active_week; finals beyond it are deferred.
#' @return list(rows, n_changed, n_deferred)
apply_results <- function(rows, results, active_week) {
  if (nrow(rows) == 0 || nrow(results) == 0) {
    return(list(rows = rows, n_changed = 0L, n_deferred = 0L))
  }

  idx <- match(rows$game_id, results$game_id)
  n_changed <- 0L
  n_deferred <- 0L

  for (i in seq_len(nrow(rows))) {
    j <- idx[i]
    if (is.na(j)) next
    if (isTRUE(rows$is_completed[i])) next

    hs <- results$home_score[j]
    ascore <- results$away_score[j]
    if (is.na(hs) || is.na(ascore)) next

    # See the header: completing a game past active_week would fail the contract
    # suite and block the publish. Defer rather than half-publish.
    if (as.integer(rows$week[i]) > as.integer(active_week)) {
      n_deferred <- n_deferred + 1L
      next
    }

    rows$is_completed[i] <- TRUE
    rows$home_score[i]   <- hs
    rows$away_score[i]   <- ascore
    rows[i, ] <- .rlr_grade(rows[i, ], hs, ascore)
    n_changed <- n_changed + 1L
  }

  list(rows = rows, n_changed = n_changed, n_deferred = n_deferred)
}

# ------------------------------------------------------------------------------
# Diagnostics reconciliation
# ------------------------------------------------------------------------------

#' Recompute the three season metrics from the graded payload rows
#'
#' Pure function of committed fields, and a deliberate transcription of
#' grade_walkforward_games() in tools/backtest_common.R (~line 379) - the
#' function the pipeline itself grades with. The three details that matter, all
#' taken from there rather than from first principles:
#'
#'   * a tied game is left out, as summarise_graded_games() does (#460, owner
#'     decision 2026-12-21). It is still a completed game, so its id is
#'     returned in `ties_left_out`: completed = n_games_graded + those.
#'   * the log-loss probability clamp is 1e-6 (`pmin(pmax(p, 1e-6), 1 - 1e-6)`),
#'     not an arbitrary epsilon.
#'   * the probability is the payload's own `home_win_prob`, which is the
#'     exporter's record of `home_win_prob_prod`. Nothing is re-derived from
#'     current ratings - that would be hindsight grading.
#'
#' Verified (with ties still counted) against the committed 2026-10-27 diagnostics: 107 games, accuracy
#' 62.6% and Brier 0.2341 reproduced exactly; log loss comes back 0.6633 against
#' a committed 0.6634. That last 1e-4 is not a bug to chase - the payload rounds
#' `home_win_prob` to 3 decimals (0.605), while the pipeline computed its log
#' loss from the unrounded `home_win_prob_prod`. Grading from committed data
#' cannot recover the lost digits, and no test or display depends on the 4th
#' decimal. The authoritative value returns on the next full run.
#'
#' @param rows All matchup rows, post-patch.
#' @param clamp Log-loss probability clamp, matching backtest_common.R.
#' @return list(n_games_graded, ties_left_out, overall_accuracy, overall_brier,
#'   overall_logloss, calibration_curve) or NULL when nothing is graded yet (also when
#'   every completed game was tied: accuracy_tracker.R records no row then either).
recompute_diagnostics <- function(rows, clamp = 1e-6) {
  done <- rows[.rlr_is_true(rows$is_completed), , drop = FALSE]
  done <- done[!is.na(done$home_score) & !is.na(done$away_score), , drop = FALSE]
  tied <- done$home_score == done$away_score
  ties_left_out <- sort(as.character(done$game_id[tied]))
  done <- done[!tied, , drop = FALSE]
  if (nrow(done) == 0) return(NULL)

  home_win <- as.integer(done$home_score > done$away_score)
  p <- as.numeric(done$home_win_prob)
  correct <- as.integer((p > 0.5) == (home_win == 1L))

  p_clamped <- pmin(pmax(p, clamp), 1 - clamp)
  p_actual <- ifelse(home_win == 1L, p_clamped, 1 - p_clamped)

  list(
    n_games_graded     = nrow(done),
    ties_left_out      = ties_left_out,
    overall_accuracy   = round(mean(correct) * 100, 1),
    overall_brier      = round(mean((p - home_win)^2), 4),
    overall_logloss    = round(-mean(log(p_actual)), 4),
    calibration_curve  = recompute_calibration_curve(home_win, p)
  )
}

#' Recompute the calibration curve from every completed game's own fields
#'
#' Same ten 0.1-wide bins over predicted_win_prob as export_web_datasets.R
#' section 7's calib_curve builder, so the two never disagree on shape - only
#' this one is a pure function of the payload rows already in hand (no
#' cache/accuracy_history.rds game_key parsing needed). recompute_diagnostics()
#' leaves ties out before calling this, as that section does.
#'
#' @param home_win Integer 0/1 vector, one per completed game.
#' @param p Numeric predicted home_win_prob vector, same length as home_win.
#' @return data.frame with columns bin, predicted_mid, actual_win_rate, count.
recompute_calibration_curve <- function(home_win, p) {
  breaks <- seq(0.0, 1.0, by = 0.1)
  bin_idx <- findInterval(p, breaks, rightmost.closed = TRUE, all.inside = TRUE)

  rows <- lapply(1:10, function(b) {
    low <- breaks[b]
    high <- breaks[b + 1]
    in_bin <- bin_idx == b
    cnt <- sum(in_bin)
    mid <- round((low + high) / 2, 2)
    win_rate <- if (cnt > 0) round(mean(home_win[in_bin]), 2) else NA_real_
    data.frame(
      bin = sprintf("%.1f - %.1f", low, high),
      predicted_mid = mid,
      actual_win_rate = win_rate,
      count = cnt,
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, rows)
}

#' Update the last diagnostics row in place to match the patched payload
#'
#' The series is one row per pipeline evaluation; a cheap top-up is not an
#' evaluation, so this overwrites the tail rather than appending. True model
#' parameters - margin_sigma, home_field_adv, ensemble_weights - are left
#' exactly as the pipeline wrote them. calibration_curve is NOT a model
#' parameter, though: it is a pure function of completed games' own
#' home_win_prob and result, same as overall_accuracy/brier/logloss, so it is
#' recomputed here too (see recompute_calibration_curve()) - leaving it stale
#' would otherwise desync it from n_games_graded and fail the contract suite's
#' "calibration bin counts sum to the number of games actually graded" check
#' on every top-up run. brier_baseline is a constant (0.25) and
#' brier_improvement is derived from it rather than assumed.
#'
#' @return list(diag, changed)
reconcile_diagnostics <- function(diag, metrics) {
  if (is.null(metrics)) return(list(diag = diag, changed = FALSE))

  n <- length(diag$n_games_graded)
  if (n == 0) return(list(diag = diag, changed = FALSE))

  # A payload from before #460 has no ties_left_out; its count may equal the new one
  # by coincidence, so the ties are compared too.
  same_count <- identical(as.integer(diag$n_games_graded[n]), as.integer(metrics$n_games_graded))
  same_ties <- !is.null(diag$ties_left_out) &&
    setequal(unlist(diag$ties_left_out), metrics$ties_left_out)
  # A list, so that one id is still written as a JSON array.
  if (!is.null(diag$ties_left_out)) diag$ties_left_out <- as.list(unlist(diag$ties_left_out))
  if (same_count && same_ties) return(list(diag = diag, changed = FALSE))

  diag$ties_left_out       <- as.list(metrics$ties_left_out)

  diag$n_games_graded[n]   <- metrics$n_games_graded
  diag$overall_accuracy[n] <- metrics$overall_accuracy
  diag$overall_brier[n]    <- metrics$overall_brier
  diag$overall_logloss[n]  <- metrics$overall_logloss
  diag$calibration_curve   <- metrics$calibration_curve

  baseline <- diag$brier_baseline
  baseline_n <- if (length(baseline) >= n) baseline[n] else baseline[1]
  if (length(diag$brier_improvement) >= n && !is.na(baseline_n) && baseline_n > 0) {
    diag$brier_improvement[n] <-
      round((baseline_n - metrics$overall_brier) / baseline_n * 100, 2)
  }
  # last_evaluated is a per-row timestamp, not a stamp of "when this file was
  # written" - the row now describes more games, so it gets the current time.
  if (length(diag$last_evaluated) >= n) {
    diag$last_evaluated[n] <- format(Sys.time(), "%Y-%m-%d %H:%M:%OS6", tz = "UTC")
  }

  # Preserve genuine_pregame nulls when unpopulated (n_games == 0) so fromJSON/toJSON
  # round trip doesn't turn JSON null into {}
  if (!is.null(diag$genuine_pregame) && is.list(diag$genuine_pregame) &&
      identical(as.integer(diag$genuine_pregame$n_games), 0L)) {
    if (length(diag$genuine_pregame$accuracy) == 0L || is.null(diag$genuine_pregame$accuracy)) {
      diag$genuine_pregame$accuracy <- NA_real_
    }
    if (length(diag$genuine_pregame$brier) == 0L || is.null(diag$genuine_pregame$brier)) {
      diag$genuine_pregame$brier <- NA_real_
    }
    if (length(diag$genuine_pregame$logloss) == 0L || is.null(diag$genuine_pregame$logloss)) {
      diag$genuine_pregame$logloss <- NA_real_
    }
  }

  list(diag = diag, changed = TRUE)
}

# ------------------------------------------------------------------------------
# genuine_pregame / historical_backtest blocks (NFL_analytics#392)
# ------------------------------------------------------------------------------
#
# tests/test_backfill_and_provenance.R BFP-7f asserts
#   games + excluded over both blocks == completed matchups.
# Bumping n_games_graded alone (reconcile_diagnostics) broke it after every
# results refresh until the next full run. So the two blocks are rebuilt here
# from the same post-patch rows. A tie is ungraded in both blocks (NFL_analytics#460), as in
# forecast_ledger.json and export_web_datasets.R; classification$excluded counts the ties.
#
# Which block a game belongs to is NOT re-decided here. export_forecast_ledger.R
# already applies the rule (LOGGED_PREGAME and forecast generated before
# kickoff -> "genuine", else "backtest") and commits the answer as each ledger
# row's `kind`; this reads that field. A completed game with no ledger row had
# no forecast recorded before kickoff, so it is backtest. The next full run
# rebuilds both blocks from the prediction log, as it does the overall row.

#' game_id -> "genuine" / "backtest" from the committed forecast ledger
#' @return named character vector, or NULL when the ledger is missing/unreadable.
read_ledger_kinds <- function(ledger_path) {
  if (is.null(ledger_path) || !file.exists(ledger_path)) return(NULL)
  led <- tryCatch(jsonlite::fromJSON(ledger_path, simplifyVector = TRUE),
                  error = function(e) NULL)
  rows <- led$rows
  if (is.null(rows) || !is.data.frame(rows) || nrow(rows) == 0L) return(character(0))
  # A game can carry a row per kind; genuine wins (it is the pre-kickoff record).
  kinds <- tapply(as.character(rows$kind), as.character(rows$game_id),
                  function(k) if ("genuine" %in% k) "genuine" else "backtest")
  stats::setNames(as.character(kinds), names(kinds))
}

#' Grade one track block from completed rows; ties are left out of every figure
.rlr_track_block <- function(done, clamp = 1e-6) {
  cls <- if (exists(".build_pred_block_classification", mode = "function")) {
    .build_pred_block_classification(if (nrow(done) > 0L) done else NULL)
  } else NULL
  done <- done[done$home_score != done$away_score, , drop = FALSE]
  if (nrow(done) == 0L) {
    return(list(n_games = 0L, accuracy = NA_real_, brier = NA_real_,
                logloss = NA_real_, classification = cls))
  }
  home_win <- as.integer(done$home_score > done$away_score)
  p <- as.numeric(done$home_win_prob)
  correct <- as.integer((p > 0.5) == (home_win == 1L))
  p_clamped <- pmin(pmax(p, clamp), 1 - clamp)
  p_actual <- ifelse(home_win == 1L, p_clamped, 1 - p_clamped)
  list(n_games  = as.integer(nrow(done)),
       accuracy = round(mean(correct) * 100, 1),
       brier    = round(mean((p - home_win)^2), 4),
       logloss  = round(-mean(log(p_actual)), 4),
       classification = cls)
}

#' Rebuild genuine_pregame and historical_backtest from the patched rows
#' @param kinds read_ledger_kinds() output.
#' @return list(genuine_pregame, historical_backtest), or NULL when kinds is NULL.
recompute_track_blocks <- function(rows, kinds) {
  if (is.null(kinds)) return(NULL)
  done <- rows[.rlr_is_true(rows$is_completed), , drop = FALSE]
  done <- done[!is.na(done$home_score) & !is.na(done$away_score), , drop = FALSE]
  k <- unname(kinds[as.character(done$game_id)])
  genuine <- !is.na(k) & k == "genuine"
  list(genuine_pregame     = .rlr_track_block(done[genuine, , drop = FALSE]),
       historical_backtest = .rlr_track_block(done[!genuine, , drop = FALSE]))
}

#' Write the rebuilt blocks into diag. Only fields recomputed here are replaced;
#' anything else the pipeline put in a block is kept, except unavailable_reason,
#' which is dropped once the block has games. n_games == 0 keeps null metrics.
#' A new tie changes only classification$excluded (#460): n_games stays the same, so the
#' block keeps the pipeline's own figures and just the tie count is updated.
#' @return list(diag, changed)
reconcile_track_blocks <- function(diag, blocks) {
  if (is.null(blocks)) return(list(diag = diag, changed = FALSE))
  changed <- FALSE
  for (nm in c("genuine_pregame", "historical_backtest")) {
    old <- diag[[nm]]
    new <- blocks[[nm]]
    if (!is.null(old) && is.list(old) && identical(as.integer(old$n_games), new$n_games)) {
      new_ties <- new$classification$excluded
      old_ties <- if (is.null(old$classification$excluded)) 0L else old$classification$excluded
      if (is.null(new_ties) || as.integer(old_ties) == as.integer(new_ties)) next
      if (is.null(old$classification)) {
        diag[[nm]]$classification <- new$classification
      } else {
        diag[[nm]]$classification$excluded <- as.integer(new_ties)
      }
      changed <- TRUE
      next
    }
    blk <- if (is.list(old)) old else list()
    for (f in c("n_games", "accuracy", "brier", "logloss")) blk[[f]] <- new[[f]]
    if (!is.null(new$classification)) blk$classification <- new$classification
    if (new$n_games > 0L) blk$unavailable_reason <- NULL
    diag[[nm]] <- blk
    changed <- TRUE
  }
  list(diag = diag, changed = changed)
}

# ------------------------------------------------------------------------------
# Write
# ------------------------------------------------------------------------------

#' Serialise the way export_web_datasets.R's write_json_clean() does
#'
#' `na = "null"`, NOT `null = "null"`. Verified empirically on the 2026-10-27
#' payload: a fromJSON/toJSON round trip with `na = "null"` is BYTE-IDENTICAL,
#' while `null = "null"` (what the exporter passes, building its data
#' differently) DROPS the five null fields from every pending game - 1,320 diff
#' lines, and a broken JSON contract for the Next.js app and its vitest suite.
#' If you change this call, re-check the no-op round trip first.
.rlr_json_text <- function(x) {
  as.character(jsonlite::toJSON(x, pretty = TRUE, auto_unbox = TRUE,
                                na = "null", digits = 4))
}

#' Write only when the bytes would actually change
#'
#' The scheduled job runs three times a day whether or not anything happened.
#' Without this, every run rewrites the file and produces a commit that says
#' nothing - which trains you to ignore the commits that do matter.
#'
#' @return TRUE if the file was written
write_json_if_changed <- function(x, path) {
  new_text <- .rlr_json_text(x)
  if (file.exists(path)) {
    old_text <- paste(readLines(path, warn = FALSE), collapse = "\n")
    if (trimws(old_text) == trimws(new_text)) return(FALSE)
  }
  writeLines(new_text, path, useBytes = TRUE)
  TRUE
}

# ------------------------------------------------------------------------------
# Playoff finals (postseason.json, NFL_analytics#516)
# ------------------------------------------------------------------------------

# Same options as ps_to_json() in export_postseason.R, so an unchanged file keeps its bytes.
.rlr_post_json_text <- function(x) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA))
}

#' Record finished playoff games in a parsed postseason.json
#'
#' Fills the same fields build_postseason() fills for a final. Only a forecast made
#' before kickoff ("pregame") is graded; a "current" one is not, and the next full
#' export decides from the forecast ledger. A game that is already final is left alone.
#' @param post postseason.json parsed with simplifyVector = FALSE.
#' @param results fetch_season_results() output.
#' @return list(post, n_changed)
apply_postseason_results <- function(post, results) {
  n_changed <- 0L
  for (r in seq_along(post$rounds)) {
    for (i in seq_along(post$rounds[[r]]$games)) {
      g <- post$rounds[[r]]$games[[i]]
      j <- match(g$game_id, results$game_id)
      if (is.na(j) || identical(g$state, "final")) next
      hs <- results$home_score[j]; as_ <- results$away_score[j]
      g$state <- "final"
      g$home_score <- hs
      g$away_score <- as_
      if (hs != as_) {
        g$winner <- if (hs > as_) g$home$team else g$away$team
        if (identical(g$forecast$kind, "pregame")) {
          g$forecast_correct <- (g$forecast$home_win_probability >= 0.5) == (hs > as_)
          post$summary$graded <- post$summary$graded + 1L
          if (g$forecast_correct) post$summary$correct <- post$summary$correct + 1L
        }
      }
      post$rounds[[r]]$games[[i]] <- g
      post$summary$games_final <- post$summary$games_final + 1L
      if (identical(post$rounds[[r]]$code, "SB")) post$status <- "complete"
      n_changed <- n_changed + 1L
    }
  }
  list(post = post, n_changed = n_changed)
}

#' Patch postseason.json with new playoff finals (never raises)
#' @return the path if it was written, else NULL
.rlr_refresh_postseason <- function(path, results) {
  if (!file.exists(path)) return(NULL)
  tryCatch({
    res <- apply_postseason_results(jsonlite::fromJSON(path, simplifyVector = FALSE), results)
    if (res$n_changed == 0L) return(NULL)
    write_lines_atomic(.rlr_post_json_text(res$post), path, useBytes = TRUE)
    path
  }, error = function(e) {
    warning(sprintf("refresh_live_results: playoff finals not recorded (%s).", conditionMessage(e)), call. = FALSE)
    NULL
  })
}

# ------------------------------------------------------------------------------
# Entry point
# ------------------------------------------------------------------------------

#' Reconcile has_box_score and has_game_detail flags on matchups against disk
#'
#' Contract suite (web/tests/contracts/game-detail.test.ts) asserts that
#' `has_box_score` and `has_game_detail` match physical file existence of
#' `games/<game_id>.json` for every matchup row. Never touches predictions or
#' probabilities.
reconcile_game_detail_flags <- function(rows, games_dir) {
  if (is.null(rows) || nrow(rows) == 0L || is.null(games_dir) || !dir.exists(games_dir)) {
    return(list(rows = rows, n_flag_changed = 0L))
  }
  if (!("has_box_score" %in% names(rows))) rows$has_box_score <- rep(FALSE, nrow(rows))
  if (!("has_game_detail" %in% names(rows))) rows$has_game_detail <- rep(FALSE, nrow(rows))

  n_flag_changed <- 0L
  for (i in seq_len(nrow(rows))) {
    gid <- as.character(rows$game_id[i])
    exists_flag <- file.exists(file.path(games_dir, sprintf("%s.json", gid)))
    cur_box <- isTRUE(rows$has_box_score[i])
    cur_det <- isTRUE(rows$has_game_detail[i])
    if (!identical(cur_box, exists_flag) || !identical(cur_det, exists_flag)) {
      rows$has_box_score[i] <- exists_flag
      rows$has_game_detail[i] <- exists_flag
      n_flag_changed <- n_flag_changed + 1L
    }
  }
  list(rows = rows, n_flag_changed = n_flag_changed)
}

#' Refresh the committed web JSON with any newly finished results
#'
#' @param season Season year.
#' @param matchups_path Path to matchups_current_week.json.
#' @param diagnostics_path Path to model_diagnostics.json.
#' @param csv_reader Injectable reader, for tests.
#' @param games_dir Directory containing per-game games/<game_id>.json files.
#' @param crosswalk_path Path to nfl_team_crosswalk.json (game_id -> espn_event_id).
#' @param summary_fetcher Optional injectable function(espn_event_id) -> ESPN summary list.
#' @param postseason_path Path to postseason.json (playoff finals).
#' @param now Run time; its US Eastern date decides a landing digest roll-over.
#' @return list(n_changed, n_deferred, files, metrics, leaders, details)
refresh_live_results <- function(season = CURRENT_SEASON,
                                 matchups_path = WEB_JSON_MATCHUPS_CURRENT_WEEK,
                                 diagnostics_path = WEB_JSON_MODEL_DIAGNOSTICS,
                                 csv_reader = NULL,
                                 digest_path = file.path(dirname(matchups_path), "landing_digest.json"),
                                 leaders_path = file.path(dirname(matchups_path), "player_leaders.json"),
                                 leaders_fetch = NULL,
                                 games_dir = file.path(dirname(matchups_path), "games"),
                                 crosswalk_path = file.path(dirname(matchups_path), "nfl_team_crosswalk.json"),
                                 summary_fetcher = NULL,
                                 ledger_path = file.path(dirname(matchups_path), "forecast_ledger.json"),
                                 postseason_path = file.path(dirname(matchups_path), "postseason.json"),
                                 now = Sys.time()) {
  if (!file.exists(matchups_path)) {
    stop(sprintf("refresh_live_results(): no payload at %s - run export_web_datasets.R first.",
                 matchups_path))
  }

  results <- if (is.null(csv_reader)) {
    fetch_season_results(season)
  } else {
    fetch_season_results(season, csv_reader)
  }

  payload <- jsonlite::fromJSON(matchups_path, simplifyVector = TRUE)
  patched <- apply_results(payload$matchups, results, payload$active_week)
  payload$matchups <- patched$rows

  changed_files <- character(0)
  metrics <- NULL
  matchups_dirty <- patched$n_changed > 0

  # Preliminary ESPN box scores (NFL_analytics#289): write games/<id>.json for
  # completed games lacking a morning-finalized file, then reconcile
  # has_box_score / has_game_detail flags on matchups_current_week.json.
  # Guarded like the digest/leaders steps so callers that load only the score
  # helpers (tests/test_pure_functions.R) still work cleanly.
  details <- list(written = 0L, skipped_finalized = 0L, skipped_unchanged = 0L,
                  skipped_no_event_id = 0L, errors = character(0), files = character(0))
  details_env <- if (exists(".rlr_details_env", inherits = TRUE)) get(".rlr_details_env", inherits = TRUE) else NULL
  if (!is.null(details_env) && exists("refresh_game_details", envir = details_env, mode = "function")) {
    details <- tryCatch(
      details_env$refresh_game_details(
        matchups       = payload$matchups,
        games_dir      = games_dir,
        crosswalk_path = crosswalk_path,
        fetch_summary  = summary_fetcher
      ),
      error = function(e) {
        list(written = 0L, skipped_finalized = 0L, skipped_unchanged = 0L,
             skipped_no_event_id = 0L, errors = conditionMessage(e), files = character(0))
      }
    )
    if (length(details$files) > 0L) {
      changed_files <- c(changed_files, details$files)
    }
  }

  if (exists("reconcile_game_detail_flags", mode = "function")) {
    flag_rec <- reconcile_game_detail_flags(payload$matchups, games_dir)
    if (flag_rec$n_flag_changed > 0L) {
      payload$matchups <- flag_rec$rows
      matchups_dirty <- TRUE
    }
  }

  if (matchups_dirty) {
    if (write_json_if_changed(payload, matchups_path)) {
      changed_files <- c(changed_files, matchups_path)
    }
  }

  if (patched$n_changed > 0) {
    metrics <- recompute_diagnostics(payload$matchups)
    if (file.exists(diagnostics_path)) {
      diag <- jsonlite::fromJSON(diagnostics_path, simplifyVector = TRUE)
      rec <- reconcile_diagnostics(diag, metrics)
      # NFL_analytics#392: keep genuine + backtest n_games equal to completed games.
      if (exists("recompute_track_blocks", mode = "function")) {
        tb <- reconcile_track_blocks(rec$diag,
                                     recompute_track_blocks(payload$matchups, read_ledger_kinds(ledger_path)))
        rec <- list(diag = tb$diag, changed = rec$changed || tb$changed)
      }
      if (rec$changed && write_json_if_changed(rec$diag, diagnostics_path)) {
        changed_files <- c(changed_files, diagnostics_path)
      }
    } else {
      warning(sprintf("no diagnostics at %s - the contract suite's graded-count reconciliation will fail.",
                      diagnostics_path), call. = FALSE)
    }
  }

  # Playoff finals (NFL_analytics#516). Guarded like the steps below.
  if (exists(".rlr_refresh_postseason", mode = "function")) {
    changed_files <- c(changed_files, .rlr_refresh_postseason(postseason_path, results))
  }

  # Landing digest (NFL_analytics#183, front-office#240): re-derive today,
  # yesterday, record and calibration from the same patched rows, and roll the
  # digest forward once the Eastern date passes its slate_date. Runs even when
  # no game changed, so a digest written before an earlier top-up still
  # converges and the roll-over happens on the first run after midnight ET.
  # movers and season state are slot A's and are left alone.
  if (file.exists(digest_path) && exists("patch_landing_digest", mode = "function")) {
    digest <- jsonlite::fromJSON(digest_path, simplifyVector = FALSE)
    pd <- patch_landing_digest(digest, payload$matchups, now)
    if (pd$changed) {
      ld_write_digest(pd$digest, digest_path)
      changed_files <- c(changed_files, digest_path)
    }
  }

  # League leaders (NFL_analytics#230): last, so nothing above depends on it.
  # Guarded like the digest step, so a caller that loads only the score helpers
  # (tests/test_pure_functions.R) still patches scores.
  leaders <- if (exists(".rlr_refresh_leaders", mode = "function")) {
    .rlr_refresh_leaders(leaders_path, season, leaders_fetch)
  } else list(status = "rebuild_unavailable", file = NULL)
  if (!is.null(leaders$file)) changed_files <- c(changed_files, leaders$file)

  list(n_changed = patched$n_changed, n_deferred = patched$n_deferred,
       files = changed_files, metrics = metrics, leaders = leaders, details = details)
}

# Entry point for the scheduled workflow: Rscript tools/refresh_live_results.R [season]
local({
  argv <- commandArgs(trailingOnly = FALSE)
  files <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("refresh_live_results\\.R$", files))) return(invisible(NULL))

  args <- commandArgs(trailingOnly = TRUE)
  season <- if (length(args) > 0) as.integer(args[1]) else CURRENT_SEASON
  res <- refresh_live_results(season = season)

  cat(sprintf("Newly completed games written: %d\n", res$n_changed))
  if (res$n_deferred > 0) {
    cat(sprintf("Finals deferred (week > active_week, see header): %d\n", res$n_deferred))
  }
  if (!is.null(res$metrics)) {
    m <- res$metrics
    cat(sprintf("Diagnostics reconciled: %d graded, accuracy %.1f%%, Brier %.4f, log loss %.4f\n",
                m$n_games_graded, m$overall_accuracy, m$overall_brier, m$overall_logloss))
  }
  if (!is.null(res$details)) {
    cat(sprintf("Preliminary box scores: %d written, %d finalized skipped, %d unchanged\n",
                res$details$written, res$details$skipped_finalized, res$details$skipped_unchanged))
  }
  if (!is.null(res$leaders)) cat(sprintf("League leaders: %s
", res$leaders$status))
  if (length(res$files) == 0) {
    cat("No files changed.\n")
  } else {
    cat(sprintf("Files rewritten: %s\n", paste(basename(res$files), collapse = ", ")))
  }
})
