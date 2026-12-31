# Run from the repo root: Rscript tests/test_season_rebuild.R
source("tools/matching_check_lib.R"); source("tools/season_rebuild_lib.R")
ok <- function(x, msg) { if (!isTRUE(x)) stop("FAIL: ", msg); cat("ok  ", msg, "\n") }
d <- function(x) as.Date(x)
S <- data.frame(id = 1:7, game_id = 1:7, season_type = c(2, 2, 2, 2, 2, 3, 2), home_id = c(1, 2, 3, 1, 2, 1, 98), away_id = c(2, 3, 1, 3, 1, 2, 99),
                game_date = d(c("2018-10-16", "2018-10-18", "2018-10-23", "2018-10-24", "2018-11-07", "2019-04-20", "2019-02-17")),
                status_type_completed = TRUE, home_score = 101:107, away_score = 91:97, home_winner = TRUE, away_winner = FALSE)
s <- sr_regular(S)
ok(identical(s$id, 1:5), "playoff and all-star games are left out")
r <- sr_dates(s)
ok(identical(r$date, d(c("2018-10-16", "2018-10-18", "2018-10-23", "2018-10-24", "2018-11-06", "2018-11-07"))), "every game day plus every week start with games")
ok(identical(r$weekly, c(TRUE, FALSE, TRUE, FALSE, TRUE, FALSE)) && identical(r$week, c(1L, 1L, 2L, 2L, 4L, 4L)), "weeks count from the opener")

b <- data.frame(athlete_id = c(1, 2, 1), team_id = c(1, 2, 3), game_date = d(c("2018-10-16", "2018-10-16", "2018-10-23")), athlete_display_name = c("A", "B", "A"),
                athlete_position_abbreviation = "G", team_name = c("X", "Y", "Z"), minutes = 30, season = 2019)
p <- transform(b, season = 2018, game_date = game_date - 365)
h <- data.frame(game_date = d(c("2018-10-16", "2018-10-23")), season = 2019, v = 1:2); hp <- data.frame(game_date = d("2018-04-01"), season = 2018, v = 0)
src <- list(schedule = s, box = b, prev = p, shots = h, shots_prev = hp, cold_until = d("2018-10-29"), last_season = 2018, regular_minutes = 1200)
a <- sr_inputs(src, d("2018-10-23"))
ok(max(a$box$game_date) < d("2018-10-23") && max(a$shots$game_date) < d("2018-10-23") && nrow(a$shots) == 2, "box scores and shots stop the day before")
ok(all(is.na(a$schedule$home_score[3:5])) && !any(a$schedule$status_type_completed[3:5]) && a$schedule$home_score[2] == 102, "results on or after the date are blank, earlier ones kept")
ok(a$roster$team_id[a$roster$player_id == 1] == 1, "a move in that day's game is not known that morning")
f <- src; f$schedule$home_score[3:5] <- 0L; f$schedule$home_winner[3:5] <- FALSE; f$box$minutes[3] <- 1; f$box$team_id[3] <- 9; f$shots$v[2] <- 99
ok(identical(a, sr_inputs(f, d("2018-10-23"))), "changing that day's and later results changes no input")
ok(!identical(a, sr_inputs(f, d("2018-10-24"))), "the same change is seen the day after")

x <- sr_shift_code(c("CURRENT_SEASON     <- 2027", "TEST_SEASON        <- 2026", "  if (nzchar(env)) as.integer(env) else 2027L"), "config.R", 2019)
ok(identical(x, c("CURRENT_SEASON     <- 2019", "TEST_SEASON        <- 2018", "  if (nzchar(env)) as.integer(env) else 2019L")), "season constants move together")
ok(identical(sr_shift_code("weight = if_else(season >= 2025, 1.5, 1.0)", "roster_bottom_up_engine.R", 2019), "weight = if_else(season >= 2017, 1.5, 1.0)"), "the recent-season weight moves by the same number of years")
ok(inherits(try(sr_shift_code("nothing here", "config.R", 2019), silent = TRUE), "try-error"), "a file without the expected constants stops")
ok(inherits(try(sr_check_past(data.frame(game_date = d("2018-10-16")), d("2018-10-16"), "x"), silent = TRUE), "try-error"), "training rows from the season being forecast stop")
P <- data.frame(season = 2019L)
ok(inherits(try(sr_check_possessions(P, 2019), silent = TRUE), "try-error"), "possessions from the season being forecast stop")
ok(isTRUE(sr_check_possessions(P, 2019, timing_only = TRUE)), "unless the run is marked timing only")

# the names come from the projector itself, so a new column there fails here
pw <- paste(readLines("tools/project_week_predictions.R", warn = FALSE), collapse = " ")
comps <- unique(regmatches(pw, gregexpr('"(comp_[a-z_]+|sigma_game)"', pw))[[1]]); comps <- gsub('"', "", comps)
l <- sr_empty_log()
ok(length(comps) == 7 && nrow(l) == 0 && all(comps %in% names(l)), "the empty forecast log has every component column the projector fills")
l2 <- l; for (k in comps) l2[[k]] <- as.numeric(l2[[k]])
ok(identical(l, l2) && inherits(l$game_date, "Date") && inherits(l$resolved_timestamp, "POSIXct"), "its columns have the live types")

pp <- S; pp$status_type_completed[2] <- FALSE; pp$home_score[2] <- 0L
ok(identical(sr_regular(pp)$id, c(1L, 3L, 4L, 5L)), "a postponed game that was never played on that date is left out")
s20 <- transform(S[1:3, ], game_date = d(c("2019-10-22", "2020-03-11", "2020-07-30")))
ok(identical(sr_season_games(s20, 2020)$game_date, d(c("2019-10-22", "2020-03-11"))), "2019-20 stops at the March 2020 shutdown")
ok(identical(sr_season_games(s, 2019), s), "other seasons keep every game")
sc <- readLines("R/season_schedule.R", warn = FALSE); fe <- new.env(); eval(parse(text = sr_short_schedule(sc, 2021)), fe); le <- new.env(); eval(parse(text = sc), le)
rr <- expand.grid(h = 1:30, a = 1:30, k = 1:2); rr <- rr[rr$h != rr$a, ][1:1080, ]; ab <- sprintf("T%02d", 1:30); n <- 0:1079
rs <- data.frame(game_id = n, season_type = 2L, type_abbreviation = "STD", home_abbreviation = ab[n %% 30 + 1], away_abbreviation = ab[(n + 1 + n %/% 30 %% 29) %% 30 + 1], status_type_completed = FALSE, home_score = NA, away_score = NA)
ok(le$build_season_schedule(rs, ab)$status == "incomplete" && fe$build_season_schedule(rs, ab)$status == "ok" && nrow(fe$build_season_schedule(rs, ab)$schedule) == 1080, "a 72-game season uses its real schedule, not an invented one")
ok(fe$build_season_schedule(rs[1:900, ], ab)$status == "incomplete", "a shortened season with games missing is still refused")
ok(identical(sr_short_schedule(sc, 2019), sc) && identical(sr_short_schedule(sc, 2024), sc), "full seasons keep the live schedule rule")
bad <- tryCatch({ sr_short_schedule("nothing", 2021); FALSE }, error = function(e) TRUE); ok(bad, "stops if the live schedule rule is not found")
ok(identical(sr_profile_seasons(2019), 2016:2018) && identical(sr_profile_seasons(2024), 2016:2023) && identical(sr_profile_seasons(2025), 2017:2024), "team profiles use up to eight earlier seasons, as live does")
