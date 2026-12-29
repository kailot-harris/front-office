# R/regular_season.R - regular-season payloads hold game_type "REG" only
# (NFL_analytics#506). Postseason games belong to postseason.json
# (export_postseason.R). The models still read every completed game; these
# helpers narrow what gets published.

regular_season_games <- function(sch) {
  if (nrow(sch) == 0) return(sch)
  if (!"game_type" %in% names(sch)) stop("Schedule has no game_type column; cannot tell regular-season games apart.")
  sch[!is.na(sch$game_type) & sch$game_type == "REG", , drop = FALSE]
}

# Is a game regular season, judged from its nflverse id alone (YYYY_WW_AWAY_HOME)?
# NA when the id does not say. Regular-season weeks are 1..17 for 1999-2020 and
# 1..18 from 2021; the postseason follows (four weeks). These are past seasons'
# lengths, so they are written here and not read from NFL_SEASON_GAMES, which is
# the current season's. Verified on nflverse schedules, 1999-2026 (NFL_analytics#509).
# A later, longer season would lose its extra weeks here, never gain a postseason game.
regular_season_by_id <- function(game_id) {
  id <- as.character(game_id)
  ok <- grepl("^[0-9]{4}_[0-9]{2}_[A-Z]{2,3}_[A-Z]{2,3}$", id)
  season <- week <- rep(NA_integer_, length(id))
  season[ok] <- as.integer(substr(id[ok], 1, 4))
  week[ok] <- as.integer(substr(id[ok], 6, 7))
  ok <- ok & !is.na(season) & season >= 1999L & week >= 1L
  ifelse(ok, week <= ifelse(season >= 2021L, 18L, 17L), NA)
}

# Keep the rows of any game_id-keyed table (projections, prediction log) that are
# regular-season games. Rows the schedule marks otherwise are removed. A row the
# schedule does not know is never removed silently: if its season is on the
# schedule it stops the stage. Rule when the whole season is absent (an earlier
# season in the prediction log, once the schedule has moved on): the row counts
# only if regular_season_by_id() says it is regular season; a row it cannot
# classify is not counted, and is logged.
regular_season_rows <- function(rows, sch) {
  if (is.null(rows) || nrow(rows) == 0) return(rows)
  reg_ids <- regular_season_games(sch)$game_id
  known <- rows$game_id %in% sch$game_id
  season <- suppressWarnings(as.integer(substr(as.character(rows$game_id), 1, 4)))
  uncovered <- !known & !is.na(season) & !season %in% sch$season
  bad <- !known & !uncovered
  if (any(bad)) {
    stop("Game ids not on the schedule, cannot tell whether they are regular-season: ",
         paste(rows$game_id[bad], collapse = ", "))
  }
  by_id <- regular_season_by_id(rows$game_id)
  unclassified <- uncovered & is.na(by_id)
  if (any(unclassified)) {
    msg <- sprintf("%d row(s) from a season the schedule does not cover could not be classified and are not counted: %s",
                   sum(unclassified), paste(rows$game_id[unclassified], collapse = ", "))
    if (exists("log_warn", mode = "function")) log_warn(msg, call = "regular_season_rows()") else warning(msg)
  }
  rows[rows$game_id %in% reg_ids | (uncovered & by_id %in% TRUE), , drop = FALSE]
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
