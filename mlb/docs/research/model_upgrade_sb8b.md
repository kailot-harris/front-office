# SB-8b: carrying MLB team ratings over between seasons

Brief: kailot-harris/MLB-Analytics#219 (part of front-office#297; follows SB-8,
`docs/research/model_upgrade_sb8.md`). Research only: nothing in production, its
defaults or the published `forecast_ledger.json` changed. Every figure below is
in `docs/research/model_upgrade_sb8b_results.json`, written by
`tools/model_upgrade/evaluate_carryover.R`.

**Short answer.** Starting each team at half of last season's distance from
average (Test A, kept fraction 0.5) improves the regular-season Brier score by
0.0015 over 2024-26 (95% interval 0.0008 to 0.0022), and every season improves.
Almost all of the gain is in March-May, as expected. Adding starting-pitcher
quality (Test B) adds very little on top. Test A meets the ship rule on the
regular season, with one caveat: on 2026 alone its interval just reaches zero.
The owner decides.

## 1. Production today, each season (regular season)

Brier skill score = 1 - Brier(model) / Brier(reference). Positive = better than
the reference.

| Season | Games | Production Brier | Skill vs coin flip | Skill vs home + record | Production - home + record (95% interval) |
|---|---|---|---|---|---|
| 2024 | 2,429 | 0.2444 | +0.0224 | +0.0134 | -0.0033 (-0.0064 to -0.0004) |
| 2025 | 2,430 | 0.2458 | +0.0169 | +0.0121 | -0.0030 (-0.0060 to -0.0000) |
| 2026 | 2,429 | 0.2452 | +0.0191 | +0.0185 | -0.0046 (-0.0076 to -0.0018) |
| 2024-26 | 7,288 | 0.2451 | +0.0195 | +0.0147 | -0.0037 (-0.0053 to -0.0019) |

Production beats `baseline_home_record` in every regular season; 2025 is the
narrowest (its interval only just excludes zero). It does **not** beat the
baseline in the postseason: the baseline is ahead in 2025 (47 games) and 2026
(40 games), and level pooled over 2024-26 (130 games, +0.0002, interval
-0.0038 to +0.0040). "Production" is the published ledger for 2026 and the
production engine rerun on the same data for 2024-25 (no ledger exists for
them), as in SB-8.

## 2. What was tested

- **Test A, rating carry-over.** The production engine, unchanged except that
  each team starts the season at `1500 + kept x (last season's final rating -
  league mean)`. Grid: kept = 0 (today), 0.25, 0.5, 0.75. Seasons chain: each
  season starts from the previous season's final ratings under the same kept
  value. **2023's prior:** the 2022 season was run through the engine from 1500
  (a burn-in season, fetched with the same research script) and supplies the
  final ratings 2023 starts from. 2022 is never scored.
- **Choosing kept, earlier seasons only.** For 2024 the choice uses 2023; for
  2025, 2023-24; for 2026, 2023-25. kept = 0.5 won every time.

  | Season (regular-season Brier) | kept 0 | 0.25 | 0.5 | 0.75 |
  |---|---|---|---|---|
  | 2023 (used for the 2024 choice) | 0.24438 | 0.24353 | **0.24321** | 0.24342 |
  | 2024 | 0.24441 | 0.24338 | 0.24281 | 0.24287 |
  | 2025 | 0.24578 | 0.24466 | 0.24393 | 0.24377 |
  | 2026 | 0.24530 | 0.24452 | 0.24412 | 0.24427 |

  (Rows 2024-26 are shown for transparency; each season's own row was not used
  to choose its value.)
- **Test B, carry-over + starting pitcher quality.** A logistic regression on
  Test A's log-odds plus the home-minus-away starter quality input from SB-8
  (runs above average per 9, regressed). No bullpen or lineup inputs. Fitted
  on earlier seasons only.
- **S1 (reference).** SB-8's production + starter quality, refitted here, so
  Test B can be read against it.
- **Postseason.** The ledger forecasts postseason games from end-of-regular-season
  ratings plus the home edge (`projection_source = "current_elo"`). Test A uses
  the same formula on its own end-of-season ratings. Test B and S1 apply their
  regular-season fits to those log-odds plus the starter input.
- **Uncertainty.** 95% intervals are game-level bootstrap percentiles (2,000
  resamples, seed 219) of the paired Brier difference against production.

### Starters: actual, not announced, so Test B is an upper bound

No historical record of the announced probable starters exists:

- The MLB Stats API's `probablePitcher` for past games equals the actual starter in
  70 of 72 team-games checked. The only mismatch was a game whose listed and
  actual starters both differ. This shows the field is updated after the fact,
  not archived as announced.
- The repo's `cache/ratings/pitcher_starts_2024.rds` and `_2026.rds` were both
  written in one batch on Oct 17-18, after each regular season. They are
  backfills, not pre-game snapshots.

Test B therefore uses the pitcher who actually started, and its gain is an
**upper bound**. (Production's own pitcher adjustment also reads the actual
starter, so this applies to the production rerun too.)

## 3. Results

Negative change = lower Brier = better than production. Intervals are 95%.

### Regular season, each test season and pooled

| Scope | Model | Brier | Skill vs coin | Skill vs home + record | Calib. intercept / slope | ECE | Change vs production (95% interval) |
|---|---|---|---|---|---|---|---|
| 2024 | Production | 0.2444 | +0.0224 | +0.0134 | -0.01 / 1.04 | 0.022 | |
| | Test A | 0.2428 | +0.0288 | +0.0199 | -0.01 / 0.95 | 0.022 | -0.0016 (-0.0029 to -0.0003) |
| | Test B (upper bound) | 0.2426 | +0.0295 | +0.0207 | -0.01 / 1.13 | 0.039 | -0.0018 (-0.0028 to -0.0007) |
| 2025 | Production | 0.2458 | +0.0169 | +0.0121 | +0.09 / 0.83 | 0.037 | |
| | Test A | 0.2439 | +0.0243 | +0.0196 | +0.09 / 0.84 | 0.034 | -0.0019 (-0.0031 to -0.0006) |
| | Test B (upper bound) | 0.2437 | +0.0251 | +0.0204 | +0.09 / 0.92 | 0.030 | -0.0021 (-0.0031 to -0.0010) |
| 2026 | Production | 0.2452 | +0.0191 | +0.0185 | +0.01 / 1.03 | 0.022 | |
| | Test A | 0.2441 | +0.0235 | +0.0229 | +0.02 / 0.97 | 0.030 | -0.0011 (-0.0024 to +0.0002) |
| | Test B (upper bound) | 0.2440 | +0.0242 | +0.0236 | -0.01 / 1.07 | 0.030 | -0.0013 (-0.0025 to -0.0001) |
| 2024-26 | Coin flip | 0.2500 | 0 | -0.0048 | | | |
| | Home + record | 0.2488 | +0.0048 | 0 | +0.07 / 0.50 | 0.044 | |
| | Production | 0.2451 | +0.0195 | +0.0147 | +0.03 / 0.97 | 0.013 | |
| | Test A | 0.2436 | +0.0255 | +0.0208 | +0.04 / 0.92 | 0.020 | **-0.0015 (-0.0022 to -0.0008)** |
| | Test B (upper bound) | 0.2434 | +0.0263 | +0.0216 | +0.02 / 1.03 | 0.013 | -0.0017 (-0.0023 to -0.0011) |
| | S1 (SB-8 reference) | 0.2449 | +0.0206 | +0.0158 | +0.03 / 1.02 | 0.013 | -0.0003 (-0.0006 to +0.0001) |

### By part of the season, 2024-26 pooled

| Split | Games | Model | Brier | Skill vs coin | Skill vs home + record | Calib. slope | Change vs production (95% interval) |
|---|---|---|---|---|---|---|---|
| March-May | 2,617 | Production | 0.2463 | +0.0150 | +0.0165 | 1.21 | |
| | | Test A | 0.2428 | +0.0289 | +0.0304 | 1.15 | **-0.0035 (-0.0051 to -0.0018)** |
| | | Test B | 0.2430 | +0.0278 | +0.0294 | 1.26 | -0.0032 (-0.0046 to -0.0017) |
| June onward | 4,671 | Production | 0.2445 | +0.0220 | +0.0137 | 0.92 | |
| | | Test A | 0.2441 | +0.0237 | +0.0154 | 0.84 | -0.0004 (-0.0011 to +0.0002) |
| | | Test B | 0.2437 | +0.0254 | +0.0171 | 0.95 | -0.0009 (-0.0014 to -0.0003) |
| Postseason | 130 | Production | 0.2423 | +0.0308 | -0.0007 | 3.96 | |
| | | Test A | 0.2421 | +0.0316 | +0.0002 | 2.88 | -0.0002 (-0.0021 to +0.0018) |
| | | Test B | 0.2429 | +0.0283 | -0.0033 | 2.99 | +0.0006 (-0.0027 to +0.0039) |

Test A's March-May gain by season: 2024 -0.0033 (-0.0063 to -0.0003), 2025
-0.0053 (-0.0080 to -0.0025), 2026 -0.0018 (-0.0047 to +0.0009). June onward
it is -0.0007, +0.0000 and -0.0007: nothing. Carry-over does what it should.
It fixes the early weeks, when every team is otherwise rated 1500. By midsummer
the in-season results have caught up.

Postseason by season (Test A vs production): 2024 +0.0004, 2025 -0.0010, 2026
-0.0000; all intervals span roughly ±0.004. The postseason is too small to judge
in either direction; it does not get worse under Test A.

### Calibration

Test A is slightly over-confident from June onward (slope 0.84 against
production's 0.92). Pooled ECE rises from 0.013 to 0.020. It is well calibrated
in March-May. Test B's refit absorbs this (pooled slope 1.03, ECE 0.013). A
one-parameter rescaling of Test A, fitted on earlier seasons, would probably do
the same; it was not tested, to keep Test A a pure carry-over.

### What starter quality adds (Test B over Test A)

About 0.0002 Brier pooled, all of it from June onward. The starter coefficient
is about 0.009-0.016 per run above average per 9 (SE 0.007-0.012), and the
weight on the Elo log-odds is 0.81-0.83 across folds. This is the same small
gain SB-8 found for S1 (0.0003), and it is an upper bound because it uses actual
starters. It needs a new input the production engine does not compute.

## 4. Recommendation

The rule from the brief: ship if the gain over production is clearly above noise
across 2024-26 and no single season gets worse.

- **Test A (carry-over, kept = 0.5): meets the rule on the regular season.**
  - Pooled gain is 0.0015 Brier. The 95% interval is 0.0008 to 0.0022, and
    all 2,000 bootstrap resamples favour Test A.
  - Every season improves: 2024 -0.0016, 2025 -0.0019, 2026 -0.0011.
  - The caveat is 2026 alone, whose interval (-0.0024 to +0.0002) just
    reaches zero; 95% of its resamples favour Test A.
  - The postseason does not get worse.
  - It uses no new data: last season's final ratings are already in the engine's output.
  - Skill against the coin flip rises from about 0.020 to 0.026. Skill against
    home + record rises from 0.015 to 0.021.
  - If shipped, the change is one start-of-season line in
    `simulate_elo_walkforward()` plus storing the prior season's final ratings.
    It applies from the 2027 season. Existing ledger rows stay as written, since
    the ledger is append-only.
- **Test B (carry-over + starter quality): not worth it now.**
  - It is +0.0002 over Test A and an upper bound.
  - It needs a new starter-quality input.
  - Its postseason point estimate is worse.
- **Otherwise:** if the owner wants a cleaner margin on 2026 alone before
  changing the model, show MLB as-is on the scoreboard. Production already beats
  both baselines in every regular season.

The owner decides. Nothing in production has changed.

## 5. Reproduce

```sh
# from the worktree root; writes only cache/model_upgrade/ (git-ignored)
Rscript --vanilla tools/model_upgrade/fetch_game_inputs.R 2022   # burn-in season, about 25 minutes
# 2023-2026 inputs and team_game_inputs_<S>.rds as in SB-8 (model_upgrade_sb8.md section 6)
Rscript --vanilla tools/model_upgrade/evaluate_carryover.R       # about 4 minutes
Rscript --vanilla -e 'testthat::test_file("tests/testthat/test-model-upgrade-carryover.R")'
```

`tools/model_upgrade/carryover.R` loads the engine's functions from the
unmodified `mlb_elo_engine.R` and inserts one statement that sets start-of-season
ratings. With no start ratings, the script checks that it reproduces the
production engine exactly on every season.

## 6. Not done

- No production, ledger or schema change (by design).
- No historical announced probable starters exist (see section 2). Test B is an
  upper bound, and so is the starter part of production itself.
- Grid only (0, 0.25, 0.5, 0.75). A finer grid or a different regression target
  (for example, a preseason projection) was not tried.
- No recalibration of Test A (see Calibration).
- Pitchers start at the default rating in every season. No prior-season
  FanGraphs file is cached for the research seasons. The 2026 ledger has that
  seed, which is why "production" and "production rerun" differ slightly in
  2026 (0.2452 vs 0.2453).
- Postseason: 130 games over three seasons, too few to tell models apart.

> Follow-up: [SB-8c](model_upgrade_sb8c.md) retests kept 0.5 walk-forward over 2018-2026 and tries five further upgrades.
