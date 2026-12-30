Part of kailot-harris/NFL_analytics#528.

## What
- **The study** `docs/research/garbage_time_study.md`: do our team ratings forecast later games better when plays from lopsided late-game situations are left out or count for less? The rules were committed before any forecast without those plays was built or scored.
- **Code** `R/garbage_time.R`, `tools/garbage_time_study.R` (the run), `tools/garbage_time_check.py` (second derivation), `tools/garbage_time_render.R` and `tests/test_garbage_time.R`.
- **Results, hand-check and review** beside the write-up, and one row in `docs/research/STUDIES.md`.

**Answer: cannot tell, and nothing here supports a change.** 5,953 regular-season games, 2003 to 2025. Lower scores are better. 95% ranges, home-club season blocks.

| Comparison | Every play (today) | Without lopsided late plays | Difference | Detectable | Verdict |
|---|---|---|---|---|---|
| Brier (primary) | 0.22079 | 0.22119 | 0.00041 (0.00000 to 0.00083; 736 home-club season blocks) | 0.00059 | cannot be told apart (checks disagree); too few to judge |

"Lopsided late" is the fourth quarter or overtime, more than 16 points apart. Three other definitions, half weight, offence alone and defence alone also ended "cannot be told apart".

## Why
Garbage time is a common objection to team ratings. This says what the site can claim: the ratings count every play, and a backtest without the lopsided late ones could not be told apart.

## Checks
- `tests/test_garbage_time.R`: passed.
- The rebuilt forecasts match the published ones of kailot-harris/NFL_analytics#517 in all 6,232 games.
- `python tools/garbage_time_check.py <export folder>`: every figure it compares agrees; with `--plant` it fails, as it should.
- `Rscript tools/garbage_time_render.R --check`: passed; it fails on a planted figure and on a planted typed number.
- Independent review: `docs/research/garbage_time_review.md`.
- Fabrication guard, run locally on a copy of the R files: no violations. This study's files are **not scanned** by it.

- `npm run prepush` with `main` merged in: all passed, 111s. Dataset contracts 3071 of 3071, components 752 of 753 (the other one skipped), 247 R files parsed, `tests/test_garbage_time.R` passed.
- Not checked: the live pipeline, the full R suite, the production web build and the Playwright tests were not run.

## Merge danger
**Door:** two-way. A revert removes the added files and one table row.

**Blast radius:** research files only. No pipeline step, scheduled script or page reads them, so the next scheduled run and the published data do not change. kailot-harris/NFL_analytics#527 also adds a row to `docs/research/STUDIES.md` and takes in `main` after this merges.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
