# Study Review: MLB Team Momentum (#156)

- **Skill:** stat-study v1.3
- **Render check:** `tools/momentum_measures_render.R --check` passed with zero unapproved literals and zero JSON null keys.
- **Fabrication guard:** CI's `check_fabrication_idioms.mjs` scans tracked JS/TS/R/Python scripts for synthetic-data idioms; `tools/momentum_measures_render.R --check` verifies `docs/research/momentum_measures_study.md` and `docs/research/momentum_measures_pr_body.md` against `docs/research/momentum_measures_study_results.json`.
- **Banned words:** Zero banned words in rendered outputs.
- **Handcheck:** `docs/research/momentum_measures_handcheck.csv` contains 60 rows (30 fit, 30 holdout) sampled by `automated_script` (`verdict = unverified_by_human`).
