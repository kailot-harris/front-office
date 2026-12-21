# ==============================================================================
# tests/test_season_accuracy_ties.R  (NFL_analytics#460)
#
# A tied game is left out of the season-wide accuracy:
#   1. the grader's figures, in tools/backtest_common.R;
#   2. the one-time correction of rows stored while a tie counted as a home loss,
#      in tools/accuracy_history_ties.R;
#   3. accuracy_tracker.R, end to end with a stub grader: it corrects the stored
#      rows, then appends the new one, and does nothing on a second run.
#
# Offline, temp files only.  Run: Rscript tests/test_season_accuracy_ties.R
# ==============================================================================

suppressWarnings(suppressPackageStartupMessages(library(dplyr)))
source("config.R")
source("tools/backtest_common.R")
source("tools/accuracy_history_ties.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  cat(sprintf("[%s] %s%s\n", if (isTRUE(cond)) "PASS" else "FAIL", label,
              if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!isTRUE(cond)) failures <<- failures + 1L
}
near <- function(a, b) isTRUE(all.equal(a, b, tolerance = 1e-12))
err_of <- function(expr) tryCatch({ force(expr); NA_character_ }, error = conditionMessage)

# ------------------------------------------------------------------------------
cat("== the grader ==\n")
games <- data.frame(
  week = c(1L, 1L, 2L, 3L),
  away_full = c("A1", "A2", "A3", "A4"), home_full = c("H1", "H2", "H3", "H4"),
  home_win_prob_prod = c(0.7, 0.6, 0.45, 0.8), projected_margin = c(5, 3, -1, 9),
  home_margin = c(10, -3, 0, 0), ridge_fallback = FALSE, stringsAsFactors = FALSE
)
g <- summarise_graded_games(games)
ok("two decided games are graded, two ties are not", identical(g$n_graded, 2L))
ok("accuracy, Brier and log loss use the decided games only",
   near(g$overall_accuracy, 0.5) && near(g$overall_brier, mean(c(0.3^2, 0.6^2))) &&
     near(g$overall_logloss, -mean(log(c(0.7, 0.4)))))
ok("a tie stays in per_game with no winner and no grade, whichever side was picked",
   nrow(g$per_game) == 4L && all(is.na(g$per_game$correct[g$per_game$home_margin == 0])) &&
     all(is.na(g$per_game$actual_winner[g$per_game$home_margin == 0])))
ok("decided games keep their winner",
   identical(g$per_game$actual_winner[match(c("H1", "H2"), g$per_game$home_full)], c("H1", "A2")))
ok("the by-week table counts decided games only", identical(g$by_week$week, 1L) && identical(g$by_week$n, 2L))
only_ties <- summarise_graded_games(games[3:4, ])
ok("a season of nothing but ties has no figures",
   only_ties$n_graded == 0L && is.na(only_ties$overall_accuracy) && is.na(only_ties$overall_logloss))

# ------------------------------------------------------------------------------
cat("\n== correcting stored rows ==\n")
nm <- function(x) unname(NFL_TEAMS[x])
key <- function(w, a, h) paste(2026, w, nm(a), nm(h), sep = "|")
sch <- data.frame(
  game_id = c("2026_01_BUF_KC", "2026_01_MIA_NYJ", "2026_02_DAL_PHI", "2026_03_SF_SEA", "2026_04_DET_GB", "2025_01_BUF_KC"),
  season = c(rep(2026L, 5), 2025L), week = c(1L, 1L, 2L, 3L, 4L, 1L),
  away_team = c("BUF", "MIA", "DAL", "SF", "DET", "BUF"), home_team = c("KC", "NYJ", "PHI", "SEA", "GB", "KC"),
  home_score = c(20L, 10L, 17L, 24L, NA, 7L), away_score = c(10L, 13L, 17L, 24L, NA, 7L),
  stringsAsFactors = FALSE
)
sch$gameday <- as.Date("2026-09-13") + sch$week * 7L
ok("ties are found from the final scores, for one season",
   identical(sort(tied_game_keys(sch, 2026L)), sort(c(key(2, "DAL", "PHI"), key(3, "SF", "SEA")))))
ok("keys map back to game ids, none gives none",
   identical(ties_left_out_game_ids(paste(key(3, "SF", "SEA"), key(2, "DAL", "PHI"), sep = ";"), sch),
             c("2026_02_DAL_PHI", "2026_03_SF_SEA")) &&
     length(ties_left_out_game_ids("", sch)) == 0L && length(ties_left_out_game_ids(NULL, sch)) == 0L)

# Rows as the old code wrote them: a tie is a home loss credited to the away team.
p <- c(0.7, 0.4, 0.45, 0.8)              # home probabilities, in schedule order
home_win_old <- c(1, 0, 0, 0)
keys4 <- c(key(1, "BUF", "KC"), key(1, "MIA", "NYJ"), key(2, "DAL", "PHI"), key(3, "SF", "SEA"))
old_games <- function(idx) data.frame(
  game_key = keys4[idx], matchup = "x", predicted_winner = "x",
  actual_winner = ifelse(home_win_old[idx] == 1, "home", "away"),
  correct = (p[idx] > 0.5) == (home_win_old[idx] == 1), predicted_win_prob = p[idx], stringsAsFactors = FALSE)
old_row <- function(new, upto) {
  i <- seq_len(upto); y <- home_win_old[i]; q <- p[i]
  r <- data.frame(run_timestamp = as.POSIXct("2026-09-20 08:00:00", tz = "UTC") + upto * 86400, season = 2026L,
                  overall_accuracy = mean((q > 0.5) == (y == 1)), overall_brier = mean((q - y)^2),
                  overall_logloss = -mean(y * log(q) + (1 - y) * log(1 - q)), n_games_graded = upto)
  r$newly_graded_games <- list(old_games(new)); r
}
old <- bind_rows(old_row(1:2, 2L), old_row(3L, 3L), old_row(4L, 4L))
ties <- tied_game_keys(sch, 2026L)
# This run's own grading of the same games, as accuracy_tracker.R passes it.
rg <- data.frame(game_key = keys4, home_win_prob = p, home_margin = c(10, -3, 0, 0), stringsAsFactors = FALSE)
res <- leave_ties_out_of_history(old, ties, regraded = rg)
h <- res$history
ok("no row is added or removed, and the count never falls",
   nrow(h) == 3L && identical(as.integer(h$n_games_graded), c(2L, 2L, 2L)))
ok("a tie that counted correct and one that counted wrong both come out",
   all(vapply(h$overall_accuracy, near, logical(1), 1)) &&
     all(vapply(h$overall_brier, near, logical(1), mean(c(0.3^2, 0.4^2)))) &&
     all(vapply(h$overall_logloss, near, logical(1), -mean(log(c(0.7, 0.6))))))
ok("each row names the ties so far",
   identical(h$ties_left_out, c("", keys4[3], paste(keys4[3:4], collapse = ";"))))
ok("a row without ties keeps its figures and is not marked corrected",
   is.na(h$tie_correction[1]) && identical(h$overall_brier[1], old$overall_brier[1]))
ok("a probability proven by reproducing the stored row is exact", identical(h$tie_correction[2:3], c("exact", "exact")))
ok("a probability that is not on record stops the correction",
   grepl("not on record", err_of(leave_ties_out_of_history(old, ties))))
rg2 <- rg; rg2$home_win_prob[3] <- 0.51
ok("this run's probability is refused when it does not reproduce the stored row",
   grepl("not on record", err_of(leave_ties_out_of_history(old, ties, regraded = rg2))))
ok("each cleared winner and grade is listed", identical(res$cells$game_key, keys4[3:4]) &&
     identical(res$cells$actual_winner_old, c("away", "away")) && identical(res$cells$correct_old, c(TRUE, FALSE)))

rewrite <- function(edit) accuracy_history_rewrite_problem(edit(h), old, ties)
ok("the correction passes its own check", is.null(rewrite(identity)))
edits <- list(
  "a predicted probability" = function(x) { x$newly_graded_games[[2]]$predicted_win_prob <- 0.5; x },
  "a predicted winner" = function(x) { x$newly_graded_games[[2]]$predicted_winner <- "y"; x },
  "the grade of a decided game" = function(x) { x$newly_graded_games[[1]]$correct[1] <- NA; x },
  "the totals of a row without a tie" = function(x) { x$overall_brier[1] <- 0.2; x },
  "a run time" = function(x) { x$run_timestamp[2] <- x$run_timestamp[2] + 1; x },
  "a lost row" = function(x) x[1:2, ])
for (what in names(edits)) ok(paste("the check refuses a change to", what), is.character(rewrite(edits[[what]])))
marked <- h; marked$overall_brier[2] <- 0.2
ok("the check refuses a change to a row already marked", is.character(accuracy_history_rewrite_problem(marked, h, ties)))
ok("the tie loses its winner and grade but keeps its key and probability",
   is.na(h$newly_graded_games[[2]]$actual_winner) && is.na(h$newly_graded_games[[2]]$correct) &&
     identical(h$newly_graded_games[[2]]$game_key, keys4[3]) && h$newly_graded_games[[2]]$predicted_win_prob == 0.45)
ok("the changes list has every old and new value", nrow(res$changes) == 2L &&
     identical(res$changes$n_old, c(3L, 4L)) && near(res$changes$accuracy_old, old$overall_accuracy[2:3]))
again <- leave_ties_out_of_history(h, ties, regraded = rg)
ok("a second pass changes nothing", nrow(again$changes) == 0L && identical(again$history, h))
bad <- old; bad$overall_accuracy[2] <- 0.5
ok("a row that does not add up stops the correction", grepl("does not add up", err_of(leave_ties_out_of_history(bad, ties))))
no_tie <- leave_ties_out_of_history(old, character(0))
ok("a season with no tie keeps every figure",
   nrow(no_tie$changes) == 0L && identical(no_tie$history$overall_brier, old$overall_brier))

probs <- data.frame(game_key = keys4[3], from_games = 4L, to_games = 4L, home_win_prob = 0.55, basis = "exact",
                    stringsAsFactors = FALSE)
moved <- old; moved$overall_accuracy[3] <- 1 / 4 + 1 / 4  # the regraded tie (0.55) is a home pick: wrong
moved$overall_brier[3] <- mean(c(0.3^2, 0.4^2, 0.55^2, 0.8^2))
moved$overall_logloss[3] <- -mean(log(c(0.7, 0.6, 0.45, 0.2)))
mv <- leave_ties_out_of_history(moved, ties, probs)$history
ok("a later row uses the probability on record for that row, not the first one",
   near(mv$overall_accuracy[3], 1) && near(mv$overall_brier[3], mean(c(0.3^2, 0.4^2))) &&
     near(mv$overall_logloss[3], -mean(log(c(0.7, 0.6)))))
tb <- ACCURACY_HISTORY_TIE_PROBS
ok("the table's ranges for one game do not overlap",
   all(vapply(split(tb, tb$game_key), function(x) all(head(x$to_games, -1) < tail(x$from_games, -1)), logical(1))))

# ------------------------------------------------------------------------------
cat("\n== the file, and accuracy_tracker.R ==\n")
d <- tempfile("season_ties_"); dir.create(d)
path <- file.path(d, "accuracy_history.rds"); keep <- file.path(d, "accuracy_history_before_tie_rule.rds")
saveRDS(old, path); orig_md5 <- unname(tools::md5sum(path))
said <- character(0)
ch <- correct_accuracy_history_ties(sch, path, log = function(m) said <<- c(said, m), regraded = rg)
ok("the untouched file is kept next to it", identical(unname(tools::md5sum(keep)), orig_md5))
ok("the file holds the corrected rows", identical(as.integer(readRDS(path)$n_games_graded), c(2L, 2L, 2L)) && nrow(ch) == 2L)
ok("every corrected row is logged with old and new values",
   sum(grepl("games [34] -> 2, accuracy .* Brier .* log loss", said)) == 2L)
ok("every cleared winner and grade is logged with its game, row and old value",
   any(grepl(paste0("row 2, game ", keys4[3], ": actual_winner away -> NA, correct TRUE -> NA"), said, fixed = TRUE)) &&
     any(grepl(paste0("row 3, game ", keys4[4], ": actual_winner away -> NA, correct FALSE -> NA"), said, fixed = TRUE)))
md5 <- unname(tools::md5sum(path)); said <- character(0)
ch2 <- correct_accuracy_history_ties(sch, path, log = function(m) said <<- c(said, m))
ok("a second run writes nothing", nrow(ch2) == 0L && length(said) == 0L && identical(unname(tools::md5sum(path)), md5))
saveRDS(old[1:2, ], path)
invisible(correct_accuracy_history_ties(sch, path, log = function(m) NULL))
ok("a kept copy is never replaced by a different file",
   identical(unname(tools::md5sum(keep)), orig_md5) && length(list.files(d, "before_tie_rule_.*rds$")) == 1L)
unlink(list.files(d, full.names = TRUE)); saveRDS(bad, path); bad_md5 <- unname(tools::md5sum(path))
invisible(err_of(correct_accuracy_history_ties(sch, path, log = function(m) NULL)))
ok("when a row does not add up the file is left alone", identical(unname(tools::md5sum(path)), bad_md5))

saveRDS(old, path); old_md5 <- unname(tools::md5sum(path)); real <- leave_ties_out_of_history
leave_ties_out_of_history <- function(...) {
  out <- real(...); out$history$newly_graded_games[[2]]$predicted_win_prob <- 0.5; out
}
e <- err_of(correct_accuracy_history_ties(sch, path, log = function(m) NULL, regraded = rg))
leave_ties_out_of_history <- real
ok("a rewrite that touches a forecast is refused and the file is left alone",
   grepl("more than it may", e) && identical(unname(tools::md5sum(path)), old_md5))

# The tracker's functions only: its top-level source() calls load the whole engine.
tr <- new.env(parent = globalenv())
for (e in parse("accuracy_tracker.R", encoding = "UTF-8")) {
  if (is.call(e) && identical(e[[1]], as.name("<-"))) eval(e, tr)
}
tr$log_info <- tr$log_warn <- tr$log_error <- function(...) invisible(NULL)
tr$CURRENT_SEASON <- 2026L
for (f in c("CACHE_EPA_METRICS", "CACHE_SCHEDULES", "CACHE_FATIGUE_METRICS")) assign(f, file.path(d, paste0(f, ".rds")), tr)
saveRDS(data.frame(game_date = "2026-09-13"), tr$CACHE_EPA_METRICS); saveRDS(data.frame(), tr$CACHE_FATIGUE_METRICS)
saveRDS(sch, tr$CACHE_SCHEDULES)
assign("CACHE_ACCURACY_HISTORY", path, globalenv())
Sys.setenv(NFL_DISCORD_WEBHOOK = "")
stub <- function(idx) function(...) summarise_graded_games(data.frame(
  week = sch$week[idx], away_full = nm(sch$away_team[idx]), home_full = nm(sch$home_team[idx]),
  home_win_prob_prod = p[idx], projected_margin = 1, home_margin = sch$home_score[idx] - sch$away_score[idx],
  ridge_fallback = FALSE, stringsAsFactors = FALSE))
tr$grade_walkforward_games <- stub(1:4)
saveRDS(old[1:2, ], path)                 # the second tie is new in this run
out <- capture.output(r <- tr$run_accuracy_tracker())
h <- readRDS(path)
ok("the run corrects the old rows and appends one", isTRUE(r) && nrow(h) == 3L &&
     identical(as.integer(h$n_games_graded), c(2L, 2L, 2L)) && near(h$overall_accuracy[3], 1))
ok("the new row names both ties and is not marked as corrected",
   setequal(strsplit(h$ties_left_out[3], ";")[[1]], ties) && is.na(h$tie_correction[3]))
ok("the update says the game was tied and not counted", any(grepl("ACTUAL: Tie | Not counted", out, fixed = TRUE)))
ok("the season line counts graded games", any(grepl("over 2 game(s)", out, fixed = TRUE)))
# Rows appended after the table was written: the tracker proves them with its own grading.
saveRDS(old, path)
capture.output(tr$run_accuracy_tracker())
ok("the tracker corrects a row beyond the table when its own grading reproduces it",
   identical(readRDS(path)$tie_correction, c(NA, "exact", "exact")))
saveRDS(h, path)
capture.output(r2 <- tr$run_accuracy_tracker())
ok("the same games again append nothing: a tie counts as seen", isFALSE(r2) && nrow(readRDS(path)) == 3L)
unlink(path); tr$grade_walkforward_games <- stub(3:4)
capture.output(r3 <- tr$run_accuracy_tracker())
ok("nothing is recorded while every game so far was tied", isFALSE(r3) && nrow(load_accuracy_history()) == 0L)

unlink(d, recursive = TRUE)
cat(sprintf("\n=== Summary: %d failure(s) ===\n", failures))
if (failures > 0L) quit(status = 1L)
