# ==============================================================================
# tools/home_advantage_helpers.R
# Reusable helpers for the home advantage study (NFL_analytics#439).
# Research only: nothing in the pipeline sources this file.
#
# Pure functions, no top-level side effects. Tested by tests/test_home_advantage_helpers.R.
# ==============================================================================

# ---- Game table -------------------------------------------------------------------------
# Completed games from the schedules cache, one row per game, with the fields the study uses.
# Refuses (stop) on duplicated game ids, a missing location, or a completed game with one
# score missing.
ha_prepare_games <- function(sch, first_season, last_season) {
  need <- c("game_id", "season", "game_type", "week", "gameday", "home_team", "away_team",
            "home_score", "away_score", "location")
  miss <- setdiff(need, names(sch))
  if (length(miss)) stop("schedules cache lacks: ", paste(miss, collapse = ", "))
  sch <- sch[sch$season >= first_season & sch$season <= last_season, , drop = FALSE]
  if (anyDuplicated(sch$game_id)) stop("duplicated game_id in schedules cache")
  one_missing <- xor(is.na(sch$home_score), is.na(sch$away_score))
  if (any(one_missing)) stop("games with exactly one score missing: ",
                             paste(sch$game_id[one_missing], collapse = ", "))
  g <- sch[!is.na(sch$home_score), , drop = FALSE]
  if (any(is.na(g$location))) stop("completed games with no location field")
  if (!all(g$location %in% c("Home", "Neutral"))) stop("unexpected location values: ",
    paste(setdiff(unique(g$location), c("Home", "Neutral")), collapse = ", "))
  g$gameday <- as.Date(g$gameday)
  g$neutral <- g$location == "Neutral"
  g$regular <- g$game_type == "REG"
  g$margin <- g$home_score - g$away_score
  g$tie <- g$margin == 0
  g$y <- ifelse(g$margin > 0, 1, ifelse(g$margin < 0, 0, 0.5))
  g$week_block <- paste(g$season, g$game_type == "REG", g$week, sep = "_")
  g$home_team_season <- paste(g$home_team, g$season, sep = "_")
  g <- g[order(g$gameday, g$game_id), , drop = FALSE]
  rownames(g) <- NULL
  g
}

# ---- Forecast and scores ----------------------------------------------------------------
ha_prob <- function(d, h, sigma) stats::pnorm((d + h) / sigma)
ha_brier <- function(p, y) (p - y)^2
ha_logloss <- function(p, y) {
  p <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  -(y * log(p) + (1 - y) * log(1 - p))
}

# ---- Home terms that move with time -----------------------------------------------------
# Season-updated term: for each season s, the mean of `resid` over update games (non-neutral
# regular-season) in seasons s-W .. s-1 that are present. NA when no earlier season exists.
ha_season_prev_terms <- function(season, resid, is_update, seasons_out, W) {
  vapply(seasons_out, function(s) {
    keep <- is_update & season >= s - W & season <= s - 1
    if (!any(keep)) NA_real_ else mean(resid[keep])
  }, numeric(1))
}

# Elo-style league term. Games are processed date by date (dates must be sorted): every game
# on a date is forecast with the term as it stood after the previous date; then, for each
# update game of that date, h <- h + lambda * (resid - h). Returns the term used for each game.
ha_dynamic_terms <- function(gameday, resid, is_update, lambda, h0) {
  if (is.unsorted(gameday)) stop("ha_dynamic_terms: games must be in date order")
  n <- length(gameday)
  out <- numeric(n)
  h <- h0
  idx_by_date <- split(seq_len(n), as.character(gameday))
  for (dt in sort(unique(as.character(gameday)))) {
    ii <- idx_by_date[[dt]]
    out[ii] <- h
    for (i in ii) if (is_update[i]) h <- h + lambda * (resid[i] - h)
  }
  out
}

# ---- Bootstrap --------------------------------------------------------------------------
# Percentile interval of the mean of x (or of a ratio sum(x)/sum(w) when w is given),
# resampling whole blocks. Returns c(lo, hi, n_blocks).
ha_block_boot <- function(x, block, B, seed, w = NULL, probs = c(0.025, 0.975)) {
  if (length(x) != length(block)) stop("ha_block_boot: x and block differ in length")
  if (is.null(w)) w <- rep(1, length(x))
  f <- factor(block)
  sx <- as.numeric(tapply(x * w, f, sum))
  sw <- as.numeric(tapply(w, f, sum))
  k <- length(sx)
  set.seed(seed)
  stat <- replicate(B, {
    j <- sample.int(k, k, replace = TRUE)
    sum(sx[j]) / sum(sw[j])
  })
  c(lo = unname(stats::quantile(stat, probs[1])), hi = unname(stats::quantile(stat, probs[2])),
    n_blocks = k)
}

# ---- Reliability ------------------------------------------------------------------------
# Team-season home advantage from n home and n road games per half. `tg` has one row per team
# per game: unit, is_home, ord (date order within unit and venue), value (team margin, or
# residual). Half A = odd-numbered home and road games, half B = even. A unit enters only when
# it has n of each in both halves. Returns list(r, n_units).
ha_split_half <- function(tg, n) {
  tg$half <- ifelse(tg$ord %% 2 == 1, "A", "B")
  tg$k <- (tg$ord + 1) %/% 2            # 1st, 2nd, ... game within its half
  tg <- tg[tg$k <= n, , drop = FALSE]
  key <- paste(tg$unit, tg$half, tg$is_home)
  cnt <- tapply(tg$value, key, length)
  mn  <- tapply(tg$value, key, mean)
  units <- unique(tg$unit)
  need <- function(u) paste(u, c("A", "A", "B", "B"), c(TRUE, FALSE, TRUE, FALSE))
  ok <- vapply(units, function(u) { v <- cnt[need(u)]; all(!is.na(v) & v == n) }, logical(1))
  units <- units[ok]
  if (length(units) < 3) return(list(r = NA_real_, n_units = length(units)))
  a <- mn[paste(units, "A", TRUE)] - mn[paste(units, "A", FALSE)]
  b <- mn[paste(units, "B", TRUE)] - mn[paste(units, "B", FALSE)]
  list(r = stats::cor(a, b), n_units = length(units))
}

ha_spearman_brown <- function(r) 2 * r / (1 + r)

# ---- Trend or step ----------------------------------------------------------------------
# Leave-one-season-out squared error of three models of season means (weights = games):
# constant, straight line in season, one step at the best break (chosen inside each fold,
# breaks with at least `min_side` seasons on each side). Returns mean weighted squared error.
ha_trend_models <- function(season, mean_val, w, min_side = 3) {
  n <- length(season)
  fit_step <- function(s, m, ww) {
    cands <- sort(unique(s))
    cands <- cands[vapply(cands, function(b) sum(s < b) >= min_side && sum(s >= b) >= min_side,
                          logical(1))]
    best <- NULL
    for (b in cands) {
      lo <- stats::weighted.mean(m[s < b], ww[s < b]); hi <- stats::weighted.mean(m[s >= b], ww[s >= b])
      sse <- sum(ww * (m - ifelse(s < b, lo, hi))^2)
      if (is.null(best) || sse < best$sse) best <- list(b = b, lo = lo, hi = hi, sse = sse)
    }
    best
  }
  err <- matrix(NA_real_, n, 3, dimnames = list(NULL, c("constant", "line", "step")))
  for (i in seq_len(n)) {
    s <- season[-i]; m <- mean_val[-i]; ww <- w[-i]
    err[i, "constant"] <- (mean_val[i] - stats::weighted.mean(m, ww))^2
    lf <- stats::lm(m ~ s, weights = ww)
    err[i, "line"] <- (mean_val[i] - sum(stats::coef(lf) * c(1, season[i])))^2
    st <- fit_step(s, m, ww)
    err[i, "step"] <- (mean_val[i] - ifelse(season[i] < st$b, st$lo, st$hi))^2
  }
  full_step <- fit_step(season, mean_val, w)
  list(loso_mse = colSums(err * w) / sum(w),
       slope_per_season = unname(stats::coef(stats::lm(mean_val ~ season, weights = w))[2]),
       step_season = full_step$b, step_before = full_step$lo, step_after = full_step$hi)
}

# ---- Walk-forward choice of a tuned setting ---------------------------------------------
# loss: matrix, one row per game, one column per candidate setting (NA = not scored).
# For each target season s, picks the column with the lowest mean loss over rows whose season
# lies in [first_tune, s - 1]. Rows of season s and later are never read for season s.
# Ties go to the first column. Returns an integer column index per target season.
ha_choose_walkforward <- function(loss, season, target_seasons, first_tune) {
  vapply(target_seasons, function(s) {
    rows <- which(season >= first_tune & season <= s - 1)
    if (!length(rows)) return(1L)
    m <- colMeans(loss[rows, , drop = FALSE], na.rm = TRUE)
    which.min(m)
  }, integer(1))
}
