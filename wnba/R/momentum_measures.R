# ==============================================================================
# R/momentum_measures.R - WNBA Team Momentum Beyond Elo (kailot-harris/WNBA_analytics#262)
# Pure base R implementation (no external packages required).
# ==============================================================================

# Named constants (each cites its source)
MM_SEED <- 262L                          # docs/research/momentum_measures_rules.json: issue/seed
MM_HCA <- 2.40                           # config.R:252 (WNBA_HCA)
MM_MARGIN_SIGMA <- 14.0                  # config.R:216 (WNBA_MARGIN_SIGMA)
MM_ELO_INIT <- 1500.0                    # standard Elo baseline
MM_ELO_K <- 20.0                         # standard WNBA/NBA Elo K-factor
MM_ELO_CARRYOVER <- 0.75                 # standard 75% season carryover
MM_ELO_DIVISOR <- 28.0                   # Elo points to margin divisor
MM_SHORT_WIN <- 5L                       # docs/research/momentum_measures_rules.json: windows.short
MM_LONG_WIN <- 10L                       # docs/research/momentum_measures_rules.json: windows.long
MM_MIN_GAMES <- 10L                      # docs/research/momentum_measures_rules.json: windows.min_games
MM_MIN_Z_TEAMS <- 10L                    # docs/research/momentum_measures_rules.json: windows.min_z_teams
MM_IMPULSE_DECAY <- 0.85                 # NBA_analytics/tools/momentum_measures_study.R:90
MM_RIDGE_ALPHAS <- c(0.01, 0.1, 1.0)     # NBA_analytics/tools/momentum_measures_study.R:91
MM_COMM_CUP_FINALS <- c(                 # docs/research/home_advantage_study.md:91-98
  "401353913", "401430112", "401507376",
  "401677672", "401736430", "401857321"
)

MM_SERIES <- c(
  "elo", "margin", "ortg", "drtg", "net", "pace",
  "efg", "tov", "orb", "ftr", "efg_def", "tov_def", "orb_def", "ftr_def"
)
MM_MEASURES <- c(
  "roc5", "macd", "velocity", "acceleration", "ewma_change",
  "zscore", "rsi", "growth", "kalman", "streak", "impulse"
)
MM_FEATURES <- as.vector(t(outer(MM_SERIES, MM_MEASURES, paste, sep = "__")))

# ------------------------------------------------------------------------------
# Look-ahead guard: all tuning/training inputs must pass through tune_input()
# ------------------------------------------------------------------------------
tune_input <- function(df, blocked_seasons) {
  if (length(blocked_seasons) > 0 && any(df$season %in% blocked_seasons)) {
    bad <- sort(unique(df$season[df$season %in% blocked_seasons]))
    stop("tune_input: blocked_seasons present in input: ", paste(bad, collapse = ", "))
  }
  df
}

# ------------------------------------------------------------------------------
# Pure base R JSON writer (full precision, explicit null)
# ------------------------------------------------------------------------------
to_json_val <- function(x, indent = 0L) {
  pad <- paste(rep("  ", indent), collapse = "")
  pad1 <- paste(rep("  ", indent + 1L), collapse = "")
  if (is.null(x)) return("null")
  if (is.list(x)) {
    nms <- names(x)
    if (length(x) == 0L) return(if (is.null(nms)) "[]" else "{}")
    if (!is.null(nms) && any(nzchar(nms))) {
      parts <- vapply(seq_along(x), function(i) {
        k <- gsub('"', '\\"', nms[i], fixed = TRUE)
        paste0(pad1, '"', k, '": ', to_json_val(x[[i]], indent + 1L))
      }, character(1))
      return(paste0("{\n", paste(parts, collapse = ",\n"), "\n", pad, "}"))
    } else {
      parts <- vapply(x, function(el) paste0(pad1, to_json_val(el, indent + 1L)), character(1))
      return(paste0("[\n", paste(parts, collapse = ",\n"), "\n", pad, "]"))
    }
  }
  if (length(x) > 1L) {
    parts <- vapply(seq_along(x), function(i) to_json_val(x[i], indent + 1L), character(1))
    return(paste0("[", paste(parts, collapse = ", "), "]"))
  }
  if (length(x) == 0L) return("[]")
  if (is.na(x)) return("null")
  if (is.logical(x)) return(if (isTRUE(x)) "true" else "false")
  if (is.numeric(x)) {
    if (!is.finite(x)) return("null")
    return(formatC(x, digits = 15, format = "g"))
  }
  s <- as.character(x)
  s <- gsub("\\\\", "\\\\\\\\", s)
  s <- gsub('"', '\\\\"', s)
  s <- gsub("\n", "\\\\n", s, fixed = TRUE)
  s <- gsub("\r", "\\\\r", s, fixed = TRUE)
  s <- gsub("\t", "\\\\t", s, fixed = TRUE)
  paste0('"', s, '"')
}

write_json_exact <- function(x, path) {
  writeLines(to_json_val(x, 0L), con = path, useBytes = TRUE)
}

# ------------------------------------------------------------------------------
# Forward-only momentum measures on a single team's season vector v[1..n]
# ------------------------------------------------------------------------------
compute_11_measures <- function(v, short = MM_SHORT_WIN, long = MM_LONG_WIN,
                                min_g = MM_MIN_GAMES, decay = MM_IMPULSE_DECAY) {
  n <- length(v)
  out <- matrix(NA_real_, nrow = n, ncol = 11L)
  colnames(out) <- MM_MEASURES
  if (n < min_g) return(out)

  dv <- c(NA_real_, diff(v))
  alpha_ewma <- 2 / (short + 1)
  ewma_c <- rep(NA_real_, n)
  for (i in 2:n) {
    if (!is.na(dv[i])) {
      ewma_c[i] <- if (is.na(ewma_c[i - 1L])) dv[i] else alpha_ewma * dv[i] + (1 - alpha_ewma) * ewma_c[i - 1L]
    }
  }
  a_s <- 2 / (short + 1)
  a_l <- 2 / (long + 1)
  ema_s <- ema_l <- rep(NA_real_, n)
  ema_s[1] <- ema_l[1] <- v[1]
  for (i in 2:n) {
    ema_s[i] <- if (is.na(v[i])) ema_s[i - 1L] else a_s * v[i] + (1 - a_s) * ema_s[i - 1L]
    ema_l[i] <- if (is.na(v[i])) ema_l[i - 1L] else a_l * v[i] + (1 - a_l) * ema_l[i - 1L]
  }
  imp <- rep(0, n)
  for (i in 2:n) {
    imp[i] <- decay * imp[i - 1L] + ifelse(is.na(dv[i]), 0, dv[i])
  }

  for (k in min_g:n) {
    vk <- v[1:k]
    if (any(is.na(vk[(k - long + 1L):k]))) next
    out[k, 1L] <- v[k] - v[k - short + 1L]
    out[k, 2L] <- ema_s[k] - ema_l[k]
    xs <- seq_len(short)
    ys <- v[(k - short + 1L):k]
    out[k, 3L] <- sum((xs - mean(xs)) * (ys - mean(ys))) / sum((xs - mean(xs))^2)
    if (k >= 2L * short) {
      ys_prev <- v[(k - 2L * short + 1L):(k - short)]
      vel_prev <- sum((xs - mean(xs)) * (ys_prev - mean(ys_prev))) / sum((xs - mean(xs))^2)
      out[k, 4L] <- out[k, 3L] - vel_prev
    }
    out[k, 5L] <- ewma_c[k]
    sd_k <- stats::sd(vk, na.rm = TRUE)
    if (!is.na(sd_k) && sd_k > 1e-8) out[k, 6L] <- (v[k] - mean(vk, na.rm = TRUE)) / sd_k
    d_win <- dv[(k - long + 2L):k]
    gains <- sum(pmax(d_win, 0, na.rm = TRUE))
    losses <- sum(pmax(-d_win, 0, na.rm = TRUE))
    out[k, 7L] <- if (gains + losses > 1e-8) 100 * gains / (gains + losses) - 50 else 0
    out[k, 8L] <- mean(v[(k - short + 1L):k]) - mean(v[(k - long + 1L):k])
    out[k, 9L] <- 0.6 * out[k, 3L] + 0.4 * ewma_c[k]
    s <- 0L
    sgn <- sign(dv[k])
    if (!is.na(sgn) && sgn != 0) {
      j <- k
      while (j >= 2L && !is.na(dv[j]) && sign(dv[j]) == sgn) {
        s <- s + sgn
        j <- j - 1L
      }
    }
    out[k, 10L] <- s
    out[k, 11L] <- imp[k]
  }
  out
}

# ------------------------------------------------------------------------------
# Build team-game dataset with Elo, 154 forward-only features, and targets
# Excludes 2020 Bradenton bubble from Elo chain by default (include_2020 = FALSE)
# ------------------------------------------------------------------------------
build_momentum_dataset <- function(box_df, include_2020 = FALSE) {
  df <- box_df[box_df$season_type == 2 & !(as.character(box_df$game_id) %in% MM_COMM_CUP_FINALS), , drop = FALSE]
  if (!include_2020) {
    df <- df[df$season != 2020L, , drop = FALSE]
  }
  df$game_date <- as.Date(df$game_date)
  df <- df[order(df$game_date, df$game_id, df$team_id), , drop = FALSE]
  rownames(df) <- NULL

  poss <- df$field_goals_attempted - df$offensive_rebounds + df$turnovers + 0.44 * df$free_throws_attempted
  poss <- pmax(poss, 1.0)
  df$pace <- poss
  df$margin <- as.numeric(df$team_score - df$opponent_team_score)
  df$ortg <- 100 * as.numeric(df$team_score) / poss
  df$drtg <- 100 * as.numeric(df$opponent_team_score) / poss
  df$net <- df$ortg - df$drtg
  df$efg <- (df$field_goals_made + 0.5 * df$three_point_field_goals_made) / pmax(df$field_goals_attempted, 1)
  df$tov <- df$turnovers / poss
  df$ftr <- df$free_throws_attempted / pmax(df$field_goals_attempted, 1)

  opp_idx <- match(paste(df$game_id, df$opponent_team_id), paste(df$game_id, df$team_id))
  df$orb <- df$offensive_rebounds / pmax(df$offensive_rebounds + df$defensive_rebounds[opp_idx], 1)
  df$efg_def <- df$efg[opp_idx]
  df$tov_def <- df$tov[opp_idx]
  df$orb_def <- df$orb[opp_idx]
  df$ftr_def <- df$ftr[opp_idx]

  n <- nrow(df)
  df$elo_pre <- NA_real_
  df$elo_post <- NA_real_
  df$opp_elo_pre <- NA_real_
  df$elo <- NA_real_

  elo_map <- list()
  seasons_sorted <- sort(unique(df$season))

  for (s in seasons_sorted) {
    idx_s <- which(df$season == s)
    gids <- unique(df$game_id[idx_s])
    teams_s <- unique(as.character(df$team_id[idx_s]))
    for (tm in teams_s) {
      if (is.null(elo_map[[tm]])) {
        elo_map[[tm]] <- MM_ELO_INIT
      } else {
        elo_map[[tm]] <- MM_ELO_CARRYOVER * (elo_map[[tm]] - MM_ELO_INIT) + MM_ELO_INIT
      }
    }
    for (gid in gids) {
      rows_g <- idx_s[df$game_id[idx_s] == gid]
      if (length(rows_g) != 2L) next
      r1 <- rows_g[1L]; r2 <- rows_g[2L]
      t1 <- as.character(df$team_id[r1]); t2 <- as.character(df$team_id[r2])
      e1 <- elo_map[[t1]]; e2 <- elo_map[[t2]]
      df$elo_pre[r1] <- e1; df$opp_elo_pre[r1] <- e2
      df$elo_pre[r2] <- e2; df$opp_elo_pre[r2] <- e1

      h1 <- ifelse(df$team_home_away[r1] == "home", 1.0, -1.0)
      exp_m1 <- (e1 - e2) / MM_ELO_DIVISOR + MM_HCA * h1
      p1 <- stats::pnorm(exp_m1 / MM_MARGIN_SIGMA)
      w1 <- as.numeric(df$team_score[r1] > df$team_score[r2])
      delta <- MM_ELO_K * (w1 - p1)

      elo_map[[t1]] <- e1 + delta
      elo_map[[t2]] <- e2 - delta
      df$elo_post[r1] <- elo_map[[t1]]
      df$elo_post[r2] <- elo_map[[t2]]
      df$elo[r1] <- elo_map[[t1]]
      df$elo[r2] <- elo_map[[t2]]
    }
  }

  df$season_net_rtg <- NA_real_
  df$team_game_num <- NA_integer_
  feat_mat <- matrix(NA_real_, nrow = n, ncol = length(MM_FEATURES))
  colnames(feat_mat) <- MM_FEATURES

  ts_keys <- paste(df$team_id, df$season, sep = "_")
  for (key in unique(ts_keys)) {
    idx <- which(ts_keys == key)
    k_n <- length(idx)
    df$team_game_num[idx] <- seq_len(k_n)
    df$season_net_rtg[idx] <- cumsum(df$net[idx]) / seq_len(k_n)
    for (s_i in seq_along(MM_SERIES)) {
      ser <- MM_SERIES[s_i]
      m11 <- compute_11_measures(df[[ser]][idx])
      cols <- ((s_i - 1L) * 11L + 1L):(s_i * 11L)
      feat_mat[idx, cols] <- m11
    }
  }

  # C1: Cross-team z-score on date d using each team's LATEST state on or before d within season s
  z_mat <- matrix(NA_real_, nrow = n, ncol = length(MM_FEATURES))
  colnames(z_mat) <- MM_FEATURES
  for (s in seasons_sorted) {
    idx_s <- which(df$season == s)
    dates_s <- sort(unique(df$game_date[idx_s]))
    teams_s <- unique(as.character(df$team_id[idx_s]))
    latest_state <- matrix(NA_real_, nrow = length(teams_s), ncol = length(MM_FEATURES))
    rownames(latest_state) <- teams_s
    for (d in dates_s) {
      idx_d <- idx_s[df$game_date[idx_s] == d]
      for (r in idx_d) {
        tm <- as.character(df$team_id[r])
        latest_state[tm, ] <- feat_mat[r, ]
      }
      for (j in seq_len(ncol(feat_mat))) {
        vals_pool <- latest_state[, j]
        ok_pool <- !is.na(vals_pool)
        if (sum(ok_pool) >= MM_MIN_Z_TEAMS) {
          mu <- mean(vals_pool[ok_pool])
          sd_v <- stats::sd(vals_pool[ok_pool])
          if (!is.na(sd_v) && sd_v > 1e-8) {
            z_mat[idx_d, j] <- (feat_mat[idx_d, j] - mu) / sd_v
          }
        }
      }
    }
  }

  df$home_sign <- ifelse(df$team_home_away == "home", 1.0, -1.0)
  df$exp_margin_pre <- (df$elo_pre - df$opp_elo_pre) / MM_ELO_DIVISOR + MM_HCA * df$home_sign
  df$margin_beyond_elo <- df$margin - df$exp_margin_pre
  df$win <- as.numeric(df$team_score > df$opponent_team_score)

  df$net5_beyond_elo <- NA_real_
  df$net1_beyond_elo <- NA_real_
  df$next_game_win <- NA_real_
  df$next_elo_diff <- NA_real_

  for (key in unique(ts_keys)) {
    idx <- which(ts_keys == key)
    k_n <- length(idx)
    if (k_n < 2L) next
    for (i in seq_len(k_n - 1L)) {
      r_curr <- idx[i]
      r_next1 <- idx[i + 1L]
      df$net1_beyond_elo[r_curr] <- df$margin_beyond_elo[r_next1]
      df$next_game_win[r_curr] <- df$win[r_next1]
      df$next_elo_diff[r_curr] <- (df$elo_post[r_curr] - df$opp_elo_pre[r_next1]) / MM_ELO_DIVISOR + MM_HCA * df$home_sign[r_next1]
      if (i + 5L <= k_n) {
        r_next5 <- idx[(i + 1L):(i + 5L)]
        df$net5_beyond_elo[r_curr] <- mean(df$margin_beyond_elo[r_next5])
      }
    }
  }

  df$team_season <- ts_keys
  df$team_week <- paste(df$team_id, df$season, format(df$game_date, "%W"), sep = "_")
  cbind(df, as.data.frame(z_mat))
}

# ------------------------------------------------------------------------------
# Helpers: ridge, AUC, log-loss, R2, block bootstrap
# ------------------------------------------------------------------------------
fit_ridge <- function(X, y, alpha) {
  n <- nrow(X)
  p <- ncol(X)
  if (n == 0L) return(rep(0, p))
  lambda <- max(alpha * n, 1e-4)
  XtX <- crossprod(X) + diag(lambda, p)
  solve(XtX, crossprod(X, y))
}

calc_auc <- function(y, p) {
  ok <- !is.na(y) & !is.na(p)
  y <- y[ok]; p <- p[ok]
  n1 <- sum(y == 1); n0 <- sum(y == 0)
  if (n1 == 0L || n0 == 0L) return(NA_real_)
  r <- rank(p)
  (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}

calc_logloss <- function(y, p) {
  p <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  -mean(y * log(p) + (1 - y) * log(1 - p))
}

calc_r2 <- function(y, pred) {
  1 - sum((y - pred)^2) / sum((y - mean(y))^2)
}

block_boot_ci <- function(err_base, err_mod, blocks, n_boot = 2000L) {
  u_blk <- unique(blocks)
  nb <- length(u_blk)
  blk_idx <- split(seq_along(blocks), blocks)
  diffs <- numeric(n_boot)
  for (b in seq_len(n_boot)) {
    samp <- sample(u_blk, nb, replace = TRUE)
    idx <- unlist(blk_idx[samp], use.names = FALSE)
    diffs[b] <- sqrt(mean(err_base[idx]^2)) - sqrt(mean(err_mod[idx]^2))
  }
  qs <- stats::quantile(diffs, c(0.025, 0.975), names = FALSE)
  list(
    mean = sqrt(mean(err_base^2)) - sqrt(mean(err_mod^2)),
    ci_low = qs[1],
    ci_high = qs[2],
    half_width = (qs[2] - qs[1]) / 2,
    n_blocks = nb
  )
}

# C3: Inner LOSO CV for top four individual features by correlation and MM_RIDGE_ALPHAS
select_nested_ridge <- function(df_tr, tr_seasons, base_preds_tr) {
  scores <- vapply(seq_along(MM_FEATURES), function(j) {
    f <- MM_FEATURES[j]
    ok <- !is.na(df_tr[[f]])
    if (sum(ok) < 20L) return(-Inf)
    abs(stats::cor(df_tr[[f]][ok], df_tr$net5_beyond_elo[ok]))
  }, numeric(1))
  top_feats <- MM_FEATURES[order(scores, decreasing = TRUE)[1:4]]

  best_alpha <- MM_RIDGE_ALPHAS[2L]
  best_rmse <- Inf
  for (a in MM_RIDGE_ALPHAS) {
    errs <- numeric(0)
    for (s_in in tr_seasons) {
      in_tr <- df_tr$season != s_in
      in_te <- df_tr$season == s_in
      ok_tr <- in_tr & stats::complete.cases(df_tr[, top_feats, drop = FALSE])
      ok_te <- in_te & stats::complete.cases(df_tr[, top_feats, drop = FALSE])
      if (sum(ok_tr) < 20L || sum(ok_te) == 0L) next
      X_tr <- as.matrix(df_tr[ok_tr, top_feats, drop = FALSE])
      y_tr <- df_tr$net5_beyond_elo[ok_tr] - base_preds_tr[ok_tr]
      b_r <- fit_ridge(X_tr, y_tr, alpha = a)
      p_te <- base_preds_tr[ok_te] + as.vector(as.matrix(df_tr[ok_te, top_feats, drop = FALSE]) %*% b_r)
      errs <- c(errs, df_tr$net5_beyond_elo[ok_te] - p_te)
    }
    if (length(errs) > 0L) {
      r_a <- sqrt(mean(errs^2))
      if (r_a < best_rmse) {
        best_rmse <- r_a
        best_alpha <- a
      }
    }
  }
  list(top_feats = top_feats, alpha = best_alpha)
}

# ------------------------------------------------------------------------------
# Fit stage (LOSO over fit_seasons)
# ------------------------------------------------------------------------------
run_fit <- function(df, fit_seasons, n_boot = 2000L, n_perm = 200L, seed = MM_SEED) {
  set.seed(seed)
  blocked <- setdiff(unique(df$season), fit_seasons)
  df_fit <- tune_input(df[df$season %in% fit_seasons, , drop = FALSE], blocked)
  df_fit <- df_fit[!is.na(df_fit$net5_beyond_elo) & !is.na(df_fit$elo_post) & !is.na(df_fit$season_net_rtg), , drop = FALSE]

  n <- nrow(df_fit)
  pred_base <- rep(NA_real_, n)
  oof_single <- matrix(NA_real_, nrow = n, ncol = length(MM_FEATURES))
  colnames(oof_single) <- MM_FEATURES
  pred_ridge <- rep(NA_real_, n)
  selected_feats <- list()
  selected_alphas <- numeric(0)

  for (s in fit_seasons) {
    tr <- df_fit$season != s
    te <- df_fit$season == s
    if (sum(te) == 0L || sum(tr) < 20L) next

    m_base <- stats::lm(net5_beyond_elo ~ elo_post + season_net_rtg, data = df_fit[tr, ])
    base_tr <- stats::predict(m_base, newdata = df_fit[tr, ])
    pred_base[te] <- stats::predict(m_base, newdata = df_fit[te, ])

    for (j in seq_along(MM_FEATURES)) {
      f <- MM_FEATURES[j]
      ok_tr <- tr & !is.na(df_fit[[f]])
      ok_te <- te & !is.na(df_fit[[f]])
      if (sum(ok_tr) < 20L || sum(ok_te) == 0L) next
      X_tr <- cbind(1, df_fit$elo_post[ok_tr], df_fit$season_net_rtg[ok_tr], df_fit[[f]][ok_tr])
      beta <- stats::lm.fit(X_tr, df_fit$net5_beyond_elo[ok_tr])$coefficients
      beta[is.na(beta)] <- 0
      X_te <- cbind(1, df_fit$elo_post[ok_te], df_fit$season_net_rtg[ok_te], df_fit[[f]][ok_te])
      oof_single[ok_te, j] <- as.vector(X_te %*% beta)
    }

    sel <- select_nested_ridge(df_fit[tr, , drop = FALSE], setdiff(fit_seasons, s), base_tr)
    top_feats <- sel$top_feats
    selected_feats[[as.character(s)]] <- top_feats
    selected_alphas[as.character(s)] <- sel$alpha

    ok_tr_r <- tr & stats::complete.cases(df_fit[, top_feats, drop = FALSE])
    ok_te_r <- te & stats::complete.cases(df_fit[, top_feats, drop = FALSE])
    if (sum(ok_tr_r) >= 20L && sum(ok_te_r) > 0L) {
      X_r_tr <- as.matrix(df_fit[ok_tr_r, top_feats, drop = FALSE])
      y_r_tr <- df_fit$net5_beyond_elo[ok_tr_r] - stats::predict(m_base, newdata = df_fit[ok_tr_r, ])
      beta_r <- fit_ridge(X_r_tr, y_r_tr, alpha = sel$alpha)
      X_r_te <- as.matrix(df_fit[ok_te_r, top_feats, drop = FALSE])
      pred_ridge[ok_te_r] <- pred_base[ok_te_r] + as.vector(X_r_te %*% beta_r)
    }
  }

  # C1: Evaluate ONLY on non-NA rows (no silent fallback to pred_base)
  eval_idx <- !is.na(pred_base) & !is.na(pred_ridge)
  n_eval <- sum(eval_idx)
  n_dropped_na <- n - n_eval
  y_ev <- df_fit$net5_beyond_elo[eval_idx]
  pb_ev <- pred_base[eval_idx]
  pr_ev <- pred_ridge[eval_idx]
  err_base <- y_ev - pb_ev
  err_ridge <- y_ev - pr_ev

  ci_ts <- block_boot_ci(err_base, err_ridge, df_fit$team_season[eval_idx], n_boot)
  ci_tw <- block_boot_ci(err_base, err_ridge, df_fit$team_week[eval_idx], n_boot)

  # Block-bootstrap BH-FDR for single features (using 200 resamples for speed)
  n_boot_fdr <- min(n_boot, 200L)
  pvals <- vapply(seq_along(MM_FEATURES), function(j) {
    ok <- eval_idx & !is.na(oof_single[, j])
    if (sum(ok) < 30L) return(1.0)
    eb <- df_fit$net5_beyond_elo[ok] - pred_base[ok]
    ef <- df_fit$net5_beyond_elo[ok] - oof_single[ok, j]
    ci_f <- block_boot_ci(eb, ef, df_fit$team_season[ok], n_boot_fdr)
    se_f <- (ci_f$ci_high - ci_f$ci_low) / (2 * 1.96)
    if (!is.finite(se_f) || se_f <= 1e-12) return(1.0)
    2 * stats::pnorm(-abs(ci_f$mean / se_f))
  }, numeric(1))
  fdr <- stats::p.adjust(pvals, method = "BH")

  # C5: Out-of-sample permutation baseline (refit & re-select inside each permutation, compare vs pb_p)
  obs_diff <- sqrt(mean(err_base^2)) - sqrt(mean(err_ridge^2))
  perm_diffs <- numeric(n_perm)
  date_groups <- split(seq_len(n), df_fit$game_date)
  for (p_i in seq_len(n_perm)) {
    df_p <- df_fit
    for (g_idx in date_groups) {
      if (length(g_idx) > 1L) df_p$net5_beyond_elo[g_idx] <- sample(df_p$net5_beyond_elo[g_idx])
    }
    pb_p <- rep(NA_real_, n)
    pr_p <- rep(NA_real_, n)
    for (s in fit_seasons) {
      tr <- df_p$season != s; te <- df_p$season == s
      if (sum(te) == 0L || sum(tr) < 20L) next
      mb_p <- stats::lm(net5_beyond_elo ~ elo_post + season_net_rtg, data = df_p[tr, ])
      base_tr_p <- stats::predict(mb_p, newdata = df_p[tr, ])
      pb_p[te] <- stats::predict(mb_p, newdata = df_p[te, ])
      sel_p <- select_nested_ridge(df_p[tr, , drop = FALSE], setdiff(fit_seasons, s), base_tr_p)
      tf_p <- sel_p$top_feats
      ok_tr_p <- tr & stats::complete.cases(df_p[, tf_p, drop = FALSE])
      ok_te_p <- te & stats::complete.cases(df_p[, tf_p, drop = FALSE])
      if (sum(ok_tr_p) >= 20L && sum(ok_te_p) > 0L) {
        br_p <- fit_ridge(as.matrix(df_p[ok_tr_p, tf_p, drop = FALSE]),
                          df_p$net5_beyond_elo[ok_tr_p] - base_tr_p[ok_tr_p[tr]],
                          alpha = sel_p$alpha)
        pr_p[ok_te_p] <- pb_p[ok_te_p] + as.vector(as.matrix(df_p[ok_te_p, tf_p, drop = FALSE]) %*% br_p)
      }
    }
    ok_p <- !is.na(pb_p) & !is.na(pr_p)
    if (sum(ok_p) > 0L) {
      perm_diffs[p_i] <- sqrt(mean((df_p$net5_beyond_elo[ok_p] - pb_p[ok_p])^2)) -
                         sqrt(mean((df_p$net5_beyond_elo[ok_p] - pr_p[ok_p])^2))
    }
  }
  perm_p <- (sum(perm_diffs >= obs_diff) + 1) / (n_perm + 1)

  # Selection stability
  all_sel <- unlist(selected_feats, use.names = FALSE)
  stab <- sort(table(all_sel) / length(selected_feats), decreasing = TRUE)
  top_stab <- as.list(as.numeric(stab[seq_len(min(5L, length(stab)))]))
  names(top_stab) <- names(stab)[seq_len(min(5L, length(stab)))]

  list(
    n_total = n,
    n_eval = n_eval,
    n_dropped_na = n_dropped_na,
    rmse_base = sqrt(mean(err_base^2)),
    rmse_ridge = sqrt(mean(err_ridge^2)),
    rmse_diff = obs_diff,
    mae_base = mean(abs(err_base)),
    mae_ridge = mean(abs(err_ridge)),
    r2_base = calc_r2(y_ev, pb_ev),
    r2_ridge = calc_r2(y_ev, pr_ev),
    ci_team_season = ci_ts,
    ci_team_week = ci_tw,
    detectable_size = max(ci_ts$half_width, ci_tw$half_width),
    perm_p = perm_p,
    n_fdr_sig = sum(fdr < 0.05, na.rm = TRUE),
    selected_feats = selected_feats,
    selection_stability = top_stab,
    df_fit = df_fit,
    pred_base = pred_base,
    pred_ridge = pred_ridge
  )
}

# ------------------------------------------------------------------------------
# Holdout stage
# ------------------------------------------------------------------------------
run_holdout <- function(df, fit_seasons, holdout_season, n_boot = 2000L, seed = MM_SEED) {
  set.seed(seed)
  df_tr <- tune_input(df[df$season %in% fit_seasons, , drop = FALSE], holdout_season)
  df_tr <- df_tr[!is.na(df_tr$net5_beyond_elo) & !is.na(df_tr$elo_post) & !is.na(df_tr$season_net_rtg), , drop = FALSE]
  df_ho <- df[df$season == holdout_season & !is.na(df$net5_beyond_elo) & !is.na(df$elo_post) & !is.na(df$season_net_rtg), , drop = FALSE]

  m_base <- stats::lm(net5_beyond_elo ~ elo_post + season_net_rtg, data = df_tr)
  base_tr <- stats::predict(m_base, newdata = df_tr)
  pred_base <- stats::predict(m_base, newdata = df_ho)

  sel <- select_nested_ridge(df_tr, fit_seasons, base_tr)
  top_feats <- sel$top_feats

  ok_tr <- stats::complete.cases(df_tr[, top_feats, drop = FALSE])
  ok_ho <- stats::complete.cases(df_ho[, top_feats, drop = FALSE])
  X_tr <- as.matrix(df_tr[ok_tr, top_feats, drop = FALSE])
  y_tr <- df_tr$net5_beyond_elo[ok_tr] - base_tr[ok_tr]
  beta_r <- fit_ridge(X_tr, y_tr, alpha = sel$alpha)

  pred_ridge <- rep(NA_real_, nrow(df_ho))
  if (sum(ok_ho) > 0L) {
    pred_ridge[ok_ho] <- pred_base[ok_ho] + as.vector(as.matrix(df_ho[ok_ho, top_feats, drop = FALSE]) %*% beta_r)
  }

  eval_idx <- !is.na(pred_base) & !is.na(pred_ridge)
  n_eval <- sum(eval_idx)
  n_dropped_na <- nrow(df_ho) - n_eval
  y_ev <- df_ho$net5_beyond_elo[eval_idx]
  pb_ev <- pred_base[eval_idx]
  pr_ev <- pred_ridge[eval_idx]
  err_base <- y_ev - pb_ev
  err_ridge <- y_ev - pr_ev

  ci_ts <- block_boot_ci(err_base, err_ridge, df_ho$team_season[eval_idx], n_boot)
  ci_tw <- block_boot_ci(err_base, err_ridge, df_ho$team_week[eval_idx], n_boot)

  list(
    n_total = nrow(df_ho),
    n_eval = n_eval,
    n_dropped_na = n_dropped_na,
    rmse_base = sqrt(mean(err_base^2)),
    rmse_ridge = sqrt(mean(err_ridge^2)),
    rmse_diff = sqrt(mean(err_base^2)) - sqrt(mean(err_ridge^2)),
    mae_base = mean(abs(err_base)),
    mae_ridge = mean(abs(err_ridge)),
    r2_base = calc_r2(y_ev, pb_ev),
    r2_ridge = calc_r2(y_ev, pr_ev),
    ci_team_season = ci_ts,
    ci_team_week = ci_tw,
    detectable_size = max(ci_ts$half_width, ci_tw$half_width),
    top_feats = top_feats,
    alpha = sel$alpha,
    df_ho = df_ho,
    pred_base = pred_base,
    pred_ridge = pred_ridge
  )
}
