## Summary

Research-only walk-forward backtest for `kailot-harris/NBA_analytics#261`: evaluates whether gradually blending 2026-27 possession data into 2025-26 player RAPM ratings (via prior-informed ridge with `RAPM_LAMBDA = 3000` or uniform season-share mixing) improves 2026-27 NBA game forecasts over last-season-only RAPM.

**Verdict:** **cannot be told apart**. Over 220 pre-game logged games (6 week blocks, optimistic; half-width detectable size 0.0062, 80%-power MDE 0.0088), prior-informed ridge log-loss was 0.7004 vs 0.7021 baseline (diff -0.0017, 95% CI -0.0074 to 0.0049).

## What changed

- `R/rapm_blend.R`: walk-forward prior-informed ridge (`league_ppp`-centered), uniform season-share mix (`s = n_games / 1230`), box-score date mapping, look-ahead guard, and block bootstrap helpers.
- `tests/test_rapm_blend_lookahead.R`: synthetic look-ahead, asymmetric mutation, date-mapping, and defense-sign tests.
- `tools/rapm_blend_study.R`: deterministic study script with `season_simulator.R` top-10 rotation-weight team aggregation and automated 30-game source check.
- `tools/rapm_blend_render.R`: Recipe 1 template renderer with `--check`.
- `docs/research/rapm_blend_*`: rules (with Amendment 1), review summary, results JSON, per-game CSV, hand-check CSV, templates, literals, and rendered write-up.
- `docs/research/STUDIES.md`: updated summary.

## Verification

- `Rscript tests/test_rapm_blend_lookahead.R`: PASS
- `Rscript tools/rapm_blend_study.R`: PASS (220 games, `source_commit=04c303a6fc8057c62318cf67b7c024b645576407`)
- `Rscript tools/rapm_blend_render.R --check`: PASS
- Research-only: nothing is wired into `rapm_engine.R`, pipelines, or any site page.
