# ==============================================================================
# R/january_forecast.R - functions for the study of playoff against regular-season forecasts
# (NFL_analytics#535). Rules: docs/research/january_forecast_rules.md/.json. Research only: no
# production script sources this file. Needs R/neutral_home_term.R (forecasts, scores).
# ==============================================================================
JFS_BASELINE_FIRST_SEASON <- 2002L   # rules JSON, baselines: "all earlier seasons from 2002"

# Share of games won by the listed home club in each season's earlier seasons, over the games in
# `use` (one flag per schedule row). Ties are left out.
jfs_prior_home_share <- function(m, sch, season, use) {
  won <- !is.na(sch$home_score) & !is.na(sch$away_score) & sch$home_score != sch$away_score
  s <- sch[won & use & sch$season >= JFS_BASELINE_FIRST_SEASON, ]
  u <- sort(unique(season))
  share <- vapply(u, function(x) {
    e <- s[s$season < x, ]
    if (!nrow(e)) stop("no earlier season for the baseline of ", x)
    mean(e$home_score > e$away_score)
  }, 0)
  share[match(season, u)]
}

# The per-game table: production's forecast and the baselines, each from earlier games only.
jfs_games <- function(m, epa, sch, fatigue, starters, seasons) {
  f <- nht_forecasts(m, epa, sch, fatigue, starters, seasons)
  s <- sch[match(f$game_id, sch$game_id), ]
  g <- data.frame(game_id = f$game_id, season = f$season, week = f$week, game_type = s$game_type, gameday = s$gameday,
                  home_team = f$home_team, away_team = f$away_team, home_score = s$home_score, away_score = s$away_score,
                  neutral = f$neutral, margin_forecast = f$margin_forecast, p = f$p, row.names = NULL)
  if (anyNA(g$game_type) || anyNA(g$p)) stop("a rated game has no game type or no forecast")
  g$postseason <- g$game_type != "REG"
  g$home_team_season <- paste(g$season, m$current_team_code(g$home_team))
  g$game <- g$game_id
  g$y <- ifelse(g$home_score == g$away_score, NA, as.integer(g$home_score > g$away_score))
  flags <- m$compute_qb_backup_flags(starters)
  backup <- function(team) flags$qb_backup_started[match(paste(g$season, g$week, team), paste(flags$season, flags$week, flags$team))] %in% TRUE
  g$qb_shift <- m$QB_INJURY_RATING_PENALTY_PTS * (backup(g$away_team) - backup(g$home_team))
  g$p_no_qb <- pnorm((g$margin_forecast - g$qb_shift) / m$NFL_MARGIN_SIGMA)
  g$p_coin <- 0.5
  g$p_home <- ifelse(g$neutral, 0.5, jfs_prior_home_share(m, sch, g$season, sch$game_type == "REG" & !m$neutral_site_flags(sch)))
  g$p_seed <- ifelse(!g$postseason, NA, ifelse(g$game_type == "SB", 0.5,
                     jfs_prior_home_share(m, sch, g$season, !sch$game_type %in% c("REG", "SB"))))
  g
}

# Brier score beyond what the forecast itself expects; zero on average when the chances are right.
jfs_own <- function(p, y) (p - y)^2 - p * (1 - p)

jfs_quantiles <- function(b, level) unname(quantile(b, c((1 - level) / 2, (1 + level) / 2)))

# Mean of d in the playoff games minus its mean in the others, with a range from resampling whole
# blocks of all games together.
jfs_gap <- function(d, post, block, n_boot, seed, level) {
  one <- function(v) rowsum(as.numeric(v), block)[, 1]
  s1 <- one(d * post); n1 <- one(post); s0 <- one(d * !post); n0 <- one(!post); k <- length(s1)
  set.seed(seed)
  b <- vapply(seq_len(n_boot), function(i) { j <- sample.int(k, k, replace = TRUE); sum(s1[j]) / sum(n1[j]) - sum(s0[j]) / sum(n0[j]) }, 0)
  if (!all(is.finite(b))) stop("a resample held no game of one group")
  q <- jfs_quantiles(b, level)
  data.frame(n_games = length(d), estimate = mean(d[post]) - mean(d[!post]), lo = q[1], hi = q[2], n_blocks = k)
}

# Logistic calibration line of y on the forecast's log-odds, with case weights.
jfs_line <- function(p, y, w = rep(1, length(p))) {
  f <- suppressWarnings(glm.fit(cbind(1, qlogis(p)), y, weights = w, family = binomial()))
  if (!f$converged) stop("the calibration line did not converge")
  c(intercept = f$coefficients[[1]], slope = f$coefficients[[2]])
}

# Slope, intercept and home wins beyond forecast per game, for each group and their difference.
jfs_calibration <- function(p, y, post, block, n_boot, seed, level) {
  stat <- function(w) {
    one <- function(i) c(jfs_line(p[i], y[i], w[i]), home_beyond = sum(w[i] * (y[i] - p[i])) / sum(w[i]))
    a <- one(post & w > 0); b <- one(!post & w > 0)
    c(postseason = a, regular = b, difference = a - b)
  }
  id <- match(block, unique(block)); k <- max(id)
  est <- stat(rep(1, length(p)))
  set.seed(seed)
  b <- vapply(seq_len(n_boot), function(i) stat(tabulate(sample.int(k, k, replace = TRUE), k)[id]), est)
  q <- apply(b, 1, jfs_quantiles, level = level)
  nm <- strsplit(names(est), ".", fixed = TRUE)
  data.frame(group = vapply(nm, `[`, "", 1), figure = vapply(nm, `[`, "", 2), estimate = unname(est), lo = q[1, ], hi = q[2, ], n_blocks = k, row.names = NULL)
}

# k groups of near-equal size by forecast.
jfs_bins <- function(p, y, k) {
  grp <- ceiling(k * rank(p, ties.method = "first") / length(p))
  data.frame(group = seq_len(k), games = as.vector(table(grp)), low = as.vector(tapply(p, grp, min)), high = as.vector(tapply(p, grp, max)),
             forecast = as.vector(tapply(p, grp, mean)), home_won = as.vector(tapply(y, grp, sum)))
}

# Is the listed home club the better seed? Seeds come from the repo's own tiebreak code, run on each
# season's regular-season results.
jfs_seed_check <- function(root, m, sch, games) {
  old <- setwd(root); on.exit(setwd(old))
  e <- new.env(parent = m); sys.source("nfl_tiebreakers.R", e)
  for (x in parse("playoff_simulator.R", keep.source = FALSE))
    if (is.call(x) && identical(as.character(x[[1]]), "<-") && identical(as.character(x[[2]]), ".seed_conference")) eval(x, e)
  sch$home_team <- m$current_team_code(sch$home_team); sch$away_team <- m$current_team_code(sch$away_team)
  g <- games[games$postseason & games$game_type != "SB", c("game_id", "season", "game_type", "home_team", "away_team")]
  do.call(rbind, lapply(unique(g$season), function(s) {
    e$CURRENT_SEASON <- s
    t <- e$build_tiebreak_data(sch)
    t$records$division <- m$NFL_DIVISIONS[t$records$team]; t$records$conference <- sub(" .*$", "", t$records$division)
    seeds <- rbind(e$.seed_conference(t$records, t$game_log, "AFC"), e$.seed_conference(t$records, t$game_log, "NFC"))
    x <- g[g$season == s, ]
    seed <- function(team) seeds$seed[match(m$current_team_code(team), seeds$team)]
    x$home_seed <- seed(x$home_team); x$away_seed <- seed(x$away_team)
    x$agrees <- !is.na(x$home_seed) & !is.na(x$away_seed) & x$home_seed < x$away_seed
    x
  }))
}
