Part of kailot-harris/NFL_analytics#484.

## What

- **Research only.** A study of whether fitted rest, schedule and travel weights improve the NFL forecast on seasons it had not seen. Nothing in the forecast, pipeline, config, exporter or site changes.
- **Verdict: do not adopt.** Over 4,023 regular-season games of 2009 to 2025 the Brier difference is +0.00029 (above zero is worse); 95% interval -0.00024 to +0.00084; 294 blocks. The two forecasts cannot be told apart (checks disagree); detectable size 0.00061.
- **What that does and does not say.** The rule needed a true gain of about 0.0008 for an even chance of "adopt", and the intervals speak against one that large. A gain near 0.0002 could not be told from zero. Most of the width comes from 2009 to 2013; since 2014 the fitted term has moved forecasts by only 0.07 points on average.
- **The old hand-set term** is "worse" at full strength (+0.00059 to +0.00183; 294 blocks). Removing it stands.
- **2026 to date**, held out and scored once (224 games): -0.00063 (-0.00166 to +0.00027; 16 blocks, optimistic). It does not change the verdict.
- **Elo K** refitted without the old term comes to 23.1 (today 28). The comparison comes out the same with either.
- Start with `docs/research/nfl_rest_schedule_study.md`. The rules in `nfl_rest_schedule_rules.md` were committed before any fit.

## Checks

- Production's own walk-forward score reproduced on 5,548 games: Brier 0.222289 against 0.222289.
- `tests/test_nfl_rest_schedule_lookahead.R` passes: later results cannot reach earlier figures.
- `tools/nfl_rest_schedule_recheck.py` re-derives the scores and intervals with separate code and agrees; it fails on a planted error.
- 90 seeded games read by hand against the schedule, 0 wrong.
- `Rscript tools/nfl_rest_schedule_render.R --check` passes: every figure here comes from the results JSON.
- Independent review by a reviewer that did not write the study: `docs/research/nfl_rest_schedule_review.md`.
- `cd web && npm run prepush` passes.
- Fabrication guard: the site-wide run passes, but its rules do not select this study's files (they publish nothing to the site), so there they are "not scanned". The study's three R files were then scanned as renamed copies, with an empty allowlist: no hits. The Python scripts are not scanned.
- **Not checked:** the quarterback adjustment is recovered from the harness file, not from the starter table, so that part of the baseline is not independent. The full list is in the write-up.

## Merge danger

- **Door:** two-way. Only new files; a revert removes them.
- **Blast radius:** none on the scheduled tasks, published data or web deploy; no file they read is touched. CI runs the new test from now on.

## Worth knowing

- Production's harness scores 5,548 of 6,232 completed games of 2003 to 2025. The other 684 all involve OAK, SD or STL and are skipped by the unrated-team `next` in `build_walkforward_games()` (`tools/backtest_common.R`). Adding them back does not change the verdict. Not fixed here. Filed as kailot-harris/NFL_analytics#488.
- Filed from this work, none fixed here: kailot-harris/NFL_analytics#489 (the backtest applied no quarterback adjustment to any 2025 game; since closed), kailot-harris/NFL_analytics#490 (the live backup rule differed from the backtested one; since closed) and kailot-harris/NFL_analytics#491 (a missing depth chart silently removes the adjustment from a forecast run).
- **Exploratory, outside the study:** after the results were known, the 2025 depth-chart file was downloaded with the owner's approval and read. It confirmed the 2025 fault; the counts are in kailot-harris/NFL_analytics#489. The file is not in this branch and the study was not re-scored with it, so the 2025 games here carry no quarterback adjustment in either forecast.
- The independent reviewer has not reread the fixes made after the review. The answers to each finding are at the end of the review file.
- **Keep the branch `research/484-rest-schedule-study` after the squash merge.** The commits the write-up cites (`d9420b50`, `bb0b10be`, `2c23d744`) live there, not on main.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
