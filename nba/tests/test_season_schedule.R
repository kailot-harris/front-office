# tests/test_season_schedule.R
#
# The 82-game schedule season_simulator.R simulates, and the 1,230-win rule every
# simulated season must satisfy (R/season_schedule.R).
#
# Regression: on 2026-12-09 ESPN listed the NBA Cup championship (SA vs BOS, game
# 401909456, type "CC", season_type 2). The simulator counted it as an 83rd game
# for SAS and BOS, the league total became 1,231 wins, and the publish gate's
# assertion G failed ("sum(proj_wins)=1231"), blocking that day's publish.
# tests/fixtures/schedule_2027_with_cup_final_20261209.csv is the schedule that
# run read (key columns of cache/matchups_schedule_2027.rds, 1,231 rows).
#
#   1. the 2026-12-09 schedule builds to 1,230 standings games, 82 per team
#   2. counting every season_type 2 row (the pre-#452 rule) would give 1,231:
#      the fixture really exercises the bug
#   3. a non-standings game that slips past the type filter, or one game listed
#      twice under two game ids, stops with the teams and games named
#   4. a duplicated game id is counted once
#   5. Cup knockout slots left open (teams at 80-81) are accepted, and the
#      simulated seasons still hold exactly 1,230 wins
#   6. assert_season_wins_conserved() stops on a 1,231-win season
#   7. a short listing is "incomplete" (caller falls back), not an error
#   8. season_simulator.R uses these functions (no inline schedule filter left)
#
# Usage: Rscript tests/test_season_schedule.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
err_msg <- function(expr) tryCatch({ force(expr); NA_character_ }, error = function(e) conditionMessage(e))

ss <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "R", "season_schedule.R"), envir = ss)

TEAMS <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
           "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
           "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS")
# Same recode as season_simulator.R's normalize_abbr().
norm <- function(abbr) {
  recode <- c("GS" = "GSW", "NO" = "NOP", "NY" = "NYK", "SA" = "SAS", "UTAH" = "UTA", "WSH" = "WAS")
  if (abbr %in% names(recode)) recode[[abbr]] else abbr
}

fixture <- read.csv(file.path(REPO_ROOT, "tests", "fixtures", "schedule_2027_with_cup_final_20261209.csv"),
                    stringsAsFactors = FALSE, colClasses = c(game_id = "character"))

cat("-- 1. the 2026-12-09 schedule (with the Cup final listed) --\n")
b <- ss$build_season_schedule(fixture, TEAMS, norm)
ok("fixture has 1,231 rows, one of them the Cup final (type CC)",
   nrow(fixture) == 1231L && sum(fixture$type_abbreviation == "CC") == 1L)
ok("schedule builds (status ok)", identical(b$status, "ok"))
ok("1,230 standings games", nrow(b$schedule) == 1230L)
ok("every team listed for exactly 82 games", all(b$per_team == 82L) && length(b$per_team) == 30L)
ok("the Cup final is not in it (SAS and BOS at 82)", b$per_team[["SAS"]] == 82L && b$per_team[["BOS"]] == 82L)
ok("completed games keep their result (342 completed, home_won set)",
   sum(b$schedule$completed) == 342L && !anyNA(b$schedule$home_won[b$schedule$completed]))
ok("every game has one winner: wins from completed games = completed games",
   sum(b$schedule$home_won[b$schedule$completed]) + sum(!b$schedule$home_won[b$schedule$completed]) == 342L)

cat("-- 2. the fixture reproduces the 1,231-win season under the old rule --\n")
old_rule <- fixture[fixture$season_type == 2L & !duplicated(fixture$game_id), ]
old_per_team <- table(vapply(c(old_rule$home_abbreviation, old_rule$away_abbreviation), norm, ""))
ok("counting every season_type 2 row gives 1,231 games with SAS and BOS at 83",
   nrow(old_rule) == 1231L && old_per_team[["SAS"]] == 83L && old_per_team[["BOS"]] == 83L)

cat("-- 3. a team listed over 82 stops, naming teams and games --\n")
leak <- fixture; leak$type_abbreviation[leak$type_abbreviation == "CC"] <- "STD"
m <- err_msg(ss$build_season_schedule(leak, TEAMS, norm))
ok("Cup final mislabelled STD: stops", !is.na(m))
ok("... naming SAS and BOS at 83", !is.na(m) && grepl("SAS=83", m) && grepl("BOS=83", m))
ok("... naming the game 401909456", !is.na(m) && grepl("401909456", m))
ok("... and the 1,231 vs 1,230 totals", !is.na(m) && grepl("1231", m) && grepl("1230", m))
dup <- fixture[fixture$type_abbreviation == "STD", ]
again <- dup[dup$home_abbreviation == "LAL" & dup$away_abbreviation == "DEN", ][1, ]
again$game_id <- "999999999"
m2 <- err_msg(ss$build_season_schedule(rbind(dup, again), TEAMS, norm))
ok("one game listed twice under two game ids: stops naming LAL and DEN",
   !is.na(m2) && grepl("LAL=83", m2) && grepl("DEN=83", m2))

cat("-- 4. a duplicated game id is counted once --\n")
b4 <- ss$build_season_schedule(rbind(fixture, fixture[1:5, ]), TEAMS, norm)
ok("5 repeated rows (same game ids): still 1,230 games, 82 each",
   nrow(b4$schedule) == 1230L && all(b4$per_team == 82L))

cat("-- 5. open Cup knockout slots: accepted, seasons still hold 1,230 wins --\n")
std <- fixture[fixture$type_abbreviation == "STD", ]
# Drop two not-yet-played games between four different teams: those four teams
# are at 81, as when knockout games are still unassigned.
future <- which(!std$status_type_completed)
pick <- integer(0); used <- character(0)
for (i in future) {
  t2 <- c(norm(std$home_abbreviation[i]), norm(std$away_abbreviation[i]))
  if (!any(t2 %in% used)) { pick <- c(pick, i); used <- c(used, t2) }
  if (length(pick) == 2L) break
}
open <- std[-pick, ]
b5 <- ss$build_season_schedule(open, TEAMS, norm)
ok("schedule with 4 teams at 81 builds (status ok, 1,228 games)",
   identical(b5$status, "ok") && nrow(b5$schedule) == 1228L && sum(b5$per_team == 81L) == 4L)
set.seed(11)
ratings <- seq(-8, 8, length.out = 30)
n_sims <- 200L
sched <- b5$schedule
p_home <- pnorm((ratings[sched$home] - ratings[sched$away] + 2.4) / 11.8)
home_won <- matrix(runif(nrow(sched) * n_sims), ncol = n_sims) < p_home
done <- which(sched$completed)
home_won[done, ] <- sched$home_won[done]
wins <- t(vapply(seq_len(30), function(i)
  colSums(home_won[sched$home == i, , drop = FALSE]) + colSums(!home_won[sched$away == i, , drop = FALSE]),
  numeric(n_sims)))
wins <- wins + ss$simulate_unscheduled_games(ratings, n_sims, b5$per_team, 11.8)
ok("every simulated season holds exactly 1,230 wins", all(colSums(wins) == 1230))
ok("assert_season_wins_conserved() passes on them",
   is.na(err_msg(ss$assert_season_wins_conserved(wins))))

cat("-- 6. a 1,231-win season is refused --\n")
bad <- wins; bad[27, 3] <- bad[27, 3] + 1
m6 <- err_msg(ss$assert_season_wins_conserved(bad, "unit"))
ok("assert_season_wins_conserved() stops on one 1,231-win season",
   !is.na(m6) && grepl("1 of 200", m6) && grepl("1231", m6))

cat("-- 7. a short listing falls back instead of stopping --\n")
b7 <- ss$build_season_schedule(std[1:600, ], TEAMS, norm)
ok("600 games: status incomplete, schedule NULL, message given",
   identical(b7$status, "incomplete") && is.null(b7$schedule) && grepl("incomplete", b7$message))

cat("-- 8. season_simulator.R is wired to these functions --\n")
src <- paste(readLines(file.path(REPO_ROOT, "season_simulator.R"), warn = FALSE), collapse = "\n")
ok("sources R/season_schedule.R", grepl('source(file.path("R", "season_schedule.R"))', src, fixed = TRUE))
ok("builds the schedule with build_season_schedule()", grepl("build_season_schedule(", src, fixed = TRUE))
ok("asserts conservation in simulate_variant()", grepl("assert_season_wins_conserved(wins_matrix", src, fixed = TRUE))
ok("no inline copy of simulate_unscheduled_games() left",
   !grepl("simulate_unscheduled_games <- function", src, fixed = TRUE))

cat(sprintf("\n=== %s: %d failure(s) ===\n", if (failures == 0L) "PASS" else "FAIL", failures))
if (failures > 0L) quit(status = 1L)
