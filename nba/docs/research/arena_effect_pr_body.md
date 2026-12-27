Part of kailot-harris/NBA_analytics#626.

## What

A study: do team defensive shot figures hold up between home and road games? Research only; nothing in the pipeline or site changes.

Where opponents shoot near the basket looks like a steady team trait until home and road games are compared; then much of the agreement goes away. (Here r is the correlation across teams between two halves of a season; higher means closer agreement.) A team's opponents' rim share agrees well between its odd and even games (r 0.82) and much less between its home and road games (r 0.42). The difference is -0.41 (95% interval -0.56 to -0.26; 30 franchise blocks, 240 team-seasons): **worse**. The paint share (-0.48, -0.58 to -0.36: worse) and expected eFG% from zones (-0.38, -0.46 to -0.26: worse) show the same pattern; rim accuracy shows it too (-0.19, -0.31 to -0.06: worse, by less than the difference that matters). The three shares farther from the basket do not get that verdict.

The home team's own shots show the same building gap as its opponents' shots (rim share r 0.83, 0.72 to 0.88). Taking that gap out raises the home/road agreement of rim share to 0.63 (better, by less than the difference that matters) and of paint share to 0.59 (better, by less than the difference that matters), but that adjustment shares road games with the figure it is tested on, which raises the result. In an exploratory check with no shared games, rim share goes from 0.42 to 0.55 (0.43 to 0.67) and paint share from 0.39 to 0.44 (0.33 to 0.55). So an adjusted rim share might do as an early read; paint share does not reach that bar.

- **NBA Stats locations show the same:** rim share difference -0.45 (-0.60 to -0.31; 30 franchise blocks): worse.
- **Player rim shift barely moves:** largest change 1.7 percentage points across 445 players.
- **Not known:** whether the gap is recording or play.

Write-up: `docs/research/arena_effect_study.md`. Source commit `29fc651456efc6b0259b6423e48b6feff5b4058d`, rules commit `29fc651456efc6b0259b6423e48b6feff5b4058d`. stat-study v1.3.

## Checks

- Second derivation: 12 figures match (largest difference 0.0000).
- Hand-check: 60 shots read, 0 wrong.
- `Rscript tools/arena_effect_render.R --check` passes.
- Independent review: `docs/research/arena_effect_review.md`.
- Fabrication guard: run on this branch and passed; this study's files are not scanned (it covers pipeline, build and site-writer scripts only).
- `cd web && npm run prepush`: all passed, in under two minutes (types, lint, both web test suites, every R file parsed, and `tests/test_arena_effect.R`).
- Not checked: the production build and the browser suite (nothing under `web/` changes), and no person has read the hand-check sample; an agent did.

## Merge danger

**Door:** two-way. It only adds files, plus one row in `docs/research/STUDIES.md`.
**Blast radius:** none on the site or the data. No scheduled script, builder or page loads these files. It does not depend on the pull request that hides the rim and paint figures; either can merge first.

## Worth knowing

- The study puts the hoop where the site does today. If the site's hoop position is changed later, a rerun of this study would give different figures.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
