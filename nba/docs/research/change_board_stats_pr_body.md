## Summary

Past-seasons check of the new Change board views (NBA_analytics#620), before anything goes on the site. Research only. The owner has chosen the views and minimums (15 views, 2026-12-24; 14 after the review, 2026-12-26); see "Owner decision" in the write-up.

- **33 of 33 views pass** under the pre-registered family rule. The checks hold: three-game runs, fixed denominators, and each season left out. No single season's own mean reaches the bar in any no-change run.
- **Free-throw and true-shooting minimums:** every candidate passes, so the rule's tie-break proposes the smallest (10 attempts per stretch). Nothing measured separates the candidates, only coverage does, and the owner chooses.
- **Real games:** usage and most counting stats list many times more than with fixed denominators, which is the pre-registered guide. The percentage views list too few players to separate chance from change per view: pooled, 102 real against 87 with fixed denominators.
- **At 45 tests,** 33 of 33 views pass. This count is exploratory, added after the rules commit, at the owner's request.
- **Owner decision (2026-12-24):** show 15 of 33 views: real listings at least 4 times the fixed-denominator listings and at least 10, both thresholds chosen after the results (the rule only hides). Free throws at 20 attempts; true shooting hidden; 45 tests. **After the pull request review (2026-12-26):** the owner hid ft_pct 18 and shows oreb 9, dreb 5, dreb 9 greyed as early reads with their counts, so the page shows 14 views, 3 of them early reads. Usage lists are titled Up and Down instead of Improved and Slumped; who is listed does not change.
- **Fixes after the review** (`change_board_stats_review.md`):
  - property checks of the shuffle and fixed-denominator constructions;
  - denominators recomputed from the raw rows;
  - rate hand-check rows;
  - listing counts beside the guides;
  - the #613 rerun explanation corrected.
- **Tie-band fix, no rerun:** a rules amendment records it. The shuffled and fixed-denominator chance figures come from the run's code and are upper limits for the fixed code, not exact values; the real-run listings are unchanged (0 of 1426 affected), and no shown view can fail as a result of the fix.

Write-up: `docs/research/change_board_stats.md`, rendered from `change_board_stats_results.json`, `change_board_stats_addendum.json`, `change_board_stats_rederive.json`, `change_board_stats_crosscheck.json`, `change_board_stats_owner_decision.json`, `change_board_stats_handcheck.csv` and `change_board_stats_handcheck_rate.csv`. Source commit `75068a49794515e1ddca3b730ccb2794cc86a255`, rules commit `bb95bfc87225fb18b42e340fa143fd472ae1f295`. Skill: stat-study v1.3.

## Checks

- Second derivation, construction property checks, hand-checks and render check: see the write-up's Verification section.
- Fabrication guard: not scanned; it selects none of the study files ("No target R files found"), as for #613.
- `npm run prepush`: not run by the study session (no push from it); run it before the push.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
