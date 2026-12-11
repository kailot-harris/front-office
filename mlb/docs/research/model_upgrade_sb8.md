# SB-8: MLB game model upgrade, evaluation before shipping

Issue: MLB-Analytics#218 (brief SB-8, epic front-office#297). Builds on the SB-5
forecast ledger (MLB-Analytics#217). **Research only: nothing in production
changed.** The production Elo, the matchup files and `forecast_ledger.json` are
untouched; the candidate model is opt-in code under `tools/model_upgrade/` and
is not called by the pipeline.

Every number below comes from `tools/model_upgrade/evaluate_model_upgrade.R`
and is stored in `docs/research/model_upgrade_sb8_results.json`.

## 1. Current skill (the SB-5 backfilled ledger, 2026)

| Forecast (2026, all 2,469 games) | Brier | Skill vs coin flip | Skill vs home + record |
|---|---|---|---|
| Production (walk-forward Elo) | 0.2450 | +0.020 | +0.018 |
| Home + record baseline | 0.2495 | +0.002 | 0 |
| Coin flip | 0.2500 | 0 | -0.002 |

Skill = 1 - Brier / Brier of the reference.

- **Regular season (2,429 games):** the model beats `baseline_home_record`:
  Brier 0.2452 vs 0.2498, a difference of 0.0045 (paired SE 0.0014, 3.2 SE).
- **Postseason (40 games):** the model does **not** beat `baseline_home_record`:
  Brier 0.2334 vs 0.2317. Forty games is too few to tell the two apart, but the
  baseline is ahead.

The model's edge is real but small: about 2% of a coin flip's Brier.

## 2. What was tested

Each step adds inputs to the one before. Every step is a logistic regression on
the production Elo's log-odds plus the new inputs (home minus away), fitted only
on earlier seasons:

| Step | Inputs added | Known before first pitch because |
|---|---|---|
| S0 | none (production Elo, recalibrated: intercept + slope) | it is the published forecast |
| S1 | **starting pitcher quality**: the starter's FIP from his earlier starts this season plus last season (weight 0.6), shrunk with 40 IP of league average, times his expected innings (outs per start, shrunk) -> runs saved versus an average starter | the probable starter is announced a day or more ahead |
| S2 | **bullpen rest and workload**: relief pitches thrown on the previous 3 days; relievers who pitched on both of the previous 2 days | only earlier dates |
| S2b | (extra, not in the brief) **bullpen quality**: team relief FIP to date plus last season, shrunk with 60 IP | only earlier dates |
| S3 | **lineup quality and platoon**: mean on-base value (wOBA-style linear weights per PA, to date plus last season, shrunk with 200 PA) of the nine starters, and the number of starters with the platoon edge against the opposing starter's throwing hand (switch hitters always have it) | lineups are posted a few hours before first pitch |
| S4 | all of the above (S3 + bullpen quality) | |

Rules kept: every input for a game on date D uses only games on earlier dates
(both games of a doubleheader see the same pre-game state). The starter and the
lineup are the game's own announced facts. Shrinkage constants were fixed in
advance, not tuned on test seasons. `tests/testthat/test-model-upgrade-features.R`
checks the no-look-ahead property and hand-counted values on a fixture.

**Folds (out of sample by season):** train 2023 -> test 2024; train 2023-24 -> test
2025; train 2023-25 -> test 2026. Regular season only (each test season has
about 2,430 games). "Pooled" is the three test seasons together (7,288 games).
The 2026 postseason (40 games) is scored separately with the models trained on
2023-25.

**Production in each test season:** 2026 uses the published ledger. 2024 and 2025
have no published forecasts, so "production" there is the production engine
(`simulate_elo_walkforward()` from `mlb_elo_engine.R`, run unchanged) on the same
inputs. The candidate models use that engine rerun in every season; it starts
every pitcher at the default rating because no prior-season FanGraphs file is
cached for any season. On 2026 the rerun differs from the ledger by 0.007 in mean
absolute probability.

## 3. Results

Brier (lower is better). Skill vs coin flip and vs `baseline_home_record`.
Calibration: intercept and slope of a logistic fit of the result on the
forecast's log-odds (perfect = 0 and 1), and expected calibration error (ECE,
10 equal-count bins). "Gain" is the paired Brier change against production
and against the previous step, with its standard error; negative is better.

### Pooled test seasons 2024-2026 (7,288 regular-season games)

| Model | Brier | Skill vs coin | Skill vs home + record | Calib. intercept | Calib. slope | ECE | Gain vs production (SE) | Gain vs previous step (SE) |
|---|---|---|---|---|---|---|---|---|
| Coin flip | 0.2500 | 0 | -0.0048 | | | 0.031 | | |
| Home + record | 0.2488 | +0.0048 | 0 | +0.07 | 0.50 | 0.044 | | |
| Production | 0.2451 | +0.0195 | +0.0147 | +0.03 | 0.97 | 0.013 | | |
| S0 recalibrated | 0.2452 | +0.0192 | +0.0144 | +0.03 | 1.01 | 0.013 | +0.00007 (0.00009) | |
| S1 + starter | 0.2449 | +0.0206 | +0.0158 | +0.03 | 1.02 | 0.013 | -0.00028 (0.00018) | -0.00035 (0.00017) |
| S2 + bullpen workload | 0.2449 | +0.0202 | +0.0155 | +0.03 | 1.00 | 0.010 | -0.00020 (0.00019) | +0.00008 (0.00007) |
| S2b + bullpen quality | 0.2443 | +0.0227 | +0.0180 | +0.02 | 1.03 | 0.011 | -0.00081 (0.00034) | -0.00061 (0.00027) vs S2 |
| S3 + lineup / platoon | 0.2444 | +0.0225 | +0.0177 | +0.02 | 1.04 | 0.020 | -0.00075 (0.00033) | -0.00056 (0.00025) vs S2 |
| S4 all inputs | 0.2437 | +0.0251 | +0.0203 | +0.02 | 1.06 | 0.023 | **-0.00140 (0.00044)** | -0.00065 (0.00027) vs S3 |

### Each test season

| Test season | Model | Brier | Skill vs coin | Skill vs home + record | Calib. intercept / slope | ECE | Gain vs production (SE) |
|---|---|---|---|---|---|---|---|
| 2024 | Coin flip | 0.2500 | 0 | -0.0091 | | | |
| 2024 | Home + record | 0.2477 | +0.0090 | 0 | +0.04 / 0.55 | 0.041 | |
| 2024 | Production (engine rerun) | 0.2444 | +0.0224 | +0.0134 | -0.01 / 1.04 | 0.022 | |
| 2024 | S1 + starter | 0.2441 | +0.0237 | +0.0148 | -0.02 / 1.17 | 0.024 | -0.00033 (0.00022) |
| 2024 | S2 + bullpen workload | 0.2441 | +0.0235 | +0.0146 | -0.02 / 1.15 | 0.020 | -0.00028 (0.00028) |
| 2024 | S3 + lineup / platoon | 0.2434 | +0.0265 | +0.0177 | -0.02 / 1.21 | 0.033 | -0.00105 (0.00038) |
| 2024 | S4 all | 0.2426 | +0.0298 | +0.0209 | -0.02 / 1.23 | 0.034 | -0.00186 (0.00058) |
| 2025 | Coin flip | 0.2500 | 0 | -0.0048 | | | |
| 2025 | Home + record | 0.2488 | +0.0048 | 0 | +0.13 / 0.49 | 0.060 | |
| 2025 | Production (engine rerun) | 0.2458 | +0.0169 | +0.0121 | +0.09 / 0.83 | 0.037 | |
| 2025 | S1 + starter | 0.2455 | +0.0178 | +0.0131 | +0.10 / 0.84 | 0.036 | -0.00024 (0.00033) |
| 2025 | S2 + bullpen workload | 0.2458 | +0.0170 | +0.0123 | +0.10 / 0.82 | 0.041 | -0.00003 (0.00035) |
| 2025 | S3 + lineup / platoon | 0.2450 | +0.0200 | +0.0153 | +0.10 / 0.87 | 0.036 | -0.00080 (0.00066) |
| 2025 | S4 all | 0.2444 | +0.0224 | +0.0177 | +0.10 / 0.90 | 0.039 | -0.00138 (0.00082) |
| 2026 | Coin flip | 0.2500 | 0 | -0.0006 | | | |
| 2026 | Home + record | 0.2498 | +0.0006 | 0 | +0.04 / 0.45 | 0.040 | |
| 2026 | Production (ledger) | 0.2452 | +0.0191 | +0.0185 | +0.01 / 1.03 | 0.022 | |
| 2026 | S1 + starter | 0.2450 | +0.0202 | +0.0196 | -0.01 / 1.09 | 0.024 | -0.00026 (0.00037) |
| 2026 | S2 + bullpen workload | 0.2449 | +0.0203 | +0.0196 | -0.01 / 1.09 | 0.021 | -0.00028 (0.00038) |
| 2026 | S3 + lineup / platoon | 0.2448 | +0.0208 | +0.0202 | -0.01 / 1.11 | 0.023 | -0.00042 (0.00063) |
| 2026 | S4 all | 0.2442 | +0.0230 | +0.0224 | -0.01 / 1.09 | 0.025 | -0.00097 (0.00084) |

### 2026 postseason (40 games; too few to judge)

| Model | Brier | Skill vs coin | Skill vs home + record |
|---|---|---|---|
| Home + record | 0.2317 | +0.073 | 0 |
| Production | 0.2334 | +0.067 | -0.007 |
| S1 | 0.2367 | +0.053 | -0.022 |
| S3 | 0.2399 | +0.040 | -0.036 |
| S4 | 0.2409 | +0.036 | -0.040 |

Every candidate is worse than production here, and none beats the baseline.

### Calibration, 2026 regular season (deciles of each forecast)

| Production: mean forecast | Home win rate | n | S4: mean forecast | Home win rate | n |
|---|---|---|---|---|---|
| 0.414 | 0.426 | 244 | 0.412 | 0.395 | 243 |
| 0.464 | 0.450 | 242 | 0.461 | 0.461 | 243 |
| 0.488 | 0.465 | 243 | 0.487 | 0.510 | 243 |
| 0.505 | 0.498 | 243 | 0.506 | 0.481 | 243 |
| 0.519 | 0.520 | 244 | 0.523 | 0.486 | 243 |
| 0.531 | 0.584 | 243 | 0.539 | 0.603 | 242 |
| 0.544 | 0.564 | 241 | 0.554 | 0.580 | 243 |
| 0.562 | 0.607 | 244 | 0.572 | 0.560 | 243 |
| 0.585 | 0.537 | 242 | 0.595 | 0.560 | 243 |
| 0.635 | 0.634 | 243 | 0.642 | 0.650 | 243 |

Both are reasonably calibrated; neither stands out.

### What each input did (coefficients, 2026 fold, trained on 2023-25)

- **Starter quality** helps a little, consistently: +0.021 log-odds per run saved
  (SE 0.007). It adds to the production engine's own starter term. Pooled gain
  0.00035 Brier vs S0 (2.1 SE).
- **Bullpen rest/workload adds nothing.** Recent relief pitches: +0.001 per 100
  pitches (SE 0.036); tired relievers: +0.014 (SE 0.023). Both are noise, and the
  pooled gain is +0.00008 (slightly worse).
- **Bullpen quality** (extra) helps: +0.029 per run of relief FIP (SE 0.007);
  pooled gain 0.0006 (2.3 SE).
- **Lineup quality** helps: +0.98 per 0.1 wOBA-style points (SE 0.23); pooled
  gain 0.0006 with platoon (2.2 SE). **Platoon advantage adds nothing:** -0.011
  per batter (SE 0.010), the wrong sign.
- As lineup and bullpen quality come in, the weight on the Elo log-odds falls
  (0.94 to 0.38). These inputs mostly bring in team strength that the
  production Elo lacks early in a season, because it restarts every team at
  1500 each year.

## 4. Data: does it exist?

| Input | In the repo before SB-8? | Used here |
|---|---|---|
| Probable/actual starter and his game lines | Yes for 2024 and 2026 (`cache/ratings/pitcher_starts_<S>.rds`, from the schedule's probablePitcher hydrate); not 2023/2025 | Fetched for 2023-2026 from the MLB Stats API boxscores (first pitcher = starter); 100% of games covered |
| Bullpen appearances, pitch counts | **No usable data.** `cache/specialty/bullpen_appearances_2026.rds` holds 2024 dates and batter names; `bullpen_fatigue_daily_2026.rds` holds placeholder relievers ("reliever_108_1"); 2024's file has 161 rows | Fetched: every pitcher appearance with pitch count, 2023-2026 |
| Lineups and batter lines | No | Fetched: the nine starters per team per game, with their game lines, 2023-2026; 100% coverage |
| Bat side / throwing hand | No | Fetched (`/people`) |
| Lineups before first pitch, live | Not ingested | The schedule endpoint's `hydrate=lineups` returns posted lineups (checked on a 2026 game); not tested live |

`tools/model_upgrade/fetch_game_inputs.R <season>` writes these to
`cache/model_upgrade/` (git-ignored; about 10 minutes per season, about 2,470
API calls). The per-team-per-game table
`cache/model_upgrade/team_game_inputs_<S>.rds` (starter, starter FIP and
expected innings, bullpen pitches 1 and 3 days, tired arms, bullpen FIP,
lineup quality, platoon count) is the shape the planned Rotation & Bullpen page
(front-office#290) can reuse.

Two inputs use what happened, standing in for what was announced: the starter
is the pitcher who actually started (almost always the announced probable
starter), and the lineup is the one that actually started (the posted lineup,
except for late scratches). A live forecast would read the probable pitcher and
the posted lineup instead.

## 5. Recommendation: do not ship yet

1. **The gain is real but small.** The best candidate (S4, all inputs) improves
   Brier by 0.0014 pooled over three seasons (3.2 SE): skill against a coin flip
   rises from about 0.020 to 0.025. On 2026 alone the gain is 0.0010 (1.2 SE),
   which cannot be told apart from noise. It would not change the scoreboard's
   story: the MLB model would still be about 2-3% better than a coin flip.
2. **Two of the three inputs the brief named add little or nothing.** Starter
   quality gives a small, consistent gain. Bullpen rest/workload and platoon
   splits do nothing. Most of S4's gain comes from lineup and bullpen *quality*:
   team strength, not game-day context.
3. **The postseason gets worse** (40 games, 0.2334 to 0.2409), the one place the
   baseline already beats production.
4. **Shipping needs new live plumbing.** Production ingests none of this: it
   would need daily probable pitchers, relief pitch counts and posted lineups.
   Waiting for lineups moves each forecast to a few hours before first pitch,
   which changes when genuine ledger rows can be written (the 36-hour horizon in
   `docs/contracts/forecast_ledger.md`).

If the owner wants a cheaper upgrade first: S1 (starter quality on top of
production) needs only probable starters, which the engine already reads, and
gains 0.0003 Brier pooled. The larger finding is that the production Elo restarts
every team at 1500 each season, so team-strength inputs help. Carrying ratings
over between seasons, or seeding them from preseason projections, was **not
tested** here and is the obvious next experiment.

## 6. Reproduce

```sh
# from the worktree root; writes only cache/model_upgrade/ (git-ignored)
for s in 2023 2024 2025 2026; do Rscript --vanilla tools/model_upgrade/fetch_game_inputs.R $s; done
Rscript --vanilla tools/model_upgrade/evaluate_model_upgrade.R   # about 2 minutes
Rscript --vanilla -e 'testthat::test_file("tests/testthat/test-model-upgrade-features.R")'
```

The evaluation writes `docs/research/model_upgrade_sb8_results.json` and
`cache/model_upgrade/team_game_inputs_<S>.rds`. It reads the published ledger
and does not write it. Boxscores were fetched on 2026-12-08. Later fetches give
the same numbers unless MLB revises a boxscore.

## 7. Not done

- No production change, ledger change or schema change (by design; owner decides).
- Elo carryover / preseason seeding not tested (outside the brief's three inputs).
- Postseason judged on 40 games only; 2023-25 postseasons were not scored.
- Lineup and probable-starter availability before first pitch is assumed, not
  checked against historical announcement times.
- Training seasons use the engine rerun without the prior-season pitcher seed
  (no `fg_pitchers_prior_<S>.rds` in any cache).

## 8. Follow-up: rating carry-over (SB-8b, #219)

The owner chose not to ship SB-8 and asked for one more test: carrying team
ratings over between seasons instead of restarting every team at 1500. That
evaluation is in `docs/research/model_upgrade_sb8b.md`. In short, keeping half
of last season's rating gap improves the regular-season Brier score by 0.0015
over 2024-26 (95% interval 0.0008 to 0.0022), with no new data. Most of the gain
is in March-May.
