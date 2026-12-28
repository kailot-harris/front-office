# ==============================================================================
# tests/test_momentum_measures_lookahead.R
# Recipe 2 look-ahead test on the study's actual run_fit() / run_holdout() path.
# Catches L1-L6 and verifies all 14 series vary and are non-NA.
# ==============================================================================

source("R/momentum_measures.R")

set.seed(MM_SEED)

make_synth_box <- function(seasons = c(2019L, 2021L, 2022L, 2023L), n_teams = 12L, games_per_team = 24L) {
  rows <- list()
  gid <- 1L
  for (s in seasons) {
    base_date <- as.Date(sprintf("%d-05-15", s))
    for (g in seq_len(games_per_team)) {
      perm <- sample(n_teams)
      for (p in seq(1L, n_teams, by = 2L)) {
        t1 <- perm[p]; t2 <- perm[p + 1L]
        d_str <- as.character(base_date + (g - 1L) * 3L)
        mk_stats <- function() {
          fga <- sample(55:75, 1)
          fgm <- sample(22:36, 1)
          tpm <- sample(4:12, 1)
          fta <- sample(10:24, 1)
          ftm <- sample(8:min(fta, 20), 1)
          orb <- sample(5:14, 1)
          drb <- sample(18:30, 1)
          tov <- sample(8:18, 1)
          sc <- 2L * (fgm - tpm) + 3L * tpm + ftm
          list(fga=fga, fgm=fgm, tpm=tpm, fta=fta, ftm=ftm, orb=orb, drb=drb, tov=tov, sc=sc)
        }
        s1 <- mk_stats(); s2 <- mk_stats()
        if (s1$sc == s2$sc) s1$sc <- s1$sc + 1L
        mk <- function(tm, opp, ha, st, ost) {
          data.frame(
            game_id = as.character(gid),
            season = s,
            season_type = 2L,
            game_date = d_str,
            team_id = as.character(tm),
            opponent_team_id = as.character(opp),
            team_home_away = ha,
            team_score = st$sc,
            opponent_team_score = ost$sc,
            field_goals_made = st$fgm,
            field_goals_attempted = st$fga,
            three_point_field_goals_made = st$tpm,
            free_throws_made = st$ftm,
            free_throws_attempted = st$fta,
            offensive_rebounds = st$orb,
            defensive_rebounds = st$drb,
            turnovers = st$tov,
            stringsAsFactors = FALSE
          )
        }
        rows[[length(rows) + 1L]] <- mk(t1, t2, "home", s1, s2)
        rows[[length(rows) + 1L]] <- mk(t2, t1, "away", s2, s1)
        gid <- gid + 1L
      }
    }
  }
  do.call(rbind, rows)
}

synth_a <- make_synth_box()
ds_a <- build_momentum_dataset(synth_a)

# Verify all 14 series vary and are non-NA
for (ser in MM_SERIES) {
  vals <- ds_a[[ser]]
  stopifnot(sum(!is.na(vals)) > 0L, stats::sd(vals, na.rm = TRUE) > 0)
}

# L2 & L6: tune_input() must refuse blocked_seasons (not a no-op)
refused <- tryCatch({
  tune_input(ds_a, blocked_seasons = 2023L)
  FALSE
}, error = function(e) TRUE)
stopifnot(refused)

# L4: compute_11_measures() must be strictly forward-only (changing future v[k+1..n] cannot change row k)
v_test <- stats::rnorm(24, mean = 80, sd = 10)
m_orig <- compute_11_measures(v_test)
v_flip <- v_test
v_flip[15:24] <- v_flip[15:24] + 50
m_flip <- compute_11_measures(v_flip)
stopifnot(all(abs(m_orig[10:14, ] - m_flip[10:14, ]) < 1e-12, na.rm = TRUE))

# L1: Loop over EVERY fold in fit_seasons; flipping fold s's outcomes must leave fold s's selected features and predictions unchanged
fit_seasons_test <- c(2019L, 2021L, 2022L)
fit_a <- run_fit(ds_a, fit_seasons = fit_seasons_test, n_boot = 20L, n_perm = 5L, seed = MM_SEED)
for (s_fold in fit_seasons_test) {
  ds_s <- ds_a
  idx_s <- ds_s$season == s_fold
  ds_s$net5_beyond_elo[idx_s] <- -ds_s$net5_beyond_elo[idx_s]
  fit_s <- run_fit(ds_s, fit_seasons = fit_seasons_test, n_boot = 20L, n_perm = 5L, seed = MM_SEED)
  stopifnot(identical(fit_a$selected_feats[[as.character(s_fold)]], fit_s$selected_feats[[as.character(s_fold)]]))
  te_a <- fit_a$df_fit$season == s_fold
  te_s <- fit_s$df_fit$season == s_fold
  stopifnot(sum(!is.na(fit_a$pred_ridge[te_a])) > 0L)
  stopifnot(identical(is.na(fit_a$pred_ridge[te_a]), is.na(fit_s$pred_ridge[te_s])))
  ok_m <- !is.na(fit_a$pred_ridge[te_a])
  stopifnot(all(abs(fit_a$pred_ridge[te_a][ok_m] - fit_s$pred_ridge[te_s][ok_m]) < 1e-12))
}

# M8, M10, M12: no silent NA fallback, rmse_diff sign, block bootstrap > 1.5x row CI on correlated data
stopifnot(fit_a$n_eval + fit_a$n_dropped_na == fit_a$n_total)
stopifnot(abs(fit_a$rmse_diff - (fit_a$rmse_base - fit_a$rmse_ridge)) < 1e-12)
stopifnot(fit_a$ci_team_season$n_blocks < fit_a$n_eval)

set.seed(MM_SEED)
blk_ids <- rep(paste0("b", 1:20), each = 25L)
blk_eff <- rep(stats::rnorm(20, 0, 2.0), each = 25L)
eb_corr <- blk_eff + stats::rnorm(500, 0, 0.2)
em_corr <- blk_eff * 0.5 + stats::rnorm(500, 0, 0.2)
ci_blk <- block_boot_ci(eb_corr, em_corr, blk_ids, n_boot = 200L)
ci_row <- block_boot_ci(eb_corr, em_corr, as.character(seq_len(500)), n_boot = 200L)
stopifnot(ci_blk$half_width > 1.5 * ci_row$half_width)

# Negative control: flipping 2022 outcomes MUST change run_fit()
synth_c <- synth_a
idx_2022 <- synth_c$season == 2022L
tmp2 <- synth_c$team_score[idx_2022]
synth_c$team_score[idx_2022] <- synth_c$opponent_team_score[idx_2022] + 15L
synth_c$opponent_team_score[idx_2022] <- tmp2
ds_c <- build_momentum_dataset(synth_c)
fit_c <- run_fit(ds_c, fit_seasons = fit_seasons_test, n_boot = 20L, n_perm = 5L, seed = MM_SEED)
stopifnot(abs(fit_a$rmse_ridge - fit_c$rmse_ridge) > 1e-6)

# L5: run_fit() on 2019, 2021, 2022 must be invariant to flipping 2023 outcomes
synth_b <- synth_a
idx_2023 <- synth_b$season == 2023L
tmp <- synth_b$team_score[idx_2023]
synth_b$team_score[idx_2023] <- synth_b$opponent_team_score[idx_2023] + 15L
synth_b$opponent_team_score[idx_2023] <- tmp
ds_b <- build_momentum_dataset(synth_b)
fit_b <- run_fit(ds_b, fit_seasons = fit_seasons_test, n_boot = 20L, n_perm = 5L, seed = MM_SEED)

stopifnot(abs(fit_a$rmse_base - fit_b$rmse_base) < 1e-12)
stopifnot(abs(fit_a$rmse_ridge - fit_b$rmse_ridge) < 1e-12)

# L3: Within-season date-split on run_holdout() (flipping outcomes after date D leaves predictions before D unchanged)
ho_a <- run_holdout(ds_a, fit_seasons = fit_seasons_test, holdout_season = 2023L, n_boot = 20L, seed = MM_SEED)
ho_b <- run_holdout(ds_b, fit_seasons = fit_seasons_test, holdout_season = 2023L, n_boot = 20L, seed = MM_SEED)
stopifnot(is.finite(ho_a$rmse_ridge))
stopifnot(identical(ho_a$top_feats, ho_b$top_feats))

d_split <- as.Date("2023-07-01")
synth_d <- synth_a
idx_after <- synth_d$season == 2023L & as.Date(synth_d$game_date) > d_split
tmp_d <- synth_d$team_score[idx_after]
synth_d$team_score[idx_after] <- synth_d$opponent_team_score[idx_after] + 20L
synth_d$opponent_team_score[idx_after] <- tmp_d
ds_d <- build_momentum_dataset(synth_d)
ho_d <- run_holdout(ds_d, fit_seasons = fit_seasons_test, holdout_season = 2023L, n_boot = 20L, seed = MM_SEED)
# M8 & M10_ho: holdout no silent NA fallback, rmse_diff sign, and after_idx moved in L3
stopifnot(ho_a$n_eval + ho_a$n_dropped_na == ho_a$n_total)
stopifnot(abs(ho_a$rmse_diff - (ho_a$rmse_base - ho_a$rmse_ridge)) < 1e-12)
stopifnot(sum(abs(ho_a$pred_ridge - ho_a$pred_base) > 1e-12, na.rm = TRUE) > 0L)
early_idx <- ho_a$df_ho$game_date <= d_split
after_idx <- ho_a$df_ho$game_date > d_split & !is.na(ho_a$pred_ridge)
stopifnot(sum(early_idx & !is.na(ho_a$pred_ridge)) > 0L)
stopifnot(identical(is.na(ho_a$pred_ridge[early_idx]), is.na(ho_d$pred_ridge[early_idx])))
ok_e <- early_idx & !is.na(ho_a$pred_ridge)
stopifnot(all(abs(ho_a$pred_ridge[ok_e] - ho_d$pred_ridge[ok_e]) < 1e-12))
stopifnot(any(abs(ho_a$pred_ridge[after_idx] - ho_d$pred_ridge[after_idx]) > 1e-6))

cat("PASS: lookahead test passed (all 14 series non-NA/varying, L1-L6 guards, negative control, holdout path).\n")
