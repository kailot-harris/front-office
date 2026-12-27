# Functions for the rest and schedule forecast study (NFL_analytics#484).
# Research only: nothing in the pipeline sources this file.
# Needs dplyr, config.R, tools/backtest_common.R, tools/ridge_massey_model.R, tools/elo_model.R and
# tools/forecast_engine.R, sourced by the caller.

# Stops when a file named in the rules is missing or is not the file the rules were written for.
nrs_check_data_files <- function(rules, root = ".") {
  for (i in seq_along(rules$data_files)) {
    f <- rules$data_files[[i]]
    p <- file.path(root, f$path)
    if (!file.exists(p)) stop("data file missing: ", f$path, call. = FALSE)
    if (!identical(unname(tools::md5sum(p)), f$md5)) stop("data file changed since the rules: ", f$path, call. = FALSE)
  }
  invisible(TRUE)
}

# Backup-quarterback adjustment per game (points, home perspective), recovered from two harness
# candidates that differ only by it. Stops on anything that is not -penalty, 0 or +penalty.
nrs_recover_qb_shift <- function(per_game, sigma, penalty) {
  a <- per_game[per_game$candidate == "baseline_k3.6", c("game_id", "home_win_prob")]
  b <- per_game[per_game$candidate == "qb_injury_only", c("game_id", "home_win_prob")]
  if (nrow(a) == 0L || anyDuplicated(a$game_id) || !setequal(a$game_id, b$game_id)) {
    stop("harness file: the two quarterback candidates do not cover the same games", call. = FALSE)
  }
  raw <- sigma * (qnorm(b$home_win_prob[match(a$game_id, b$game_id)]) - qnorm(a$home_win_prob))
  shift <- penalty * round(raw / penalty)
  if (anyNA(raw) || any(abs(raw - shift) > 1e-6) || any(abs(shift) > penalty + 1e-9)) {
    stop("harness file: a recovered quarterback adjustment is not -penalty, 0 or +penalty", call. = FALSE)
  }
  data.frame(game_id = a$game_id, qb_shift = shift)
}

# Production's walk-forward margin and probability for `seasons`, as tools/model_backtest_harness.R
# builds `prod_ridge_elo_2model`. `qb` holds game_id and qb_shift.
nrs_production_forecast <- function(epa, sch, fatigue, qb, seasons, elo_k, sigma) {
  completed <- sch[!is.na(sch$home_score) & !is.na(sch$away_score), ]
  games <- build_walkforward_games(epa, completed, seasons, mean(epa$n_off_plays, na.rm = TRUE))
  if (anyDuplicated(games$game_id)) stop("duplicate games in the walk-forward table", call. = FALSE)
  hist <- completed[completed$season >= MODERN_ERA_START_SEASON & completed$season <= max(seasons), ]
  elo <- run_elo_walkforward(hist, fatigue, elo_k)
  i <- match(games$game_id, elo$game_id)
  j <- match(games$game_id, qb$game_id)
  if (anyNA(j)) stop(sum(is.na(j)), " games have no quarterback adjustment", call. = FALSE)
  games$qb_shift <- qb$qb_shift[j]
  games$ridge_margin <- predict_ridge_massey_walkforward(games)
  games$elo_margin <- elo$elo_margin_pts[i]
  f <- compute_game_forecast(
    ridge_margin = games$ridge_margin + games$qb_shift, elo_margin = games$elo_margin + games$qb_shift,
    elo_available = !is.na(games$elo_margin), margin_sigma = sigma
  )
  games$prod_margin <- f$projected_margin
  games$prod_p <- f$home_win_prob
  games
}

nrs_brier <- function(p, y) (p - y)^2
nrs_logloss <- function(p, y) {
  p <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  -(y * log(p) + (1 - y) * log(1 - p))
}

# ---- Inputs ------------------------------------------------------------------------------------

# Relocated clubs keep one history (same map as LIVE_WP_FRANCHISE_MAP in config.R; tested).
NRS_FRANCHISE <- c(OAK = "LV", SD = "LAC", STL = "LA")
nrs_franchise <- function(code) ifelse(code %in% names(NRS_FRANCHISE), NRS_FRANCHISE[code], code) |> unname()

# Stadium tables and distance function, read out of fatigue_engine.R without running it.
nrs_stadiums <- function(path = "fatigue_engine.R") {
  env <- new.env(parent = globalenv())
  want <- c("NFL_STADIUM_DB", ".HISTORICAL_STADIUM_DB", "haversine_dist_miles")
  for (e in parse(path, keep.source = FALSE)) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && as.character(e[[2]])[1] %in% want) eval(e, env)
  }
  if (!all(vapply(want, exists, TRUE, envir = env, inherits = FALSE))) stop("stadium tables not found in ", path, call. = FALSE)
  db <- rbind(as.data.frame(env$NFL_STADIUM_DB), as.data.frame(env$.HISTORICAL_STADIUM_DB))
  if (anyDuplicated(db$team) || anyNA(db[c("lat", "lon", "timezone_offset")])) stop("bad stadium table", call. = FALSE)
  list(db = db, miles = env$haversine_dist_miles)
}

NRS_REST_CAP <- 14     # rules: rest days capped at 14 (REST_DAYS_CAP in config.R)
NRS_SHORT_MAX <- 5     # rules: short week, 5 days or fewer (.SHORT_WEEK_MAX_REST_DAYS in fatigue_engine.R)
NRS_BYE_MIN <- 12      # rules: off a bye, 12 days or more (.OFF_BYE_MIN_REST_DAYS in fatigue_engine.R)

# One row per scheduled game. Uses dates, clubs and the neutral flag only; never a score.
# Site of a game is the home club's stadium under its code that season. At a neutral site both travel
# figures are 0, and the next game's "previous site" is the club's own stadium.
nrs_features <- function(sch, stadiums) {
  need <- c("game_id", "season", "week", "game_type", "gameday", "weekday", "home_team", "away_team", "location")
  if (!all(need %in% names(sch))) stop("schedule lacks: ", paste(setdiff(need, names(sch)), collapse = ", "), call. = FALSE)
  sch <- as.data.frame(sch)[need]
  if (anyDuplicated(sch$game_id)) stop("duplicate game_id in the schedule", call. = FALSE)
  if (anyNA(sch$gameday) || anyNA(sch$weekday)) stop("schedule has a game without a date", call. = FALSE)
  if (!all(sch$location %in% c("Home", "Neutral"))) stop("unknown location code", call. = FALSE)
  if (!all(c(sch$home_team, sch$away_team) %in% stadiums$db$team)) stop("club without a stadium", call. = FALSE)
  sch$gameday <- as.Date(sch$gameday)
  sch$neutral <- as.integer(sch$location == "Neutral")
  side <- function(home) data.frame(
    game_id = sch$game_id, season = sch$season, gameday = sch$gameday, home = home,
    code = if (home) sch$home_team else sch$away_team, site = sch$home_team, neutral = sch$neutral
  )
  long <- rbind(side(TRUE), side(FALSE))
  long$club <- nrs_franchise(long$code)
  long <- long[order(long$club, long$gameday), ]
  if (anyDuplicated(long[c("club", "gameday")])) stop("a club plays twice on one date", call. = FALSE)
  prev <- c(NA, seq_len(nrow(long) - 1L))
  opener <- is.na(prev) | long$club != long$club[prev] | long$season != long$season[prev]
  long$opener <- opener
  long$gap <- ifelse(opener, NA, as.numeric(long$gameday - long$gameday[prev]))
  long$rest <- pmin(long$gap, NRS_REST_CAP)
  long$short <- as.integer(!opener & long$gap <= NRS_SHORT_MAX)
  long$bye <- as.integer(!opener & long$gap >= NRS_BYE_MIN)
  long$prev_neutral <- !opener & long$neutral[prev] == 1L
  long$prev_site <- ifelse(opener | long$prev_neutral, long$code, long$site[prev])
  trip <- function(from) {
    f <- stadiums$db[match(from, stadiums$db$team), ]
    t <- stadiums$db[match(long$site, stadiums$db$team), ]
    zones <- t$timezone_offset - f$timezone_offset
    away_from_table <- long$neutral == 1L
    data.frame(miles = ifelse(away_from_table, 0, stadiums$miles(f$lat, f$lon, t$lat, t$lon) / 1000),
               east = ifelse(away_from_table, 0, pmax(zones, 0)), west = ifelse(away_from_table, 0, pmax(-zones, 0)))
  }
  long <- cbind(long, setNames(trip(long$code), c("miles_home", "east_home", "west_home")),
                setNames(trip(long$prev_site), c("miles_prev", "east_prev", "west_prev")))
  h <- long[long$home, ]; h <- h[match(sch$game_id, h$game_id), ]
  a <- long[!long$home, ]; a <- a[match(sch$game_id, a$game_id), ]
  both <- !h$opener & !a$opener
  diff_or_0 <- function(x) ifelse(both, h[[x]] - a[[x]], 0)
  out <- data.frame(
    sch[c("game_id", "season", "week", "game_type", "gameday", "weekday")],
    home_code = sch$home_team, away_code = sch$away_team, home_club = h$club, away_club = a$club,
    home_gap = h$gap, away_gap = a$gap, home_prev_site = h$prev_site, away_prev_site = a$prev_site,
    home_prev_neutral = h$prev_neutral, away_prev_neutral = a$prev_neutral,
    rest_diff = diff_or_0("rest"), short_diff = diff_or_0("short"), bye_diff = diff_or_0("bye"),
    thursday = as.integer(sch$weekday == "Thursday"), monday = as.integer(sch$weekday == "Monday"),
    both_short = as.integer(h$short == 1L & a$short == 1L), opener = as.integer(h$opener | a$opener)
  )
  for (v in c("miles_home", "east_home", "west_home", "miles_prev", "east_prev", "west_prev")) out[[paste0(v, "_diff")]] <- h[[v]] - a[[v]]
  out$neutral <- sch$neutral
  rownames(out) <- NULL
  out
}

# The old hand-set term in points, home perspective, from fatigue_engine.R's own output.
nrs_old_term <- function(fatigue, game_id) {
  h <- fatigue[fatigue$is_home, ]; a <- fatigue[!fatigue$is_home, ]
  hd <- h$fatigue_drag_pts[match(game_id, h$game_id)]
  ad <- a$fatigue_drag_pts[match(game_id, a$game_id)]
  ifelse(is.na(ad), 0, ad) - ifelse(is.na(hd), 0, hd)
}

# ---- Fitting -----------------------------------------------------------------------------------

NRS_LAMBDA <- c(10^seq(-4, 3, by = 0.25), Inf)   # ridge penalties tried, inputs in sd units; Inf = no adjustment

# Every weight and penalty is fitted on rows that came through here.
nrs_training <- function(d, start, test_season) {
  t <- d[d$season >= start & d$season < test_season, ]
  if (any(t$game_type != "REG")) stop("training rows hold a postseason game", call. = FALSE)
  nrs_gate(t, test_season)
}
nrs_gate <- function(t, test_season) {
  if (!nrow(t) || any(t$season >= test_season)) stop("training rows hold the test season or a later one", call. = FALSE)
  t
}

# Weights for leftover margin `y`. Inputs centred on the training mean; the constant is kept apart.
nrs_ls <- function(x, y) {
  m <- colMeans(x)
  b <- setNames(numeric(ncol(x)), colnames(x))
  use <- apply(x, 2, function(v) length(unique(v)) > 1L)
  q <- qr(sweep(x, 2, m)[, use, drop = FALSE])
  if (q$rank < sum(use)) stop("inputs are not independent", call. = FALSE)
  b[use] <- qr.coef(q, y - mean(y))
  list(center = m, weights = b, constant = mean(y), lambda = NA_real_)
}
nrs_ridge_at <- function(x, y, lambda) {
  m <- colMeans(x)
  z <- sweep(x, 2, m)
  s <- sqrt(colMeans(z^2))
  b <- setNames(numeric(ncol(x)), colnames(x))
  use <- s > 0
  if (is.finite(lambda)) {
    z <- sweep(z[, use, drop = FALSE], 2, s[use], "/")
    b[use] <- solve(crossprod(z) / nrow(z) + diag(lambda, sum(use)), crossprod(z, y - mean(y)) / nrow(z))[, 1] / s[use]
  }
  list(center = m, weights = b, constant = mean(y), lambda = lambda)
}
nrs_adjust <- function(fit, x) as.numeric(sweep(x, 2, fit$center) %*% fit$weights)
# Penalty with the lowest squared error when each training season is left out in turn; larger wins a tie.
nrs_ridge <- function(x, y, season, grid = NRS_LAMBDA) {
  err <- vapply(grid, function(l) sum(vapply(unique(season), function(s) {
    out <- season == s
    f <- nrs_ridge_at(x[!out, , drop = FALSE], y[!out], l)
    sum((y[out] - f$constant - nrs_adjust(f, x[out, , drop = FALSE]))^2)
  }, 0)), 0) / length(y)
  c(nrs_ridge_at(x, y, max(grid[err <= min(err)])), list(cv = err))
}

# Candidate name -> parts and method, from the rules file.
nrs_candidates <- function(rules) {
  p <- lapply(rules$parts, unlist)
  mix <- function(...) list(inputs = unlist(p[c(...)], use.names = FALSE), method = "ridge")
  alone <- function(k) list(inputs = p[[k]], method = "ls")
  list(
    rest_schedule_travel = mix("rest", "schedule", "travel_home"),
    rest = alone("rest"), schedule = alone("schedule"), travel_home = alone("travel_home"),
    travel_prev = alone("travel_prev"), neutral = alone("neutral"),
    rest_schedule_travel_prev = mix("rest", "schedule", "travel_prev"),
    rest_schedule_travel_neutral = mix("rest", "schedule", "travel_home", "neutral"),
    old_term_full = list(method = "old", strength = 1), old_term_half = list(method = "old", strength = 0.5),
    constant_only = list(inputs = character(), method = "constant")
  )
}

nrs_fit <- function(cand, train) {
  y <- train$home_margin - train$prod_margin
  if (anyNA(y)) stop("training rows lack a margin", call. = FALSE)
  if (cand$method == "constant") return(list(center = numeric(), weights = numeric(), constant = mean(y), lambda = NA_real_))
  x <- as.matrix(train[cand$inputs])
  if (cand$method == "ls") nrs_ls(x, y) else nrs_ridge(x, y, train$season)
}
nrs_apply <- function(cand, fit, d) switch(cand$method,
  old = cand$strength * d$old_term,
  constant = rep(fit$constant, nrow(d)),
  nrs_adjust(fit, as.matrix(d[cand$inputs]))
)

# Adjustment in points for every candidate and test season; weights from earlier seasons only.
# Postseason games of a test season get that season's weights. `d` holds all seasons and game types.
nrs_walk_forward <- function(d, rules, seasons = unlist(rules$test_seasons)) {
  cands <- nrs_candidates(rules)
  reg <- d[d$game_type == "REG", ]
  out <- list(); fits <- list()
  for (s in seasons) {
    train <- nrs_training(reg, rules$train_start, s)
    test <- d[d$season == s, ]
    fits[[as.character(s)]] <- lapply(cands[vapply(cands, function(k) k$method != "old", TRUE)], nrs_fit, train = train)
    for (k in names(cands)) test[[paste0("adj_", k)]] <- nrs_apply(cands[[k]], fits[[as.character(s)]][[k]], test)
    out[[as.character(s)]] <- test
  }
  games <- do.call(rbind, out)
  rownames(games) <- NULL
  list(games = nrs_probabilities(games, names(cands), rules$sigma), fits = fits)
}
nrs_probabilities <- function(games, cands, sigma) {
  for (k in cands) games[[paste0("p_", k)]] <- pnorm((games$prod_margin + games[[paste0("adj_", k)]]) / sigma)
  games
}

# ---- Elo K -------------------------------------------------------------------------------------

# Same recursion as run_elo_walkforward() (tools/elo_model.R) without the per-game table work, so K can
# be refitted many times. The study checks it against that function before using it.
nrs_elo_margin <- function(g, k) {
  if (is.unsorted(order(g$gameday, g$game_id))) stop("games must be in date order", call. = FALSE)
  clubs <- unique(c(g$home_team, g$away_team))
  h <- match(g$home_team, clubs); a <- match(g$away_team, clubs)
  r <- rep(ELO_INITIAL_RATING, length(clubs)); last <- rep(NA_integer_, length(clubs))
  m <- g$home_score - g$away_score; s <- as.integer(g$season); out <- numeric(nrow(g))
  for (i in seq_along(m)) {
    for (t in c(h[i], a[i])) {
      if (!is.na(last[t]) && s[i] > last[t]) r[t] <- ELO_SEASON_CARRYOVER * r[t] + (1 - ELO_SEASON_CARRYOVER) * ELO_INITIAL_RATING
      last[t] <- s[i]
    }
    d <- r[h[i]] + ELO_HCA_POINTS - r[a[i]]
    y <- if (m[i] > 0) 1 else if (m[i] < 0) 0 else 0.5
    w <- if (m[i] > 0) d else -d
    move <- k * log(max(abs(m[i]), 1) + 1) * ELO_MOV_C / (0.001 * w + ELO_MOV_C) * (y - 1 / (1 + 10^(-d / 400)))
    r[h[i]] <- r[h[i]] + move; r[a[i]] <- r[a[i]] - move
    out[i] <- d / ELO_POINTS_PER_MARGIN_PT
  }
  out
}
# K by the optimiser of tools/derive_elo_k.R, without the old term, on seasons before `before`.
nrs_fit_k <- function(g, sigma, before) {
  g <- g[g$season < before, ]
  score <- g$season > min(g$season)
  y <- as.integer(g$home_score > g$away_score)[score]
  o <- optimize(function(k) mean((pnorm(nrs_elo_margin(g, k)[score] / sigma) - y)^2), c(2, 60), tol = 0.5)
  list(k = o$minimum, brier = o$objective, n = sum(score))
}

# ---- Scoring -----------------------------------------------------------------------------------

nrs_block_id <- function(d, block) switch(block,
  season_week = paste(d$season, d$week), home_team_season = paste(d$home_club, d$season), season = as.character(d$season),
  stop("unknown block: ", block, call. = FALSE)
)
# Mean and 95% percentile interval of `x`, whole blocks resampled with replacement.
nrs_interval <- function(x, block, n_boot, seed) {
  if (!length(x) || anyNA(x)) stop("nothing to resample, or a missing difference", call. = FALSE)
  s <- rowsum(x, block)[, 1]; n <- rowsum(rep(1, length(x)), block)[, 1]
  set.seed(seed)
  w <- rmultinom(n_boot, length(s), rep(1, length(s)))
  q <- unname(quantile(colSums(w * s) / colSums(w * n), c(0.025, 0.975)))
  list(estimate = mean(x), low = q[1], high = q[2], blocks = length(s), n = length(x))
}

# Phrase from the skill's section 11. `iv` is a list of intervals, below zero favouring the candidate.
NRS_SHOWN_DIGITS <- 5L
nrs_verdict <- function(iv, smallest) {
  lo <- round(vapply(iv, `[[`, 0, "low"), NRS_SHOWN_DIGITS); hi <- round(vapply(iv, `[[`, 0, "high"), NRS_SHOWN_DIGITS)
  if (!length(iv) || anyNA(c(lo, hi))) stop("verdict needs every interval", call. = FALSE)
  if (all(hi < 0)) return(if (all(hi < -smallest)) "better" else "better, by less than the difference that matters")
  if (all(lo > 0)) return(if (all(lo > smallest)) "worse" else "worse, by less than the difference that matters")
  if (all(lo <= 0 & hi >= 0)) "cannot be told apart" else "cannot be told apart (checks disagree)"
}

nrs_check_sets <- function(d, reloc, checks) {
  one <- function(k) switch(k,
    all = list(all = d), without_2020 = list(without_2020 = d[d$season != 2020, ]),
    without_2022 = list(without_2022 = d[d$season != 2022, ]), without_neutral = list(without_neutral = d[d$neutral == 0, ]),
    with_relocated_clubs = list(with_relocated_clubs = reloc),
    leave_one_season_out = setNames(lapply(unique(d$season), function(s) d[d$season != s, ]), paste0("leave_out_", unique(d$season))),
    stop("unknown check: ", k, call. = FALSE)
  )
  do.call(c, lapply(unlist(checks), one))
}

nrs_slope <- function(p, y) unname(coef(glm(y ~ qlogis(p), family = binomial()))[2])
nrs_tenths <- function(p, y) {
  b <- pmin(floor(p * 10), 9)
  lapply(sort(unique(b)), function(k) list(from = k / 10, n = sum(b == k), forecast = mean(p[b == k]), won = sum(y[b == k]), share = mean(y[b == k])))
}
nrs_scores <- function(d, p) list(n = nrow(d), brier = mean(nrs_brier(p, d$home_win)), logloss = mean(nrs_logloss(p, d$home_win)),
  correct = sum((p > 0.5) == (d$home_win == 1)), accuracy = mean((p > 0.5) == (d$home_win == 1)), slope = nrs_slope(p, d$home_win))

# One candidate against production in every block and check. No ties in `d` or `reloc`.
nrs_compare <- function(d, reloc, cand, rules, n_boot = rules$n_boot, reference = "prod_p") {
  sets <- nrs_check_sets(d, reloc, rules$checks)
  by <- function(score) lapply(sets, function(x) {
    if (any(x$home_margin == 0)) stop("a tie reached the scoring", call. = FALSE)
    diff <- score(x[[cand]], x$home_win) - score(x[[reference]], x$home_win)
    lapply(setNames(nm = unlist(rules$blocks)), function(b) nrs_interval(diff, nrs_block_id(x, b), n_boot, rules$seed))
  })
  brier <- by(nrs_brier); logloss <- by(nrs_logloss)
  half <- function(iv) max(vapply(iv, function(i) (i$high - i$low) / 2, 0))
  list(
    brier = brier, logloss = logloss,
    verdict = nrs_verdict(unlist(brier, recursive = FALSE), rules$smallest_difference$brier),
    verdict_logloss = nrs_verdict(unlist(logloss, recursive = FALSE), 0),
    detectable_brier = half(brier$all), detectable_logloss = half(logloss$all),
    scores = nrs_scores(d, d[[cand]])
  )
}

# The rules' three outcomes for the primary comparison.
nrs_decision <- function(cmp, reference_slope, rules) {
  sm <- rules$smallest_difference$brier
  hi <- function(iv) round(vapply(iv, `[[`, 0, "high"), NRS_SHOWN_DIGITS)
  b <- hi(unlist(cmp$brier, recursive = FALSE))
  if (!all(b < 0)) return("do not adopt")
  full <- all(b < -sm) && all(hi(cmp$logloss$all) < 0) &&
    abs(cmp$scores$slope - 1) <= abs(reference_slope - 1) + rules$adopt_calibration_slope_tolerance
  if (full) "adopt" else "early read"
}

# ---- Holdout -----------------------------------------------------------------------------------

# Weights on every season before the holdout, in the shape saved to the frozen file.
nrs_freeze <- function(d, rules) {
  cands <- nrs_candidates(rules)
  train <- nrs_training(d[d$game_type == "REG", ], rules$train_start, rules$holdout)
  fits <- lapply(cands[vapply(cands, function(k) k$method != "old", TRUE)], nrs_fit, train = train)
  lapply(fits, function(f) list(center = as.list(f$center), weights = as.list(f$weights), constant = f$constant,
    lambda = if (is.infinite(f$lambda)) "infinite" else f$lambda))
}
nrs_score_frozen <- function(d, frozen, rules) {
  cands <- nrs_candidates(rules)
  for (k in names(cands)) {
    f <- frozen[[k]]
    if (cands[[k]]$method != "old") {
      if (is.null(f) || !setequal(names(f$weights), cands[[k]]$inputs)) stop("frozen file lacks ", k, call. = FALSE)
      f <- list(center = unlist(f$center)[cands[[k]]$inputs], weights = unlist(f$weights)[cands[[k]]$inputs], constant = f$constant)
    }
    d[[paste0("adj_", k)]] <- nrs_apply(cands[[k]], f, d)
  }
  nrs_probabilities(d, names(cands), rules$sigma)
}

# Runs the holdout once: guards, committed receipt, run log, committed marker, then the score.
nrs_holdout_stage <- function(name, dir, load_fn, score_fn, trailer = character()) {
  f <- function(x) file.path(dir, paste0(name, x))
  marker <- f("_holdout_scoring"); receipt <- f("_holdout_receipt.log")
  git <- function(...) suppressWarnings(system2("git", shQuote(c(...)), stdout = TRUE, stderr = TRUE))
  ok <- function(x) is.null(attr(x, "status"))
  commit <- function(path, msg) {
    a <- git("add", "-f", path)
    b <- git("commit", "-q", "-m", paste(c(msg, if (length(trailer)) c("", trailer)), collapse = "\n"))
    if (!ok(a) || !ok(b)) stop("could not commit ", path, ": ", paste(c(a, b), collapse = " "), call. = FALSE)
  }
  if (file.exists(marker) || length(git("log", "--all", "--oneline", "--", marker))) {
    stop("holdout seen once: the scoring marker exists; ask the owner, no rerun", call. = FALSE)
  }
  for (p in c(f("_frozen.json"), f("_fit_results.json"))) {
    if (!ok(git("ls-files", "--error-unmatch", p)) || !ok(git("diff", "--quiet", "HEAD", "--", p))) stop(p, " is not committed", call. = FALSE)
  }
  if (length(git("status", "--porcelain"))) stop("working tree is not clean", call. = FALSE)
  cat(sprintf("%s\tscript_commit=%s\tfrozen_blob=%s\n", format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    git("rev-parse", "HEAD"), git("rev-parse", paste0("HEAD:", f("_frozen.json")))), file = receipt, append = TRUE)
  commit(receipt, paste("chore(research): holdout receipt,", name))
  con <- file(f("_holdout_run.log"), open = "at")
  sink(con); sink(con, type = "message")
  on.exit({ sink(type = "message"); sink(); close(con) }, add = TRUE)
  cat("holdout run start", format(Sys.time(), tz = "UTC"), "UTC\n")
  h <- load_fn()
  stamp <- format(Sys.time(), tz = "UTC")
  writeLines(stamp, marker)
  cat("scoring marker written", stamp, "UTC\n")
  commit(marker, paste("chore(research): holdout scoring marker,", name))
  out <- score_fn(h)
  cat("holdout scored", format(Sys.time(), tz = "UTC"), "UTC\n")
  invisible(out)
}

# ---- Games table -------------------------------------------------------------------------------

# Production with another Elo margin: the same average and QB adjustment as nrs_production_forecast().
nrs_with_elo <- function(d, elo_margin, sigma) {
  if (length(elo_margin) != nrow(d) || anyNA(elo_margin)) stop("an Elo margin is missing", call. = FALSE)
  f <- compute_game_forecast(ridge_margin = d$ridge_margin + d$qb_shift, elo_margin = elo_margin + d$qb_shift,
    elo_available = rep(TRUE, nrow(d)), margin_sigma = sigma)
  d$elo_margin <- elo_margin; d$prod_margin <- f$projected_margin; d$prod_p <- f$home_win_prob
  d
}
# Production's forecast joined to the inputs and the old term. `features` covers every scheduled game.
nrs_games_table <- function(prod, features, fatigue) {
  i <- match(prod$game_id, features$game_id)
  if (anyNA(i)) stop("a scored game is not in the schedule", call. = FALSE)
  keep <- c("home_win", "home_margin", "ridge_margin", "elo_margin", "qb_shift", "prod_margin", "prod_p")
  d <- cbind(features[i, ], prod[keep], old_term = nrs_old_term(fatigue, prod$game_id))
  rownames(d) <- NULL
  if (anyNA(d[setdiff(names(d), c("home_gap", "away_gap"))])) stop("missing values in the games table", call. = FALSE)
  d
}
nrs_map_codes <- function(sch) { sch$home_team <- nrs_franchise(sch$home_team); sch$away_team <- nrs_franchise(sch$away_team); sch }

# Per season: what the schedule holds, and how it compares with the two other rest-day sources.
nrs_data_checks <- function(sch, features, fatigue, scored_ids) {
  sch <- as.data.frame(sch)[match(features$game_id, sch$game_id), ]
  key <- function(home) match(paste(features$game_id, home), paste(fatigue$game_id, fatigue$is_home))
  fh <- fatigue[key(TRUE), ]; fa <- fatigue[key(FALSE), ]
  differ <- function(a, b) rowSums(cbind(is.na(a) != is.na(b), !is.na(a) & !is.na(b) & abs(a - b) > 1e-9))
  mine_h <- pmin(features$home_gap, NRS_REST_CAP); mine_a <- pmin(features$away_gap, NRS_REST_CAP)
  usual <- ave(as.character(sch$stadium_id), sch$home_team, sch$season, FUN = function(v) names(sort(table(v), decreasing = TRUE))[1])
  done <- !is.na(sch$home_score) & !is.na(sch$away_score)
  old <- sch$home_team %in% names(NRS_FRANCHISE) | sch$away_team %in% names(NRS_FRANCHISE)
  one <- data.frame(
    season = sch$season, scheduled = 1, completed = done, regular = sch$game_type == "REG", completed_regular = done & sch$game_type == "REG",
    ties = done & sch$home_score == sch$away_score,
    missing_date = is.na(sch$gameday), missing_kickoff_time = is.na(sch$gametime) | !nzchar(sch$gametime),
    weekday_disagrees_with_date = features$weekday != c("Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday")[as.POSIXlt(features$gameday)$wday + 1],
    neutral = features$neutral, neutral_regular = features$neutral == 1 & sch$game_type == "REG",
    home_listed_but_other_stadium = features$neutral == 0 & sch$stadium_id != usual,
    old_club_code = old, not_scored_by_harness = done & !features$game_id %in% scored_ids & sch$season >= 2003,
    not_scored_other_reason = done & !features$game_id %in% scored_ids & sch$season >= 2003 & !old,
    opener = features$opener, thursday = features$thursday, monday = features$monday, both_short = features$both_short,
    one_short = features$short_diff != 0, one_off_bye = features$bye_diff != 0,
    team_gaps_over_14 = (features$home_gap > 14 & !is.na(features$home_gap)) + (features$away_gap > 14 & !is.na(features$away_gap)),
    team_previous_site_neutral = features$home_prev_neutral + features$away_prev_neutral,
    team_rest_differs_from_fatigue_file = differ(mine_h, fh$rest_days) + differ(mine_a, fa$rest_days),
    team_rest_differs_from_nflverse = differ(ifelse(is.na(features$home_gap), NA, features$home_gap), ifelse(is.na(features$home_gap), NA, sch$home_rest)) +
      differ(ifelse(is.na(features$away_gap), NA, features$away_gap), ifelse(is.na(features$away_gap), NA, sch$away_rest))
  )
  out <- aggregate(. ~ season, data = data.frame(lapply(one, as.numeric)), FUN = sum, na.action = na.pass)
  if (anyNA(out)) stop("a data check has missing counts", call. = FALSE)
  out
}
