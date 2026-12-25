# Study Rules: MLB Team Momentum Beyond Team Strength

- **Issue:** `kailot-harris/MLB-Analytics#156`
- **Skill:** `stat-study v1.3`
- **RNG Seed:** `156`
- **Question:** Does an MLB team's recent momentum predict how it plays over its next 10 games beyond team strength alone?
- **Unit:** Team-game (team state after game $k$, predicting games $k+1 \dots k+10$).
- **Population:** MLB regular-season games. Fit seasons: 2015–2025 (with 2012–2014 used to burn in/seed team Elo). Holdout season: 2026 regular season (scored once after all fit choices are committed).

## Primary & Secondary Comparisons
- **Primary (`primary`):**
  1. `win10_beyond_elo`: Mean win share over the team's next 10 games minus the mean Elo-expected win probability for those 10 games, comparing a baseline model (pregame Elo + season-to-date run differential per game) against baseline + momentum features.
  2. `rd10_beyond_elo`: Mean run differential per game over the team's next 10 games minus Elo-expected margin, comparing baseline against baseline + momentum features.
- **Smallest difference that matters (`smallest_difference`):** `0.015` win share (1.5 percentage points over 10 games, ~2.4 wins over 162 games) or `0.15` runs per game.
- **Secondary (`secondary`):**
  - `rd5_beyond_elo`: Same as `rd10_beyond_elo` over the next 5 games.
  - `next_game_win`: Next-game win probability (one row per game), scored by log-loss and ROC-AUC.
  - Rolling 10-game Pythagorean win % (`calc_rolling_pythag` from `tools/gif_rolling_pythag_momentum.R`, exponent 1.83).
  - Starting-pitcher adjustment control in 2026 holdout (`mlb_elo_history.rds` `home_pitcher_adj` / `away_pitcher_adj`).

## Verdicts & Thresholds
- **Rank / show:** Primary out-of-fold improvement exceeds `smallest_difference` with 95% block-bootstrap CI excluding zero across both `team_season` and `series` blocks, survives Benjamini-Hochberg FDR (`q = 0.05`) and permutation baseline, and holds in 2026 holdout.
- **Early read:** Consistent positive signal that falls below `smallest_difference` or is sensitive to 2020/era/holdout.
- **Do not rank:** No reliable improvement beyond team strength (CI includes zero or fails permutation/holdout).

## Blocks & Checks
- **Blocks:**
  - `team_season`: Whole team-season blocks (2,000 bootstrap resamples).
  - `series`: Team-opponent consecutive-game series blocks (2,000 bootstrap resamples).
- **Checks:**
  - Leave-one-season-out (LOSO) over 2015–2025.
  - Sensitivity run without 2020 (60-game shortened season + 7-inning doubleheaders + extra-inning runner).
  - Era breakdown: pre-2020 (2015–2019), 2020–2022, and 2023–2025 (pitch clock, shift limits, larger bases).
  - 200-run within-date permutation baseline.
  - Selection stability across LOSO folds.
  - 2026 holdout scored once after all fit choices are committed.

## Special Cases & Data Notes
- **Franchise identity:** Join on canonical franchise ID (`OAK` -> `ATH` in 2025; `CLE` Indians -> Guardians in 2022).
- **Truncated home margins:** Home teams leading after 8.5 innings do not bat in the bottom of the 9th, and walk-offs end the game; win/loss (`win10_beyond_elo`) is unaffected and is paired with `rd10_beyond_elo`.
- **2026 holdout data:** `mlb_boxscores_2026.rds` contains only 200 rows (100 games), whereas `mlb_schedule_2026.rds` (2,992 rows) and `mlb_elo_history.rds` (2,430 games) cover the full 2026 regular season. Holdout scoring uses schedule/Elo-derived series (Elo, win/loss, run differential, runs scored/allowed, rolling Pythagorean) and documents boxscore-only series as unavailable in 2026.
- **Known scores:** Nothing was seen.
- **Rehearsal:** Synthetic 6-team × 60-game season in `tests/testthat/test-momentum-measures-lookahead.R`, excluded from fit and holdout.

## Amendment 1 (2026-12-23, 08:30)
- **Holdout seen once:** The 2026 holdout was scored once on commit `fedf83e` (`elo__impulse` `win10_beyond_elo` RMSE diff `+0.00020` in fit, `-0.00001` in 2026 holdout; verdict `Do not rank`). With explicit owner approval (2026-12-23), the study is re-run after fixing:
  1. `compute_mlb_elo()` holdout path (running 2012–2026 through the identical `compute_mlb_elo()` pipeline after deduplicating `game_pk = 824912`, instead of feeding `adj_home_elo` + double-counting `+24` HFA);
  2. Personal paths removed from `tools/momentum_measures_study.R` and `momentum_measures_holdout_receipt.log`;
  3. `write_json(..., digits = NA)` to preserve full floating-point precision;
  4. `git status --porcelain` cleanliness guard and `sink()` run log;
  5. Out-of-sample LOSO team-season block-permutation baseline with `(sum(perm >= obs) + 1) / (N + 1)`;
  6. Tie handling (`0.5` in both Elo and `win` for `PIT201609290`).
- **Scope amendment:** Co-primary `rd10_beyond_elo` is reported with full CI, blocks, MSE diff, and 2026 holdout alongside `win10_beyond_elo`, plus leave-each-season-out check, 2020 sensitivity, era breakdown, `rd5_beyond_elo`, and `pythag10`. Nested 3×3 ridge, `next_game_win`, `starting_pitcher_elo_adj_control_2026`, and `selection_stability` are omitted as 0 of 67 features passed Benjamini-Hochberg FDR (`q < 0.05`).

## Amendment 2 (2026-12-23)
- **v3 owner-approved rerun (`MLB_HOLDOUT_RERUN_APPROVED=1`):** Fixed 2026 full-name team mapping in `canonical_mlb_team()` so 2025->2026 Elo carries over across all 30 franchises (asserting 30 distinct teams and 30/30 overlap); removed personal path from `momentum_measures_holdout_receipt.log`; added Recipe 3 `git status --porcelain --ignored=no` and `momentum_measures_holdout_scoring` guards, `type = "message"` in `sink()`, Recipe 4 `detectable_size_mse = max((ci[2] - ci[1]) / 2)` across all block choices, and §11 `"cannot be told apart (checks disagree)"` when `team_season` and `series` CIs disagree on excluding zero.
- **Prior results:** v1 (`fedf83e`): `elo__impulse` `win10_beyond_elo` RMSE diff `+0.00020` fit, `-0.00001` holdout; v2 (`cdc804a`): `elo__impulse` `win10_beyond_elo` RMSE diff `+0.000195` fit, `+0.00045` holdout (`rd10 +0.00176`), verdict `cannot be told apart`; v3 (`49d76ff`): `win10_beyond_elo` RMSE diff `+0.000195` fit, `+0.00091` holdout (`rd10 +0.00173`), verdict `cannot be told apart (checks disagree)`.
