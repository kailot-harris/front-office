# ==============================================================================
# test_asof_rating_snapshot.R  (front-office#321)
# No-look-ahead proofs for tools/asof_rating_backtest_study.R's asof_snapshot(),
# the one function that builds the as-of team rating for game day D:
#   1. assert: asof_assert_before() stops on a row dated D; every snapshot's
#      max_input_day is before D.
#   2. poison: overwriting every row dated on or after D with nonsense leaves
#      day D's snapshot identical().
#   3. truncation: a run on data cut mid-season matches the full run for every
#      day up to the cut.
#   4. load safety: the engine is loaded by parsing function definitions only,
#      so roster_bottom_up_engine.R's `if (!interactive())` footer never runs.
# The same proofs run on the real 2026 data inside the study script (results in
# docs/research/asof_rating_backtest_results.json). This file uses a synthetic
# fixture built here for every figure it checks. The one cache it touches is
# cache/projected_wnba_standings.rds, md5-read (when present) before and after
# loading the engine, to show loading leaves it unchanged; when absent that
# check compares NA with NA. It runs without any cache.
#
# Base R + dplyr/tibble/jsonlite. Prints [PASS]/[FAIL]; exits 1 on failure.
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

source("config.R")
source("tools/asof_rating_backtest_study.R")   # functions only: main runs only at top level

n_fail <- 0L
check <- function(label, ok) {
  cat(sprintf("[%s] %s\n", if (isTRUE(ok)) "PASS" else "FAIL", label))
  if (!isTRUE(ok)) n_fail <<- n_fail + 1L
}

# --- 4. load safety ------------------------------------------------------------
standings_probe <- file.path(CACHE_DIR, "projected_wnba_standings.rds")
before <- if (file.exists(standings_probe)) tools::md5sum(standings_probe) else NA
eng <- asof_eval_defs("roster_bottom_up_engine.R", ASOF_ENGINE_FNS)
after <- if (file.exists(standings_probe)) tools::md5sum(standings_probe) else NA
check("engine loaded as two function definitions only", setequal(ls(eng), ASOF_ENGINE_FNS))
check("loading the engine did not touch the standings cache", identical(unname(before), unname(after)))
check("project_all_wnba_teams was not defined or run", !exists("project_all_wnba_teams", envir = eng, inherits = FALSE))

# --- fixture -------------------------------------------------------------------
set.seed(321)
teams <- c(ATL = "Atlanta Dream", CHI = "Chicago Sky", NY = "New York Liberty", LV = "Las Vegas Aces")
abbr <- names(teams)
players <- data.frame(athlete_id = 1:(8 * length(teams)), team = rep(abbr, each = 8),
                      stringsAsFactors = FALSE)
players$skill <- rnorm(nrow(players), 0, 3)
season_days <- function(yr, n) as.POSIXct(sprintf("%d-06-01 19:30", yr), tz = "America/New_York") + (0:(n - 1)) * 86400 * 2
sched <- do.call(rbind, lapply(c(2025L, 2026L), function(yr) {
  t <- season_days(yr, 12)
  do.call(rbind, lapply(seq_along(t), function(k) {
    pr <- matrix(sample(abbr), 2)
    data.frame(season = yr, start = t[k], home = pr[1, ], away = pr[2, ], stringsAsFactors = FALSE)
  }))
}))
sched$game_id <- 1000L + seq_len(nrow(sched))
pbox <- do.call(rbind, lapply(seq_len(nrow(sched)), function(i) {
  s <- sched[i, ]
  do.call(rbind, lapply(c(s$home, s$away), function(tm) {
    pl <- players[players$team == tm, ]
    mins <- round(runif(nrow(pl), 10, 36))
    pts <- pmax(0, round(mins * (0.4 + pl$skill / 30) + rnorm(nrow(pl), 0, 3)))
    data.frame(game_id = s$game_id, season = s$season, season_type = 2L,
               game_date = as.Date(format(s$start, tz = "America/New_York")), game_date_time = s$start,
               athlete_id = pl$athlete_id, athlete_display_name = paste("Player", pl$athlete_id),
               team_display_name = unname(teams[tm]), athlete_position_abbreviation = "G",
               minutes = mins, points = pts, rebounds = rpois(nrow(pl), 4),
               offensive_rebounds = rpois(nrow(pl), 1), defensive_rebounds = rpois(nrow(pl), 3),
               assists = rpois(nrow(pl), 2), steals = rpois(nrow(pl), 1), blocks = rpois(nrow(pl), 1),
               turnovers = rpois(nrow(pl), 1), plus_minus = as.character(round(rnorm(nrow(pl), pl$skill, 6))),
               did_not_play = FALSE, stringsAsFactors = FALSE)
  }))
}))
pbox$.day <- asof_et_day(pbox$game_date_time)
tb <- do.call(rbind, lapply(seq_len(nrow(sched)), function(i) {
  s <- sched[i, ]; hs <- 80L + sample(0:20, 1); as <- 80L + sample(0:20, 1); if (hs == as) hs <- hs + 1L
  data.frame(game_id = s$game_id, season = s$season, season_type = 2L, game_date_time = s$start,
             team_abbreviation = c(s$home, s$away), opponent_team_abbreviation = c(s$away, s$home),
             team_home_away = c("home", "away"), team_score = c(hs, as), opponent_team_score = c(as, hs),
             stringsAsFactors = FALSE)
}))
tb$.day <- asof_et_day(tb$game_date_time)
tb26 <- tb[tb$season == 2026L, ]
days26 <- sort(unique(tb26$.day))

snaps <- lapply(days26, function(D) asof_snapshot(D, pbox, tb26, eng))
names(snaps) <- as.character(days26)

# --- 1. assert -----------------------------------------------------------------
check("asof_assert_before stops on a row dated D",
      inherits(tryCatch(asof_assert_before(days26[3], c(days26[2], days26[3]), "probe"), error = function(e) e), "error"))
check("asof_assert_before stops on an undated row",
      inherits(tryCatch(asof_assert_before(days26[3], as.Date(NA), "probe"), error = function(e) e), "error"))
check("asof_assert_before passes rows strictly before D", isTRUE(asof_assert_before(days26[3], days26[1:2], "probe")))
check("every snapshot's max_input_day is before D",
      all(vapply(snaps, function(s) s$max_input_day < s$D, logical(1))))
check("opening-day 2026 snapshot has no 2026 team games and no 2026 roster",
      snaps[[1]]$n_team_rows == 0 && snaps[[1]]$n_roster == 0)
check("later snapshots rate all four teams", length(snaps[[length(snaps)]]$ratings) == 4)
check("ratings change as games accumulate",
      !identical(snaps[[3]]$ratings, snaps[[length(snaps)]]$ratings))

# --- 2. poison -----------------------------------------------------------------
pdays <- days26[c(2, 5, 8, 11)]
poison_ok <- vapply(seq_along(pdays), function(k) {
  D <- pdays[k]
  identical(asof_snapshot(D, asof_poison(pbox, D, k), asof_poison(tb26, D, 100 + k), eng),
            snaps[[as.character(D)]])
}, logical(1))
check(sprintf("poison test: %d of %d days identical", sum(poison_ok), length(poison_ok)), all(poison_ok))
# The poison really changes the data (so the test is not vacuous).
pp <- asof_poison(pbox, pdays[2], 1)
check("poison changes rows on or after D", !identical(pp[pp$.day >= pdays[2], ], pbox[pbox$.day >= pdays[2], ]))
check("poison leaves rows before D alone", identical(pp[pp$.day < pdays[2], ], pbox[pbox$.day < pdays[2], ]))
# A snapshot that peeked would differ: rating at the end vs a poisoned end-of-data.
leaky <- asof_snapshot(max(days26) + 1, asof_poison(pbox, pdays[2], 1), asof_poison(tb26, pdays[2], 101), eng)
check("negative control: a snapshot after D does see poisoned rows",
      !identical(leaky$ratings, asof_snapshot(max(days26) + 1, pbox, tb26, eng)$ratings))

# --- 3. truncation -------------------------------------------------------------
cut <- days26[7]
trunc_ok <- vapply(days26[days26 <= cut], function(D) {
  identical(asof_snapshot(D, pbox[pbox$.day < cut, ], tb26[tb26$.day < cut, ], eng), snaps[[as.character(D)]])
}, logical(1))
check(sprintf("truncation test (cut %s): %d of %d days identical", format(cut), sum(trunc_ok), length(trunc_ok)),
      all(trunc_ok))

cat(sprintf("\n%d failure(s)\n", n_fail))
if (n_fail > 0) quit(status = 1)
