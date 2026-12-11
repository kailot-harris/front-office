# ==============================================================================
# R/live_wp.R - WNBA in-game win probability (front-office#401, epic #333)
#
# The shared live formula from front-office#352 (front-office shared-ui/live/wp/,
# landed in front-office#394), with WNBA settings. Not a separate WNBA model: the
# arithmetic is the shared module's, line for line, and only the clock differs.
#
#   P(home win) = pnorm((lead + a + m * f) / (sigma * sqrt(f)))
#
#   lead  = home score - away score after the play
#   a     = possession term in home points (R/live_possession.R); 0 where plays
#           are not read (scoreboard cards)
#   m     = pre-game expected home margin from the site's WNBA ratings, home
#           court already in it (matchups_slates.json projected_margin)
#   f     = share of the 40-minute regulation still to play: four 10-minute
#           quarters; in overtime, the 5-minute OT period's clock over 2400 s
#   sigma = WNBA_MARGIN_SIGMA (config.R, exported in live_params.json as
#           win_probability.margin_sigma), the same sigma the pre-game
#           probability uses, so at tip-off the curve equals the published
#           pre-game probability
#
# No-made-up-numbers rule (as in #352): a missing or invalid input the formula
# needs gives NA, never a figure. Leaving `possession_points` at its default
# means "not used" (score only), as in the shared module; passing NA means the
# term is missing, so no figure.
#
# tests/test_live_wp.R checks this file against tests/fixtures/live/
# wp_parity_cases.json, a copy of the WNBA cases of front-office shared-ui/live/
# wp/_fixtures/parity.json, so the R curves and the browser agree to 1e-12.
# ==============================================================================

LIVE_REGULATION_PERIODS <- 4L
LIVE_REGULATION_PERIOD_SEC <- 600   # WNBA quarter: 10 minutes
LIVE_OT_PERIOD_SEC <- 300           # WNBA overtime: 5 minutes
LIVE_REGULATION_SEC <- LIVE_REGULATION_PERIODS * LIVE_REGULATION_PERIOD_SEC
LIVE_TIPOFF_GATE <- 0.01

# The shared module's normal CDF and its inverse, operation for operation, so the
# curves written here equal what the browser computes (not stats::pnorm/qnorm,
# which differ in the 7th decimal).
#' Standard normal CDF (Abramowitz-Stegun 7.1.26 via erf; abs error < 1.5e-7). Vectorised.
live_norm_cdf <- function(z) {
  x <- abs(z) / sqrt(2)
  t <- 1 / (1 + 0.3275911 * x)
  erf <- 1 - ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) *
    t * exp(-x * x)
  ifelse(z >= 0, (1 + erf) / 2, (1 - erf) / 2)
}

#' Inverse standard normal CDF (Acklam; relative error < 1.2e-9). Scalar, p in (0, 1).
live_norm_inv <- function(p) {
  stopifnot(length(p) == 1L, is.finite(p), p > 0, p < 1)
  a <- c(-39.69683028665376, 220.9460984245205, -275.9285104469687, 138.357751867269, -30.66479806614716, 2.506628277459239)
  b <- c(-54.47609879822406, 161.5858368580409, -155.6989798598866, 66.80131188771972, -13.28068155288572)
  cc <- c(-0.007784894002430293, -0.3223964580411365, -2.400758277161838, -2.549732539343734, 4.374664141464968, 2.938163982698783)
  dd <- c(0.007784695709041462, 0.3224671290700398, 2.445134137142996, 3.754408661907416)
  lo <- 0.02425
  if (p < lo) {
    q <- sqrt(-2 * log(p))
    return((((((cc[1] * q + cc[2]) * q + cc[3]) * q + cc[4]) * q + cc[5]) * q + cc[6]) / ((((dd[1] * q + dd[2]) * q + dd[3]) * q + dd[4]) * q + 1))
  }
  if (p > 1 - lo) return(-live_norm_inv(1 - p))
  q <- p - 0.5
  r <- q * q
  ((((((a[1] * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * r + a[6]) * q) / (((((b[1] * r + b[2]) * r + b[3]) * r + b[4]) * r + b[5]) * r + 1)
}

.live_num <- function(x) {
  if (is.null(x) || length(x) != 1L || !is.numeric(x) || !is.finite(x)) return(NA_real_)
  as.numeric(x)
}

#' Seconds left in the game as scheduled now: regulation left, or the current
#' OT period's clock. Period 0 or below (not started) is the whole regulation.
live_seconds_remaining <- function(period, clock_sec) {
  c_sec <- pmax(0, as.numeric(clock_sec))
  p <- as.numeric(period)
  ifelse(p <= 0, LIVE_REGULATION_SEC,
         ifelse(p <= LIVE_REGULATION_PERIODS,
                (LIVE_REGULATION_PERIODS - p) * LIVE_REGULATION_PERIOD_SEC + pmin(c_sec, LIVE_REGULATION_PERIOD_SEC),
                pmin(c_sec, LIVE_OT_PERIOD_SEC)))
}

#' f in the formula: time left over regulation length.
live_remaining_fraction <- function(period, clock_sec) {
  live_seconds_remaining(period, clock_sec) / LIVE_REGULATION_SEC
}

#' A settled result: home won 1, away won 0, tied 0.5.
live_settled <- function(lead) ifelse(lead > 0, 1, ifelse(lead < 0, 0, 0.5))

#' Pre-game margin the live model starts from (shared pregameMargin), or NULL.
#' Keeps the logged margin when pnorm(margin / sigma) is within the 1-point
#' tip-off gate of the logged probability; otherwise backs the margin out of the
#' probability. No probability: the margin as is. Neither: NULL.
live_pregame_margin <- function(predicted_margin, predicted_home_win_prob, sigma) {
  p <- .live_num(predicted_home_win_prob)
  m <- .live_num(predicted_margin)
  s <- .live_num(sigma)
  if (is.na(p) || p <= 0 || p >= 1) {
    return(if (!is.na(m)) list(margin = m, source = "logged_margin") else NULL)
  }
  if (is.na(s) || s <= 0) return(NULL)
  if (!is.na(m) && abs(live_norm_cdf(m / s) - p) <= LIVE_TIPOFF_GATE) {
    return(list(margin = m, source = "logged_margin"))
  }
  list(margin = s * live_norm_inv(p), source = "implied_by_logged_prob")
}

#' Live home win probability (shared liveHomeWp with the WNBA clock). Scalar.
#' Returns NA when an input it needs is missing.
live_home_wp <- function(state, lead, period, clock_sec, margin, sigma, possession_points = 0) {
  if (!(identical(state, "pre") || identical(state, "in") || identical(state, "post"))) return(NA_real_)
  ld <- .live_num(lead)
  if (identical(state, "post")) return(if (is.na(ld)) NA_real_ else live_settled(ld))
  m <- .live_num(margin)
  s <- .live_num(sigma)
  if (is.na(m) || is.na(s) || s <= 0) return(NA_real_)
  if (identical(state, "pre")) return(live_norm_cdf(m / s))
  per <- .live_num(period)
  clk <- .live_num(clock_sec)
  a <- .live_num(possession_points)
  if (is.na(ld) || is.na(per) || is.na(clk) || is.na(a)) return(NA_real_)
  f <- live_remaining_fraction(per, clk)
  if (f <= 0) return(live_settled(ld))
  live_norm_cdf((ld + a + m * f) / (s * sqrt(f)))
}

#' Vectorised in-game probability for the curve builder and the back-test: one
#' value per play, all plays of state "in". NA where any input is NA.
live_home_wp_in <- function(lead, period, clock_sec, margin, sigma, possession_points = 0) {
  f <- live_remaining_fraction(period, clock_sec)
  z <- (lead + possession_points + margin * f) / (sigma * sqrt(f))
  out <- ifelse(f <= 0, live_settled(lead), live_norm_cdf(z))
  out[is.na(lead) | is.na(period) | is.na(clock_sec) | is.na(margin) | is.na(possession_points)] <- NA_real_
  if (is.na(sigma) || sigma <= 0) out[] <- NA_real_
  out
}
