# ==============================================================================
# R/home_components.R - helpers for the home-advantage components study
# (NBA_analytics#568). Research only; not sourced by any pipeline stage.
# Tested in tests/test_home_components.R.
#
#   hc_classify()     play rows -> logical event flags (shot type, made, free
#                     throw, turnover, offensive rebound, personal foul).
#   hc_game_counts()  one season of play-by-play (already checked and ordered)
#                     -> regulation counts per game and side.
#   hc_components()   league totals per game for home and road -> the margin
#                     split two ways (scoring parts; possession parts), each of
#                     which adds up exactly, with the residual named.
#   hc_boot()         game or date block bootstrap of hc_components().
#   hc_trend_step()   linear trend against a single step, with
#                     leave-one-season-out prediction error.
# ==============================================================================

HC_COUNTS <- c("fg3a", "fg3m", "fg2a", "fg2m", "fta", "ftm", "tov", "orb", "pf")

# Event flags. Rules (fixed before the hand-check sample was drawn):
#   field-goal attempt  shooting_play and not a free throw
#   three made          made and score_value 3
#   three missed        missed and (text says "three point" or shot_distance >= 22); where
#                       the row has points_attempted (complete from 2024-25; partial in
#                       2020-21 to 2023-24), points_attempted == 3
#   turnover            type contains "Turnover" (not "No Turnover"), or "Traveling"
#   offensive rebound   "Offensive Rebound" credited to a player (team rebounds left out,
#                       as in the box score)
#   personal foul       type contains "Foul" but not Technical / Turnover / "No Foul",
#                       or "Offensive Charge"
hc_classify <- function(type, text, shooting, scoring, score_value, shot_distance, athlete, points_attempted = NULL) {
  type <- as.character(type); type[is.na(type)] <- ""
  text <- as.character(text); text[is.na(text)] <- ""
  shooting <- !is.na(shooting) & as.logical(shooting)
  made <- !is.na(scoring) & as.logical(scoring)
  sv <- suppressWarnings(as.numeric(score_value))
  dist <- suppressWarnings(as.numeric(shot_distance))
  ft <- startsWith(type, "Free Throw")
  fga <- shooting & !ft
  three_txt <- grepl("three point", text, ignore.case = TRUE)
  fg3m <- fga & made & !is.na(sv) & sv == 3
  fg3_miss <- fga & !made & (three_txt | (!is.na(dist) & dist >= 22))
  if (!is.null(points_attempted)) {             # ESPN's own field, where a season has it
    pa <- suppressWarnings(as.numeric(points_attempted))
    has <- fga & !is.na(pa)
    fg3_miss[has] <- !made[has] & pa[has] == 3
  }
  fg3a <- fg3m | fg3_miss
  data.frame(
    fg3a = fg3a, fg3m = fg3m,
    fg2a = fga & !fg3a, fg2m = fga & made & !fg3m,
    fta = ft, ftm = ft & made,
    tov = (grepl("Turnover", type, fixed = TRUE) & type != "No Turnover") | type == "Traveling",
    orb = type == "Offensive Rebound" & !is.na(athlete),
    pf = (grepl("Foul", type, fixed = TRUE) & !grepl("Technical|Turnover|^No Foul", type)) | type == "Offensive Charge",
    three_text = fga & three_txt
  )
}

# Counts per game and side, regulation by default (max_period = Inf for the full game). `d` needs game_id, period_number, side
# ("home"/"away"/NA) and the columns hc_classify() reads. Returns one row per
# game_id with home_<count> and away_<count> columns.
hc_game_counts <- function(d, max_period = 4L) {
  need <- c("game_id", "period_number", "side", "type_text", "text", "shooting_play", "scoring_play",
            "score_value", "shot_distance", "athlete_id_1")
  miss <- setdiff(need, names(d))
  if (length(miss)) stop("hc_game_counts: missing columns ", paste(miss, collapse = ", "))
  r <- d[!is.na(d$period_number) & d$period_number <= max_period, , drop = FALSE]
  f <- hc_classify(r$type_text, r$text, r$shooting_play, r$scoring_play, r$score_value,
                   r$shot_distance, r$athlete_id_1, r$points_attempted)
  M <- as.matrix(f[, HC_COUNTS]) * 1
  ids <- sort(unique(as.character(d$game_id)))
  out <- data.frame(game_id = ids, stringsAsFactors = FALSE)
  for (sd in c("home", "away")) {
    me <- r$side %in% sd
    s <- rowsum(M * me, as.character(r$game_id))
    s <- s[match(ids, rownames(s)), , drop = FALSE]
    s[is.na(s)] <- 0
    colnames(s) <- paste0(sd, "_", HC_COUNTS)
    out <- cbind(out, s)
  }
  rownames(out) <- NULL
  out
}

.mid <- function(h, a) (h + a) / 2
.rate <- function(m, a) ifelse(a > 0, m / a, 0)

# Margin parts from league totals per game. `h` and `a` are named numeric
# vectors (or one-row matrices) with pts (regulation points from the score),
# poss (counted possessions) and HC_COUNTS. Each product x*y is split by the
# midpoint rule x_h*y_h - x_a*y_a = (x_h - x_a)*mean(y) + (y_h - y_a)*mean(x),
# which is exact, so each set of parts adds up to its total.
hc_components <- function(h, a) {
  g <- function(v, k) as.numeric(v[[k]])
  H <- function(k) g(h, k); A <- function(k) g(a, k)
  p3h <- .rate(H("fg3m"), H("fg3a")); p3a <- .rate(A("fg3m"), A("fg3a"))
  p2h <- .rate(H("fg2m"), H("fg2a")); p2a <- .rate(A("fg2m"), A("fg2a"))
  pfh <- .rate(H("ftm"), H("fta")); pfa <- .rate(A("ftm"), A("fta"))
  shot_h <- 3 * H("fg3m") + 2 * H("fg2m") + H("ftm")
  shot_a <- 3 * A("fg3m") + 2 * A("fg2m") + A("ftm")
  margin <- H("pts") - A("pts")
  scoring <- c(
    three_attempts = 3 * (H("fg3a") - A("fg3a")) * .mid(p3h, p3a),
    three_accuracy = 3 * (p3h - p3a) * .mid(H("fg3a"), A("fg3a")),
    two_attempts = 2 * (H("fg2a") - A("fg2a")) * .mid(p2h, p2a),
    two_accuracy = 2 * (p2h - p2a) * .mid(H("fg2a"), A("fg2a")),
    ft_attempts = (H("fta") - A("fta")) * .mid(pfh, pfa),
    ft_accuracy = (pfh - pfa) * .mid(H("fta"), A("fta")),
    scoring_residual = margin - (shot_h - shot_a))
  # possession parts: points = shot opportunities x points per opportunity,
  # opportunities = FGA + 0.44 FTA = possessions - turnovers + offensive rebounds + R
  opp_h <- H("fg3a") + H("fg2a") + 0.44 * H("fta"); opp_a <- A("fg3a") + A("fg2a") + 0.44 * A("fta")
  pps_h <- .rate(H("pts"), opp_h); pps_a <- .rate(A("pts"), opp_a)
  rh <- opp_h - (H("poss") - H("tov") + H("orb")); ra <- opp_a - (A("poss") - A("tov") + A("orb"))
  pm <- .mid(pps_h, pps_a)
  possession <- c(
    pace = (H("poss") - A("poss")) * pm,
    turnovers = -(H("tov") - A("tov")) * pm,
    offensive_rebounds = (H("orb") - A("orb")) * pm,
    shot_making = (pps_h - pps_a) * .mid(opp_h, opp_a),
    possession_residual = (rh - ra) * pm)
  c(margin = margin, scoring, possession,
    fouls_diff = H("pf") - A("pf"), poss_mean = .mid(H("poss"), A("poss")))
}

# Block bootstrap of hc_components(). G: data.frame of games with home_<k> and
# away_<k> columns for k in c("pts", "poss", HC_COUNTS); `block` groups games
# (game_id for a game bootstrap, game_date for a date bootstrap). Returns a
# n_boot x parts matrix. The caller sets the seed.
hc_boot <- function(G, block, n_boot) {
  ks <- c("pts", "poss", HC_COUNTS)
  X <- as.matrix(G[, c(paste0("home_", ks), paste0("away_", ks))])
  X <- cbind(X, games = 1)
  B <- rowsum(X, as.character(block))
  nb <- nrow(B)
  W <- rmultinom(n_boot, nb, rep(1 / nb, nb))
  S <- crossprod(W, B)
  t(apply(S, 1, function(s) {
    n <- s[["games"]]
    h <- setNames(s[paste0("home_", ks)] / n, ks); a <- setNames(s[paste0("away_", ks)] / n, ks)
    hc_components(h, a)
  }))
}

# Team-season block holding a team's home AND road games (NBA_analytics#568,
# amendment 1). Each game belongs to two blocks, its home team's and its road
# team's; a block's sums are all its games as recorded (home side, road side).
# Drawing every block once counts every game twice, so the point estimate is
# unchanged, and a team's strength adds to the home side in its home games and
# to the road side in its road games. The caller sets the seed.
hc_boot_pair <- function(G, home_block, away_block, n_boot) {
  ks <- c("pts", "poss", HC_COUNTS)
  X <- as.matrix(G[, c(paste0("home_", ks), paste0("away_", ks))])
  X <- cbind(X, games = 1)
  hb <- rowsum(X, as.character(home_block)); ab <- rowsum(X, as.character(away_block))
  ids <- sort(union(rownames(hb), rownames(ab)))
  B <- matrix(0, length(ids), ncol(X), dimnames = list(ids, colnames(X)))
  B[rownames(hb), ] <- B[rownames(hb), ] + hb
  B[rownames(ab), ] <- B[rownames(ab), ] + ab
  nb <- nrow(B)
  W <- rmultinom(n_boot, nb, rep(1 / nb, nb))
  S <- crossprod(W, B)
  t(apply(S, 1, function(s) {
    n <- s[["games"]]
    h <- setNames(s[paste0("home_", ks)] / n, ks); a <- setNames(s[paste0("away_", ks)] / n, ks)
    hc_components(h, a)
  }))
}

# Point estimate from the same totals.
hc_point <- function(G) {
  ks <- c("pts", "poss", HC_COUNTS)
  h <- setNames(colMeans(G[, paste0("home_", ks)]), ks)
  a <- setNames(colMeans(G[, paste0("away_", ks)]), ks)
  hc_components(h, a)
}

# Weighted least squares helpers (weights 1/se^2).
.wls <- function(X, y, w) {
  fit <- lm.wfit(X, y, w)
  list(coef = fit$coefficients, wss = sum(w * fit$residuals^2))
}
.step_fit <- function(x, y, w, min_side) {
  cuts <- sort(unique(x))
  cand <- cuts[vapply(cuts, function(c) sum(x < c) >= min_side && sum(x >= c) >= min_side, TRUE)]
  if (!length(cand)) return(NULL)
  fits <- lapply(cand, function(c) .wls(cbind(1, as.numeric(x >= c)), y, w))
  i <- which.min(vapply(fits, `[[`, 0, "wss"))
  list(cut = cand[i], coef = fits[[i]]$coef, wss = fits[[i]]$wss)
}

# Linear trend against one step (changepoint searched over seasons, at least
# `min_side` seasons on each side), plus a constant. Leave-one-season-out:
# each season is predicted from fits on the others, the step's cut searched
# again each time, so the search is paid for. Returns a list.
hc_trend_step <- function(x, y, se, min_side = 3L, loo = TRUE) {
  stopifnot(length(x) == length(y), length(y) == length(se), all(se > 0), !anyNA(y))
  w <- 1 / se^2
  xc <- x - mean(x)
  lin <- .wls(cbind(1, xc), y, w)
  con <- .wls(matrix(1, length(y)), y, w)
  st <- .step_fit(x, y, w, min_side)
  if (!loo) return(list(slope_per_season = lin$coef[[2]], step_cut = if (is.null(st)) NA else st$cut,
                        step_size = if (is.null(st)) NA else st$coef[[2]]))
  loo <- t(vapply(seq_along(y), function(i) {
    k <- -i
    l <- .wls(cbind(1, xc[k]), y[k], w[k])
    s <- .step_fit(x[k], y[k], w[k], min_side)
    cc <- .wls(matrix(1, length(y) - 1), y[k], w[k])
    c(constant = (y[i] - cc$coef[[1]]) / se[i],
      linear = (y[i] - (l$coef[[1]] + l$coef[[2]] * xc[i])) / se[i],
      step = if (is.null(s)) NA_real_ else (y[i] - (s$coef[[1]] + s$coef[[2]] * (x[i] >= s$cut))) / se[i])
  }, c(constant = 0, linear = 0, step = 0)))
  list(slope_per_season = lin$coef[[2]], linear_wss = lin$wss, constant_wss = con$wss,
       step_cut = if (is.null(st)) NA else st$cut, step_size = if (is.null(st)) NA else st$coef[[2]],
       step_wss = if (is.null(st)) NA else st$wss,
       loo_mean_sq = colMeans(loo^2, na.rm = TRUE), loo = loo)
}

# Exploratory verdict words for a difference from its 95% intervals under each
# block choice (named list of length-2 vectors). No comparison was named in
# advance, so the words never say "better" or "worse"; for a change over time
# they say "shrank" or "grew". `decreasing_word`/`increasing_word` name the side.
# Also returns the detectable size: the half-width of the widest interval.
hc_verdict <- function(cis, decreasing_word = "shrank", increasing_word = "grew", digits = 2) {
  lo <- vapply(cis, function(x) round(x[1], digits), 0); hi <- vapply(cis, function(x) round(x[2], digits), 0)
  below <- hi < 0; above <- lo > 0
  half <- max(vapply(cis, function(x) (x[2] - x[1]) / 2, 0))
  words <- if (all(below)) decreasing_word else if (all(above)) increasing_word else
    if (any(below | above)) "cannot be told apart (checks disagree)" else "cannot be told apart"
  list(words = words, detectable = half)
}
