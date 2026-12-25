## Summary
Research study for `kailot-harris/MLB-Analytics#156` (stat-study v1.3, seed `156`): does an MLB team's recent momentum predict its next ten games beyond team strength alone?

- **Verdict:** **cannot be told apart (checks disagree)**
- **Fit (2015-2025, 44112 team-games):** 0 of 67 features passed FDR. Top feature `elo__impulse` changed `win10_beyond_elo` RMSE by +0.00020 (MSE diff +0.000059, 95% team-season CI [-0.000009, +0.000118] across 330 blocks; permutation p = 0.005). Co-primary `rd10_beyond_elo` RMSE diff: +0.00157.
- **Holdout (2026, 4288 team-games, owner-approved rerun):** `win10_beyond_elo` RMSE diff +0.00091 (MSE diff +0.000270, 95% team-season CI [+0.000050, +0.000468] across 30 blocks). Co-primary `rd10_beyond_elo` RMSE diff: +0.00173.

## Artifacts
- Study write-up: `docs/research/momentum_measures_study.md`
- Rules & frozen spec: `docs/research/momentum_measures_rules.md`, `docs/research/momentum_measures_rules.json`, `docs/research/momentum_measures_frozen.json`
- Results & tables: `docs/research/momentum_measures_study_results.json`, `docs/research/momentum_measures_screening.csv`, `docs/research/momentum_measures_handcheck.csv`
- Review & look-ahead test: `docs/research/momentum_measures_review.md`, `tests/testthat/test-momentum-measures-lookahead.R`
