# NBA combined-score weights study (issue #252, Part 2)

Research only. This study changes no production code, no `config.R` setting, and no published data. Script: `tools/combined_weights_study.R` (fixed seed `20261129`, `N_BOOT = 2000`, not wired into `run_full_pipeline.R` or `build_momentum_dataset.R`). Results: `docs/research/combined_weights_study_results.json`. `source_commit_sha` (`8ca07e0060b5ecac88855bed849bac36aa8ec5b1`) is the base commit the study ran from; the script itself lands in this PR. Runtime: `0.66` minutes.

## Short answer

- **The weight surface is completely flat:** On the primary target (`net10_beyond_elo`), **all `231` of `231` grid points** (`0.05`-step simplex over `form`, `trend`, and `elo` change) lie inside the 95% team-season block-bootstrap interval of the best held-out weighting at every board window (`5`, `10`, and `18`). The largest held-out $R^2$ gain beyond Elo is `0.00247` (`~0.25%` of variance).
- **Best held-out vs. current (`0.78 / 0.11 / 0.11`):** No window's best held-out weighting beats the current rescaled weights with a 95% interval above zero (`+0.00034 [-0.00003, +0.00069]` at `w = 5`, `+0.00011 [-0.00058, +0.00075]` at `w = 10`, `+0.00086 [-0.00102, +0.00296]` at `w = 18`).
- **Nested check (weights chosen on training seasons only, scored on held-out season):** Fitting weights on training seasons does not beat the current weights (`+0.00015 [-0.00036, +0.00062]` at `w = 5`, `-0.00125 [-0.00204, -0.00042]` at `w = 10`, `-0.00041 [-0.00209, +0.00140]` at `w = 18`).
- **Separate vs. shared weights:** On the `9,811` common rows where all three windows are ranked, separate per-window weights (`0.00196` mean $R^2$ gain) do not measurably beat one shared weighting (`0.75 / 0.05 / 0.20`, `0.00153`; difference `+0.00044 [-0.00007, +0.00098]`; nested difference `+0.00069 [-0.00002, +0.00142]`).
- **Residual component:** `residual` (`LOGGED_PREGAME` actual minus pregame model margin) exists only for `2026-27`, so it cannot be fitted on `2019-20` to `2025-26` and is not estimated here.

## 1. Design and inputs

- **Windows:** `5`, `10`, and `18` (`MOMENTUM_WINDOWS`, keeping `ROLLING_WINDOW_SIZE = 18` and `OFFSEASON_METHOD = "reset"`).
- **Seasons:** `2019-20` through `2025-26` (`7` seasons held out in turn under LOSO; `210` team-season blocks). `2018-19` seeds `R/elo.R` carry-over only; `2026-27` is excluded as partial.
- **Components & grid:** `form` (`adj_form`), `trend` (`net_change`), and `elo` (`elo_change_window`), date-indexed cross-team z-scored among ranked teams (`BOARD_MIN_Z_TEAMS = 10`), evaluated on a `0.05`-step simplex grid (`231` weightings) alongside the current weights rescaled to three components (`0.7 / 0.1 / 0.1` -> `0.78 / 0.11 / 0.11`).
- **Targets:**
  - **Primary (`net10_beyond_elo`):** Mean of `(margin - elo_exp_margin)` over the next 10 regular-season games (`k + 1 .. k + 10`), matching `#245` (`tools/momentum_measures_study.R`).
  - **Secondary (`next1_beyond_elo`):** Next-game margin beyond Elo (`k + 1`), matching Part 1.
- **Baseline & bootstrap:** Each fold fits `y ~ 1 + elo_c + snet + combined_score` on training seasons (`6` of `7`) and scores the held-out season (`2,000` team-season block-bootstrap draws).

## 2. Primary target results (`net10_beyond_elo`)

### Table 1. Best held-out weighting (NFL board rule) vs. current (`0.78 / 0.11 / 0.11`)

| Window | Rows | Current $R^2$ gain | Best held-out weights (`form / trend / elo`) | Best $R^2$ gain | Best minus current [95% CI] | Grid points in best 95% CI |
|---|---|---|---|---|---|---|
| 5 | 12,559 | 0.00212 | 0.90 / 0.10 / 0.00 | 0.00247 | +0.00034 [-0.00003, +0.00069] | 231 / 231 |
| 10 | 11,497 | 0.00161 | 1.00 / 0.00 / 0.00 | 0.00172 | +0.00011 [-0.00058, +0.00075] | 231 / 231 |
| 18 | 9,811 | 0.00134 | 0.40 / 0.00 / 0.60 | 0.00220 | +0.00086 [-0.00102, +0.00296] | 231 / 231 |

### Table 2. Nested check (weights chosen on training seasons, scored on held-out season)

| Window | Rows | Current $R^2$ gain | Nested $R^2$ gain | Nested minus current [95% CI] |
|---|---|---|---|---|
| 5 | 12,559 | 0.00212 | 0.00227 | +0.00015 [-0.00036, +0.00062] |
| 10 | 11,497 | 0.00161 | 0.00036 | -0.00125 [-0.00204, -0.00042] |
| 18 | 9,811 | 0.00134 | 0.00093 | -0.00041 [-0.00209, +0.00140] |

**Separate vs. shared (`net10_beyond_elo`, `9,811` common rows):** Best shared weighting is `0.75 / 0.05 / 0.20` (`0.00153` mean $R^2$ gain across `5`, `10`, `18`), compared with `0.00196` for separate per-window bests (`+0.00044 [-0.00007, +0.00098]`). Nested shared (`0.00013`) vs. nested separate (`0.00083`) differs by `+0.00069 [-0.00002, +0.00142]`. Separate weights per window do not measurably beat one shared set.

## 3. Secondary target results (`next1_beyond_elo`)

| Window | Rows | Current $R^2$ gain | Best held-out (`form / trend / elo`) | Best $R^2$ gain | Best minus current [95% CI] | Grid in best CI | Nested $R^2$ gain | Nested minus current [95% CI] |
|---|---|---|---|---|---|---|---|---|
| 5 | 14,449 | 0.00008 | 0.00 / 1.00 / 0.00 | 0.00025 | +0.00017 [-0.00007, +0.00042] | 231 / 231 | 0.00025 | +0.00017 [-0.00007, +0.00042] |
| 10 | 13,387 | 0.00088 | 0.50 / 0.50 / 0.00 | 0.00106 | +0.00018 [-0.00010, +0.00045] | 95 / 231 | 0.00084 | -0.00004 [-0.00034, +0.00024] |
| 18 | 11,701 | 0.00044 | 0.00 / 0.80 / 0.20 | 0.00060 | +0.00015 [-0.00017, +0.00049] | 231 / 231 | 0.00034 | -0.00010 [-0.00043, +0.00024] |

On `11,701` common rows for `next1_beyond_elo`, shared best (`0.05 / 0.95 / 0.00`, `0.00060`) vs. separate best (`0.00062`) differs by `+0.00001 [-0.00006, +0.00009]` (nested `-0.00007 [-0.00013, +0.00000]`).

## 4. Recommendation (for owner decision; nothing adopted in this PR)

- **Surface flatness:** All `231/231` grid weightings sit inside the best weighting's 95% interval at every window on `net10_beyond_elo`, with total $R^2$ gain beyond Elo at or below `0.0025`.
- **What each rule would adopt:**
  - **NFL board's best-held-out rule (`net10_beyond_elo`):** One shared weighting of **`0.75 / 0.05 / 0.20`** (`form / trend / elo`), or per-window `0.90/0.10/0.00`, `1.00/0.00/0.00`, `0.40/0.00/0.60`—though none beats `0.78 / 0.11 / 0.11` with a 95% CI above zero.
  - **Nested / null-gain rule (`#245`):** Keep **`0.78 / 0.11 / 0.11`** (the current `0.7 / 0.1 / 0.1 / 0.1` rescaled), since out-of-sample weight selection fails to improve on it (and degrades `w = 10` by `-0.00125`).
- **Residual question for owner decision:** Because `residual` exists only in `2026-27` and cannot be fitted on `2019-20` to `2025-26`, should its weight be **kept at `0.1`** (`0.7 / 0.1 / 0.1 / 0.1`) or **set to `0`** (as the NFL board did)?
- **Next step:** Moving the chosen weights into `config.R` and surfacing them in the methods panel belongs to a separate PR after the owner decides.
