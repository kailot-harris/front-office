# ==============================================================================
# tests/test_postseason_ratings.R - the study of playoff games in the ratings (NFL_analytics#517).
# Made-up seasons only: production match at weight 1, look-ahead, planted errors, verdict words.
# Run: Rscript tests/test_postseason_ratings.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(if (isTRUE(cond)) "[PASS] " else "[FAIL] ", label, "\n", sep = ""); if (!isTRUE(cond)) failures <<- failures + 1L }
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("R/neutral_home_term.R"); source("R/postseason_ratings.R")
m <- nht_model_env(root_dir)
rules <- jsonlite::fromJSON("docs/research/postseason_ratings_rules.json")

# 12 teams, seasons 2019-2023, 10 regular weeks and 3 playoff weeks (4, 2 and 1 games).
set.seed(517)
teams <- c("KC", "LV", "DEN", "LAC", "BUF", "MIA", "NE", "NYJ", "DAL", "PHI", "NYG", "WAS")
strength <- setNames(rnorm(12, 0, 4), teams)
seasons <- 2020:2023
sch <- do.call(rbind, lapply(2019:2023, function(s) do.call(rbind, lapply(1:13, function(w) {
  k <- c(rep(6, 10), 4, 2, 1)[w]; x <- if (w <= 10) sample(teams) else sample(teams[order(-strength)][1:(2 * k)])
  h <- x[1:k]; a <- x[k + 1:k]
  data.frame(game_id = sprintf("%d_%02d_%s_%s", s, w, a, h), season = s, week = w, game_type = c(rep("REG", 10), "WC", "CON", "SB")[w],
             gameday = as.Date(sprintf("%d-09-07", s)) + 7 * (w - 1), home_team = h, away_team = a,
             home_score = 60, away_score = round(60 - 2 - (strength[h] - strength[a]) - rnorm(k, 0, 10)),
             home_moneyline = NA_real_, away_moneyline = NA_real_, location = "Home", row.names = NULL)
}))))
sch$away_score[5] <- 60   # one tie
make_epa <- function(raw) {
  raw <- arrange(raw, team, game_date, week)
  for (x in c("off_epa_per_play", "def_epa_per_play_allowed"))
    raw[[paste0(x, "_roll")]] <- unsplit(lapply(split(raw[[x]], raw$team), function(v)
      vapply(seq_along(v), function(i) mean(v[max(1, i - 3):i]), 0)), raw$team)
  raw
}
raw <- rbind(data.frame(sch[c("season", "week", "game_id")], game_date = sch$gameday, team = sch$home_team),
             data.frame(sch[c("season", "week", "game_id")], game_date = sch$gameday, team = sch$away_team))
raw$off_epa_per_play <- strength[raw$team] / 120 + rnorm(nrow(raw), 0, 0.1)
raw$def_epa_per_play_allowed <- -strength[raw$team] / 120 + rnorm(nrow(raw), 0, 0.1)
raw$n_off_plays <- 60 + seq_len(nrow(raw)) %% 5
for (cn in m$SITUATIONAL_EPA_ROLL_COLS) raw[[cn]] <- 0
epa <- make_epa(raw)
fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
starters <- data.frame(season = 2020L, week = 1:3, team = "KC", gsis_id = c("a", "a", "b"))
run <- function(s = sch, e = epa, v = PSR_VARIANTS, ...) suppressMessages(psr_forecasts(m, e, s, starters, seasons, v, ...))
base <- run()
prod <- suppressMessages(nht_forecasts(m, epa, sch, fatigue, starters, seasons))

ok("PSR-01 weight 1 gives production's own forecasts, game by game", psr_max_gap(base$A, prod, "p") == 0)
near <- run(v = list(X = c(elo = 0.99, epa = 0.99, ridge = 0.99)))$X
ok("PSR-02 a weight of 0.99 does not, so PSR-01 can fail", psr_max_gap(near, prod, "p") > 1e-6)
ok("PSR-03 every variant covers the same games", all(vapply(base, function(x) identical(x$game_id, base$A$game_id), TRUE)))

# Weight 0 against production's own code run on a league that never had playoff games.
reg_ids <- sch$game_id[sch$game_type == "REG"]
prod_reg <- suppressMessages(nht_forecasts(m, { e <- make_epa(raw[raw$game_id %in% reg_ids, ]); e$n_off_plays <- mean(raw$n_off_plays); e },
                                           sch[sch$game_type == "REG", ], fatigue, starters, seasons))
b_reg <- base$B[base$B$game_type == "REG", ]
ok("PSR-04 weight 0 equals production run on regular-season games only", psr_max_gap(b_reg, prod_reg, "p") < 1e-12)
ok("PSR-05 and A does not equal it", psr_max_gap(base$A[base$A$game_type == "REG", ], prod_reg, "p") > 1e-4)

# Playoff results changed: scores and efficiency.
po <- sch$game_type != "REG" & sch$season < 2023
s2 <- sch; s2$away_score[po] <- 120 - s2$away_score[po] + 3
r2 <- raw; i <- r2$game_id %in% sch$game_id[po]; r2$off_epa_per_play[i] <- r2$off_epa_per_play[i] + 0.5
r2$def_epa_per_play_allowed[i] <- r2$def_epa_per_play_allowed[i] - 0.3
ch <- run(s2, make_epa(r2))
ok("PSR-06 B does not move when playoff results change", identical(ch$B$p, base$B$p))
ok("PSR-07 every other variant does", all(vapply(ch[names(ch) != "B"], function(x) psr_max_gap(x, base$A, "p") > 0, TRUE)) &&
     all(vapply(setdiff(names(ch), "B"), function(v) psr_max_gap(ch[[v]], base[[v]], "p") > 1e-4, TRUE)))
ok("PSR-08 C1's Elo half, C2's rating inputs do not see playoff results",
   identical(ch$C1$elo_margin, base$C1$elo_margin) && identical(ch$C2$home_raw, base$C2$home_raw) &&
     identical(ch$C2$home_prior, base$C2$home_prior) && !identical(ch$C2$elo_margin, base$C2$elo_margin))
tr <- base$C3; tr$home_margin[tr$game_type != "REG"] <- 99
ok("PSR-09 weight 0 drops playoff rows from ridge training", identical(psr_ridge(m, tr, 0)$margin, psr_ridge(m, base$C3, 0)$margin) &&
     !identical(psr_ridge(m, tr, 1)$margin, psr_ridge(m, base$C3, 1)$margin))

# Look-ahead: change everything in the last season.
s3 <- sch; last <- s3$season == 2023; s3$away_score[last] <- 120 - s3$away_score[last] + 30
r3 <- raw; j <- r3$season == 2023; r3$off_epa_per_play[j] <- r3$off_epa_per_play[j] + 1
la <- run(s3, make_epa(r3)); early <- base$A$season < 2023; first <- !early & base$A$week == 1
ok("PSR-10 no variant's earlier forecast sees the last season", sum(early) > 150 && all(vapply(names(base), function(v) identical(la[[v]]$p[early], base[[v]]$p[early]), TRUE)))
ok("PSR-11 nor does the last season's first week", all(vapply(names(base), function(v) identical(la[[v]]$p[first], base[[v]]$p[first]), TRUE)))
ok("PSR-12 later weeks do move, so PSR-10 can fail", all(vapply(names(base), function(v) !identical(la[[v]]$p[!early], base[[v]]$p[!early]), TRUE)))
ok("PSR-13 the last season's ridge fit uses earlier seasons only", identical(attr(la$B, "fits"), attr(base$B, "fits")))

ok("PSR-14 trailing mean skips games that do not count", identical(psr_trailing_mean(c(1, 2, 30, 4, 5, 6), c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE), 4), c(1, 1.5, 1.5, 7 / 3, 3, 4.25)))
gp <- base$B[base$B$game_type == "SB", ]; gpA <- base$A[base$A$game_type == "SB", ]
ok("PSR-15 games played counts regular-season games only in B", all(gp$home_gp == 10 & gp$away_gp == 10) && all(gpA$home_gp >= 10) && any(gpA$home_gp > 10) &&
     isTRUE(all.equal(base$D1$home_gp, base$B$home_gp + (base$A$home_gp - base$B$home_gp) / 3)))
ok("PSR-16 an unknown game type stops", inherits(try(psr_game_type("x", sch), silent = TRUE), "try-error"))
ok("PSR-17 different games stop the comparison", inherits(try(psr_max_gap(base$A[-1, ], base$A, "p"), silent = TRUE), "try-error"))
bad <- epa; bad$game_id[1] <- "2019_99_X_Y"
ok("PSR-18 a rating row outside the schedule stops the run", inherits(try(run(e = bad), silent = TRUE), "try-error"))

v <- psr_verdict
ok("PSR-19 verdict words", v(c(-.02, -.03), c(-.01, -.01), .002) == "better" && v(c(-.02, -.03), c(-.001, -.01), .002) == "better, by less than the difference that matters" &&
     v(.01, .02, .002) == "worse" && v(c(.001, .01), .02, .002) == "worse, by less than the difference that matters" && v(-.02, .01, .002) == "cannot be told apart" &&
     v(c(-.02, .001), c(.01, .02), .002) == "cannot be told apart (checks disagree)" && v(-.02, -.000004, .002) == "cannot be told apart")
k <- psr_decision
ok("PSR-20 decision table", k("better", "cannot be told apart") == "adopt" && k("better", c("better", "worse, by less than the difference that matters")) == "keep" &&
     k("worse", "better") == "keep" && k("better, by less than the difference that matters", "better") == "keep" && k("cannot be told apart (checks disagree)", "better") == "cannot tell")
x <- rnorm(400); b <- rep(1:40, each = 10); i95 <- psr_interval(x, b, 2000, 1, .95); i99 <- psr_interval(x, b, 2000, 1, .99); nh <- nht_interval(x, b, 2000, 2)
ok("PSR-21 ranges: 99% wider than 95%, and the earlier study's function agrees", i99$lo < i95$lo && i99$hi > i95$hi && i95$n_blocks == 40 &&
     abs(i95$lo - nh$lo) < .02 && abs(i95$hi - nh$hi) < .02 && i95$estimate == mean(x))
ok("PSR-22 carry-over year", identical(psr_carry_year(c(2010, 2010, 2010), c(4, 5, 4), c("REG", "REG", "WC")), c(2009, 2010, 2010)))
pp <- runif(5000, .1, .9); yy <- rbinom(5000, 1, pp); cc <- psr_calibration(pp, yy)
ok("PSR-23 calibration of true chances is near slope 1, intercept 0", abs(cc$slope - 1) < .15 && abs(cc$intercept) < .12 && sum(cc$groups$games) == 5000)
src <- paste(readLines("tools/ridge_massey_model.R"), collapse = "\n")
ok("PSR-24 constants: fold seed and row minimum are production's, weights are the rules'",
   grepl(sprintf("set.seed(%d", PSR_RIDGE_SEED), src, fixed = TRUE) && grepl(sprintf("< %d", PSR_RIDGE_MIN_ROWS), gsub("L\\b", "", src)) && PSR_CARRY_WEEKS == 4 && PSR_DIGITS == 5 &&
     setequal(names(PSR_VARIANTS), names(rules$variants)) && setequal(unlist(PSR_VARIANTS), c(0, 1 / 3, 2 / 3, 1)))
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
