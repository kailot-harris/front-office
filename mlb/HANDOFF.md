
## 2026-12-23 — #156 MLB Team Momentum Study (stat-study v1.3)
- **Branch:** `research/156-momentum-study` (unmerged PR)
- **Verdict:** **Do not rank** — across 67 momentum features screened via LOSO (2015–2025) and scored once on the 2026 holdout, no feature met the `win10_beyond_elo` threshold (`0.015`) or survived Benjamini-Hochberg FDR (`q < 0.05`).
- **Artifacts:** `R/momentum_measures.R`, `tools/momentum_measures_study.R`, `tools/momentum_measures_render.R`, `tests/testthat/test-momentum-measures-lookahead.R`, and `docs/research/momentum_measures_*`.

### 2026-12-23 (v2 owner-approved rerun)
- Fixed PR #325 review blockers (B1–B8 + Should-Fixes): unified 2012–2026 `compute_mlb_elo()` path, `game_pk = 824912` deduplication, `PIT201609290` tie `0.5`, out-of-sample LOSO block-permutation baseline, `digits = NA` JSON, co-primary `rd10_beyond_elo`, Recipe 4 `detectable_size_mse`, truthful Recipe 5 `momentum_measures_handcheck.csv`, and full `writeup-template.md` headings.
- **Verdict:** **cannot be told apart** (`Do not rank`).

### 2026-12-24 (v3 owner-approved rerun)
- Fixed all 5 remaining blockers: 2025->2026 Elo carryover across all 30 canonical franchises, zero personal paths, 18/18 look-ahead & mutation assertions, Recipe 3 holdout/cleanliness guards, Recipe 4 `detectable_size_mse`, and §11 `"cannot be told apart (checks disagree)"`.
- **Verdict:** **cannot be told apart (checks disagree)** (`Do not rank`).
