# R/regular_season.R - regular-season payloads hold game_type "REG" only
# (NFL_analytics#506). Postseason games belong to postseason.json
# (export_postseason.R). The models still read every completed game; these
# helpers narrow what gets published.

regular_season_games <- function(sch) {
  if (nrow(sch) == 0) return(sch)
  if (!"game_type" %in% names(sch)) stop("Schedule has no game_type column; cannot tell regular-season games apart.")
  sch[!is.na(sch$game_type) & sch$game_type == "REG", , drop = FALSE]
}

# Keep the rows of any game_id-keyed table (projections, prediction log) that are
# regular-season games. Rows the schedule marks otherwise are removed. A row the
# schedule does not know is never removed silently: if its season is on the
# schedule it stops the stage; if the whole season is absent (an earlier season in
# the prediction log, once the schedule has moved on) it is kept, as published
# history, and logged.
regular_season_rows <- function(rows, sch) {
  if (is.null(rows) || nrow(rows) == 0) return(rows)
  reg_ids <- regular_season_games(sch)$game_id
  known <- rows$game_id %in% sch$game_id
  season <- suppressWarnings(as.integer(substr(as.character(rows$game_id), 1, 4)))
  earlier <- !known & !is.na(season) & !season %in% sch$season
  bad <- !known & !earlier
  if (any(bad)) {
    stop("Game ids not on the schedule, cannot tell whether they are regular-season: ",
         paste(rows$game_id[bad], collapse = ", "))
  }
  if (any(earlier)) {
    msg <- sprintf("%d row(s) from a season the schedule does not cover were kept unchecked: %s",
                   sum(earlier), paste(rows$game_id[earlier], collapse = ", "))
    if (exists("log_warn", mode = "function")) log_warn(msg, call = "regular_season_rows()") else warning(msg)
  }
  rows[rows$game_id %in% reg_ids | earlier, , drop = FALSE]
}

# Games played and points per team, regular season only. Points are NA for a team
# with no completed game.
regular_season_team_totals <- function(sch, season, teams) {
  reg <- regular_season_games(sch)
  reg <- reg[reg$season == season & !is.na(reg$home_score) & !is.na(reg$away_score), , drop = FALSE]
  team <- c(reg$home_team, reg$away_team)
  pf <- c(reg$home_score, reg$away_score)
  pa <- c(reg$away_score, reg$home_score)
  total <- function(x) as.integer(vapply(teams, function(t) {
    v <- x[team == t]
    if (length(v) == 0) NA_real_ else sum(v)
  }, numeric(1)))
  data.frame(
    team = teams,
    reg_games_played = as.integer(vapply(teams, function(t) sum(team == t), integer(1))),
    reg_points_for = total(pf),
    reg_points_against = total(pa),
    row.names = NULL,
    stringsAsFactors = FALSE
  )
}
