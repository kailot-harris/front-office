# ==============================================================================
# tools/model_upgrade/sb8d_models.R -- SB-8d (MLB-Analytics#228). Research only.
#
# Helpers for the SB-8d calibration round, all pre-game only:
#
#   hfa_season_estimate()  a season's realised home edge (Elo points), from one
#                          engine run of that season
#   hfa_prior()            test 1b: the home advantage for season T from seasons
#                          before T only, shrunk toward their long-run mean
#   games_played_before()  each team's games already played before every game
#   seed_offset_prob()     test 2b: a seed offset that decays with games played
#   pcal_fit()/pcal_apply()/pcal_choose_lambda()
#                          test 3: penalised intercept/slope calibration, separate
#                          for March-May and June on, pulled toward no change
# ==============================================================================

SB8D_LN10_400 <- log(10) / 400

#' Realised home edge of one season, in the engine's home-advantage units:
#' the intercept (in Elo points) that best fits the results given every other
#' part of the engine's pre-game difference (ratings, rest, pitchers, travel).
hfa_season_estimate <- function(games, home_won, par) {
  travel <- par$travel * 500^(1 / 3)
  off <- (games$base_h + games$rest_h + games$padj_h) - (games$base_a + travel + games$rest_a + games$padj_a)
  f <- stats::glm(home_won ~ 1, family = stats::binomial, offset = SB8D_LN10_400 * off)
  unname(stats::coef(f)[1]) / SB8D_LN10_400
}

#' Home advantage for season T from seasons before T only.
#' `h` is a named vector of per-season estimates; seasons >= T and `skip` are ignored.
#' Returns m + lambda * (last - m): m = mean of the earlier seasons, last = the most
#' recent earlier season. lambda = 0 gives the long-run mean, 1 the last season.
hfa_prior <- function(h, T, lambda, skip = 2020L, default = 14.9) {
  s <- as.integer(names(h))
  keep <- s < T & !(s %in% skip) & !is.na(h)
  if (!any(keep)) return(default)
  hh <- h[keep]; ss <- s[keep]
  m <- mean(hh); last <- hh[which.max(ss)]
  unname(m + lambda * (last - m))
}

#' Games each team had already played before every game (same order as P).
games_played_before <- function(P) {
  cnt <- integer(length(P$teams)); nh <- na <- integer(P$n)
  for (i in seq_len(P$n)) { nh[i] <- cnt[P$h[i]]; na[i] <- cnt[P$a[i]]
    cnt[P$h[i]] <- cnt[P$h[i]] + 1L; cnt[P$a[i]] <- cnt[P$a[i]] + 1L }
  list(nh = nh, na = na, total = setNames(cnt, P$teams))
}

#' Test 2b: add w0 * exp(-n / tau) * d[team] (Elo points) for each side to the
#' base pre-game difference. `d` is the named seed-minus-base opening gap per team,
#' n the team's games already played. The engine's ratings are not changed.
seed_offset_prob <- function(p_base, home, away, nh, na, d, w0, tau) {
  if (w0 == 0) return(p_base)
  dh <- unname(d[as.character(home)]); da <- unname(d[as.character(away)])
  dh[is.na(dh)] <- 0; da[is.na(da)] <- 0
  off <- w0 * (exp(-nh / tau) * dh - exp(-na / tau) * da)
  x <- log10(p_base / (1 - p_base)) * 400 + off
  1 / (1 + 10^(-x / 400))
}

# ---- test 3: penalised calibration ----------------------------------------------------
.sb8d_lg <- function(p) qlogis(pmin(pmax(p, 1e-4), 1 - 1e-4))

#' Fit p' = plogis(a_k + b_k * logit p), k in {March-May, June on}, by maximum
#' likelihood with penalty lambda/2 * (a_k^2 + (b_k - 1)^2). lambda = Inf or no
#' data gives no change (a = 0, b = 1).
pcal_fit <- function(p, y, early, lambda) {
  none <- c(a_early = 0, b_early = 1, a_late = 0, b_late = 1)
  if (!length(y) || !is.finite(lambda)) return(none)
  x <- .sb8d_lg(p)
  nll <- function(th) {
    z <- ifelse(early, th[1] + th[2] * x, th[3] + th[4] * x)
    -sum(y * z - log1p(exp(z))) + lambda / 2 * (th[1]^2 + (th[2] - 1)^2 + th[3]^2 + (th[4] - 1)^2)
  }
  gr <- function(th) {
    z <- ifelse(early, th[1] + th[2] * x, th[3] + th[4] * x); r <- plogis(z) - y
    c(sum(r[early]), sum((r * x)[early]), sum(r[!early]), sum((r * x)[!early])) +
      lambda * c(th[1], th[2] - 1, th[3], th[4] - 1)
  }
  o <- stats::optim(unname(none), nll, gr, method = "BFGS", control = list(reltol = 1e-12, maxit = 500))
  setNames(o$par, names(none))
}

pcal_apply <- function(fit, p, early) {
  x <- .sb8d_lg(p)
  plogis(ifelse(early, fit[["a_early"]] + fit[["b_early"]] * x, fit[["a_late"]] + fit[["b_late"]] * x))
}

#' Choose lambda for test season T using only seasons before T: for each earlier
#' season v that itself has an earlier season, fit on seasons < v and score on v.
#' `d` has columns season, p, y, early (out-of-sample predictions). Ties go to the
#' larger lambda (less adjustment). No validation season -> Inf (no change).
pcal_choose_lambda <- function(d, T, grid) {
  prior <- sort(unique(d$season[d$season < T]))
  val <- prior[vapply(prior, function(v) any(prior < v), logical(1))]
  if (!length(val)) return(list(lambda = Inf, score = NULL))
  sse <- vapply(grid, function(l) sum(vapply(val, function(v) {
    tr <- d[d$season < v, ]; te <- d[d$season == v, ]
    sum((pcal_apply(pcal_fit(tr$p, tr$y, tr$early, l), te$p, te$early) - te$y)^2) }, numeric(1))), numeric(1))
  best <- max(grid[sse <= min(sse) + 1e-12])
  list(lambda = best, score = setNames(sse, as.character(grid)))
}
