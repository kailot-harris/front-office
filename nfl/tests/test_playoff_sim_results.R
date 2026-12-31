# ==============================================================================
# tests/test_playoff_sim_results.R
# playoff_simulator.R uses finished playoff games: a team that is out has no chance
# left, the champion is certain, and games without a result are still simulated.
# ==============================================================================

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  pass <- isTRUE(cond)
  cat(sprintf("[%s] %s%s\n", if (pass) "PASS" else "FAIL", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!pass) failures <<- failures + 1L
}

Sys.setenv(NFL_DISCORD_WEBHOOK = "")
source("playoff_simulator.R")

# Collect what the owner would be alerted to instead of writing it to the log.
alerts <- character(0)
log_info  <- function(...) invisible(NULL)
log_warn  <- function(msg, ...) alerts <<- c(alerts, paste("WARN", msg))
log_error <- function(msg, ...) alerts <<- c(alerts, paste("ERROR", msg))

tmp_dir <- tempfile("nfl_sim_results_")
dir.create(tmp_dir)
CACHE_TEAM_RATINGS <- file.path(tmp_dir, "ratings.rds")
CACHE_SCHEDULES <- file.path(tmp_dir, "schedules.rds")
CACHE_PLAYOFF_SIMULATION <- file.path(tmp_dir, "sim.rds")
N_SIMULATIONS <- 400L

teams <- names(NFL_DIVISIONS)
saveRDS(data.frame(team = teams, power_rating = seq(-6, 6, length.out = length(teams))), CACHE_TEAM_RATINGS)

game <- function(game_type, away, home, away_score = NA_real_, home_score = NA_real_, season = CURRENT_SEASON) {
  data.frame(season = season, game_type = game_type, home_team = home, away_team = away,
             home_score = home_score, away_score = away_score)
}
# Every team plays every other once; the team listed first in NFL_DIVISIONS wins, so records are distinct.
pairs <- utils::combn(teams, 2)
reg <- game("REG", pairs[2, ], pairs[1, ], 10, 20)

run <- function(...) {
  alerts <<- character(0)
  saveRDS(rbind(reg, ...), CACHE_SCHEDULES)
  if (file.exists(CACHE_PLAYOFF_SIMULATION)) unlink(CACHE_PLAYOFF_SIMULATION)
  if (!isTRUE(run_playoff_simulator())) stop("run_playoff_simulator() failed: ", paste(alerts, collapse = " | "))
  as.data.frame(readRDS(CACHE_PLAYOFF_SIMULATION)$field)
}
probs <- c("wild_card_win_prob", "divisional_win_prob", "conference_championship_win_prob", "super_bowl_win_prob")
of <- function(f, tm, col) f[[col]][match(tm, f$team)]
sums_to_one <- function(f) abs(sum(f$super_bowl_win_prob) - 1) < 1e-9 &&
  all(abs(tapply(f$conference_championship_win_prob, f$conference, sum) - 1) < 1e-9)

base <- run()
A <- base$team[base$conference == "AFC"]  # A[1] is the first seed, A[7] the seventh
N <- base$team[base$conference == "NFC"]

# ---- 1. nothing finished: the output does not move ----
wc_open <- rbind(game("WC", A[7], A[2]), game("WC", A[6], A[3]), game("WC", A[5], A[4]),
                 game("WC", N[7], N[2]), game("WC", N[6], N[3]), game("WC", N[5], N[4]))
ok("SR-1 scheduled playoff games without a score change nothing", identical(run(wc_open), base) && length(alerts) == 0L)
ok("SR-2 another season's playoff results change nothing",
   identical(run(game("WC", A[7], A[2], 30, 3, season = CURRENT_SEASON - 1L)), base))

# ---- 2. Wild Card partly played: seventh seed upsets the second ----
wc_part <- wc_open
wc_part[1, c("away_score", "home_score")] <- c(24, 21)
wc_part[2, c("away_score", "home_score")] <- c(10, 17)
f <- run(wc_part)
ok("SR-3 a beaten team is at 0 in every later round", all(vapply(probs, function(p) of(f, A[2], p), 0) == 0) &&
     all(vapply(probs, function(p) of(f, A[6], p), 0) == 0))
ok("SR-4 a winner has won its round for certain, home or away",
   of(f, A[7], "wild_card_win_prob") == 1 && of(f, A[3], "wild_card_win_prob") == 1)
ok("SR-5 a game without a score is still simulated", of(f, A[4], "wild_card_win_prob") > 0 && of(f, A[4], "wild_card_win_prob") < 1)
ok("SR-6 the other conference's bracket is untouched",
   identical(f[f$conference == "NFC", probs[1:3]], base[base$conference == "NFC", probs[1:3]]))
ok("SR-7 chances still add up to 1", sums_to_one(f) && length(alerts) == 0L)

one_score <- wc_open
one_score$home_score[1] <- 21
ok("SR-8 a game with only one score is not finished", identical(run(one_score), base))

# ---- 3. later rounds. AFC: 7, 3, 5 win; 7 beats 1, 5 beats 3; 5 beats 7. NFC: higher seeds win. ----
wc <- rbind(game("WC", A[7], A[2], 24, 21), game("WC", A[6], A[3], 10, 17), game("WC", A[5], A[4], 28, 27),
            game("WC", N[7], N[2], 3, 21), game("WC", N[6], N[3], 10, 17), game("WC", N[5], N[4], 7, 27))
div <- rbind(game("DIV", A[7], A[1], 20, 10), game("DIV", A[5], A[3], 20, 10),
             game("DIV", N[4], N[1], 10, 20), game("DIV", N[3], N[2], 10, 20))
con <- rbind(game("CON", A[7], A[5], 10, 20), game("CON", N[2], N[1], 10, 20))
alive <- function(f) sort(f$team[f$super_bowl_win_prob > 0])
f <- run(wc, div[1, ])
ok("SR-9 the first seed can be knocked out too", of(f, A[1], "super_bowl_win_prob") == 0 && of(f, A[7], "divisional_win_prob") == 1)
f <- run(wc, div)
ok("SR-10 after the Divisional round only four teams are left", identical(alive(f), sort(c(A[c(5, 7)], N[1:2]))) && sums_to_one(f))
f <- run(wc, div, con, game("SB", A[5], N[1]))
ok("SR-11 after the Conference round: two teams, each certain of its conference",
   identical(alive(f), sort(c(A[5], N[1]))) && all(of(f, c(A[5], N[1]), "conference_championship_win_prob") == 1) && sums_to_one(f))
f <- run(wc, div, con, game("SB", A[5], N[1], 31, 30))
ok("SR-12 the champion is at 1 and everyone else at 0 (AFC, away side)", of(f, A[5], "super_bowl_win_prob") == 1 && length(alive(f)) == 1L)
f <- run(wc, div, con, game("SB", A[5], N[1], 30, 31))
ok("SR-13 the champion is at 1 and everyone else at 0 (NFC, home side)", of(f, N[1], "super_bowl_win_prob") == 1 && length(alive(f)) == 1L)
ok("SR-14 a full, consistent bracket raises no alert", length(alerts) == 0L, paste(alerts, collapse = " | "))

# ---- 4. imperfect data ----
gap <- wc
gap[1, c("away_score", "home_score")] <- NA_real_
f <- run(gap, div)
ok("SR-15 a missing score is settled by who played in the next round",
   of(f, A[2], "super_bowl_win_prob") == 0 && of(f, A[7], "divisional_win_prob") == 1)

tied <- wc_open
tied[1, c("away_score", "home_score")] <- 20
f <- run(tied)
ok("SR-16 a tied playoff score is not a result and is reported", identical(f, base) && any(grepl("tied", alerts)), paste(alerts, collapse = " | "))

# The real schedule pairs the seeds differently from ours (6 at 2, 7 at 3).
swapped <- wc
swapped[1, c("home_team", "away_team")] <- c(A[2], A[6])
swapped[2, c("home_team", "away_team")] <- c(A[3], A[7])
swapped[1:2, c("away_score", "home_score")] <- cbind(c(10, 30), c(20, 20))  # 2 beats 6, 7 beats 3
f <- run(swapped)
ok("SR-17 a schedule that disagrees with our seeds is reported", any(grepl("seed", alerts)), paste(alerts, collapse = " | "))
ok("SR-18 even then, beaten teams are out", all(of(f, A[c(3, 4, 6)], "super_bowl_win_prob") == 0) && sums_to_one(f))
f <- run(swapped, game("DIV", A[7], A[1], 10, 20), game("DIV", A[5], A[2], 10, 20), div[3:4, ],
         game("CON", A[2], A[1], 20, 10), con[2, ], game("SB", A[2], N[1], 20, 10))
ok("SR-19 even then, the champion is at 1", of(f, A[2], "super_bowl_win_prob") == 1)

outsider <- setdiff(teams, base$team)[1]
odd <- wc
odd$away_team[1] <- outsider
run(odd)
ok("SR-20 a playoff team outside our field is reported", any(grepl(outsider, alerts, fixed = TRUE)), paste(alerts, collapse = " | "))

unlink(tmp_dir, recursive = TRUE)
cat(sprintf("\n%s\n", if (failures == 0L) "All playoff result tests passed." else sprintf("%d test(s) FAILED.", failures)))
if (failures > 0L) quit(status = 1L)
