# ==============================================================================
# tools/prior_season_team_block.R - team-season block intervals for the paired score
# differences of NBA_analytics#563, as defined in
# docs/research/prior_season_rules_amendment_2026-12-19.md (written before this ran).
# Uses the saved per-game forecasts of the fit and holdout phases; refits and re-scores
# nothing. Seed 563, 2000 resamples. Usage: Rscript tools/prior_season_team_block.R
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("R/q13_forecast.R")
source("R/prior_season.R")
SEED <- 563L
OWN <- file.path("cache", "ps563"); OUT <- file.path("docs", "research")
F <- readRDS(file.path(OWN, "fit_objects.rds")); H <- readRDS(file.path(OWN, "holdout_objects.rds"))
RES <- fromJSON(file.path(OUT, "prior_season_study_results.json"), simplifyVector = TRUE)
RULES <- fromJSON(file.path("docs", "research", "prior_season_rules.json"), simplifyVector = TRUE)
EARLY <- as.integer(RULES$settings$early_games)      # 20, from the rules
N_BOOT <- as.integer(Sys.getenv("PS_N_BOOT", as.character(RULES$settings$n_boot)))
HOLD <- fromJSON(file.path(OUT, "prior_season_holdout_results.json"), simplifyVector = TRUE)

pairs <- rbind(data.frame(model = c("b_prior", "c_fade", "d_elo"), against = "a_shrunk"),
               data.frame(model = c("a_shrunk", "b_prior", "c_fade", "d_elo"), against = "home_record"))
one_phase <- function(g, P, phase) {
  sets <- list(regular_all = g$season_type == 2L,
               regular_early = g$season_type == 2L & pmin(g$n_home, g$n_away) < EARLY,
               regular_later = g$season_type == 2L & pmin(g$n_home, g$n_away) >= EARLY)
  do.call(rbind, lapply(names(sets), function(nm) {
    i <- sets[[nm]]; y <- g$home_win[i]
    D <- do.call(cbind, lapply(seq_len(nrow(pairs)), function(k) {
      m <- pairs$model[k]; r <- pairs$against[k]
      cbind(qf_brier(P[i, m], y) - qf_brier(P[i, r], y), qf_logloss(P[i, m], y) - qf_logloss(P[i, r], y))
    }))
    set.seed(SEED)
    bt <- ps_twoway_block_means(D, paste(g$season[i], g$home_fr[i]), paste(g$season[i], g$away_fr[i]), N_BOOT)
    do.call(rbind, lapply(seq_len(nrow(pairs)), function(k) {
      cb <- 2 * k - 1; cl <- 2 * k
      data.frame(phase = phase, set = nm, model = pairs$model[k], against = pairs$against[k], games = sum(i),
                 team_seasons = length(unique(c(paste(g$season[i], g$home_fr[i]), paste(g$season[i], g$away_fr[i])))),
                 brier_diff = mean(D[, cb]), team_lo = qf_q95(bt[, cb])[1], team_hi = qf_q95(bt[, cb])[2],
                 logloss_diff = mean(D[, cl]), team_logloss_lo = qf_q95(bt[, cl])[1], team_logloss_hi = qf_q95(bt[, cl])[2])
    }))
  }))
}
tb <- rbind(one_phase(F$g, F$P, "fit"), one_phase(H$g, H$P, "holdout"))

# verdicts: published checks, then with the team-season block added ("every check must agree")
v3 <- function(lo, hi) ifelse(hi < 0, "better", ifelse(lo > 0, "worse", "no different"))
vd <- HOLD$verdicts
vd$team_fit_lo <- vd$team_fit_hi <- vd$team_holdout_lo <- vd$team_holdout_hi <- NA_real_
for (j in seq_len(nrow(vd))) {
  f <- tb[tb$phase == "fit" & tb$set == vd$set[j] & tb$model == vd$candidate[j] & tb$against == vd$against[j], ]
  h <- tb[tb$phase == "holdout" & tb$set == vd$set[j] & tb$model == vd$candidate[j] & tb$against == vd$against[j], ]
  vd$team_fit_lo[j] <- f$team_lo; vd$team_fit_hi[j] <- f$team_hi
  vd$team_holdout_lo[j] <- h$team_lo; vd$team_holdout_hi[j] <- h$team_hi
}
words <- cbind(v3(vd$fit_lo, vd$fit_hi), v3(vd$holdout_lo, vd$holdout_hi), v3(vd$holdout_date_lo, vd$holdout_date_hi),
               v3(vd$team_fit_lo, vd$team_fit_hi), v3(vd$team_holdout_lo, vd$team_holdout_hi))
vd$verdict_with_team_block <- apply(words, 1, function(w) if (length(unique(w)) == 1) w[1] else
  if (all(w %in% c("better", "no different")) || all(w %in% c("worse", "no different"))) "no different (checks disagree)" else "no different (checks point opposite ways)")
vd$word_changed <- vd$verdict_with_team_block != vd$verdict
out <- list(issue = 563L, note = "team-season block intervals, defined in prior_season_rules_amendment_2026-12-19.md before this run; nothing refitted or re-scored",
            n_boot = N_BOOT, seed = SEED, intervals = tb,
            verdicts = vd[, c("candidate", "against", "set", "verdict", "verdict_with_team_block", "word_changed",
                              "fit_lo", "fit_hi", "team_fit_lo", "team_fit_hi", "holdout_lo", "holdout_hi",
                              "holdout_date_lo", "holdout_date_hi", "team_holdout_lo", "team_holdout_hi")])
write(toJSON(out, auto_unbox = TRUE, digits = 5, na = "null", pretty = TRUE), file.path(OUT, "prior_season_team_block.json"))
print(out$verdicts[, 1:6]); print(tb[, c(1:5, 7:9)])
