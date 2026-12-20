# ==============================================================================
# tools/q13_forecast_added_checks.R - comparisons added AFTER the holdout was
# scored (NBA_analytics#559). Not in the rules commit, so they decide nothing;
# they are labelled as added wherever they are quoted.
#
#   1. Shrunk against shrunk: quarters 1-3 (b_shrunk) and garbage time dropped
#      (c_shrunk) against the full game (a_shrunk), paired Brier and log-loss.
#   2. Home win share by set, beside the mean forecast, to show how much of the
#      holdout calibration gap is the home advantage.
#   3. Clustered resampling (asked for in review of PR 560): the study's
#      bootstrap resamples single games, but a team's rating error repeats
#      across its games. The paired Brier differences for the verdict pairs are
#      resampled again in blocks: by date, by season-week (7-day blocks counted
#      from each season's first game), by home team-season, and by season (13
#      blocks on the fit seasons, which is coarse; not run on the 2 holdout
#      seasons). The statistic is the mean over the games in the drawn blocks.
#      The verdict rule still uses the game bootstrap; this changes no verdict.
#
# Reads the per-game forecasts the study saved in cache/q13/ (run the fit and
# holdout phases first). Same game bootstrap, 2,000 resamples, seed 559.
# Usage: Rscript tools/q13_forecast_added_checks.R
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("R/q13_forecast.R")
SEED <- 559L; N_BOOT <- as.integer(Sys.getenv("Q13_N_BOOT", "2000"))
fit <- readRDS(file.path("cache", "q13", "fit_objects.rds"))
hold <- readRDS(file.path("cache", "q13", "holdout_objects.rds"))
# The cached holdout object is not committed. Refuse to use one that is not the object the
# committed holdout results were scored from (a rehearsal once overwrote it with fit seasons).
HR <- fromJSON(file.path("docs", "research", "q13_forecast_holdout_results.json"), simplifyVector = TRUE)$pooled$scores
HR <- HR[HR$set == "holdout_regular_all" & HR$model == "a", ]
hreg <- hold$g$season_type == 2L
if (sum(hreg) != HR$games || sum(hold$g$home_win[hreg]) != HR$home_wins ||
    abs(mean((hold$P[hreg, "a"] - hold$g$home_win[hreg])^2) - HR$brier) > 5e-5)
  stop("cache/q13/holdout_objects.rds is not the object the committed holdout results came from (",
       sum(hreg), " regular-season games against ", HR$games, "); do not use it")
pair <- function(g, P, m, ref, set) {
  i <- g$season_type == 2L
  y <- g$home_win[i]
  S <- cbind(b = qf_brier(P[i, m], y) - qf_brier(P[i, ref], y), l = qf_logloss(P[i, m], y) - qf_logloss(P[i, ref], y))
  set.seed(SEED)
  bs <- qf_boot_means(S, N_BOOT)
  data.frame(set = set, model = m, against = ref, games = sum(i),
             brier_diff = mean(S[, "b"]), brier_diff_lo = qf_q95(bs[, "b"])[1], brier_diff_hi = qf_q95(bs[, "b"])[2],
             logloss_diff = mean(S[, "l"]), logloss_diff_lo = qf_q95(bs[, "l"])[1], logloss_diff_hi = qf_q95(bs[, "l"])[2])
}
d <- rbind(pair(fit$g, fit$P, "b_shrunk", "a_shrunk", "fit_loso_regular_all"),
           pair(fit$g, fit$P, "c_shrunk", "a_shrunk", "fit_loso_regular_all"),
           pair(hold$g, hold$P, "b_shrunk", "a_shrunk", "holdout_regular_all"),
           pair(hold$g, hold$P, "c_shrunk", "a_shrunk", "holdout_regular_all"))
home <- function(g, P, set) {
  i <- g$season_type == 2L
  data.frame(set = set, games = sum(i), home_wins = sum(g$home_win[i]), home_win_share = mean(g$home_win[i]),
             mean_forecast_home_record = mean(P[i, "home_record"]), mean_forecast_a_shrunk = mean(P[i, "a_shrunk"]),
             mean_forecast_b_shrunk = mean(P[i, "b_shrunk"]))
}
h <- rbind(home(fit$g, fit$P, "fit_loso_regular_all"), home(hold$g, hold$P, "holdout_regular_all"),
           home(hold$gc, hold$Pc, "in_progress_2026_27_regular_all"))
# ---- 3. clustered resampling of the verdict pairs -----------------------------
block_q95 <- function(x, block, n_boot) {
  sums <- tapply(x, block, sum); cnt <- tapply(x, block, length)
  k <- length(sums)
  W <- rmultinom(n_boot, k, rep(1 / k, k))
  qf_q95(as.vector(crossprod(W, as.vector(sums)) / crossprod(W, as.vector(cnt))))
}
CANDS <- c("a", "a_shrunk", "b", "b_shrunk", "c", "c_shrunk", "d", "d_shrunk")
PAIRS <- rbind(data.frame(model = CANDS, against = "home_record"),
               data.frame(model = setdiff(CANDS, "a"), against = "a"),
               data.frame(model = c("b_shrunk", "c_shrunk"), against = "a_shrunk"))
clustered <- function(g, P, set, with_season) {
  i <- g$season_type == 2L
  g <- g[i, ]; P <- P[i, , drop = FALSE]; y <- g$home_win
  dt <- as.Date(g$game_date)
  first <- as.Date(tapply(as.numeric(dt), g$season, min)[as.character(g$season)], origin = "1970-01-01")
  blocks <- list(game = seq_len(nrow(g)), date = as.character(dt),
                 season_week = paste(g$season, as.integer(dt - first) %/% 7L),
                 home_team_season = paste(g$season, g$home))
  if (with_season) blocks$season <- as.character(g$season)
  do.call(rbind, lapply(seq_len(nrow(PAIRS)), function(r) {
    x <- qf_brier(P[, PAIRS$model[r]], y) - qf_brier(P[, PAIRS$against[r]], y)
    do.call(rbind, lapply(names(blocks), function(b) {
      set.seed(SEED)
      q <- block_q95(x, blocks[[b]], N_BOOT)
      data.frame(set = set, model = PAIRS$model[r], against = PAIRS$against[r], games = length(x),
                 block = b, blocks = length(unique(blocks[[b]])), brier_diff = mean(x),
                 brier_diff_lo = q[1], brier_diff_hi = q[2], excludes_zero = q[1] > 0 || q[2] < 0)
    }))
  }))
}
cl <- rbind(clustered(fit$g, fit$P, "fit_loso_regular_all", TRUE),
            clustered(hold$g, hold$P, "holdout_regular_all", FALSE))
print(d, digits = 3); print(h, digits = 4)
options(width = 200); print(cl, digits = 3, row.names = FALSE)
write(toJSON(list(issue = 559L, note = "added after the holdout was scored; not in the rules; decides nothing",
                  generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), n_boot = N_BOOT,
                  shrunk_against_shrunk = d, home_win_share = h,
                  clustered_note = paste("paired Brier differences, regular season, resampled in blocks;",
                                         "block 'game' repeats the study's game bootstrap with a different draw;",
                                         "'season' has 13 blocks and is coarse; the verdict rule uses the game bootstrap"),
                  clustered_resampling = cl),
             auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE),
      file.path("docs", "research", "q13_forecast_added_checks.json"))
