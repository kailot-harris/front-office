Part of kailot-harris/NFL_analytics#536.

## What
- **The study** `docs/research/game_fade_study.md`: how quickly should older games lose weight in the team ratings, and does a rating tuned that way forecast later games better than today's? The rules were committed before any forecast with another fade was built or scored.
- **Code** `R/game_fade.R`, `tools/game_fade_study.R` (the run), `tools/game_fade_check.py` (second derivation), `tools/game_fade_render.R` and `tests/test_game_fade.R`.
- **Results, hand-check and review** beside the write-up, and one row in `docs/research/STUDIES.md`.

**Answer: a longer memory forecast better in the backtest, but by less than the difference that matters. Today's four-game window stays as the no-change default.** 4,673 regular-season games, 2008 to 2025. Lower scores are better. 95% ranges, home-club season blocks.

| Comparison | Last four games (today) | Fade picked on earlier seasons | Difference | Smallest that matters | Verdict |
|---|---|---|---|---|---|
| Brier (primary) | 0.21978 | 0.21820 | −0.00158 (−0.00279 to −0.00040; 576 home-club season blocks) | 0.0005 | better, by less than the difference that matters |

No one rate is settled: the pick moved twice in 18 seasons. A fixed half-life of 8 games is a lead for new seasons. "Full season" (every game of this season alike) against the last four games reads "cannot be told apart (checks disagree); too few to judge" over the regular season (detectable 0.0013 Brier), "cannot be told apart; too few to judge" late in it (0.0027) and "cannot be told apart (checks disagree); too few to judge" in the postseason (0.0084).

## Why
The four-game window was a starting placeholder and was never tuned. This says what is known about it, and what the site may claim about a hot finish against a full season.

## Checks
- `tests/test_game_fade.R`: passed.
- The rebuilt forecasts match the published ones of kailot-harris/NFL_analytics#517 in all 6,232 games.
- `python tools/game_fade_check.py <export folder>`: **3 of 3,901 figures do not agree**, all resting on the random draws: two secondary verdict words and one detectable size. The primary verdict agrees, and held in 40 of 40 other random seeds. With `--plant`, 127 fail.
- `Rscript tools/game_fade_render.R --check`: passed; it fails on a planted figure and on a planted typed number.
- Independent review: `docs/research/game_fade_review.md`.
- Fabrication guard, run locally on a copy of the R files: no violations in the 73 files it scanned. This study's files are **not scanned** by it.
- `npm run prepush`, run locally: all checks passed in 111 s after the review's changes, on the commit before this bullet was updated; run again before the push.
- Not checked: the live pipeline, the full R suite, the production web build and the Playwright tests were not run.

## Merge danger
**Door:** two-way. A revert removes the added files and one table row.

**Blast radius:** research files only. No pipeline step, scheduled script or page reads them, so the next scheduled run and the published data do not change.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
