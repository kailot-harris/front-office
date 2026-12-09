# ==============================================================================
# R/team_clutch.R - team clutch exposure for the Momentum Board (front-office#326, MB-2)
#
# Pure functions over the board's team-game panel (build_momentum_dataset.R), which
# already carries per-game team clutch columns from build_clutch_dataset.R's clutch
# filter (4th quarter or overtime, 5:00 or less left, pre-play margin 5 or less):
#   clutch_game, clutch_pts, clutch_opp_pts, clutch_poss (shared game estimate),
#   clutch_poss_for, clutch_poss_against (each side's own estimate), win, pbp_available.
#
# Per team, for the last 5 / 10 / 18 games and the season:
#   clutch_games / games_played = clutch_exposure_rate (a clutch game reaches the
#     clutch state at any point); clutch_wins, clutch_losses (results of those games);
#   clutch_possessions_for / _against; clutch_net_rtg = 100 * (clutch points -
#     clutch points allowed) / shared clutch possessions (the board's existing
#     clutch net rating), with a 95% interval (below).
#   Season only: clutch_win_pct_yoy_delta, rebased to league average.
#
# INTERVAL: normal approximation with a league-calibrated per-possession variance.
#   Over the season's clutch team-games, s^2 = sum_g (x_g - R n_g)^2 / sum_g n_g, with
#   x_g the team's clutch point margin in game g, n_g that game's clutch possessions
#   and R = sum x / sum n (0 by symmetry). For a team with N clutch possessions,
#   SE(net rating) = 100 * s / sqrt(N); interval = net +/- 1.96 SE (95%).
#
# REBASING (year-over-year): (team - league, this season) - (team - league, last
#   season). League values are computed from the data (pooled clutch wins over pooled
#   clutch games, every team), never hard-coded, and published.
#
# RANKS: only clutch_exposure_rate and the clutch record (win %) are ranked, and only
#   among teams with a full window. Clutch net rating is never ranked.
# ==============================================================================

if (!exists("%||%", mode = "function")) {
  `%||%` <- function(a, b) if (is.null(a) || (length(a) == 1L && is.na(a))) b else a
}

TEAM_CLUTCH_INTERVAL_LEVEL <- 0.95
TEAM_CLUTCH_INTERVAL_Z <- 1.96
TEAM_CLUTCH_NOT_DISTINGUISHABLE <- "not distinguishable from even"

# Per-possession sd of the clutch point margin, from league clutch team-games.
clutch_margin_sd_per_possession <- function(margin, poss) {
  ok <- !is.na(margin) & !is.na(poss) & poss > 0
  if (sum(ok) < 2L) return(NA_real_)
  x <- margin[ok]; n <- poss[ok]
  r <- sum(x) / sum(n)
  sqrt(sum((x - r * n)^2) / sum(n))
}

# Net rating and its interval from summed clutch points and shared possessions.
clutch_net_interval <- function(pts, opp_pts, poss, sd_pp, z = TEAM_CLUTCH_INTERVAL_Z) {
  if (is.na(poss) || poss <= 0 || is.na(sd_pp)) {
    return(list(net = NA_real_, low = NA_real_, high = NA_real_, se = NA_real_))
  }
  net <- 100 * (pts - opp_pts) / poss
  se <- 100 * sd_pp / sqrt(poss)
  list(net = net, low = net - z * se, high = net + z * se, se = se)
}

# League value: pooled clutch wins over pooled clutch games across every team.
league_clutch_win_pct <- function(clutch_wins, clutch_games) {
  g <- sum(clutch_games, na.rm = TRUE)
  if (g <= 0) return(NA_real_)
  sum(clutch_wins, na.rm = TRUE) / g
}

# The rebasing rule: (team - league, this season) - (team - league, last season).
rebased_yoy_delta <- function(team_now, league_now, team_prev, league_prev) {
  (team_now - league_now) - (team_prev - league_prev)
}

# Season clutch record per team from a team-game panel (any season).
team_clutch_season_record <- function(p) {
  teams <- sort(unique(p$team))
  out <- lapply(teams, function(t) {
    g <- p[p$team == t, , drop = FALSE]
    complete <- !any(is.na(g$clutch_game))
    cg <- g[g$clutch_game %in% TRUE, , drop = FALSE]
    data.frame(team = t, games = nrow(g), complete = complete,
               games_missing_pbp = sum(is.na(g$clutch_game)),
               clutch_games = if (complete) nrow(cg) else NA_integer_,
               clutch_wins = if (complete) sum(cg$win) else NA_integer_,
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, out)
  out$clutch_win_pct <- ifelse(!is.na(out$clutch_games) & out$clutch_games > 0,
                               out$clutch_wins / out$clutch_games, NA_real_)
  out
}

# Year-over-year delta per team, league values computed from the two panels' records.
team_clutch_yoy <- function(rec_now, rec_prev) {
  lg_now <- league_clutch_win_pct(rec_now$clutch_wins[rec_now$complete], rec_now$clutch_games[rec_now$complete])
  lg_prev <- league_clutch_win_pct(rec_prev$clutch_wins[rec_prev$complete], rec_prev$clutch_games[rec_prev$complete])
  m <- match(rec_now$team, rec_prev$team)
  prev_pct <- rec_prev$clutch_win_pct[m]
  delta <- rebased_yoy_delta(rec_now$clutch_win_pct, lg_now, prev_pct, lg_prev)
  miss_now <- rec_now$games_missing_pbp
  miss_prev <- rec_prev$games_missing_pbp[m]
  reason <- ifelse(miss_now > 0, sprintf("play-by-play missing for %d of %d games this season", miss_now, rec_now$games),
            ifelse(is.na(rec_now$clutch_win_pct), "no clutch games this season",
            ifelse(is.na(m), "team not found in last season's data",
            ifelse(!is.na(miss_prev) & miss_prev > 0,
                   sprintf("play-by-play missing for %d of %d games last season, so last season's clutch record is not known", miss_prev, rec_prev$games[m]),
            ifelse(is.na(prev_pct), "no clutch games last season", NA_character_)))))
  list(league_now = lg_now, league_prev = lg_prev,
       rows = data.frame(team = rec_now$team, clutch_win_pct_last_season = prev_pct,
                         clutch_games_last_season = rec_prev$clutch_games[m],
                         delta = delta, null_reason = reason, stringsAsFactors = FALSE))
}

# Rank among eligible teams, 1 = highest, ties share the lower rank.
rank_desc_eligible <- function(value, eligible) {
  out <- rep(NA_integer_, length(value))
  ok <- eligible & !is.na(value)
  if (any(ok)) out[ok] <- as.integer(rank(-value[ok], ties.method = "min"))
  out
}

# One window's summary for every team. `w` = number of most recent games, or NA for
# the season. Returns a data.frame (one row per team) before ranking.
team_clutch_window_frame <- function(p, w, sd_pp) {
  teams <- sort(unique(p$team))
  rows <- lapply(teams, function(t) {
    tg <- p[p$team == t, , drop = FALSE]
    tg <- tg[order(tg$game_date, tg$game_id), , drop = FALSE]
    g <- if (is.na(w)) tg else utils::tail(tg, w)
    full <- is.na(w) || nrow(tg) >= w
    missing_pbp <- any(is.na(g$clutch_game))
    cg <- g[g$clutch_game %in% TRUE, , drop = FALSE]
    pts <- sum(cg$clutch_pts); opp <- sum(cg$clutch_opp_pts); poss <- sum(cg$clutch_poss)
    ci <- if (missing_pbp) clutch_net_interval(NA, NA, NA, NA) else clutch_net_interval(pts, opp, poss, sd_pp)
    data.frame(
      team = t, games_played = nrow(g), ranked = full, complete = !missing_pbp,
      clutch_games = if (missing_pbp) NA_integer_ else nrow(cg),
      clutch_wins = if (missing_pbp) NA_integer_ else as.integer(sum(cg$win)),
      clutch_losses = if (missing_pbp) NA_integer_ else as.integer(sum(!cg$win)),
      clutch_points_for = if (missing_pbp) NA_real_ else pts,
      clutch_points_against = if (missing_pbp) NA_real_ else opp,
      clutch_possessions_for = if (missing_pbp) NA_real_ else sum(cg$clutch_poss_for),
      clutch_possessions_against = if (missing_pbp) NA_real_ else sum(cg$clutch_poss_against),
      clutch_possessions = if (missing_pbp) NA_real_ else poss,
      clutch_net_rtg = ci$net, clutch_net_rtg_low = ci$low, clutch_net_rtg_high = ci$high,
      stringsAsFactors = FALSE)
  })
  f <- do.call(rbind, rows)
  f$clutch_exposure_rate <- ifelse(f$complete & f$games_played > 0, f$clutch_games / f$games_played, NA_real_)
  f$clutch_win_pct <- ifelse(f$complete & f$clutch_games > 0, f$clutch_wins / f$clutch_games, NA_real_)
  f$clutch_exposure_rank <- rank_desc_eligible(f$clutch_exposure_rate, f$ranked & f$complete)
  f$clutch_record_rank <- rank_desc_eligible(f$clutch_win_pct, f$ranked & f$complete)
  f$interval_includes_zero <- !is.na(f$clutch_net_rtg_low) & f$clutch_net_rtg_low <= 0 & f$clutch_net_rtg_high >= 0
  f
}

# Null reason for a team-window row (NULL when every value is present).
team_clutch_row_reasons <- function(r, w) {
  if (!isTRUE(r$complete)) {
    return(list(row = "play-by-play missing for at least one game in the window"))
  }
  out <- list()
  if (!isTRUE(r$ranked)) out$ranks <- sprintf("fewer than %d games played (%d), so unranked in this window", w, r$games_played)
  if (r$clutch_games == 0) {
    out$clutch_win_pct <- "no clutch games in the window"
    out$clutch_net_rtg <- "no clutch games in the window"
  } else if (is.na(r$clutch_net_rtg)) {
    out$clutch_net_rtg <- "no clutch possessions in the window"
  }
  out
}

# ------------------------------------------------------------------------------
# Payload: the board's `team_clutch` block and its methods text.
#   p            this season's team-game panel (build_momentum_dataset.R)
#   p_prior      last season's regular-season panel with clutch columns, or NULL
#   windows      the board's game windows (5, 10, 18)
#   team_names   named vector team -> display name
# ------------------------------------------------------------------------------
team_clutch_payload <- function(p, p_prior, windows, team_names, season_label_now,
                                season_label_prev, prior_null_reason = NULL) {
  rnd <- function(x, d = 2) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else round(as.numeric(x), d)
  int <- function(x) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else as.integer(x)
  cg <- p[p$clutch_game %in% TRUE, , drop = FALSE]
  sd_pp <- clutch_margin_sd_per_possession(cg$clutch_pts - cg$clutch_opp_pts, cg$clutch_poss)

  rec_now <- team_clutch_season_record(p)
  yoy <- if (!is.null(p_prior)) team_clutch_yoy(rec_now, team_clutch_season_record(p_prior)) else NULL

  keys <- c(as.character(windows), "season")
  by_window <- list()
  league_windows <- list()
  for (k in keys) {
    w <- if (k == "season") NA_integer_ else as.integer(k)
    f <- team_clutch_window_frame(p, w, sd_pp)
    ok <- f$complete
    league_windows[[k]] <- list(
      clutch_exposure_rate = rnd(sum(f$clutch_games[ok]) / sum(f$games_played[ok]), 4),
      clutch_games = int(sum(f$clutch_games[ok])), team_games = int(sum(f$games_played[ok])),
      clutch_win_pct = rnd(league_clutch_win_pct(f$clutch_wins[ok], f$clutch_games[ok]), 4))
    f <- f[order(is.na(f$clutch_exposure_rank), f$clutch_exposure_rank, f$team), , drop = FALSE]
    rows <- lapply(seq_len(nrow(f)), function(i) {
      r <- f[i, ]
      reasons <- team_clutch_row_reasons(r, w)
      row <- list(
        team = r$team, team_name = unname(team_names[r$team]),
        games_played = r$games_played, ranked = isTRUE(r$ranked),
        clutch_games = int(r$clutch_games),
        clutch_exposure_rate = rnd(r$clutch_exposure_rate, 4),
        clutch_exposure_rank = int(r$clutch_exposure_rank),
        clutch_wins = int(r$clutch_wins), clutch_losses = int(r$clutch_losses),
        clutch_win_pct = rnd(r$clutch_win_pct, 4),
        clutch_record_rank = int(r$clutch_record_rank),
        clutch_points_for = rnd(r$clutch_points_for, 0), clutch_points_against = rnd(r$clutch_points_against, 0),
        clutch_possessions_for = rnd(r$clutch_possessions_for, 1),
        clutch_possessions_against = rnd(r$clutch_possessions_against, 1),
        clutch_possessions = rnd(r$clutch_possessions, 1),
        clutch_net_rtg = rnd(r$clutch_net_rtg), clutch_net_rtg_low = rnd(r$clutch_net_rtg_low),
        clutch_net_rtg_high = rnd(r$clutch_net_rtg_high),
        clutch_net_rtg_interval_includes_zero = if (is.na(r$clutch_net_rtg)) NULL else isTRUE(r$interval_includes_zero),
        clutch_net_rtg_reading = if (is.na(r$clutch_net_rtg)) NULL else if (isTRUE(r$interval_includes_zero))
          TEAM_CLUTCH_NOT_DISTINGUISHABLE else if (r$clutch_net_rtg > 0) "better than even" else "worse than even",
        null_reasons = if (length(reasons)) reasons else NULL)
      if (k == "season") {
        y <- if (is.null(yoy)) NULL else yoy$rows[yoy$rows$team == r$team, , drop = FALSE]
        has <- !is.null(y) && nrow(y) > 0
        # list(NULL) keeps the key with a JSON null (assigning NULL would drop it).
        row["clutch_win_pct_last_season"] <- list(if (has) rnd(y$clutch_win_pct_last_season, 4) else NULL)
        row["clutch_games_last_season"] <- list(if (has) int(y$clutch_games_last_season) else NULL)
        row["clutch_win_pct_yoy_delta"] <- list(if (has) rnd(y$delta, 4) else NULL)
        row["clutch_win_pct_yoy_delta_null_reason"] <- list(
          if (is.null(y)) (prior_null_reason %||% "last season's data unavailable")
          else if (!nrow(y)) "team not found in last season's data" else if (is.na(y$delta)) y$null_reason else NULL)
      }
      row
    })
    by_window[[k]] <- list(window = k, label = if (k == "season") "Season" else sprintf("Last %s games", k),
                           ranked_count = int(sum(f$ranked & f$complete)), team_count = nrow(f), rows = rows)
  }

  league <- list(
    by_window = league_windows,
    clutch_win_pct_this_season = rnd(yoy$league_now %||% league_clutch_win_pct(rec_now$clutch_wins[rec_now$complete], rec_now$clutch_games[rec_now$complete]), 4),
    clutch_win_pct_last_season = if (is.null(yoy)) NULL else rnd(yoy$league_prev, 4),
    this_season = season_label_now, last_season = season_label_prev,
    last_season_scope = "regular season",
    clutch_margin_sd_per_possession = rnd(sd_pp, 4),
    clutch_team_games_for_sd = nrow(cg))

  # Plain-language text (shown on the board and the methodology page as written).
  methods <- list(
    definition = "Clutch time is the 4th quarter or overtime with 5:00 or less left and the score within 5 points before the play, the same definition as the player clutch page. A clutch game is one that reaches clutch time at any point. Clutch exposure rate = clutch games / games played in the window. The clutch record is the team's wins and losses in those games.",
    windows = sprintf("Last %s games and the season to date. A team with fewer games than the window shows its games so far and has no rank.", paste(windows, collapse = ", ")),
    possessions = "Clutch possessions for each side = field-goal attempts - offensive rebounds + turnovers + 0.44 x free-throw attempts, counted on clutch plays (the board's box-score estimator). Possessions for are the team's own, possessions against the opponent's.",
    net_rating = "Clutch net rating = 100 x (clutch points scored - clutch points allowed) / clutch possessions, where a game's clutch possessions are the average of both sides' counts (the same figure as the clutch numbers already on the board).",
    interval = list(
      method = "Normal approximation with a league-wide per-possession variance. Over this season's clutch team-games, s squared = the sum of (clutch margin - league margin per possession x possessions) squared, divided by the total clutch possessions. For a team with N clutch possessions the standard error is 100 x s / square root of N points per 100 possessions, and the interval is the net rating plus or minus 1.96 standard errors.",
      level = TEAM_CLUTCH_INTERVAL_LEVEL, z = TEAM_CLUTCH_INTERVAL_Z,
      per_possession_sd = rnd(sd_pp, 4),
      reading = sprintf("When the interval includes zero the net rating is described as \"%s\".", TEAM_CLUTCH_NOT_DISTINGUISHABLE)),
    ranks = "Ranks are given only for clutch exposure rate and the clutch record (win % in clutch games), which are counts, and only among teams with a full window. Clutch net rating is never ranked at any window: at 40 clutch possessions its uncertainty is roughly 25 points per 100 either way, and still about 13 at 150.",
    yoy_rebasing = sprintf("The change in clutch win %% from last season (season window only) is measured against the league each season: (team clutch win %% - league clutch win %%, %s) - (team clutch win %% - league clutch win %%, %s %s). League values are all teams' clutch wins divided by all teams' clutch games, computed from the games and published with the data. A team at league average in both seasons shows 0. The same rule applies to any later year-over-year figure on the board.",
                           season_label_now, season_label_prev, "regular season"),
    nulls = "Values that cannot be computed are left blank with the reason; nothing is filled in.")

  list(block = list(windows = keys, default_window = "season", league = league, by_window = by_window),
       methods = methods)
}
