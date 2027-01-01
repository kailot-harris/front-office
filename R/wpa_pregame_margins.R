# ==============================================================================
# R/wpa_pregame_margins.R - pregame home margins for a finished season, each built
# only from games on earlier dates (NBA_analytics#676). Research only; not sourced
# by any pipeline stage. Tested in tests/test_wpa_pregame_margins.R.
#
# Method: candidate b of the prior-season study (NBA_analytics#563), unchanged:
# qf_prior_sums() and qf_rating() (R/q13_forecast.R) for the rating to date,
# ps_season_finals() and ps_blend() (R/prior_season.R) for the carry-over, and that
# study's frozen constants. Load both files first.
# ==============================================================================

# Team-game rows of one season from qf_team_games()$tg: regulation points and possessions.
wpm_team_rows <- function(tg, season) {
  data.frame(season = as.integer(season), game_id = as.character(tg$game_id), date = as.Date(tg$game_date),
             season_type = as.integer(tg$season_type), team = as.character(tg$team),
             pf = tg$off_pts_q13 + tg$off_pts_q4_all, nf = tg$off_poss_q13 + tg$off_poss_q4_all,
             pa = tg$def_pts_q13 + tg$def_pts_q4_all, na = tg$def_poss_q13 + tg$def_poss_q4_all,
             stringsAsFactors = FALSE)
}

# Pregame margins of `sched` (game_id, date, home, away; one season) from team rows `tr`
# (wpm_team_rows() of that season and the one before). A scheduled game is asked about with a
# row that holds no points and counts as no game, so its own result is never used, and a game
# without play-by-play still gets a margin. `const`: rho, m, intercept, slope.
# `home_points`: the production home term, used only for the comparison form margin_fixed_home.
wpm_margins <- function(tr, sched, season, const, sigma, home_points, min_prior_games = 20L) {
  stopifnot(!anyDuplicated(sched$game_id), !anyNA(sched$date), all(sched$home != sched$away))
  cur <- tr[tr$season == season, , drop = FALSE]
  prev <- tr[tr$season == season - 1L, , drop = FALSE]
  if (!nrow(prev)) stop("no rows for the season before ", season)
  if (nrow(cur) && max(prev$date) >= min(c(cur$date, sched$date))) stop("the season before runs into the season asked about")
  fin <- ps_season_finals(prev$season, ps_franchise(prev$team), prev$season_type, prev$pf, prev$nf, prev$pa, prev$na)
  fin <- fin[fin$games >= min_prior_games, ]
  k <- nrow(sched)
  ask <- data.frame(team = c(sched$home, sched$away), date = c(sched$date, sched$date), pf = 0, nf = 0, pa = 0, na = 0, game = 0)
  have <- data.frame(cur[c("team", "date", "pf", "nf", "pa", "na")], game = rep(1, nrow(cur)))
  all <- rbind(ask, have)
  S <- qf_prior_sums(all$team, all$date, all[c("pf", "nf", "pa", "na", "game")])[seq_len(2L * k), , drop = FALSE]
  r <- qf_rating(S[, "pf"], S[, "nf"], S[, "pa"], S[, "na"], empty = 0)
  n <- S[, "game"]
  prior <- fin$rating[match(ps_franchise(ask$team), fin$team)]
  if (anyNA(prior)) stop("no rating last season for: ", paste(unique(ask$team[is.na(prior)]), collapse = ", "))
  est <- ps_blend(r, n, prior, const[["m"]], const[["rho"]])
  h <- seq_len(k); a <- k + h
  p <- plogis(const[["intercept"]] + const[["slope"]] * (est[h] - est[a]))
  data.frame(sched[c("game_id", "date", "home", "away")], n_home = n[h], n_away = n[a], r_home = r[h], r_away = r[a],
             prior_home = prior[h], prior_away = prior[a], est_home = est[h], est_away = est[a], p_home = p,
             margin = sigma * qnorm(p), margin_fixed_home = est[h] - est[a] + home_points,
             row.names = NULL, stringsAsFactors = FALSE)
}

# Look-ahead test. For each date in `cuts`, every result of `season` on that date or later is
# replaced and the margins are built again with `build` (function(tr) -> wpm_margins() result).
# No margin of a game on or before the cut date may move; `moved_later` shows the test can see a change.
wpm_lookahead <- function(tr, season, cuts, build, seed) {
  base <- build(tr)
  set.seed(seed)
  do.call(rbind, lapply(as.list(cuts), function(cut) {
    x <- tr; i <- which(x$season == season & x$date >= cut)
    x$pf[i] <- x$pf[i] + sample(c(-40, -25, 25, 40), length(i), TRUE)
    x$pa[i] <- x$pa[i] + sample(c(-40, -25, 25, 40), length(i), TRUE)
    b <- build(x)
    stopifnot(identical(b$game_id, base$game_id))
    ch <- b$margin != base$margin | b$n_home != base$n_home | b$n_away != base$n_away
    data.frame(cut = as.Date(cut), results_changed = length(i), games_to_cut = sum(base$date <= cut),
               moved_to_cut = sum(ch & base$date <= cut), games_later = sum(base$date > cut), moved_later = sum(ch & base$date > cut))
  }))
}

# Fifths of `x` (ties by row order), with the mean forecast, mean result and their difference.
wpm_fifth <- function(x, groups = 5L) as.integer(ceiling(rank(x, ties.method = "first") / length(x) * groups))

# Calibration of a margin against the final home margin `y`, with 95% intervals of the mean of
# (result - margin) from two block choices: both teams' seasons (two-way), and weeks.
wpm_calibration <- function(x, y, home, away, week, n_boot, seed, groups = 5L) {
  stopifnot(!anyNA(x), !anyNA(y))
  g <- wpm_fifth(x, groups); d <- y - x
  q <- function(v) unname(quantile(v, c(.025, .975)))
  set.seed(seed)
  one <- function(i, label) {
    tw <- q(ps_twoway_block_means(d[i], home[i], away[i], n_boot)); wk <- q(ps_block_means(d[i], week[i], n_boot))
    data.frame(group = label, games = length(i), margin_low = min(x[i]), margin_high = max(x[i]), mean_margin = mean(x[i]),
               mean_result = mean(y[i]), difference = mean(d[i]), team_low = tw[1], team_high = tw[2],
               team_blocks = length(unique(c(home[i], away[i]))), week_low = wk[1], week_high = wk[2],
               week_blocks = length(unique(week[i])), home_wins = sum(y[i] > 0), stringsAsFactors = FALSE)
  }
  rows <- do.call(rbind, c(lapply(seq_len(groups), function(k) one(which(g == k), as.character(k))), list(one(seq_along(x), "all"))))
  slope <- function(w) { mx <- sum(w * x) / sum(w); my <- sum(w * y) / sum(w); sum(w * (x - mx) * (y - my)) / sum(w * (x - mx)^2) }
  lev <- sort(unique(c(home, away))); ih <- match(home, lev); ia <- match(away, lev)
  wl <- unique(week); iw <- match(week, wl)
  s_team <- replicate(n_boot, { ct <- tabulate(sample.int(length(lev), replace = TRUE), length(lev)); slope(ct[ih] + ct[ia]) })
  s_week <- replicate(n_boot, slope(tabulate(sample.int(length(wl), replace = TRUE), length(wl))[iw]))
  list(rows = rows, slope = slope(rep(1, length(x))), slope_team = q(s_team), slope_week = q(s_week),
       mean_abs_miss = mean(abs(d)), sd_miss = sd(d), correlation = cor(x, y))
}

# How far apart two margins are, by calendar month and over all games (b minus a, in points).
wpm_compare <- function(a, b, date) {
  one <- function(i, label) data.frame(month = label, games = length(i), mean_difference = mean(b[i] - a[i]),
    mean_abs_difference = mean(abs(b[i] - a[i])), median_abs_difference = median(abs(b[i] - a[i])),
    largest_abs_difference = max(abs(b[i] - a[i])), over_3_points = sum(abs(b[i] - a[i]) > 3),
    other_favorite = sum(sign(a[i]) != sign(b[i])), correlation = cor(a[i], b[i]), stringsAsFactors = FALSE)
  m <- format(date, "%Y-%m")
  do.call(rbind, c(lapply(sort(unique(m)), function(k) one(which(m == k), k)), list(one(seq_along(a), "all"))))
}
