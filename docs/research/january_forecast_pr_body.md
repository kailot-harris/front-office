Part of kailot-harris/NFL_analytics#535.

## What
- **The study** `docs/research/january_forecast_study.md`: were our pre-game win chances as accurate and well calibrated on past playoff games as on regular-season games? The rules were committed before any range or baseline score was worked out.
- **Code** `R/january_forecast.R`, `tools/january_forecast_study.R` (the run), `tools/january_forecast_check.py` (second derivation), `tools/january_forecast_render.R` and `tests/test_january_forecast.R`.
- **Results, hand-check and review** beside the write-up, and one row in `docs/research/STUDIES.md`.

**Answer: cannot tell.** Lower scores are better. 95% ranges, home-club season blocks.

| Comparison | Playoff games | Regular-season games | Difference | Detectable | Verdict |
|---|---|---|---|---|---|
| Brier (primary) | 0.2227 (265 games) | 0.2208 (5,953 games) | 0.0020 (−0.0142 to 0.0193; 736 home-club season blocks) | 0.0167 | cannot be told apart; too few to judge |

On playoff games the forecast was better than a coin flip: Brier difference −0.0273 (−0.0418 to −0.0117; 187 home-club season blocks). Against giving the home club its usual winning share, or the better seed its usual share, it cannot be told apart (checks disagree; detectable about 0.013 and 0.016).

## Why
The first real playoff forecasts come in January 2027. This says what the site can claim about them: the playoff record as a count, called a backtest, with no comparison with regular-season accuracy.

## Checks
- `cd web && npm run prepush` on the branch with `main` merged in: passed (2026-12-30 20:21 EST, 76 seconds; vitest 3,827 passed, 1 skipped).
- The rebuilt forecasts match the published ones of kailot-harris/NFL_analytics#517 in all 6,232 games.
- `python tools/january_forecast_check.py <export folder>`: every figure it compares agrees; with `--plant` it fails, as it should.
- `Rscript tools/january_forecast_render.R --check`: passed; it fails on a planted figure and on a planted typed number.
- Independent review: `docs/research/january_forecast_review.md`.
- Fabrication guard, run locally on a copy of the R files: no violations. This study's files are **not scanned** by it.

Not checked: the live pipeline, the full R suite, the production web build and the Playwright browser suite were not run. The study was not run again after `main` was merged in.

## Merge danger
**Door:** two-way. A revert removes the added files and one table row.
**Blast radius:** research files only. Nothing is wired into the pipeline, `config.R` or the site.

## Worth knowing
- The study found the three-club tiebreak fault that kailot-harris/NFL_analytics#543 has since fixed. Its figures are from before that fix and are not affected.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
