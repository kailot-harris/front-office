# Helpers for rebuilding a past season's forecasts (NBA_analytics#637, step 1). Research only; nothing is scored.
# Seasons are named by the year they end. Needs tools/matching_check_lib.R.
SR_LIVE_SEASON <- 2027L

# Regular-season games that were played; a postponed game keeps only its make-up date.
sr_regular <- function(s) {
  s <- s[s$status_type_completed %in% TRUE & s$season_type %in% 2 & s$home_id %in% 1:30 & s$away_id %in% 1:30, , drop = FALSE]
  s[order(as.Date(s$game_date), s$game_id), , drop = FALSE]
}

# One rating run per row: every game day, and the first day of every week that has games.
sr_dates <- function(s) {
  g <- as.Date(s$game_date); start <- min(g); wk <- function(x) as.integer(floor(as.numeric(x - start) / 7) + 1)
  first <- start + 7 * (sort(unique(wk(g))) - 1)
  x <- sort(unique(c(g, first)))
  data.frame(date = x, week = wk(x), weekly = x %in% first)
}

# Everything that depends on the forecast date, from what was known that morning.
sr_inputs <- function(src, D) {
  s <- src$schedule; late <- as.Date(s$game_date) >= D
  s$status_type_completed[late] <- FALSE
  for (k in c("home_score", "away_score", "home_winner", "away_winner")) s[[k]][late] <- NA
  before <- function(x) x[as.Date(x$game_date) < D, , drop = FALSE]
  list(schedule = s, box = before(src$box), shots = rbind(before(src$shots_prev), before(src$shots)),
       roster = mc_games_only_roster(src$box, src$prev, D, src$cold_until, src$last_season, src$regular_minutes))
}

# Moves the live code's fixed season numbers back; the formulas stay as they are.
sr_shift_code <- function(lines, file, season) {
  rx <- switch(file,
    config.R = c("^(TEST_SEASON +<- |CURRENT_SEASON +<- |SIMULATION_SEASON +<- |ALL_SEASONS +<- 2019:|.*as\\.integer\\(env\\) else )(20\\d\\d)"),
    roster_bottom_up_engine.R = "^(.*season >= )(20\\d\\d)", stop("no season rule for ", file))
  hit <- grep(rx, lines, perl = TRUE)
  if (!length(hit)) stop("no season constant found in ", file)
  for (i in hit) {
    y <- as.integer(sub(paste0(rx, ".*$"), "\\2", lines[i], perl = TRUE))
    lines[i] <- sub(rx, paste0("\\1", y - SR_LIVE_SEASON + as.integer(season)), lines[i], perl = TRUE)
  }
  lines
}

sr_check_past <- function(x, opener, what) {
  if (!nrow(x) || anyNA(x$game_date) || max(as.Date(x$game_date)) >= opener) stop(what, " must hold only games before ", opener)
  TRUE
}

sr_check_possessions <- function(p, season, timing_only = FALSE) {
  if (!timing_only && !identical(unique(as.integer(p$season)), as.integer(season) - 1L)) stop("possessions must be from the season before ", season)
  TRUE
}

# A forecast log with no rows but every live column: the projector fills columns in place.
sr_empty_log <- function() {
  n <- numeric(); ch <- character(); ts <- as.POSIXct(character())
  data.frame(game_id = ch, game_date = as.Date(ch), season = integer(), home_team = ch, away_team = ch, prediction_timestamp = ts,
             predicted_home_win_prob = n, .pred_Win = n, predicted_winner = ch, predicted_margin = n, target_home_win = ch, actual_winner = ch,
             correct = logical(), brier_component = n, log_loss_component = n, status = ch, resolved_timestamp = ts, log_source = ch,
             comp_bottom_up = n, comp_rapm = n, comp_shot_fatigue = n, comp_embeddings = n, comp_home_court = n, comp_schedule = n, sigma_game = n,
             stringsAsFactors = FALSE)
}

# 2019-20 ends with the last game day before the shutdown (the plan drops the bubble).
sr_season_games <- function(s, season) if (season == 2020) s[as.Date(s$game_date) <= as.Date("2020-03-11"), ] else s

# The live simulator swaps in an invented schedule when a team has under 80 games. In the two shortened
# seasons it must accept the real one: least games in the league and least per team, from the season itself.
SR_SHORT <- list("2020" = c(games = 971L, team = 63L), "2021" = c(games = 1080L, team = 72L))
sr_short_schedule <- function(lines, season) {
  m <- SR_SHORT[[as.character(season)]]; if (is.null(m)) return(lines)
  i <- grep("nrow(real_df) < 1200L * n_teams / 30L || any(per_team < games_per_team - 2L)", lines, fixed = TRUE)
  if (length(i) != 1) stop("live schedule rule not found")
  lines[i] <- sprintf("  if (nrow(real_df) < %dL || any(per_team < %dL)) {", m[["games"]], m[["team"]]); lines
}

# Live team profiles learn from eight earlier seasons; schedules on file start in 2015-16.
sr_profile_seasons <- function(season) max(2016L, as.integer(season) - 8L):(as.integer(season) - 1L)
