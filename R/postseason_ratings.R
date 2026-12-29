# ==============================================================================
# R/postseason_ratings.R - functions for the study of playoff games in the power ratings
# (NFL_analytics#517). Called by tools/postseason_ratings_study.R and its tests. Rules:
# docs/research/postseason_ratings_rules.md. Function definitions and named constants only.
#
# `w` is the weight of a playoff game: 1 = an ordinary game (production), 0 = left out.
# `m` is the production code's environment, nht_model_env() in R/neutral_home_term.R.
# ==============================================================================

# Fold seed of production's ridge fit: fit_ridge_massey(), tools/ridge_massey_model.R.
PSR_RIDGE_SEED <- 20260917L
# Smallest number of training rows for a fit: predict_ridge_massey_walkforward(), same file.
PSR_RIDGE_MIN_ROWS <- 100L
# Last regular-season week of the carry-over group: rules, "weeks 1 to 4".
PSR_CARRY_WEEKS <- 4L
# Decimals at which a range end counts as zero. The smallest difference that matters is 0.0005,
# so four decimals would hide a tenth of it.
PSR_DIGITS <- 5L
# Weight per input for each variant: rules, "Variants".
PSR_VARIANTS <- list(A = c(elo = 1, epa = 1, ridge = 1), B = c(elo = 0, epa = 0, ridge = 0),
                     C1 = c(elo = 0, epa = 1, ridge = 1), C2 = c(elo = 1, epa = 0, ridge = 1),
                     C3 = c(elo = 1, epa = 1, ridge = 0),
                     D1 = c(elo = 1 / 3, epa = 1 / 3, ridge = 1 / 3), D2 = c(elo = 2 / 3, epa = 2 / 3, ridge = 2 / 3))

psr_game_type <- function(game_id, sch) {
  type <- sch$game_type[match(game_id, sch$game_id)]
  if (anyNA(type)) stop(sum(is.na(type)), " game(s) have no game type in the schedule")
  type
}

# ---- Elo --------------------------------------------------------------------------------------
# run_elo_walkforward() (tools/elo_model.R) with the rating change after a playoff game times w.
psr_elo <- function(m, done, w) {
  done <- dplyr::arrange(done, gameday, game_id)
  neutral <- m$neutral_site_flags(done)
  weight <- ifelse(done$game_type == "REG", 1, w)
  n <- nrow(done)
  rating <- last_season <- numeric(0)
  home_pre <- away_pre <- diff <- numeric(n)
  current <- function(team, season) {
    if (is.na(rating[team])) return(m$ELO_INITIAL_RATING)
    if (season > last_season[[team]]) m$ELO_SEASON_CARRYOVER * rating[[team]] + (1 - m$ELO_SEASON_CARRYOVER) * m$ELO_INITIAL_RATING
    else rating[[team]]
  }
  for (i in seq_len(n)) {
    h <- done$home_team[i]; a <- done$away_team[i]; s <- done$season[i]
    home_pre[i] <- current(h, s); away_pre[i] <- current(a, s)
    diff[i] <- m$elo_game_diff(home_pre[i], away_pre[i], neutral[i])
    p <- 1 / (1 + 10^(-diff[i] / 400))
    margin <- done$home_score[i] - done$away_score[i]
    y <- if (margin == 0) 0.5 else as.integer(margin > 0)
    winner_diff <- if (margin > 0) diff[i] else -diff[i]
    size <- log(max(abs(margin), 1) + 1) * (m$ELO_MOV_C / (0.001 * winner_diff + m$ELO_MOV_C))
    shift <- weight[i] * m$ELO_K_FACTOR * size * (y - p)
    rating[h] <- home_pre[i] + shift; rating[a] <- away_pre[i] - shift
    last_season[c(h, a)] <- s
  }
  data.frame(game_id = done$game_id, home_elo = home_pre, away_elo = away_pre, elo_margin = diff / m$ELO_POINTS_PER_MARGIN_PT)
}

# ---- efficiency ratings ------------------------------------------------------------------------
# Mean of the last `size` counted games up to and including each game. `use` marks the counted games;
# production's .roll_mean_trailing() (epa_metrics_engine.R) counts all.
psr_trailing_mean <- function(x, use, size) {
  vapply(seq_along(x), function(i) {
    k <- tail(which(use[seq_len(i)]), size)
    if (length(k)) mean(x[k], na.rm = TRUE) else NA_real_
  }, numeric(1))
}

# The ratings table with its two rolling columns set to w * today's + (1 - w) * the regular-season-only figure.
psr_roll <- function(m, epa, sch, w) {
  if (w == 1) return(epa)
  epa <- dplyr::arrange(epa, team, game_date, week)
  regular <- psr_game_type(epa$game_id, sch) == "REG"
  for (one in c("off_epa_per_play", "def_epa_per_play_allowed")) {
    roll <- paste0(one, "_roll")
    only <- unsplit(lapply(split(seq_len(nrow(epa)), epa$team), function(i) psr_trailing_mean(epa[[one]][i], regular[i], m$ROLLING_WINDOW_SIZE)), epa$team)
    epa[[roll]] <- if (w == 0) only else w * epa[[roll]] + (1 - w) * only
  }
  epa
}

# Playoff games a team had played this season before the week's cutoff (build_walkforward_games()'s cutoff).
psr_playoff_games_before <- function(m, g, epa, done) {
  cutoff <- tapply(as.numeric(as.Date(done$gameday)), paste(done$season, done$week), min)
  cut <- cutoff[paste(g$season, g$week)]
  po <- epa[psr_game_type(epa$game_id, done) != "REG", ]
  count <- function(team) vapply(seq_len(nrow(g)), function(i)
    sum(po$team == team[i] & po$season == g$season[i] & as.numeric(as.Date(po$game_date)) < cut[i]), integer(1))
  list(home = count(m$current_team_code(g$home_team)), away = count(m$current_team_code(g$away_team)))
}

# Production's walk-forward table, fed the reweighted rolling figures and games-played counts.
psr_games <- function(m, epa, done, seasons, w) {
  g <- m$build_walkforward_games(psr_roll(m, epa, done, w), done, seasons, mean(epa$n_off_plays, na.rm = TRUE))
  if (w != 1) {
    played <- psr_playoff_games_before(m, g, epa, done)
    g$home_gp <- g$home_gp - (1 - w) * played$home
    g$away_gp <- g$away_gp - (1 - w) * played$away
  }
  g$game_type <- psr_game_type(g$game_id, done)
  g
}

# ---- ridge -------------------------------------------------------------------------------------
# predict_ridge_massey_walkforward() (tools/ridge_massey_model.R) with weight w on playoff training rows.
psr_ridge <- function(m, g, w, seed = PSR_RIDGE_SEED) {
  weight <- ifelse(g$game_type == "REG", 1, w)
  margin <- rep(NA_real_, nrow(g)); fits <- list()
  for (s in sort(unique(g$season))) {
    train <- which(g$season < s & weight > 0); test <- which(g$season == s)
    if (length(train) < PSR_RIDGE_MIN_ROWS) { margin[test] <- m$fallback_margin(g[test, ]); next }
    set.seed(seed)
    fit <- glmnet::cv.glmnet(m$build_ridge_features(g[train, ]), g$home_margin[train], weights = weight[train], alpha = 0, nfolds = 5)
    margin[test] <- m$predict_ridge_margin(fit, g[test, ])
    fits[[length(fits) + 1L]] <- data.frame(season = s, rows = length(train), lambda = fit$lambda.min,
                                            t(as.matrix(coef(fit, s = "lambda.min"))[, 1]), check.names = FALSE)
  }
  list(margin = margin, fits = dplyr::bind_rows(fits))
}

# ---- forecasts ---------------------------------------------------------------------------------
# The backup-quarterback shift, home side's point of view; no record = no shift.
psr_qb_shift <- function(m, g, flags) {
  backup <- function(team) {
    b <- flags$qb_backup_started[match(paste(g$season, g$week, team), paste(flags$season, flags$week, flags$team))]
    ifelse(is.na(b), 0, as.integer(b))
  }
  m$QB_INJURY_RATING_PENALTY_PTS * (backup(g$away_team) - backup(g$home_team))
}

# All variants' forecasts of every game. `variants` is a named list of weights like PSR_VARIANTS.
psr_forecasts <- function(m, epa, sch, starters, seasons, variants = PSR_VARIANTS, seed = PSR_RIDGE_SEED) {
  done <- sch[!is.na(sch$home_score) & !is.na(sch$away_score) & sch$season >= m$MODERN_ERA_START_SEASON & sch$season <= max(seasons), ]
  epa_in <- epa[epa$season <= max(seasons), ]
  if (!all(epa_in$game_id %in% done$game_id)) stop("the ratings table holds games that are not completed games of the schedule")
  epa_in_plays <- mean(epa$n_off_plays, na.rm = TRUE)
  key <- function(w) sprintf("%.6f", w)
  weights <- function(part) unique(vapply(variants, function(v) v[[part]], 0))
  elo <- lapply(setNames(weights("elo"), key(weights("elo"))), function(w) psr_elo(m, done, w))
  tables <- lapply(setNames(weights("epa"), key(weights("epa"))), function(w) {
    e <- epa_in; e$n_off_plays <- epa_in_plays   # production's scale: the whole file's average
    psr_games(m, e, done, seasons, w)
  })
  flags <- m$compute_qb_backup_flags(starters)
  lapply(variants, function(v) {
    g <- tables[[key(v[["epa"]])]]
    e <- elo[[key(v[["elo"]])]]; i <- match(g$game_id, e$game_id)
    if (anyNA(i)) stop("a rated game has no Elo row")
    g$home_elo <- e$home_elo[i]; g$away_elo <- e$away_elo[i]; g$elo_margin <- e$elo_margin[i]
    ridge <- psr_ridge(m, g, v[["ridge"]], seed)
    g$ridge_margin <- ridge$margin
    g$qb_shift <- psr_qb_shift(m, g, flags)
    f <- m$compute_game_forecast(ridge_margin = g$ridge_margin + g$qb_shift, elo_margin = g$elo_margin + g$qb_shift, elo_available = TRUE)
    g$margin_forecast <- f$projected_margin; g$p <- f$home_win_prob
    attr(g, "fits") <- ridge$fits
    g
  })
}

# Largest gap between two sets of forecasts of the same games; stops if the games differ.
psr_max_gap <- function(a, b, column) {
  if (!setequal(a$game_id, b$game_id) || anyDuplicated(a$game_id) || anyDuplicated(b$game_id)) stop("the two tables hold different games")
  x <- abs(a[[column]] - b[[column]][match(a$game_id, b$game_id)])
  if (anyNA(x)) stop("a missing ", column)
  max(x)
}

# ---- scores and ranges -------------------------------------------------------------------------
psr_carry_year <- function(season, week, game_type) ifelse(game_type == "REG" & week <= PSR_CARRY_WEEKS, season - 1L, season)

# Mean of d with a range at `level` from resampling whole blocks.
psr_interval <- function(d, block, n_boot, seed, level) {
  s <- rowsum(d, block)[, 1]; n <- rowsum(rep(1, length(d)), block)[, 1]; k <- length(s)
  set.seed(seed)
  j <- matrix(sample.int(k, k * n_boot, replace = TRUE), nrow = k)
  b <- colSums(matrix(s[j], nrow = k)) / colSums(matrix(n[j], nrow = k))
  q <- unname(quantile(b, c((1 - level) / 2, (1 + level) / 2)))
  data.frame(n_games = length(d), estimate = mean(d), lo = q[1], hi = q[2], n_blocks = k)
}

# The skill's exact words (lower is better).
psr_verdict <- function(lo, hi, smallest, digits = PSR_DIGITS) {
  lo <- round(lo, digits); hi <- round(hi, digits)
  better <- hi < 0; worse <- lo > 0
  if (all(better)) return(if (all(-hi > smallest)) "better" else "better, by less than the difference that matters")
  if (all(worse)) return(if (all(lo > smallest)) "worse" else "worse, by less than the difference that matters")
  if (!any(better) && !any(worse)) "cannot be told apart" else "cannot be told apart (checks disagree)"
}

# The rules' decision table.
psr_decision <- function(primary, secondary) {
  if (grepl("^cannot be told apart", primary)) return("cannot tell")
  if (primary == "better" && !any(grepl("^worse", secondary))) return("adopt")
  "keep"
}

# Logistic calibration: slope 1 and intercept 0 are perfect. Ten groups of near-equal size by forecast.
psr_calibration <- function(p, y) {
  b <- unname(coef(glm(y ~ qlogis(p), family = binomial())))
  grp <- ceiling(10 * rank(p, ties.method = "first") / length(p))
  list(intercept = b[1], slope = b[2],
       groups = data.frame(group = 1:10, games = as.vector(table(grp)), forecast = as.vector(tapply(p, grp, mean)),
                           home_won = as.vector(tapply(y, grp, sum))))
}
