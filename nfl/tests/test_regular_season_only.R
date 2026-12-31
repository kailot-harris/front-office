# ==============================================================================
# tests/test_regular_season_only.R - regular-season payloads hold game_type "REG"
# only (NFL_analytics#506). Offline; synthetic schedule and caches in tempdir().
#   1. standings_projections.json and matchups_current_week.json from a real export
#      run whose schedule carries WC/DIV/CON/SB rows: 272 games, 18 weeks, 17 each
#   2. team totals written by run_team_ratings()
#   3. walk-forward grading (accuracy records and model diagnostics)
#   4. game-detail and weekly attribution files
#   5. the publish gate's week, game ids the schedule does not know, and seasons
#      it does not cover (NFL_analytics#509)
# Run: Rscript tests/test_regular_season_only.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages({ library(jsonlite); library(dplyr) })

tmp <- tempfile("nfl_reg_only_")
dir.create(file.path(tmp, "cache"), recursive = TRUE)
dir.create(file.path(tmp, "web", "public", "data"), recursive = TRUE)
old_proj <- Sys.getenv("NFL_PROJECT_DIR", unset = NA_character_)
Sys.setenv(NFL_PROJECT_DIR = tmp)
suppressPackageStartupMessages({ source("config.R"); source("export_web_datasets.R") })
if (is.na(old_proj)) Sys.unsetenv("NFL_PROJECT_DIR") else Sys.setenv(NFL_PROJECT_DIR = old_proj)
# WEB_DATA_DIR is relative to the working directory (the repo): point it at tmp so
# nothing is written over the committed JSON.
WEB_DATA_DIR <- file.path(tmp, "web", "public", "data")
WEB_GAMES_DIR <- file.path(WEB_DATA_DIR, "games")
WEB_ATTRIBUTION_DIR <- file.path(WEB_DATA_DIR, "week_attribution")
stopifnot(startsWith(CACHE_SCHEDULES, normalizePath(tmp, winslash = "/")))
source("R/atomic_write.R")

teams <- names(NFL_TEAMS)

# ---- schedule: 272 REG games over weeks 1..18, then WC/DIV/CON/SB ----
row <- function(week, type, away, home, gameday, away_score = NA_integer_, home_score = NA_integer_) {
  data.frame(season = CURRENT_SEASON, game_id = sprintf("%d_%02d_%s_%s", CURRENT_SEASON, week, away, home),
             game_type = type, week = week, gameday = as.character(gameday), gametime = "13:00",
             weekday = "Sunday", away_team = away, home_team = home, away_score = away_score,
             home_score = home_score, location = "Home", stadium = "Field",
             stringsAsFactors = FALSE)
}
circle <- teams
reg <- list()
for (wk in c(1:8, 10:18)) {
  # One week-8 game moves to week 9 so that all 18 weeks have games.
  for (i in 1:16) reg[[length(reg) + 1]] <- row(if (wk == 8 && i == 1) 9L else wk, "REG", circle[i], circle[33 - i],
                                                as.Date("2020-09-06") + 7 * wk, 10L, 20L)
  circle <- c(circle[1], circle[32], circle[2:31])
}
reg <- do.call(rbind, reg)
post <- rbind(
  row(19, "WC", teams[1], teams[2], "2021-01-10", 14L, 31L),
  row(20, "DIV", teams[3], teams[2], "2021-01-17"),
  row(21, "CON", teams[4], teams[2], "2021-01-24"),
  row(22, "SB", teams[5], teams[2], "2021-02-07")
)
sch <- rbind(reg, post)
stopifnot(nrow(reg) == 272L, length(unique(reg$week)) == 18L, all(table(c(reg$away_team, reg$home_team)) == 17L))

# ---- the caches sections 1-3 of the exporter read ----
upcoming <- post[is.na(post$home_score), ]
saveRDS(sch, CACHE_SCHEDULES)
saveRDS(data.frame(game_id = upcoming$game_id, season = upcoming$season, week = upcoming$week,
                   home_team = upcoming$home_team, away_team = upcoming$away_team, neutral = FALSE,
                   home_power_rating = 1, away_power_rating = 0, projected_margin = 1,
                   home_win_prob = 0.6, stringsAsFactors = FALSE), CACHE_PROJECTED_MATCHUPS)
totals <- function(col_score, col_team) tapply(reg[[col_score]], factor(reg[[col_team]], teams), sum, default = 0)
reg_pf <- as.integer(totals("home_score", "home_team") + totals("away_score", "away_team"))
reg_pa <- as.integer(totals("away_score", "home_team") + totals("home_score", "away_team"))
# games_played/points_* count postseason games too (the ratings model uses them);
# reg_* are what the payload must publish.
saveRDS(data.frame(team = teams, power_rating = seq_along(teams) / 10, prior_season_rating = 0,
                   off_epa_per_play_roll = 0, def_epa_per_play_allowed_roll = 0,
                   games_played = 18L, points_for = reg_pf + 100L, points_against = reg_pa + 100L,
                   reg_games_played = 17L, reg_points_for = reg_pf, reg_points_against = reg_pa,
                   stringsAsFactors = FALSE), CACHE_TEAM_RATINGS)
saveRDS(list(field = data.frame(team = teams, playoff_prob = 0.5, division_win_prob = 0.25, bye_prob = 0.1,
                                wins_p10 = 6, wins_p25 = 7, wins_p75 = 10, wins_p90 = 11)), CACHE_PLAYOFF_ODDS)
saveRDS(list(field = data.frame(team = teams, conference_championship_win_prob = 0.1,
                                super_bowl_win_prob = 0.05)), CACHE_PLAYOFF_SIMULATION)

# The later sections need caches this test does not build; the export stops there.
run_err <- tryCatch({ invisible(capture.output(run_export_web_datasets())); "" }, error = conditionMessage)
read_out <- function(f) {
  p <- file.path(WEB_DATA_DIR, f)
  if (!file.exists(p)) stop(f, " was not written: ", run_err)
  fromJSON(p)
}

cat("--- matchups_current_week.json ---\n")
m <- read_out("matchups_current_week.json")
ids <- m$matchups$game_id
ok("272 games, total_games agrees", length(ids) == 272L && m$total_games == 272L,
   sprintf("rows=%d total_games=%d", length(ids), m$total_games))
ok("no postseason game", !any(post$game_id %in% ids), paste(intersect(post$game_id, ids), collapse = ", "))
ok("available_weeks is 1..18", identical(as.integer(m$available_weeks), 1:18),
   paste(m$available_weeks, collapse = " "))
ok("active_week stays at 18 once the regular season is over", m$active_week == 18L, as.character(m$active_week))

cat("--- standings_projections.json ---\n")
s <- read_out("standings_projections.json")$teams
s <- s[match(teams, s$team), ]
ok("every team has 17 games in both counts",
   all(s$games_played == 17L) && all(s$schedule_games_completed == 17L),
   sprintf("games_played max=%d", max(s$games_played)))
ok("points are regular-season points", identical(as.integer(s$points_for), reg_pf) &&
     identical(as.integer(s$points_against), reg_pa))
ok("projected wins add nothing for postseason games", sum(s$projected_wins) == 272,
   sprintf("sum=%.1f", sum(s$projected_wins)))

cat("--- team totals from the schedule ---\n")
tt <- if (exists("regular_season_team_totals")) regular_season_team_totals(sch, CURRENT_SEASON, teams) else NULL
ok("team totals count REG games only",
   !is.null(tt) && all(tt$reg_games_played == 17L) && identical(as.integer(tt$reg_points_for), reg_pf))

cat("--- walk-forward grading ---\n")
e <- new.env(parent = globalenv())
sys.source("tools/backtest_common.R", envir = e)
# Stub the model steps: only which games reach the graded rows is under test.
e$build_walkforward_games <- function(epa, completed, ...) completed[, c("game_id", "season", "week", "home_team", "away_team")]
e$get_qb_starter_table_weekly_only <- function(...) NULL
e$compute_qb_backup_flags <- function(...) data.frame(season = integer(), week = integer(), team = character(), qb_backup_started = logical())
e$run_elo_walkforward <- function(x, ...) data.frame(game_id = x$game_id, elo_margin_pts = 1, fatigue_adj = 0)
e$predict_ridge_massey_walkforward <- function(x, ...) list(margin = rep(1, nrow(x)), used_fallback = rep(FALSE, nrow(x)))
e$compute_game_forecast <- function(ridge_margin, ...) list(projected_margin = ridge_margin, home_win_prob = rep(0.6, length(ridge_margin)))
e$summarise_graded_games <- function(games) list(per_game = games)
graded <- e$grade_walkforward_games(data.frame(n_off_plays = 65), sch, NULL, CURRENT_SEASON)$per_game
ok("grades the 272 REG games, not the final Wild Card game",
   nrow(graded) == 272L && !any(post$game_id %in% graded$game_id), sprintf("rows=%d", nrow(graded)))

cat("--- game detail files ---\n")
source("tools/game_details_builder.R")
games_dir <- file.path(tmp, "games")
one_reg <- reg[reg$week == 18, ][1, ]
played <- rbind(one_reg, post[!is.na(post$home_score), ])
invisible(capture.output(build_game_details(out_dir = games_dir, sched_df_override = rbind(one_reg, post),
                                            ts_df_override = data.frame(game_id = played$game_id, team = played$home_team),
                                            matchups_path = file.path(WEB_DATA_DIR, "matchups_current_week.json"))))
files <- list.files(games_dir)
ok("the REG game gets a detail file", paste0(one_reg$game_id, ".json") %in% files)
ok("no postseason game gets one", !any(paste0(post$game_id, ".json") %in% files), paste(files, collapse = ", "))

cat("\n--- publish gate, assertion B ---\n")
# The gate re-derives active_week from the schedule. It has to use the same rows as
# the exporter, or it blocks every publish once postseason games are scheduled.
pw <- new.env()
pw$CURRENT_SEASON <- CURRENT_SEASON
for (e in parse("tools/publish_web.R")) {
  if (is.call(e) && identical(e[[1]], as.name("<-")) && identical(e[[2]], as.name(".compute_active_week_from_schedules"))) eval(e, pw)
}
gate_sched <- rbind(one_reg, post)
gate_sched$gameday <- as.character(Sys.Date() + ifelse(gate_sched$game_type == "REG", -3L, 7L))
gate_path <- tempfile(fileext = ".rds")
saveRDS(gate_sched, gate_path)
ok("expects the last regular-season week while postseason games are ahead",
   identical(pw$.compute_active_week_from_schedules(gate_path), 18L),
   pw$.compute_active_week_from_schedules(gate_path))

cat("--- rows the schedule does not know ---\n")
warned <- character()
log_warn <- function(msg, ...) warned <<- c(warned, msg)
unknown_now <- tryCatch({ regular_season_rows(data.frame(game_id = c(one_reg$game_id, "2026_05_XXX_YYY")), sch); "" },
                        error = conditionMessage)
ok("an unknown game_id in a season on the schedule stops, naming it",
   grepl("2026_05_XXX_YYY", unknown_now, fixed = TRUE), unknown_now)
# A season the schedule does not cover is classified from the game id
# (NFL_analytics#509). 2021 on: regular season is weeks 1..18; 1999-2020: 1..17.
uncovered <- function(ids) regular_season_rows(data.frame(game_id = ids), sch)$game_id
# Every season in the ids below is before the fixture schedule's, so none is covered.
stopifnot(all(sch$season == CURRENT_SEASON), CURRENT_SEASON > 2025L)
reg_2025 <- c("2025_01_AAA_BBB", "2025_18_AAA_BBB")
post_2025 <- sprintf("2025_%d_AAA_BBB", 19:22)
got <- uncovered(c(reg_2025, post_2025, one_reg$game_id, post$game_id[1]))
ok("18-week season: prior regular-season rows count, prior postseason rows do not",
   identical(got, c(reg_2025, one_reg$game_id)), paste(got, collapse = " "))
reg_2020 <- c("2020_01_AAA_BBB", "2020_17_AAA_BBB")
got <- uncovered(c(reg_2020, sprintf("2020_%d_AAA_BBB", 18:21)))
ok("17-week season: week 18 on is not counted", identical(got, reg_2020), paste(got, collapse = " "))
got <- uncovered(c("2021_18_AAA_BBB", "1999_17_AAA_BBB", "1999_18_AAA_BBB"))
ok("the season length changes at 2021", identical(got, c("2021_18_AAA_BBB", "1999_17_AAA_BBB")),
   paste(got, collapse = " "))
unclassifiable <- c("1998_01_AAA_BBB", "2025_00_AAA_BBB", "2025_XX_AAA_BBB", "2025_05", "2025_005_AAA_BBB")
warned <- character()
got <- uncovered(c(unclassifiable, reg_2025[1]))
ok("a row that cannot be classified is not counted", identical(got, reg_2025[1]), paste(got, collapse = " "))
ok("and is logged with its id",
   length(warned) == 1L && grepl("could not be classified", warned) &&
     all(vapply(unclassifiable, grepl, logical(1), x = warned, fixed = TRUE)),
   paste(warned, collapse = " | "))

# The team page applies the same rule in TypeScript (web/lib/regularSeasonById.ts,
# NFL_analytics#525); both suites read one fixture, so a change to either rule shows.
shared <- fromJSON("tests/fixtures/regular_season_ids.json")$cases
got <- regular_season_by_id(shared$id)
differs <- !mapply(identical, as.logical(got), as.logical(shared$regular))
ok("regular_season_by_id() agrees with the fixture shared with TypeScript",
   nrow(shared) > 0 && !any(differs), paste(shQuote(shared$id[differs]), collapse = " "))

cat("--- team ratings stage ---\n")
# The real stage on a fixture, so a broken team-totals join fails here and not at 04:15.
Sys.setenv(NFL_PROJECT_DIR = tmp)
suppressPackageStartupMessages(source("team_ratings_engine.R"))
if (is.na(old_proj)) Sys.unsetenv("NFL_PROJECT_DIR") else Sys.setenv(NFL_PROJECT_DIR = old_proj)
stopifnot(startsWith(CACHE_TEAM_RATINGS, normalizePath(tmp, winslash = "/")))
epa <- do.call(rbind, lapply(c(CURRENT_SEASON - 1L, CURRENT_SEASON), function(y) {
  data.frame(team = teams, season = y, week = 18L, game_date = paste0(y, "-12-01"),
             off_epa_per_play_roll = seq_along(teams) / 100, def_epa_per_play_allowed_roll = 0,
             games_in_window = 8L, n_off_plays = 65)
}))
saveRDS(epa, CACHE_EPA_METRICS)
saveRDS(sch, CACHE_SCHEDULES)
unlink(CACHE_TEAM_RATINGS)
invisible(capture.output(run_team_ratings()))
r <- if (file.exists(CACHE_TEAM_RATINGS)) readRDS(CACHE_TEAM_RATINGS) else NULL
r <- r[match(teams, r$team), ]
ok("run_team_ratings() saves regular-season totals beside the model's counts",
   !is.null(r) && all(r$reg_games_played == 17L) && identical(as.integer(r$reg_points_for), reg_pf) &&
     identical(as.integer(r$reg_points_against), reg_pa) && max(r$games_played) == 18L)

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
