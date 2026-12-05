# Live win-probability model: bake-off and ship gate (#281)

_Written by `tools/live_wp_model/run_bakeoff.R` at 2026-12-04T22:41:29Z (code commit `de46c5ba2970b386dcc294a8cb36fe9cef8fd112`). Every number below comes from that run; do not edit by hand._

## Verdict

- Selected family: **logistic** (lowest mean `full`-variant log loss over the 8 rolling-origin folds).
- Final test (2026 regular season, 179 games, 26169 plays): new log loss **0.47616**, score-and-clock log loss **0.52593**.
- Per-play log-loss difference (new - old): -0.04977, game-clustered bootstrap 95% interval [-0.07749, -0.02643] (2000 resamples, seed 281).
- Calibration error (ECE, 10 equal-count bins): new 0.04680, score-and-clock 0.06965.
- Brier: new 0.15889, score-and-clock 0.16984.
- Gate checks: log loss new <= old: TRUE; CI lower bound <= 0: TRUE; calibration new <= old: TRUE.
- **Gate PASSED.** `status` in the export: `shipped`.

## Rolling-origin cross-validation

Fold s trains on 2002..s-1 and scores the regular season of s, s = 2018..2025. 2026 is never in any fold (asserted in code; audit table in `cache/live_wp/fold_audit.rds`, checked by `tests/test_live_wp_model.R`). Each fold refits the EP table from its training seasons only. Log loss is per play, probabilities clipped to [1e-06, 1 - 1e-06].

### `full` variant (with timeouts) - used for selection

| season | logistic log loss | logistic Brier | gam log loss | gam Brier | xgboost log loss | xgboost Brier | nnet log loss | nnet Brier |
|---|---|---|---|---|---|---|---|---|
| 2018 | 0.4389 | 0.1453 | 0.4395 | 0.1455 | 0.4412 | 0.1461 | 0.4387 | 0.1452 |
| 2019 | 0.4244 | 0.1412 | 0.4305 | 0.1435 | 0.4306 | 0.1435 | 0.4267 | 0.1426 |
| 2020 | 0.4519 | 0.1497 | 0.4551 | 0.1508 | 0.4602 | 0.1524 | 0.4550 | 0.1508 |
| 2021 | 0.4424 | 0.1480 | 0.4436 | 0.1485 | 0.4409 | 0.1470 | 0.4428 | 0.1484 |
| 2022 | 0.5407 | 0.1824 | 0.5406 | 0.1824 | 0.5405 | 0.1824 | 0.5425 | 0.1823 |
| 2023 | 0.4720 | 0.1578 | 0.4736 | 0.1583 | 0.4848 | 0.1615 | 0.4729 | 0.1578 |
| 2024 | 0.4366 | 0.1457 | 0.4395 | 0.1470 | 0.4409 | 0.1470 | 0.4362 | 0.1458 |
| 2025 | 0.4747 | 0.1584 | 0.4787 | 0.1597 | 0.4790 | 0.1601 | 0.4766 | 0.1586 |
| **mean** | 0.4602 | 0.1535 | 0.4626 | 0.1545 | 0.4648 | 0.1550 | 0.4614 | 0.1539 |

### `no_timeouts` variant

| season | logistic log loss | logistic Brier | gam log loss | gam Brier | xgboost log loss | xgboost Brier | nnet log loss | nnet Brier |
|---|---|---|---|---|---|---|---|---|
| 2018 | 0.4388 | 0.1452 | 0.4378 | 0.1448 | 0.4420 | 0.1464 | 0.4386 | 0.1451 |
| 2019 | 0.4244 | 0.1411 | 0.4239 | 0.1411 | 0.4323 | 0.1444 | 0.4248 | 0.1420 |
| 2020 | 0.4520 | 0.1497 | 0.4521 | 0.1499 | 0.4598 | 0.1524 | 0.4544 | 0.1504 |
| 2021 | 0.4424 | 0.1479 | 0.4424 | 0.1481 | 0.4402 | 0.1467 | 0.4413 | 0.1478 |
| 2022 | 0.5406 | 0.1824 | 0.5437 | 0.1822 | 0.5422 | 0.1827 | 0.5442 | 0.1824 |
| 2023 | 0.4721 | 0.1578 | 0.4715 | 0.1575 | 0.4870 | 0.1619 | 0.4735 | 0.1581 |
| 2024 | 0.4368 | 0.1457 | 0.4367 | 0.1458 | 0.4404 | 0.1470 | 0.4338 | 0.1447 |
| 2025 | 0.4745 | 0.1583 | 0.4734 | 0.1579 | 0.4797 | 0.1604 | 0.4750 | 0.1586 |
| **mean** | 0.4602 | 0.1535 | 0.4602 | 0.1534 | 0.4655 | 0.1552 | 0.4607 | 0.1536 |

### Fold audit

| score_season | train_first | train_last | n_train | n_score | test_season_rows |
|---|---|---|---|---|---|
| 2018 | 2002 | 2017 | 610031 | 37471 | 0 |
| 2019 | 2002 | 2018 | 647502 | 38033 | 0 |
| 2020 | 2002 | 2019 | 685535 | 37790 | 0 |
| 2021 | 2002 | 2020 | 723325 | 39823 | 0 |
| 2022 | 2002 | 2021 | 763148 | 39347 | 0 |
| 2023 | 2002 | 2022 | 802495 | 40031 | 0 |
| 2024 | 2002 | 2023 | 842526 | 39651 | 0 |
| 2025 | 2002 | 2024 | 882177 | 38673 | 0 |

## Families, features and grids

All features are contract canonical features or their products.

- **logistic** (`glm.fit`, binomial): `lead_scaled`, `lead`, `lead_scaled*frac_left`, `pregame_margin`, `pregame_x_frac`, `ep_home`, `ep_home*frac_left`, `poss_home`, `is_ot`, `lead*is_ot`, `ep_home*is_ot`; `full` adds `timeouts_diff`, `timeouts_diff*frac_left`, `timeouts_diff*lead_scaled`.
- **gam** (`mgcv::bam`, binomial, discrete): `y ~ s(lead_scaled, k = 20) + te(frac_left, lead, k = c(8, 8)) + te(frac_left, ep_home, k = c(8, 6)) + pregame_margin + pregame_x_frac + poss_home + is_ot + te(frac_left, timeouts_diff, k = c(8, 4))`. Exported as a smooth1d grid of 201 quantile points for `lead_scaled` and smooth2d grids on frac_left (97 points) x lead (71) / ep_home (29) / timeouts_diff (7).
- **xgboost** (hist, logloss, eta 0.1, subsample 0.8, up to 250 rounds, early stop 20): features `lead`, `lead_scaled`, `frac_left`, `pregame_margin`, `pregame_x_frac`, `poss_home`, `down`, `ydstogo`, `yardline_100`, `ep_home`, `is_ot`; `full` adds `home_timeouts`, `away_timeouts`, `timeouts_diff`. Grid: max_depth 4 / min_child_weight 50; max_depth 6 / min_child_weight 50; max_depth 4 / min_child_weight 200; max_depth 6 / min_child_weight 200.
- **nnet** (one hidden layer, entropy fit, inputs standardised; tuning fits: 40000 sampled plays, up to 150 iterations; final refit: 100000 sampled plays, up to 250 iterations): same features as xgboost. Grid: size 6 / decay 0.001; size 12 / decay 0.001; size 6 / decay 0.01; size 12 / decay 0.01.

Tuning (xgboost, nnet) uses only the fold's training seasons: fit on all but the last training season, validate on the last, pick the grid point with the lowest validation log loss (xgboost: also the early-stopped round count), refit on all training seasons. The EP table used during tuning is the fold's (fitted on all of its training seasons, never the scored season).

### Tuning picks per fold

| fold | family | variant | pick |
|---|---|---|---|
| 2018 | logistic | full | - |
| 2018 | logistic | no_timeouts | - |
| 2018 | gam | full | - |
| 2018 | gam | no_timeouts | - |
| 2018 | xgboost | full | depth 6, mcw 50, 45 rounds |
| 2018 | xgboost | no_timeouts | depth 4, mcw 50, 64 rounds |
| 2018 | nnet | full | size 6, decay 0.01 |
| 2018 | nnet | no_timeouts | size 6, decay 0.01 |
| 2019 | logistic | full | - |
| 2019 | logistic | no_timeouts | - |
| 2019 | gam | full | - |
| 2019 | gam | no_timeouts | - |
| 2019 | xgboost | full | depth 4, mcw 200, 76 rounds |
| 2019 | xgboost | no_timeouts | depth 6, mcw 200, 70 rounds |
| 2019 | nnet | full | size 6, decay 0.01 |
| 2019 | nnet | no_timeouts | size 6, decay 0.001 |
| 2020 | logistic | full | - |
| 2020 | logistic | no_timeouts | - |
| 2020 | gam | full | - |
| 2020 | gam | no_timeouts | - |
| 2020 | xgboost | full | depth 4, mcw 200, 66 rounds |
| 2020 | xgboost | no_timeouts | depth 4, mcw 50, 100 rounds |
| 2020 | nnet | full | size 6, decay 0.001 |
| 2020 | nnet | no_timeouts | size 6, decay 0.01 |
| 2021 | logistic | full | - |
| 2021 | logistic | no_timeouts | - |
| 2021 | gam | full | - |
| 2021 | gam | no_timeouts | - |
| 2021 | xgboost | full | depth 6, mcw 50, 56 rounds |
| 2021 | xgboost | no_timeouts | depth 6, mcw 50, 62 rounds |
| 2021 | nnet | full | size 6, decay 0.001 |
| 2021 | nnet | no_timeouts | size 6, decay 0.01 |
| 2022 | logistic | full | - |
| 2022 | logistic | no_timeouts | - |
| 2022 | gam | full | - |
| 2022 | gam | no_timeouts | - |
| 2022 | xgboost | full | depth 4, mcw 200, 81 rounds |
| 2022 | xgboost | no_timeouts | depth 4, mcw 50, 95 rounds |
| 2022 | nnet | full | size 12, decay 0.001 |
| 2022 | nnet | no_timeouts | size 12, decay 0.001 |
| 2023 | logistic | full | - |
| 2023 | logistic | no_timeouts | - |
| 2023 | gam | full | - |
| 2023 | gam | no_timeouts | - |
| 2023 | xgboost | full | depth 6, mcw 200, 26 rounds |
| 2023 | xgboost | no_timeouts | depth 6, mcw 200, 23 rounds |
| 2023 | nnet | full | size 6, decay 0.01 |
| 2023 | nnet | no_timeouts | size 6, decay 0.001 |
| 2024 | logistic | full | - |
| 2024 | logistic | no_timeouts | - |
| 2024 | gam | full | - |
| 2024 | gam | no_timeouts | - |
| 2024 | xgboost | full | depth 4, mcw 200, 52 rounds |
| 2024 | xgboost | no_timeouts | depth 4, mcw 50, 57 rounds |
| 2024 | nnet | full | size 6, decay 0.001 |
| 2024 | nnet | no_timeouts | size 6, decay 0.001 |
| 2025 | logistic | full | - |
| 2025 | logistic | no_timeouts | - |
| 2025 | gam | full | - |
| 2025 | gam | no_timeouts | - |
| 2025 | xgboost | full | depth 6, mcw 50, 67 rounds |
| 2025 | xgboost | no_timeouts | depth 4, mcw 50, 88 rounds |
| 2025 | nnet | full | size 6, decay 0.001 |
| 2025 | nnet | no_timeouts | size 6, decay 0.01 |
| final | logistic | full | - |
| final | logistic | no_timeouts | - |

### Export fidelity

| scope | family | variant | gam_grid_err_mean | gam_grid_err_p99 | native_err_max |
|---|---|---|---|---|---|
| fold 2018 | logistic | full | - | - | - |
| fold 2018 | logistic | no_timeouts | - | - | - |
| fold 2018 | gam | full | 3.52e-02 | 4.00e-02 | - |
| fold 2018 | gam | no_timeouts | 3.54e-02 | 4.01e-02 | - |
| fold 2018 | xgboost | full | - | - | 1.50e-06 |
| fold 2018 | xgboost | no_timeouts | - | - | 2.06e-06 |
| fold 2018 | nnet | full | - | - | 4.62e-08 |
| fold 2018 | nnet | no_timeouts | - | - | 2.98e-07 |
| fold 2019 | logistic | full | - | - | - |
| fold 2019 | logistic | no_timeouts | - | - | - |
| fold 2019 | gam | full | 1.37e-02 | 2.11e-02 | - |
| fold 2019 | gam | no_timeouts | 3.90e-02 | 3.90e-02 | - |
| fold 2019 | xgboost | full | - | - | 2.46e-06 |
| fold 2019 | xgboost | no_timeouts | - | - | 2.83e-06 |
| fold 2019 | nnet | full | - | - | 3.02e-07 |
| fold 2019 | nnet | no_timeouts | - | - | 1.78e-07 |
| fold 2020 | logistic | full | - | - | - |
| fold 2020 | logistic | no_timeouts | - | - | - |
| fold 2020 | gam | full | 9.82e-03 | 1.81e-02 | - |
| fold 2020 | gam | no_timeouts | 4.09e-02 | 3.50e-02 | - |
| fold 2020 | xgboost | full | - | - | 2.73e-06 |
| fold 2020 | xgboost | no_timeouts | - | - | 3.98e-06 |
| fold 2020 | nnet | full | - | - | 3.04e-07 |
| fold 2020 | nnet | no_timeouts | - | - | 3.03e-07 |
| fold 2021 | logistic | full | - | - | - |
| fold 2021 | logistic | no_timeouts | - | - | - |
| fold 2021 | gam | full | 3.86e-02 | 2.37e-02 | - |
| fold 2021 | gam | no_timeouts | 4.97e-02 | 3.91e-02 | - |
| fold 2021 | xgboost | full | - | - | 2.19e-06 |
| fold 2021 | xgboost | no_timeouts | - | - | 2.42e-06 |
| fold 2021 | nnet | full | - | - | 3.06e-07 |
| fold 2021 | nnet | no_timeouts | - | - | 2.91e-07 |
| fold 2022 | logistic | full | - | - | - |
| fold 2022 | logistic | no_timeouts | - | - | - |
| fold 2022 | gam | full | 9.84e-03 | 1.63e-02 | - |
| fold 2022 | gam | no_timeouts | 4.63e-02 | 4.07e-02 | - |
| fold 2022 | xgboost | full | - | - | 3.71e-06 |
| fold 2022 | xgboost | no_timeouts | - | - | 2.96e-06 |
| fold 2022 | nnet | full | - | - | 1.67e-07 |
| fold 2022 | nnet | no_timeouts | - | - | 4.07e-07 |
| fold 2023 | logistic | full | - | - | - |
| fold 2023 | logistic | no_timeouts | - | - | - |
| fold 2023 | gam | full | 1.44e-02 | 2.29e-02 | - |
| fold 2023 | gam | no_timeouts | 3.63e-02 | 4.90e-02 | - |
| fold 2023 | xgboost | full | - | - | 7.86e-07 |
| fold 2023 | xgboost | no_timeouts | - | - | 6.03e-07 |
| fold 2023 | nnet | full | - | - | 1.20e-07 |
| fold 2023 | nnet | no_timeouts | - | - | 2.91e-07 |
| fold 2024 | logistic | full | - | - | - |
| fold 2024 | logistic | no_timeouts | - | - | - |
| fold 2024 | gam | full | 1.44e-02 | 2.87e-02 | - |
| fold 2024 | gam | no_timeouts | 3.39e-02 | 4.41e-02 | - |
| fold 2024 | xgboost | full | - | - | 1.65e-06 |
| fold 2024 | xgboost | no_timeouts | - | - | 1.64e-06 |
| fold 2024 | nnet | full | - | - | 1.16e-07 |
| fold 2024 | nnet | no_timeouts | - | - | 1.24e-06 |
| fold 2025 | logistic | full | - | - | - |
| fold 2025 | logistic | no_timeouts | - | - | - |
| fold 2025 | gam | full | 4.13e-03 | 9.21e-03 | - |
| fold 2025 | gam | no_timeouts | 3.43e-02 | 4.57e-02 | - |
| fold 2025 | xgboost | full | - | - | 2.53e-06 |
| fold 2025 | xgboost | no_timeouts | - | - | 2.68e-06 |
| fold 2025 | nnet | full | - | - | 3.04e-07 |
| fold 2025 | nnet | no_timeouts | - | - | 8.20e-07 |
| final | logistic | full | - | - | - |
| final | logistic | no_timeouts | - | - | - |

GAM: mean / 99th-percentile absolute logit difference between the exported grids and mgcv's own prediction on sampled training plays. xgboost / nnet: maximum absolute difference between the exported spec and the native model (xgboost on the logit, nnet on the probability).

## Final test

The selected family is refit on 2002-2025 (tuned the same way, validating on 2025; EP table from 2002-2025) and scored once on every 2026 regular-season play with a situation. `pregameMargin` = the published 2026 `projected_margin` in `cache/prediction_accuracy_log.rds` (272 games with a published margin; 0 plays of 0 games without one were not scored).

Score-and-clock model: p = Phi((lead + m f) / (sigma sqrt(f))) with sigma = `NFL_MARGIN_SIGMA` = 12.6, mirroring `web/lib/live/liveWp.ts::liveHomeWp` (Abramowitz-Stegun Phi, clock clamped at 0 and capped at the period length, overtime f = OT clock / 3600, f <= 0 settles at 1 / 0.5 / 0 by lead). The client additionally replaces m by sigma * Phi^-1(logged probability) when the logged margin misses its kickoff check (`pregameMargin()`); the brief fixes m = published margin, so that substitution is not applied here.

| metric | new (logistic) | score-and-clock |
|---|---|---|
| log loss | 0.47616 | 0.52593 |
| Brier | 0.15889 | 0.16984 |
| calibration error (ECE) | 0.04680 | 0.06965 |

### Final-test log loss by quarter

| period | plays | new_log_loss | old_log_loss |
|---|---|---|---|
| Q1 | 5880 | 0.60211 | 0.61708 |
| Q2 | 7206 | 0.54716 | 0.56530 |
| Q3 | 5850 | 0.47290 | 0.51863 |
| Q4 | 7045 | 0.30448 | 0.41554 |
| OT |  188 | 0.35048 | 0.52974 |

## Historical pre-game margins (leak-free rebuild)

Each game's projected home margin is rebuilt by replaying the production pre-game model walk-forward: ratings snapshots from `tools/backtest_common.R::build_walkforward_games()` (EPA rows strictly before each week), a Ridge-Massey refit per target season s on seasons < s only (`fit_ridge_massey()`), Elo from `run_elo_walkforward()` (pre-update ratings), the 50/50 combination of `tools/forecast_engine.R::compute_game_forecast()`, and the backup-QB shift (`QB_INJURY_RATING_PENALTY_PTS`; a team's starter = its first passer in the game, compared with its usual starter in earlier weeks by `compute_qb_backup_flags()`). Relocated franchises are mapped to their current codes (`LIVE_WP_FRANCHISE_MAP`) so the ratings lookup finds them.

- First season (2002): fewer than 100 earlier games, so the ridge part uses `fallback_margin()` (the production K-blend), and its week 1 (no earlier ratings rows, 16 games) uses the Elo margin alone.

| target_season | method | n_train | min_train_season | max_train_season |
|---|---|---|---|---|
| 2002 | fallback_k_blend |    0 | NA | NA |
| 2003 | ridge |  251 | 2002 | 2002 |
| 2004 | ridge |  518 | 2002 | 2003 |
| 2005 | ridge |  785 | 2002 | 2004 |
| 2006 | ridge | 1052 | 2002 | 2005 |
| 2007 | ridge | 1319 | 2002 | 2006 |
| 2008 | ridge | 1586 | 2002 | 2007 |
| 2009 | ridge | 1853 | 2002 | 2008 |
| 2010 | ridge | 2120 | 2002 | 2009 |
| 2011 | ridge | 2387 | 2002 | 2010 |
| 2012 | ridge | 2654 | 2002 | 2011 |
| 2013 | ridge | 2921 | 2002 | 2012 |
| 2014 | ridge | 3188 | 2002 | 2013 |
| 2015 | ridge | 3455 | 2002 | 2014 |
| 2016 | ridge | 3722 | 2002 | 2015 |
| 2017 | ridge | 3989 | 2002 | 2016 |
| 2018 | ridge | 4256 | 2002 | 2017 |
| 2019 | ridge | 4523 | 2002 | 2018 |
| 2020 | ridge | 4790 | 2002 | 2019 |
| 2021 | ridge | 5059 | 2002 | 2020 |
| 2022 | ridge | 5344 | 2002 | 2021 |
| 2023 | ridge | 5628 | 2002 | 2022 |
| 2024 | ridge | 5913 | 2002 | 2023 |
| 2025 | ridge | 6198 | 2002 | 2024 |
| 2026 | ridge | 6483 | 2002 | 2025 |

**Sanity check, 2026:** rebuilt vs published `projected_margin` on 180 games: correlation **0.9899**, mean absolute difference **0.454** points.

## Data and labelling choices

- Plays: regular season only, one row per pbp play with posteam, down, ydstogo >= 1 and yardline_100 (kneels, spikes and penalty plays kept: each is a live state a viewer sees). Score at the snap = `score_differential` (pre-play) in home perspective; clock = `quarter_seconds_remaining`; timeouts clamped to 0-3.
- Label = home team won. Tied games are excluded from training and scoring (a tie settles at 0.5 in the client, outside the model).
- Play counts by season: 2002: 38162, 2003: 38060, 2004: 37966, 2005: 38207, 2006: 37556, 2007: 37538, 2008: 36859, 2009: 37768, 2010: 38012, 2011: 38462, 2012: 38570, 2013: 38840, 2014: 38482, 2015: 39004, 2016: 38232, 2017: 38313, 2018: 37471, 2019: 38033, 2020: 37790, 2021: 39823, 2022: 39347, 2023: 40031, 2024: 39651, 2025: 38673, 2026: 26169.
- Data: `pbp_<season>.rds` from `NFL_LIVE_WP_DATA_DIR` (read only); no market-derived fields are read.

## Runtime and cuts

- Runtime of this run: 69.0 minutes.
- Grids kept small for the deadline: xgboost 4 points, nnet 4 points, one inner validation season (the last training season) instead of several.
- nnet: grid points tuned on 40000 sampled inner-training plays for at most 150 iterations; the picked point refitted on 100000 sampled training plays for at most 250 iterations; one random start (seed 281).
- xgboost capped at 250 rounds (eta 0.1) to keep the exported tree dump small.
- EP table fitted on at most 150000 sampled plays per down.

