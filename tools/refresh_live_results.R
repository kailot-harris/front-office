# ==============================================================================
# tools/refresh_live_results.R — fill finished scores into the committed web JSON
#
# WHY THIS EXISTS, AND WHY IT IS NOT export_web_data.R
#
# export_matchup_slates() rebuilds every slate from the pipeline caches
# (mlb_schedule_*.rds, mlb_elo_history.rds, mlb_team_ratings.rds). Those are
# gitignored, so it can only ever run on a machine that has run the pipeline.
# This script does the one narrow job that has to happen every day during the
# postseason — "games finished, write their scores in" — using only the JSON
# already committed in web/public/data plus the public MLB Stats API. No
# caches, no API key, no renv restore. That is what makes it runnable from a
# scheduled GitHub Action (.github/workflows/refresh-results.yml).
#
# WHAT IT DELIBERATELY DOES NOT DO
#
#   * It never invents or regrades a prediction. home_win_prob,
#     projection_source and prediction_correct are copied through untouched.
#     Grading needs the walk-forward Elo probability, which lives in a cache
#     this script cannot see, and recomputing it from current Elo would be
#     hindsight grading (see HANDOFF.md section 4).
#   * It never adds or removes games. A schedule change — a postponement
#     creating a new game_pk, say — needs a real pipeline re-export.
#
# Run a full export_web_data.R pass whenever the pipeline is refreshed; this
# is a between-times top-up, not a replacement.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

source(file.path("tools", "world_series_summary.R"))
source(file.path("tools", "export_landing_digest.R"))
# Every file this script rewrites goes through R/atomic_write.R (MLB-Analytics#292),
# so a write that dies part way leaves the committed file as it was.
if (!exists("write_atomic", mode = "function")) source(file.path("R", "atomic_write.R"))

# League leaders patcher (MLB-Analytics#163). build_player_leaders.R is jsonlite
# and base R only; sourced for its definitions (autorun suppressed). Fail-safe:
# if unavailable, score patching runs as before.
.rlr_leaders_env <- local({
  old <- Sys.getenv("MLB_SKIP_STAGE_AUTORUN", unset = NA)
  Sys.setenv(MLB_SKIP_STAGE_AUTORUN = "1")
  on.exit(if (is.na(old)) Sys.unsetenv("MLB_SKIP_STAGE_AUTORUN") else Sys.setenv(MLB_SKIP_STAGE_AUTORUN = old))
  env <- new.env(parent = globalenv())
  ok <- tryCatch({ sys.source("build_player_leaders.R", envir = env); TRUE },
                 error = function(e) {
                   message(sprintf("refresh_live_results: leaders patcher unavailable (%s); scores only.",
                                   conditionMessage(e)))
                   FALSE
                 })
  if (ok) env else NULL
})

.rlr_refresh_leaders <- function(leaders_path, games, boxscore_fetcher = NULL) {
  if (is.null(.rlr_leaders_env)) return(list(status = "patcher_unavailable", n_games = 0L, file = NULL))
  fetch <- boxscore_fetcher %||% .rlr_leaders_env$pl_mlb_fetch_boxscore
  tryCatch(.rlr_leaders_env$pl_refresh_leaders(leaders_path, games, fetch_boxscore = fetch),
           error = function(e) list(status = sprintf("error: %s", conditionMessage(e)),
                                    n_games = 0L, file = NULL))
}

MLB_SCHEDULE_API <- "https://statsapi.mlb.com/api/v1/schedule"

# Statuses that mean "this game is over and the score is final". Mirrors the
# is_completed rule in build_matchup_slates(); keep the two in step.
COMPLETED_STATUSES <- c("Final", "Completed Early", "Game Over")

# Local null-coalesce. This script never sources logging_utils.R, which owns
# the canonical %||% (see its comment: that is the one definition in the repo),
# so this stays private rather than becoming a second public copy.
`%||%` <- function(a, b) if (is.null(a)) b else a

.as_int_or_na <- function(x) if (is.null(x)) NA_integer_ else as.integer(x)

#' Fetch finished-game results for a season from the public MLB Stats API
#'
#' @param season Season year
#' @param url_reader Injectable reader, for tests. Takes a URL, returns parsed JSON.
#' @return data.frame of game_pk, status_detail, home_score, away_score
fetch_season_results <- function(season = 2026,
                                 url_reader = function(u) jsonlite::fromJSON(u, simplifyVector = FALSE)) {
  url <- sprintf("%s?sportId=1&season=%d&gameTypes=R,F,D,L,W", MLB_SCHEDULE_API, season)
  raw <- url_reader(url)

  rows <- list()
  for (d in (raw$dates %||% list())) {
    for (g in (d$games %||% list())) {
      rows[[length(rows) + 1L]] <- data.frame(
        game_pk       = as.integer(g$gamePk),
        status_detail = as.character(g$status$detailedState %||% NA_character_),
        home_score    = .as_int_or_na(g$teams$home$score),
        away_score    = .as_int_or_na(g$teams$away$score),
        stringsAsFactors = FALSE
      )
    }
  }
  if (length(rows) == 0) {
    return(data.frame(game_pk = integer(0), status_detail = character(0),
                      home_score = integer(0), away_score = integer(0),
                      stringsAsFactors = FALSE))
  }
  do.call(rbind, rows)
}

#' Patch finished results into committed matchup rows
#'
#' Only rows that are currently incomplete AND come back final with both
#' scores are touched, so a re-run is a no-op and a partial API response can
#' never blank out a score that is already recorded.
#'
#' @param rows data.frame of matchup rows read from a week-NN.json
#' @param results data.frame from fetch_season_results()
#' @return List of rows (patched) and n_changed
apply_results <- function(rows, results) {
  if (nrow(rows) == 0 || nrow(results) == 0) {
    return(list(rows = rows, n_changed = 0L))
  }

  idx <- match(rows$game_pk, results$game_pk)
  n_changed <- 0L

  for (i in seq_len(nrow(rows))) {
    j <- idx[i]
    if (is.na(j)) next
    if (isTRUE(rows$is_completed[i])) next

    status <- results$status_detail[j]
    hs <- results$home_score[j]
    ascore <- results$away_score[j]
    if (!status %in% COMPLETED_STATUSES || is.na(hs) || is.na(ascore)) next

    rows$status_detail[i] <- status
    rows$is_completed[i]  <- TRUE
    rows$home_score[i]    <- hs
    rows$away_score[i]    <- ascore
    n_changed <- n_changed + 1L
  }

  list(rows = rows, n_changed = n_changed)
}

#' Recompute the index fields that depend on results, leaving the rest alone
#'
#' Week labels, dates and graded counts are not recomputed: nothing this
#' script does can change them (it never grades), and the anchor-Monday maths
#' that produced them lives in build_matchup_slates().
recompute_index <- function(index, all_rows, today = Sys.Date(), generated_at = NULL) {
  index$completed_games <- sum(vapply(all_rows, function(r) sum(r$is_completed), numeric(1)))
  index$generated_at <- generated_at %||%
    format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

  # Active week = the week whose date range holds today, when today is in
  # season. Same rule as build_matchup_slates(), derived from the index's own
  # start/end dates rather than re-deriving an anchor Monday.
  wk <- index$available_weeks
  starts <- as.Date(vapply(wk, function(w) w$start_date, character(1)))
  ends   <- as.Date(vapply(wk, function(w) w$end_date, character(1)))
  hit <- which(today >= starts & today <= ends)
  if (length(hit) == 1) {
    index$active_week <- wk[[hit]]$week
    for (k in seq_along(wk)) {
      wk[[k]]$status <- if (wk[[k]]$week < index$active_week) {
        "past"
      } else if (wk[[k]]$week == index$active_week) {
        "active"
      } else {
        "future"
      }
    }
    index$available_weeks <- wk
  }
  index
}

#' Write only when the bytes would actually change
#'
#' The scheduled job runs daily whether or not anything happened. Without
#' this, every run rewrites generated_at and produces a commit that says
#' nothing — which trains you to ignore the commits that do matter.
#'
#' @return TRUE if the file was written
write_json_if_changed <- function(x, path, pretty) {
  new_text <- as.character(jsonlite::toJSON(x, pretty = pretty, auto_unbox = TRUE, na = "null"))
  if (file.exists(path)) {
    old_text <- paste(readLines(path, warn = FALSE), collapse = "
")
    if (trimws(old_text) == trimws(new_text)) return(FALSE)
  }
  write_lines_atomic(new_text, path)
  TRUE
}

#' Basenames the manifest has frozen for a finished season
#'
#' A dataset marked lifecycle = "season_final" with a frozen_sha256 has its
#' bytes pinned: publish_web.R's assertion M refuses to publish anything at all
#' once one of them drifts (MLB-Analytics#147). This script runs unattended and
#' recomputes record and calibration from the prediction log on every pass, so
#' a re-grade landing in that log months after a season ended rewrites a final
#' record that no new game result justifies — which is how landing_digest.json
#' drifted on 2026-12-05 and blocked every MLB publish for the days after.
#' Reading the manifest rather than hard-coding names means a dataset frozen
#' later is covered without touching this file.
#'
#' @return Character vector of frozen file basenames (empty if no manifest)
frozen_dataset_files <- function(data_dir) {
  f <- file.path(data_dir, "data_manifest.json")
  if (!file.exists(f)) return(character(0))
  m <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  keep <- vapply(m$datasets, function(d) {
    identical(d$lifecycle, "season_final") &&
      !is.null(d$frozen_sha256) && nzchar(as.character(d$frozen_sha256))
  }, logical(1))
  if (!length(keep) || !any(keep)) return(character(0))
  vapply(m$datasets[keep], function(d) as.character(d$file), character(1))
}

#' TRUE when `path` is frozen and the refresher must leave it alone
.rlr_skip_frozen <- function(path, frozen) {
  if (!(basename(path) %in% frozen)) return(FALSE)
  message(sprintf(
    "refresh_live_results(): %s is frozen for a finished season - leaving it alone.",
    basename(path)))
  TRUE
}

#' Patch landing_digest.json (slots B/C; MLB-Analytics#125)
#'
#' Updates yesterday[] scores / status / final / hit from the API results and
#' recomputes record and calibration from the (patched) prediction log. today,
#' movers, season_state and next_milestone are slot A's and are left alone.
#' Never adds games and never invents a probability: a row keeps the
#' home_win_prob slot A wrote. Writes only when content changed.
#'
#' @return TRUE if the file was rewritten
refresh_landing_digest <- function(data_dir, results, log, now = Sys.time()) {
  f <- file.path(data_dir, LD_FILE)
  if (!file.exists(f)) return(FALSE)
  d <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  for (k in seq_along(d$yesterday)) {
    g <- d$yesterday[[k]]
    j <- match(as.integer(g$game_id), results$game_pk)
    if (is.na(j)) next
    status <- results$status_detail[j]
    final <- status %in% LD_FINAL_STATUSES && !is.na(results$home_score[j]) &&
      !is.na(results$away_score[j])
    g$status <- status
    g$final <- final
    hp <- if (is.null(g$home_win_prob)) NA_real_ else as.numeric(g$home_win_prob)
    if (final) {
      g$home_score <- results$home_score[j]
      g$away_score <- results$away_score[j]
      g["hit"] <- list(.ld_na_null(ld_hit(hp, g$home_score, g$away_score, status)))
    } else {
      g["hit"] <- list(NULL)
    }
    d$yesterday[[k]] <- g
  }
  slate <- as.Date(d$slate_date)
  d$record <- ld_record(log, slate)
  d$calibration <- ld_calibration(log, slate)
  new_text <- as.character(ld_to_json(d))
  old_text <- paste(readLines(f, warn = FALSE), collapse = "
")
  if (trimws(old_text) == trimws(new_text)) return(FALSE)
  d$generated_at <- format(as.POSIXct(now, tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  write_lines_atomic(ld_to_json(d), f, useBytes = TRUE)
  TRUE
}

#' Refresh the committed web JSON with any newly finished results
#'
#' @param season Season year
#' @param data_dir Directory holding matchups_index.json and matchups/
#' @param url_reader Injectable JSON reader, for tests
#' @param today Date treated as "now", for tests
#' @return List: n_changed, files (paths rewritten), world_series (summary or NULL)
refresh_live_results <- function(season = 2026,
                                 data_dir = file.path("web", "public", "data"),
                                 url_reader = NULL,
                                 today = Sys.Date(),
                                 leaders_path = file.path(data_dir, "player_leaders.json"),
                                 boxscore_fetcher = NULL) {
  index_file <- file.path(data_dir, "matchups_index.json")
  weeks_dir <- file.path(data_dir, "matchups")
  if (!file.exists(index_file)) {
    stop(sprintf("refresh_live_results(): no index at %s — run export_web_data.R first.",
                 index_file))
  }

  results <- if (is.null(url_reader)) {
    fetch_season_results(season)
  } else {
    fetch_season_results(season, url_reader)
  }

  index <- jsonlite::read_json(index_file, simplifyVector = FALSE)
  week_numbers <- vapply(index$available_weeks, function(w) as.integer(w$week), integer(1))

  frozen <- frozen_dataset_files(data_dir)
  all_rows <- list()
  changed_files <- character(0)
  frozen_skipped <- character(0)
  n_changed <- 0L

  for (wk in week_numbers) {
    f <- file.path(weeks_dir, sprintf("week-%02d.json", wk))
    if (!file.exists(f)) next
    rows <- jsonlite::fromJSON(f, simplifyDataFrame = TRUE)
    patched <- apply_results(rows, results)
    all_rows[[as.character(wk)]] <- patched$rows

    if (patched$n_changed > 0) {
      if (.rlr_skip_frozen(f, frozen)) {
        frozen_skipped <- c(frozen_skipped, f)
      } else {
        write_json_atomic(patched$rows, f, pretty = FALSE, auto_unbox = TRUE, na = "null")
        changed_files <- c(changed_files, f)
        n_changed <- n_changed + patched$n_changed
      }
    }
  }

  combined <- do.call(rbind, unname(all_rows))
  ws <- build_world_series_summary(combined, season = season)
  f_ws <- file.path(data_dir, "world_series.json")
  if (.rlr_skip_frozen(f_ws, frozen)) {
    frozen_skipped <- c(frozen_skipped, f_ws)
  } else if (!is.null(ws) && write_json_if_changed(ws, f_ws, pretty = TRUE)) {
    changed_files <- c(changed_files, f_ws)
  }

  # Carry the old generated_at into the candidate first, so an unchanged day
  # compares equal and writes nothing; only stamp a new time if something else
  # in the index really moved.
  candidate <- recompute_index(index, all_rows, today = today,
                               generated_at = index$generated_at)
  if (.rlr_skip_frozen(index_file, frozen)) {
    frozen_skipped <- c(frozen_skipped, index_file)
  } else if (write_json_if_changed(candidate, index_file, pretty = TRUE)) {
    # Something real moved, so the stamp is now meaningful. Write once more
    # with the current time.
    candidate$generated_at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    write_json_atomic(candidate, index_file, pretty = TRUE, auto_unbox = TRUE, na = "null")
    changed_files <- c(changed_files, index_file)
  }

  log <- combined[, intersect(LD_LOG_COLS, names(combined)), drop = FALSE]
  for (c in setdiff(LD_LOG_COLS, names(log))) log[[c]] <- NA
  f_ld <- file.path(data_dir, LD_FILE)
  if (.rlr_skip_frozen(f_ld, frozen)) {
    frozen_skipped <- c(frozen_skipped, f_ld)
  } else if (refresh_landing_digest(data_dir, results, log)) {
    changed_files <- c(changed_files, f_ld)
  }

  leader_games <- data.frame(
    game_id      = as.character(combined$game_pk),
    game_date    = combined$game_date,
    game_type    = combined$game_type,
    is_completed = combined$is_completed,
    stringsAsFactors = FALSE
  )
  # Guarded before the call, not after: .rlr_refresh_leaders() writes the file
  # itself, so checking its return value would be too late.
  if (.rlr_skip_frozen(leaders_path, frozen)) {
    frozen_skipped <- c(frozen_skipped, leaders_path)
    lr <- list(status = "frozen", file = NULL)
  } else {
    lr <- .rlr_refresh_leaders(leaders_path, leader_games, boxscore_fetcher = boxscore_fetcher)
    if (identical(lr$status, "updated") && !is.null(lr$file)) {
      changed_files <- c(changed_files, lr$file)
    }
  }

  list(n_changed = n_changed, files = changed_files, world_series = ws, leaders = lr,
       frozen_skipped = frozen_skipped)
}

# Entry point for the scheduled workflow: Rscript tools/refresh_live_results.R [season]
if (sys.nframe() == 0) {
  args <- commandArgs(trailingOnly = TRUE)
  season <- if (length(args) > 0) as.integer(args[1]) else 2026
  res <- refresh_live_results(season = season)

  cat(sprintf("Newly completed games written: %d\n", res$n_changed))
  if (length(res$frozen_skipped)) {
    cat(sprintf("Frozen, left alone: %s\n",
                paste(basename(res$frozen_skipped), collapse = ", ")))
  }
  if (!is.null(res$world_series)) {
    ws <- res$world_series
    cat(sprintf("World Series: %s %d-%d after %d of %d games%s\n",
                ws$status, ws$home_field$wins, ws$challenger$wins,
                ws$games_played, ws$games_scheduled,
                if (!is.na(ws$champion)) sprintf(" - champion: %s", ws$champion) else ""))
  }
}
