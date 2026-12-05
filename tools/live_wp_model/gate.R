# ==============================================================================
# tools/live_wp_model/gate.R  (NFL_analytics#281)
#
# Today's score-and-clock model (an exact mirror of web/lib/live/liveWp.ts::liveHomeWp for an
# in-progress game), the scoring metrics and the ship gate.
#
#   old p = Phi((lead + m * f) / (sigma * sqrt(f))),  f = secondsRemaining / 3600
#   secondsRemaining: clock clamped at 0; period <= 0 -> full game; period 1-4 -> remaining
#   regulation with the clock capped at 900; overtime -> the OT clock capped at 600.
#   f <= 0 -> settled: 1 if lead > 0, 0 if lead < 0, 0.5 if tied.
#   Phi = the client's Abramowitz-Stegun 7.1.26 approximation, not pnorm().
#
# Metrics: per-play log loss (probabilities clipped to [LIVE_WP_PROB_CLIP, 1 - clip] for both
# models), Brier, and calibration error = ECE over LIVE_WP_ECE_BINS equal-count bins of the
# predicted probability: sum over bins of (bin share) * |mean predicted - mean observed|.
# ==============================================================================

lw_norm_cdf_as <- function(z) {
  x <- abs(z) / sqrt(2)
  t <- 1 / (1 + 0.3275911 * x)
  erf <- 1 - ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) *
    t * exp(-x * x)
  ifelse(z >= 0, (1 + erf) / 2, (1 - erf) / 2)
}

lw_old_seconds_remaining <- function(period, clock_sec) {
  clock <- pmax(0, clock_sec)
  ifelse(period <= 0, LIVE_WP_GAME_SEC,
         ifelse(period <= LIVE_WP_REG_PERIODS,
                (LIVE_WP_REG_PERIODS - period) * LIVE_WP_PERIOD_SEC + pmin(clock, LIVE_WP_PERIOD_SEC),
                pmin(clock, LIVE_WP_OT_PERIOD_SEC)))
}

lw_old_wp <- function(lead, period, clock_sec, margin, sigma = NFL_MARGIN_SIGMA) {
  n <- max(length(lead), length(period), length(clock_sec), length(margin))
  lead <- rep_len(lead, n); period <- rep_len(period, n); clock_sec <- rep_len(clock_sec, n); margin <- rep_len(margin, n)
  f <- lw_old_seconds_remaining(period, clock_sec) / LIVE_WP_GAME_SEC
  settled <- ifelse(lead > 0, 1, ifelse(lead < 0, 0, 0.5))
  live <- lw_norm_cdf_as((lead + margin * f) / (sigma * sqrt(pmax(f, 0))))
  ifelse(f <= 0, settled, live)
}

lw_brier <- function(p, y) mean((p - y)^2)

lw_ece <- function(p, y, bins = LIVE_WP_ECE_BINS) {
  n <- length(p)
  b <- ceiling(rank(p, ties.method = "first") * bins / n)
  sum(vapply(split(seq_len(n), b), function(i) length(i) / n * abs(mean(p[i]) - mean(y[i])), numeric(1)))
}

# Game-clustered bootstrap of mean per-play (new - old) log loss: resample games with
# replacement; each resample's statistic is (sum of play differences) / (number of plays).
lw_cluster_bootstrap <- function(diff, game_id, n = LIVE_WP_BOOTSTRAP_N, seed = LIVE_WP_SEED) {
  g <- factor(game_id)
  sums <- as.numeric(tapply(diff, g, sum)); cnt <- as.numeric(tapply(diff, g, length))
  set.seed(seed)
  stats <- vapply(seq_len(n), function(k) {
    i <- sample.int(length(sums), length(sums), replace = TRUE)
    sum(sums[i]) / sum(cnt[i])
  }, numeric(1))
  list(ci95 = unname(quantile(stats, c(0.025, 0.975))), point = sum(sums) / sum(cnt), n_games = length(sums))
}

lw_gate <- function(p_new, p_old, y, game_id) {
  ll_new <- lw_logloss_vec(p_new, y); ll_old <- lw_logloss_vec(p_old, y)
  bs <- lw_cluster_bootstrap(ll_new - ll_old, game_id)
  out <- list(
    n_games = bs$n_games, n_plays = length(y),
    new_log_loss = mean(ll_new), old_log_loss = mean(ll_old),
    diff = bs$point, diff_ci95 = bs$ci95,
    new_brier = lw_brier(p_new, y), old_brier = lw_brier(p_old, y),
    new_calibration_error = lw_ece(p_new, y), old_calibration_error = lw_ece(p_old, y)
  )
  out$check_log_loss <- out$new_log_loss <= out$old_log_loss
  out$check_ci <- out$diff_ci95[1] <= 0
  out$check_calibration <- out$new_calibration_error <= out$old_calibration_error
  out$passed <- out$check_log_loss && out$check_ci && out$check_calibration
  out
}
