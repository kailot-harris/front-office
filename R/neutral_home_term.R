# ==============================================================================
# R/neutral_home_term.R - functions for the neutral-site comparison (NFL_analytics#498)
# Called by tools/neutral_home_term_study.R and its look-ahead test. Rules:
# docs/research/neutral_home_term_rules.md. Function definitions only.
# ==============================================================================

# The production model functions of one source tree, in their own environment, so the base
# commit's code and this branch's code can run side by side without touching each other.
nht_model_env <- function(tree) {
  old <- setwd(tree); on.exit(setwd(old))
  e <- new.env(parent = globalenv())
  files <- c("config.R", "tools/forecast_engine.R", "tools/ridge_massey_model.R", "tools/elo_model.R",
             "tools/backtest_common.R", "tools/qb_injury_features.R")
  for (f in files) source(f, local = e)
  for (x in parse("team_ratings_engine.R", keep.source = FALSE)) {
    if (is.call(x) && identical(as.character(x[[1]]), "<-") &&
        identical(as.character(x[[2]]), "compute_power_rating_points")) eval(x, envir = e)
  }
  if (!is.function(e$compute_power_rating_points)) stop("compute_power_rating_points() not found in ", tree)
  e
}

# Every game's forecast from one version of the model: the steps of grade_walkforward_games()
# (tools/backtest_common.R), kept for all seasons and with each half's margin. Uses no result
# from a game's own season in the ridge half, and none from a later game in the Elo half.
nht_forecasts <- function(m, epa, sch, fatigue, starters, seasons) {
  done <- sch[!is.na(sch$home_score) & !is.na(sch$away_score), ]
  g <- m$build_walkforward_games(epa, done, seasons, mean(epa$n_off_plays, na.rm = TRUE))
  elo <- m$run_elo_walkforward(done[done$season >= m$MODERN_ERA_START_SEASON & done$season <= max(seasons), ],
                               fatigue, m$ELO_K_FACTOR)
  g$elo_margin <- elo$elo_margin_pts[match(g$game_id, elo$game_id)]
  g$ridge_margin <- suppressWarnings(m$predict_ridge_massey_walkforward(g))
  flags <- m$compute_qb_backup_flags(starters)
  backup <- function(team) {
    b <- flags$qb_backup_started[match(paste(g$season, g$week, team), paste(flags$season, flags$week, flags$team))]
    ifelse(is.na(b), 0, as.integer(b))
  }
  shift <- m$QB_INJURY_RATING_PENALTY_PTS * (backup(g$away_team) - backup(g$home_team))
  f <- m$compute_game_forecast(ridge_margin = g$ridge_margin + shift, elo_margin = g$elo_margin + shift,
                               elo_available = !is.na(g$elo_margin))
  g$margin_forecast <- f$projected_margin
  g$p <- f$home_win_prob
  g
}

nht_brier <- function(p, y) (p - y)^2
nht_logloss <- function(p, y) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -(y * log(p) + (1 - y) * log(1 - p)) }

# Mean of d with a 95% interval from resampling whole blocks.
nht_interval <- function(d, block, n_boot, seed) {
  s <- tapply(d, block, sum); n <- tapply(d, block, length); k <- length(s)
  set.seed(seed)
  b <- vapply(seq_len(n_boot), function(i) { j <- sample.int(k, k, replace = TRUE); sum(s[j]) / sum(n[j]) }, numeric(1))
  q <- unname(quantile(b, c(0.025, 0.975)))
  list(n_games = length(d), estimate = mean(d), lo = q[1], hi = q[2], n_blocks = k)
}

# The skill's exact words for a set of intervals of one difference (lower is better).
nht_verdict <- function(lo, hi, smallest, digits = 4) {
  lo <- round(lo, digits); hi <- round(hi, digits)
  better <- hi < 0; worse <- lo > 0
  if (all(better)) return(if (all(-hi > smallest)) "better" else "better, by less than the difference that matters")
  if (all(worse)) return(if (all(lo > smallest)) "worse" else "worse, by less than the difference that matters")
  if (!any(better) && !any(worse)) return("cannot be told apart")
  "cannot be told apart (checks disagree)"
}
