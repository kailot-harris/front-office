# ==============================================================================
# R/momentum_measures.R — Pure, look-ahead-free momentum measures for MLB (#156)
# ==============================================================================

#' Map historical MLB team abbreviations to canonical franchise IDs
#'
#' @param x Character vector of team abbreviations
#' @return Character vector of canonical franchise IDs
canonical_mlb_team <- function(x) {
  x <- toupper(trimws(as.character(x)))
  map <- c(
    "OAK" = "ATH",
    "MON" = "WSN",
    "FLO" = "MIA",
    "ANA" = "LAA",
    "CAL" = "LAA",
    "TBD" = "TBR",
    "TBA" = "TBR",
    "CHA" = "CHW",
    "CHN" = "CHC",
    "KCA" = "KCR",
    "LAN" = "LAD",
    "NYA" = "NYY",
    "NYN" = "NYM",
    "SDN" = "SDP",
    "SFN" = "SFG",
    "SLN" = "STL",
    "WAS" = "WSN",
    "ARIZONA DIAMONDBACKS" = "ARI",
    "ATHLETICS" = "ATH",
    "OAKLAND ATHLETICS" = "ATH",
    "ATLANTA BRAVES" = "ATL",
    "BALTIMORE ORIOLES" = "BAL",
    "BOSTON RED SOX" = "BOS",
    "CHICAGO CUBS" = "CHC",
    "CHICAGO WHITE SOX" = "CHW",
    "CINCINNATI REDS" = "CIN",
    "CLEVELAND GUARDIANS" = "CLE",
    "CLEVELAND INDIANS" = "CLE",
    "COLORADO ROCKIES" = "COL",
    "DETROIT TIGERS" = "DET",
    "HOUSTON ASTROS" = "HOU",
    "KANSAS CITY ROYALS" = "KCR",
    "LOS ANGELES ANGELS" = "LAA",
    "LOS ANGELES DODGERS" = "LAD",
    "MIAMI MARLINS" = "MIA",
    "MILWAUKEE BREWERS" = "MIL",
    "MINNESOTA TWINS" = "MIN",
    "NEW YORK METS" = "NYM",
    "NEW YORK YANKEES" = "NYY",
    "PHILADELPHIA PHILLIES" = "PHI",
    "PITTSBURGH PIRATES" = "PIT",
    "SAN DIEGO PADRES" = "SDP",
    "SAN FRANCISCO GIANTS" = "SFG",
    "SEATTLE MARINERS" = "SEA",
    "ST. LOUIS CARDINALS" = "STL",
    "TAMPA BAY RAYS" = "TBR",
    "TEXAS RANGERS" = "TEX",
    "TORONTO BLUE JAYS" = "TOR",
    "WASHINGTON NATIONALS" = "WSN"
  )
  idx <- match(x, names(map))
  ifelse(is.na(idx), x, unname(map[idx]))
}

#' Rolling 10-game Pythagorean win expectation (from tools/gif_rolling_pythag_momentum.R)
#'
#' @param rs Numeric vector of runs scored
#' @param ra Numeric vector of runs allowed
#' @param window Integer rolling window size (default 10)
#' @param exp_val Numeric Pythagorean exponent (default 1.83)
#' @return Numeric vector of rolling Pythagorean win percentages
calc_rolling_pythag <- function(rs, ra, window = 10L, exp_val = 1.83) {
  n <- length(rs)
  out <- numeric(n)
  for (i in seq_len(n)) {
    start_idx <- max(1L, i - window + 1L)
    tot_rs <- sum(rs[start_idx:i], na.rm = TRUE)
    tot_ra <- sum(ra[start_idx:i], na.rm = TRUE)
    if (tot_rs + tot_ra <= 0) {
      out[i] <- 0.500
    } else {
      out[i] <- (tot_rs^exp_val) / ((tot_rs^exp_val) + (tot_ra^exp_val))
    }
  }
  out
}

#' Compute 11 momentum measures on a chronological numeric series (strictly causal: 1..k)
#'
#' @param x Numeric vector in chronological order for one team-season
#' @param min_games Integer minimum games before emitting non-NA values (default 10)
#' @param impulse_decay Numeric decay factor for impulse measure (default 0.85)
#' @param kalman_q Numeric process noise variance for Kalman slope (default 0.05)
#' @param kalman_r Numeric observation noise variance for Kalman slope (default 1.0)
#' @return Named list of 11 numeric vectors of length(x)
compute_11_measures <- function(x, min_games = 10L, impulse_decay = 0.85,
                                kalman_q = 0.05, kalman_r = 1.0) {
  n <- length(x)
  na_vec <- rep(NA_real_, n)
  res <- list(
    roc10 = na_vec, macd = na_vec, velocity = na_vec, acceleration = na_vec,
    ewma_change = na_vec, zscore = na_vec, rsi = na_vec, growth = na_vec,
    kalman = na_vec, streak = na_vec, impulse = na_vec
  )
  if (n < min_games || n < 2L) return(res)

  # Helper: causal EMA
  ema <- function(v, span) {
    alpha <- 2 / (span + 1)
    out <- rep(NA_real_, length(v))
    first_ok <- which(is.finite(v))[1]
    if (is.na(first_ok)) return(out)
    out[first_ok] <- v[first_ok]
    if (first_ok < length(v)) {
      for (i in (first_ok + 1L):length(v)) {
        out[i] <- if (is.finite(v[i])) alpha * v[i] + (1 - alpha) * out[i - 1L] else out[i - 1L]
      }
    }
    out
  }

  # 1. ROC-10: x[k] - x[k-10]
  if (n > 10L) {
    res$roc10[11:n] <- x[11:n] - x[1:(n - 10L)]
  }

  # 2. MACD: EMA(5) - EMA(15)
  res$macd <- ema(x, 5) - ema(x, 15)

  # 3. Velocity: 5-game OLS slope of x
  if (n >= 5L) {
    t_idx <- 1:5 - 3
    denom <- sum(t_idx^2)
    for (k in 5:n) {
      w <- x[(k - 4L):k]
      if (all(is.finite(w))) res$velocity[k] <- sum(t_idx * w) / denom
    }
  }

  # 4. Acceleration: velocity[k] - velocity[k-5]
  if (n >= 10L) {
    res$acceleration[10:n] <- res$velocity[10:n] - res$velocity[5:(n - 5L)]
  }

  # 5. EWMA of changes
  dx <- c(NA_real_, diff(x))
  res$ewma_change <- ema(dx, 5)

  # 6. Z-score: (x[k] - mean(x[1:k])) / sd(x[1:k])
  for (k in min_games:n) {
    w <- x[1:k]
    w <- w[is.finite(w)]
    if (length(w) >= min_games) {
      s <- stats::sd(w)
      if (is.finite(s) && s > 1e-12) res$zscore[k] <- (x[k] - mean(w)) / s
    }
  }

  # 7. RSI (10-game): 100 * avg_gain / (avg_gain + avg_loss) - 50
  if (n >= 11L) {
    gains <- pmax(dx, 0)
    losses <- pmax(-dx, 0)
    for (k in 11:n) {
      g <- mean(gains[(k - 9L):k], na.rm = TRUE)
      l <- mean(losses[(k - 9L):k], na.rm = TRUE)
      if (is.finite(g) && is.finite(l) && (g + l) > 1e-12) {
        res$rsi[k] <- 100 * (g / (g + l)) - 50
      } else {
        res$rsi[k] <- 0
      }
    }
  }

  # 8. Growth difference: mean(last 5) - mean(prior 10)
  if (n >= 15L) {
    for (k in 15:n) {
      res$growth[k] <- mean(x[(k - 4L):k], na.rm = TRUE) - mean(x[(k - 14L):(k - 5L)], na.rm = TRUE)
    }
  }

  # 9. Kalman slope (local linear trend state-space filter, strictly causal)
  level <- x[1]
  slope <- 0
  p11 <- 1; p12 <- 0; p22 <- 0.1
  if (is.finite(level)) {
    for (k in 2:n) {
      # Predict
      level_p <- level + slope
      slope_p <- slope
      p11_p <- p11 + 2 * p12 + p22 + kalman_q
      p12_p <- p12 + p22
      p22_p <- p22 + kalman_q
      if (is.finite(x[k])) {
        s_inn <- p11_p + kalman_r
        k1 <- p11_p / s_inn
        k2 <- p12_p / s_inn
        inn <- x[k] - level_p
        level <- level_p + k1 * inn
        slope <- slope_p + k2 * inn
        p11 <- (1 - k1) * p11_p
        p12 <- (1 - k1) * p12_p
        p22 <- p22_p - k2 * p12_p
      } else {
        level <- level_p; slope <- slope_p
        p11 <- p11_p; p12 <- p12_p; p22 <- p22_p
      }
      res$kalman[k] <- slope
    }
  }

  # 10. Streak: signed consecutive games above/below expanding mean
  st <- 0
  for (k in 2:n) {
    m_prev <- mean(x[1:(k - 1L)], na.rm = TRUE)
    if (is.finite(x[k]) && is.finite(m_prev)) {
      if (x[k] > m_prev) {
        st <- if (st > 0) st + 1 else 1
      } else if (x[k] < m_prev) {
        st <- if (st < 0) st - 1 else -1
      } else {
        st <- 0
      }
    }
    res$streak[k] <- st
  }

  # 11. Impulse: exponentially decayed sum of centered innovations
  imp <- 0
  for (k in 2:n) {
    m_prev <- mean(x[1:(k - 1L)], na.rm = TRUE)
    if (is.finite(x[k]) && is.finite(m_prev)) {
      imp <- impulse_decay * imp + (x[k] - m_prev)
    } else {
      imp <- impulse_decay * imp
    }
    res$impulse[k] <- imp
  }

  # Enforce min_games mask on all measures
  if (min_games > 1L) {
    mask <- seq_len(min(n, min_games - 1L))
    for (nm in names(res)) res[[nm]][mask] <- NA_real_
  }
  res
}

#' Compute simple MLB Elo ratings across chronological games
#'
#' @param games Data frame with season, game_date, home_team, away_team, home_score, away_score
#' @param k_factor Numeric Elo K-factor (default 6)
#' @param hfa Numeric home-field advantage in Elo points (default 24)
#' @param regress Numeric offseason regression toward 1500 (default 1/3)
#' @return Data frame with pregame/postgame Elo and expected win probability added
compute_mlb_elo <- function(games, k_factor = 6, hfa = 24, regress = 1 / 3) {
  games <- games[order(games$season, games$game_date, games$game_id), , drop = FALSE]
  teams <- unique(c(games$home_team, games$away_team))
  elo <- stats::setNames(rep(1500, length(teams)), teams)

  n <- nrow(games)
  home_pre <- numeric(n); away_pre <- numeric(n)
  home_post <- numeric(n); away_post <- numeric(n)
  home_wp <- numeric(n)

  prev_season <- NA_integer_
  for (i in seq_len(n)) {
    s <- games$season[i]
    if (!is.na(prev_season) && s != prev_season) {
      elo <- elo * (1 - regress) + 1500 * regress
    }
    prev_season <- s
    ht <- games$home_team[i]
    at <- games$away_team[i]
    eh <- elo[[ht]]
    ea <- elo[[at]]
    home_pre[i] <- eh
    away_pre[i] <- ea

    wp <- 1 / (1 + 10^(-(eh + hfa - ea) / 400))
    home_wp[i] <- wp
    res <- if (games$home_score[i] > games$away_score[i]) 1 else if (games$home_score[i] < games$away_score[i]) 0 else 0.5
    mov <- abs(games$home_score[i] - games$away_score[i])
    mult <- log(pmax(mov, 1) + 1) * (2.2 / ((if (res == 1) eh - ea else ea - eh) * 0.001 + 2.2))
    shift <- k_factor * mult * (res - wp)

    elo[[ht]] <- eh + shift
    elo[[at]] <- ea - shift
    home_post[i] <- elo[[ht]]
    away_post[i] <- elo[[at]]
  }

  games$home_pre_elo <- home_pre
  games$away_pre_elo <- away_pre
  games$home_post_elo <- home_post
  games$away_post_elo <- away_post
  games$home_win_prob <- home_wp
  games
}

#' Build team-game panel with strictly causal features and future-window targets
#'
#' @param games Data frame of completed regular-season games with Elo columns
#' @param min_games Integer minimum games before emitting features (default 10)
#' @return Data frame at team-game grain
build_team_game_panel <- function(games, min_games = 10L) {
  # Expand to 2 rows per game (home and away)
  home_rows <- data.frame(
    game_id = games$game_id,
    season = games$season,
    game_date = games$game_date,
    team = games$home_team,
    opp = games$away_team,
    is_home = 1L,
    rs = games$home_score,
    ra = games$away_score,
    rd = games$home_score - games$away_score,
    win = ifelse(games$home_score > games$away_score, 1, ifelse(games$home_score < games$away_score, 0, 0.5)),
    pre_elo = games$home_pre_elo,
    opp_pre_elo = games$away_pre_elo,
    post_elo = games$home_post_elo,
    elo_wp = games$home_win_prob,
    elo_exp_rd = (games$home_pre_elo + 24 - games$away_pre_elo) / 25,
    stringsAsFactors = FALSE
  )
  away_rows <- data.frame(
    game_id = games$game_id,
    season = games$season,
    game_date = games$game_date,
    team = games$away_team,
    opp = games$home_team,
    is_home = 0L,
    rs = games$away_score,
    ra = games$home_score,
    rd = games$away_score - games$home_score,
    win = ifelse(games$away_score > games$home_score, 1, ifelse(games$away_score < games$home_score, 0, 0.5)),
    pre_elo = games$away_pre_elo,
    opp_pre_elo = games$home_pre_elo,
    post_elo = games$away_post_elo,
    elo_wp = 1 - games$home_win_prob,
    elo_exp_rd = (games$away_pre_elo - (games$home_pre_elo + 24)) / 25,
    stringsAsFactors = FALSE
  )
  tg <- rbind(home_rows, away_rows)
  tg <- tg[order(tg$season, tg$team, tg$game_date, tg$game_id), , drop = FALSE]
  rownames(tg) <- NULL

  # Split by team-season to compute causal features and future targets
  splits <- split(seq_len(nrow(tg)), paste(tg$season, tg$team, sep = "_"))
  n <- nrow(tg)

  tg$game_num <- integer(n)
  tg$std_rd_pg <- rep(NA_real_, n)
  tg$pythag10 <- rep(NA_real_, n)
  tg$series_id <- character(n)
  tg$win10_beyond_elo <- rep(NA_real_, n)
  tg$rd10_beyond_elo <- rep(NA_real_, n)
  tg$rd5_beyond_elo <- rep(NA_real_, n)

  series_names <- c("elo", "rd", "rs", "ra", "win", "pythag10")
  measure_names <- c("roc10", "macd", "velocity", "acceleration", "ewma_change",
                     "zscore", "rsi", "growth", "kalman", "streak", "impulse")
  feat_cols <- as.vector(t(outer(series_names, measure_names, paste, sep = "__")))
  feat_mat <- matrix(NA_real_, nrow = n, ncol = length(feat_cols),
                     dimnames = list(NULL, feat_cols))

  for (idx in splits) {
    m <- length(idx)
    tg$game_num[idx] <- seq_len(m)

    # Season-to-date run differential per game (causal: 1..k)
    tg$std_rd_pg[idx] <- cumsum(tg$rd[idx]) / seq_len(m)

    # Rolling 10-game Pythagorean win % (causal: 1..k)
    py10 <- calc_rolling_pythag(tg$rs[idx], tg$ra[idx], window = 10L)
    tg$pythag10[idx] <- py10

    # Series block ID: consecutive games vs same opponent
    opps <- tg$opp[idx]
    ser_num <- cumsum(c(1L, opps[-1L] != opps[-m]))
    tg$series_id[idx] <- paste(tg$season[idx], tg$team[idx], ser_num, sep = "_")

    # Compute 11 measures on each of the 6 series
    s_list <- list(
      elo = tg$post_elo[idx],
      rd = tg$rd[idx],
      rs = tg$rs[idx],
      ra = tg$ra[idx],
      win = tg$win[idx],
      pythag10 = py10
    )
    for (sn in series_names) {
      m_list <- compute_11_measures(s_list[[sn]], min_games = min_games)
      for (mn in measure_names) {
        feat_mat[idx, paste0(sn, "__", mn)] <- m_list[[mn]]
      }
    }

    # Future targets: strictly games (k+1)..(k+h)
    w_diff <- tg$win[idx] - tg$elo_wp[idx]
    rd_diff <- tg$rd[idx] - tg$elo_exp_rd[idx]
    if (m > 10L) {
      for (k in seq_len(m - 10L)) {
        fut10 <- (k + 1L):(k + 10L)
        tg$win10_beyond_elo[idx[k]] <- mean(w_diff[fut10])
        tg$rd10_beyond_elo[idx[k]] <- mean(rd_diff[fut10])
      }
    }
    if (m > 5L) {
      for (k in seq_len(m - 5L)) {
        fut5 <- (k + 1L):(k + 5L)
        tg$rd5_beyond_elo[idx[k]] <- mean(rd_diff[fut5])
      }
    }
  }

  cbind(tg, as.data.frame(feat_mat, check.names = FALSE))
}

#' Block bootstrap CI for mean paired difference (se_base - se_full; positive = improvement)
block_boot_ci <- function(diff_vec, block_vec, n_boot = 2000L) {
  ok <- is.finite(diff_vec) & !is.na(block_vec)
  diff_vec <- diff_vec[ok]
  block_vec <- block_vec[ok]
  idx_by_blk <- split(seq_along(diff_vec), block_vec)
  nb <- length(idx_by_blk)
  blk_means <- vapply(idx_by_blk, function(ix) mean(diff_vec[ix]), numeric(1))
  blk_sizes <- vapply(idx_by_blk, length, integer(1))
  boot_vals <- numeric(n_boot)
  for (b in seq_len(n_boot)) {
    samp <- sample.int(nb, nb, replace = TRUE)
    boot_vals[b] <- sum(blk_means[samp] * blk_sizes[samp]) / sum(blk_sizes[samp])
  }
  qs <- stats::quantile(boot_vals, probs = c(0.025, 0.975), names = FALSE)
  list(mean = mean(diff_vec), ci_low = qs[1], ci_high = qs[2], n_blocks = nb, n_rows = length(diff_vec))
}

#' Leave-one-season-out evaluation for a single feature
loso_eval_feature <- function(df, feat_name, target_col = "win10_beyond_elo", n_boot = 2000L) {
  ok <- is.finite(df[[target_col]]) & is.finite(df$pre_elo) & is.finite(df$std_rd_pg) & is.finite(df[[feat_name]])
  d <- df[ok, , drop = FALSE]
  seasons <- sort(unique(d$season))
  base_pred <- rep(NA_real_, nrow(d))
  full_pred <- rep(NA_real_, nrow(d))
  for (s in seasons) {
    tr <- d$season != s
    te <- d$season == s
    m0 <- stats::lm(stats::as.formula(paste(target_col, "~ pre_elo + std_rd_pg")), data = d[tr, ])
    m1 <- stats::lm(stats::as.formula(paste(target_col, "~ pre_elo + std_rd_pg +", feat_name)), data = d[tr, ])
    base_pred[te] <- stats::predict(m0, newdata = d[te, ])
    full_pred[te] <- stats::predict(m1, newdata = d[te, ])
  }
  y <- d[[target_col]]
  se_base <- (y - base_pred)^2
  se_full <- (y - full_pred)^2
  mse_diff <- se_base - se_full
  ci_ts <- block_boot_ci(mse_diff, d$team_season, n_boot = n_boot)
  ci_ser <- block_boot_ci(mse_diff, d$series_id, n_boot = n_boot)
  rmse_base <- sqrt(mean(se_base))
  rmse_full <- sqrt(mean(se_full))
  list(
    feature = feat_name,
    n_rows = nrow(d),
    rmse_base = rmse_base,
    rmse_full = rmse_full,
    rmse_diff = rmse_base - rmse_full,
    mse_diff = ci_ts$mean,
    ci_ts_low = ci_ts$ci_low,
    ci_ts_high = ci_ts$ci_high,
    n_blocks_ts = ci_ts$n_blocks,
    ci_ser_low = ci_ser$ci_low,
    ci_ser_high = ci_ser$ci_high,
    n_blocks_ser = ci_ser$n_blocks
  )
}

#' Fit stage: screen features via LOSO and select top feature
run_fit <- function(panel, feat_names, target_col = "win10_beyond_elo", n_boot = 2000L) {
  screen_list <- lapply(feat_names, function(f) loso_eval_feature(panel, f, target_col, n_boot = n_boot))
  screen_df <- do.call(rbind, lapply(screen_list, function(x) {
    se <- (x$ci_ts_high - x$ci_ts_low) / (2 * 1.96)
    pval <- if (is.finite(se) && se > 0) 2 * stats::pnorm(-abs(x$mse_diff / se)) else 1.0
    data.frame(
      feature = x$feature, n_rows = x$n_rows, rmse_base = x$rmse_base,
      rmse_full = x$rmse_full, rmse_diff = x$rmse_diff, mse_diff = x$mse_diff,
      ci_ts_low = x$ci_ts_low, ci_ts_high = x$ci_ts_high, n_blocks_ts = x$n_blocks_ts,
      ci_ser_low = x$ci_ser_low, ci_ser_high = x$ci_ser_high, n_blocks_ser = x$n_blocks_ser,
      p_value = pval, stringsAsFactors = FALSE
    )
  }))
  screen_df$fdr_q <- stats::p.adjust(screen_df$p_value, method = "BH")
  screen_df <- screen_df[order(-screen_df$mse_diff), , drop = FALSE]
  list(screen_df = screen_df, best_feature = screen_df$feature[1])
}

#' Holdout stage: fit on panel_train, score once on panel_holdout
run_holdout <- function(panel_train, panel_holdout, feat_name, target_col = "win10_beyond_elo", n_boot = 2000L) {
  ok_tr <- is.finite(panel_train[[target_col]]) & is.finite(panel_train$pre_elo) &
    is.finite(panel_train$std_rd_pg) & is.finite(panel_train[[feat_name]])
  ok_te <- is.finite(panel_holdout[[target_col]]) & is.finite(panel_holdout$pre_elo) &
    is.finite(panel_holdout$std_rd_pg) & is.finite(panel_holdout[[feat_name]])
  m0 <- stats::lm(stats::as.formula(paste(target_col, "~ pre_elo + std_rd_pg")), data = panel_train[ok_tr, ])
  m1 <- stats::lm(stats::as.formula(paste(target_col, "~ pre_elo + std_rd_pg +", feat_name)), data = panel_train[ok_tr, ])
  p0 <- stats::predict(m0, newdata = panel_holdout[ok_te, ])
  p1 <- stats::predict(m1, newdata = panel_holdout[ok_te, ])
  y <- panel_holdout[[target_col]][ok_te]
  se0 <- (y - p0)^2
  se1 <- (y - p1)^2
  ci_ts <- block_boot_ci(se0 - se1, panel_holdout$team_season[ok_te], n_boot = n_boot)
  ci_ser <- block_boot_ci(se0 - se1, panel_holdout$series_id[ok_te], n_boot = n_boot)
  list(
    n_rows = sum(ok_te),
    rmse_base = sqrt(mean(se0)),
    rmse_full = sqrt(mean(se1)),
    rmse_diff = sqrt(mean(se0)) - sqrt(mean(se1)),
    mse_diff = ci_ts$mean,
    ci_ts = c(ci_ts$ci_low, ci_ts$ci_high),
    n_blocks_ts = ci_ts$n_blocks,
    ci_ser = c(ci_ser$ci_low, ci_ser$ci_high),
    n_blocks_ser = ci_ser$n_blocks,
    ok_te = ok_te
  )
}

#' Tune input: compute games + Elo + panel from raw games data.frame
tune_input <- function(games, min_games = 10L, blocked_seasons = integer()) {
  if (length(blocked_seasons) && any(games$season %in% blocked_seasons)) {
    stop("Refusing to process blocked season(s): ", paste(intersect(unique(games$season), blocked_seasons), collapse = ", "))
  }
  g_elo <- compute_mlb_elo(games)
  p <- build_team_game_panel(g_elo, min_games = min_games)
  p$team_season <- paste(p$season, p$team, sep = "_")
  p
}
