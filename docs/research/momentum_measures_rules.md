# Study Rules: WNBA Team Momentum Beyond Elo (kailot-harris/WNBA_analytics#262)

Skill: stat-study v1.3.
Issue / RNG seed: `262`.
Base: `main`.

## Question
Does a WNBA team's recent momentum predict how it plays over its next 5 games beyond team strength (Elo) alone?

## Unit and Population
- **Unit:** Team-game (after a team's `k`-th game of the season, `k >= 10`, with at least 10 teams active on that date for cross-team z-scoring).
- **Population:** WNBA regular-season games (`season_type == 2`) from `data/box_scores_cache.rds`.
  - **Fit seasons:** 2019, 2021, 2022, 2023, 2024, 2025 (2020 Bradenton bubble dropped by default; sensitivity run includes 2020).
  - **Excluded games:** Commissioner's Cup finals (`401353913`, `401430112`, `401507376`, `401677672`, `401736430`, `401857321` per `docs/research/home_advantage_study.md`).
  - **Holdout season:** 2026 regular season, scored ONCE after frozen settings and fit results are committed.
- **Expansion & Franchise Keys:** Expansion teams (e.g., Golden State Valkyries 2025, any 2026 expansion teams) start at initial Elo `1500` with no prior-season carryover; returning franchises carry over `0.75 * (elo - 1500) + 1500` across seasons.

## Comparisons
- **Primary (`net5_beyond_elo`):** Out-of-sample (LOSO) RMSE reduction (and MAE / R^2) on opponent-adjusted net margin over the next 5 games, adding momentum features (14 stat series x 11 forward-only measures, windows `short = 5`, `long = 10`; single-feature BH-FDR screening and nested 2x2 ridge combination) to a baseline of pregame Elo + season-to-date net rating.
- **Secondary:**
  1. `net1_beyond_elo`: Next-game opponent-adjusted margin beyond Elo.
  2. `next_game_win`: Next-game win probability (logistic model), scored by log-loss, Brier score, and ROC-AUC.
- **Smallest difference that matters:** `0.50` points per game over the next 5 games (~3.5% of `WNBA_MARGIN_SIGMA = 14.0`), and `0.002` log-loss for next-game win.

## Blocks and Checks
- **Blocks (2,000-resample block bootstrap):** `team_season` and `team_week`.
- **Checks:**
  - `with_2020`: sensitivity run including 2020 Bradenton bubble.
  - `leave_each_season_out`: dropping each fit season in turn.
  - `permutation_oos`: 200 out-of-sample permutations within date, `p = (sum(perm >= obs) + 1) / (N + 1)`.
  - `selection_stability`: fraction of LOSO folds selecting each top feature.

## Scores Already Known
Nothing was seen.

## Data Present
- `data/box_scores_cache.rds`: `221650` bytes, MD5 `82AA324563683E2494E4DFC32C15B305`.

## Rehearsal
Synthetic data in `tests/test_momentum_measures_lookahead.R`, excluded from fit and holdout.

## Amendment 1 (2026-12-25)
- **What changed:** Fixed C1 (latest-state-on-or-before-`game_date` cross-team z-scoring and dropping NA rows instead of silent fallback to `pred_base`), C3 (inner LOSO CV over `MM_RIDGE_ALPHAS` on the top-4 training-fold features), C5 (refitted permutation baseline), and excluded 2020 from the default Elo chain. Clarified that the ridge model uses the top-4 individual features with inner LOSO CV rather than a 2x2 grid.
- **What had been seen:** v1 fit (`n = 2391`, `rmse_diff = 0.0031`, `perm_p = 0.00995`) and v1 2026 holdout (`n = 585`, baseline RMSE `6.4554`, ridge RMSE `6.4615`, `rmse_diff = -0.0061`). v2 produced `perm_p = 1.0` on fit and `rmse_diff = 0.0572` (`n = 438`) on 2026.

## Amendment 2 (2026-12-26)
- **What changed:** Fixed permutation baseline (`R/momentum_measures.R`) to compare refitted `pr_p` against the permuted fold's `pb_p` (and re-run feature selection inside each permutation), yielding `perm_p = 0.0796` on fit (`n = 1655`, `rmse_diff = 0.0040`).
- **What had been seen:** v1 and v2 fit and 2026 holdout results. Because 2026 flipped sign from v1 (`-0.0061`) to v2/v3 (`+0.0572`), 2026 is reported as `"cannot be told apart (versions disagree)"`, the study's verdict rests on 2019, 2021-2025 LOSO (`"cannot be told apart"`), and the clean holdout test waits for 2027.
