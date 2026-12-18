# ==============================================================================
# R/home_advantage.R  (WNBA_analytics#398)
#
# Helpers for the home advantage study (tools/home_advantage_study.R). Research
# only: nothing in the pipeline sources this file.
#
# Defining functions only; nothing runs on source(). Base R plus dplyr (via
# rolling_margin_model.R, which the caller sources with config.R).
# ==============================================================================

#' Production's probability map with its clamp (rolling_margin_model.R).
ha_prob <- function(diff, h, sigma) {
  pmin(pmax(stats::pnorm((diff + h) / sigma), 1e-4), 1 - 1e-4)
}

ha_logloss <- function(p, y) -(y * log(p) + (1 - y) * log(1 - p))
ha_brier   <- function(p, y) (p - y)^2

#' Monday that starts the week of each date (season-week block key with season).
ha_week_key <- function(season, date) {
  date <- as.Date(date)
  monday <- date - (as.integer(format(date, "%u")) - 1L)
  paste(season, format(monday, "%Y-%m-%d"), sep = "_")
}

#' Pre-game rating difference per game from production's rolling-margin model.
#'
#' rolling_margin_game_predictions() returns only a clamped probability. Called
#' with hca = 0 and a very large sigma, pnorm() stays far from the clamp and
#' qnorm(p) * sigma gives back (home_roll - away_roll) to ~1e-8 points, so the
#' formula is not restated here. tests/test_home_advantage.R checks the recovery.
ha_rating_diff <- function(box, window_size, big_sigma = 1e4) {
  pr <- rolling_margin_game_predictions(box, window_size = window_size,
                                        sigma = big_sigma, hca = 0)
  data.frame(game_id = as.character(pr$game_id),
             rating_diff = stats::qnorm(pr$.pred_Win) * big_sigma,
             stringsAsFactors = FALSE)
}

#' One row per game from team box rows: home and away side, scores, winner.
#' Stops on any game without exactly one home and one away row, or missing scores.
ha_game_rows <- function(box) {
  box$game_id <- as.character(box$game_id)
  per <- table(box$game_id, box$team_home_away)
  if (!all(c("home", "away") %in% colnames(per)) ||
      any(per[, "home"] != 1L) || any(per[, "away"] != 1L)) {
    bad <- rownames(per)[per[, "home"] != 1L | per[, "away"] != 1L]
    stop(sprintf("%d game(s) without exactly one home and one away row: %s",
                 length(bad), paste(utils::head(bad, 5), collapse = ", ")))
  }
  if (any(is.na(box$team_score)) || any(is.na(box$opponent_team_score)))
    stop("missing scores in the box rows")
  h <- box[box$team_home_away == "home", ]
  data.frame(
    game_id = h$game_id, season = as.integer(h$season),
    game_date = as.Date(h$game_date),
    home_team = h$team_abbreviation, away_team = h$opponent_team_abbreviation,
    home_score = h$team_score, away_score = h$opponent_team_score,
    home_margin = h$team_score - h$opponent_team_score,
    home_win = as.integer(h$team_score > h$opponent_team_score),
    home_win_flag = as.integer(as.logical(h$team_winner)),
    stringsAsFactors = FALSE)
}

#' Commissioner's Cup finals, found from the data (rules doc): in each season,
#' the two teams with one game more than the season's usual count; among their
#' meetings, the one on a date with no other league game; if several, the
#' one whose game_id is furthest from the season's median game_id (Amendment 1). Returns game_ids
#' (named by season). A season with no such pair returns nothing for it.
ha_find_cup_finals <- function(games) {
  out <- character(0); unresolved <- character(0)
  for (s in sort(unique(games$season))) {
    g <- games[games$season == s, ]
    cnt <- table(c(g$home_team, g$away_team))
    usual <- as.integer(names(which.max(table(as.integer(cnt)))))
    extra <- names(cnt)[as.integer(cnt) == usual + 1L]
    if (length(extra) == 0L) next
    if (length(extra) != 2L) { unresolved <- c(unresolved, as.character(s)); next }
    meet <- g[(g$home_team == extra[1] & g$away_team == extra[2]) |
              (g$home_team == extra[2] & g$away_team == extra[1]), ]
    per_day <- table(g$game_date)
    alone <- meet[as.integer(per_day[as.character(meet$game_date)]) == 1L, ]
    if (nrow(alone) > 1L) {
      # Amendment 1 (rules doc): the lone-day meeting whose game_id is furthest
      # from the season's median game_id (the final is numbered outside the
      # regular-season block).
      med <- stats::median(as.numeric(g$game_id))
      dist <- abs(as.numeric(alone$game_id) - med)
      if (sum(dist == max(dist)) == 1L) alone <- alone[which.max(dist), ]
    }
    if (nrow(alone) == 1L) out[as.character(s)] <- alone$game_id
    else unresolved <- c(unresolved, as.character(s))
  }
  attr(out, "unresolved_seasons") <- unresolved
  out
}

#' Grid value of h with the lowest pooled log-loss (first one on ties).
ha_fit_fixed <- function(diff, y, sigma, grid = seq(0, 6, by = 0.05)) {
  ll <- vapply(grid, function(h) mean(ha_logloss(ha_prob(diff, h, sigma), y)), 0)
  grid[which.min(ll)]
}

#' Running (Elo-style) home figure. `games` must carry season, game_date and
#' resid = home_margin - rating_diff. Walks game days in order; each game gets
#' the value from before its day; after the day,
#'   h <- h + k * (mean(resid of that day) - h).
#' Returns list(h_pre = per-game value in the input row order, h_end).
ha_running_path <- function(games, k, h0) {
  ord <- order(games$game_date, games$game_id)
  day <- as.character(games$game_date)
  h_pre <- numeric(nrow(games))
  h <- h0
  for (d in unique(day[ord])) {
    idx <- which(day == d)
    h_pre[idx] <- h
    h <- h + k * (mean(games$resid[idx]) - h)
  }
  list(h_pre = h_pre, h_end = h)
}

#' Pick k on `train` seasons: path over train seasons only (others skipped),
#' starting at h0, scored on those same games. Lowest pooled log-loss.
ha_pick_k <- function(games, train_seasons, k_grid, h0, sigma) {
  tr <- games[games$season %in% train_seasons, ]
  ll <- vapply(k_grid, function(k) {
    hp <- ha_running_path(tr, k, h0)$h_pre
    mean(ha_logloss(ha_prob(tr$rating_diff, hp, sigma), tr$home_win))
  }, 0)
  k_grid[which.min(ll)]
}

#' Leave-one-season-out forecasts for the running figure for season `s`.
#' k is picked on the other fit seasons; the value entering s comes from a path
#' over fit seasons before s only; within s it walks forward day by day.
ha_running_loso <- function(games, s, fit_seasons, k_grid, h0, sigma) {
  others <- setdiff(fit_seasons, s)
  k <- ha_pick_k(games, others, k_grid, h0, sigma)
  before <- games[games$season %in% others & games$season < s, ]
  h_enter <- if (nrow(before)) ha_running_path(before, k, h0)$h_end else h0
  gs <- games[games$season == s, ]
  hp <- ha_running_path(gs, k, h_enter)$h_pre
  list(k = k, h_enter = h_enter, game_id = gs$game_id, h_pre = hp)
}

#' Percentile block bootstrap of stat(df_resampled). Blocks are resampled with
#' replacement; rows of a drawn block come along together.
ha_block_boot <- function(df, block, stat, B, seed) {
  set.seed(seed)
  keys <- unique(block)
  rows <- split(seq_len(nrow(df)), factor(block, levels = keys))
  vals <- vapply(seq_len(B), function(i) {
    pick <- sample.int(length(keys), length(keys), replace = TRUE)
    stat(df[unlist(rows[pick], use.names = FALSE), , drop = FALSE])
  }, 0)
  q <- stats::quantile(vals, c(0.025, 0.975), names = FALSE, na.rm = TRUE)
  list(lo = q[1], hi = q[2], n_blocks = length(keys), n_resamples = B)
}

#' Split-half reliability of the team home figure at n home and n away games
#' per half. `tg` is team-game rows: unit, game_date, game_id, is_home, resid.
#' Odd/even split in date order within home and within away games. Returns
#' Pearson r over units with at least 2n home and 2n away games, and the count.
ha_split_half <- function(tg, n) {
  units <- split(tg, tg$unit)
  pairs <- lapply(units, function(u) {
    u <- u[order(u$game_date, u$game_id), ]
    hm <- u$resid[u$is_home]; aw <- u$resid[!u$is_home]
    if (length(hm) < 2 * n || length(aw) < 2 * n) return(NULL)
    odd <- function(x) x[seq(1, length(x), by = 2)][seq_len(n)]
    evn <- function(x) x[seq(2, length(x), by = 2)][seq_len(n)]
    c(mean(odd(hm)) - mean(odd(aw)), mean(evn(hm)) - mean(evn(aw)))
  })
  m <- do.call(rbind, pairs[!vapply(pairs, is.null, TRUE)])
  if (is.null(m) || nrow(m) < 3) return(list(r = NA_real_, units = if (is.null(m)) 0L else nrow(m)))
  list(r = stats::cor(m[, 1], m[, 2]), units = nrow(m))
}

ha_spearman_brown <- function(r) 2 * r / (1 + r)
