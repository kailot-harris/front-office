# Scoring functions for the overconfidence check (issue 637, step 3). Rules: docs/research/overconfidence_rules.md.
OC_SEASONS <- 2019:2024 # 2018-19 to 2023-24; 2024-25 and 2025-26 are the holdout and must never enter
OC_BLOCKS <- c(week = "week", team_season = "team_season")

# One row per game: forecast made on the day ("daily") or at the start of the week ("weekly"), with the result.
oc_join <- function(f, s, set = c("daily", "weekly")) {
  set <- match.arg(set)
  f <- if (set == "daily") f[as.Date(f$game_date) == as.Date(f$as_of), ] else f[f$weekly_run %in% TRUE, ]
  if (anyDuplicated(f$game_id)) stop("a game has two ", set, " forecasts")
  i <- match(as.character(s$game_id), as.character(f$game_id))
  if (anyNA(i)) stop(sum(is.na(i)), " scheduled games have no ", set, " forecast")
  if (nrow(f) != nrow(s)) stop("forecasts for games not in the schedule")
  if (anyNA(s$home_score) || anyNA(s$away_score) || any(s$home_score == s$away_score)) stop("a game has no final score")
  if (any(as.Date(f$game_date)[i] != as.Date(s$game_date))) stop("forecast and schedule dates differ")
  data.frame(season = as.integer(f$season[i]), game_id = as.character(s$game_id), game_date = as.Date(s$game_date), home = s$home_abbreviation, away = s$away_abbreviation,
             p = f$predicted_home_win_prob[i], y = as.integer(s$home_score > s$away_score), cup_final = s$type_abbreviation %in% "CC", stringsAsFactors = FALSE)
}

oc_prepare <- function(d) {
  if (!all(d$season %in% OC_SEASONS)) stop("season outside 2018-19 to 2023-24")
  if (anyDuplicated(d$game_id)) stop("a game appears twice")
  if (anyNA(d$p) || any(d$p <= 0 | d$p >= 1) || !all(d$y %in% 0:1)) stop("bad forecast or result")
  d <- d[order(d$season, d$game_date, d$game_id), ]
  d$x <- qlogis(d$p)
  start <- tapply(as.integer(d$game_date), d$season, min)
  d$t30 <- (as.integer(d$game_date) - as.vector(start[as.character(d$season)])) / 30
  d$week <- paste(d$season, format(d$game_date, "%G-%V"))
  # games each team had played before this date; min of the two teams
  day <- as.integer(d$game_date); played <- function(team) { k <- paste(d$season, team); r <- numeric(nrow(d))
    for (u in unique(k)) { i <- which(k == u); dd <- day[d$season == d$season[i[1]] & (d$home == team[i[1]] | d$away == team[i[1]])]; r[i] <- vapply(day[i], function(z) sum(dd < z), 0) }; r }
  d$min_played <- pmin(played(d$home), played(d$away))
  # actual log-loss minus the log-loss the forecast itself expected (0 on average when the chances are honest)
  d$ll <- -(d$y * log(d$p) + (1 - d$y) * log(1 - d$p))
  d$excess <- d$ll + d$p * log(d$p) + (1 - d$p) * log(1 - d$p)
  rownames(d) <- NULL; d
}

.oc_glm <- function(X, y, w) { i <- w > 0; glm.fit(X[i, , drop = FALSE], y[i], weights = w[i], family = quasibinomial())$coefficients }
oc_slope <- function(d, w = rep(1, nrow(d))) unname(.oc_glm(cbind(1, d$x), d$y, w)[2])
.oc_season <- function(d) vapply(sort(unique(d$season)), function(s) as.numeric(d$season == s), numeric(nrow(d)))
# change per 30 days in the slope, and in excess log-loss, each season with its own level
oc_slope_change <- function(d, w = rep(1, nrow(d))) { X <- cbind(.oc_season(d), d$x, d$t30, d$x * d$t30); unname(.oc_glm(X, d$y, w)[ncol(X)]) }
oc_excess_change <- function(d, w = rep(1, nrow(d))) { X <- cbind(.oc_season(d), d$t30); unname(lm.wfit(X[w > 0, ], d$excess[w > 0], w[w > 0])$coefficients[ncol(X)]) }

# Resampling weights, one column per resample. A game holds two team-seasons: its weight is the product of
# how often each was drawn, so a game counts only when both its teams are drawn.
oc_weights <- function(d, block, n_boot, seed = 637) {
  set.seed(seed)
  draw <- function(k) matrix(replicate(n_boot, tabulate(sample.int(k, k, TRUE), k)), nrow = k)
  if (block == "week") { b <- factor(d$week); k <- nlevels(b); w <- draw(k)[as.integer(b), , drop = FALSE]
  } else if (block == "team_season") { h <- paste(d$season, d$home); a <- paste(d$season, d$away); lv <- sort(unique(c(h, a))); k <- length(lv)
    n <- draw(k); w <- n[match(h, lv), , drop = FALSE] * n[match(a, lv), , drop = FALSE]
  } else stop("unknown block")
  attr(w, "k") <- k; w
}
oc_interval <- function(d, stat, w) { v <- apply(w, 2, function(z) stat(d, z)); if (anyNA(v)) stop("a resample gave no figure")
  c(lo = unname(quantile(v, .025)), hi = unname(quantile(v, .975)), blocks = attr(w, "k")) }

# The issue's gate: go on to a fix only if the interval is wholly below 1 under both block choices.
oc_gate <- function(r) if (setequal(r$block, OC_BLOCKS) && all(round(r$hi, 3) < 1)) "go on" else "stop"

# Verdict over every pre-set check and block; an end that rounds to the null at 3 decimals touches it.
oc_verdict <- function(r, null, smallest) {
  lo <- round(r$lo, 3); hi <- round(r$hi, 3)
  side <- function(name, near) if (all(abs(near - null) > smallest)) name else paste0(name, ", by less than the difference that matters")
  if (all(hi < null)) side("below", hi) else if (all(lo > null)) side("above", lo) else
    if (all(lo <= null & hi >= null)) "cannot be told apart" else "cannot be told apart (checks disagree)"
}

oc_label <- function(s) sprintf("%d-%02d", s - 1L, s %% 100L)
OC_CHECKS <- c("main", paste("without", oc_label(OC_SEASONS)), "weekly forecasts", "without each team's first 10 games", "without games before 27 October", "with the Cup final")
OC_STATS <- list(slope = list(f = oc_slope, null = 1, smallest = .15), slope_change_30d = list(f = oc_slope_change, null = 0, smallest = .05),
                 excess_log_loss_change_30d = list(f = oc_excess_change, null = 0, smallest = .002))
.oc_early <- function(d) format(d$game_date, "%m-%d") < "10-27" & as.integer(format(d$game_date, "%Y")) == d$season - 1L

# daily and weekly: oc_prepare() output with the Cup final still in, one row per game each.
oc_score <- function(daily, weekly, n_boot = 2000, seed = 637) {
  d <- daily[!daily$cup_final, ]; if (!setequal(daily$game_id, weekly$game_id)) stop("daily and weekly cover different games")
  sets <- c(list(d), lapply(OC_SEASONS, function(s) d[d$season != s, ]), list(weekly[!weekly$cup_final, ], d[d$min_played >= 10, ], d[!.oc_early(d), ], daily))
  names(sets) <- OC_CHECKS
  ci <- function(z, stats) do.call(rbind, lapply(OC_BLOCKS, function(b) { w <- oc_weights(z, b, n_boot, seed)
    do.call(rbind, lapply(stats, function(k) { v <- oc_interval(z, OC_STATS[[k]]$f, w)
      data.frame(stat = k, block = b, n = nrow(z), est = OC_STATS[[k]]$f(z), lo = v[["lo"]], hi = v[["hi"]], blocks = v[["blocks"]], optimistic = v[["blocks"]] < 30) })) }))
  I <- do.call(rbind, lapply(OC_CHECKS, function(k) cbind(check = k, ci(sets[[k]], names(OC_STATS))))); rownames(I) <- NULL
  part <- function(name, z) { r <- ci(z, "slope"); data.frame(part = name, games = nrow(z), home_wins = sum(z$y), log_loss = mean(z$ll), excess_log_loss = mean(z$excess), brier = mean((z$p - z$y)^2),
    slope = r$est[1], lo_week = r$lo[r$block == "week"], hi_week = r$hi[r$block == "week"], weeks = r$blocks[r$block == "week"],
    lo_team = r$lo[r$block == "team_season"], hi_team = r$hi[r$block == "team_season"], team_seasons = r$blocks[r$block == "team_season"]) }
  third <- ave(as.integer(d$game_date), d$season, FUN = function(z) ceiling(3 * rank(z, ties.method = "min") / length(z)))
  m <- I[I$check == "main" & I$stat == "slope", ]
  list(gate = oc_gate(m), verdict = lapply(setNames(nm = names(OC_STATS)), function(k) oc_verdict(I[I$stat == k, ], OC_STATS[[k]]$null, OC_STATS[[k]]$smallest)), intervals = I,
       by_season = do.call(rbind, lapply(OC_SEASONS, function(s) part(oc_label(s), d[d$season == s, ]))),
       parts = rbind(part("all, daily", d), part("all, weekly", sets[["weekly forecasts"]]), part("first third of season", d[third == 1, ]), part("middle third", d[third == 2, ]), part("last third", d[third == 3, ]),
                     part("a team's first 10 games", d[d$min_played < 10, ]), part("before 27 October", d[.oc_early(d), ])))
}
