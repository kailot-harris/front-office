# Does an Internal Injury-Absence Signal Improve NBA Game Forecast Calibration and Accuracy? (NBA_analytics#547)

Skill: stat-study v1.2. Source commit: `a8ba35b7`. Scripts: `tools/injury_forecast_signal_phase0.R`, `tools/injury_forecast_signal_study.R`, `tools/injury_forecast_signal_holdout_2027.R`.
Research only: nothing here changes the pipeline or the site.

## Answer

Adding the **8 AM official NBA injury report** (weighted by pre-game player impact) measurably improves NBA game-outcome Brier score, log-loss, and calibration — while replacing that report with the `#518` **Run 3** `glmer` absence model adds virtually zero incremental gain at the game level. Across **2,169** strictly out-of-sample walk-forward games in `2024-25` and `2025-26` (`291` game dates), the 8 AM report cut Brier by **`-0.00178`** (95% date-block bootstrap CI `-0.00367` to `+0.00008`; `-0.00277` when minutes-weighted), whereas Run 3 minus the 8 AM report was **`-0.000044`** (95% CI `-0.000263` to `+0.000173`) and Run 3's residual term was non-significant (`p = 0.495`). On the one-shot **2026-27** holdout (**320** genuine `LOGGED_PREGAME` games across `46` dates, zero tuning), the frozen 8 AM report signal cut Brier by **`-0.00370`** (95% CI `-0.00726` to `-0.00011`) and log-loss by **`-0.00869`** (95% CI `-0.01741` to `-0.00015`) over the point-in-time baseline, and cut Brier by **`-0.00337`** (`0.22712` → `0.22376`) and improved calibration slope (`0.722` → `0.811`) on top of the live weekly-logged production forecast. **Verdict: Report-only signal — do not wire the Run 3 `glmer` model into production; prioritize timely game-day official injury-report ingestion (#515).**

## Question

- **Question:** Does adding an internal, pre-tip team-level expected-absence impact signal from `#518` (Run 3) improve Brier score, log-loss, and calibration over the production NBA game-forecasting baseline?
- **Unit of analysis:** Regular-season NBA game (`game_id`).
- **Population:** Regular-season games in completed seasons `2024-25` (`n = 1,231`) and `2025-26` (`n = 1,231`) for walk-forward fitting and evaluation (2-month warm-up in Oct–Nov 2024; 12 expanding test months Dec 2024–Apr 2026, `n = 2,169` scored games), plus the in-progress `2026-27` season (`n = 320` resolved `LOGGED_PREGAME` games, `2026-10-27` to `2026-12-16`) held out untouched and scored once.
- **RNG seed:** `547` (`NBA_analytics#547`).

## Data

- **Team game spine:** `box_scores_cache.rds` (regular-season games only; named All-Star/exhibition teams `EAST`, `WEST`, `Team Chuck`, `Team Shaq`, `Team Stars`, `Team Stripes`, `Team Kenny`, `Team Candace` dropped explicitly; postseason games excluded).
- **Player box scores (pre-game impact):** `player_box_scores_cache.rds` (`2023-24`, `2024-25`), `nba_player_box_2026.rds` (`2025-26`), `nba_player_box_2027.rds` (`2026-27`, loaded only in Phase 2 holdout).
- **Injury reports & Run 3 probabilities:** `_sandbox/injury-study/data/` (`phase4d_run3_narrow_players.csv`, `final_run3_narrow_players.csv`, `absence_table_players.csv`, `phase3b_forecast_reports_players.csv`, `final_forecast_reports_2026_players.csv`) for `2024-26`; `backtest_515/backfill/injuries/*.rds` (`2026-10-19`–`2026-12-13`, official 8 AM reports) and `data/history/injury_history.csv` (`2026-12-14`–`2026-12-16`) for `2026-27`.
- **Live production forecasts (`2026-27`):** `cache/prediction_accuracy_log.csv` (`status == "RESOLVED"`, `log_source == "LOGGED_PREGAME"`). Historical `2024-25` and `2025-26` rows in `prediction_accuracy_log.csv` are `BACKTEST_SEEDED` (hindsight-seeded from end-of-season ratings in `prediction_accuracy_logger.R:660-682`) and were **not** used as a baseline.
- **Coverage:** 100% (`1,231/1,231` in `2024-25`; `1,231/1,231` in `2025-26`) regular-season Run 3 coverage for both teams; `46/46` game dates covered by pre-tip injury snapshots in the `2026-27` holdout.

## Method

- **Point-in-time baseline (`Arm 1`):** Shrunk season-to-date team net margin (`(sum_past_margins + 12 * 0.65 * prior_season_net) / (n_past + 12)`) using strictly games dated `< game_date`, plus `home_b2b`, `away_b2b`, and clamped `rest_diff`.
- **Pre-game player impact:** Reuses `roster_bottom_up_engine.R`'s Box Creation + empirical PM36 weighting (`0.65 * centered_box36 + 0.35 * pm36`), shrunk toward 0 with 300 prior minutes using only games dated `< game_date`, converted to replacement-relative game impact `pmax(0, (bpm36 + 2.0) * (exp_min / 36))` where `exp_min` is the player's mean minutes over their last 20 games `< game_date`. A minutes-only sensitivity arm (`exp_min`) was also evaluated.
- **Injury signals (Away minus Home expected missing impact; positive favors Home):**
  - **Arm 2 (`+ 8 AM report`):** Uses empirical training-fold absence rates by `(in_risk_set, rep_status)` for `Out`, `Doubtful`, `Questionable`, `none`.
  - **Arm 3 (`+ Run 3`):** Identical to Arm 2 for already-Out continuing spells (~24% of player-games), and replaces the risk set (~76%) with Run 3's exact out-of-fold `p_run3`.
  - **Arm 4 (`+ 8 AM report + Run 3 excess`):** Adds `delta_r3_pts - delta_rep_pts` as a separate covariate to test Run 3's incremental slope.
- **Intervals:** 2,000-resample **game-date block bootstrap** (`set.seed(547)`) resampling whole dates so same-night games remain clustered.
- **Holdout (`2026-27`):** Refit frozen `m1_frozen` and `m2_pts_frozen` strictly on `2024-25` & `2025-26` (`beta_rep_pts = 0.04320`), apply once to `2026-27` both on the PIT baseline and as a log-odds offset (`plogis(qlogis(p_prod) + beta_rep_pts * delta_rep_pts)`) on genuine `LOGGED_PREGAME` production forecasts.

## Verification

- **Look-ahead poison tests:** Passed on 20 seeded dates in Phase 1 (`team_pit = TRUE`, `player_impact_pit = TRUE`) and 10 seeded dates in Phase 2 (`2026-27 PIT impact = TRUE`); scrambling all games/box scores on or after `D` left features on `D` byte-for-byte identical.
- **Independent second derivation:** Re-computed headline Brier scores directly from saved CSVs (`injury_forecast_signal_games.csv` and `injury_forecast_signal_holdout_2027.csv`); all matched within `1e-9`.
- **Reconciliation with `#515` backtest:** On the `288` overlapping `2026-27` games, adding the frozen 8 AM report delta to weekly `LOGGED_PREGAME` improved Brier from `0.22762` to `0.22429` (`-0.00333`), vs `backtest_515` Arm A (`0.23047`) and Arm B (`0.23134`).

## Data quality

- Zero duplicate `game_id` rows after regular-season spine deduplication; zero `NA` Run 3 probabilities.
- `BACKTEST_SEEDED` historical rows (`1,315` in `2024-25`, `1,316` in `2025-26`) were identified as hindsight-seeded and excluded from fitting/evaluation.
- In `2026-27`, `66` resolved `LOGGED_PREGAME` games from `2026-10-20` to `2026-10-26` or unmatched IDs fell outside the aligned `320`-game holdout spine (`2026-10-27` to `2026-12-16`); `46/46` aligned game dates had pre-tip injury snapshots.

## Findings

### Phase 1: Walk-Forward (`2024-12` – `2026-04`, `n = 2,169` games, `291` dates)

| Arm | Brier | Log-Loss | Accuracy | AUC | Cal. Slope |
|---|---:|---:|---:|---:|---:|
| Arm 1: PIT baseline | `0.20822` | `0.60367` | `66.85%` | `0.7306` | `1.017` |
| Arm 2: + 8 AM report (impact) | `0.20644` | `0.59959` | `67.54%` | `0.7358` | `1.030` |
| Arm 3: + Run 3 (impact) | `0.20640` | `0.59941` | `67.36%` | `0.7360` | `1.031` |
| Arm 4: + 8 AM report + Run 3 excess | `0.20688` | `0.60062` | `67.45%` | `0.7346` | `1.018` |
| Sensitivity: + 8 AM report (minutes) | `0.20545` | `0.59741` | `68.05%` | `0.7390` | `1.031` |
| Sensitivity: + Run 3 (minutes) | `0.20560` | `0.59767` | `67.64%` | `0.7384` | `1.030` |

- `Arm 2 − Arm 1`: Brier `-0.00178` (`-0.00367` to `+0.00008`), Log-Loss `-0.00408` (`-0.00832` to `+0.00009`).
- `Arm 3 − Arm 2`: Brier `-0.000044` (`-0.000263` to `+0.000173`), Log-Loss `-0.000181` (`-0.000686` to `+0.000318`).
- `Arm 3 (min) − Arm 2 (min)`: Brier `+0.000152` (`-0.000045` to `+0.000339`), Accuracy `-0.41 pp` (`-0.73` to `-0.14 pp`).

### Phase 2: One-Shot `2026-27` Holdout (`2026-10-27` – `2026-12-16`, `n = 320` games, `46` dates)

| Arm | Brier | Log-Loss | Accuracy | AUC | Cal. Slope |
|---|---:|---:|---:|---:|---:|
| PIT baseline (frozen) | `0.21801` | `0.62887` | `64.38%` | `0.7193` | `0.805` |
| PIT + 8 AM report (frozen) | `0.21431` | `0.62017` | `66.56%` | `0.7265` | `0.854` |
| Live `LOGGED_PREGAME` (weekly) | `0.22712` | `0.64826` | `64.38%` | `0.6956` | `0.722` |
| Live `LOGGED_PREGAME` + 8 AM report | `0.22376` | `0.63845` | `65.00%` | `0.7001` | `0.811` |

- `PIT + 8 AM report − PIT baseline`: Brier **`-0.00370`** (`-0.00726` to `-0.00011`), Log-Loss **`-0.00869`** (`-0.01741` to `-0.00015`), Accuracy **`+2.19 pp`**.
- `Prod + 8 AM report − Prod weekly`: Brier **`-0.00337`** (`-0.00757` to `+0.00086`), Log-Loss **`-0.00981`** (`-0.01947` to `+0.00040`), Calibration slope `0.722` → `0.811`.

Game-level CSVs: `docs/research/injury_forecast_signal_games.csv`, `docs/research/injury_forecast_signal_holdout_2027.csv`.

## What could be shown

Nothing new on the site for per-player injury probabilities (per owner privacy guardrail). Recommendation to owner: **do not wire Run 3 `glmer` into production**; instead, capture the confirmed game-day injury-report lift via `#515` (daily game-day forecast logging using the morning injury report) and consider testing a minutes-weighted morning injury adjustment inside `roster_bottom_up_engine.R` once daily logging is active.

## Limits

- `2026-27` live `LOGGED_PREGAME` rows in Oct–Dec 2026 are still weekly Tuesday-logged forecasts (`#515` daily cutover has not happened yet), so part of the `-0.00337` Brier lift on `prod_logged_pregame` reflects fresher game-day injury status relative to Tuesday.
- Postseason games were excluded.
- Run 3 was not re-scored on `2026-27` because Phase 1 already ruled out any incremental game-level lift over the 8 AM report (`-0.000044` Brier, CI centered on zero; `p = 0.495`).

## Not checked

- Hand-checking individual `2026-27` PDF rows beyond the `60/60` hand-check completed in `#518` (and `#515`'s backfill parser check).
- Replacing `roster_bottom_up_engine.R`'s internal injury penalty directly inside the full 4-component ensemble (left for `#515` implementation work).
- Post-`2027-01-01` daily-logged `2026-27` games (not yet played).

## Reproduce

```bash
Rscript tools/injury_forecast_signal_phase0.R
Rscript tools/injury_forecast_signal_study.R
HOLDOUT_2027_OPEN=1 Rscript tools/injury_forecast_signal_holdout_2027.R
```
Set `INJ_FC_N_BOOT=100` for a fast smoke run.
