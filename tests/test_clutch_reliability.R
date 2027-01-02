# Tests for R/clutch_reliability.R on synthetic data only (front-office#383).
# Run from the repo root: Rscript tests/test_clutch_reliability.R
suppressMessages(suppressWarnings({
  library(dplyr); source("R/standard_scores.R"); source("R/clutch_defense_standard_scores.R")
  source("R/defensive_onoff.R"); source("R/clutch_reliability.R")
}))
n_ok <- 0L
ok <- function(cond, what) { if (!isTRUE(cond)) stop("FAILED: ", what, call. = FALSE); n_ok <<- n_ok + 1L; cat("  ok:", what, "\n") }

# 1. three-point rule
ok(identical(clr_is_three(c(TRUE, TRUE, FALSE, FALSE, FALSE, FALSE), c(3, 2, 0, 0, 0, NA),
   c("makes 3", "makes three point jumper", "misses three point jumper", "misses jumper", "misses jumper", "misses jumper"),
   c(20, 20, NA, 41.75 - 24, 40, 30), c(0, 0, NA, 0, 22, 5)), c(TRUE, FALSE, TRUE, TRUE, TRUE, FALSE)),
   "three-pointers: score value on makes, text or location on misses")

# 2. clutch offence counts
cl <- data.frame(game_id = "g1", team_id = c(1, 1, 1, 1, 2), game_play_number = 1:5,
  type_text = c("Layup Shot", "Jump Shot", "Free Throw - 1 of 2", "Bad Pass Turnover", "Jump Shot"),
  text = c("makes layup", "misses three point jumper", "makes free throw", "turnover", "makes jumper"),
  shooting_play = c(TRUE, TRUE, TRUE, FALSE, TRUE), scoring_play = c(TRUE, FALSE, TRUE, FALSE, TRUE),
  score_value = c(2, 0, 1, 0, 2), athlete_id_1 = c("a", "a", "a", "a", "b"), athlete_id_2 = c(NA, NA, NA, NA, "c"),
  coordinate_x = c(41, 15, 0, 0, 30), coordinate_y = c(0, 3, 0, 0, 2))
o <- clr_clutch_offence(cl)$player_games; a <- o[o$pid == "a", ]; b <- o[o$pid == "b", ]
ok(a$c_fga == 2 && a$c_fta == 1 && a$c_tov == 1 && a$c_pts == 3 && a$c_una == 1 && a$rim_m == 1 && a$thr_a == 1 && abs(a$t_poss - 3.44) < 1e-9,
   "clutch shots, free throws, turnovers, zones and team possessions")
ok(b$c_una == 0 && b$mid_m == 1, "an assisted make is not unassisted; a two away from the rim is mid-range")

# 3. figures by hand
s <- data.frame(c_pts = 10, c_fga = 8, c_fta = 5, b_pts = 20, b_fga = 16, b_fta = 10, c_una = 2, c_fgm = 4)
ok(abs(CLR_STATS$clutchTsPct$value(s) - 100 * 10 / (2 * 10.2)) < 1e-9, "true shooting by hand")
ok(abs(CLR_STATS$tsDelta$value(s)) < 1e-9, "same rate in clutch and overall gives a change of 0")
ok(abs(CLR_STATS$usciScore$value(s) - 50 * 10 / 10.2) < 1e-9, "USCI by hand")
ok(abs(clr_entropy(matrix(1, 1, 5)) - 100) < 1e-9 && clr_entropy(matrix(c(4, 0, 0, 0, 0), 1)) == 0, "versatility is 100 when even, 0 when all on one position")

# 4. matchups
d <- c(a = "PG", b = "C")
m <- clr_matchups(data.frame(game_id = "g", type_text = c("Shot", "Shooting Foul", "Free Throw", "Lost Ball"),
  text = c("b blocks a's shot", "foul on b", "a makes free throw", "a turnover (z steals)"),
  athlete_id_1 = c("a", "b", "a", "a"), athlete_id_2 = c("b", NA, NA, "z")), d)
ok(m$player_games$m_pg[m$player_games$pid == "b"] == 2 && m$player_games$m_all[m$player_games$pid == "z"] == 1, "blocks, fouls and steals counted against the opponent's position")

# 5. halves: only odd games in x, only even in y
mk <- function(np, ng, sd_true, seed = 1) { set.seed(seed); tr <- rnorm(np, 0.5, sd_true)
  e <- expand.grid(k = seq_len(ng), i = seq_len(np)); e$c_fga <- 5
  e$c_fta <- 0; e$c_pts <- 2 * rbinom(nrow(e), 5, pmin(.99, pmax(.01, tr[e$i])))
  data.frame(e, ps = sprintf("2018 %03d", e$i), pos = "G", season = 2018, max_stl = 2) }
z <- mk(40, 20, 0.1); z$c_pts <- ifelse(z$k %% 2 == 1, 10, 0)
p <- clr_pairs(z, CLR_STATS$clutchTsPct, c(5, 50, 55))
ok(all(p$x == 100) && all(p$y == 0), "odd games feed one half, even games the other")
ok(identical(sort(unique(p$n)), c(5, 50)) && all(p$ux[p$n == 50] == 50), "a player short of n units in a half is left out at n")
z2 <- mk(40, 21, 0.1); z2$c_pts[z2$k > 10] <- -99
ok(identical(clr_pairs(z2, CLR_STATS$clutchTsPct, 25)$x, clr_pairs(z2[z2$k <= 10, ], CLR_STATS$clutchTsPct, 25)$x), "games after n units are not used")
r <- clr_pairs(z, CLR_STATS$clutchTsPct, 25, "rest")
ok(all(abs(r$x - 60) < 1e-9) && all(r$uy == 75) && all(abs(r$y - 100 * 7 / 15) < 1e-9), "rest of season uses only the remaining games")

# 6. recovery: a real trait is found, pure chance is not
g <- seq(5, 100, 5)
hi <- clr_curve(clr_pairs(mk(400, 50, 0.15), CLR_STATS$clutchTsPct, g), g); lo <- clr_curve(clr_pairs(mk(400, 50, 0), CLR_STATS$clutchTsPct, g), g)
exp_r <- 0.15^2 / (0.15^2 + (0.25 - 0.15^2) / 100)
ok(abs(hi[20] - exp_r) < 0.06, sprintf("split-half r at 100 attempts %.2f against %.2f from theory", hi[20], exp_r))
ok(clr_status(hi) == "ranked" && clr_status(lo) == "hidden" && max(abs(lo)) < 0.2, "a planted trait ranks; chance stays hidden")
ok(clr_status(c(NA, 0.5)) == "early_read" && clr_status(c(0.4999)) == "hidden" && clr_status(0.7) == "ranked", "bars are inclusive")
# a difference between positions alone disappears once centred
q <- data.frame(n = 5, season = 2018, pos = rep(c("G", "C"), each = 100), x = rep(c(0, 5), each = 100) + rnorm(200), y = rep(c(0, 5), each = 100) + rnorm(200))
ok(clr_curve(q, 5) > 0.7 && abs(clr_curve(q, 5, centre = TRUE)) < 0.3, "within-position curve removes position means")
# bootstrap core agrees with cor() at unit weights
W <- matrix(1, 40, 2); x <- rnorm(40); y <- rnorm(40)
ok(all(abs(boot_cor(W, 1:40, x, y) - cor(x, y)) < 1e-9), "weighted correlation equals cor() at weight 1")
cat(sprintf("All %d clutch reliability checks passed.\n", n_ok))
