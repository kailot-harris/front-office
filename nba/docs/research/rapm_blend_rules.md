# Rules: Blend 2026-27 RAPM into the ensemble gradually (NBA_analytics#261)

Skill: stat-study v1.3. Issue: 261. Seed: 261. Base: `main`.

- **Question:** Does gradually blending this season's possession data into last season's player RAPM ratings improve 2026-27 NBA game forecasts over using last season's ratings alone?
- **Unit:** Game.
- **Population:** 2026-27 NBA regular-season games with pre-game logged forecasts in `cache/prediction_accuracy_log.rds`.
- **Primary comparison:** Walk-forward prior-informed ridge RAPM (shrunk toward 2025-26 prior with `RAPM_LAMBDA = 3000`, preserving the sum-to-zero gauge constraint, rookies shrunk toward 0) vs baseline 2025-26 RAPM on 2026-27 log-loss and Brier score.
- **Secondary comparisons:**
  1. Walk-forward season-share mix (`s * current + (1 - s) * prior`) vs baseline 2025-26 RAPM.
  2. Re-check the 25% ensemble weight with the winning RAPM variant.
- **Smallest difference that matters:** `0.002` log-loss (`0.001` Brier) — smaller differences are below practical forecast impact over ~260 in-season games.
- **Blocks:** `week_block` (ISO week of `game_date`, 2000 block-bootstrap resamples).
- **Checks:** `repro_logged_comp_rapm`, `gauge_constraint`, `lookahead_guard`, `second_derivation`.
- **Known scores:** 2026-27 resolved outcomes exist on disk in `cache/prediction_accuracy_log.rds` and were previously used in `#146` (`tools/study_rapm_prior_weight.R`); no 2026-27 outcomes were scored or printed in this session prior to this rules commit.
- **Rehearsal:** Synthetic possession and schedule data in `tests/test_rapm_blend_lookahead.R`, excluded from real fit and holdout.

## Amendment 1 (2026-12-22 20:18)

- **What had been seen:** First-pass results in `docs/research/rapm_blend_study_results.json` (`fa6ad0e19e28790931ec2d40c32284d62792b9a3`): 220 pre-game logged games (6 week blocks), prior-informed ridge log-loss 0.6978 vs baseline 0.7021 (diff -0.0043, 95% CI -0.0101 to 0.0011).
- **What changed (independent review fixes):**
  - **C1:** Fixed defensive sign in `R/rapm_blend.R` to use `+1/+1` design matrix matching `rapm_engine.R` (`beta0_def = -drapm/100`, `drapm = -beta_def * 100`).
  - **C2:** Fixed `map_possessions_to_dates()` to match `nba_possessions_2027.rds` games 1-to-1 against `matchups_schedule_2027.rds` by `(team_pair, team_points_sum)` instead of `game_id` order.
  - **C3:** Replaced placeholder hand-check with real seeded 30-game hand-check against `matchups_schedule_2027.rds` and `prediction_accuracy_log.rds` (`row_id, reader, source, seen, verdict`).
  - **C4:** Strengthened `tests/test_rapm_blend_lookahead.R` with asymmetric mutations, walk-forward loop test, `map_possessions_to_dates()` test, and negative controls.
  - **H1–H6, M1–M4:** Centered `y` on `league_ppp`; matched `season_simulator.R` top-10 rotation-weight team aggregation; implemented uniform `s = n_games / 1230` season-share mix; upgraded `tools/rapm_blend_render.R` to full Recipe 1 (`rapm_blend_literals.csv`, banned words, null-key failure); filtered `count_as_possession` and `points %in% 0:8`; added `detectable_size`, `repro_logged_comp_rapm`, calibration check, and `docs/research/rapm_blend_review.md`.
