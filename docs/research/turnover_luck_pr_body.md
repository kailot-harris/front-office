Part of kailot-harris/NFL_analytics#527.

## What
- **The study** `docs/research/turnover_luck_study.md`: how much of a team's turnover margin carries over, and do forecasts improve with turnover luck taken out? The rules were committed before any score; one amendment came after the review.
- **Code** `R/turnover_luck.R`, `tools/turnover_luck_study.R` (the run), `tools/turnover_luck_check.py` (second derivation), `tools/turnover_luck_near_miss.R` (hand-check draw), `tools/turnover_luck_render.R` and `tests/test_turnover_luck.R`.
- **Results, hand-check and review** beside the write-up, and one row in `docs/research/STUDIES.md`.

**Answer: do not rank teams by turnover margin; very little of it carries over.** 861 team-seasons, 1999 to 2025. The table shows how well odd and even games agree, 8 a half (one is perfect), and how much of the difference between teams chance alone would give.

| Measure | Agreement | Chance share | Verdict |
|---|---|---|---|
| turnover margin per game | 0.16 (0.09 to 0.22; 855 team-season blocks) | 66% (60% to 73%; 861 team-season blocks) | do not rank |
| takeaways per game | 0.15 (0.08 to 0.22; 855 team-season blocks) | 73% (67% to 81%; 861 team-season blocks) | do not rank |
| giveaways per game | 0.12 (0.06 to 0.18; 855 team-season blocks) | 70% (64% to 77%; 861 team-season blocks) | do not rank |
| share of all loose balls recovered | −0.06 (−0.13 to 0.01; 855 team-season blocks) | 97% (89% to 107%; 861 team-season blocks) | do not rank |
| point difference per game (yardstick, not a turnover measure) | 0.54 (0.49 to 0.58; 855 team-season blocks) | 29% (27% to 32%; 861 team-season blocks) | early read |

**Forecasts:** with loose-ball recoveries set to the league rate, Brier goes from 0.22079 to 0.22061 over 5,953 regular-season games. The difference is −0.00017 (−0.00045 to 0.00010; 736 home-club season blocks): cannot be told apart (detectable 0.00033). No version was better than today's forecast. For the ratings half alone, taking out both kinds of turnover is worse, by less than the difference that matters: 0.00203 (0.00056 to 0.00360; 736 home-club season blocks), where 0.0005 matters (the phrase refers to the near end). In 2 more comparisons the checks disagree. Production's constants were set knowing these seasons, so this is not a test on unseen games.

## Why
Turnover margin is quoted as if it were a skill. This says what the site can claim about it, and lists this season's teams beside what the league rate would give, in alphabetical order.

## Checks
- `tests/test_turnover_luck.R`: passed.
- The rebuilt forecasts match the published ones of kailot-harris/NFL_analytics#517 in all 6,232 games.
- `python -I tools/turnover_luck_check.py <export folder>`: every figure it compares agrees; with `--plant` it fails, as it should.
- Hand-check: 0 of 120 plays wrong.
- `Rscript tools/turnover_luck_render.R --check`: passed; it fails on a planted figure and on a planted typed number.
- Independent review: `docs/research/turnover_luck_review.md`.
- Fabrication guard, run locally on a copy of the R files: no violations. This study's files are **not scanned** by it.

- `npm run prepush` with `main` merged in: all passed. Dataset contracts 3071 of 3071, components 752 of 753 (the other one skipped), `tests/test_turnover_luck.R` passed. Only this text and its list of allowed numbers changed after that run.
- Not checked: the live pipeline, the full R suite, the production web build and the Playwright tests were not run.

## Merge danger
**Door:** two-way. A revert removes the added files and one table row.
**Blast radius:** research files only. No pipeline step, scheduled script or page reads them, so the next scheduled run and the published data do not change.

## Worth knowing
- The study read 27 nflverse season files (CC BY 4.0), fetched with the owner's permission. None is committed.
- kailot-harris/NFL_analytics#528 is merged in here, with both rows kept in `STUDIES.md`. The branch of kailot-harris/NFL_analytics#535 adds one too, so its merge will need that file joined by hand.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
