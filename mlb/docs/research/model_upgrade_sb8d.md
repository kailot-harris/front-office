# SB-8d: home advantage, seed rework and a calibration step (MLB-Analytics#228)

> **Data credit.** The information used here was obtained free of charge from
> and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at
> "www.retrosheet.org".
>
> Player identifiers and birth dates come from the Chadwick Bureau register
> (https://github.com/chadwickbureau/register), published under the Open Data
> Commons Attribution License.

Research only. Nothing here changes the production model, its defaults, the
matchup files or the forecast ledger, and nothing adds a data source or a
daily feed. Code:

- `tools/model_upgrade/sb8d_models.R`: home-edge estimate, shrunk prior,
  decaying seed offset, penalised calibration step.
- `tools/model_upgrade/fast_engine.R`: optional in-season home-advantage
  update (`hfa_n0`; the default `Inf` is production behaviour).
- `tools/model_upgrade/evaluate_sb8d.R`: the evaluation, writing
  `docs/research/model_upgrade_sb8d_results.json` (every figure below) and
  `cache/model_upgrade/sb8d_games.rds` (per-game predictions, git-ignored).
- `tools/model_upgrade/tables_sb8d.R`: renders the tables in this file from
  the JSON.
- `tests/testthat/test-model-upgrade-sb8d.R`: look-ahead tests.

## Answer in brief

| Candidate | Pooled regular vs Test A (x1e-4 Brier) | Seasons worse than Test A by > 1e-4 | Revised rule | Verdict |
|---|---|---|---|---|
| 1a home advantage 20 | -0.4 [-1.3, +0.6] | none (worst 2023 +1.0) | fail (interval crosses 0) | Do not ship alone; already inside step 2 |
| 1b home advantage from earlier seasons | -0.3 [-1.5, +1.2] | 2023, 2024 | fail | Do not ship |
| 1b + in-season update | identical to 1b (the update was never chosen) | 2023, 2024 | fail | Do not ship |
| 2a shrunk seed | -2.7 [-5.7, +0.2] | 2023, 2026 | fail | Do not ship |
| 2b decaying seed | **-3.6 [-6.1, -0.9]** | 2023 (+1.0), 2026 (+5.4) | fail | Do not ship yet; best new idea |
| 2a + 2b | -2.8 [-5.9, +0.3] | 2023, 2026 | fail | Do not ship |
| 3 calibration on 2b | -3.5 [-6.1, -0.9] | 2023, 2026 | fail | Do not ship |
| 3 calibration on SB-8c step 2 | -4.1 [-6.8, -1.3] | none | pass | Do not ship: adds nothing to step 2 (+0.2 [-0.1, +0.4]) |
| 3 calibration on SB-8c stack | -5.5 [-9.2, -1.7] | 2023, 2026 | fail | Do not ship |
| **SB-8c step 2 (re-scored)** | **-4.2 [-6.9, -1.4]** | none (worst 2018 +0.8) | **pass** | **Ship, on top of Test A** |
| SB-8c stack (re-scored) | -5.6 [-9.3, -1.9] | 2023 (+1.3), 2026 (+2.2) | fail | Do not ship yet |

(The SB-8c rows use this run's bootstrap; the SB-8c JSON gives -4.2 [-7.1, -1.3]
for step 2 and -5.6 [-9.6, -1.8] for the stack, the same verdicts.)

- **Home advantage:** production and Test A under-predict home teams
  (intercept +0.029). Home advantage 20 removes that bias (intercept +0.000)
  without changing resolution, but the Brier gain is too small to clear noise.
  The realised home edge moves a lot from season to season (13 to 28 Elo
  points) and does not carry over: the best prior for every test season is
  the long-run mean (shrinkage lambda = 0 in every fold), and the in-season
  update made the training Brier worse at every strength tried.
- **Seed:** the decaying seed (2b) is the best new idea, mostly in March-May
  (-9.0 [-15.9, -2.6]). Walk-forward fitting wanted almost no shrinkage
  (2a lambda 0.9-1.0) and a slow decay (tau 80 games, full weight at the start,
  in every fold). Both seed versions lose in 2026 (+5.4 to +6.6) and so fail
  the rule. Neither brings the slope back to 1: the seed raises resolution but
  makes the forecasts a little too confident (slope 0.89-0.91).
- **Calibration step:** inner walk-forward validation picked strong penalties
  (300-10,000), so the fitted corrections are tiny (intercepts within 0.03,
  slopes 0.93-1.02). It never improves the regular-season Brier and makes the
  postseason worse by about 2-3 x1e-4 (significant). Do not ship.
- **Re-scored SB-8c:** under the revised rule step 2 now passes; the stack,
  steps 1, 4 and 5 still fail.

**Recommendation:** ship Test A plus the SB-8c step 2 walk-forward settings
(home advantage 20, team rGS weight 0.025, pitcher blend 3.5, kept 0.5,
pitcher prior strength R = 10, using the latest fold's values). Ship nothing
new from SB-8d. Re-score the decaying seed (2b) and the stack after the 2027
season, and test 2b on top of step 2, which this round did not do.

## Setup

- **Baseline:** Test A (carry-over 0.5, production otherwise). Every
  candidate is also compared with production.
- **Test seasons:** 2018, 2019, 2021-2026. 2020 never trains or tests.
  Everything is walk-forward: a value used in season T is fitted on seasons
  before T only (2015 to T-1, without 2020, unless stated).
- **Reuse:** the saved SB-8c predictions (`sb8c_games.rds`) and the fast
  engine. Test A rebuilt here reproduces the saved predictions exactly (max
  difference 0); the fast engine still matches production to 5e-5 with the
  new argument at its default.
- **Scores:** Brier and log loss for the regular season, March-May, June on
  and the postseason (reported separately). 95% paired game-level bootstrap
  intervals (2,000 draws), pooled and per season. Calibration intercept and
  slope (logit(y) on logit(p), as in `calibration_sb8c.R`) with bootstrap
  intervals (500 draws, pooled scopes), Murphy reliability (REL) and
  resolution (RES) on 10 probability bins, and ECE.
- **Revised ship rule (owner's decision):** the pooled regular-season 95%
  interval vs the baseline lies entirely below zero, and no test season is
  worse than the baseline by more than 1 x1e-4 Brier.

## Methods and fitted values

### Test 1: home advantage

- **1a:** Test A with home advantage 20 (production 14.9); nothing else
  changes.
- **1b:** for each season s (2012-2026) the realised home edge h_s is
  estimated on the Test A chain: a logistic fit of home wins with every other
  part of the pre-game Elo difference as an offset, giving the home-advantage
  value (Elo points) that fits that season best. The value for test season T
  is m + lambda (last - m), where m is the mean of h for seasons before T
  (2012 onward, without 2020) and "last" is the most recent such season.
  lambda in {0, 0.25, 0.5, 0.75, 1} is chosen by training Brier on earlier
  seasons, each training season using its own walk-forward prior.
- **1b + in-season update:** during the season, home advantage moves from the
  prior by (400 / ln 10) x sum(y - p) / (sum p(1-p) + 0.25 n0), summed over
  games on **earlier dates only** (games on the same date never inform each
  other). n0 in {off, 8000, 4000, 2000, 1000}; a value other than "off" had to
  beat "off" by 2e-5 training Brier. The postseason uses the season-end value.
- **Results:** lambda = 0 in every fold, so the prior is just the long-run
  mean (20.8-23.2). The in-season update was off in every fold: each step
  toward a stronger update raised training Brier (by 0.4 to 0.6 x1e-4 at
  n0 = 1000). A season's home edge is noise around a stable mean, in this
  history. The 1b chain is slightly worse than a fixed 20 because the mean
  (about 22) is a little high for 2023-2024 (13.5 and 13.1).
- **Base for test 2:** 1a, chosen by pooled test-season Brier (a mild use of
  test data). Training Brier agrees: 1a beats Test A in every fold by 0.6 to
  1.4 x1e-4 (see `fitted.base_train_brier` in the JSON).

### Test 2: seed rework

The seed is the SB-8c pre-season projection: for each season s, a regression
of the opening rating deviation on the carry-over deviation (from the base
chain), projected offence runs and projected pitching runs, fitted on seasons
before s. Two changes on top of the 1a chain:

- **2a, shrunk seed:** opening rating = 1500 + lambda x projected deviation,
  lambda in 0.3-1.0, chosen by training Brier. The ratings chain is re-run.
- **2b, decaying seed:** the base chain is kept; before each game the
  pre-game Elo difference gets w0 exp(-n / tau) x (seed deviation - base
  opening deviation) for each team, n = that team's games already played.
  w0 in {0, 0.25, ..., 1}, tau in {10, 20, 40, 80, 160} games. Ratings are
  not changed, so this is a pre-game adjustment, not a rating change.
- **2a + 2b:** the 2a opening, plus a decaying offset of the remaining
  (1 - lambda) of the seed, w0 and tau refitted.
- **Results:** shrinkage was hardly wanted (lambda 0.9-1.0); the decay was the
  same in every fold (w0 1, tau 80 games, so the seed is at 37% weight after
  80 games and about 13% by season end). In 2a + 2b, four folds turned the
  decaying part off. Neither version gets the slope to 1 (0.88-0.91): the
  shrinkage that Brier picks is too weak to remove the over-confidence, and
  stronger shrinkage costs more resolution than it saves.

### Test 3: calibration step

- logit p' = a + b logit p, with separate (a, b) for March-May and June on,
  fitted by penalised maximum likelihood with penalty lambda x
  (a^2 + (b - 1)^2) per period, so lambda = Inf means no change.
- **Fitted on earlier test seasons' out-of-sample predictions only.** 2018
  and 2019 therefore get no change (no earlier out-of-sample season).
- lambda in {0, 100, 300, 1000, 3000, 10000, Inf} is chosen by inner
  walk-forward validation on the earlier test seasons; ties go to the larger
  lambda.
- Applied to the best of tests 1-2 (2b, by pooled regular Brier), to the
  SB-8c stack and to SB-8c step 2.

## Results

<!-- tables generated by tools/model_upgrade/tables_sb8d.R -->

### Brier and log loss

**Pooled regular** (n = 19435 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs Test A | vs production |
| --- | --- | --- | --- | --- |
| Production | 0.24324 | 0.67939 | +16.2 [+12.0, +20.7] | - |
| Test A (baseline) | 0.24161 | 0.67607 | - | -16.2 [-20.7, -12.0] |
| 1a home adv. 20 | 0.24157 | 0.67598 | -0.4 [-1.3, +0.6] | -16.7 [-21.2, -12.3] |
| 1b home adv. from earlier seasons | 0.24159 | 0.67602 | -0.3 [-1.5, +1.2] | -16.5 [-21.1, -12.1] |
| 1b + in-season update | 0.24159 | 0.67602 | -0.3 [-1.5, +1.2] | -16.5 [-21.1, -12.1] |
| 2a shrunk seed | 0.24134 | 0.67554 | -2.7 [-5.7, +0.2] | -19.0 [-25.3, -12.8] |
| 2b decaying seed | 0.24125 | 0.67535 | -3.6 [-6.1, -0.9] | -19.8 [-26.0, -13.8] |
| 2a+2b | 0.24133 | 0.67552 | -2.8 [-5.9, +0.3] | -19.1 [-25.5, -12.7] |
| 3 calibration on 2b | 0.24126 | 0.67536 | -3.5 [-6.1, -0.9] | -19.8 [-26.0, -13.8] |
| SB-8c step 2 | 0.24119 | 0.67521 | -4.2 [-6.9, -1.4] | -20.5 [-25.8, -15.3] |
| 3 calibration on step 2 | 0.24121 | 0.67525 | -4.1 [-6.8, -1.3] | -20.3 [-25.7, -15.0] |
| SB-8c stack | 0.24105 | 0.67493 | -5.6 [-9.3, -1.9] | -21.9 [-28.4, -15.7] |
| 3 calibration on stack | 0.24106 | 0.67497 | -5.5 [-9.2, -1.7] | -21.7 [-28.3, -15.5] |

Calibration step vs the same model without it: 2b +0.0 [-0.3, +0.4]; step 2 +0.2 [-0.1, +0.4]; stack +0.2 [-0.2, +0.6] 

**Pooled mar_may** (n = 6680 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs Test A | vs production |
| --- | --- | --- | --- | --- |
| Production | 0.24698 | 0.68705 | +34.9 [+25.0, +45.7] | - |
| Test A (baseline) | 0.24350 | 0.67997 | - | -34.9 [-45.7, -25.0] |
| 1a home adv. 20 | 0.24350 | 0.67997 | +0.1 [-1.7, +1.8] | -34.8 [-45.6, -24.5] |
| 1b home adv. from earlier seasons | 0.24356 | 0.68009 | +0.6 [-1.8, +3.0] | -34.2 [-45.2, -23.8] |
| 1b + in-season update | 0.24356 | 0.68009 | +0.6 [-1.8, +3.0] | -34.2 [-45.2, -23.8] |
| 2a shrunk seed | 0.24268 | 0.67832 | -8.1 [-15.3, -1.6] | -43.0 [-57.8, -28.8] |
| 2b decaying seed | 0.24260 | 0.67815 | -9.0 [-15.9, -2.6] | -43.8 [-59.0, -29.4] |
| 2a+2b | 0.24263 | 0.67822 | -8.6 [-16.0, -1.7] | -43.5 [-58.9, -29.0] |
| 3 calibration on 2b | 0.24263 | 0.67821 | -8.7 [-15.6, -2.3] | -43.5 [-58.5, -29.2] |
| SB-8c step 2 | 0.24294 | 0.67884 | -5.5 [-11.1, +0.1] | -40.4 [-52.9, -27.8] |
| 3 calibration on step 2 | 0.24296 | 0.67888 | -5.4 [-11.0, +0.1] | -40.2 [-52.6, -27.5] |
| SB-8c stack | 0.24241 | 0.67776 | -10.8 [-18.0, -3.4] | -45.7 [-60.2, -31.2] |
| 3 calibration on stack | 0.24243 | 0.67781 | -10.6 [-17.8, -3.5] | -45.5 [-60.0, -31.1] |

Calibration step vs the same model without it: 2b +0.3 [-0.4, +1.0]; step 2 +0.2 [-0.4, +0.7]; stack +0.2 [-0.9, +1.2] 

**Pooled jun_on** (n = 12755 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs Test A | vs production |
| --- | --- | --- | --- | --- |
| Production | 0.24127 | 0.67538 | +6.5 [+2.4, +10.6] | - |
| Test A (baseline) | 0.24062 | 0.67403 | - | -6.5 [-10.6, -2.4] |
| 1a home adv. 20 | 0.24056 | 0.67389 | -0.7 [-1.9, +0.6] | -7.2 [-11.3, -2.9] |
| 1b home adv. from earlier seasons | 0.24055 | 0.67389 | -0.7 [-2.4, +1.0] | -7.2 [-11.5, -2.8] |
| 1b + in-season update | 0.24055 | 0.67389 | -0.7 [-2.4, +1.0] | -7.2 [-11.5, -2.8] |
| 2a shrunk seed | 0.24064 | 0.67408 | +0.1 [-2.8, +3.1] | -6.4 [-12.4, -0.4] |
| 2b decaying seed | 0.24055 | 0.67389 | -0.7 [-2.9, +1.5] | -7.2 [-12.6, -1.8] |
| 2a+2b | 0.24065 | 0.67410 | +0.2 [-2.7, +3.2] | -6.3 [-12.3, -0.3] |
| 3 calibration on 2b | 0.24054 | 0.67387 | -0.9 [-3.0, +1.5] | -7.3 [-12.7, -1.9] |
| SB-8c step 2 | 0.24027 | 0.67331 | -3.5 [-6.9, -0.2] | -10.0 [-14.9, -4.9] |
| 3 calibration on step 2 | 0.24029 | 0.67334 | -3.4 [-6.8, +0.1] | -9.9 [-14.9, -4.7] |
| SB-8c stack | 0.24033 | 0.67344 | -2.9 [-7.5, +1.6] | -9.4 [-16.2, -2.8] |
| 3 calibration on stack | 0.24035 | 0.67347 | -2.8 [-7.4, +1.8] | -9.3 [-16.2, -2.6] |

Calibration step vs the same model without it: 2b -0.1 [-0.6, +0.4]; step 2 +0.2 [-0.1, +0.4]; stack +0.2 [-0.1, +0.4] 

**Per season, regular, difference vs Test A** (x1e-4 Brier, 95% interval)

| Season | 1a home adv. 20 | 1b home adv. from earlier seasons | 1b + in-season update | 2a shrunk seed | 2b decaying seed | 2a+2b |
| --- | --- | --- | --- | --- | --- | --- |
| 2018 | -0.0 [-2.7, +2.8] | +0.5 [-3.8, +5.1] | +0.5 [-3.8, +5.1] | -7.4 [-15.8, +1.1] | -7.7 [-15.8, +0.8] | -8.1 [-17.1, +1.0] |
| 2019 | -0.6 [-3.4, +2.0] | -0.5 [-4.6, +3.2] | -0.5 [-4.6, +3.2] | -7.0 [-17.7, +2.9] | -6.3 [-14.9, +2.2] | -7.0 [-17.7, +2.9] |
| 2021 | -1.6 [-4.5, +1.2] | -1.9 [-5.9, +2.0] | -1.9 [-5.9, +2.0] | -2.5 [-12.1, +7.0] | -4.1 [-12.4, +3.9] | -2.5 [-12.1, +7.0] |
| 2022 | -0.8 [-3.8, +1.8] | -0.9 [-5.2, +3.0] | -0.9 [-5.2, +3.0] | -10.3 [-19.8, -1.1] | -9.6 [-17.3, -1.8] | -10.3 [-19.8, -1.1] |
| 2023 | +1.0 [-1.8, +3.8] | +1.8 [-2.3, +5.8] | +1.8 [-2.3, +5.8] | +4.0 [-5.5, +13.0] | +1.0 [-7.0, +8.6] | +4.0 [-5.5, +13.0] |
| 2024 | +0.9 [-1.9, +3.8] | +1.4 [-2.2, +5.1] | +1.4 [-2.2, +5.1] | -1.8 [-9.5, +6.3] | -2.9 [-10.2, +4.8] | -2.2 [-10.5, +6.6] |
| 2025 | -2.1 [-4.9, +0.7] | -2.4 [-5.6, +0.9] | -2.4 [-5.6, +0.9] | -2.4 [-8.8, +3.9] | -4.4 [-10.7, +2.0] | -3.1 [-10.0, +3.9] |
| 2026 | -0.1 [-2.7, +3.0] | +0.0 [-3.3, +3.9] | +0.0 [-3.3, +3.9] | +5.8 [-1.2, +12.7] | +5.4 [-1.4, +12.2] | +6.6 [-1.0, +13.9] |
| pooled | -0.4 [-1.3, +0.6] | -0.3 [-1.5, +1.2] | -0.3 [-1.5, +1.2] | -2.7 [-5.7, +0.2] | -3.6 [-6.1, -0.9] | -2.8 [-5.9, +0.3] |

**Per season, regular, difference vs Test A** (x1e-4 Brier, 95% interval)

| Season | 3 calibration on 2b | SB-8c step 2 | 3 calibration on step 2 | SB-8c stack | 3 calibration on stack |
| --- | --- | --- | --- | --- | --- |
| 2018 | -7.7 [-15.8, +0.8] | +0.8 [-8.2, +10.7] | +0.8 [-8.2, +10.7] | -4.5 [-14.6, +7.0] | -4.5 [-14.6, +7.0] |
| 2019 | -6.3 [-14.9, +2.2] | +0.0 [-10.1, +10.1] | +0.0 [-10.1, +10.1] | -6.1 [-18.8, +5.9] | -6.1 [-18.8, +5.9] |
| 2021 | -4.2 [-12.5, +3.8] | -12.0 [-20.0, -4.9] | -12.0 [-19.9, -5.0] | -11.5 [-22.7, -0.6] | -11.6 [-22.5, -1.0] |
| 2022 | -10.0 [-17.8, -2.1] | -7.6 [-15.3, -0.0] | -7.9 [-15.8, -0.4] | -12.2 [-22.7, -2.0] | -12.7 [-23.7, -2.5] |
| 2023 | +1.7 [-6.7, +9.8] | -1.6 [-9.1, +6.3] | -0.6 [-8.3, +7.3] | +1.3 [-9.9, +12.4] | +2.0 [-9.0, +13.3] |
| 2024 | -3.1 [-10.5, +4.7] | +0.1 [-7.2, +7.3] | +0.1 [-7.2, +7.3] | -0.9 [-11.8, +9.8] | -1.3 [-12.0, +9.3] |
| 2025 | -4.2 [-10.3, +2.1] | -12.3 [-19.7, -4.8] | -11.6 [-18.9, -4.2] | -13.3 [-22.7, -3.9] | -11.6 [-20.5, -2.7] |
| 2026 | +5.3 [-1.5, +12.0] | -1.2 [-8.2, +6.3] | -1.2 [-8.2, +6.3] | +2.2 [-7.4, +12.2] | +2.2 [-7.4, +12.2] |
| pooled | -3.5 [-6.1, -0.9] | -4.2 [-6.9, -1.4] | -4.1 [-6.8, -1.3] | -5.6 [-9.3, -1.9] | -5.5 [-9.2, -1.7] |

**Per season, mar_may, difference vs Test A** (x1e-4 Brier, 95% interval)

| Season | 1a home adv. 20 | 2b decaying seed | SB-8c step 2 | SB-8c stack |
| --- | --- | --- | --- | --- |
| 2018 | +3.8 [-1.1, +8.7] | -16.4 [-36.4, +4.8] | +2.9 [-14.4, +19.5] | -10.7 [-31.3, +8.6] |
| 2019 | -0.3 [-5.0, +4.5] | -13.5 [-34.6, +7.9] | +10.9 [-9.8, +33.4] | -1.0 [-23.5, +24.7] |
| 2021 | -0.7 [-5.8, +4.2] | -5.8 [-25.3, +14.7] | -14.5 [-29.5, +0.9] | -19.1 [-41.8, +3.8] |
| 2022 | +1.2 [-3.7, +6.7] | -22.0 [-42.2, -2.3] | -12.0 [-28.4, +3.1] | -25.7 [-49.5, -4.2] |
| 2023 | +0.2 [-4.6, +5.0] | -0.2 [-18.3, +19.1] | -9.4 [-24.0, +5.2] | -7.1 [-27.9, +13.6] |
| 2024 | +1.5 [-3.6, +6.3] | -11.5 [-29.5, +4.8] | -1.8 [-15.9, +11.9] | -6.6 [-25.5, +12.6] |
| 2025 | -4.6 [-9.4, +0.2] | -18.6 [-32.5, -4.2] | -17.2 [-30.4, -4.7] | -23.6 [-39.4, -8.1] |
| 2026 | -0.2 [-4.8, +4.4] | +13.8 [-2.4, +30.1] | -4.3 [-17.2, +8.2] | +4.3 [-14.1, +22.0] |
| pooled | +0.1 [-1.7, +1.8] | -9.0 [-15.9, -2.6] | -5.5 [-11.1, +0.1] | -10.8 [-18.0, -3.4] |

**Per season, jun_on, difference vs Test A** (x1e-4 Brier, 95% interval)

| Season | 1a home adv. 20 | 2b decaying seed | SB-8c step 2 | SB-8c stack |
| --- | --- | --- | --- | --- |
| 2018 | -2.0 [-5.4, +1.4] | -3.2 [-9.2, +3.4] | -0.3 [-12.2, +11.6] | -1.2 [-14.0, +12.0] |
| 2019 | -0.7 [-4.2, +2.6] | -2.3 [-9.2, +4.7] | -5.9 [-16.0, +4.4] | -8.9 [-23.3, +5.4] |
| 2021 | -2.0 [-5.4, +1.3] | -3.3 [-9.7, +2.9] | -10.7 [-19.3, -2.2] | -7.8 [-19.9, +4.1] |
| 2022 | -1.7 [-5.2, +1.3] | -4.2 [-10.1, +2.2] | -5.7 [-14.4, +2.8] | -6.3 [-17.7, +5.3] |
| 2023 | +1.4 [-2.0, +4.8] | +1.7 [-4.6, +7.8] | +2.5 [-6.3, +11.0] | +5.8 [-7.9, +18.8] |
| 2024 | +0.6 [-2.8, +4.2] | +1.8 [-4.3, +8.2] | +1.1 [-8.0, +9.7] | +2.2 [-9.5, +14.7] |
| 2025 | -0.8 [-4.4, +2.7] | +3.4 [-2.3, +8.9] | -9.6 [-18.9, -0.4] | -7.7 [-19.3, +3.5] |
| 2026 | -0.0 [-3.5, +3.5] | +0.6 [-4.8, +6.1] | +0.6 [-8.2, +9.0] | +1.0 [-11.1, +13.2] |
| pooled | -0.7 [-1.9, +0.6] | -0.7 [-2.9, +1.5] | -3.5 [-6.9, -0.2] | -2.9 [-7.5, +1.6] |

### Calibration

**Calibration, pooled regular** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs A | RES vs A |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | +0.020 [-0.009, +0.048] | 1.06 [0.97, 1.15] | 1.9 | 56.5 | 0.0120 | -0.7 | -18.1 |
| Test A (baseline) | +0.029 [-0.002, +0.058] | 0.98 [0.89, 1.05] | 2.5 | 74.6 | 0.0137 | +0.0 | +0.0 |
| 1a home adv. 20 | +0.000 [-0.031, +0.030] | 0.98 [0.89, 1.05] | 2.3 | 74.8 | 0.0125 | -0.2 | +0.3 |
| 1b home adv. from earlier seasons | -0.011 [-0.043, +0.021] | 0.97 [0.90, 1.06] | 2.5 | 74.2 | 0.0126 | -0.1 | -0.4 |
| 1b + in-season update | -0.011 [-0.039, +0.020] | 0.97 [0.90, 1.05] | 2.5 | 74.2 | 0.0126 | -0.1 | -0.4 |
| 2a shrunk seed | +0.012 [-0.016, +0.039] | 0.89 [0.83, 0.96] | 2.4 | 77.6 | 0.0121 | -0.1 | +3.0 |
| 2b decaying seed | +0.009 [-0.020, +0.039] | 0.91 [0.83, 0.98] | 2.0 | 76.7 | 0.0110 | -0.6 | +2.1 |
| 2a+2b | +0.012 [-0.016, +0.039] | 0.88 [0.82, 0.96] | 2.6 | 77.2 | 0.0118 | +0.1 | +2.7 |
| 3 calibration on 2b | +0.008 [-0.022, +0.039] | 0.91 [0.84, 0.98] | 1.7 | 76.1 | 0.0087 | -0.9 | +1.6 |
| SB-8c step 2 | -0.009 [-0.042, +0.018] | 1.02 [0.94, 1.10] | 1.4 | 78.1 | 0.0094 | -1.2 | +3.5 |
| 3 calibration on step 2 | -0.008 [-0.038, +0.019] | 1.01 [0.93, 1.09] | 1.6 | 78.0 | 0.0111 | -0.9 | +3.5 |
| SB-8c stack | -0.019 [-0.051, +0.015] | 1.00 [0.92, 1.08] | 2.7 | 80.2 | 0.0126 | +0.2 | +5.6 |
| 3 calibration on stack | -0.013 [-0.046, +0.014] | 0.99 [0.91, 1.08] | 2.6 | 78.7 | 0.0128 | +0.1 | +4.1 |

**Calibration, pooled mar_may** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs A | RES vs A |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | -0.003 [-0.055, +0.056] | 1.18 [0.89, 1.45] | 2.6 | 22.3 | 0.0136 | +0.1 | -35.1 |
| Test A (baseline) | +0.001 [-0.052, +0.051] | 1.13 [0.97, 1.31] | 2.5 | 57.4 | 0.0133 | +0.0 | +0.0 |
| 1a home adv. 20 | -0.032 [-0.083, +0.025] | 1.13 [0.95, 1.32] | 3.0 | 58.0 | 0.0143 | +0.5 | +0.6 |
| 1b home adv. from earlier seasons | -0.045 [-0.101, +0.010] | 1.13 [0.95, 1.31] | 3.1 | 58.0 | 0.0140 | +0.6 | +0.6 |
| 1b + in-season update | -0.045 [-0.101, +0.010] | 1.13 [0.96, 1.31] | 3.1 | 58.0 | 0.0140 | +0.6 | +0.6 |
| 2a shrunk seed | -0.009 [-0.064, +0.040] | 0.96 [0.82, 1.10] | 3.4 | 68.1 | 0.0130 | +1.0 | +10.7 |
| 2b decaying seed | -0.009 [-0.060, +0.042] | 0.96 [0.82, 1.10] | 3.5 | 68.5 | 0.0139 | +1.1 | +11.1 |
| 2a+2b | -0.007 [-0.060, +0.046] | 0.95 [0.82, 1.10] | 3.3 | 68.6 | 0.0115 | +0.9 | +11.2 |
| 3 calibration on 2b | -0.000 [-0.048, +0.047] | 0.96 [0.82, 1.09] | 3.0 | 67.2 | 0.0116 | +0.6 | +9.8 |
| SB-8c step 2 | -0.029 [-0.081, +0.023] | 1.09 [0.94, 1.25] | 3.3 | 63.0 | 0.0139 | +0.9 | +5.6 |
| 3 calibration on step 2 | -0.022 [-0.075, +0.031] | 1.08 [0.92, 1.25] | 4.2 | 64.5 | 0.0173 | +1.8 | +7.1 |
| SB-8c stack | -0.036 [-0.098, +0.016] | 1.05 [0.89, 1.22] | 3.4 | 69.3 | 0.0154 | +0.9 | +11.9 |
| 3 calibration on stack | -0.021 [-0.075, +0.031] | 1.04 [0.90, 1.21] | 3.6 | 70.5 | 0.0157 | +1.1 | +13.1 |

**Calibration, pooled jun_on** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs A | RES vs A |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | +0.027 [-0.007, +0.064] | 1.04 [0.94, 1.16] | 2.2 | 76.5 | 0.0122 | -0.7 | -5.9 |
| Test A (baseline) | +0.039 [+0.004, +0.075] | 0.94 [0.86, 1.02] | 2.9 | 82.4 | 0.0154 | +0.0 | +0.0 |
| 1a home adv. 20 | +0.011 [-0.024, +0.052] | 0.94 [0.85, 1.02] | 2.2 | 82.3 | 0.0127 | -0.8 | -0.1 |
| 1b home adv. from earlier seasons | +0.001 [-0.034, +0.039] | 0.94 [0.85, 1.03] | 2.5 | 82.5 | 0.0137 | -0.5 | +0.1 |
| 1b + in-season update | +0.001 [-0.039, +0.036] | 0.94 [0.84, 1.02] | 2.5 | 82.5 | 0.0137 | -0.5 | +0.1 |
| 2a shrunk seed | +0.020 [-0.012, +0.058] | 0.87 [0.77, 0.95] | 3.2 | 83.5 | 0.0139 | +0.2 | +1.1 |
| 2b decaying seed | +0.018 [-0.018, +0.049] | 0.89 [0.81, 0.97] | 2.4 | 84.0 | 0.0127 | -0.5 | +1.5 |
| 2a+2b | +0.021 [-0.014, +0.054] | 0.86 [0.78, 0.95] | 3.4 | 83.5 | 0.0144 | +0.5 | +1.0 |
| 3 calibration on 2b | +0.012 [-0.025, +0.049] | 0.90 [0.81, 0.99] | 2.1 | 83.7 | 0.0109 | -0.8 | +1.2 |
| SB-8c step 2 | -0.000 [-0.036, +0.034] | 1.00 [0.90, 1.10] | 1.1 | 86.3 | 0.0090 | -1.9 | +3.9 |
| 3 calibration on step 2 | -0.002 [-0.039, +0.032] | 0.99 [0.90, 1.09] | 1.2 | 86.2 | 0.0091 | -1.8 | +3.7 |
| SB-8c stack | -0.011 [-0.048, +0.030] | 0.99 [0.89, 1.08] | 2.3 | 84.2 | 0.0119 | -0.7 | +1.8 |
| 3 calibration on stack | -0.010 [-0.046, +0.030] | 0.98 [0.88, 1.07] | 2.2 | 84.6 | 0.0128 | -0.7 | +2.2 |

**Calibration per season, regular season** (intercept / slope)

| Season | Production | Test A (baseline) | 1a home adv. 20 | 1b home adv. from earlier seasons | 1b + in-season update | 2a shrunk seed | 2b decaying seed | 2a+2b | 3 calibration on 2b | SB-8c step 2 | 3 calibration on step 2 | SB-8c stack | 3 calibration on stack |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2018 | -0.009 / 1.24 | +0.005 / 1.11 | -0.028 / 1.11 | -0.048 / 1.11 | -0.048 / 1.11 | -0.019 / 1.05 | -0.019 / 1.05 | -0.018 / 1.04 | -0.019 / 1.05 | -0.086 / 1.27 | -0.086 / 1.27 | -0.078 / 1.26 | -0.078 / 1.26 |
| 2019 | +0.009 / 1.15 | +0.019 / 1.06 | -0.012 / 1.06 | -0.026 / 1.06 | -0.026 / 1.06 | +0.003 / 0.95 | -0.001 / 0.98 | +0.003 / 0.95 | -0.001 / 0.98 | -0.010 / 1.04 | -0.010 / 1.04 | -0.032 / 1.07 | -0.032 / 1.07 |
| 2021 | +0.056 / 1.06 | +0.062 / 1.01 | +0.032 / 1.01 | +0.020 / 1.01 | +0.020 / 1.01 | +0.046 / 0.89 | +0.042 / 0.93 | +0.046 / 0.89 | +0.041 / 0.93 | +0.021 / 1.09 | +0.024 / 1.09 | +0.013 / 1.06 | +0.023 / 1.05 |
| 2022 | +0.025 / 1.11 | +0.037 / 1.00 | +0.008 / 1.00 | -0.006 / 1.00 | -0.006 / 1.00 | +0.017 / 0.93 | +0.013 / 0.96 | +0.017 / 0.93 | +0.010 / 0.96 | +0.003 / 1.04 | +0.002 / 1.04 | -0.014 / 1.03 | -0.010 / 1.01 |
| 2023 | -0.004 / 0.94 | +0.006 / 0.84 | -0.019 / 0.84 | -0.030 / 0.84 | -0.030 / 0.84 | -0.005 / 0.74 | -0.009 / 0.78 | -0.005 / 0.74 | -0.014 / 0.77 | -0.023 / 0.87 | -0.022 / 0.85 | -0.036 / 0.83 | -0.031 / 0.81 |
| 2024 | -0.014 / 1.04 | -0.006 / 0.95 | -0.034 / 0.95 | -0.042 / 0.95 | -0.042 / 0.95 | -0.025 / 0.89 | -0.025 / 0.89 | -0.024 / 0.87 | -0.026 / 0.89 | -0.035 / 0.96 | -0.035 / 0.96 | -0.046 / 0.93 | -0.040 / 0.93 |
| 2025 | +0.092 / 0.83 | +0.092 / 0.84 | +0.067 / 0.84 | +0.063 / 0.84 | +0.063 / 0.84 | +0.074 / 0.78 | +0.073 / 0.79 | +0.075 / 0.78 | +0.076 / 0.80 | +0.056 / 0.92 | +0.060 / 0.92 | +0.051 / 0.90 | +0.067 / 0.90 |
| 2026 | +0.013 / 1.03 | +0.019 / 0.97 | -0.009 / 0.97 | -0.017 / 0.97 | -0.017 / 0.97 | +0.004 / 0.87 | +0.005 / 0.86 | +0.006 / 0.85 | +0.001 / 0.90 | -0.013 / 1.00 | -0.013 / 1.00 | -0.019 / 0.98 | -0.019 / 0.98 |

### Postseason (reported separately; too few games to judge)

**Pooled postseason** (n = 318 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs Test A | vs production |
| --- | --- | --- | --- | --- |
| Production | 0.24824 | 0.68967 | -11.9 [-27.0, +2.7] | - |
| Test A (baseline) | 0.24943 | 0.69215 | - | +11.9 [-2.7, +27.0] |
| 1a home adv. 20 | 0.24963 | 0.69254 | +2.0 [-5.9, +9.6] | +13.9 [-2.7, +31.7] |
| 1b home adv. from earlier seasons | 0.24977 | 0.69282 | +3.4 [-7.7, +13.9] | +15.3 [-3.0, +34.5] |
| 1b + in-season update | 0.24977 | 0.69282 | +3.4 [-7.7, +13.9] | +15.3 [-3.0, +34.5] |
| 2a shrunk seed | 0.24939 | 0.69206 | -0.4 [-12.9, +11.3] | +11.5 [-11.0, +33.2] |
| 2b decaying seed | 0.24949 | 0.69227 | +0.6 [-8.4, +9.4] | +12.6 [-6.3, +31.9] |
| 2a+2b | 0.24939 | 0.69206 | -0.4 [-12.9, +11.3] | +11.5 [-11.0, +33.2] |
| 3 calibration on 2b | 0.24978 | 0.69286 | +3.5 [-6.9, +13.2] | +15.5 [-3.4, +35.6] |
| SB-8c step 2 | 0.24979 | 0.69286 | +3.6 [-6.5, +14.3] | +15.6 [+0.0, +32.0] |
| 3 calibration on step 2 | 0.25002 | 0.69333 | +5.9 [-5.0, +17.1] | +17.8 [+1.7, +35.2] |
| SB-8c stack | 0.25007 | 0.69342 | +6.4 [-13.9, +26.5] | +18.3 [-9.8, +46.5] |
| 3 calibration on stack | 0.25028 | 0.69387 | +8.5 [-12.3, +28.9] | +20.4 [-7.8, +49.2] |

Calibration step vs the same model without it: 2b +2.9 [+0.5, +5.4]; step 2 +2.2 [+0.6, +4.0]; stack +2.1 [+0.4, +3.7] 

**Calibration, pooled postseason** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs A | RES vs A |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | -0.017 [-0.282, +0.238] | 0.84 [-0.24, 2.15] | 92.1 | 118.2 | 0.0879 | +7.0 | +12.1 |
| Test A (baseline) | +0.014 [-0.233, +0.257] | 0.54 [-0.46, 1.65] | 85.0 | 106.2 | 0.0796 | +0.0 | +0.0 |
| 1a home adv. 20 | -0.001 [-0.270, +0.237] | 0.54 [-0.35, 1.61] | 79.9 | 100.3 | 0.0781 | -5.1 | -5.8 |
| 1b home adv. from earlier seasons | -0.006 [-0.294, +0.277] | 0.53 [-0.47, 1.56] | 129.9 | 142.2 | 0.1027 | +44.9 | +36.0 |
| 1b + in-season update | -0.006 [-0.275, +0.234] | 0.53 [-0.45, 1.62] | 129.9 | 142.2 | 0.1027 | +44.9 | +36.0 |
| 2a shrunk seed | -0.006 [-0.285, +0.249] | 0.57 [-0.35, 1.58] | 105.2 | 118.1 | 0.0736 | +20.2 | +12.0 |
| 2b decaying seed | -0.004 [-0.277, +0.236] | 0.55 [-0.50, 1.60] | 105.2 | 120.4 | 0.0849 | +20.2 | +14.2 |
| 2a+2b | -0.006 [-0.268, +0.223] | 0.57 [-0.42, 1.63] | 105.2 | 118.1 | 0.0736 | +20.2 | +12.0 |
| 3 calibration on 2b | -0.002 [-0.310, +0.266] | 0.52 [-0.38, 1.60] | 111.2 | 125.6 | 0.0821 | +26.1 | +19.5 |
| SB-8c step 2 | +0.001 [-0.259, +0.254] | 0.51 [-0.38, 1.58] | 129.8 | 143.9 | 0.0906 | +44.8 | +37.8 |
| 3 calibration on step 2 | +0.005 [-0.266, +0.265] | 0.48 [-0.56, 1.51] | 75.5 | 94.6 | 0.0685 | -9.5 | -11.5 |
| SB-8c stack | -0.001 [-0.281, +0.285] | 0.49 [-0.50, 1.54] | 185.5 | 197.3 | 0.1220 | +100.5 | +91.2 |
| 3 calibration on stack | +0.004 [-0.271, +0.264] | 0.45 [-0.40, 1.56] | 97.1 | 102.8 | 0.0787 | +12.1 | -3.3 |

### Fitted values (all tests)

**Home advantage, fitted values** (Elo points; production uses 14.9)

| Season | Realised home edge (Test A chain) | 1b walk-forward value used | 1b lambda | 1b + update: n0 |
| --- | --- | --- | --- | --- |
| 2012 | 20.8 |  |  |  |
| 2013 | 24.7 |  |  |  |
| 2014 | 19.2 |  |  |  |
| 2015 | 27.7 |  |  |  |
| 2016 | 19.2 |  |  |  |
| 2017 | 27.3 |  |  |  |
| 2018 | 17.5 | 23.2 | 0 | off (Inf) |
| 2019 | 19.2 | 22.4 | 0 | off (Inf) |
| 2020 | 37.2 |  |  |  |
| 2021 | 25.7 | 22.0 | 0 | off (Inf) |
| 2022 | 21.4 | 22.4 | 0 | off (Inf) |
| 2023 | 13.5 | 22.3 | 0 | off (Inf) |
| 2024 | 13.1 | 21.5 | 0 | off (Inf) |
| 2025 | 28.2 | 20.8 | 0 | off (Inf) |
| 2026 | 17.7 | 21.4 | 0 | off (Inf) |

**Seed regression coefficients** (opening deviation ~ carry-over deviation + offence runs + pitching runs, fitted on earlier seasons)

| Season | Intercept | carry_dev | off_runs | pit_runs |
| --- | --- | --- | --- | --- |
| 2016 | -18.62 | 0.334 | 0.376 | -0.005 |
| 2017 | -25.84 | 0.346 | 0.458 | 0.103 |
| 2018 | -28.96 | 0.236 | 0.504 | 0.147 |
| 2019 | -30.10 | 0.256 | 0.458 | 0.273 |
| 2021 | -27.78 | 0.357 | 0.402 | 0.278 |
| 2022 | -26.04 | 0.373 | 0.367 | 0.287 |
| 2023 | -27.43 | 0.355 | 0.385 | 0.317 |
| 2024 | -25.68 | 0.324 | 0.342 | 0.348 |
| 2025 | -24.34 | 0.328 | 0.318 | 0.358 |
| 2026 | -22.64 | 0.354 | 0.311 | 0.324 |

**Seed fits per test season**

| Season | 2a shrink lambda | 2b w0 | 2b tau (games) | 2a+2b lambda | 2a+2b w0 | 2a+2b tau |
| --- | --- | --- | --- | --- | --- | --- |
| 2018 | 0.9 | 1 | 80 | 0.9 | 1 | 40 |
| 2019 | 1 | 1 | 80 | 1 | 0 | 10 |
| 2021 | 1 | 1 | 80 | 1 | 0 | 10 |
| 2022 | 1 | 1 | 80 | 1 | 0 | 10 |
| 2023 | 1 | 1 | 80 | 1 | 0 | 10 |
| 2024 | 0.9 | 1 | 80 | 0.9 | 1 | 40 |
| 2025 | 0.9 | 1 | 80 | 0.9 | 1 | 40 |
| 2026 | 0.9 | 1 | 80 | 0.9 | 1 | 40 |

**Calibration step, fitted values** (logit p' = a + b logit p; separate March-May and June-on; lambda = penalty, Inf = no change)

| Season | Applied to | lambda | a (Mar-May) | b (Mar-May) | a (Jun on) | b (Jun on) |
| --- | --- | --- | --- | --- | --- | --- |
| 2018 | 2b | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2019 | 2b | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2021 | 2b | 10000 | -0.0025 | 1.0000 | +0.0015 | 1.0001 |
| 2022 | 2b | 3000 | -0.0069 | 0.9993 | +0.0083 | 0.9996 |
| 2023 | 2b | 1000 | -0.0186 | 0.9984 | +0.0192 | 0.9953 |
| 2024 | 2b | 3000 | -0.0088 | 0.9974 | +0.0062 | 0.9929 |
| 2025 | 2b | 1000 | -0.0207 | 0.9948 | +0.0073 | 0.9747 |
| 2026 | 2b | 300 | -0.0120 | 0.9970 | +0.0142 | 0.9292 |
| 2018 | SB-8c step 2 | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2019 | SB-8c step 2 | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2021 | SB-8c step 2 | 3000 | -0.0091 | 0.9994 | +0.0004 | 1.0059 |
| 2022 | SB-8c step 2 | 3000 | -0.0084 | 1.0001 | +0.0046 | 1.0077 |
| 2023 | SB-8c step 2 | 1000 | -0.0218 | 1.0014 | +0.0114 | 1.0216 |
| 2024 | SB-8c step 2 | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2025 | SB-8c step 2 | 3000 | -0.0129 | 1.0008 | +0.0003 | 1.0027 |
| 2026 | SB-8c step 2 | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2018 | SB-8c stack | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2019 | SB-8c stack | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |
| 2021 | SB-8c stack | 1000 | -0.0233 | 1.0000 | -0.0028 | 1.0182 |
| 2022 | SB-8c stack | 1000 | -0.0216 | 1.0001 | +0.0035 | 1.0217 |
| 2023 | SB-8c stack | 1000 | -0.0260 | 1.0010 | +0.0047 | 1.0213 |
| 2024 | SB-8c stack | 3000 | -0.0133 | 0.9991 | -0.0026 | 1.0034 |
| 2025 | SB-8c stack | 1000 | -0.0314 | 1.0009 | -0.0089 | 1.0026 |
| 2026 | SB-8c stack | Inf | +0.0000 | 1.0000 | +0.0000 | 1.0000 |

### Ship rule

**SB-8d candidates under the revised rule**

| Candidate | Pooled vs Test A (x1e-4) | Worst season vs Test A | Seasons worse by > 1e-4 | Passes | Pooled vs production | Passes vs production |
| --- | --- | --- | --- | --- | --- | --- |
| 1a home adv. 20 | -0.4 [-1.3, +0.6] | 2023 +1.0 | none | no | -16.7 [-21.2, -12.3] | yes |
| 1b home adv. from earlier seasons | -0.3 [-1.5, +1.2] | 2023 +1.8 | 2023, 2024 | no | -16.5 [-21.1, -12.1] | yes |
| 1b + in-season update | -0.3 [-1.5, +1.2] | 2023 +1.8 | 2023, 2024 | no | -16.5 [-21.1, -12.1] | yes |
| 2a shrunk seed | -2.7 [-5.7, +0.2] | 2026 +5.8 | 2023, 2026 | no | -19.0 [-25.3, -12.8] | yes |
| 2b decaying seed | -3.6 [-6.1, -0.9] | 2026 +5.4 | 2023, 2026 | no | -19.8 [-26.0, -13.8] | yes |
| 2a+2b | -2.8 [-5.9, +0.3] | 2026 +6.6 | 2023, 2026 | no | -19.1 [-25.5, -12.7] | yes |
| 3 calibration on 2b | -3.5 [-6.1, -0.9] | 2026 +5.3 | 2023, 2026 | no | -19.8 [-26.0, -13.8] | yes |
| SB-8c step 2 | -4.2 [-6.9, -1.4] | 2018 +0.8 | none | yes | -20.5 [-25.8, -15.3] | yes |
| 3 calibration on step 2 | -4.1 [-6.8, -1.3] | 2018 +0.8 | none | yes | -20.3 [-25.7, -15.0] | yes |
| SB-8c stack | -5.6 [-9.3, -1.9] | 2026 +2.2 | 2023, 2026 | no | -21.9 [-28.4, -15.7] | yes |
| 3 calibration on stack | -5.5 [-9.2, -1.7] | 2026 +2.2 | 2023, 2026 | no | -21.7 [-28.3, -15.5] | yes |
| Test A (baseline) | - | - | none | - | -16.2 [-20.7, -12.0] | yes |

**SB-8c candidates re-scored under the revised rule**

| Candidate | Pooled vs Test A (x1e-4) | Worst season vs Test A | Seasons worse by > 1e-4 | Passes | Pooled vs production | Passes vs production |
| --- | --- | --- | --- | --- | --- | --- |
| Test A (baseline) | - | - | none | - | -16.2 [-20.8, -11.7] | yes |
| step1_pitcher_prior | -1.9 [-4.1, +0.3] | 2019 +1.8 | 2019 | no | -18.2 [-23.5, -12.9] | yes |
| step2_tuned_settings | -4.2 [-7.1, -1.3] | 2018 +0.8 | none | yes | -20.5 [-26.1, -14.9] | yes |
| step4_runs_model | +3.1 [-2.1, +8.6] | 2018 +15.0 | 2018, 2022, 2023, 2024, 2026 | no | -13.1 [-20.6, -5.2] | no |
| step5_preseason_seed | -2.2 [-5.5, +0.9] | 2026 +7.1 | 2023, 2026 | no | -18.4 [-25.2, -12.0] | yes |
| step5_carry_regression | -0.2 [-1.9, +1.4] | 2023 +3.5 | 2023 | no | -16.5 [-22.5, -10.4] | yes |
| step6_stack | -5.6 [-9.6, -1.8] | 2026 +2.2 | 2023, 2026 | no | -21.9 [-28.6, -15.2] | yes |

## How each fix moves reliability and resolution (pooled regular, x1e-4, vs Test A)

| Change | REL | RES | Reading |
|---|---|---|---|
| 1a home advantage 20 | -0.2 | +0.3 | removes the home bias (intercept +0.029 to +0.000); no new information |
| 1b / 1b + update | -0.1 | -0.4 | same bias fix, slightly worse ranking |
| 2a shrunk seed | -0.1 | +3.0 | more resolution, slope falls to 0.89 |
| 2b decaying seed | -0.6 | +2.1 | more resolution, slope 0.91 |
| 3 calibration on 2b | -0.9 | +1.6 | lower REL, but gives back 0.5 of 2b's RES |
| SB-8c step 2 | -1.2 | +3.5 | improves both; the only change that does |
| SB-8c stack | +0.2 | +5.6 | most resolution, no reliability gain |
| 3 calibration on stack | +0.1 | +4.1 | costs 1.5 RES, no REL gain |

The pattern from SB-8c holds: the gains come from resolution, and the
calibration error left in these models is small (REL 1.4-2.7 x1e-4 against
RES 74-80 x1e-4). Year-level swings such as 2025 (every model under-predicts
home teams by an intercept of +0.05 to +0.09) are not predictable from
earlier seasons, which is why the calibration step and the season-specific
home advantage both found nothing to correct.

## Look-ahead tests

`tests/testthat/test-model-upgrade-sb8d.R` (7 tests, 27 expectations, all
pass) uses small synthetic seasons and changes results that a forecast must
not see, then checks the forecast is unchanged:

- the in-season update is off by default and the engine still matches
  production;
- **in-season home advantage:** changing results on later dates leaves every
  earlier forecast and home-advantage value identical; a game played on the
  same date as another never feeds that other game's value;
- the home-advantage prior for season T ignores seasons T and later and 2020;
- the season home-edge estimate recovers a known edge;
- the seed offset counts only games already played, is zero when w0 = 0 and
  vanishes once decayed;
- the calibration step is the identity at lambda = Inf, is pulled toward the
  identity by the penalty, and its choice for season T is unchanged when the
  results of season T and later are altered; with no earlier validation
  season it returns no change.

Also run, all passing: SB-8c (53), carry-over (14), features (10),
forecast ledger (78).

Checks inside the evaluation: the fast engine matches production (max 5e-5);
Test A reproduces the saved SB-8c predictions exactly; seed regressions use
seasons before s only; every grid choice uses training seasons before T.

## Caveats

- **Base for test 2** was picked on pooled test-season Brier. Training Brier
  gives the same choice in every fold, so this did not matter here.
- **The calibration step has no data for 2018-2019** (identity there), so its
  pooled effect rests on six seasons.
- **2b is a pre-game adjustment** on top of unchanged ratings; a version that
  feeds the seed into the ratings would behave differently.
- **2b was tested on the 1a chain, not on step 2.** Their combination is
  untested.
- **Postseason** (318 games): every candidate, step 2 included, is worse than
  production there (step 2 +15.6 [+0.0, +32.0] x1e-4), as Test A already was
  (+11.9 [-2.7, +27.0]). Too few games to judge; worth watching.
- In the JSON, `null` for a lambda or n0 means Inf (no change / update off).

## Production upkeep for the kept change

| Change | Inputs | Refresh | Upkeep |
|---|---|---|---|
| Test A (carry-over 0.5) | none new (one constant) | none | none |
| SB-8c step 2 settings (home advantage 20, team rGS weight 0.025, pitcher blend 3.5, kept 0.5) | existing results | refit once per offseason with the fast engine (about 15 min) | keep the fast engine in line with the production engine (`fe_check_against_production`) |
| Pitcher prior strength R = 10 (part of step 2) | starters' game scores from the last 3 seasons, already in the ledger's inputs | once per offseason | small function, one cached table |

Not kept, so no upkeep: tests 1a, 1b, 1b + update, 2a, 2b, 2a + 2b and 3. If
2b is adopted later it needs the seed regression refit each offseason, the
opening-day roster pull and projections from SB-8c, and a games-played
counter per team at forecast time.
