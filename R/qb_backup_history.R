# Functions for the 2003-2025 backtest of the live quarterback-backup rule (NFL_analytics#490). Research only:
# nothing in the pipeline sources this file. Rules: docs/research/qb_backup_history_rules.md.
# Needs R/qb_backup_rule.R, tools/qb_injury_features.R, tools/backtest_common.R and the two model files.

# Clubs that moved: schedules use the code of the day, the ratings file uses today's code.
QBH_MOVED <- c(OAK = "LV", SD = "LAC", STL = "LA")
qbh_today <- function(code) unname(ifelse(code %in% names(QBH_MOVED), QBH_MOVED[code], code))
qbh_map <- function(sch) { sch$home_team <- qbh_today(sch$home_team); sch$away_team <- qbh_today(sch$away_team); sch }

# Production's forecast margin before any quarterback adjustment, walk-forward: a game uses only earlier games.
qbh_base <- function(epa, sch, seasons, avg_plays) {
  done <- sch[!is.na(sch$home_score) & !is.na(sch$away_score) & sch$season <= max(seasons), ]
  g <- build_walkforward_games(epa, done, seasons, avg_plays)
  if (anyDuplicated(g$game_id)) stop("duplicate game in the walk-forward table")
  none <- data.frame(game_id = character(), team = character(), fatigue_drag_pts = numeric())
  e <- run_elo_walkforward(done[done$season >= MODERN_ERA_START_SEASON, ], none, ELO_K_FACTOR)
  g$ridge_margin <- predict_ridge_massey_walkforward(g)
  g$elo_margin <- e$elo_margin_pts[match(g$game_id, e$game_id)]
  g$base <- compute_game_forecast(g$ridge_margin, g$elo_margin, !is.na(g$elo_margin), NFL_MARGIN_SIGMA)$projected_margin
  g[, c("game_id", "season", "week", "home_team", "away_team", "home_margin", "home_win", "ridge_margin", "elo_margin", "base")]
}

# Live rule with listed starters: this week's starter is not last season's most common one (ties: first id).
qbh_live_flags <- function(st) {
  n <- dplyr::count(st[!is.na(st$gsis_id), ], season, team, gsis_id, sort = TRUE)
  n <- n[!duplicated(n[, c("season", "team")]), ]
  st$established <- n$gsis_id[match(paste(st$season - 1L, st$team), paste(n$season, n$team))]
  st$live <- st$gsis_id != st$established
  st
}

# Both rules for every team and week. `reverse` breaks ties for "most common" the other way.
qbh_flags <- function(st, reverse = FALSE) {
  st <- st[, c("season", "week", "team", "gsis_id")]
  if (anyDuplicated(st[, c("season", "week", "team")])) stop("a team starts twice in one week")
  if (reverse) { u <- sort(unique(st$gsis_id), decreasing = TRUE); st$gsis_id <- ifelse(is.na(st$gsis_id), NA, sprintf("%06d", match(st$gsis_id, u))) }
  b <- compute_qb_backup_flags(st)
  l <- qbh_live_flags(st)
  l$backtest <- b$qb_backup_started[match(paste(l$season, l$week, l$team), paste(b$season, b$week, b$team))]
  l
}
qbh_side <- function(f, g, side, col) f[[col]][match(paste(g$season, g$week, g[[paste0(side, "_team")]]), paste(f$season, f$week, f$team))]
qbh_unit <- function(home, away) (away %in% TRUE) - (home %in% TRUE)

# The one path for tuning: points per flag with the lowest Brier score on seasons before `test_season`.
qbh_fit_points <- function(train, unit, test_season) {
  if (any(train$season >= test_season)) stop("tuning rows from the test season or later")
  stats::optimize(function(k) mean(qbr_brier(stats::pnorm((train$base + k * train[[unit]]) / NFL_MARGIN_SIGMA), train$y)), c(-5, 10), tol = 1e-4)$minimum
}
qbh_own_points <- function(g, unit, tests) {
  vapply(tests, function(s) qbh_fit_points(g[g$season < s, ], unit, s), 0)
}

# Bootstrap: both block types span seasons. Weights are kept as doubles for matrix products.
qbh_weights <- function(g, block, n_boot) {
  w <- qbr_weights(data.frame(week = paste(g$season, g$week), home_team = paste(g$season, g$home_team), away_team = paste(g$season, g$away_team)),
    c(season_week = "week", team_season = "team")[[block]], n_boot)
  storage.mode(w) <- "double"; w
}
qbh_ci <- function(x, w, keep = rep(TRUE, length(x)), level = 95) {
  m <- crossprod(w, x * keep) / crossprod(w, as.numeric(keep)); a <- (1 - level / 100) / 2
  unname(stats::quantile(m[is.finite(m)], c(a, 1 - a)))
}

# Points a flagged team falls short of the unadjusted forecast, by which rule flags it (least squares, no intercept).
qbh_types <- c("both", "live_only", "backtest_only")
qbh_shortfall <- function(g, w = rep(1, nrow(g))) {
  X <- as.matrix(g[, paste0("x_", qbh_types)])
  drop(solve(crossprod(X, X * w), crossprod(X, w * (g$home_margin - g$base))))
}
