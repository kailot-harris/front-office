# ==============================================================================
# tests/test_neutral_home_term_lookahead.R - the #498 comparison uses no later result.
# Runs the study's own forecast function on synthetic seasons, changes every result of the
# last season, and requires all earlier forecasts to stay the same. Offline.
# Run: Rscript tests/test_neutral_home_term_lookahead.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(if (isTRUE(cond)) "[PASS] " else "[FAIL] ", label, "\n", sep = ""); if (!isTRUE(cond)) failures <<- failures + 1L }
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("R/neutral_home_term.R")
m <- nht_model_env(root_dir)

set.seed(498)
teams <- c("KC", "LV", "DEN", "LAC", "BUF", "MIA", "NE", "NYJ", "DAL", "PHI", "NYG", "WAS")
strength <- setNames(rnorm(12, 0, 4), teams)
seasons <- 2020:2023
sch <- do.call(rbind, lapply(seasons, function(s) do.call(rbind, lapply(1:10, function(w) {
  x <- sample(teams); h <- x[1:6]; a <- x[7:12]
  data.frame(game_id = sprintf("%d_%02d_%s_%s", s, w, a, h), season = s, week = w,
             gameday = as.Date(sprintf("%d-09-07", s)) + 7 * (w - 1), home_team = h, away_team = a,
             home_score = 60, away_score = round(60 - 2 - (strength[h] - strength[a]) - rnorm(6, 0, 10)),
             home_moneyline = NA_real_, away_moneyline = NA_real_,
             location = sample(c("Home", "Neutral"), 6, TRUE, c(0.9, 0.1)), row.names = NULL)
}))))
epa <- expand.grid(team = teams, week = 1:10, season = 2019:2023, stringsAsFactors = FALSE)
epa$game_date <- as.Date(sprintf("%d-09-07", epa$season)) + 7 * (epa$week - 1)
epa$off_epa_per_play_roll <- strength[epa$team] / 120 + rnorm(nrow(epa), 0, 0.02)
epa$def_epa_per_play_allowed_roll <- -strength[epa$team] / 120 + rnorm(nrow(epa), 0, 0.02)
epa$n_off_plays <- 62
for (cn in m$SITUATIONAL_EPA_ROLL_COLS) epa[[cn]] <- 0
fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
starters <- data.frame(season = 2020L, week = 1:3, team = "KC", gsis_id = c("a", "a", "b"))
run <- function(s) suppressMessages(nht_forecasts(m, epa, s, fatigue, starters, seasons))
base <- run(sch)
changed <- sch
last <- changed$season == max(seasons)
changed$away_score[last] <- 120 - changed$away_score[last] + 30
later <- run(changed)
early <- base$season < max(seasons)
ok("LA-01 earlier forecasts are the same after every last-season result is changed",
   sum(early) > 150 && identical(base$p[early], later$p[early]))
ok("LA-02 the change does reach later forecasts, so LA-01 can fail",
   !isTRUE(all.equal(base$p[!early], later$p[!early])))
ok("LA-03 last season's ridge half is trained on earlier seasons only",
   identical(base$ridge_margin[!early], later$ridge_margin[!early]))
ok("LA-04 the first week of the last season does not see that season's results",
   identical(base$p[!early & base$week == 1], later$p[!early & later$week == 1]))
ok("LA-05 verdict words follow the rules table",
   nht_verdict(c(-.02, -.03), c(-.01, -.01), .002) == "better" &&
     nht_verdict(c(-.02, -.03), c(-.001, -.01), .002) == "better, by less than the difference that matters" &&
     nht_verdict(c(-.02, .001), c(.01, .02), .002) == "cannot be told apart (checks disagree)" &&
     nht_verdict(-.02, .01, .002) == "cannot be told apart" && nht_verdict(.01, .02, .002) == "worse")
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
