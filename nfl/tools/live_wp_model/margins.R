# ==============================================================================
# tools/live_wp_model/margins.R  (NFL_analytics#281)
#
# Leak-free historical pre-game margins: replays the production pre-game model
# (team_ratings_engine.R: 50/50 Ridge-Massey margin + Elo margin, QB-backup shift, via
# tools/forecast_engine.R::compute_game_forecast()) walk-forward over every completed game.
#
#   * Ratings snapshots: tools/backtest_common.R::build_walkforward_games() (EPA rows strictly
#     before each week's first game).
#   * Ridge: refit once per target season s on walk-forward games of seasons < s only
#     (tools/ridge_massey_model.R::fit_ridge_massey()). A season with fewer than 100 earlier
#     games (2002, the first modern-era season) uses tools/ridge_massey_model.R::
#     fallback_margin(), the production K-blend formula - the "earliest feasible model".
#     Week 1 of 2002 has no earlier EPA rows at all, so it has no ridge row; those games use
#     the Elo margin alone (compute_game_forecast() with no ridge input is not possible, so the
#     Elo margin is taken directly).
#   * Elo: tools/elo_model.R::run_elo_walkforward(), sequential, pre-update ratings (no
#     lookahead by construction). Fatigue is not folded in (production's live ensemble does not).
#   * Team codes: schedules carry old-city codes for relocated franchises (OAK, SD, STL); the
#     EPA ratings and pbp use the current codes, so schedule teams are mapped through
#     LIVE_WP_FRANCHISE_MAP first (one continuous history per franchise, ratings and Elo alike).
#   * QB-backup shift: production reads depth charts (network). The shared pbp files carry the
#     passer, so each team's starter for a game is its first dropback passer, and
#     tools/qb_injury_features.R::compute_qb_backup_flags() compares it with that team's most
#     common starter in earlier weeks (no lookahead). Regular-season games only, as production.
# ==============================================================================

# compute_power_rating_points() lives in team_ratings_engine.R, whose top level sources the
# DuckDB logger. Evaluate only that function's definition from the file (no copy of it here).
lw_load_power_rating_fn <- function(path = "team_ratings_engine.R", envir = globalenv()) {
  exprs <- parse(path, keep.source = FALSE)
  for (e in exprs) {
    if (is.call(e) && identical(as.character(e[[1]]), "<-") &&
        identical(as.character(e[[2]]), "compute_power_rating_points")) {
      eval(e, envir = envir)
      return(invisible(TRUE))
    }
  }
  stop("compute_power_rating_points() not found in ", path)
}

# First dropback passer per team per regular-season game -> (season, week, team, gsis_id).
lw_qb_starters_from_pbp <- function(pbp) {
  d <- pbp[pbp$season_type == "REG" & !is.na(pbp$passer_player_id) & !is.na(pbp$posteam), ]
  d <- d[order(d$game_id, d$posteam, d$play_id), ]
  d <- d[!duplicated(paste(d$game_id, d$posteam)), ]
  out <- data.frame(season = as.integer(d$season), week = as.integer(d$week), team = d$posteam,
                    gsis_id = d$passer_player_id, stringsAsFactors = FALSE)
  out <- out[!duplicated(paste(out$season, out$week, out$team)), ]
  out[order(out$team, out$season, out$week), ]
}

# Ridge walk-forward with an audit of the seasons each fit used.
lw_ridge_walkforward <- function(games) {
  seasons <- sort(unique(games$season))
  margin <- rep(NA_real_, nrow(games))
  audit <- vector("list", length(seasons))
  for (k in seq_along(seasons)) {
    s <- seasons[k]
    train_idx <- which(games$season < s)
    test_idx <- which(games$season == s)
    if (length(train_idx) < 100) {
      margin[test_idx] <- fallback_margin(games[test_idx, ])
      audit[[k]] <- data.frame(target_season = s, method = "fallback_k_blend", n_train = length(train_idx),
                               min_train_season = NA_integer_, max_train_season = NA_integer_)
      next
    }
    fit <- fit_ridge_massey(games[train_idx, ])
    margin[test_idx] <- as.numeric(predict(fit, newx = build_ridge_features(games[test_idx, ]), s = "lambda.min"))
    audit[[k]] <- data.frame(target_season = s, method = "ridge", n_train = length(train_idx),
                             min_train_season = min(games$season[train_idx]),
                             max_train_season = max(games$season[train_idx]))
  }
  list(margin = margin, audit = do.call(rbind, audit))
}

# Rebuild the pre-game projected home margin for every completed game of `seasons`.
# `epa` = CACHE_EPA_METRICS, `sch` = CACHE_SCHEDULES, `starters` = lw_qb_starters_from_pbp().
lw_rebuild_margins <- function(epa, sch, starters, seasons) {
  epa <- epa |> dplyr::mutate(game_date = as.Date(game_date))
  fr <- function(x) ifelse(x %in% names(LIVE_WP_FRANCHISE_MAP), unname(LIVE_WP_FRANCHISE_MAP[x]), x)
  sch <- sch |> dplyr::mutate(home_team = fr(home_team), away_team = fr(away_team))
  completed <- sch |> dplyr::filter(!is.na(home_score), !is.na(away_score), season %in% seasons) |>
    dplyr::mutate(gameday = as.Date(gameday))
  avg_plays_per_game <- mean(epa$n_off_plays, na.rm = TRUE)

  wf <- build_walkforward_games(epa, completed, seasons, avg_plays_per_game)
  rw <- lw_ridge_walkforward(wf)
  wf$ridge_margin_raw <- rw$margin

  flags <- compute_qb_backup_flags(starters) |> dplyr::select(season, week, team, qb_backup_started)
  elo <- run_elo_walkforward(completed, data.frame(game_id = character(0), team = character(0),
                                                    fatigue_drag_pts = numeric(0)), ELO_K_FACTOR) |>
    dplyr::select(game_id, elo_margin_pts)

  g <- completed |>
    dplyr::select(game_id, season, week, game_type, home_team, away_team, home_score, away_score) |>
    dplyr::left_join(wf |> dplyr::select(game_id, ridge_margin_raw), by = "game_id") |>
    dplyr::left_join(elo, by = "game_id") |>
    dplyr::left_join(flags |> dplyr::rename(home_qb_backup = qb_backup_started), by = c("season", "week", "home_team" = "team")) |>
    dplyr::left_join(flags |> dplyr::rename(away_qb_backup = qb_backup_started), by = c("season", "week", "away_team" = "team"))

  home_adj <- ifelse(is.na(g$home_qb_backup), 0, as.integer(g$home_qb_backup))
  away_adj <- ifelse(is.na(g$away_qb_backup), 0, as.integer(g$away_qb_backup))
  qb_shift <- -QB_INJURY_RATING_PENALTY_PTS * home_adj + QB_INJURY_RATING_PENALTY_PTS * away_adj
  has_ridge <- !is.na(g$ridge_margin_raw)
  elo_m <- g$elo_margin_pts + qb_shift
  fc <- compute_game_forecast(ridge_margin = ifelse(has_ridge, g$ridge_margin_raw + qb_shift, 0),
                              elo_margin = elo_m, elo_available = !is.na(g$elo_margin_pts))
  g$projected_margin <- ifelse(has_ridge, fc$projected_margin, elo_m)
  g$margin_source <- ifelse(has_ridge, "ridge_elo", "elo_only")
  list(games = g, ridge_audit = rw$audit)
}
