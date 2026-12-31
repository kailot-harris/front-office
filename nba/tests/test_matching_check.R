# Run from the repo root: Rscript tests/test_matching_check.R
source("tools/matching_check_lib.R")
ok <- function(x, msg) { if (!isTRUE(x)) stop("FAIL: ", msg); cat("ok  ", msg, "\n") }
set.seed(637)
n <- 400; gap <- rnorm(n, 0, 6)
live <- data.frame(p = pnorm((gap + 2.4) / 11.8), gap = gap, batch = rep(1:10, length.out = n))
cmp <- function(g, hc = 2.4) mc_compare(live, data.frame(p = pnorm((g + hc) / 11.8), gap = g))
ok(cmp(gap)$pass, "identical forecasts pass")
noisy <- cmp(gap + rnorm(n, 0, 3)); ok(!noisy$pass_abs, "large noise fails the average-difference limit")
home <- cmp(gap, hc = 2.4 + 0.6); ok(home$pass_abs && !home$pass_home, "a home tilt fails the home limit")
fav <- cmp(gap * 0.85); ok(!fav$pass_fav && !fav$pass_gap, "shrunken gaps fail the favored-team and gap limits")
ok(inherits(try(mc_compare(live, data.frame(p = c(NA, live$p[-1]), gap = gap)), silent = TRUE), "try-error"), "a missing rebuilt forecast stops")

box <- data.frame(athlete_id = c(1, 1, 2), team_id = c(10, 11, 10), game_date = as.Date(c("2026-11-01", "2026-11-05", "2026-11-01")),
                  athlete_display_name = c("A", "A", "B"), athlete_position_abbreviation = "G", team_name = c("X", "Y", "X"))
prev <- data.frame(athlete_id = c(1, 3), team_id = c(10, 11), game_date = as.Date("2026-04-01"),
                   athlete_display_name = c("A", "C"), athlete_position_abbreviation = "G", team_name = c("X", "Y"))
r <- function(D, b = box) mc_games_only_roster(b, prev, as.Date(D), as.Date("2026-11-02"))
ok(r("2026-11-04")$team_id[r("2026-11-04")$player_id == 1] == 10, "player is on the team of the last game before the date")
ok(r("2026-11-06")$team_id[r("2026-11-06")$player_id == 1] == 11, "a trade shows after the first game for the new team")
ok(3 %in% r("2026-11-01")$player_id && !3 %in% r("2026-11-04")$player_id, "last season's team is used only early")
later <- box; later$team_id[2] <- 10; later$team_name[2] <- "X"
ok(identical(r("2026-11-05"), r("2026-11-05", later)), "a changed game on or after the date changes nothing")
x <- mc_rewrite_paths(c('P <- "c:/Users/someone/kayceeslices/front-office/NBA Analytics"', 'P <- "C:/Users/someone/kayceeslices/NBA Analytics/cache"'), "D:/sb")
ok(identical(x, c('P <- "D:/sb"', 'P <- "D:/sb/cache"')), "main-folder paths are rewritten")

# Repair tests (amendment 3)
prev3 <- rbind(cbind(prev, minutes = 30, season = 2026),
               data.frame(athlete_id = c(4, 5), team_id = c(12, 12), game_date = as.Date(c("2025-04-01", "2026-04-01")),
                          athlete_display_name = c("D", "E"), athlete_position_abbreviation = "G", team_name = "Z", minutes = c(2000, 1300), season = c(2025, 2026)))
r3 <- function(D, reg = Inf) mc_games_only_roster(box, prev3, as.Date(D), as.Date("2026-11-02"), last_season = 2026, regular_minutes = reg)
ok(!4 %in% r3("2026-11-01")$player_id, "a player last seen two seasons ago is not on the early roster")
ok(!5 %in% r3("2026-11-04")$player_id, "without the regulars rule, a player with no game drops out")
ok(5 %in% r3("2026-11-04", 1200)$player_id && !3 %in% r3("2026-11-04", 1200)$player_id, "only last season's regulars stay with no game yet")
ok(sum(r3("2026-11-04", 10)$player_id == 1) == 1, "a regular who has played is listed once, on the current team")

Sys.setenv(MC_TEST_DIR = ""); ok(inherits(try(mc_folder("MC_TEST_DIR"), silent = TRUE), "try-error"), "an unset folder stops")
Sys.setenv(MC_TEST_DIR = tempdir()); ok(identical(mc_folder("MC_TEST_DIR"), Sys.getenv("MC_TEST_DIR")), "a set folder is used")
