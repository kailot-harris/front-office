## Summary

Past-seasons check for the NBA Change board (NBA_analytics#613), before anything goes on the site. Research only.

- **No change (primary):** on shuffled seasons the busiest view lists 0.19 players a night (stl 9, 100 nights; 95% interval 0.10 to 0.29, optimistic interval: 9 season blocks); bar 1. 138 of 1400 view-nights listed anyone; 266 of them tested nobody, and over the rest the largest view mean is 0.25 (stl 18). pass: 1 or fewer listed a night in every view. Study verdict: show (launch when the owner agrees).
- **Three-game runs:** the two no-change runs differ by 1 or less a night in every view (largest difference 0.27, over 100 paired nights per view).
- **Each season left out:** every view stays at or under 1 with any one season left out (worst 0.21).
- **Real games:** 580 listed rows over 53 nights; per view the mean runs from 0.11 (stl 18) to 2.21 (ast 18; interval 1.50 to 3.17, optimistic interval: 9 season blocks) a night.
- **Anti-goal (about one in ten listed by chance):** by a rough guide (shuffled mean over real mean on the same 53 nights; added after the run, exploratory), 10 of 14 views are above one in ten: every short-window view (0.14 to 0.62) and threes, steals and blocks over the long window (0.15, 1.50, 0.19).
- **Dating:** 124 of 1633 planted changes listed; median error 1 game (95% interval 1 to 2, optimistic interval: 9 season blocks), ninetieth percentile 8.7 (6.0 to 14.8). Display rule: **date**. The range shown beside the date held the true start in 60 of 124. By view: stl 18 median 11 (4 listed), blk 18 median 11 (2 listed), blk 9 none listed of 130; fg3m 9, fg3m 18 and ast 9 at the cut.
- **Role changes:** 43 of 580 listed real rows changed minutes per game by 8 or more; 16 have a zero rate on one side. Neither no-change run tests this; the fixed-minutes check below does.
- **Hand-check:** 29 of 30 correct, 1 false positive (a rare stat listed for a role change).

## Fixed-minutes check

Rules Amendment 1, set after the first run and committed before the check computed anything on real data. Each player keeps his real games and minutes in real order; each stat's season total is shared out over his games in proportion to minutes, so his per-minute level is constant and anything listed is a role change or chance. Six stats (steals dropped by the owner), two windows, the primary's 1200 view-nights, `cb_test_view()` unchanged.

- **Result:** pass: 1 or fewer listed a night in every view. Busiest view reb 18 at 0.20 a night (95% interval 0.04 to 0.47, optimistic interval: 9 season blocks; one night listed 10); bar 1. Each season left out: worst 0.23. The busiest view's mean rests on one night of one redistribution draw: 2018-02-13 listed 10, against 10 over the other 99 nights; without that night the mean is 0.10. The intervals resample nights, not draws, so they do not carry draw-to-draw variation. The pass does not depend on that night. Meaning: a role change alone rarely gets a player listed in absolute terms (at most 0.20 a night, and in 10 of 12 views no more than 0.04 a night above the shuffled-season mean for the same view), but in 8 of 12 views such listings would be more than one in ten of what the board lists on real games, including 3 of the 18-game views (reb, fg3m, blk).
- **Against the real games (rough guide):** 8 of 12 views have a fixed-minutes mean above one tenth of the real mean on the same nights (0.02 to 0.36).
- **Listed rows:** 10 of 142 changed minutes per game by 8 or more; 15 have a zero rate on one side.
- **Second derivation:** `tools/change_board_minutes_rederive.R` matches the JSON from the CSVs; its `--selftest` fails on a planted count. It re-aggregates the CSVs only; the reviewer's independent reimplementation covers one view-night (2018-02-13, reb 18).

Write-up: `docs/research/change_board.md` (rendered from `change_board_results.json`, `change_board_addendum.json` and `change_board_minutes_results.json`). First run: source commit `afbad4f1b346803a44b2d1a2f1cfad2d37dde068`, rules commit `2ee904d19916a8ce34b7880ff459573f4e4f0e50`. Fixed-minutes check: source commit `2c7b6eb5e95d07c4fb53674b0eb18942193dff3a`, rules Amendment 1 `ab336568da6d45229fa6531138f1257eb42cbb77`. stat-study v1.3.

## Checks

- `Rscript tools/change_board_render.R --check`: passes; the posted body equals the rendered file.
- `npm run prepush`: to be run before the push, with its time.
- Fabrication guard: not scanned (selects no study file).
- Independent review: the review and its re-review are in `docs/research/change_board_review.md` (verdict: the write-up stands), both before the fixed-minutes check was added; the fixed-minutes check has its own section there, "Review of the fixed-minutes check".

🤖 Generated with [Claude Code](https://claude.com/claude-code)
