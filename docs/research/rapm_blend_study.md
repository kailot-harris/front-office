# Blend 2026-27 RAPM into the ensemble gradually (NBA_analytics#261)

Skill: stat-study v1.3. Source commit: 04c303a6fc8057c62318cf67b7c024b645576407. Rules commit: d78a1c5f21cec3862557dbd8d2df78709bdfd155. Script: `tools/rapm_blend_study.R`.
Base: `main`.
Rules: `docs/research/rapm_blend_rules.md` / `docs/research/rapm_blend_rules.json` (Amendment 1 recorded).
Research only: nothing here changes `rapm_engine.R`, the pipeline, or any site page.

## Answer

Over 220 pre-game logged 2026-27 games (6 week blocks; interval optimistic under 30 blocks; 0 of 220 neutral-site), walk-forward prior-informed ridge RAPM achieved log-loss 0.7004 versus 0.7021 for last-season-only RAPM, a difference of -0.0017 (95% week-block bootstrap interval -0.0074 to 0.0049; 6 week blocks, optimistic; half-width detectable size 0.0062, 80%-power MDE 0.0088). Verdict: **cannot be told apart**. Correct game picks were 128 of 220 for prior-informed ridge versus 131 of 220 for baseline.

## Question

- **Question:** Does gradually blending this season's possession data into last season's player RAPM ratings improve 2026-27 NBA game forecasts over using last season's ratings alone?
- **Unit:** Game.
- **Population:** 2026-27 NBA regular-season games with pre-game logged forecasts in `cache/prediction_accuracy_log.rds`.
- **Primary comparison:** Prior-informed ridge RAPM (shrunk toward 2025-26 prior with `RAPM_LAMBDA = 3000`, sum-to-zero gauge preserved, rookies shrunk toward 0) vs baseline 2025-26 RAPM.
- **Secondary comparisons:** (1) Season-share mix (`s * current + (1 - s) * prior`, `s = n_games / 1230`) vs baseline; (2) exploratory in-sample re-check of the 25% ensemble weight on the winning variant (`season-share mix`).
- **Smallest difference that matters:** 0.0020 log-loss (0.0010 Brier).
- **Blocks & checks:** `week_block` (ISO week, 2000 block-bootstrap resamples); `repro_logged_comp_rapm`, `gauge_constraint`, `lookahead_guard`, `second_derivation`.
- **Rehearsal:** Synthetic possession and schedule data in `tests/test_rapm_blend_lookahead.R`.

## Data

On-disk caches only (`nba_possessions_2026.rds`, `nba_possessions_2027.rds`, `prediction_accuracy_log.rds`, `rapm_ratings.rds`, `matchups_schedule_2027.rds`, `ensemble_team_ratings.rds`). `nba_possessions_2026.rds` has 278341 raw rows (277377 clean across all prefixes, 244782 `002`-prefix regular-season clean rows across 1400 games). `nba_possessions_2027.rds` has 83453 raw rows (83191 clean across 424 games), mapped 1-to-1 to `matchups_schedule_2027.rds` dates by `(team_pair, team_points_sum)`; 11 completed schedule games were absent from `nba_possessions_2027.rds`. Waterfall in `prediction_accuracy_log.rds`: 481 2026-27 rows -> 434 resolved -> 220 resolved with components and `prediction_timestamp < tip_utc` (220 total rows with components including pending games).

## Method

For each unique game date in 2026-27, `tools/rapm_blend_study.R` filters cleaned `nba_possessions_2027.rds` to possessions strictly before that date, centers `points` on `league_ppp`, fits prior-informed ridge RAPM (`fit_prior_informed_rapm`) and uniform season-share RAPM (`fit_season_share_rapm`, `s = n_games / 1230`) with `RAPM_LAMBDA = 3000`, enforces the sum-to-zero gauge constraint (`check_rapm_blend_gauge`), aggregates team RAPM via `season_simulator.R` top-10 rotation weights, and updates `comp_rapm` by 0.25 times the team-level RAPM differential delta. Uncertainty is quantified via 2000-resample block bootstrap over `week_block` (`seed = 261`).

## Verification

- **Reproduction check:** Max |p_base - logged predicted_home_win_prob| = 0.0003.
- **Second derivation:** `tools/rapm_blend_study.R` re-derives the headline log-loss difference directly from `docs/research/rapm_blend_per_game.csv` without calling `score_predictions` or `block_bootstrap_diff` (verified within 1e-6).
- **Automated check:** `docs/research/rapm_blend_handcheck.csv` (30 seeded random games checked against `matchups_schedule_2027.rds` final scores and `prediction_accuracy_log.rds` pre-game probabilities; 0 of 30 mismatches).
- **Look-ahead & defense-sign test:** `tests/test_rapm_blend_lookahead.R` passes on synthetic data with a planted 2028 season, asymmetric future mutations, scrambled `game_id` date mapping, and defense-sign verification.
- **Render check:** `Rscript tools/rapm_blend_render.R --check` passes.
- **Independent review:** `docs/research/rapm_blend_review.md`.

## Data quality

All 424 possession games mapped 1-to-1 to `matchups_schedule_2027.rds` dates after normalizing 6 team abbreviations (`GS`->`GSW`, `NO`->`NOP`, `NY`->`NYK`, `SA`->`SAS`, `UTAH`->`UTA`, `WSH`->`WAS`). Non-counting possessions and out-of-range points were filtered out.

## Findings

| Variant | Log-loss | Diff vs Baseline (95% CI, 6 week blocks, optimistic) | Brier | Correct |
|---|---|---|---|---|
| Baseline (2025-26 RAPM) | 0.7021 | 0 | 0.2497 | 131 of 220 |
| Prior-informed ridge (primary) | 0.7004 | -0.0017 (-0.0074 to 0.0049) | 0.2488 | 128 of 220 |
| Season-share mix (secondary) | 0.6993 | -0.0028 (-0.0054 to 0.0008) | 0.2491 | 130 of 220 |

Calibration: mean predicted home win probability was 0.5766 (ridge) and 0.5770 (baseline) vs 0.5091 observed. Projection movement: mean |dp| = 0.0187, max |dp| = 0.0726. Exploratory in-sample ensemble weight re-check on `season-share mix` hit the upper grid boundary at 0.45 (log-loss 0.6895). Per-game predictions are saved in `docs/research/rapm_blend_per_game.csv`.

## What could be shown

Nothing is wired into the pipeline or site. Keep the current 2025-26 prior-only RAPM in production until more 2026-27 week blocks accumulate.

## Limits

Only 6 week blocks (220 games) are available so far in 2026-27, making block-bootstrap intervals optimistic and underpowered to separate small improvements from noise. `rapm_ratings.rds` uses current rosters rather than point-in-time historical rosters.

## Not checked

- Manual human reading of the 30-game `rapm_blend_handcheck.csv` sample (automated source check only).
- Fabrication guard scan of the 4 study R files (0 of 4 scanned).
- Live pipeline integration or `rapm_engine.R` runtime performance.
- Postseason games (none in 2026-27 yet).

## Reproduce

```bash
Rscript tests/test_rapm_blend_lookahead.R
Rscript tools/rapm_blend_study.R
Rscript tools/rapm_blend_render.R --check
```
