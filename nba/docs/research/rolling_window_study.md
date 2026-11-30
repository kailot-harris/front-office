# NBA rolling-window study (issue #252, Part 1)

Research only. This study changes no production code, no `config.R` setting, and no published data. Script: `tools/rolling_window_study.R` (fixed seed `20261129`, `N_BOOT = 2000`, not wired into `run_full_pipeline.R` or `build_momentum_dataset.R`). Results: `docs/research/rolling_window_study_results.json`. `source_commit_sha` (`cbf9798954820e35e7a638be1bdd1fad7a63906e`) is the base commit the study ran from; the script itself lands in this PR. Runtime: `17.32` minutes.

## Short answer

- **Replication arm (Arm A, literal rerun of `rolling-window-expt`):** On `2026` (`1,307` test games, trained on `2019`–`2025` with `8,892` games, `2027` excluded as partial), the literal Rmd pipeline selects **`k = 17`** (`ROC-AUC = 0.6781 [0.6476, 0.7067]`, accuracy `0.6442`, kappa `0.2666`), not `18`. Every window from `6` to `25` except `9` lies inside `k = 17`'s 95% bootstrap interval, so **a single test season cannot distinguish `18` from nearby windows**.
- **Stronger arm (Arm B, LOSO `2020`–`2026`, `build_momentum_dataset.R` form measure `adj_net`):**
  - Beyond Elo, the best window explains about **0.5% of margin variance** (`R^2 = 0.0056`). Form adds little once Elo is known, and for wins it adds nothing measurable.
  - On **raw targets**, longer windows score higher up to `k = 25`. Under the shortest-window-inside-best-95%-CI rule, `margin_raw` selects **`13`** (`reset`) / **`15`** (`mean_regress`, `decay`), `win_raw_auc` selects **`14`** (all three methods), and `win_raw_logloss` selects **`12`** (`reset`) / **`13`** (`mean_regress`, `decay`).
  - **Beyond Elo (`margin_beyond_elo`):** peaks at **`k = 10`** under all three methods (`reset`: `R^2 = 0.00560 [0.00275, 0.00824]`), with the 95% CI strictly above zero; the shortest-window rule selects **`k = 4`** (`0.00325`).
  - **Beyond Elo (`win_beyond_elo`):** peaks at `k = 20` (`logloss_gain = 0.00070 [-0.00034, 0.00174]` under `reset`), but **no window's 95% interval excludes zero**, so **no window adds to Elo on win; no selection**.
- **Season boundaries (`OFFSEASON_METHOD`):** Carrying prior-season games (`mean_regress` or `decay`) scores all `3,780` team-games in games `1`–`18` (and all `16,584` whole-season team-games), whereas `reset` leaves `1,104` (`k = 5`), `2,178` (`k = 10`), `3,888` (`k = 18`), and `222` (`std`) team-games unscored across the whole season (the `108` extra rows at `k = 18` beyond games `1`–`18` and `12` extra rows at `std` beyond the `210` game-1 rows are later games with missing `adj_net` inputs—e.g., neutral-site games where `fatigue_drag` is `NA`—each of which leaves its window blank). On the rows `reset` leaves unscored, neither `mean_regress` nor `decay` beats zero beyond Elo (`-0.00431` and `-0.00696` at `k = 5`; `+0.00111` and `-0.00069` at `k = 18`). **`reset` remains the recommended method.**
- **Recommendation (no `config.R` changes in this PR):** Keep **`OFFSEASON_METHOD = "reset"`** and recommend board windows **`5 / 10 / 14`**:
  - **Short (`5`):** `margin_beyond_elo` selects **`4`** (`0.00325`, inside `10`'s 95% CI `[0.00275, 0.00824]`); keeping **`5`** (`0.00295`, also inside `[0.00275, 0.00824]` under `reset`) leaves no reason to change it.
  - **Medium (`10`):** `margin_beyond_elo` peaks at **`10`** (`0.00560 [0.00275, 0.00824]`). Keep **`10`**.
  - **Long (`14`):** `win_raw_auc` selects **`14`** (`0.68397`, inside `25`'s 95% CI `[0.68343, 0.71557]` under `reset`; `margin_raw` selects `13` and `win_raw_logloss` selects `12`). `18` (`0.69251` on `win_raw_auc`) is not measurably better than `14`, so changing `18` to `14` is optional; the follow-up PR decides.

## 1. Data, `season_type`, and shared definitions

- **Source cache:** `box_scores_cache.rds` (`20,480` rows in `2019`–`2026`; `572` rows in `2027` excluded because `2027` is an in-progress partial season).
- **`season_type` parity with `build_momentum_dataset.R`:**
  - **Arm A (literal replication)** keeps the original Rmd's `season_type` handling literally (all `season_type`s `2`, `3`, and `5` in `box_scores_cache.rds`).
  - **Arm B (stronger arm)** scores **regular-season (`season_type == 2`) games only** (`16,584` team-games across `2020`–`2026`, `210` team-season blocks), matching `build_momentum_dataset.R` (`team_box_from_player_box(..., season_types = 2L)`). Elo (`R/elo.R`: `elo_run_games()`, `elo_carry_over()`, `ELO_K = 20`, `ELO_HOME_ADV = 100`, `ELO_MEAN = 1500`, `ELO_CARRY = 0.75`, `ELO_POINTS_PER_MARGIN_POINT = 28`) runs across all completed games (`season_type %in% c(2, 3, 5)`), matching `build_momentum_dataset.R`'s prior-season Elo seeding, using pre-game ratings only.
  - Exhibition/All-Star teams outside the 30 NBA franchises are excluded in Arm B. One row in `2019`–`2026` with `NA` `total_turnovers` falls back to `turnovers`.
- **Form measure:** Arm B uses the exact Momentum Board form measure (`adj_net`) by sourcing `build_momentum_dataset.R` (`NBA_SKIP_STAGE_AUTORUN=1`) and calling `build_team_game_panel()`, `attach_schedule_context()`, and `attach_elo()` directly. An opponent-adjusted point margin (`adj_margin`) is included as a comparison feature.
- **Season-boundary methods:**
  - `reset`: windows start fresh each season; teams with fewer than `k` games that season (or any missing input in the last `k` games) are `NA`.
  - `mean_regress`: carried prior-season games are pulled `50%` toward their own season's league average per boundary crossed (`avg + 0.5^d * (val - avg)`).
  - `decay`: carried prior-season games keep their value with weight `0.5^d` (`d` seasons back).
  - `std`: season-to-date mean of earlier games this season (`reset` leaves game 1 `NA`; `mean_regress`/`decay` seed game 1 from the full prior season).

## 2. Arm A: Replication of `rolling-window-expt`

**Literal run vs. additions:** The `literal` variant runs the exact `rolling-window-expt` pipeline from `NBA_Analysis_Project - Original -no Llm.Rmd` (`k = 3..25`, `ranger` with `trees = 300`, `season < 2026` train [`8,892` games], `season == 2026` test [`1,307` games; `2027` excluded as partial], `slider::slide_dbl(..., .before = k, .after = -1)` across seasons). Fixed per-window seeds (`STUDY_SEED + 100 * variant + k`) and 2,000-draw game-bootstrap 95% ROC-AUC intervals are **additions** to the Rmd; `reset`, `mean_regress`, and `decay` are **extra comparison rows**, not part of the literal replication.

| Variant | Best `k` | ROC-AUC [95% CI] | Accuracy | Kappa | Train games | Test games | Windows inside best 95% CI |
|---|---|---|---|---|---|---|---|
| `literal` (Rmd replication) | 17 | 0.6781 [0.6476, 0.7067] | 0.6442 | 0.2666 | 8,892 | 1,307 | 6,7,8,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25 |
| `reset` (extra) | 14 | 0.6720 [0.6396, 0.7049] | 0.6242 | 0.2225 | 7,387 | 1,091 | 6–25 |
| `mean_regress` (extra) | 16 | 0.6801 [0.6517, 0.7083] | 0.6430 | 0.2608 | 8,892 | 1,308 | 6,8,9,11–25 |
| `decay` (extra) | 24 | 0.6780 [0.6495, 0.7083] | 0.6431 | 0.2602 | 8,892 | 1,300 | 6,7,8,10–25 |

## 3. Arm B: Stronger version (LOSO `2020`–`2026`, `adj_form`)

### Selections (shortest window inside best 95% team-season block-bootstrap CI)

| Method | Target | Best `w` | Best score [95% CI] | Chosen `w` | Chosen score |
|---|---|---|---|---|---|
| `reset` | `margin_raw` ($R^2$) | 25 | 0.17513 [0.15694, 0.19103] | 13 | 0.15837 |
| `reset` | `margin_beyond_elo` ($R^2$) | 10 | 0.00560 [0.00275, 0.00824] | 4 | 0.00325 |
| `reset` | `win_raw_auc` | 25 | 0.69963 [0.68343, 0.71557] | 14 | 0.68397 |
| `reset` | `win_raw_logloss` | 25 | 0.62516 [0.61499, 0.63509] | 12 | 0.63480 |
| `reset` | `win_beyond_elo_logloss_gain` | 20 | 0.00070 [-0.00034, 0.00174] | — (no selection; CI includes 0) | — |
| `mean_regress` | `margin_raw` ($R^2$) | 25 | 0.17022 [0.15336, 0.18509] | 15 | 0.15559 |
| `mean_regress` | `margin_beyond_elo` ($R^2$) | 10 | 0.00456 [0.00198, 0.00682] | 4 | 0.00279 |
| `mean_regress` | `win_raw_auc` | 25 | 0.69535 [0.68030, 0.70935] | 14 | 0.68101 |
| `mean_regress` | `win_beyond_elo_logloss_gain` | 20 | 0.00108 [-0.00004, 0.00224] | — (no selection; CI includes 0) | — |
| `decay` | `margin_raw` ($R^2$) | 25 | 0.16927 [0.15176, 0.18452] | 15 | 0.15421 |
| `decay` | `margin_beyond_elo` ($R^2$) | 10 | 0.00418 [0.00172, 0.00642] | 4 | 0.00263 |
| `decay` | `win_raw_auc` | 25 | 0.69543 [0.68047, 0.70923] | 14 | 0.68112 |
| `decay` | `win_beyond_elo_logloss_gain` | 20 | 0.00096 [-0.00008, 0.00204] | — (no selection; CI includes 0) | — |

On the `reset_same_rows` control (`11,206` team-games where both teams have `>= 25` prior regular-season games, so all three methods coincide): `margin_raw` peaks at `std` (`0.17589`, chosen `16`), `win_raw_auc` peaks at `std` (`0.70082`, chosen `15`), and `margin_beyond_elo` peaks at `20` (`0.00408 [0.00099, 0.00683]`, chosen `3`).

### Early-season carry-over comparison (whole-season rows `reset` leaves unscored, `margin_beyond_elo`)

`3,780` counts team-games in games `1`–`18` only (`210` team-seasons × `18` games). The whole-season unscored counts under `reset` also include later games where missing inputs (`NA` `adj_net`, e.g., neutral-site games with `NA` `fatigue_drag`) leave the trailing `k`-game window blank (`108` extra rows at `k = 18`; `12` extra rows at `std` beyond the `210` game-1 rows).

| Window | Method | Whole-season rows unscored under `reset` | Games `1`–`18` unscored under `reset` (of `3,780`) | $R^2$ beyond Elo [95% CI] |
|---|---|---|---|---|
| 5 | `mean_regress` | 1,104 | 1,104 | -0.00431 [-0.01031, -0.00067] |
| 5 | `decay` | 1,104 | 1,104 | -0.00696 [-0.01424, -0.00191] |
| 10 | `mean_regress` | 2,178 | 2,178 | -0.00207 [-0.00745, +0.00206] |
| 10 | `decay` | 2,178 | 2,178 | -0.00467 [-0.01163, +0.00093] |
| 18 | `mean_regress` | 3,888 | 3,780 | +0.00111 [-0.00261, +0.00407] |
| 18 | `decay` | 3,888 | 3,780 | -0.00069 [-0.00521, +0.00310] |
| `std` | `mean_regress` | 222 | 210 (game 1) | -0.01427 [-0.04270, -0.00037] |
| `std` | `decay` | 222 | 210 (game 1) | -0.01848 [-0.04777, -0.00229] |

## 4. Recommendation

- **`OFFSEASON_METHOD`:** Keep **`reset`**. Carrying prior-season games across the boundary (`mean_regress` or `decay`) produces negative or zero-straddling $R^2$ beyond Elo on the rows `reset` leaves `NA`, while Elo (`R/elo.R`, `ELO_CARRY = 0.75`) already carries team strength across seasons.
- **Board windows (`5 / 10 / 14`):**
  - **Short (`5`):** `margin_beyond_elo` selects `4` (`0.00325`); keep **`5`** (`0.00295`, already inside `10`'s 95% interval `[0.00275, 0.00824]` under `reset`), so there is no reason to change it.
  - **Medium (`10`):** `margin_beyond_elo` peaks at **`10`** (`0.00560 [0.00275, 0.00824]`). Keep **`10`**.
  - **Long (`14`):** `win_raw_auc` selects **`14`** (`0.68397`, inside `25`'s 95% interval `[0.68343, 0.71557]`); `margin_raw` selects `13` (`0.15837`) and `win_raw_logloss` selects `12` (`0.63480`). `18` (`0.69251` on `win_raw_auc`) is not measurably better than `14`, so changing `18` to `14` is optional; the follow-up PR decides.
