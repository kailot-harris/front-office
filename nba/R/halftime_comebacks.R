# ==============================================================================
# R/halftime_comebacks.R - halftime state, expectation and comeback measures
# (front-office#380)
#
# Question (from the owner's professor, 2026-12-10): which NBA teams are more
# likely to come back in the second half when trailing at halftime, and is that
# a team trait beyond overall strength?
#
# Pure functions. The study (tools/halftime_comeback_study.R) and the published
# file (build_halftime_comebacks.R) both call these, so the numbers on the site
# and in the study come from one definition. Tested by
# tests/test_halftime_comebacks.R.
#
#   hc_game_states()      one row per game from play-by-play: score at the end
#                         of the second period and at the end of the game.
#   hc_elo_pregame()      pre-game Elo for both sides (R/elo.R rules), chained
#                         across seasons with the 0.75 carry-over.
#   hc_team_games()       two rows per game (one per team): halftime margin,
#                         second-half margin, final margin, venue, pre-game
#                         Elo margin, opponent, result.
#   hc_fit() / hc_predict()
#                         the expectation: chance to win (logistic) and expected
#                         second-half margin (least squares), given halftime
#                         margin, venue and pre-game Elo margin. Every term is
#                         odd (flips sign with the side), there is no
#                         intercept, so the two teams' chances add to 1 and
#                         their expected margins to 0.
#   hc_calibration()      predicted vs actual by halftime-margin bin.
#   hc_team_measures()    per team, trailing and leading: games, wins,
#                         expected wins, wins minus expected, second-half
#                         margin minus expected.
#   hc_split_half()       #253 / #335 reliability method on team-seasons.
#   hc_deficit_table()    the league table by halftime deficit.
#
# Margins are always from the team's side: halftime margin < 0 means the team
# trailed at the half. Games tied at the half are in neither group.
# No betting language: "chance to win", "expected", "margin".
# ==============================================================================

HC_BINS        <- c(1, 6, 11, 16, Inf)          # deficit bins 1-5, 6-10, 11-15, 16+
HC_BIN_LABELS  <- c("1-5", "6-10", "11-15", "16+")
HC_MIN_KEYS    <- 30L                           # fewest team-seasons for a curve point (#253)
HC_BAR_RANKED  <- 0.7
HC_BAR_EARLY   <- 0.5
HC_TERMS       <- c("ht_margin", "ht_cubic", "pre_margin", "venue_sign")

`%||%` <- function(a, b) if (is.null(a)) b else a

# ---- Halftime state from play-by-play -----------------------------------------

#' Score (home, away) at a marker play: the "End Period" row of period 2 or the
#' "End Game" row. ESPN feeds sometimes append late rows (substitutions) after
#' the marker with stale scores and higher sequence numbers, so the last row is
#' not trusted. Without a marker, the highest score in `g` is used (scores only
#' rise). NA when `g` has no rows.
hc_score_at <- function(g, type_text, period, marker) {
  if (!nrow(g)) return(c(NA_real_, NA_real_))
  mk <- which(type_text %in% marker & g$period_number == period)
  if (length(mk)) {
    r <- mk[length(mk)]
    return(c(g$home_score[r], g$away_score[r]))
  }
  c(max(g$home_score, na.rm = TRUE), max(g$away_score, na.rm = TRUE))
}

#' One row per game: scores at the end of period 2 and at the end of the game.
#' `pbp` is an ESPN/hoopR play-by-play table. Regular season only
#' (season_type 2). A game is kept only when it has plays after period 2 and
#' its final score is not tied. Returns attr "dropped" with counts.
hc_game_states <- function(pbp) {
  need <- c("game_id", "season_type", "period_number", "home_score", "away_score",
            "sequence_number", "game_date", "home_team_abbrev", "away_team_abbrev")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop("hc_game_states(): play-by-play lacks ", paste(miss, collapse = ", "))
  keep <- c(need, intersect("type_text", names(pbp)))
  p <- as.data.frame(pbp[as.integer(pbp$season_type) == 2L, keep, drop = FALSE])
  if (!"type_text" %in% names(p)) p$type_text <- NA_character_
  p$seq <- suppressWarnings(as.numeric(p$sequence_number))
  p$period_number <- as.integer(p$period_number)
  p$home_score <- as.numeric(p$home_score)
  p$away_score <- as.numeric(p$away_score)
  p <- p[order(p$game_id, p$period_number, p$seq), , drop = FALSE]
  by_game <- split(p, as.character(p$game_id))
  rows <- lapply(by_game, function(g) {
    first_half <- g[g$period_number <= 2L, , drop = FALSE]
    h <- hc_score_at(first_half, g$type_text[g$period_number <= 2L], 2L, "End Period")
    f <- hc_score_at(g, g$type_text, max(g$period_number), "End Game")
    data.frame(
      game_id = as.character(g$game_id[1]),
      game_date = as.Date(g$game_date[1]),
      home = as.character(g$home_team_abbrev[1]),
      away = as.character(g$away_team_abbrev[1]),
      ht_home = h[1], ht_away = h[2],
      final_home = f[1], final_away = f[2],
      periods = max(g$period_number),
      stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  if (is.null(out)) out <- data.frame()
  short <- is.na(out$ht_home) | out$periods < 4L
  tied <- !short & out$final_home == out$final_away
  dropped <- list(no_second_half = sum(short), tied_final = sum(tied))
  out <- out[!short & !tied, , drop = FALSE]
  attr(out, "dropped") <- dropped
  out
}

# ---- Pre-game strength (Elo) -----------------------------------------------------

#' Pre-game Elo for every game in `results`, chained across seasons in order.
#' `results`: season, game_id, game_date, home, away, home_pts, away_pts,
#' neutral. The first season starts flat at 1500; each later season starts at
#' the carry-over of the previous season's finals (R/elo.R). Returns game_id,
#' home_elo_pre, away_elo_pre, seed_method.
hc_elo_pregame <- function(results) {
  results <- as.data.frame(results, stringsAsFactors = FALSE)
  seasons <- sort(unique(results$season))
  seed <- NULL
  out <- list(); seeds <- list()
  for (s in seasons) {
    seeds[[as.character(s)]] <- seed
    g <- results[results$season == s, , drop = FALSE]
    played <- elo_run_games(g[, c("game_id", "game_date", "home", "away", "home_pts", "away_pts", "neutral")],
                            seed = seed)
    out[[as.character(s)]] <- data.frame(
      game_id = as.character(played$game_id), home_elo_pre = played$home_elo_pre,
      away_elo_pre = played$away_elo_pre,
      seed_method = if (is.null(seed)) "flat_1500" else sprintf("prior_season_carry_%.2f", ELO_CARRY),
      stringsAsFactors = FALSE)
    seed <- elo_carry_over(attr(played, "final"))
  }
  res <- do.call(rbind, out)
  rownames(res) <- NULL
  attr(res, "seeds") <- seeds        # starting rating of each season (NULL = flat)
  res
}

# ---- Team-game table --------------------------------------------------------------

#' Two rows per game. `states` from hc_game_states() plus a `season` column;
#' `elo` from hc_elo_pregame(); `neutral_ids` the game ids played at a neutral
#' site. pre_margin is the Elo gap in points, home court included:
#' (elo - opp_elo + 100 x venue_sign) / 28.
hc_team_games <- function(states, elo, neutral_ids = character(0)) {
  s <- merge(states, elo[, c("game_id", "home_elo_pre", "away_elo_pre")], by = "game_id")
  neutral <- s$game_id %in% neutral_ids
  side <- function(home_side) {
    sg <- if (home_side) 1 else -1
    vs <- ifelse(neutral, 0, sg)
    elo_t <- if (home_side) s$home_elo_pre else s$away_elo_pre
    elo_o <- if (home_side) s$away_elo_pre else s$home_elo_pre
    ht <- sg * (s$ht_home - s$ht_away)
    fin <- sg * (s$final_home - s$final_away)
    data.frame(
      season = s$season, game_id = s$game_id, game_date = as.Date(s$game_date),
      team = if (home_side) s$home else s$away, opponent = if (home_side) s$away else s$home,
      venue = ifelse(neutral, "neutral", if (home_side) "home" else "away"),
      venue_sign = vs,
      ht_margin = ht, final_margin = fin, sh_margin = fin - ht,
      win = as.integer(fin > 0), overtime = s$periods > 4L,
      elo_pre = elo_t, opp_elo_pre = elo_o,
      pre_margin = (elo_t - elo_o + ELO_HOME_ADV * vs) / ELO_POINTS_PER_MARGIN_POINT,
      stringsAsFactors = FALSE)
  }
  tg <- rbind(side(TRUE), side(FALSE))
  tg <- tg[order(tg$season, tg$game_date, tg$game_id, tg$team), , drop = FALSE]
  tg$state <- ifelse(tg$ht_margin < 0, "trailing", ifelse(tg$ht_margin > 0, "leading", "tied"))
  rownames(tg) <- NULL
  tg
}

# ---- Expectation --------------------------------------------------------------------

#' Odd model terms. ht_cubic = ht^3 / 100 lets the halftime effect bend at large
#' margins while keeping the two sides mirror images.
hc_design <- function(tg) {
  cbind(ht_margin = tg$ht_margin, ht_cubic = tg$ht_margin^3 / 100,
        pre_margin = tg$pre_margin, venue_sign = tg$venue_sign)
}

#' Fit the expectation on `tg` (rows from past seasons only). One row per game is
#' used (the row whose team is listed first alphabetically), so no game counts
#' twice. Returns coefficients for the logistic chance-to-win model and the
#' least-squares second-half margin model, plus the residual standard deviation.
hc_fit <- function(tg) {
  one <- tg[tg$team < tg$opponent, , drop = FALSE]
  X <- hc_design(one)
  wfit <- stats::glm.fit(X, one$win, family = stats::binomial())
  mfit <- stats::lm.fit(X, one$sh_margin)
  list(win = stats::setNames(as.numeric(wfit$coefficients), colnames(X)),
       margin = stats::setNames(as.numeric(mfit$coefficients), colnames(X)),
       margin_sd = sqrt(sum(mfit$residuals^2) / (nrow(X) - ncol(X))),
       n_games = nrow(one),
       seasons = sort(unique(one$season)))
}

#' Add p_win and exp_sh (expected second-half margin) to `tg`.
hc_predict <- function(fit, tg) {
  X <- hc_design(tg)
  tg$p_win <- as.numeric(stats::plogis(X %*% fit$win[colnames(X)]))
  tg$exp_sh <- as.numeric(X %*% fit$margin[colnames(X)])
  tg
}

#' Leave-one-season-out predictions: each season's rows are predicted by a fit
#' on every other season in `tg`.
hc_predict_loso <- function(tg) {
  out <- lapply(sort(unique(tg$season)), function(s) {
    hc_predict(hc_fit(tg[tg$season != s, , drop = FALSE]), tg[tg$season == s, , drop = FALSE])
  })
  do.call(rbind, out)
}

hc_deficit_bin <- function(ht_margin) {
  d <- -ht_margin
  as.character(cut(d, breaks = c(HC_BINS[1], HC_BINS[-1]), labels = HC_BIN_LABELS, right = FALSE))
}

#' Predicted vs actual among trailing rows, overall and by deficit bin.
hc_calibration <- function(tg) {
  tr <- tg[tg$state == "trailing", , drop = FALSE]
  tr$bin <- hc_deficit_bin(tr$ht_margin)
  one <- function(d, label) {
    data.frame(bin = label, games = nrow(d), wins = sum(d$win),
               actual_win_rate = mean(d$win), predicted_win_rate = mean(d$p_win),
               actual_sh_margin = mean(d$sh_margin), predicted_sh_margin = mean(d$exp_sh),
               brier = mean((d$p_win - d$win)^2), stringsAsFactors = FALSE)
  }
  rbind(one(tr, "all"), do.call(rbind, lapply(HC_BIN_LABELS, function(b) one(tr[tr$bin == b, , drop = FALSE], b))))
}

#' Calibration slope and intercept of the chance to win on all rows (one per
#' game): logit(actual) ~ a + b logit(predicted). Ideal a = 0, b = 1.
hc_calibration_line <- function(tg) {
  one <- tg[tg$team < tg$opponent, , drop = FALSE]
  lp <- stats::qlogis(pmin(pmax(one$p_win, 1e-6), 1 - 1e-6))
  f <- stats::glm(one$win ~ lp, family = stats::binomial())
  stats::setNames(as.numeric(stats::coef(f)), c("intercept", "slope"))
}

# ---- Team measures --------------------------------------------------------------------

#' Per team (and season when present), for state "trailing" or "leading": games,
#' wins, expected wins, wins minus expected, and second-half margin minus
#' expected (mean per game). `tg` must carry p_win and exp_sh.
hc_team_measures <- function(tg, state = c("trailing", "leading")) {
  state <- match.arg(state)
  d <- tg[tg$state == state, , drop = FALSE]
  key <- interaction(d$season, d$team, drop = TRUE, sep = "|")
  rows <- lapply(split(d, key), function(x) {
    data.frame(season = x$season[1], team = x$team[1], state = state, games = nrow(x),
               wins = sum(x$win), expected_wins = sum(x$p_win),
               wins_over_expected = sum(x$win) - sum(x$p_win),
               sh_margin_over_expected = mean(x$sh_margin - x$exp_sh),
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out[order(out$season, out$team), , drop = FALSE]
}

# ---- Reliability (#253 / #335 method) -------------------------------------------------

#' Per-game values for the reliability study. `measure`:
#'   "wins_over_expected"       win - p_win (mean over n games = wins over
#'                              expected per game);
#'   "sh_margin_over_expected"  sh_margin - exp_sh.
#' state "any" takes every game not tied at the half (the strength control).
hc_game_values <- function(tg, state, measure) {
  d <- if (identical(state, "any")) tg[tg$state != "tied", , drop = FALSE] else tg[tg$state == state, , drop = FALSE]
  v <- switch(measure,
    wins_over_expected = d$win - d$p_win,
    sh_margin_over_expected = d$sh_margin - d$exp_sh,
    stop("unknown measure ", measure))
  data.frame(key = paste(d$season, d$team, sep = "|"), game_date = d$game_date,
             game_id = d$game_id, value = v, stringsAsFactors = FALSE)
}

#' Split-half halves: each key's games numbered in date order, odd games half A,
#' even games half B; cumulative means of the first n games of each half.
hc_halves <- function(gv) {
  gv <- gv[order(gv$key, gv$game_date, gv$game_id), , drop = FALSE]
  gv$idx <- stats::ave(seq_len(nrow(gv)), gv$key, FUN = seq_along)
  gv$half <- ifelse(gv$idx %% 2L == 1L, "A", "B")
  lapply(split(gv, gv$key), function(k) {
    a <- k$value[k$half == "A"]; b <- k$value[k$half == "B"]
    list(A = cumsum(a) / seq_along(a), B = cumsum(b) / seq_along(b))
  })
}

#' Split-half curve over `grid` (games per half). At n, every key whose two
#' halves both reach n games contributes its two n-game means; they are
#' correlated across keys (Pearson). r_sb = 2r / (1 + r), the projected
#' reliability of 2n games. `boot` resamples keys with replacement (same draw
#' for every point) and returns 2.5% / 97.5% limits.
hc_split_half <- function(gv, grid, boot = 0L, seed = 380L, min_keys = HC_MIN_KEYS) {
  hv <- hc_halves(gv)
  mats <- lapply(grid, function(n) {
    ok <- vapply(hv, function(h) length(h$A) >= n && length(h$B) >= n, logical(1))
    if (!any(ok)) return(NULL)
    cbind(a = vapply(hv[ok], function(h) h$A[n], numeric(1)),
          b = vapply(hv[ok], function(h) h$B[n], numeric(1)))
  })
  rr <- function(m) if (is.null(m) || nrow(m) < 3 || stats::sd(m[, 1]) == 0 || stats::sd(m[, 2]) == 0)
    NA_real_ else stats::cor(m[, 1], m[, 2])
  keys_n <- vapply(mats, function(m) if (is.null(m)) 0L else nrow(m), integer(1))
  r <- vapply(mats, rr, numeric(1))
  r[keys_n < min_keys] <- NA_real_
  out <- data.frame(n = grid, keys = keys_n, r = r, r_sb = 2 * r / (1 + r))
  out$r_lo <- out$r_hi <- out$r_sb_lo <- out$r_sb_hi <- NA_real_
  if (boot > 0L) {
    all_keys <- names(hv)
    set.seed(seed)
    draws <- replicate(boot, sample(all_keys, length(all_keys), replace = TRUE), simplify = FALSE)
    bm <- sapply(seq_along(grid), function(i) {
      m <- mats[[i]]
      if (is.null(m) || keys_n[i] < min_keys) return(rep(NA_real_, boot))
      vapply(draws, function(dk) rr(m[dk[dk %in% rownames(m)], , drop = FALSE]), numeric(1))
    })
    bm <- matrix(bm, nrow = boot)
    q <- function(x, p) if (all(is.na(x))) NA_real_ else stats::quantile(x, p, na.rm = TRUE, names = FALSE)
    out$r_lo <- apply(bm, 2, q, 0.025); out$r_hi <- apply(bm, 2, q, 0.975)
    sb <- 2 * bm / (1 + bm)
    out$r_sb_lo <- apply(sb, 2, q, 0.025); out$r_sb_hi <- apply(sb, 2, q, 0.975)
  }
  out
}

#' First n whose value in `col` reaches `bar`; NA when none does.
hc_crossing <- function(curve, bar, col = "r", ncol = "n") {
  hit <- which(!is.na(curve[[col]]) & curve[[col]] >= bar)
  if (length(hit)) curve[[ncol]][hit[1]] else NA_real_
}

#' Season-to-season agreement: a team's full-season value against the same
#' team's value the next season (seasons consecutive in `next_of`).
hc_year_to_year <- function(measures, value_col, next_of) {
  m <- measures
  m$next_season <- unname(next_of[as.character(m$season)])
  nx <- m[, c("season", "team", value_col)]
  names(nx) <- c("next_season", "team", "next_value")
  j <- merge(m[!is.na(m$next_season), c("season", "next_season", "team", value_col)], nx,
             by = c("next_season", "team"))
  list(pairs = nrow(j), r = if (nrow(j) >= 3) stats::cor(j[[value_col]], j$next_value) else NA_real_,
       data = j)
}

# ---- League table by deficit --------------------------------------------------------

#' Trailing teams by halftime deficit: games, comeback wins, win rate, expected
#' win rate, mean second-half margin and its expectation.
hc_deficit_table <- function(tg) {
  cal <- hc_calibration(tg)
  cal[, c("bin", "games", "wins", "actual_win_rate", "predicted_win_rate",
          "actual_sh_margin", "predicted_sh_margin")]
}
