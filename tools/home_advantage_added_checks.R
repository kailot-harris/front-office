# ==============================================================================
# tools/home_advantage_added_checks.R - checks added after review of PR 571
# (NBA_analytics#561). They decide nothing; the verdict rule stays the one in
# the rules file. Research only. Seed 561.
#
# 1. Coarser bootstrap blocks for the verdict pairs (regular season, Brier,
#    variant minus a and minus b): season-week and home team-season (fit and
#    holdout), and season (fit only). The date block never holds two games of
#    one team, so it cannot see a team's errors repeating; these can.
# 2. The verdict table rebuilt from the re-run fit phase (the holdout JSON's
#    table was made from the first fit run) and the holdout JSON, which is
#    NOT re-scored: holdout forecasts are read from the committed CSV.
# 3. Calibration by fifth on the holdout with a date-block interval for each
#    fifth's gap (mean forecast minus home win share).
# Usage: Rscript tools/home_advantage_added_checks.R   (after the fit phase)
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("R/q13_forecast.R")
source("R/home_advantage.R")
SEED <- 561L
N_BOOT <- as.integer(Sys.getenv("HA_N_BOOT", "2000"))
OUT <- file.path("docs", "research")
F <- fromJSON(file.path(OUT, "home_advantage_study_results.json"), simplifyVector = TRUE)
H <- fromJSON(file.path(OUT, "home_advantage_holdout_results.json"), simplifyVector = TRUE)
fo <- readRDS(file.path("cache", "ha", "fit_objects.rds"))
VAR <- names(F$settings$variants)
hold <- read.csv(file.path(OUT, "home_advantage_holdout_games.csv"), stringsAsFactors = FALSE)
if (!all(VAR %in% names(hold))) stop("holdout CSV lacks a variant column")

week_of <- function(season, date) paste(season, format(as.Date(date), "%G-%V"))
block_diffs <- function(P, y, blocks, label) {
  B <- sapply(colnames(P), function(m) (P[, m] - y)^2)
  do.call(rbind, lapply(names(blocks), function(bn) {
    set.seed(SEED)
    bs <- ha_boot_means(B, blocks[[bn]], N_BOOT)
    do.call(rbind, lapply(c("a", "b"), function(r) do.call(rbind, lapply(setdiff(colnames(P), r), function(m) {
      d <- bs[, m] - bs[, r]; ci <- ha_q95(d)
      data.frame(set = label, block = bn, blocks = length(unique(blocks[[bn]])), variant = m, against = r,
                 games = length(y), brier_diff = mean(B[, m]) - mean(B[, r]), lo = ci[1], hi = ci[2],
                 verdict_if_this_block_decided = ifelse(ci[2] < 0, "better", ifelse(ci[1] > 0, "worse", "no different")))
    }))))
  }))
}
fg <- fo$g; fr <- fg$season_type == 2L
fit_tab <- block_diffs(fo$P[fr, VAR], fg$home_win[fr],
                       list(date = paste(fg$season, fg$game_date)[fr], season_week = week_of(fg$season, fg$game_date)[fr],
                            home_team_season = paste(fg$season, fg$home)[fr], season = as.character(fg$season[fr])),
                       "fit_loso_regular_all")
hr <- hold$season_type == 2L
hold_tab <- block_diffs(as.matrix(hold[hr, VAR]), hold$home_win[hr],
                        list(date = paste(hold$season, hold$game_date)[hr], season_week = week_of(hold$season, hold$game_date)[hr],
                             home_team_season = paste(hold$season, hold$home)[hr]),
                        "holdout_regular_all")
# holdout CSV reproduces the holdout JSON's scores (rounded to 5 decimals in the CSV)
csv_brier <- colMeans((as.matrix(hold[hr, VAR]) - hold$home_win[hr])^2)
js <- H$pooled$scores; js <- js[js$set == "holdout_regular_all" & js$bootstrap == "game", ]
csv_vs_json <- data.frame(variant = VAR, csv = unname(csv_brier[VAR]), json = js$brier[match(VAR, js$model)])

# verdict table: fit side from the re-run fit phase's date-block resamples at full precision (this
# script draws the same resamples: same seed, same blocks); holdout side from the holdout JSON's own
# verdicts, made at full precision when it was scored once. The JSON intervals are rounded to 4
# decimals, so a bound printed as 0 is read from these, not from the rounded figure.
hv <- H$verdicts
vt <- do.call(rbind, lapply(c("a", "b"), function(r) do.call(rbind, lapply(setdiff(VAR, r), function(m) {
  f <- fit_tab[fit_tab$block == "date" & fit_tab$variant == m & fit_tab$against == r, ]
  h <- hv[hv$variant == m & hv$against == r, ]
  vf <- f$verdict_if_this_block_decided; vh <- h$holdout_verdict
  data.frame(variant = m, against = r, fit_brier_diff = f$brier_diff, fit_lo = f$lo, fit_hi = f$hi, fit_verdict = vf,
             fit_verdict_first_run = h$fit_verdict,
             holdout_brier_diff = h$holdout_brier_diff, holdout_lo = h$holdout_lo_date, holdout_hi = h$holdout_hi_date,
             holdout_verdict = vh, verdict = if (vf == vh) vf else "no different (checks disagree)")
}))))

# calibration gaps by fifth, holdout, date-block interval
cal <- do.call(rbind, lapply(c("a", "b", "c_win", "c_margin", "f"), function(m) {
  p <- hold[[m]][hr]; y <- hold$home_win[hr]; n <- length(p)
  grp <- ceiling(5 * rank(p, ties.method = "first") / n)
  S <- do.call(cbind, lapply(1:5, function(i) cbind(p * (grp == i), y * (grp == i), as.numeric(grp == i))))
  set.seed(SEED)
  bs <- ha_boot_means(S, paste(hold$season, hold$game_date)[hr], N_BOOT)
  do.call(rbind, lapply(1:5, function(i) {
    j <- (i - 1) * 3
    gap <- (bs[, j + 1] - bs[, j + 2]) / bs[, j + 3]
    data.frame(variant = m, fifth = i, games = sum(grp == i), mean_forecast = mean(p[grp == i]),
               home_win_share = mean(y[grp == i]), gap = mean(p[grp == i]) - mean(y[grp == i]),
               gap_lo_date = ha_q95(gap)[1], gap_hi_date = ha_q95(gap)[2])
  }))
}))
out <- list(issue = 561L, generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), seed = SEED, n_boot = N_BOOT,
            note = "added after review; decides nothing. Holdout forecasts read from the committed CSV, not re-scored.",
            coarser_blocks = rbind(fit_tab, hold_tab), holdout_csv_vs_json_brier = csv_vs_json,
            verdicts_after_fit_rerun = vt, holdout_calibration_gaps = cal)
write(toJSON(out, auto_unbox = TRUE, digits = 5, na = "null", pretty = TRUE), file.path(OUT, "home_advantage_added_checks.json"))
print(vt[, c("variant", "against", "fit_verdict", "fit_verdict_first_run", "holdout_verdict", "verdict")]); print(csv_vs_json)
print(fit_tab[fit_tab$against == "a" & fit_tab$variant %in% c("c_win", "c_margin", "d_margin", "e_season", "f"), c("block", "blocks", "variant", "lo", "hi")])
