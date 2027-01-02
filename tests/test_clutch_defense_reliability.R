# tests/test_clutch_defense_reliability.R - the study functions on small made-up tables
# (kailot-harris/front-office#384). Run: Rscript tests/test_clutch_defense_reliability.R
if (!file.exists("config.R") && file.exists("../config.R")) setwd("..")
source("R/clutch_defense_reliability.R")
n_ok <- 0L
ok <- function(x, what) { if (!isTRUE(x)) stop("FAILED: ", what); n_ok <<- n_ok + 1L; cat("[PASS]", what, "\n") }

# clutch window and points
e <- data.frame(shooting_play = TRUE, athlete_id_1 = c(1, 1, 1, 1, 2, NA), period = c(4, 4, 3, 5, 4, 4), clock_minutes = c(5, 5, 1, 0, 2, 1), clock_seconds = c(0, 1, 0, 30, 0, 0),
                home_score = c(80, 80, 60, 90, 80, 80), away_score = c(75, 80, 60, 90, 74, 80), type_text = c("Free Throw - 1 of 2", "Jump Shot", "Jump Shot", "Layup", "Layup", "Layup"),
                scoring_play = TRUE, score_value = c(0, 2, 2, 2, 2, 2), game_id = 9, game_date = as.Date("2025-06-01"), season = 2025, text = "")
p <- cdr_clutch_plays(e)
ok(nrow(p) == 2, "5:00 with a 5-point margin and overtime count; 5:01, the third quarter, a 6-point margin and a play without a player do not")
ok(identical(p$pts, c(1, 2)) && identical(p$raw_pts, c(0, 2)), "a made free throw is 1 point even when the feed says 0")
ok(identical(p$fga, c(0, 1)) && identical(p$att, c(1, 1)), "free throws are shooting plays but not field-goal attempts")

# name matching
box <- data.frame(athlete_id = 1:6, name = c("Kia Nurse", "Shatori Walker-Kimbrough", "Nneka Ogwumike", "Chiney Ogwumike", "Kelsey Plum", "Mary Smith Jr."), team = c("NY", "WSH", "LA", "LA", "LV", "NY"), season = 2022)
seen <- data.frame(pid = c(11, 12, 13, 15, 16, 17), surname = c("Nurse", "Walker-Kimbrough", "Ogwumike", "Plum", "Smith", "Nobody"), team = c("NY", "WSH", "LA", "LV", "NY", "NY"), season = 2022)
m <- cdr_match_names(seen, box); g <- function(i) m$athlete_id[m$pid == i]
ok(g(11) == "1" && g(12) == "2" && g(16) == "6", "surname, hyphenated surname and suffix match")
ok(is.na(g(13)) && m$why[m$pid == 13] == "ambiguous" && is.na(g(17)), "two sisters on one team match nobody, nor does an unknown name")
two <- cdr_match_names(data.frame(pid = 1, surname = "Lee", team = c("NY", "LA"), season = 2022), data.frame(athlete_id = 1:2, name = c("A Lee", "B Lee"), team = c("NY", "LA"), season = 2022))
ok(is.na(two$athlete_id) && two$why == "two people", "a player whose seasons point to two people matches nobody")

# shots matched to possessions, per-defender totals
poss <- data.frame(game_id = "1", season = 2025, season.p = 2025, period = 1, start_seconds_remaining = c(600, 580), end_seconds_remaining = c(580, 560), defense_team_id = c(7, 8),
                   def_player_1 = c(1, 6), def_player_2 = c(2, 7), def_player_3 = c(3, 8), def_player_4 = c(4, 9), def_player_5 = c(5, NA))
shots <- data.frame(game_id = "1", period = 1, clock = c("PT09M50.00S", "PT09M25.00S", "PT01M00.00S"), person_id = 99, shot_distance = c(2, 20, 2), shot_result = c("Made", "Missed", "Made"))
ms <- cdr_match_shots(shots, poss)
ok(identical(as.numeric(ms$defense_team_id), c(7, 8, NA)), "each shot goes to the possession that holds its second; a shot outside all of them to none")
ms$spos <- "PG"; ms$npos <- c("C", NA, NA); gm <- cdr_defense_games(ms, poss)
ok(nrow(gm) == 9 && all(gm$poss == 1) && sum(gm$shot) == 9 && sum(gm$rim) == 5, "every defender on the floor is credited; an unknown defender is skipped")
ok(all(gm$n_C[gm$pid %in% 1:5] == 1) && all(gm$n_all[gm$pid %in% 6:9] == 0), "a shooter without a name match is left out of the name-matched counts")

# formulas
s <- data.frame(s_PG = c(20, 100), s_SG = c(20, 0), s_SF = c(20, 0), s_PF = c(20, 0), s_C = c(20, 0))
ok(isTRUE(all.equal(cdr_versatility(s, "s_"), c(100, 0))), "even shares give 100, one position gives 0")
ok(isTRUE(all.equal(cdr_deterrence(c(10, 30), c(100, 100), c(50, 50), c(200, 200)), c(30, 0))), "fewer rim shots with her on the floor is positive, more is cut to 0")

# halves
d <- data.frame(ps = "a", seq = "a", grp = "G", season = 1, ord = 0, game_id = as.character(1:8), u = c(1, 2, 3, 4, 5, 6, 7, 8), v = 1:8)
d <- cdr_number_games(d); st <- cdr_stat("x", "t", "u", "g", "v", function(z) z$v / z$u)
q <- cdr_pairs(d, st, c(4, 9)); ok(identical(q$ux, c(4, 9)) && identical(q$uy, c(6, 12)), "whole games until n units, odd games against even")
r <- cdr_pairs(d, st, 4, "rest"); ok(r$ux == 6 && r$uy == 30, "first n units against all later games")
z <- cdr_centre(data.frame(n = 1, season = 1, grp = c("G", "G", "F", NA), x = c(1, 3, 5, 9), y = c(2, 4, 6, 9)))
ok(nrow(z) == 3 && identical(z$x, c(-1, 1, 0)), "the group mean is subtracted; no position, left out")
set.seed(384); true <- rnorm(200); games <- do.call(rbind, lapply(1:200, function(i) data.frame(ps = i, seq = i, grp = "G", season = 1, ord = 0, game_id = sprintf("%03d", 1:40), u = 1, v = true[i] + rnorm(40, sd = 2))))
cv <- cdr_curve(cdr_centre(cdr_pairs(cdr_number_games(games), st, c(2, 20))), c(2, 20))
ok(abs(cv[1] - 1 / 3) < 0.15 && abs(cv[2] - 5 / 6) < 0.05, "planted reliability is recovered (1/3 at 2 games, 5/6 at 20)")
ok(all(is.na(cdr_curve(q, c(4, 9)))), "under 30 players a point stays empty")
ok(cdr_status(c(NA, .7)) == "ranked" && cdr_status(.69) == "early_read" && cdr_status(.499) == "hidden" && cdr_status(NA_real_) == "hidden", "bars at 0.7 and 0.5")
cat(sprintf("test_clutch_defense_reliability: %d checks passed\n", n_ok))
