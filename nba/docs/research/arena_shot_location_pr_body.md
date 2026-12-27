Part of kailot-harris/NBA_analytics#627.

## What

A study: do home arenas differ in where they record shots? Research only; no site, pipeline or published-data change.

**Verdict: arenas differ.** The share of shots recorded at the rim typically sits 2.73 percentage points above or below the average arena, for home and visiting teams alike (95% interval 2.18 to 3.26, 30 team blocks; 2.30 to 3.14, 15 season blocks, optimistic).

- Mostly a trade across the 4-foot cutoff with short lane shots.
- Also present in NBA Stats coordinates (r 0.99), so ESPN did not add it. Both feeds seem to carry one original recording.
- Lasts from season to season (persists), with sudden changes in some arenas.
- Since 2020-21 dunk distances point to recording; before that the evidence is weaker. Real behaviour shared by both teams cannot be ruled out.

Write-up: `docs/research/arena_shot_location_study.md`. Per-arena table: `arena_shot_location_per_arena.csv`. Review: `arena_shot_location_review.md`.

## Checks

- `tests/test_arena_shot_location.R` (synthetic games) and the second derivation pass.
- Hand-check: 60 plays read, 11 could not be judged, 2 of 49 judged disagree with the recorded zone.
- Independent review: figures matched; its wording findings are fixed.
- Fabrication guard: passes, but this study's files were not scanned (outside its scope).
- `cd web && npm run prepush`: all passed, in under three minutes (types, lint, both web test suites, every R file parsed, chart-script and offline-import checks, and `tests/test_arena_shot_location.R`). Only this text changed after that run. A first run failed the offline-import check on a leftover, untracked copy of the repo in this worktree's `cache/`; the copy was deleted and every check rerun.
- Not checked: the production build and the browser suite (nothing under `web/` changes), and the reviewer has not seen the text as corrected after the review. An agent read the hand-check sample, not a person.

## Merge danger

**Door:** two-way. It only adds files, plus one row in `docs/research/STUDIES.md`.
**Blast radius:** none on the site or the data. No scheduled script, builder or page loads these files. It does not need another pull request merged first.

## Worth knowing

- The site's conversion appears to place the hoop about a foot off in ESPN coordinates (write-up, "Source or ESPN only?"). The arena finding holds either way. The fix is separate work and is not in this pull request.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
