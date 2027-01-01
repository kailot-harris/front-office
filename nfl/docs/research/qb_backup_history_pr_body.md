Part of kailot-harris/NFL_analytics#490. Research record behind kailot-harris/NFL_analytics#496, which is merged.

## What
- **Research only.** Two studies of the quarterback-backup adjustment (1.6 points), with their data tables, scripts, tests and reviews. Nothing in the forecast, pipeline, config or site changes.
- **The question.** Until kailot-harris/NFL_analytics#496 the live forecast compared this week's starter with last season's usual starter. The backtest compared with this season's earlier games. Did that matter for the scores?
- **2003 to 2025: the two rules cannot be told apart (checks disagree).** 5,953 games, upper bound, not blind. Brier, live minus backtested: +0.0006; 95% interval -0.0001 to +0.0014 (396 season-week blocks) and -0.0006 to +0.0019 (736 team-season blocks). Detectable size 0.0013; 1 of 52 pre-set intervals leaves out zero.
- **2026: the two rules cannot be told apart (versions disagree), and there are too few games.** 76 games, upper bound. Brier, as made minus backtested: +0.0012; -0.0030 to +0.0047 (7 week blocks, optimistic) and -0.0066 to +0.0105 (32 team blocks). Detectable size 0.0085. With starters from play-by-play (exploratory) the sign changes: -0.0003, -0.0025 to +0.0020 (week blocks, optimistic) and -0.0089 to +0.0084 (team blocks). On real depth charts (exploratory) it is +0.0002, -0.0044 to +0.0051 (week blocks, optimistic) and -0.0063 to +0.0079 (team blocks).
- **Where to start:** `docs/research/qb_backup_history_study.md`, then `docs/research/qb_backup_rule_study.md`.

Lower is better. Intervals are 95%.

| 2003 to 2025 | Games adjusted | Brier | Season-week blocks | Team-season blocks | Log loss |
|---|---|---|---|---|---|
| Live rule | 2,854 of 5,953 | 0.2203 | 0.2162 to 0.2241 | 0.2132 to 0.2277 | 0.6308 |
| Backtested rule | 1,790 of 5,953 | 0.2197 | 0.2158 to 0.2235 | 0.2126 to 0.2270 | 0.6295 |
| No adjustment | 0 of 5,953 | 0.2214 | 0.2175 to 0.2250 | 0.2143 to 0.2284 | 0.6332 |

| 2026 | Games adjusted | Brier | Week blocks (optimistic) | Team blocks | Log loss |
|---|---|---|---|---|---|
| As made (live rule) | 36 of 76 | 0.2075 | 0.1810 to 0.2315 | 0.1513 to 0.2674 | 0.5974 |
| Backtested rule, listed starters | 39 of 76 | 0.2063 | 0.1811 to 0.2329 | 0.1505 to 0.2658 | 0.5959 |
| No adjustment | 0 of 76 | 0.2076 | 0.1889 to 0.2288 | 0.1555 to 0.2617 | 0.5988 |

## Why
The live and backtested rules differed, and nobody knew whether it changed the scores. The studies do not show that either rule scores better. The recommendation was to align them for consistency, with no claim about accuracy; the owner accepted it, and that is what kailot-harris/NFL_analytics#496 did. This PR keeps the evidence for that decision on `main`.

## Checks
- `Rscript tools/qb_backup_history_render.R --check` and `Rscript tools/qb_backup_rule_render.R --check` pass: every result here comes from the studies' JSON files.
- `tests/test_qb_backup_history.R`, `tests/test_qb_backup_rule.R`, `tests/test_qb_backup_history_render.R` and `tests/test_qb_backup_rule_render.R` pass.
- The production harness's score was reproduced before anything new was scored, on the code of the source commit. That check uses the harness's own mean of plays and club codes, so its margin differs slightly from the scored one (reason in the write-up).
- Second derivation in separate Python code: 25 figures for 2003 to 2025 and 27 for 2026, 0 and 0 differ. It caught all planted errors.
- Hand-check: 60 games for 2003 to 2025, all 77 final games for 2026, read by the session that wrote the study (47 of them after the pull request review).
- Independent reviews: `docs/research/qb_backup_history_review.md` and `docs/research/qb_backup_rule_review.md`. A second review read the corrections and this text; its findings and the fixes are at the end of the first file.
- `cd web && npm run prepush` passes in 99 seconds, on `35734200`: 5 selected R test files, types, lint and vitest. It was run again on the pushed commit, which differs only in this Checks section and its records.
- Fabrication guard (`check_fabrication_idioms.mjs`, aggregator repo): no violation, empty allow-list. Under their real names it selects only `tools/qb_backup_rule_study.R`, so the two functions files and all study, export and render scripts were also scanned as copies under names it selects. The Python scripts and tests were not scanned.
- **Not checked:** the scores on today's production code, which has changed since; the live rule on depth charts before 2026; how many listed starters are wrong; a hand-check of the 2026 chart and play-by-play versions. The full lists are in the write-ups.

## Merge danger
**Door:** two-way. It adds files under `docs/research`, `R`, `tools` and `tests`, and two rows in `docs/research/STUDIES.md`; a revert removes them.
**Blast radius:** none found on the scheduled tasks, published data or web deploy: no production script loads the new files. CI runs the new tests on changes that start its R job. No sibling PR is needed.

## Worth knowing
- The backtested rule cannot be told apart from no adjustment on real depth charts in 5,013 games of 2003 to 2024 (exploratory): -0.0004 Brier, -0.0010 to +0.0002 (season-week blocks) and -0.0015 to +0.0006 (team-season blocks). With listed starters, over all scored games of 2003 to 2025, it scores better than no adjustment: -0.0017 Brier, -0.0023 to -0.0011 (season-week blocks) and -0.0027 to -0.0007 (team-season blocks); upper bound, not blind.
- **Two "games needed" figures, not comparable.** About 243,541 (2003 to 2025) comes from the widest block interval, which counts games in a block as related. About 51,000 (2026) uses the standard deviation of single-game differences and treats games as independent.
- The schedule file lists the wrong starter in some games, so the figures for 2003 to 2025 carry errors of unknown number.
- **Keep the branch `research/490-live-qb-rule` after the squash merge.** The commits the write-ups cite (`8d920f31c358d27c1dfbe37b87a28a88201029f0`, `2d1fd3162aa4f55238e9b94e6b9987bef5635aa9`, `5794d0b0`) live there, not on `main`.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
