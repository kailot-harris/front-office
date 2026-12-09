# ==============================================================================
# tests/test_schedule_difficulty.R
#
# Look-ahead schedule difficulty for the Momentum Board (front-office#328, MB-4),
# on a small hand-built schedule priced by the model's own function
# (tools/project_week_predictions.R .pwp_build_week_projections):
#   1. classification: provisional (TBD / unrated / postponed) and non-standings
#      games are excluded; played games are not counted
#   2. the four terms per game and their definitions
#   3. SUM TEST: the four terms sum to the model's expected margin for the same
#      games, for every team and window
#   4. expected_wins = sum of the model's win probabilities (a separate figure)
#   5. windows: next slate (remaining games, Tue-Mon), calendar month with the
#      fewer-than-4 fallback to the next month (labelled), rest of season
#   6. payload: every team, every field, scheduled_games_counted always present,
#      provisional games counted out, zero-game windows null with a reason
#   7. the published board file (when present) passes the sum test
#
# Usage: Rscript tests/test_schedule_difficulty.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
suppressPackageStartupMessages({ library(dplyr); library(tibble) })

failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
near <- function(a, b, tol = 1e-9) length(a) > 0 && length(a) == length(b) && isTRUE(all(abs(a - b) < tol))

sdenv <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "R", "schedule_difficulty.R"), envir = sdenv)
wd_before <- getwd()
model <- sdenv$sd_load_model(REPO_ROOT)
ok("loading the model does not change the working directory", identical(getwd(), wd_before))

# Ratings in the .pwp_ratings() shape, keyed by short name and code.
rt <- c(BOS = 6, NYK = 2, DEN = 4, MIL = -3)
nm <- c(BOS = "Celtics", NYK = "Knicks", DEN = "Nuggets", MIL = "Bucks")
sdv <- c(BOS = 1, NYK = 0.5, DEN = 1.5, MIL = 0.8)
both <- function(v) c(setNames(unname(v), unname(nm[names(v)])), v)
ratings <- list(rating = both(rt), sd = both(sdv), bottom_up = both(rt), rapm = both(rt),
                shot_fatigue = both(rt), embeddings = both(rt),
                abbr = c(setNames(names(nm), unname(nm)), setNames(names(nm), names(nm))), n = 4L)

# Season starts Tue 2026-10-20; slate 8 = Tue Dec 08 .. Mon Dec 14.
g <- function(id, date, home, away, completed = FALSE, type = "STD", status = NULL, neutral = FALSE) {
  tibble(game_id = id, game_date = as.Date(date),
         home_short_display_name = if (home %in% names(nm)) nm[[home]] else home,
         away_short_display_name = if (away %in% names(nm)) nm[[away]] else away,
         home_abbreviation = home, away_abbreviation = away, season_type = 2L,
         status_type_completed = completed, type_abbreviation = type,
         status_type_name = if (is.null(status)) (if (completed) "STATUS_FINAL" else "STATUS_SCHEDULED") else status,
         neutral_site = neutral)
}
sched <- bind_rows(
  g("G00", "2026-10-20", "BOS", "NYK", completed = TRUE),
  g("G01", "2026-12-08", "DEN", "MIL", completed = TRUE),        # slate 8, played
  g("G02", "2026-12-10", "BOS", "DEN"),                          # slate 8
  g("G03", "2026-12-11", "NYK", "MIL"),                          # slate 8
  g("G04", "2026-12-11", "BOS", "NYK", type = "CC", neutral = TRUE),  # not a standings game
  g("G05", "2026-12-12", "MIL", "BOS"),                          # slate 8
  g("G06", "2026-12-13", "TBD", "DEN"),                          # provisional (TBD)
  g("G07", "2026-12-16", "DEN", "NYK"),                          # slate 9
  g("G08", "2026-12-17", "NYK", "BOS"),
  g("G09", "2026-12-20", "MIL", "DEN", status = "STATUS_POSTPONED"),  # provisional (postponed)
  g("G10", "2026-12-22", "DEN", "BOS"),
  g("G11", "2026-12-27", "NYK", "DEN"),
  g("G12", "2027-01-03", "MIL", "NYK"),
  g("G13", "2027-01-05", "BOS", "MIL"),
  g("G14", "2027-01-07", "DEN", "MIL"),
  g("G15", "2027-01-09", "MIL", "NYK"),
  g("G16", "2027-01-11", "MIL", "DEN"),
  g("G17", "2027-01-12", "MIL", "BOS"))

cat("\n1. classification\n")
sc <- sdenv$sd_classify_schedule(sched, names(nm), model)
ex <- setNames(sc$exclusion, sc$game_id)
ok("a TBD pairing is provisional", identical(unname(ex["G06"]), "provisional"))
ok("a postponed game is provisional", identical(unname(ex["G09"]), "provisional"))
ok("the Cup championship (type CC) is not a standings game", identical(unname(ex["G04"]), "not_standings"))
ok("played games are not counted", !any(sc$counted[sc$completed]))
ok("counted = unplayed, not excluded", identical(sort(sc$game_id[sc$counted]),
                                                 sprintf("G%02d", c(2, 3, 5, 7, 8, 10:17))))
sc_unrated <- sdenv$sd_classify_schedule(bind_rows(sched, g("G99", "2026-12-30", "ZZZ", "BOS")), names(nm), model)
ok("a team outside the rated teams makes the game provisional",
   identical(sc_unrated$exclusion[sc_unrated$game_id == "G99"], "provisional"))

cat("\n2. the four terms per game\n")
spine <- sdenv$sd_spine(sched)
tg <- sdenv$sd_team_games(sc[sc$counted, ], spine, ratings, model)
proj <- as.data.frame(model$.pwp_build_week_projections(sc[sc$counted, ], spine, ratings))
ok("two team rows per counted game", nrow(tg) == 2L * sum(sc$counted))
x <- tg[tg$game_id == "G02" & tg$team == "DEN", ]
ok("opponent quality = minus the opponent's ensemble rating", near(x$opponent_quality_pts, -6))
ok("own rating = the team's ensemble rating", near(x$own_rating_pts, 4))
ok("home court is -HCA on the road and +HCA at home",
   near(x$home_court_pts, -2.40) && near(tg$home_court_pts[tg$game_id == "G02" & tg$team == "BOS"], 2.40))
p2 <- proj[proj$game_id == "G02", ]
ok("travel and rest = the model's schedule adjustment, team side",
   near(x$travel_rest_pts, -p2$comp_schedule) &&
     near(tg$travel_rest_pts[tg$game_id == "G02" & tg$team == "BOS"], p2$comp_schedule))
ok("the travel term is non-zero somewhere (fatigue engine is used)", any(abs(tg$travel_rest_pts) > 0))

cat("\n3. SUM TEST: four terms = the model's expected margin, every team and window\n")
per_game <- tg$opponent_quality_pts + tg$home_court_pts + tg$travel_rest_pts + tg$own_rating_pts
ok("per game: the terms sum to the model's predicted margin (team side), to rounding",
   isTRUE(all(abs(per_game - tg$model_margin) <= 0.005 + 1e-9)))
season_start <- min(spine$game_date)
slate_of <- function(d) model$.pwp_slate_of(d, season_start)
teams <- names(nm)
out <- sdenv$sd_payload(sc, tg, teams, nm, slate_of,
                      season_proj = data.frame(team = teams, proj_wins = c(55, 45, 50, 30)))
blk <- out$block
chk <- sdenv$sd_sum_check(blk)
ok(sprintf("sum test passes for every team-window with games (%d checked)", chk$rows_checked),
   chk$rows_checked > 0 && length(chk$failures) == 0)
for (w in sdenv$SD_WINDOWS) {
  for (r in blk$by_window[[w]]$rows) {
    if (is.null(r$expected_margin_pts)) next
    gm <- tg[tg$team == r$team, ]
    ok(sprintf("%s / %s: four terms sum to expected margin (%.2f)", w, r$team, r$expected_margin_pts),
       abs(r$opponent_quality_pts + r$home_court_pts + r$travel_rest_pts + r$own_rating_pts -
             r$expected_margin_pts) <= 0.021 && abs(r$expected_margin_pts - r$model_margin_pts) <= 0.021)
  }
}
ros_bos <- Filter(function(r) r$team == "BOS", blk$by_window$rest_of_season$rows)[[1]]
gb <- tg[tg$team == "BOS", ]
ok("home court = HCA x (home - road) / games",
   near(ros_bos$home_court_pts, round(2.40 * (sum(gb$home) - sum(!gb$home)) / nrow(gb), 2)))
ok("home_games and road_games are published", ros_bos$home_games == sum(gb$home) && ros_bos$road_games == sum(!gb$home))

cat("\n4. expected wins\n")
ok("expected_wins = sum of the model's win probabilities over the same games",
   near(ros_bos$expected_wins, round(sum(gb$win_prob), 2)))
ok("season simulation's projected wins shown beside it on rest of season", near(ros_bos$season_projected_wins, 55))
ok("expected wins are not the margin terms", is.null(blk$by_window$next_slate$rows[[1]]$season_projected_wins))

cat("\n5. windows\n")
ns <- blk$by_window$next_slate
ok("next slate is slate 8 (Tue Dec 08 to Mon Dec 14)", ns$slate == 8L && ns$start == "2026-12-08" && ns$end == "2026-12-14")
ok("next slate counts only unplayed counted games (G01 played, G04 CC, G06 TBD out)",
   sum(vapply(ns$rows, function(r) r$scheduled_games_counted, integer(1))) == 2L * 3L)
ok("the slate's played game is reported", ns$games_already_played == 1L)
mo <- blk$by_window$month
by_team <- setNames(mo$rows, vapply(mo$rows, function(r) r$team, character(1)))
# December games left (unplayed, counted): BOS 4 (G02,G05,G08,G10), NYK 4, DEN 4 (G02,G07,G10,G11), MIL 2 (G03,G05).
ok("4 or more games left in the month: the current month", identical(by_team$BOS$month, "2026-12") && !by_team$BOS$month_fallback)
ok("fewer than 4 left: the next calendar month", identical(by_team$MIL$month, "2027-01") && isTRUE(by_team$MIL$month_fallback))
ok("the fallback is labelled", grepl("January 2027 \\(fewer than 4 games left in December\\)", by_team$MIL$window_label))
ok("MIL's January window has its 6 January games", by_team$MIL$scheduled_games_counted == 6L)
ok("the window says some teams moved to the next month", mo$teams_on_next_month == 1L && grepl("January", mo$label))
ok("a threshold of 4 is the default", sdenv$SD_MONTH_MIN_GAMES == 4L && mo$min_games == 4L)
ok("rest of season = every counted game", blk$by_window$rest_of_season$rows[[1]]$scheduled_games_counted ==
     sum(tg$team == blk$by_window$rest_of_season$rows[[1]]$team))

cat("\n6. payload\n")
need <- c("team", "team_name", "window_label", "scheduled_games_counted", "home_games", "road_games",
          "provisional_games_excluded", "opponent_quality_pts", "home_court_pts", "travel_rest_pts",
          "own_rating_pts", "schedule_drag_pts", "expected_margin_pts", "expected_wins")
all_rows <- unlist(lapply(blk$by_window, function(w) w$rows), recursive = FALSE)
ok("every team in every window", all(vapply(blk$by_window, function(w) length(w$rows) == 4L, logical(1))))
ok("every row with games has every field", all(vapply(all_rows, function(r) all(need %in% names(r)), logical(1))))
ok("schedule drag = home court + travel and rest",
   all(vapply(all_rows, function(r) abs(r$schedule_drag_pts - r$home_court_pts - r$travel_rest_pts) <= 0.011, logical(1))))
ok("DEN's provisional games are counted out, not hidden (rest of season: G06 TBD, G09 postponed)",
   Filter(function(r) r$team == "DEN", blk$by_window$rest_of_season$rows)[[1]]$provisional_games_excluded == 2L)
ok("league counts: 2 provisional, 1 non-standings excluded",
   blk$counts$provisional_games_excluded == 2L && blk$counts$not_standings_games_excluded == 1L)
ok("schema and units say what the block is", identical(blk$schema, "fo.schedule_difficulty.v1") && grepl("per game", blk$units))
empty <- sdenv$sd_payload(sc, tg, c(teams, "WAS"), c(nm, WAS = "Wizards"), slate_of)
was <- Filter(function(r) r$team == "WAS", empty$block$by_window$next_slate$rows)[[1]]
ok("a team with no counted games: zero count, null terms and a reason",
   was$scheduled_games_counted == 0L && is.null(was$expected_margin_pts) && is.null(was$opponent_quality_pts) &&
     identical(was$null_reason, "no scheduled games counted in this window"))
txt <- tolower(paste(unlist(out), collapse = " "))
ok("no betting language in the block or methods",
   !grepl("\\b(bet|bets|betting|wager|stake|moneyline|parlay|spread|over/under|sportsbook|bookmaker|vig|gambling)\\b", txt))

cat("\n7. the published board file\n")
board <- file.path(REPO_ROOT, "web", "public", "data", "momentum_board.json")
if (file.exists(board)) {
  b <- jsonlite::fromJSON(board, simplifyVector = FALSE)
  if (is.null(b$schedule_difficulty)) {
    cat("  SKIP  board file has no schedule_difficulty block\n")
  } else {
    chk <- sdenv$sd_sum_check(b$schedule_difficulty)
    ok(sprintf("published block: sum test passes on %d team-windows", chk$rows_checked),
       chk$rows_checked > 0 && length(chk$failures) == 0)
    ok("published block: every window has every team",
       all(vapply(b$schedule_difficulty$by_window, function(w) length(w$rows) == w$team_count, logical(1))))
  }
}

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "OK" else "FAILED", failures))
quit(status = if (failures == 0L) 0L else 1L)
