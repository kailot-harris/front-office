# ==============================================================================
# tests/test_garbage_time.R - the study of lopsided late plays (NFL_analytics#528).
# Made-up seasons only: look-ahead on the study's own path, play weights, planted errors.
# Run: Rscript tests/test_garbage_time.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(if (isTRUE(cond)) "[PASS] " else "[FAIL] ", label, "\n", sep = ""); if (!isTRUE(cond)) failures <<- failures + 1L }
stops <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("R/neutral_home_term.R"); source("R/garbage_time.R")
m <- nht_model_env(root_dir)

# 12 teams, seasons 2002-2006, 12 weeks, 40 plays a side in each game, ten in each quarter.
set.seed(528)
teams <- c("KC", "OAK", "DEN", "LAC", "BUF", "MIA", "NE", "NYJ", "DAL", "PHI", "NYG", "WAS")
strength <- setNames(rnorm(12, 0, 4), teams); seasons <- 2003:2006
sch <- do.call(rbind, lapply(2002:2006, function(s) do.call(rbind, lapply(1:12, function(w) {
  x <- sample(teams); h <- x[1:6]; a <- x[7:12]
  data.frame(game_id = sprintf("%d_%02d_%s_%s", s, w, a, h), season = s, week = w, game_type = if (w == 12) "WC" else "REG",
             gameday = as.Date(sprintf("%d-09-07", s)) + 7 * (w - 1), home_team = h, away_team = a,
             home_score = 60, away_score = round(60 - 2 - (strength[h] - strength[a]) - rnorm(6, 0, 10)),
             home_moneyline = NA_real_, away_moneyline = NA_real_, location = "Home", row.names = NULL)
}))))
sch$away_score[70] <- 60   # one tie
now <- function(x) m$current_team_code(x)
s0 <- setNames(strength, now(teams))
plays <- do.call(rbind, lapply(seq_len(nrow(sch)), function(i) {
  h <- now(sch$home_team[i]); a <- now(sch$away_team[i]); lead <- sch$home_score[i] - sch$away_score[i]
  side <- function(o, d, sign) { q <- rep(1:4, each = 10)
    data.frame(game_id = sch$game_id[i], season = sch$season[i], week = sch$week[i], game_date = sch$gameday[i], posteam = o, defteam = d, qtr = q,
               score_differential = sign * round(lead * 2 * q / 4), epa = (s0[[o]] - s0[[d]]) / 60 + rnorm(40, 0, 1)) }
  rbind(side(h, a, 1), side(a, h, -1))
}))
make_epa <- function(p) {
  tg <- gt_team_games(p, rep(FALSE, nrow(p)), 1)
  x <- sch[match(tg$game_id, sch$game_id), ]
  e <- data.frame(team = tg$team, season = x$season, week = x$week, game_id = tg$game_id, game_date = x$gameday, n_off_plays = tg$off_plays,
                  off_epa_per_play_roll = 0, def_epa_per_play_allowed_roll = 0)
  for (cn in m$SITUATIONAL_EPA_ROLL_COLS) e[[cn]] <- 0
  gt_table(e, tg, c("off", "def"), m$ROLLING_WINDOW_SIZE)
}
fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
starters <- data.frame(season = 2003L, week = 1:3, team = "KC", gsis_id = c("a", "a", "b"))
defs <- list(A = list(qtr_min = 4, margin_over = 16), D = list(qtr_min = 3, margin_over = 16))
both <- c("off", "def")
vars <- list(same = list(definition = "A", weight = 1, sides = both), dropped = list(definition = "A", weight = 0, sides = both),
             third = list(definition = "D", weight = 0, sides = both), half = list(definition = "A", weight = .5, sides = both), off = list(definition = "A", weight = 0, sides = "off"), def = list(definition = "A", weight = 0, sides = "def"))
run <- function(s = sch, p = plays) suppressMessages(gt_games(m, s, gt_forecasts(m, make_epa(p), gt_rating_plays(p), s, fatigue, starters, seasons, defs, vars), starters))
base <- run()
prod <- suppressMessages(nht_forecasts(m, make_epa(plays), sch, fatigue, starters, seasons))
ps <- paste0("p_", c("production", names(vars)))
ok("GTS-01 the production column is production's own forecast", identical(base$p_production, prod$p) && nrow(base) == sum(sch$season >= 2003))
ok("GTS-02 weight 1 gives production back", max(abs(base$p_same - base$p_production)) < 1e-9)
ok("GTS-03 every other variant moves the forecasts, and they differ from each other", all(vapply(ps[-(1:2)], function(x) mean(base[[x]] != base$p_production) > .5, TRUE)) &&
     !anyDuplicated(lapply(ps, function(x) round(base[[x]], 9))[-2]))

# Look-ahead: every result and every play of the last season changed.
s2 <- sch; last <- s2$season == 2006; s2$home_score[last] <- s2$away_score[last]; s2$away_score[last] <- 67
p2 <- plays; j <- p2$season == 2006; p2$epa[j] <- p2$epa[j] + rnorm(sum(j)); p2$score_differential[j] <- -30 + 60 * (runif(sum(j)) > .5)
la <- run(s2, p2); early <- base$season < 2006; wk1 <- !early & base$week == 1; later <- !early & !wk1
cols <- c(ps, sub("^p_", "ridge_", ps), sub("^p_", "half_", ps))
ok("GTS-04 no earlier forecast sees the last season", sum(early) > 150 && all(vapply(cols, function(x) identical(la[[x]][early], base[[x]][early]), TRUE)))
ok("GTS-05 nor does the last season's first week", sum(wk1) == 6 && all(vapply(cols, function(x) identical(la[[x]][wk1], base[[x]][wk1]), TRUE)))
ok("GTS-06 later weeks do move, so GTS-04 can fail", all(vapply(cols, function(x) mean(la[[x]][later] != base[[x]][later]) > .9, TRUE)))
# The forecast game's own plays: change one week's plays only.
p3 <- plays; k <- p3$season == 2006 & p3$week == 8; p3$epa[k] <- p3$epa[k] + 3; p3$score_differential[k] <- 40
w8 <- run(p = p3); upto <- base$season < 2006 | base$week <= 8
ok("GTS-07 a game's own plays do not reach its forecast, but reach the next week's", all(vapply(cols, function(x) identical(w8[[x]][upto], base[[x]][upto]), TRUE)) &&
     any(w8$p_dropped[!upto] != base$p_dropped[!upto]))

# Flags and weights by hand.
one <- data.frame(game_id = "g", season = 2003, week = 1, game_date = as.Date("2003-09-07"), posteam = c("X", "X", "X", "X", "X", "Y", "Y"), defteam = c(rep("Y", 5), "X", "X"),
                  qtr = c(3, 4, 4, 4, 5, 4, 1), score_differential = c(30, 16, 17, -17, 20, -21, 0), epa = c(1, 2, 4, 8, 16, 5, 3))
ok("GTS-08 the margin must be above the limit, either way, and overtime counts", identical(gt_late(one, 4, 16), c(FALSE, FALSE, TRUE, TRUE, TRUE, TRUE, FALSE)))
t0 <- gt_team_games(one, gt_late(one, 4, 16), 0); th <- gt_team_games(one, gt_late(one, 4, 16), .5); x <- t0$team == "X"
ok("GTS-09 left-out plays are out, on both sides", t0$off[x] == 1.5 && t0$def[!x] == 1.5 && t0$off[!x] == 3 && t0$def[x] == 3 && t0$off_late[x] == 3 && t0$off_plays[x] == 5)
ok("GTS-10 half weight is a weighted mean", isTRUE(all.equal(th$off[x], (1 + 2 + .5 * 28) / 3.5)))
ok("GTS-11 a team-game with nothing left is missing, and the trailing mean skips it", all(is.na(gt_team_games(one, rep(TRUE, 7), 0)$off)) && identical(gt_roll(c(1, NA, 3, 5, 7, 9), 4), c(1, 1, 2, 3, 5, 6)))
e <- make_epa(plays); tg <- gt_team_games(plays, gt_late(plays, 4, 16), 0); o <- gt_table(e, tg, "off", 4)
ok("GTS-12 one side can change alone, and nothing else in the table moves", !identical(o$off_epa_per_play_roll, e$off_epa_per_play_roll) && identical(o[names(o) != "off_epa_per_play_roll"], e[names(e) != "off_epa_per_play_roll"]))

# Bad inputs stop.
bad <- one; bad$qtr[2] <- NA
ok("GTS-13 a play without a quarter stops", stops(gt_rating_plays(bad)))
bad <- one; bad$score_differential[2] <- NA; opening <- one; opening$score_differential[7] <- NA
ok("GTS-17 a missing score stops after the first quarter; in it the play stays and is not late", stops(gt_rating_plays(bad)) &&
     nrow(gt_rating_plays(opening)) == 7 && identical(gt_late(opening, 4, 16)[7], FALSE))
ok("GTS-14 a missing column stops", stops(gt_rating_plays(one[names(one) != "epa"])))
ok("GTS-15 a rated team-game without plays stops", stops(gt_table(e, tg[-1, ], "off", 4)))
ok("GTS-16 an unknown definition stops", stops(gt_forecasts(m, e, plays, sch, fatigue, starters, seasons, defs, list(z = list(definition = "Z", weight = 0, sides = "off")))))
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
