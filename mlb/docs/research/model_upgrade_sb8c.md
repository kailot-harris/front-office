# SB-8c: next MLB model research round (MLB-Analytics#226)

> **Data credit.** The information used here was obtained free of charge from
> and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at
> "www.retrosheet.org".
>
> Player identifiers and birth dates come from the Chadwick Bureau register
> (https://github.com/chadwickbureau/register), published under the Open Data
> Commons Attribution License.

Research only. Nothing here changes the production model, its defaults, the
matchup files or the forecast ledger, and nothing adds a daily feed. Code:
`tools/model_upgrade/{fetch_retrosheet,fetch_opening_rosters,history,fast_engine,sb8c_models,evaluate_sb8c}.R`.
Tests: `tests/testthat/test-model-upgrade-sb8c.R`. Results:
`docs/research/model_upgrade_sb8c_results.json`. Previous rounds:
[SB-8](model_upgrade_sb8.md) and [SB-8b](model_upgrade_sb8b.md).

## Bottom line

| Candidate | Pooled regular-season Brier change, x1e-4 [95%] | Seasons worse | Ship rule | Recommendation |
|---|---|---|---|---|
| Test A (kept 0.5) vs production | **-16.2 [-20.8, -11.7]** | none of 8 | pass | **Ship** (confirms SB-8b on 8 seasons) |
| Step 1 pitcher prior vs Test A | -1.9 [-4.1, +0.3] | 2019, 2026 | fail | Do not ship |
| Step 2 walk-forward settings vs Test A | -4.2 [-7.1, -1.3] | 2018 (+0.8), 2019 (+0.0), 2024 (+0.1) | fail | Do not ship yet; recheck after 2027 |
| Step 4 runs model vs Test A | +3.1 [-2.1, +8.6] | 5 of 8 | fail | Do not ship |
| Step 5 preseason seed vs Test A | -2.2 [-5.5, +0.9] | 2023, 2026 | fail | Do not ship |
| Step 6 stack vs Test A | **-5.6 [-9.6, -1.8]** | 2023 (+1.3), 2026 (+2.2) | fail | Do not ship yet; strongest follow-up |

Only Test A clears the rule: clearly above noise, with no season worse.
Against production, every step except the runs model also passes. That is
because each step includes Test A's gain.

On top of Test A, the stack (step 6) and the tuned settings (step 2) give
real pooled gains. Their intervals exclude zero. Each still has at least one
season that is slightly worse, so neither passes the strict rule. Most of the
gain comes in March-May: there the stack is -10.8 [-18.4, -3.6] vs Test A.

The postseason (318 games) is the one warning sign. Every candidate scores
slightly worse than production there, and Test A is +11.9 [-2.9, +26.4].
None of these intervals excludes zero except for steps 1 and 2 (just), so
watch this split before and after any change ships.

## Data and history (step 3)

- **History is now 2012-2026.** Seasons 2012-2021 come from Retrosheet's
  parsed game, pitching and batting files, fetched by `fetch_retrosheet.R`
  into the git-ignored `cache/model_upgrade/retrosheet/`. Seasons 2022-2026
  reuse the SB-8 API cache.
  - **Conversion check:** the conversion (`history.R`) was compared with the
    API on 2022 and 2024. It matched on 99.96-100% of games and
    99.94-99.98% of starting pitchers, with no unmapped player ids.
  - **Id mapping:** Retrosheet ids map to MLBAM ids through the Chadwick
    register.
- **Test seasons are 2018, 2019 and 2021-2026**: 19,435 regular-season games
  and 318 postseason games. Fitting starts in 2015. 2012-2014 only warm up
  ratings and feed the three-season Marcel windows.
- **How 2020 is handled.** The 60-game season is run through every rating
  chain, so ratings and carry-over pass through it as they did in reality. It
  is never a test season and never a training season
  (`sb8c_train_seasons()`). Marcel windows that span 2020 use its lines at
  their real, small, playing time.
- **Production definition.** For 2026 it is the published ledger. For
  2018-2025 it is the engine rerun with production defaults (kept 0, no
  pitcher prior); this matches the ledger to 5e-5 on 2026. Postseason
  probabilities use end-of-regular-season ratings, as `co_postseason_prob`
  does. The baseline is `baseline_home_record`, computed exactly as in the
  ledger (zero difference from the 2026 ledger).
- **Fast engine.** `fast_engine.R` reproduces `co_run_season` to within the
  ledger's 4-decimal rounding (max 5e-5 on 2019 and 2026) and runs about 300
  times faster. This is what made the walk-forward search feasible.
- **Small caveat.** Retrosheet start times are local, while API start times
  are UTC. The rest-day count uses the date part, so a few late West-coast
  games before 2022 may be off by a day. The effect is negligible: rest is
  capped at 3 days.
- **Opening-day rosters.** `fetch_opening_rosters.R` made about 360 calls in
  total: one active-roster call per team per season (2015-2026), dated each
  team's first regular-season game. A test checks that every cached roster
  date falls inside its own season.

## Methods

Every step is fitted walk-forward. For test season T the training seasons are
2015..T-1 without 2020, and nothing from T or later is used. Brier score on
training seasons is the selection criterion everywhere.

1. **Pitcher prior.** A starter's opening rGS is the Marcel-weighted (5/4/3)
   mean of his game scores in S-1..S-3. It is regressed to the league mean
   with weight R x 5 starts. Pitchers with no history keep 50.
   - R is chosen per fold from {5, 10, 20, 40}. Picks: 2018 = 10, 2019 = 5,
     2021-2024 = 5, 2025-2026 = 10.
2. **Walk-forward settings.** Coordinate descent (2 passes) over K, home
   advantage, rest, pitcher blend, rGS weights, kept and R. A change is
   accepted only if it improves training Brier by at least 2e-5, which
   guards against chasing noise. 139 configurations were evaluated in total.
   - Travel was not searched. It is a constant penalty on every road team,
     so it cannot be separated from home advantage.

   | Fold | K | HFA | rest | blend | w_pitcher | w_team | kept | R |
   |---|---|---|---|---|---|---|---|---|
   | production | 4 | 14.9 | 2.3 | 4.7 | 0.10 | 0.05 | 0 | none |
   | 2018 | 3 | 25 | 2.3 | 4.7 | 0.10 | 0.025 | 0.5 | 10 |
   | 2019 | 4 | 20 | 2.3 | 6.0 | 0.05 | 0.025 | 0.5 | 5 |
   | 2021-2024 | 4 | 20 | 2.3 | 3.5 | 0.10 | 0.025 | 0.5 | 5 |
   | 2025-2026 | 4 | 20 | 2.3 | 3.5 | 0.10 | 0.025 | 0.5 | 10 |

   - **Settings that moved:**
     - home advantage, 14.9 to 20, in every fold;
     - team rGS weight, 0.05 to 0.025, in every fold;
     - pitcher blend, 4.7 to 3.5, from 2021 on;
     - kept is 0.5 in every fold, which independently confirms Test A.
   - **Settings that stayed:** K, rest and the pitcher rGS weight.
   - **Effect:** the calibration intercept falls from +0.029 (Test A) to
     -0.009. In other words, production and Test A under-predict home teams.
3. **History.** Described above.
4. **Runs model.** This is an online Poisson team model:
   - log expected runs = mu + home + attack - opposing defence;
   - updated after each game with step alpha;
   - carry-over between seasons with kept;
   - the win probability comes from the two Poisson run distributions, with
     ties split evenly;
   - (alpha, kept) is picked from {0.0005, 0.001, 0.002} x {0.25, 0.5, 0.75}
     on training seasons, then recalibrated with a logistic fit on training
     seasons. The usual pick is alpha 0.002, kept 0.75.
5. **In-house preseason seed (Marcel).** No third-party projections are used.
   - **Batters:** a relative run rate per PA from wOBA-style linear weights.
   - **Pitchers:** a FIP-core rate (HR, BB+HBP, K) per batter faced,
     relative to the league.
   - **Weighting and regression:** seasons S-1, S-2 and S-3 are weighted
     5/4/3, then regressed to the league mean with 1,200 PA or BF of league
     average.
   - **Age:** +0.6% per year under 29 and -0.3% per year over 29. Birth
     dates come from the Chadwick register.
   - **Playing time:** 0.5 x last season + 0.1 x the season before, plus a
     floor (200 PA, 75 BF).
   - **Roll-up:** each team's projection is summed over its opening-day
     active roster, which is known before the first game. On average 96.2%
     of roster players have history.
   - **Seed:** on training seasons, a linear model maps last season's Test A
     end rating (relative to the mean), offence runs and pitching runs to
     the team's season win% on the Elo scale. Its prediction becomes the
     team's opening rating.
   - **Comparison ("plain carry-over"):** the same regression with the
     projection left out.
6. **Stack.** A logistic regression on training seasons (regular season
   only) combines:
   - logit(step 2 probability);
   - the runs model's logit;
   - the preseason projection difference (in roughly wins).

   Gradient boosting was **not run**. With three inputs and about 2,400
   games per season it is unlikely to beat a 4-parameter logistic fit, and
   it would be much harder to explain or keep up. It was optional in the
   brief.

Seed coefficients (training seasons only):

| Fold | intercept | carry_dev | off_runs | pit_runs | R2 with projection | R2 carry only |
|---|---|---|---|---|---|---|
| 2018 | -29.0 | 0.236 | 0.504 | 0.148 | 0.31 | 0.19 |
| 2019 | -30.1 | 0.257 | 0.458 | 0.274 | 0.39 | 0.26 |
| 2021 | -27.8 | 0.357 | 0.402 | 0.278 | 0.46 | 0.36 |
| 2022 | -26.0 | 0.374 | 0.367 | 0.288 | 0.43 | 0.35 |
| 2023 | -27.4 | 0.356 | 0.385 | 0.317 | 0.44 | 0.35 |
| 2024 | -25.7 | 0.325 | 0.342 | 0.349 | 0.42 | 0.34 |
| 2025 | -24.3 | 0.328 | 0.318 | 0.358 | 0.43 | 0.35 |
| 2026 | -22.6 | 0.354 | 0.311 | 0.325 | 0.43 | 0.36 |

Team-level check: RMSE of the opening rating against the team's realised
season strength (Elo points).

| Season | seed | carry-only regression | Test A opening | corr(projection, win%) |
|---|---|---|---|---|
| 2018 | **45.9** | 50.9 | 51.0 | 0.74 |
| 2019 | **43.7** | 45.4 | 48.8 | 0.74 |
| 2021 | **52.3** | 52.6 | 54.2 | 0.52 |
| 2022 | **44.4** | 50.8 | 51.3 | 0.70 |
| 2023 | 48.7 | 48.9 | **47.5** | 0.55 |
| 2024 | **40.4** | 42.2 | 42.8 | 0.64 |
| 2025 | 35.8 | **34.3** | 36.3 | 0.67 |
| 2026 | 40.9 | **36.0** | 36.1 | 0.36 |

The projection beats plain carry-over in 6 of 8 seasons. 2026 is its weak
year: the correlation with win% is only 0.36.

Stack weights (logistic coefficients, training seasons only):

| Fold | intercept | logit step 2 | runs logit | projection diff |
|---|---|---|---|---|
| 2018 | 0.018 | 0.947 | -0.176 | 0.0086 |
| 2019 | 0.038 | 0.877 | -0.088 | 0.0099 |
| 2021 | 0.031 | 1.015 | -0.294 | 0.0114 |
| 2022 | 0.026 | 0.997 | -0.127 | 0.0098 |
| 2023 | 0.024 | 1.007 | -0.144 | 0.0104 |
| 2024 | 0.019 | 0.978 | -0.122 | 0.0094 |
| 2025 | 0.013 | 0.971 | -0.115 | 0.0091 |
| 2026 | 0.020 | 0.931 | -0.086 | 0.0089 |

The Elo logit carries almost all the weight. The runs logit gets a small
*negative* weight: it is highly correlated with Elo, so it acts as a
correction for Elo's overreaction. The preseason projection adds a stable,
positive term worth about 0.01 logit per projected win of difference.

## Results

Regular-season Brier by season (lower is better):

| Season | n | home record | production | Test A | 1 prior | 2 settings | 4 runs | 5 seed | 5 carry-reg | 6 stack |
|---|---|---|---|---|---|---|---|---|---|---|
| 2018 | 2429 | 0.2435 | 0.2410 | 0.2393 | 0.2388 | 0.2394 | 0.2408 | 0.2385 | 0.2393 | 0.2388 |
| 2019 | 2429 | 0.2412 | 0.2407 | 0.2380 | 0.2382 | 0.2380 | 0.2372 | 0.2374 | 0.2377 | 0.2374 |
| 2021 | 2429 | 0.2440 | 0.2426 | 0.2414 | 0.2410 | 0.2402 | 0.2412 | 0.2414 | 0.2413 | 0.2403 |
| 2022 | 2430 | 0.2438 | 0.2417 | 0.2400 | 0.2399 | 0.2392 | 0.2403 | 0.2390 | 0.2400 | 0.2387 |
| 2023 | 2430 | 0.2468 | 0.2444 | 0.2434 | 0.2431 | 0.2432 | 0.2440 | 0.2437 | 0.2437 | 0.2435 |
| 2024 | 2429 | 0.2477 | 0.2444 | 0.2428 | 0.2427 | 0.2428 | 0.2436 | 0.2426 | 0.2428 | 0.2427 |
| 2025 | 2430 | 0.2488 | 0.2458 | 0.2439 | 0.2434 | 0.2427 | 0.2429 | 0.2439 | 0.2437 | 0.2426 |
| 2026 | 2429 | 0.2498 | 0.2452 | 0.2441 | 0.2442 | 0.2440 | 0.2455 | 0.2448 | 0.2442 | 0.2443 |
| pooled | 19435 | 0.2457 | 0.2432 | 0.2416 | 0.2414 | 0.2412 | 0.2419 | 0.2414 | 0.2416 | **0.2410** |

Pooled summary by split. Skill is relative to a coin flip and to
`baseline_home_record`. Calibration is the logistic intercept and slope.

| Split | Model | Brier | log loss | skill vs coin | skill vs record | cal. int / slope | ECE |
|---|---|---|---|---|---|---|---|
| regular | home record | 0.24571 | 0.68482 | +0.017 | 0 | +0.039 / 0.61 | 0.036 |
| regular | production | 0.24324 | 0.67939 | +0.027 | +0.010 | +0.020 / 1.06 | 0.012 |
| regular | Test A | 0.24161 | 0.67607 | +0.034 | +0.017 | +0.029 / 0.98 | 0.014 |
| regular | 1 prior | 0.24142 | 0.67568 | +0.034 | +0.018 | +0.030 / 0.97 | 0.013 |
| regular | 2 settings | 0.24119 | 0.67521 | +0.035 | +0.018 | -0.009 / 1.02 | 0.009 |
| regular | 4 runs | 0.24193 | 0.67676 | +0.032 | +0.015 | +0.004 / 1.02 | 0.009 |
| regular | 5 seed | 0.24139 | 0.67565 | +0.034 | +0.018 | +0.039 / 0.88 | 0.014 |
| regular | 5 carry-reg | 0.24159 | 0.67604 | +0.034 | +0.017 | +0.036 / 0.90 | 0.013 |
| regular | 6 stack | 0.24105 | 0.67493 | +0.036 | +0.019 | -0.019 / 1.00 | 0.013 |
| Mar-May | production | 0.24698 | 0.68705 | +0.012 | +0.017 | -0.003 / 1.18 | 0.014 |
| Mar-May | Test A | 0.24350 | 0.67997 | +0.026 | +0.031 | +0.001 / 1.14 | 0.013 |
| Mar-May | 5 seed | 0.24264 | 0.67824 | +0.029 | +0.034 | +0.022 / 0.94 | 0.013 |
| Mar-May | 6 stack | 0.24241 | 0.67776 | +0.030 | +0.035 | -0.036 / 1.05 | 0.015 |
| Jun on | production | 0.24127 | 0.67538 | +0.035 | +0.006 | +0.027 / 1.04 | 0.012 |
| Jun on | Test A | 0.24062 | 0.67403 | +0.038 | +0.009 | +0.039 / 0.94 | 0.015 |
| Jun on | 2 settings | 0.24027 | 0.67331 | +0.039 | +0.011 | -0.000 / 1.00 | 0.009 |
| Jun on | 6 stack | 0.24033 | 0.67344 | +0.039 | +0.010 | -0.011 / 0.99 | 0.012 |
| post | production | 0.24823 | 0.68967 | +0.007 | -0.001 | -0.017 / 0.84 | 0.088 |
| post | Test A | 0.24943 | 0.69215 | +0.002 | -0.005 | +0.014 / 0.54 | 0.080 |
| post | 6 stack | 0.25007 | 0.69342 | -0.000 | -0.008 | -0.001 / 0.49 | 0.122 |

Brier change with 95% paired game-level bootstrap intervals, x1e-4 (negative
is better):

| Comparison | regular | Mar-May | Jun on | postseason |
|---|---|---|---|---|
| Test A vs production | -16.2 [-20.8, -11.7] | -34.9 [-45.0, -24.5] | -6.5 [-10.6, -2.4] | +11.9 [-2.9, +26.4] |
| 1 prior vs production | -18.2 [-23.5, -12.9] | -38.8 [-51.7, -26.2] | -7.4 [-11.7, -3.0] | +14.3 [+1.4, +27.5] |
| 2 settings vs production | -20.5 [-26.1, -14.9] | -40.4 [-53.3, -27.8] | -10.0 [-14.9, -5.2] | +15.6 [+0.1, +31.9] |
| 4 runs vs production | -13.1 [-20.6, -5.2] | -38.3 [-52.4, -23.5] | +0.1 [-8.0, +8.1] | +8.8 [-13.0, +29.4] |
| 5 seed vs production | -18.4 [-25.2, -12.0] | -43.4 [-57.9, -28.4] | -5.3 [-11.3, +0.7] | +9.4 [-11.7, +30.7] |
| 6 stack vs production | -21.9 [-28.6, -15.2] | -45.7 [-60.0, -31.6] | -9.4 [-15.9, -3.4] | +18.3 [-9.9, +46.5] |
| 1 prior vs Test A | -1.9 [-4.1, +0.3] | -3.9 [-9.0, +1.2] | -0.9 [-2.7, +1.0] | +2.3 [-1.3, +6.0] |
| 2 settings vs Test A | -4.2 [-7.1, -1.3] | -5.5 [-11.2, +0.0] | -3.5 [-6.8, -0.3] | +3.6 [-6.4, +14.0] |
| 4 runs vs Test A | +3.1 [-2.1, +8.6] | -3.5 [-11.4, +4.3] | +6.6 [-0.6, +13.7] | -3.2 [-20.4, +14.0] |
| 5 seed vs Test A | -2.2 [-5.5, +0.9] | -8.5 [-15.7, -1.6] | +1.1 [-1.7, +4.0] | -2.6 [-13.4, +8.9] |
| 5 carry-reg vs Test A | -0.2 [-1.9, +1.4] | -1.9 [-5.8, +1.9] | +0.7 [-0.9, +2.3] | +6.9 [+0.7, +13.1] |
| 6 stack vs Test A | -5.6 [-9.6, -1.8] | -10.8 [-18.4, -3.6] | -2.9 [-7.2, +1.3] | +6.4 [-13.9, +27.1] |

Regular-season Brier change by season vs Test A, x1e-4:

| Model | 2018 | 2019 | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 |
|---|---|---|---|---|---|---|---|---|
| Test A vs production | -17.0 | -27.3 | -11.8 | -17.9 | -10.3 | -16.0 | -18.6 | -11.0 |
| 1 prior | -4.5 | +1.8 | -4.8 | -0.9 | -2.0 | -0.7 | -4.8 | +0.7 |
| 2 settings | +0.8 | +0.0 | -12.0 | -7.6 | -1.6 | +0.1 | -12.3 | -1.2 |
| 4 runs | +15.0 | -8.2 | -2.8 | +3.4 | +6.1 | +7.5 | -10.0 | +14.2 |
| 5 seed | -8.1 | -6.4 | -0.9 | -9.4 | +3.1 | -2.5 | -0.3 | +7.1 |
| 5 carry-reg | -0.1 | -3.1 | -1.1 | +0.7 | +3.5 | -0.2 | -1.9 | +0.5 |
| 6 stack | -4.5 | -6.1 | -11.5 | -12.2 | +1.3 | -0.9 | -13.3 | +2.2 |

Per-season intervals, the per-season splits and calibration all appear in
`model_upgrade_sb8c_results.json` under `scopes`. Production beats the
home-record baseline in every season (pooled -24.7 [-35.5, -14.3]).

## Recommendation

1. **Ship Test A (kept 0.5).** Over 8 test seasons it is better than
   production in every season: -16.2e-4 pooled, interval well clear of zero,
   largest in March-May.
   - **Look-ahead caveat:** SB-8b chose 0.5 on 2023, which is mild look-ahead
     for the 2018-2022 folds. Here the walk-forward search independently
     picked 0.5 in every fold, which removes that concern.
   - Also check the postseason, where Test A is slightly worse (not
     significant).
2. **Do not ship steps 1, 4 or 5 on their own.** The pitcher prior is noise.
   The runs model is worse than Elo on its own. The seed helps early in the
   season (March-May -8.5 [-15.7, -1.6]) but hurts in 2023 and 2026.
3. **Do not ship steps 2 and 6 yet.** Both are clearly above noise pooled,
   but each has a season that is slightly worse than Test A, so both fail the
   strict rule.
   - Step 2's "worse" seasons are +0.8, +0.0 and +0.1 x 1e-4: effectively
     ties.
   - The stack's are +1.3 and +2.2.
   - The natural next round: re-score both after the 2027 season. A one-line
     test of home advantage 20 on its own would also be useful, since it is
     the setting that moved in every fold.

## Data and upkeep per step (no daily feeds)

| Step | Inputs | Refresh | Upkeep |
|---|---|---|---|
| Test A | none new (one constant) | none | none |
| 1 pitcher prior | starters' game scores from the last 3 seasons (already in the ledger's inputs) | once per offseason | small function, one cached table |
| 2 settings | existing results | refit once per offseason (about 15 min with the fast engine) | must keep the fast engine in line with the engine |
| 4 runs model | final scores only (already fetched) | none | second rating chain to maintain |
| 5 seed | the last 3 seasons of player lines (Retrosheet or the existing boxscore cache), Chadwick birth dates, 30 roster calls once on opening day | once per season | the largest: Marcel code, roster pull, refit of the seed regression |
| 6 stack | steps 2, 4 and 5 outputs | refit once per offseason | depends on all three upstream steps |

## Terms of use

- **Retrosheet:** credited above, as its notice requires.
- **Chadwick register:** used under ODC-By, credited above.
- **MLB Stats API:** its published terms allow individual, non-commercial,
  non-bulk use. This round added only about 360 roster calls; history came
  from Retrosheet instead of the API.
  - The SB-8/SB-8b cache did hold about 12k API boxscores. Any shipped
    version of the seed should get its history from Retrosheet rather than
    bulk API pulls.
- All raw pulls are in git-ignored `cache/model_upgrade/` folders.

## Look-ahead guards

`tests/testthat/test-model-upgrade-sb8c.R` checks:

- the fast engine matches the production engine;
- engine and runs-model probabilities do not change when a game's own or
  later results are altered;
- the pitcher prior and the Marcel projection read only seasons before S;
- the fold definitions;
- every cached opening roster is dated inside its own season.

Results: 53 expectations pass. The existing carry-over (14), features (10)
and forecast-ledger (78) tests still pass.
