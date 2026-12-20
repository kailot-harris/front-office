# ==============================================================================
# test_rolling_margin_window.R  (front-office#321)
# Fixture test of rolling_margin_model.R::rolling_margin_game_predictions(),
# the forecast ledger's "backtest" arm. Its header says each team's pre-game
# rolling margin is "the mean of its own prior `window_size` point margins".
# The code takes lagged[max(1, i - window_size):i], which is window_size + 1
# values: with ROLLING_WINDOW_SIZE = 12 it averages 13 prior games.
#
# This test records the behaviour AS CODED (13 games at window_size = 12; a
# true 12-game window is window_size = 11). It does not fix the production
# file. If someone changes the window, this test fails on purpose: update the
# study (docs/research/asof_rating_backtest_study.md) and the ledger notes.
#
# Fixture: team A, always at home against B, wins game k by k points (k = 1..16).
# For game 15 the strictly-prior games are 1..14:
#   true 12-game window = games 3..14, mean 8.5
#   13-game window       = games 2..14, mean 8.0
# B's margins are the negatives, so predicted margin = 2 * roll_A + hca; with
# hca = 0, sigma = 14: roll_A = qnorm(p) * 14 / 2.
#
# Base R only; reads no cache. Prints [PASS]/[FAIL]; exits 1 on failure.
# ==============================================================================

args_all <- commandArgs(trailingOnly = FALSE)
f <- sub("^--file=", "", args_all[grepl("^--file=", args_all)])
if (length(f) == 1 && nzchar(f) && file.exists(f)) {
  cand <- normalizePath(dirname(dirname(dirname(f))), winslash = "/", mustWork = FALSE)
  if (file.exists(file.path(cand, "config.R"))) setwd(cand)
}
cur <- getwd()
while (!file.exists(file.path(cur, "config.R")) && dirname(cur) != cur) cur <- dirname(cur)
setwd(cur)

suppressPackageStartupMessages(library(dplyr))
source("config.R")

# Function definitions only (parse + eval), never the whole file.
env <- new.env(parent = globalenv())
for (e in parse("rolling_margin_model.R", keep.source = FALSE)) {
  if (is.call(e) && identical(e[[1]], as.name("<-")) &&
      identical(as.character(e[[2]]), "rolling_margin_game_predictions")) eval(e, env)
}
rolling <- env$rolling_margin_game_predictions

n_fail <- 0L
check <- function(label, ok) {
  cat(sprintf("[%s] %s\n", if (isTRUE(ok)) "PASS" else "FAIL", label))
  if (!isTRUE(ok)) n_fail <<- n_fail + 1L
}

n <- 16L
m <- 1:n
box <- data.frame(
  game_id = rep(sprintf("G%02d", 1:n), each = 2), season = 2030L,
  game_date = rep(as.Date("2030-06-01") + 0:(n - 1), each = 2),
  team_short_display_name = rep(c("A", "B"), n),
  opponent_team_short_display_name = rep(c("B", "A"), n),
  team_home_away = rep(c("home", "away"), n),
  team_score = as.vector(rbind(100 + m, 100)), opponent_team_score = as.vector(rbind(100, 100 + m)),
  team_winner = rep(c(TRUE, FALSE), n), stringsAsFactors = FALSE)

roll_a <- function(w) {
  r <- rolling(box, window_size = w, sigma = 14, hca = 0)
  setNames(qnorm(r$.pred_Win) * 14 / 2, r$game_id)
}
r12 <- roll_a(12)
r11 <- roll_a(11)

check("config ROLLING_WINDOW_SIZE is 12 (the value the ledger uses)", ROLLING_WINDOW_SIZE == 12)
check("game 1 is dropped (no prior game)", !"G01" %in% names(r12))
check("game 2 uses only game 1 (strictly before)", isTRUE(all.equal(unname(r12["G02"]), 1)))
check("game 14 uses games 1..13, not game 14", isTRUE(all.equal(unname(r12["G14"]), mean(1:13))))
check("window_size = 12 averages 13 prior games for game 15 (games 2..14, mean 8.0)",
      isTRUE(all.equal(unname(r12["G15"]), mean(2:14))))
check("window_size = 12 is NOT the 12-game mean (8.5)",
      !isTRUE(all.equal(unname(r12["G15"]), mean(3:14))))
check("window_size = 11 gives the true 12-game mean (games 3..14, 8.5)",
      isTRUE(all.equal(unname(r11["G15"]), mean(3:14))))
check("game 16 at window_size = 12 averages games 3..15 (13 games)",
      isTRUE(all.equal(unname(r12["G16"]), mean(3:15))))

cat(sprintf("\n%d failure(s)\n", n_fail))
if (n_fail > 0) quit(status = 1)
