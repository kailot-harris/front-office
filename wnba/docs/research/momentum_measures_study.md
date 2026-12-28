# Does WNBA Team Momentum Predict the Next 5 Games Beyond Elo? (kailot-harris/WNBA_analytics#262)

Skill: stat-study v1.3. Source commit: `7d88523`. Rules commit: `a6357e5`. Script: `tools/momentum_measures_study.R`.
Base: `main`.
Rules: `docs/research/momentum_measures_rules.md` / `_rules.json`; Amendment 1 (disclosed second look on 2026 after C1/C3/C5 fixes; verdict rests on 2019, 2021-2025 LOSO; clean test waits for 2027).
Research only: nothing here changes the pipeline or the site.

## Answer
In the fit seasons (2019, 2021-2025, 1655 evaluated team-games; 736 of 2391 rows are left out by the 10-game warmup and waiting for 10 teams with prior states, so this result covers **mid and late season only**), adding recent team momentum measures to pregame Elo and season-to-date net rating **cannot be told apart** from the baseline: baseline RMSE was 5.9646 points per game vs. 5.9606 with the nested ridge momentum model (difference 0.0040, 95% CI -0.0619 to 0.0623 across 73 `team_season` blocks; -0.0404 to 0.0478 across 744 `team_week` blocks; detectable size 0.0621). The fit interval tops out at 0.0623 against the `0.50` smallest difference that matters, so a meaningful gain is ruled out for this model form, with 0 of 154 single features passing Benjamini-Hochberg FDR. Since 2026 had already been scored once in v1, the study's verdict rests on 2019, 2021-2025 LOSO (**do not rank** or wire momentum features into the forecast); as a disclosed second look after fixing cross-team z-scoring and inner CV, 2026 (438 evaluated of 585 rows, 147 left out by warmup) also **cannot be told apart (versions disagree)** (v2 diff 0.0572, 95% CI -0.1143 to 0.2447 across 15 `team_season` blocks [optimistic, under 30]; -0.0317 to 0.1496 across 189 `team_week` blocks; detectable size 0.1795), and the clean holdout test waits for 2027.

## Question
- Does a WNBA team's recent momentum predict how it plays over its next 5 games beyond team strength (Elo) alone?
- Unit: team-game (after a team's 10th game of the season, with at least 10 teams active on or before that date).
- Population: WNBA regular-season games (`season_type == 2`), fit seasons 2019, 2021-2025 (2020 Bradenton bubble dropped by default), holdout season 2026, excluding Commissioner's Cup finals.
- Primary comparison: LOSO RMSE reduction on opponent-adjusted net margin over the next 5 games (`net5_beyond_elo`) beyond pregame Elo + season-to-date net rating.
- Secondary comparisons: next-game opponent-adjusted margin beyond Elo (`net1_beyond_elo`) and next-game win (`next_game_win`, log-loss, Brier, ROC-AUC).
- Smallest difference that matters: `0.50` points per game over the next 5 games (~3.5% of `WNBA_MARGIN_SIGMA`), and `0.002` log-loss for next-game win.
- Block choices: `team_season` and `team_week` (2000 resamples).
- Checks: `with_2020` sensitivity, `leave_each_season_out`, `permutation_oos` (200 runs), and `selection_stability`.
- Rehearsal: synthetic data in `tests/test_momentum_measures_lookahead.R`.

## Data
- Source: `data/box_scores_cache.rds` (size 221650 bytes, MD5 `82aa324563683e2494e4dfc32c15b305`), read-only, nothing downloaded.
- Seasons: 2019-2025 fit (2020 Bradenton bubble dropped by default from Elo chain; sensitivity run with 2020 included: 1745 team-games), 2026 disclosed second look.
- Expansion teams (e.g., Golden State Valkyries 2025, 2026 expansion teams) start at Elo 1500; returning franchises carry over 75% toward 1500.
- Commissioner's Cup finals (2021-2026) excluded per `docs/research/home_advantage_study.md`.

## Method
- 14 stat series x 11 forward-only momentum measures (windows `short = 5`, `long = 10`, `min_games = 10`, `min_z_teams = 10`), computed strictly from games `1..k` and cross-team z-scored on date `d` using each team's latest state on or before `d`.
- Single-feature LOSO screening with block-bootstrap Benjamini-Hochberg FDR, plus top-four ridge with inner LOSO CV over `MM_RIDGE_ALPHAS`.
- Holdout stage: `momentum_measures_frozen.json` is the frozen v1 snapshot (kept unchanged per Recipe 3 non-overwrite rule; v2/v3 tuned `MM_RIDGE_ALPHAS`). Receipts in `docs/research/momentum_measures_holdout_receipt.log`: (1) `2026-12-25T15:20:13Z | commit=b5cbef8... | stage=holdout | status=started`; (2) `2026-12-25T20:44:24Z | commit=860ae67... | stage=holdout | second_look=TRUE | status=started`; (3) `2026-12-25T20:44:31Z | commit=f3306ce... | stage=holdout | second_look=TRUE | status=started`; (4) `2026-12-26T00:26:09Z | commit=7d88523... | stage=holdout | second_look=TRUE | status=started`. Run logged to `docs/research/momentum_measures_holdout_run.log`; scoring marker `docs/research/momentum_measures_holdout_scoring` committed before scoring 2026.

## Verification
- Second derivation: `tools/momentum_measures_rederive.R` recomputes `n_eval`, `rmse_base`, `rmse_ridge`, and `rmse_diff` directly from `docs/research/momentum_measures_events.csv` without calling any computing function from `R/momentum_measures.R`.
- Hand-check record: `docs/research/momentum_measures_handcheck.csv` (30 fit + 30 holdout rows, labelled `automated_check`).
- Look-ahead test: `tests/test_momentum_measures_lookahead.R` (all 14 series non-NA/varying, L1-L6 guards, negative control, holdout path) — `PASS`.
- Render check: `Rscript tools/momentum_measures_render.R --check` passes.
- Fabrication guard: CI `check_fabrication_idioms.mjs` scanned `64` R files across 4 sports (`0` violations), and none of this study's 4 R files (`R/momentum_measures.R`, `tools/momentum_measures_study.R`, `tools/momentum_measures_render.R`, `tests/test_momentum_measures_lookahead.R`) were scanned by it; `check_r_offline_imports.mjs` scanned `166` R files (`0` violations).
- Independent review: `docs/research/momentum_measures_review.md`.

## Data quality
Per-season regular-season row counts from `data/box_scores_cache.rds` **before** the Commissioner's Cup finals were removed (0 duplicate `(game_id, team_id)`, 0 missing scores, 0 missing box-score fields):
- 2019: 408 regular-season rows (0 Cup finals dropped)
- 2020: 264 regular-season rows (0 Cup finals dropped; dropped from default fit)
- 2021: 386 regular-season rows (2 Cup finals rows dropped)
- 2022: 434 regular-season rows (2 Cup finals rows dropped)
- 2023: 482 regular-season rows (2 Cup finals rows dropped)
- 2024: 482 regular-season rows (2 Cup finals rows dropped)
- 2025: 574 regular-season rows (2 Cup finals rows dropped)
- 2026: 662 regular-season rows (2 Cup finals rows dropped)

## Findings
- **Primary (Fit, 2019, 2021-2025, n = 1655):** Baseline RMSE 5.9646, Ridge RMSE 5.9606, diff 0.0040 (95% CI -0.0619 to 0.0623; 73 `team_season` blocks; -0.0404 to 0.0478; 744 `team_week` blocks). Detectable size: 0.0621. Permutation p = 0.0796. Verdict: **cannot be told apart**.
- **Sensitivity (with 2020, n = 1745):** RMSE diff 0.0061.
- **Disclosed Second Look (2026, v2 n = 438 vs. v1 n = 585):** v2 Baseline RMSE 6.3587, Ridge RMSE 6.3015, diff 0.0572 (95% CI -0.1143 to 0.2447; 15 `team_season` blocks [optimistic interval: 15 blocks]; -0.0317 to 0.1496; 189 `team_week` blocks). Detectable size: 0.1795. Verdict: **cannot be told apart (versions disagree)**. (v1 prior to C1/C3/C5 fixes: Baseline 6.4554, Ridge 6.4615, diff -0.0061.)
- **Secondary (Holdout, 2026):** `net1_beyond_elo` (n = 645) baseline RMSE 13.0449; `next_game_win` (n = 645) baseline log-loss 0.6045, Brier 0.2077, AUC 0.7392.
- Event list: `docs/research/momentum_measures_events.csv`.

## What could be shown
Nothing: momentum features do not improve on pregame Elo + season-to-date net rating, and the recommendation is **do not rank** or add momentum features to the forecast.

## Limits
- 2026 has 4 receipt lines / 3 marker commits (v1 and disclosed second look v2/v3); the clean holdout test waits for 2027.
- 2026 has 15 `team_season` blocks (< 30, so that interval is labelled optimistic; `team_week` has 189 blocks).
- The two teams in one game are mirror images and are resampled as separate blocks.
- `data/box_scores_cache.rds` does not record neutral-site flags or intra-game injury/lineup changes.

## Not checked
- `momentum_measures_handcheck.csv` rows were checked via `automated_check` rather than manual box-score reading.
- `momentum_measures_review.md` is an automated self-review.

## Reproduce
`Rscript tools/momentum_measures_study.R --stage=fit` (and `--stage=holdout --allow-second-look` for the disclosed second look); `MM_N_BOOT=100 MM_N_PERM=20` for a smoke run.
