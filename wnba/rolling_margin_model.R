# ==============================================================================
# rolling_margin_model.R
#
# The pre-game rolling-margin win-probability model, as a pure function.
#
# It was written inline in tools/build_calibration_cache.R (P3b) and moved here
# unchanged so a second consumer, build_forecast_ledger.R, can reconstruct the
# same backtest forecasts without restating the formula. Read that script's
# header for why the model exists and what it is not (it is not the tuned
# Random Forest from WNBA_Analysis_Project.Rmd).
#
# For every game, each team's PRE-GAME rolling margin is the mean of its own
# prior `window_size` point margins in the same season (reset at each season
# boundary, config.R's OFFSEASON_METHOD == "reset"), using ONLY games strictly
# before the game being predicted. Then
#   predicted_margin = (home_roll - away_roll) + hca
#   .pred_Win        = pnorm(predicted_margin / sigma), clamped to [1e-4, 1 - 1e-4]
# A game is dropped when either side has no prior game that season.
#
# Usage: source("rolling_margin_model.R"); rolling_margin_game_predictions(box)
# Defining functions only; nothing runs on source().
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
})

#' Pre-game rolling-margin predictions, one row per game, home perspective.
#'
#' @param box Team box-score rows (data/box_scores_cache.rds shape): game_id, season,
#'   game_date, team_short_display_name, opponent_team_short_display_name,
#'   team_home_away, team_score, opponent_team_score, team_winner.
#' @return data frame: game_id, season, game_date, home_team, away_team, .pred_Win,
#'   target_home_win ("Win"/"Loss").
rolling_margin_game_predictions <- function(box,
                                            window_size = ROLLING_WINDOW_SIZE,
                                            sigma = WNBA_MARGIN_SIGMA,
                                            hca = WNBA_HCA) {
  box <- box %>%
    mutate(game_date = as.Date(game_date)) %>%
    arrange(season, game_date, game_id)

  # Long team-game table: one row per team per game, with that team's own margin
  # (its perspective, regardless of home/away), used to build each team's
  # PRE-GAME rolling mean margin within a season (reset each season boundary).
  team_games <- box %>%
    transmute(
      game_id, season, game_date,
      team = team_short_display_name,
      opponent = opponent_team_short_display_name,
      home_away = team_home_away,
      margin = team_score - opponent_team_score,
      team_winner
    ) %>%
    arrange(team, season, game_date, game_id) %>%
    group_by(team, season) %>%
    mutate(
      # Pre-game rolling mean of this team's own last window_size margins,
      # strictly excluding the current game (lag by 1 before the rolling window).
      roll_margin = {
        lagged <- lag(margin)
        sapply(seq_along(lagged), function(i) {
          lo <- max(1, i - window_size)
          window_vals <- lagged[lo:i]
          if (i <= 1 || all(is.na(window_vals))) NA_real_ else mean(window_vals, na.rm = TRUE)
        })
      }
    ) %>%
    ungroup()

  # Rebuild one row per game from the HOME team's perspective, joining in both
  # teams' pre-game rolling margins (no look-ahead: roll_margin at row i used
  # only lag()'d prior games).
  home_rows <- team_games %>% filter(home_away == "home") %>%
    select(game_id, season, game_date, home_team = team, away_team = opponent,
           home_roll = roll_margin, team_winner)
  away_rows <- team_games %>% filter(home_away == "away") %>%
    select(game_id, away_roll = roll_margin)

  home_rows %>%
    inner_join(away_rows, by = "game_id") %>%
    filter(!is.na(home_roll), !is.na(away_roll)) %>%
    mutate(
      predicted_margin = (home_roll - away_roll) + hca,
      .pred_Win = pmin(pmax(pnorm(predicted_margin / sigma), 1e-4), 1 - 1e-4),
      target_home_win = if_else(team_winner == TRUE, "Win", "Loss")
    ) %>%
    select(game_id, season, game_date, home_team, away_team, .pred_Win, target_home_win)
}
