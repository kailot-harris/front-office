# Independent Review: WNBA Team Momentum Beyond Elo (#262)

- **Reviewer:** Independent review on `ee39cbc` (returned `not ready` with 5 remaining items), addressed in this revision:
  1. **Receipt timestamps & wording:** Bound all 4 receipt timestamps from `momentum_measures_holdout_receipt.log` via JSON keys, updated `"scored twice"` to reflect 4 receipt lines / 3 marker commits, and fixed `rules.md` (`"Out-of-sample (LOSO)"`).
  2. **`v1_archive.json` & `ho_verdict`:** Read `holdout_v1` from `momentum_measures_v1_archive.json` and computed `"cannot be told apart (versions disagree)"` programmatically on sign flip.
  3. **`verdict_label()` edge case:** Fixed mixed positive (`"better"` + `"better, by less than the difference that matters"`) and mixed negative cases.
  4. **Renderer & `literals.csv`:** Bound `rules_commit` and receipt timestamps via JSON and checked decimal collisions against all result JSON values outside `settings`/`audit`.
  5. **Look-ahead test:** Added `M8` holdout non-fallback check, `M10_ho` `rmse_diff` check, `after_idx` movement check in `L3`, and `M12` correlated-block vs row CI width check.
