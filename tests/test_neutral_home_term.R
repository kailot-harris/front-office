# ==============================================================================
# tests/test_neutral_home_term.R - no home term at a neutral site (NFL_analytics#498), and
# relocated clubs' games kept in the walk-forward table (NFL_analytics#488).
# Offline, synthetic games only.
#   1. which games are neutral (schedule flag plus the listed ids)
#   2. Elo: expected margin and rating update
#   3. ridge: fitted model and fallback formula
#   4. walk-forward table: neutral column, old team codes, loud skips
#   5. playoff-odds fallback probability
#   6. no other script adds a home term of its own
#   7. the Super Bowl
#   8. the live forecast of an upcoming game
#   9. the other ridge candidates of the model comparison
#  10. the whole live stage: schedule in, projected matchups out
#  11. the ops alert when the schedule cannot say which games are neutral
#  12. the scripts that re-derive constants
# Run: Rscript tests/test_neutral_home_term.R
# ==============================================================================
failures <- 0L
ok <- function(label, expr, detail = NULL) {
  cond <- tryCatch(expr, error = function(e) { detail <<- paste("error:", conditionMessage(e)); FALSE })
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("config.R")
source("tools/live_wp_model/margins.R")
lw_load_power_rating_fn()
source("tools/elo_model.R")
source("tools/ridge_massey_model.R")
source("tools/forecast_engine.R")
source("tools/backtest_common.R")
near <- function(a, b) isTRUE(all.equal(as.numeric(a), as.numeric(b), tolerance = 1e-9))

# ---- 1. neutral flag ------------------------------------------------------------------------
sch <- data.frame(game_id = c("2026_01_A_B", "2026_02_A_B", "2005_08_MIA_NO", "2026_03_A_B"),
                  location = c("Home", "Neutral", "Home", NA), stringsAsFactors = FALSE)
ok("NH-01 neutral = schedule says Neutral, or the game is on the list; unknown is not neutral",
   identical(neutral_site_flags(sch), c(FALSE, TRUE, TRUE, FALSE)))
ok("NH-02 a table with no location column gets no neutral games (finished studies keep their rule)",
   identical(neutral_site_flags(sch["game_id"]), rep(FALSE, 4)))
ok("NH-03 the list holds 20 different games in 2002-2012",
   length(unique(NEUTRAL_SITE_GAME_IDS)) == 20L && length(NEUTRAL_SITE_GAME_IDS) == 20L &&
     all(as.integer(substr(NEUTRAL_SITE_GAME_IDS, 1, 4)) %in% 2002:2012))
# The finished study's game list gives the stadium of every listed game.
hs <- read.csv("docs/research/home_advantage_study_games.csv", stringsAsFactors = FALSE)
away_from_home <- c("Memorial Stadium (Champaign)", "Giants Stadium", "Alamo Dome", "Tiger Stadium (LSU)", "Rogers Centre")
want <- hs$game_id[!hs$neutral & hs$stadium %in% away_from_home & !(hs$home_team %in% c("NYG", "NYJ"))]
ok("NH-04 the list is every game labelled Home that was played outside the club's home area",
   setequal(NEUTRAL_SITE_GAME_IDS, want))

# ---- 2. Elo ---------------------------------------------------------------------------------
no_fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
one_game <- function(location) data.frame(
  game_id = "2024_01_A_B", season = 2024L, week = 1L, gameday = as.Date("2024-09-08"), home_team = "B", away_team = "A",
  home_score = 27, away_score = 20, location = location, stringsAsFactors = FALSE)
elo_n <- run_elo_walkforward(one_game("Neutral"), no_fatigue, 20, return_final_state = TRUE)
elo_h <- run_elo_walkforward(one_game("Home"), no_fatigue, 20, return_final_state = TRUE)
ok("NH-05 two equal teams at a neutral site: expected margin 0 and win chance one half",
   near(elo_n$games$elo_margin_pts, 0) && near(elo_n$games$elo_prob_pure, 0.5) && near(elo_n$games$home_win_prob, 0.5),
   sprintf("margin %.2f, chance %.3f", elo_n$games$elo_margin_pts, elo_n$games$elo_prob_pure))
ok("NH-06 the rating update after a neutral game has no home term: 20 * log(8) * 0.5 points",
   near(elo_n$final_elo[["B"]] - 1500, 20 * log(8) * 0.5) && near(elo_n$final_elo[["A"]] - 1500, -20 * log(8) * 0.5),
   sprintf("moved %.4f", elo_n$final_elo[["B"]] - 1500))
ok("NH-07 a normal home game keeps the 48-point term: margin 1.92",
   near(elo_h$games$elo_margin_pts, 1.92) && near(elo_h$games$elo_prob_pure, 1 / (1 + 10^(-48 / 400))))
ok("NH-08 each game reports the home term it used",
   near(elo_n$games$elo_home_term, 0) && near(elo_h$games$elo_home_term, 48))

# ---- 3. ridge -------------------------------------------------------------------------------
set.seed(498)
mk <- function(season, n) data.frame(
  season = season, home_raw = rnorm(n, 0, 5), away_raw = rnorm(n, 0, 5), home_prior = rnorm(n, 0, 5),
  away_prior = rnorm(n, 0, 5), home_gp = sample(0:16, n, TRUE), away_gp = sample(0:16, n, TRUE))
tr <- mk(2023L, 300); tr$home_margin <- 3 + 0.8 * (tr$home_raw - tr$away_raw) + rnorm(300, 0, 4)
te <- mk(2024L, 4); te$home_margin <- 0
g <- rbind(tr, te); g$neutral <- FALSE
gn <- g; gn$neutral[c(301, 303)] <- TRUE
p_home <- suppressWarnings(predict_ridge_massey_walkforward(g))
p_neut <- suppressWarnings(predict_ridge_massey_walkforward(gn))
fit <- fit_ridge_massey(tr)
b0 <- as.numeric(as.matrix(coef(fit, s = "lambda.min"))["(Intercept)", 1])
ok("NH-09 a neutral game's ridge margin drops exactly the fitted home term",
   near(p_home[c(301, 303)] - p_neut[c(301, 303)], c(b0, b0)) && b0 > 1,
   sprintf("dropped %s, fitted term %.3f", paste(round(p_home[c(301, 303)] - p_neut[c(301, 303)], 3), collapse = "/"), b0))
ok("NH-10 every other game's ridge margin is unchanged", near(p_home[-c(301, 303)], p_neut[-c(301, 303)]))
ok("NH-11 with no neutral column the ridge margins are as before",
   near(suppressWarnings(predict_ridge_massey_walkforward(g[names(g) != "neutral"])), p_home))
f <- data.frame(home_raw = 4, away_raw = 4, home_prior = 1, away_prior = 1, home_gp = 5L, away_gp = 5L)
ok("NH-12 fallback formula: 1.93 at home, 0 at a neutral site, 1.93 with no neutral column",
   near(fallback_margin(cbind(f, neutral = FALSE)), 1.93) && near(fallback_margin(cbind(f, neutral = TRUE)), 0) &&
     near(fallback_margin(f), 1.93))
ok("NH-13 the live win-probability margin rebuild follows the same rule",
   near(lw_ridge_walkforward(gn)$margin, p_neut))

# ---- 4. walk-forward table ------------------------------------------------------------------
epa_rows <- expand.grid(team = c("LV", "KC", "DEN", "LAC"), wk = 1:3, stringsAsFactors = FALSE)
epa <- rbind(
  data.frame(team = epa_rows$team, season = 2014L, week = epa_rows$wk, game_date = as.Date("2014-09-07") + 7 * (epa_rows$wk - 1)),
  data.frame(team = epa_rows$team, season = 2015L, week = epa_rows$wk, game_date = as.Date("2015-09-13") + 7 * (epa_rows$wk - 1)))
epa$off_epa_per_play_roll <- seq_len(nrow(epa)) / 200
epa$def_epa_per_play_allowed_roll <- rev(seq_len(nrow(epa))) / 300
for (cn in SITUATIONAL_EPA_ROLL_COLS) epa[[cn]] <- 0
done <- data.frame(
  game_id = c("2015_02_KC_OAK", "2015_02_SD_DEN"), season = 2015L, week = 2L, gameday = as.Date("2015-09-20"),
  home_team = c("OAK", "DEN"), away_team = c("KC", "SD"), home_score = c(20, 17), away_score = c(10, 24),
  home_moneyline = NA_real_, away_moneyline = NA_real_, location = c("Neutral", "Home"), stringsAsFactors = FALSE)
bw <- function(d) suppressMessages(build_walkforward_games(epa, d, 2015L, 62))
w <- bw(done)
ok("NH-14 (#488) games of clubs under their old codes are kept", setequal(w$game_id, done$game_id),
   paste("kept", nrow(w), "of 2"))
new_codes <- done; new_codes$home_team[1] <- "LV"; new_codes$away_team[2] <- "LAC"
rating_cols <- c("home_raw", "away_raw", "home_prior", "away_prior", "home_gp", "away_gp")
ok("NH-15 (#488) an old code gets the same ratings as the club's current code",
   nrow(w) == 2L && isTRUE(all.equal(w[rating_cols], bw(new_codes)[rating_cols])))
ok("NH-16 (#488) the table keeps the schedule's own team codes, for later joins",
   identical(w$home_team, c("OAK", "DEN")) && identical(w$away_team, c("KC", "SD")))
ok("NH-17 the table carries the neutral flag", identical(w$neutral, c(TRUE, FALSE)))
bad <- done; bad$home_team[1] <- "XYZ"
msg <- tryCatch({ bw(bad); "no error" }, error = conditionMessage)
ok("NH-18 (#488) a team code with no ratings anywhere stops the build and is named", grepl("XYZ", msg), msg)
first_wk <- rbind(done, transform(done[1, ], game_id = "2014_01_KC_OAK", season = 2014L, week = 1L, gameday = as.Date("2014-09-07")))
said <- character(0)
w2 <- withCallingHandlers(build_walkforward_games(epa, first_wk, 2014:2015, 62),
                          message = function(m) { said <<- c(said, conditionMessage(m)); invokeRestart("muffleMessage") })
ok("NH-19 (#488) games before a team's first rating are left out and counted by season",
   nrow(w2) == 2L && any(grepl("2014", said) & grepl("1 game", said)), paste(said, collapse = " "))

# ---- 5. playoff-odds fallback ---------------------------------------------------------------
ok("NH-20 rating-difference win chance: 1.93 points at home, none at a neutral site",
   near(rating_diff_home_prob(0, FALSE), pnorm(1.93 / NFL_MARGIN_SIGMA)) && near(rating_diff_home_prob(0, TRUE), 0.5))

# ---- 6. one place for each home term --------------------------------------------------------
# A script that adds the constant itself would miss the neutral rule. Finished studies and
# derivation scripts are left alone; a new file needs a reason to join this list.
allowed <- c("tools/elo_model.R", "tools/ridge_massey_model.R", "tools/forecast_engine.R",
             "tools/momentum_measures_study.R", "tools/rolling_window_study.R",
             "tools/log_qb_change_forward.R", "tools/score_forward_log.R",
             "tools/home_advantage_study.R", "tools/kalman_state_space_model.R")
files <- c(list.files(".", "\\.R$"), list.files("tools", "\\.R$", recursive = TRUE, full.names = TRUE))
adds <- vapply(files, function(p) {
  code <- sub("#.*$", "", readLines(p, warn = FALSE))
  any(grepl("\\+ *(ELO_HCA_POINTS|NFL_HCA)\\b|\\* *ELO_HCA_POINTS\\b", code))
}, logical(1))
extra <- setdiff(files[adds], allowed)
ok("NH-21 no other script adds a home term of its own", length(extra) == 0L, paste(extra, collapse = ", "))

# ---- 7. the Super Bowl (owner decision 2026-12-27: always neutral) ---------------------------
sb <- data.frame(game_id = c("2020_21_KC_TB", "2020_20_BUF_KC"), game_type = c("SB", "CON"), location = "Home")
ok("NH-22 a Super Bowl is neutral even if the schedule calls it a home game; a conference final is not",
   identical(neutral_site_flags(sb), c(TRUE, FALSE)))

# ---- 8. the live forecast of an upcoming game -------------------------------------------------
source("team_ratings_engine.R")
set.seed(498)
past <- data.frame(season = rep(2021:2023, each = 60), home_raw = rnorm(180, 0, 5), away_raw = rnorm(180, 0, 5),
                   home_prior = rnorm(180, 0, 5), away_prior = rnorm(180, 0, 5),
                   home_gp = rep(0:9, 18), away_gp = rep(0:9, 18))
past$home_margin <- past$home_raw - past$away_raw + 2.5 + rnorm(180, 0, 8)
live_fit <- fit_ridge_massey(past)
fitted_term <- function(fit) as.matrix(coef(fit, s = "lambda.min"))["(Intercept)", 1]
live <- function(neutral, fit = live_fit, elo = c(1540, 1500))
  project_upcoming_game(neutral, past[1, ], rating_diff = 3, ridge_fit = fit, home_elo = elo[1], away_elo = elo[2], qb_shift = -1)$projected_margin
ok("NH-23 live forecast: a neutral game loses half of each half's home term",
   near(live(FALSE) - live(TRUE), 0.5 * fitted_term(live_fit) + 0.5 * ELO_HCA_POINTS / ELO_POINTS_PER_MARGIN_PT))
ok("NH-24 live forecast with no fit and no Elo: rating difference and quarterback shift, 1.93 only at home",
   near(live(FALSE, NULL, c(NA, NA)), 3 - 1 + 1.93) && near(live(TRUE, NULL, c(NA, NA)), 3 - 1))

# ---- 9. the other ridge candidates of the model comparison -------------------------------------
source("tools/qb_injury_features.R")
source("tools/ridge_situational_model.R")
source("tools/ridge_participation_model.R")
for (cn in c(SITUATIONAL_EPA_ROLL_COLS, PARTICIPATION_ROLL_COLS)) for (side in c("home_", "away_")) past[[paste0(side, cn)]] <- rnorm(180)
is_neutral <- seq_len(180) %% 10 == 0
last <- past$season == 2023
ok_drop <- function(id, what, predict_fn, fit_fn) {
  drop <- predict_fn(transform(past, neutral = FALSE)) - predict_fn(transform(past, neutral = is_neutral))
  ok(paste(id, what, "drops its fitted home term at neutral sites only"),
     near(drop[last], ifelse(is_neutral[last], fitted_term(fit_fn(past[!last, ])), 0)))
}
ok_drop("NH-25", "situational ridge", predict_ridge_situational_walkforward, fit_ridge_situational)
ok_drop("NH-26", "participation ridge", predict_ridge_participation_walkforward, fit_ridge_participation)

# ---- 10. the whole live stage ------------------------------------------------------------------
# run_team_ratings() on a synthetic schedule and 32 equal teams, in a temporary cache. Too few past
# games for a ridge fit or an Elo state, so each margin is just the home term: 1.93 or 0.
live_dir <- tempfile("neutral_live_"); dir.create(live_dir)
CACHE_EPA_METRICS <- file.path(live_dir, "epa.rds"); CACHE_SCHEDULES <- file.path(live_dir, "sch.rds")
CACHE_TEAM_RATINGS <- file.path(live_dir, "ratings.rds"); CACHE_PROJECTED_MATCHUPS <- file.path(live_dir, "matchups.rds")
CACHE_FATIGUE_METRICS <- file.path(live_dir, "fatigue.rds")
get_live_qb_backup_flags <- function(...) list()   # the real one downloads depth charts
clubs <- names(NFL_TEAMS)
live_epa <- expand.grid(team = clubs, season = CURRENT_SEASON - 1:0, stringsAsFactors = FALSE)
live_epa <- transform(live_epa, week = 1L, game_date = as.Date(paste0(season, "-09-10")), n_off_plays = 62, games_in_window = 1L,
                      off_epa_per_play_roll = 0, def_epa_per_play_allowed_roll = 0)
saveRDS(live_epa, CACHE_EPA_METRICS)
live_sch <- data.frame(
  game_id = c("played", "at_home", "abroad", "super_bowl"), season = CURRENT_SEASON, week = c(1L, 10L, 10L, 22L),
  game_type = c("REG", "REG", "REG", "SB"), gameday = paste0(CURRENT_SEASON, c("-09-10", "-11-15", "-11-15", "-12-31")),
  home_team = clubs[c(1, 1, 3, 5)], away_team = clubs[c(2, 2, 4, 6)], home_score = c(20, NA, NA, NA), away_score = c(10, NA, NA, NA),
  location = c("Home", "Home", "Neutral", "Home"), stringsAsFactors = FALSE)
run_live <- function(schedule) {
  unlink(CACHE_PROJECTED_MATCHUPS)
  saveRDS(schedule, CACHE_SCHEDULES)
  invisible(capture.output(done <- suppressWarnings(run_team_ratings())))
  list(done = done, games = if (file.exists(CACHE_PROJECTED_MATCHUPS)) readRDS(CACHE_PROJECTED_MATCHUPS))
}
lr <- run_live(live_sch)
ok("NH-27 live stage: the schedule's neutral game and the Super Bowl reach the forecast as neutral",
   isTRUE(lr$done) && identical(lr$games$game_id, live_sch$game_id[-1]) && identical(lr$games$neutral, c(FALSE, TRUE, TRUE)),
   paste(lr$games$neutral, collapse = "/"))
ok("NH-28 live stage: 1.93 points for the home game, 0 for the two neutral games",
   near(lr$games$projected_margin, c(1.93, 0, 0)), paste(lr$games$projected_margin, collapse = "/"))
lr0 <- run_live(live_sch[names(live_sch) != "location"])
ok("NH-29 live stage: a schedule without locations does not stop the run",
   isTRUE(lr0$done) && identical(lr0$games$neutral, c(FALSE, FALSE, FALSE)))

# ---- 11. the ops alert --------------------------------------------------------------------------
NOTIFY_OPS_LIBRARY_ONLY <- TRUE
local({ keep <- mget(ls(globalenv(), pattern = "^CACHE_"), envir = globalenv())
  source("notify_pipeline_ops.R", local = globalenv()); list2env(keep, globalenv()) })
CACHE_DIR <- live_dir; CACHE_INJURIES <- file.path(live_dir, "none.rds"); CACHE_PREDICTION_ACCURACY_LOG <- file.path(live_dir, "none.rds")
Sys.setenv(DISCORD_OPS_WEBHOOK_URL = "http://localhost/test")
posted <- NULL
POST <- function(url, body, ...) { posted <<- body; list(status_code = 204) }   # nothing leaves the machine
alert_for <- function(schedule) {
  posted <<- NULL
  saveRDS(schedule, CACHE_SCHEDULES)
  invisible(capture.output(run_notify_pipeline_ops("NFL")))
  text <- vapply(posted$embeds, function(e) paste(e$title, e$description), "")
  list(sent = length(text) > 0L, neutral = grep("neutral", text, value = TRUE))
}
a_ok <- alert_for(live_sch)
a_no <- alert_for(live_sch[names(live_sch) != "location"])
blank <- live_sch; blank$location[3] <- NA
a_na <- alert_for(blank)
ok("NH-30 ops alert: no location column is reported, a complete schedule is not",
   a_ok$sent && length(a_ok$neutral) == 0L && length(a_no$neutral) == 1L,
   sprintf("complete %d, no column %d", length(a_ok$neutral), length(a_no$neutral)))
ok("NH-31 ops alert: an upcoming game with a blank location is reported with its count",
   length(a_na$neutral) == 1L && grepl("1 of 3", a_na$neutral))
Sys.unsetenv("DISCORD_OPS_WEBHOOK_URL")
unlink(live_dir, recursive = TRUE)

# ---- 12. the scripts that re-derive constants ------------------------------------------------------
# tools/derive_qb_injury_penalty.R and tools/backtest_shrinkage_optimizer.R are covered by NH-21: they
# may only take the margin from fallback_margin() (NH-12).
source("tools/kalman_state_space_model.R")
km <- function(location) run_kalman_walkforward(one_game(location), return_final_state = TRUE)
kn <- km("Neutral"); kh <- km("Home")
gain <- KALMAN_INITIAL_VARIANCE / (2 * KALMAN_INITIAL_VARIANCE + KALMAN_OBSERVATION_VARIANCE)
ok("NH-32 state-space model: no home term at a neutral site, in the margin or in the update",
   near(kn$games$kalman_margin_pts, 0) && near(kn$games$home_win_prob, 0.5) && near(kn$final_mu[["B"]], gain * 7),
   sprintf("margin %.2f, moved %.4f", kn$games$kalman_margin_pts, kn$final_mu[["B"]]))
ok("NH-33 state-space model: a normal home game keeps 1.93",
   near(kh$games$kalman_margin_pts, 1.93) && near(kh$final_mu[["B"]], gain * (7 - 1.93)))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
