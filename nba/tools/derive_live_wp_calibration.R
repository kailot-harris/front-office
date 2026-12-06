# ==============================================================================
# tools/derive_live_wp_calibration.R - NBA live WP calibration & injury gate (#352)
#
# Evaluates the live win-probability model on:
#   1. Full held-out 2025-26 season (cache/nba_pbp_2026.rds, 1,325 games)
#   2. 2026-27 logged games (cache/nba_pbp_2027.rds + prediction_accuracy_log.rds)
#   3. 2026-27 scratch / key-player-out subset (games with >= 1.5 pt/game player DNP)
#
# Writes docs/live_wp_calibration.md with empirical decile calibration tables.
# Usage: Rscript tools/derive_live_wp_calibration.R
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

source("config.R")
source("R/live_wp.R")

pbp26_path <- file.path("cache", "nba_pbp_2026.rds")
pbp27_path <- file.path("cache", "nba_pbp_2027.rds")
pb27_path  <- file.path("cache", "nba_player_box_2027.rds")
rapm_path  <- file.path("cache", "rapm_ratings.rds")
log_path   <- file.path("cache", "prediction_accuracy_log.rds")

for (p in c(pbp26_path, pbp27_path, pb27_path, rapm_path, log_path)) {
  if (!file.exists(p)) stop(sprintf("Missing required cache: %s", p), call. = FALSE)
}

decile_table <- function(wp, y) {
  breaks <- seq(0, 1, by = 0.1)
  bin <- cut(wp, breaks = breaks, include.lowest = TRUE, right = TRUE)
  lvls <- levels(bin)
  out <- data.frame(
    decile = lvls,
    n_plays = integer(length(lvls)),
    mean_pred = numeric(length(lvls)),
    obs_rate = numeric(length(lvls)),
    diff_pp = numeric(length(lvls)),
    stringsAsFactors = FALSE
  )
  for (i in seq_along(lvls)) {
    idx <- which(bin == lvls[i])
    out$n_plays[i] <- length(idx)
    if (length(idx) > 0L) {
      out$mean_pred[i] <- mean(wp[idx])
      out$obs_rate[i]  <- mean(y[idx])
      out$diff_pp[i]   <- 100 * (out$obs_rate[i] - out$mean_pred[i])
    }
  }
  out
}

eval_pbp <- function(pbp_df, margin_map, home_win_map, sigma, default_margin = HCA_POINTS) {
  pbp_df$game_id <- as.character(pbp_df$game_id)
  if (!is.null(home_win_map)) {
    pbp_df <- pbp_df[pbp_df$game_id %in% names(home_win_map), , drop = FALSE]
  } else {
    fin <- stats::aggregate(cbind(home_score, away_score) ~ game_id, data = pbp_df,
                            FUN = function(x) max(as.numeric(x), na.rm = TRUE))
    home_win_map <- stats::setNames(as.integer(fin$home_score > fin$away_score), fin$game_id)
  }

  period_col <- if ("period_number" %in% names(pbp_df)) "period_number" else "qtr"
  clock_col  <- if ("start_quarter_seconds_remaining" %in% names(pbp_df)) "start_quarter_seconds_remaining" else "clock_value"

  p_vec <- as.integer(pbp_df[[period_col]])
  c_vec <- as.numeric(pbp_df[[clock_col]])
  hs    <- as.numeric(pbp_df$home_score)
  as_   <- as.numeric(pbp_df$away_score)
  gids  <- pbp_df$game_id

  valid <- !is.na(p_vec) & !is.na(c_vec) & !is.na(hs) & !is.na(as_) & p_vec >= 1L
  p_vec <- p_vec[valid]; c_vec <- c_vec[valid]
  lead  <- hs[valid] - as_[valid]
  gids  <- gids[valid]
  y_vec <- unname(home_win_map[gids])
  m_vec <- if (!is.null(margin_map)) unname(margin_map[gids]) else rep(default_margin, length(gids))

  sec_rem <- ifelse(p_vec <= LIVE_REGULATION_PERIODS,
                    (LIVE_REGULATION_PERIODS - p_vec) * LIVE_REGULATION_PERIOD_SEC +
                      pmin(pmax(c_vec, 0), LIVE_REGULATION_PERIOD_SEC),
                    pmin(pmax(c_vec, 0), LIVE_OT_PERIOD_SEC))
  f_vec <- sec_rem / LIVE_REGULATION_SEC
  wp_vec <- ifelse(f_vec <= 0,
                   ifelse(lead > 0, 1, ifelse(lead < 0, 0, 0.5)),
                   stats::pnorm((lead + m_vec * f_vec) / (sigma * sqrt(f_vec))))

  list(gids = gids, wp = wp_vec, y = y_vec, n_games = length(unique(gids)))
}

# 1. Held-out 2025-26 full season (1,325 games)
pbp26 <- as.data.frame(readRDS(pbp26_path))
res26 <- eval_pbp(pbp26, margin_map = NULL, home_win_map = NULL, sigma = MARGIN_SIGMA)
cal26 <- decile_table(res26$wp, res26$y)

# 2. 2026-27 logged games + player value model + scratch subset
pbp27 <- as.data.frame(readRDS(pbp27_path))
pb27  <- as.data.frame(readRDS(pb27_path))
rapm  <- as.data.frame(readRDS(rapm_path))
plog  <- as.data.frame(readRDS(log_path))

plog$game_id <- as.character(plog$game_id)
if ("is_synthetic" %in% names(plog)) plog <- plog[!(plog$is_synthetic %in% TRUE), , drop = FALSE]
plog <- plog[!is.na(plog$predicted_margin) & !is.na(plog$target_home_win), , drop = FALSE]
plog <- plog[!duplicated(plog$game_id), , drop = FALSE]

home_win_27 <- stats::setNames(as.integer(as.character(plog$target_home_win) == "Win"), plog$game_id)
margin_27   <- stats::setNames(as.numeric(plog$predicted_margin), plog$game_id)
res27 <- eval_pbp(pbp27, margin_map = margin_27, home_win_map = home_win_27, sigma = MARGIN_SIGMA)
cal27 <- decile_table(res27$wp, res27$y)

pv <- build_live_player_values(rapm, pb27, attenuation = LIVE_INJURY_ATTENUATION)
pb27$game_id <- as.character(pb27$game_id)
pb27$aid <- as.character(pb27$athlete_id)
dnp_rows <- pb27[!is.na(pb27$did_not_play) & as.logical(pb27$did_not_play) &
                   pb27$aid %in% names(pv$by_athlete_id), , drop = FALSE]
dnp_impact <- vapply(dnp_rows$aid, function(id) pv$by_athlete_id[[id]]$impact_pts, numeric(1))
star_dnp_games <- unique(dnp_rows$game_id[dnp_impact >= 1.5])
inj_idx <- res27$gids %in% star_dnp_games
cal_inj <- decile_table(res27$wp[inj_idx], res27$y[inj_idx])

cat(sprintf("2025-26 full season (%d games, %d plays): Brier=%.5f, mean|err|=%.2f pp, max|err|=%.2f pp\n",
            res26$n_games, length(res26$wp), mean((res26$wp - res26$y)^2),
            mean(abs(cal26$diff_pp)), max(abs(cal26$diff_pp))))
print(cal26)
cat(sprintf("\n2026-27 logged (%d games, %d plays): Brier=%.5f, mean|err|=%.2f pp\n",
            res27$n_games, length(res27$wp), mean((res27$wp - res27$y)^2),
            mean(abs(cal27$diff_pp))))
cat(sprintf("Player value model: %d players above replacement RAPM %.3f (attenuation %.2f)\n",
            pv$n_players, pv$replacement_rapm, pv$attenuation))

fmt_rows <- function(df) {
  vapply(seq_len(nrow(df)), function(i) {
    sprintf("| %s | %s | %.1f%% | %.1f%% | %+.2f |",
            df$decile[i],
            format(df$n_plays[i], big.mark = ","),
            100 * df$mean_pred[i],
            100 * df$obs_rate[i],
            df$diff_pp[i])
  }, character(1))
}

md <- c(
  "# Live win probability: calibration & injury model report",
  "",
  sprintf("Generated by `tools/derive_live_wp_calibration.R` on %s.", format(Sys.Date(), "%Y-%m-%d")),
  "",
  "## Formula",
  "",
  "`P(home win) = Phi((lead + a + (m + injury_adj) * f) / (sigma * sqrt(f)))`",
  "",
  sprintf("- `sigma = %.1f` (`config.R MARGIN_SIGMA`)", MARGIN_SIGMA),
  sprintf("- Player-value model: %d NBA players above empirical replacement RAPM (`%.3f`, 25th percentile of qualifying pool) scaled by `(mpg / 48) * %.2f` (`config.R LIVE_INJURY_ATTENUATION`).",
          pv$n_players, pv$replacement_rapm, pv$attenuation),
  "",
  sprintf("## Held-out full season calibration (2025-26, %d games, %s plays)",
          res26$n_games, format(length(res26$wp), big.mark = ",")),
  "",
  sprintf("- Brier score: `%.5f`", mean((res26$wp - res26$y)^2)),
  sprintf("- Mean absolute decile error: `%.2f` percentage points (max `%.2f` pp)",
          mean(abs(cal26$diff_pp)), max(abs(cal26$diff_pp))),
  "",
  "| Decile | Plays | Mean Predicted | Observed Win Rate | Diff (pp) |",
  "|---|---:|---:|---:|---:|",
  fmt_rows(cal26),
  "",
  sprintf("## Current season logged games (2026-27 to date, %d games, %s plays)",
          res27$n_games, format(length(res27$wp), big.mark = ",")),
  "",
  sprintf("- Brier score: `%.5f`", mean((res27$wp - res27$y)^2)),
  sprintf("- Mean absolute decile error: `%.2f` percentage points", mean(abs(cal27$diff_pp))),
  "",
  "| Decile | Plays | Mean Predicted | Observed Win Rate | Diff (pp) |",
  "|---|---:|---:|---:|---:|",
  fmt_rows(cal27),
  "",
  sprintf("## Scratch / key-player-out subset (2026-27, %d games with >= 1.5 pt/game player DNP, %s plays)",
          length(unique(res27$gids[inj_idx])), format(sum(inj_idx), big.mark = ",")),
  "",
  "| Decile | Plays | Mean Predicted | Observed Win Rate | Diff (pp) |",
  "|---|---:|---:|---:|---:|",
  fmt_rows(cal_inj)
)

dir.create("docs", showWarnings = FALSE, recursive = TRUE)
writeLines(md, file.path("docs", "live_wp_calibration.md"), useBytes = TRUE)
cat("\nWrote docs/live_wp_calibration.md\n")
