# ==============================================================================
# mlb_preseason_backtest.R — preseason Marcel and Bayes research backtests
#
# Answers: "if the Marcel and Empirical Bayes engines had been run before
# Opening Day, how well would they have called the season's games?"
#
#   1. Player ratings come only from the three seasons before the target
#      season (tools/fetch_backtest_inputs.R): Marcel uses 3 years, Bayes
#      pools the last one, each through the engine's own functions.
#   2. Players are assigned to the team whose active roster they were on for
#      the first game of the season (MLB Stats API, person_id = xMLBAMID).
#   3. Each team gets an offense rating (playing-time-weighted) and a pitching
#      rating (innings- or batters-faced-weighted).
#   4. A logistic regression turns the home-minus-away rating gaps into a home
#      win probability. Its coefficients (and intercept, i.e. home field) are
#      refit every day on games from earlier days only, so no weight is typed
#      in and no game informs its own forecast.
#
# Ratings are frozen at Opening Day: injuries, trades and call-ups during the
# season are not seen. That is the point of a preseason backtest, and the
# reason it is labelled preseason on the site.
# ==============================================================================

#' Team ratings from player ratings and an opening-day roster.
#'
#' @param rosters data.frame(team_id, person_id, position). Position "P" rows
#'   are rated from `pit`, every other row from `bat`; "TWP" rows use both.
#' @param bat data.frame with xMLBAMID, the rate column and the weight column.
#' @param pit Same for pitchers.
#' @param bat_rate,bat_weight,pit_rate,pit_weight Column names.
#' @return data.frame(team_id, offense, pitching, bat_players, bat_matched,
#'   pit_players, pit_matched). offense/pitching are NA for a team with no
#'   matched player of that kind.
preseason_team_ratings <- function(rosters, bat, pit, bat_rate, bat_weight, pit_rate, pit_weight) {
  r <- as.data.frame(rosters, stringsAsFactors = FALSE)
  pick <- function(players, ids, rate, weight) {
    m <- match(ids, as.integer(players$xMLBAMID))
    x <- as.numeric(players[[rate]])[m]
    w <- as.numeric(players[[weight]])[m]
    ok <- !is.na(x) & !is.na(w) & w > 0
    list(value = if (any(ok)) sum(x[ok] * w[ok]) / sum(w[ok]) else NA_real_,
         players = length(ids), matched = sum(ok))
  }
  teams <- sort(unique(as.integer(r$team_id)))
  out <- lapply(teams, function(t) {
    rt <- r[as.integer(r$team_id) == t, , drop = FALSE]
    pos <- as.character(rt$position)
    b <- pick(bat, as.integer(rt$person_id[pos != "P"]), bat_rate, bat_weight)
    p <- pick(pit, as.integer(rt$person_id[pos %in% c("P", "TWP")]), pit_rate, pit_weight)
    data.frame(team_id = t, offense = b$value, pitching = p$value,
               bat_players = b$players, bat_matched = b$matched,
               pit_players = p$players, pit_matched = p$matched)
  })
  do.call(rbind, out)
}

# walkforward_rating_logistic() lives in variant_comparison.R, next to the
# run-expectation walk-forward it mirrors.

#' Preseason Marcel and Bayes ratings for a season from prior-season data.
#'
#' @param season Target season.
#' @param bat_prior,pit_prior FanGraphs lines for season-3 .. season-1.
#' @param rosters Opening-day rosters.
#' @param park_lookup Park factor lookup for pool_batters()/pool_pitchers().
#' @return list(marcel = ratings, bayes = ratings), each from
#'   preseason_team_ratings(). Marcel: offense = projected OBP weighted by
#'   projected PA, pitching = minus projected ERA weighted by projected IP.
#'   Bayes: offense = pooled wOBA weighted by PA, pitching = minus pooled
#'   xFIP weighted by batters faced, both from season-1 only.
preseason_ratings <- function(season, bat_prior, pit_prior, rosters, park_lookup) {
  bat_prior <- as.data.frame(bat_prior)
  pit_prior <- as.data.frame(pit_prior)
  if (any(as.integer(bat_prior$season) >= season) || any(as.integer(pit_prior$season) >= season)) {
    stop("preseason_ratings: input holds lines from the target season or later.", call. = FALSE)
  }
  mb <- marcel_batters_from(bat_prior, season)
  mp <- marcel_pitchers_from(pit_prior, season)
  mp$neg_era <- -as.numeric(mp$proj_era)
  marcel <- preseason_team_ratings(rosters, mb, mp, "proj_obp", "proj_pa", "neg_era", "proj_ip")

  last <- season - 1L
  b1 <- bat_prior[as.integer(bat_prior$season) == last, , drop = FALSE]
  p1 <- pit_prior[as.integer(pit_prior$season) == last, , drop = FALSE]
  pb <- as.data.frame(pool_batters(b1, park_lookup, season = last))
  pp <- as.data.frame(pool_pitchers(p1, park_lookup, season = last))
  pb$xMLBAMID <- b1$xMLBAMID[match(pb$playerid, b1$playerid)]
  pp$xMLBAMID <- p1$xMLBAMID[match(pp$playerid, p1$playerid)]
  pp$neg_xfip <- -as.numeric(pp$xFIP_pooled)
  bayes <- preseason_team_ratings(rosters, pb, pp, "wOBA_pooled", "PA", "neg_xfip", "TBF")

  list(marcel = marcel, bayes = bayes)
}

#' Preseason ratings from the cached inputs of tools/fetch_backtest_inputs.R.
#'
#' Needs marcel_batters_from()/marcel_pitchers_from() (mlb_marcel_baseline.R)
#' and pool_batters()/pool_pitchers()/load_park_factors() (mlb_bayes_pooling.R)
#' in scope.
#'
#' @param season Target season.
#' @return preseason_ratings() output, or NULL (with a warning) when an input
#'   file is missing, so the export can carry on without these rows.
load_preseason_ratings <- function(season) {
  files <- c(
    bat = cache_path("stats_sync", sprintf("fg_batters_prior_%d.rds", season), create = FALSE),
    pit = cache_path("stats_sync", sprintf("fg_pitchers_prior_%d.rds", season), create = FALSE),
    ros = cache_path("stats_sync", sprintf("opening_day_rosters_%d.rds", season), create = FALSE)
  )
  missing <- files[!file.exists(files)]
  if (length(missing) > 0L) {
    warning(sprintf("Preseason backtest inputs missing (%s); run tools/fetch_backtest_inputs.R --season %d.",
                    paste(basename(missing), collapse = ", "), season), call. = FALSE)
    return(NULL)
  }
  preseason_ratings(
    season,
    readRDS(files[["bat"]]),
    readRDS(files[["pit"]]),
    readRDS(files[["ros"]]),
    load_park_factors(season = season - 1L)$lookup_3yr
  )
}
