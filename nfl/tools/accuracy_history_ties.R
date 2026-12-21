# ==============================================================================
# tools/accuracy_history_ties.R  (NFL_analytics#460)
#
# Owner decision (2026-12-21): a tied game is left out of the season-wide accuracy.
#
# grade_walkforward_games() leaves ties out of every row accuracy_tracker.R appends
# from now on. Rows appended before that counted a tie as a home loss, inside season
# totals that keep no per-game figures. leave_ties_out_of_history() takes the tie's
# share back out of those rows, and correct_accuracy_history_ties() applies it to
# CACHE_ACCURACY_HISTORY once: it keeps an untouched copy of the file first, logs
# every old and new value, and does nothing when every row is already marked.
#
# Each row carries two columns:
#   ties_left_out   game_keys of the season's ties up to that row, joined by ";"
#                   ("" = none). NA = a row from before the rule, still to correct.
#   tie_correction  NA (row not rewritten), "exact" or "estimate" (see the table).
#
# Assumes the caller has sourced config.R (NFL_TEAMS, CACHE_ACCURACY_HISTORY,
# write_rds_atomic) and tools/backtest_common.R (read_accuracy_history_file).
# ==============================================================================

# The home win probability the grader used for a tie, by the row's old game count.
# A row holds season totals, and each run graded every game again, so the figure
# differs between rows. How each range was established is written up in
# NFL_analytics#460:
#   exact     the value is stored in the history, or running the grader as it was
#             at that date reproduces the row's stored Brier and log loss.
#   estimate  play-by-play was revised between that run and today and its inputs
#             are gone. The tie was an away pick (so counted correct) with every
#             available set of inputs; Brier is within 0.0001 of the true value
#             and log loss within 0.0002.
ACCURACY_HISTORY_TIE_PROBS <- data.frame(
  game_key = c(rep("2026|5|New York Giants|Washington Commanders", 5),
               "2026|15|Baltimore Ravens|Pittsburgh Steelers"),
  from_games = c(78L, 108L, 149L, 163L, 179L, 219L),
  to_games   = c(107L, 145L, 162L, 178L, 223L, 223L),
  home_win_prob = c(0.609881776143140, 0.397921167847, 0.473398150097,
                    0.479817792142, 0.476617686407, 0.655792215750769),
  basis = c("exact", "estimate", "estimate", "exact", "exact", "exact"),
  stringsAsFactors = FALSE
)

#' game_keys (season|week|away|home, as accuracy_tracker.R writes them) of tied games.
tied_game_keys <- function(sch, season) {
  t <- sch[sch$season == season & !is.na(sch$home_score) & !is.na(sch$away_score), , drop = FALSE]
  t <- t[t$home_score == t$away_score, , drop = FALSE]
  if (nrow(t) == 0L) return(character(0))
  paste(t$season, t$week, NFL_TEAMS[t$away_team], NFL_TEAMS[t$home_team], sep = "|")
}

#' nflverse game_ids of the ties named in a ties_left_out value.
ties_left_out_game_ids <- function(ties_left_out, sch) {
  keys <- if (length(ties_left_out) == 0L || is.na(ties_left_out)) character(0) else
    strsplit(ties_left_out, ";", fixed = TRUE)[[1]]
  if (length(keys) == 0L) return(character(0))
  sch_keys <- paste(sch$season, sch$week, NFL_TEAMS[sch$away_team], NFL_TEAMS[sch$home_team], sep = "|")
  ids <- as.character(sch$game_id[match(keys, sch_keys)])
  if (anyNA(ids)) stop("a tie in the accuracy history is not in the schedule: ",
                       paste(keys[is.na(ids)], collapse = ", "), call. = FALSE)
  sort(ids)
}

# This run's probabilities, if they are proven to be the ones behind a stored row.
#
# A row appended after the table was written (more games than it covers) was graded with
# data this run may still have. Score the row's own games with this run's probabilities
# under the old rule: when accuracy, Brier and log loss all equal the stored figures, the
# probabilities are the same ones. Returns them named by game_key, else NULL.
.reproduced_probs <- function(row, row_keys, regraded) {
  if (is.null(regraded) || length(row_keys) != row$n_games_graded) return(NULL)
  g <- regraded[match(row_keys, regraded$game_key), , drop = FALSE]
  if (anyNA(g$game_key) || anyNA(g$home_win_prob) || anyNA(g$home_margin)) return(NULL)
  y <- as.integer(g$home_margin > 0)  # the old rule: a tie is a home loss
  p <- pmin(pmax(g$home_win_prob, 1e-6), 1 - 1e-6)
  figures <- c(mean((g$home_win_prob > 0.5) == (y == 1L)), mean((g$home_win_prob - y)^2),
               -mean(y * log(p) + (1 - y) * log(1 - p)))
  stored <- c(row$overall_accuracy, row$overall_brier, row$overall_logloss)
  if (max(abs(figures - stored)) > 1e-9) return(NULL)
  stats::setNames(g$home_win_prob, g$game_key)
}

# Probability and basis for one tie in a row that counted `n_games` games. Stops when it is
# not on record and not proven by `reproduced`: a wrong value could put the accuracy off by
# a game without any figure looking wrong.
.history_tie_prob <- function(key, n_games, stored_prob, first_graded_here, probs, reproduced) {
  # The row that first graded the tie recorded the probability it used.
  if (first_graded_here) return(list(p = stored_prob, basis = "exact"))
  hit <- which(probs$game_key == key & probs$from_games <= n_games & probs$to_games >= n_games)
  if (length(hit) > 0L) return(list(p = probs$home_win_prob[hit[1]], basis = probs$basis[hit[1]]))
  if (!is.null(reproduced) && key %in% names(reproduced)) {
    return(list(p = reproduced[[key]], basis = "exact"))
  }
  stop(sprintf(paste0("the home win probability of the tie %s is not on record for the accuracy-history row ",
                      "with %d games, and this run does not reproduce that row; nothing was written. ",
                      "Add the probability to ACCURACY_HISTORY_TIE_PROBS (tools/accuracy_history_ties.R)."),
               key, as.integer(n_games)), call. = FALSE)
}

#' Take the share of tied games out of every history row not yet marked.
#'
#' Pure. Returns list(history, changes, cells): `changes` has one row per corrected row
#' with the old and new figures, `cells` one row per tied game whose winner and grade were
#' cleared. A marked row is never touched, so a second call changes nothing. Stops rather
#' than write a figure that does not add up or rests on a guess.
#' @param regraded this run's games (game_key, home_win_prob, home_margin), used only for
#'   rows the table does not cover; see .reproduced_probs().
leave_ties_out_of_history <- function(history, tie_keys, probs = ACCURACY_HISTORY_TIE_PROBS,
                                      regraded = NULL) {
  if (!"ties_left_out" %in% names(history)) history$ties_left_out <- rep(NA_character_, nrow(history))
  if (!"tie_correction" %in% names(history)) history$tie_correction <- rep(NA_character_, nrow(history))
  changes <- list()
  cells <- list()
  stored <- list()  # game_key -> probability recorded when the tie was first graded
  graded_keys <- character(0)  # every game recorded up to the current row

  for (i in seq_len(nrow(history))) {
    games <- history$newly_graded_games[[i]]
    is_tie <- games$game_key %in% tie_keys
    for (j in which(is_tie)) stored[[games$game_key[j]]] <- as.numeric(games$predicted_win_prob[j])
    graded_keys <- c(graded_keys, games$game_key)
    if (!is.na(history$ties_left_out[i])) next

    keys <- as.character(names(stored))
    keys <- keys[startsWith(keys, paste0(history$season[i], "|"))]
    history$ties_left_out[i] <- paste(keys, collapse = ";")
    if (length(keys) == 0L) next

    n <- history$n_games_graded[i]
    season_keys <- graded_keys[startsWith(graded_keys, paste0(history$season[i], "|"))]
    reproduced <- .reproduced_probs(history[i, ], season_keys, regraded)
    found <- lapply(keys, function(k) {
      .history_tie_prob(k, n, stored[[k]], k %in% games$game_key, probs, reproduced)
    })
    p <- vapply(found, `[[`, numeric(1), "p")
    basis <- if (all(vapply(found, `[[`, character(1), "basis") == "exact")) "exact" else "estimate"

    # The old rule scored a tie as a home loss: an away pick (p <= 0.5) counted correct.
    clamped <- pmin(pmax(p, 1e-6), 1 - 1e-6)
    hits <- history$overall_accuracy[i] * n
    kept <- n - length(keys)
    kept_hits <- round(hits) - sum(p <= 0.5)
    if (abs(hits - round(hits)) > 1e-6 || kept < 0L || kept_hits < 0 || kept_hits > kept) {
      stop(sprintf("accuracy history row %d does not add up (%s games, %s correct, %d tied); nothing was written.",
                   i, n, format(hits), length(keys)), call. = FALSE)
    }
    new <- if (kept == 0L) c(NA_real_, NA_real_, NA_real_) else c(
      kept_hits / kept,
      (history$overall_brier[i] * n - sum(p^2)) / kept,
      (history$overall_logloss[i] * n + sum(log(1 - clamped))) / kept
    )
    if (kept > 0L && (new[2] <= 0 || new[2] >= 1 || new[3] <= 0)) {
      stop(sprintf("accuracy history row %d gives an impossible Brier or log loss; nothing was written.", i),
           call. = FALSE)
    }

    changes[[length(changes) + 1L]] <- data.frame(
      row = i, run_timestamp = history$run_timestamp[i], ties = length(keys), basis = basis,
      n_old = n, n_new = kept,
      accuracy_old = history$overall_accuracy[i], accuracy_new = new[1],
      brier_old = history$overall_brier[i], brier_new = new[2],
      logloss_old = history$overall_logloss[i], logloss_new = new[3]
    )
    history$n_games_graded[i] <- as.integer(kept)
    history$overall_accuracy[i] <- new[1]
    history$overall_brier[i] <- new[2]
    history$overall_logloss[i] <- new[3]
    history$tie_correction[i] <- basis
    if (any(is_tie)) {
      cells[[length(cells) + 1L]] <- data.frame(
        row = i, game_key = games$game_key[is_tie],
        actual_winner_old = as.character(games$actual_winner[is_tie]),
        correct_old = as.logical(games$correct[is_tie]))
      games$actual_winner[is_tie] <- NA_character_
      games$correct[is_tie] <- NA
      history$newly_graded_games[[i]] <- games
    }
  }

  list(history = history,
       changes = if (length(changes) > 0L) do.call(rbind, changes) else data.frame(),
       cells = if (length(cells) > 0L) do.call(rbind, cells) else data.frame())
}

#' Why `new` may not replace `old`, or NULL when it may.
#'
#' The correction may change only: the four totals and tie_correction of rows not marked
#' yet, their mark, and the winner and grade of a tied game, which become NA. Putting those
#' cells back must give the old history exactly.
accuracy_history_rewrite_problem <- function(new, old, tie_keys) {
  if (nrow(new) != nrow(old)) return("the tie correction changed the number of rows")
  for (col in c("ties_left_out", "tie_correction")) {
    if (!col %in% names(old)) old[[col]] <- rep(NA_character_, nrow(old))
  }
  if (!setequal(names(new), names(old))) return("the tie correction changed the columns")
  back <- new[names(old)]
  open <- is.na(old$ties_left_out)
  back$ties_left_out[open] <- NA_character_
  totals <- c("n_games_graded", "overall_accuracy", "overall_brier", "overall_logloss", "tie_correction")
  corrected <- which(open & !is.na(new$tie_correction))
  for (col in totals) back[[col]][corrected] <- old[[col]][corrected]
  for (i in corrected) {
    was <- old$newly_graded_games[[i]]
    now <- back$newly_graded_games[[i]]
    if (!identical(was$game_key, now$game_key)) return(sprintf("the tie correction changed the games of row %d", i))
    cleared <- which(was$game_key %in% tie_keys & is.na(now$actual_winner) & is.na(now$correct))
    now$actual_winner[cleared] <- was$actual_winner[cleared]
    now$correct[cleared] <- was$correct[cleared]
    back$newly_graded_games[[i]] <- now
  }
  differs <- names(old)[!vapply(names(old), function(col) isTRUE(all.equal(back[[col]], old[[col]], tolerance = 0)),
                                logical(1))]
  if (length(differs) == 0L) return(NULL)
  paste("the tie correction would change more than it may, in", paste(differs, collapse = ", "))
}

#' Correct CACHE_ACCURACY_HISTORY in place, once. Returns the changes (0 rows = none).
#'
#' To undo: copy <name>_before_tie_rule.rds back over the file.
correct_accuracy_history_ties <- function(sch, path = CACHE_ACCURACY_HISTORY, log = message,
                                          regraded = NULL) {
  if (!file.exists(path)) return(data.frame())
  history <- read_accuracy_history_file(path)
  if (nrow(history) == 0L) return(data.frame())
  if ("ties_left_out" %in% names(history) && !anyNA(history$ties_left_out)) return(data.frame())

  tie_keys <- unlist(lapply(unique(history$season), function(s) tied_game_keys(sch, s)))
  res <- leave_ties_out_of_history(history, tie_keys, regraded = regraded)

  if (nrow(res$changes) > 0L) {
    keep <- sub("\\.rds$", "_before_tie_rule.rds", path)
    same <- function() identical(unname(tools::md5sum(path)), unname(tools::md5sum(keep)))
    # An earlier copy of a different file is never replaced.
    if (file.exists(keep) && !same()) {
      keep <- sub("\\.rds$", format(Sys.time(), "_%Y%m%d%H%M%S.rds"), keep)
    }
    if (!file.exists(keep)) file.copy(path, keep, overwrite = FALSE)
    if (!file.exists(keep) || !same()) {
      stop("could not keep a copy of the accuracy history before the tie correction; nothing was written.",
           call. = FALSE)
    }
    log(sprintf("Tie rule: correcting %d accuracy-history row(s); the old file is kept as %s.",
                nrow(res$changes), basename(keep)))
  }
  write_rds_atomic(res$history, path, append_only = TRUE,
                   compare_existing = function(new, old) accuracy_history_rewrite_problem(new, old, tie_keys))

  for (k in seq_len(nrow(res$changes))) {
    x <- res$changes[k, ]
    log(sprintf(paste0("Tie rule: row %d (%s, %s): games %d -> %d, accuracy %.6f -> %.6f, ",
                       "Brier %.6f -> %.6f, log loss %.6f -> %.6f"),
                x$row, format(x$run_timestamp, "%Y-%m-%d %H:%M"), x$basis, x$n_old, x$n_new,
                x$accuracy_old, x$accuracy_new, x$brier_old, x$brier_new, x$logloss_old, x$logloss_new))
  }
  for (k in seq_len(nrow(res$cells))) {
    x <- res$cells[k, ]
    log(sprintf("Tie rule: row %d, game %s: actual_winner %s -> NA, correct %s -> NA",
                x$row, x$game_key, x$actual_winner_old, x$correct_old))
  }
  res$changes
}
