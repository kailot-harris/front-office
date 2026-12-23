# ==============================================================================
# tools/refresh_live_results.R - fill finished scores into the committed web JSON
#
# WHY THIS EXISTS, AND WHY IT IS NOT build_matchups_dataset.R
#
# build_matchups_dataset.R rebuilds the whole slate payload from the pipeline
# caches (the hoopR schedule cache, team ratings, the prediction log). Those are
# gitignored, so it can only run on a machine that has run the pipeline. This
# script does the one narrow job that has to happen several times a day during
# the season - "games finished, write their scores in" - using only the JSON
# already committed under web/public/data plus ESPN's public scoreboard. No
# caches, no API key, no renv restore. That is what makes it runnable from a
# scheduled GitHub Action (.github/workflows/refresh-results.yml), which is the
# point: the full DAG runs once a day on one Windows box, and the site should
# not carry last night's games as "pending" for the other 23 hours.
#
# WHY ESPN AND NOT hoopR
#
# The payload's `game_id` IS an ESPN event id ("401909088"), so the join is an
# exact key match with no crosswalk. hoopR's own release assets are built from
# ESPN, so this is the same upstream the pipeline ingests - just the cheap path
# to it, and one that does not wait for the ~12:20 UTC rebuild. The client
# itself lives in tools/espn_scoreboard.R, shared with
# tools/verify_results_vs_espn.R so the alias table has exactly one definition.
#
# WHAT IT DELIBERATELY DOES NOT DO
#
#   * It never invents or alters a prediction. `predicted_margin`,
#     `predicted_home_win_prob`, `predicted_away_win_prob`, `predicted_winner`,
#     `has_projection` and `projection_basis` are copied through untouched. It
#     only GRADES them, and grading here is a pure function of fields already
#     committed in the file: `predicted_winner` versus who actually won. Nothing
#     is re-derived from current ratings, which would be hindsight grading.
#   * It never adds or removes games, and never touches `total_games`,
#     `available_slates`, `slates[].games_total` or `active_slate`. A schedule
#     change needs a real pipeline re-export, and `active_slate` is asserted
#     independently by publish_web.R's assertion B against the schedule cache -
#     a value this script cannot see and must not contradict.
#   * It never touches the prediction-log join fields
#     (`logged_predictions_matched`, `join_match_rate_pct`, `grading_state`,
#     `games_logged_basis` and the rest). Those describe how the projections
#     were sourced, not how the games turned out.
#
# WHAT IT DOES RECONCILE, AND WHY IT HAS TO
#
# Marking games complete without updating the counts that summarise them leaves
# the payload internally contradictory - and the web contract suite, which
# publish_web.R runs as assertion G, checks exactly these relations. So the
# script also recomputes, from the patched rows and nothing else:
#   * `completed_games` / `pending_games`
#   * each affected slate's `graded_total`, `correct_total`, `accuracy_pct`
# All four relations were verified against the committed 2026-10-27 payload
# before this script was written (slate 1: 52 games, 52 graded, 27 correct,
# 51.9% - reproduced exactly). `accuracy_pct` is null, not 0, for a slate with
# nothing graded yet, which is how the exporter writes it.
#
# LEAGUE LEADERS (NBA_analytics#254)
#
# After the scores, completed games that web/public/data/player_leaders.json
# does not yet include get their player box scores from ESPN's public game
# summary (same upstream as hoopR, jsonlite only), are added to the file's
# season_totals and the box-score and rate cards are rebuilt with
# build_player_leaders.R's own functions. RAPM cards are copied through (they
# update in the 09:00 run only). All or nothing and fail-safe: if any summary
# fails to fetch or parse, the leaders file is left unchanged and the score
# patching above is unaffected.
#
# Run a full pipeline pass whenever the caches refresh; this is a between-times
# top-up, not a replacement.
#
# Usage:
#   Rscript tools/refresh_live_results.R           # default 3-day lookback
#   Rscript tools/refresh_live_results.R 5         # widen the lookback
#   Rscript tools/refresh_live_results.R 2026-10-20 2026-10-26   # explicit range
# ==============================================================================

# ------------------------------------------------------------------------------
# Bootstrap: setwd() to this script's project root, then source siblings by bare
# filename (repo convention). Same helper shape as tools/publish_web.R.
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

# config.R loads no packages and its only side effect is dir.create() on the
# cache/web dirs, so it is safe under the jsonlite-only install the scheduled
# workflow sets up.
source("config.R")
source("tools/espn_scoreboard.R")
# Landing digest patcher (NBA#211). jsonlite-only, like this script.
source("tools/build_landing_digest.R")

# League leaders patcher (NBA_analytics#254). build_player_leaders.R is jsonlite
# and base R only; it is sourced for its definitions (autorun suppressed). Loading
# is fail-safe: if it cannot be sourced, the leaders step is skipped with a
# message and score patching runs exactly as before.
.rlr_leaders_env <- local({
  old <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA)
  Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
  on.exit(if (is.na(old)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN") else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old))
  env <- new.env(parent = globalenv())
  ok <- tryCatch({ sys.source("build_player_leaders.R", envir = env); TRUE },
                 error = function(e) {
                   message(sprintf("refresh_live_results: leaders patcher unavailable (%s); scores only.",
                                   conditionMessage(e)))
                   FALSE
                 })
  if (ok) env else NULL
})

#' Add newly finished games' player box scores to player_leaders.json
#'
#' Runs after score patching and can never undo it: any error is caught and
#' reported, and the leaders file is left unchanged (pl_refresh_leaders is all
#' or nothing across the night's games). Absent leaders file -> nothing to patch.
#' @return list(status, n_games, file)
.rlr_refresh_leaders <- function(leaders_path, matchups, summary_fetcher = NULL) {
  if (is.null(.rlr_leaders_env)) return(list(status = "patcher_unavailable", n_games = 0L, file = NULL))
  fetch <- summary_fetcher %||% .rlr_leaders_env$pl_espn_fetch_summary
  tryCatch(.rlr_leaders_env$pl_refresh_leaders(leaders_path, matchups, fetch_summary = fetch),
           error = function(e) list(status = sprintf("error: %s", conditionMessage(e)),
                                    n_games = 0L, file = NULL))
}

# Game detail patcher (NBA_analytics#338). tools/refresh_game_details.R is
# jsonlite and base R only; loading is fail-safe so a missing/broken helper
# never blocks score or leaders patching.
.rlr_game_details_env <- local({
  env <- new.env(parent = globalenv())
  ok <- tryCatch({ sys.source("tools/refresh_game_details.R", envir = env); TRUE },
                 error = function(e) {
                   message(sprintf("refresh_live_results: game detail patcher unavailable (%s); skipping game details.",
                                   conditionMessage(e)))
                   FALSE
                 })
  if (ok) env else NULL
})

#' Rebuild completed game detail files that still lack box scores
#'
#' Runs after leaders patching and can never undo score/leader updates: errors
#' are caught per game inside refresh_game_details() and at the wrapper level.
#' @return list(status, n_targets, n_updated, n_failed, updated_ids, failed_ids, files)
.rlr_refresh_game_details <- function(games_dir, matchups, summary_fetcher = NULL,
                                      now = Sys.time(),
                                      create_missing = TRUE,
                                      source = "nightly_preliminary",
                                      season = NULL,
                                      season_label = NULL) {
  if (is.null(.rlr_game_details_env)) {
    return(list(status = "patcher_unavailable", n_targets = 0L, n_updated = 0L,
                n_failed = 0L, updated_ids = character(0), failed_ids = character(0),
                files = character(0)))
  }
  fetch <- summary_fetcher %||% .rlr_game_details_env$rgd_espn_fetch_summary
  tryCatch(
    .rlr_game_details_env$refresh_game_details(
      matchups       = matchups,
      games_dir      = games_dir,
      fetch_summary  = fetch,
      now            = now,
      create_missing = create_missing,
      source         = source,
      season         = season,
      season_label   = season_label
    ),
    error = function(e) list(
      status = sprintf("error: %s", conditionMessage(e)),
      n_targets = 0L, n_updated = 0L, n_failed = 0L,
      updated_ids = character(0), failed_ids = character(0), files = character(0)
    )
  )
}

# Default lookback for the date sweep. ESPN's scoreboard is keyed by a single
# date, so an unbounded sweep over every pending date in a 1,200-game season is
# ~170 HTTP requests for the sake of one night's results. Three days covers the
# widest gap between scheduled slots (22:00 UTC to 13:00 UTC the next day) with
# room for a missed run, and is still three requests.
RLR_DEFAULT_LOOKBACK_DAYS <- 3L

# Vectorised isTRUE. `is_completed` round-trips as logical with NA possible, and
# `rows[rows$is_completed, ]` would then silently produce NA-filled rows.
.rlr_is_true <- function(x) !is.na(x) & x

# ------------------------------------------------------------------------------
# Patch
# ------------------------------------------------------------------------------

#' Which dates to ask ESPN about
#'
#' Only dates the payload actually schedules games on, only dates that are not
#' in the future, and only dates that still have something pending - asking
#' about a date whose games are all recorded cannot change anything.
#'
#' @param rows Matchup rows.
#' @param lookback_days How far back to sweep.
#' @param today Date treated as "now", for tests.
#' @return Character vector of YYYY-MM-DD, possibly empty.
pending_dates <- function(rows, lookback_days = RLR_DEFAULT_LOOKBACK_DAYS,
                          today = Sys.Date()) {
  d <- as.Date(substr(as.character(rows$game_date), 1, 10))
  open <- !.rlr_is_true(rows$is_completed) & !is.na(d) &
    d <= today & d >= (today - as.integer(lookback_days))
  sort(unique(as.character(d[open])))
}

#' Patch finished results into committed matchup rows
#'
#' Only rows that are currently incomplete AND come back final with both scores
#' are touched, so a re-run is a no-op and a partial ESPN response can never
#' blank out a score that is already recorded.
#'
#' `actual_winner` and `predicted_winner` are both team ABBREVIATIONS in this
#' payload (unlike the NFL repo's full franchise names), and the abbreviation is
#' taken from the payload's own row rather than from ESPN's reply - ESPN's
#' dialect is normalised by .espn_norm, but the payload's spelling is the one
#' every other field in the row already uses.
#'
#' @return list(rows, n_changed)
apply_results <- function(rows, results) {
  if (nrow(rows) == 0 || is.null(results) || nrow(results) == 0) {
    return(list(rows = rows, n_changed = 0L))
  }

  idx <- match(as.character(rows$game_id), as.character(results$game_id))
  n_changed <- 0L

  for (i in seq_len(nrow(rows))) {
    j <- idx[i]
    if (is.na(j)) next
    if (isTRUE(rows$is_completed[i])) next
    if (!isTRUE(results$is_final[j])) next

    hs <- results$home_score[j]
    as_ <- results$away_score[j]
    if (is.na(hs) || is.na(as_)) next

    # A tie is impossible in this sport - NBA games go to overtime until someone
    # wins - so unlike the NFL equivalent there is no tie branch. Guard anyway
    # rather than silently crediting the away side if ESPN ever reports one.
    if (hs == as_) {
      warning(sprintf("game %s came back %d-%d; refusing to grade a tie.",
                      rows$game_id[i], hs, as_), call. = FALSE)
      next
    }

    rows$is_completed[i]  <- TRUE
    rows$home_score[i]    <- hs
    rows$away_score[i]    <- as_
    rows$actual_margin[i] <- hs - as_
    winner <- if (hs > as_) rows$home_team[i] else rows$away_team[i]
    rows$actual_winner[i] <- winner
    rows$prediction_correct[i] <- identical(as.character(rows$predicted_winner[i]),
                                            as.character(winner))
    n_changed <- n_changed + 1L
  }

  list(rows = rows, n_changed = n_changed)
}

# ------------------------------------------------------------------------------
# Reconcile the counts that summarise the rows
# ------------------------------------------------------------------------------

#' Recompute the result-dependent summary fields from the patched rows
#'
#' Everything here is derived from `rows` alone. Fields describing the schedule
#' or the projection source are left exactly as the pipeline wrote them - see
#' the header for the full list and why.
recompute_summary <- function(payload) {
  rows <- payload$matchups
  done <- .rlr_is_true(rows$is_completed)

  payload$completed_games <- sum(done)
  payload$pending_games   <- sum(!done)

  slates <- payload$slates
  for (k in seq_len(nrow(slates))) {
    in_slate <- rows$slate == slates$slate[k]
    graded <- in_slate & done
    n_graded <- sum(graded)
    n_correct <- sum(.rlr_is_true(rows$prediction_correct) & graded)

    slates$graded_total[k]  <- n_graded
    slates$correct_total[k] <- n_correct
    # null, not 0, for a slate with nothing graded - that is how the exporter
    # writes it, and 0.0% would read as "we got every game wrong".
    slates$accuracy_pct[k] <- if (n_graded > 0) {
      round(n_correct / n_graded * 100, 1)
    } else {
      NA_real_
    }
  }
  payload$slates <- slates

  payload
}

# ------------------------------------------------------------------------------
# Write
# ------------------------------------------------------------------------------

#' Serialise the way the exporter does
#'
#' `na = "null"`. Verified empirically on the 2026-10-27 payload: a
#' fromJSON/toJSON round trip with this call is BYTE-IDENTICAL. `null = "null"`
#' instead DROPS null fields out of rows that have them, which breaks the JSON
#' contract the Next.js app and its vitest suite consume. If you change this
#' call, re-check the no-op round trip first.
#'
#' One exception to the round trip. The pipeline writes `neutral_site`,
#' `counts_in_standings` and `game_note` only on the few games that need them
#' (NBA Cup games). `fromJSON()` turns `matchups` into a data frame, so every
#' other game gets those columns as NA, and `na = "null"` would then write
#' them as null on every ordinary game (it did on 2026-12-11 and broke the
#' web schema test). `.rlr_drop_optional_na()` leaves them out again.
.rlr_json_text <- function(x) {
  x$matchups <- .rlr_drop_optional_na(x$matchups)
  as.character(jsonlite::toJSON(x, pretty = TRUE, auto_unbox = TRUE,
                                na = "null", digits = 4))
}

#' Matchup fields that exist only on the games that need them
RLR_OPTIONAL_MATCHUP_FIELDS <- c("neutral_site", "counts_in_standings", "game_note")

#' Turn a matchups data frame into a list of rows without NA optional fields
#'
#' Only when one of RLR_OPTIONAL_MATCHUP_FIELDS has an NA; otherwise the data
#' frame is returned unchanged, so the bytes stay the same as before. Every
#' other field keeps its NA, which `na = "null"` writes as null as before.
#' Checked on 2026-12-11: the 2026-12-10 pipeline file round-trips
#' byte-identical, and the nulled file comes back in the pipeline's shape.
.rlr_drop_optional_na <- function(m) {
  if (!is.data.frame(m)) return(m)
  opt <- intersect(RLR_OPTIONAL_MATCHUP_FIELDS, names(m))
  if (!length(opt) || !any(vapply(opt, function(f) anyNA(m[[f]]), logical(1)))) return(m)
  lapply(seq_len(nrow(m)), function(i) {
    row <- lapply(m, function(col) if (is.list(col)) col[[i]] else col[i])
    keep <- opt[!vapply(opt, function(f) is.na(row[[f]]), logical(1))]
    # The pipeline sets these before it adds the has_* flags, so they sit
    # just ahead of has_box_score in its output; keep that order.
    rest <- setdiff(names(row), opt)
    at <- match("has_box_score", rest)
    ord <- if (is.na(at)) c(rest, keep) else append(rest, keep, after = at - 1L)
    row[ord]
  })
}

#' Write only when the bytes would actually change
#'
#' The scheduled job runs three times a day whether or not anything happened.
#' Without this, every run rewrites `generated_at` and produces a commit that
#' says nothing - which trains you to ignore the commits that do matter.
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
# Entry point
# ------------------------------------------------------------------------------

#' Refresh the committed web JSON with any newly finished results
#'
#' @param dates Explicit dates to sweep; NULL derives them from the payload.
#' @param lookback_days Used only when `dates` is NULL.
#' @param payload_path Path to matchups_slates.json.
#' @param fetcher Injectable ESPN reader, for tests. Takes dates, returns a
#'   data.frame shaped like espn_fetch_dates().
#' @param today Date treated as "now", for tests.
#' @param now Time treated as "now" by the landing digest patch, for tests.
#' @return list(n_changed, dates, file)
refresh_live_results <- function(dates = NULL,
                                 lookback_days = RLR_DEFAULT_LOOKBACK_DAYS,
                                 payload_path = WEB_JSON_MATCHUPS_SLATES,
                                 fetcher = espn_fetch_dates,
                                 today = Sys.Date(),
                                 digest_path = file.path(dirname(payload_path), LD_FILE_NAME),
                                 leaders_path = file.path(dirname(payload_path), basename(WEB_JSON_PLAYER_LEADERS)),
                                 games_dir = file.path(dirname(payload_path), "games"),
                                 summary_fetcher = NULL,
                                 now = Sys.time(),
                                 create_missing_details = TRUE) {
  if (!file.exists(payload_path)) {
    stop(sprintf("refresh_live_results(): no payload at %s - run the pipeline first.",
                 payload_path))
  }

  payload <- jsonlite::fromJSON(payload_path, simplifyVector = TRUE)
  payload$matchups$game_id <- as.character(payload$matchups$game_id)

  # Memoize ESPN summary fetches per refresh_live_results() call so each game_id
  # is fetched at most once across leaders + game-detail refresh.
  base_summary_fetcher <- summary_fetcher %||%
    (if (!is.null(.rlr_leaders_env)) .rlr_leaders_env$pl_espn_fetch_summary else NULL) %||%
    (if (!is.null(.rlr_game_details_env)) .rlr_game_details_env$rgd_espn_fetch_summary else NULL)
  memo_summary_fetcher <- if (is.null(base_summary_fetcher)) {
    NULL
  } else {
    summary_cache <- new.env(parent = emptyenv())
    function(game_id) {
      key <- as.character(game_id)
      if (exists(key, envir = summary_cache, inherits = FALSE)) {
        return(get(key, envir = summary_cache, inherits = FALSE))
      }
      val <- base_summary_fetcher(game_id)
      assign(key, val, envir = summary_cache)
      val
    }
  }

  # Attach slate_label onto a copy of matchups for nightly box-score creation so
  # games/<id>.json receives the same slate_label as the morning run.
  rows_with_slate_labels <- function(rows) {
    out <- rows
    if (!("slate_label" %in% names(out)) &&
        "slate" %in% names(out) &&
        is.data.frame(payload$slates) &&
        all(c("slate", "slate_label") %in% names(payload$slates))) {
      lbl_map <- setNames(as.character(payload$slates$slate_label),
                          as.character(payload$slates$slate))
      out$slate_label <- unname(lbl_map[as.character(out$slate)])
    }
    out
  }

  # Leaders run on the rows as they stand after any score patching, including
  # games an earlier run already marked final (NBA_analytics#254).
  # The landing digest is re-derived on every run, not only when scores
  # changed: games marked final by an earlier run still have to reach today[],
  # and after midnight ET the digest rolls forward to the new date
  # (front-office#240). Absent digest -> nothing to patch.
  with_leaders <- function(res, rows) {
    digest_written <- ld_patch_digest_file(digest_path, rows, now)
    res$digest <- if (isTRUE(digest_written)) digest_path else NULL
    res$leaders <- .rlr_refresh_leaders(leaders_path, rows, memo_summary_fetcher)
    res$game_details <- .rlr_refresh_game_details(
      games_dir,
      rows_with_slate_labels(rows),
      memo_summary_fetcher,
      now = now,
      create_missing = create_missing_details,
      source = "nightly_preliminary",
      season = payload$season,
      season_label = payload$season_label
    )
    # Reconcile has_box_score / has_game_detail flags on matchups_slates.json
    # for any newly written games/<id>.json (contract #2 bijection). Never
    # touches any prediction or probability column.
    upd <- res$game_details$updated_ids %||% character(0)
    if (length(upd) > 0L) {
      hit <- payload$matchups$game_id %in% upd & .rlr_is_true(payload$matchups$is_completed)
      changed_flags <- FALSE
      if (any(hit)) {
        if ("has_box_score" %in% names(payload$matchups) && any(!.rlr_is_true(payload$matchups$has_box_score[hit]))) {
          payload$matchups$has_box_score[hit] <<- TRUE
          changed_flags <- TRUE
        }
        if ("has_game_detail" %in% names(payload$matchups) && any(!.rlr_is_true(payload$matchups$has_game_detail[hit]))) {
          payload$matchups$has_game_detail[hit] <<- TRUE
          changed_flags <- TRUE
        }
        # Attribution now lives inside games/<id>.json (#147); the standalone
        # explainability/<id>.json was folded in and removed.
        if ("has_explainability" %in% names(payload$matchups) && any(.rlr_is_true(payload$matchups$has_explainability[hit]))) {
          payload$matchups$has_explainability[hit] <<- FALSE
          changed_flags <- TRUE
        }
      }
      if (changed_flags) {
        payload$generated_at <<- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
        if (write_json_if_changed(payload, payload_path)) {
          res$file <- payload_path
        }
      }
    }
    res
  }

  if (is.null(dates)) {
    dates <- pending_dates(payload$matchups, lookback_days, today)
  }
  if (length(dates) == 0) {
    return(with_leaders(list(n_changed = 0L, dates = character(0), file = NULL), payload$matchups))
  }

  results <- fetcher(dates)
  patched <- apply_results(payload$matchups, results)

  if (patched$n_changed == 0) {
    return(with_leaders(list(n_changed = 0L, dates = dates, file = NULL), payload$matchups))
  }

  payload$matchups <- patched$rows
  payload <- recompute_summary(payload)
  payload$generated_at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

  written <- write_json_if_changed(payload, payload_path)
  with_leaders(list(n_changed = patched$n_changed, dates = dates,
                    file = if (written) payload_path else NULL),
               payload$matchups)
}

# The run log's league-leaders line. `windows` (pl_refresh_leaders(): updated,
# skipped_old_schema or skipped_error) is named whenever the file was rewritten,
# so a night without game windows shows up in the log.
.rlr_leaders_log_line <- function(leaders) {
  sprintf("League leaders: %s (%d game(s) added)%s%s", leaders$status, as.integer(leaders$n_games %||% 0L),
          if (is.null(leaders$file)) "" else sprintf(", rewrote %s", basename(leaders$file)),
          if (is.null(leaders$windows)) "" else sprintf("; windows %s", leaders$windows))
}

# Entry point for the scheduled workflow.
local({
  argv <- commandArgs(trailingOnly = FALSE)
  files <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("refresh_live_results\\.R$", files))) return(invisible(NULL))

  args <- commandArgs(trailingOnly = TRUE)
  dates <- NULL
  lookback <- RLR_DEFAULT_LOOKBACK_DAYS

  if (length(args) >= 2) {
    dates <- as.character(seq(as.Date(args[1]), as.Date(args[2]), by = "day"))
  } else if (length(args) == 1 && grepl("^[0-9]+$", args[1])) {
    lookback <- as.integer(args[1])
  } else if (length(args) == 1) {
    dates <- as.character(as.Date(args[1]))
  }

  res <- refresh_live_results(dates = dates, lookback_days = lookback)

  cat(sprintf("Dates swept: %d%s\n", length(res$dates),
              if (length(res$dates)) sprintf(" (%s .. %s)", min(res$dates), max(res$dates)) else ""))
  cat(sprintf("Newly completed games written: %d\n", res$n_changed))
  if (is.null(res$file)) {
    cat("No files changed.\n")
  } else {
    cat(sprintf("Files rewritten: %s\n", basename(res$file)))
  }
  cat(sprintf("Landing digest: %s\n", if (is.null(res$digest)) "unchanged" else "rewritten"))
  if (!is.null(res$leaders)) cat(.rlr_leaders_log_line(res$leaders), "\n", sep = "")
  if (!is.null(res$game_details)) {
    cat(sprintf("Game details: %s (%d updated, %d failed)\n",
                res$game_details$status,
                res$game_details$n_updated %||% 0L,
                res$game_details$n_failed %||% 0L))
  }
})
