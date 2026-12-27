# Change board stats: past-seasons check of the new views (NBA_analytics#620)

Skill: stat-study v1.3. Source commit: `75068a49794515e1ddca3b730ccb2794cc86a255`. Rules commit: `bb95bfc87225fb18b42e340fa143fd472ae1f295`. Script: `tools/change_board_study.R`. Run: 2026-12-23.
Rules: `docs/research/change_board_stats_rules.md` and `change_board_stats_rules.json`, with Amendments 1 to 4 (all committed before any real box score was loaded): the minimum-equivalence night (Amendment 1), run safety (Amendments 2 and 3) and the measured night time (Amendment 4). Amendment 5 (written after the results) records the tie-band fix (no rerun; chance figures are upper limits for the fixed code). Follows #613 (`change_board.md`).
The study itself changed nothing in the pipeline or the site. The pull request that carries it applies the owner's choice of views and minimums ("Owner decision" below) to the Change board.

## Answer

**33 of 33 views pass under the pre-registered family rule.** On shuffled seasons, where nothing changes, no view's family-level upper end reaches one listed player a night (highest 0.32, in pts 9). These are season-block intervals over few blocks, so they are optimistic (Limits). A check that does not rest on them: in no no-change run does any single season's own mean reach the bar (highest 0.82, fixed denominators, ts_pct 9 m10). Views failing in the fixed-denominator run: 0; and every view still passes with any one season left out.

**Chance figures are upper limits for the fixed code.** Every figure from the shuffled and fixed-denominator runs in this write-up (listings a night, upper ends, single-season means) comes from the run's code, before the tie-band fix of rules Amendment 5. For the fixed code they are upper limits, not exact values: the fix can only raise p, so those counts can only stay the same or fall. The ratios of real to chance listings (such as "4 times") are therefore lower limits: for the fixed code they can only stay the same or rise. The real-run listings are unchanged (0 of 1426 affected).


**The minimums: nothing measured separates the candidates.** Every free-throw and true-shooting candidate passes all three tests in every window. The rule's tie-break then proposes the smallest everywhere (10 attempts per stretch for free throws, 10 for true shooting). That is a default, not a finding that the smallest is enough. Only coverage differs between candidates (players tested a night, in the minimums table), and the owner chooses.

**What the views list on real games.** The pre-registered guide compares the fixed-denominator run with the real games on the same nights. Usage and most counting views list many times more on real games than with fixed denominators: usage over the last 18 games lists 402 players on the real-order nights against 5 (ratio 0.01). The exploratory shuffled-over-real guide, added after the run, agrees. For the percentage views the counts are too small to say more per view: pooled over their 18 overlapping tests, the real games list 102, the fixed denominators 87 and the shuffled seasons 62. So pooled, the percentage views list somewhat more than chance; this rests on 18 overlapping tests with no interval (102 / 87 / 62), and no single view can tell chance from change. The one percentage view shown (ft_pct 18 m20) is shown only by the owner's rule, and only at the 20-attempt minimum chosen after the results: at 10 attempts it lists 14 against 7, at 40 attempts 9 against 4, and both fall under the ratio. The owner hid it after the pull request review (2026-12-26).

Counted as 45 tests instead of 33, 33 of 33 views still pass. This count is exploratory, added after the rules commit, at the owner's request, and changes no verdict. The owner has since chosen the views and minimums ("Owner decision", below).

## Owner decision (2026-12-24)

- **Rule:** show a view only if its real listings over the 53 real-order nights are at least 4 times its fixed-denominator listings (inclusive: equal passes), and it has at least 10 real listings. **Both thresholds, the ratio and the floor, were chosen by the owner after the results were seen**; the rule only hides views, so it cannot add a chance listing. The ratio has no interval: it is one count over another on the same nights, with no resampling behind it, so a view near the ratio could fall either side on other seasons.
- **Minimums:** 20 attempts per stretch for free throws. True shooting is hidden in every window (judged at 20 attempts; no window clears the rule). The family is counted as 45 tests.
- **Shown:** 15 of 33 views: pts 9, pts 18, reb 9, reb 18, oreb 9, dreb 5, dreb 9, dreb 18, ast 5, ast 9, ast 18, ft_pct 18, usg 5, usg 9, usg 18. The set is computed by `tools/change_board_stats_owner_decision.R` from the committed nightly counts and checked against the owner's list (match: yes); the script stops on any difference. **After the pull request review (2026-12-26):** the owner hid ft_pct 18 and shows oreb 9, dreb 5, dreb 9 greyed as early reads with their counts, so the page shows 14 views, 3 of them early reads. Usage lists are titled Up and Down instead of Improved and Slumped; who is listed does not change.
- **Borderline:** oreb 9, dreb 5, ft_pct 18 sit exactly on the ratio and pass; one more fixed-denominator listing, or one fewer real listing, would hide them.
- **Two baselines:** the rule uses the fixed denominators, the comparison named in the rules before the run, and is not switched after the fact. Against the shuffled seasons, pts 9, ft_pct 18 list under 3 times as many on real games; both counts sit beside every shown view below.
- **Tie-band fix (rules Amendment 5).** For the owner's rule (real listings at least 4 times the fixed-denominator listings, and at least 10), a lower fixed-denominator count can only make a view pass more easily, so no shown view can fail as a result of the fix. Hidden views might pass on a rerun, but they stay hidden by the owner's decision, which was made on these figures.
- **Hidden views can return** if a later study clears the bar.

| Shown view | Minimum (attempts) | Real | Fixed denominators | Shuffled | Real / fixed | Real / shuffled |
|---|---|---|---|---|---|---|
| pts 9 | n/a | 29 | 2 | 12 | 14.5 | 2.4 |
| pts 18 | n/a | 76 | 4 | 9 | 19.0 | 8.4 |
| reb 9 | n/a | 20 | 3 | 3 | 6.7 | 6.7 |
| reb 18 | n/a | 46 | 3 | 4 | 15.3 | 11.5 |
| oreb 9 | n/a | 20 | 5 | 4 | 4.0 | 5.0 |
| dreb 5 | n/a | 28 | 7 | 7 | 4.0 | 4.0 |
| dreb 9 | n/a | 17 | 4 | 5 | 4.2 | 3.4 |
| dreb 18 | n/a | 45 | 5 | 2 | 9.0 | 22.5 |
| ast 5 | n/a | 28 | 3 | 2 | 9.3 | 14.0 |
| ast 9 | n/a | 52 | 2 | 8 | 26.0 | 6.5 |
| ast 18 | n/a | 118 | 4 | 3 | 29.5 | 39.3 |
| ft_pct 18 | 20 | 12 | 3 | 5 | 4.0 | 2.4 |
| usg 5 | n/a | 76 | 3 | 3 | 25.3 | 25.3 |
| usg 9 | n/a | 194 | 6 | 5 | 32.3 | 38.8 |
| usg 18 | n/a | 402 | 5 | 7 | 80.4 | 57.4 |

| Hidden view | Minimum (attempts) | Real | Fixed denominators | Shuffled | Reason |
|---|---|---|---|---|---|
| pts 5 | n/a | 11 | 4 | 7 | under the ratio |
| reb 5 | n/a | 16 | 9 | 4 | under the ratio |
| oreb 5 | n/a | 11 | 8 | 5 | under the ratio |
| oreb 18 | n/a | 20 | 6 | 4 | under the ratio |
| fg3m 5 | n/a | 15 | 6 | 4 | under the ratio |
| fg3m 9 | n/a | 17 | 5 | 5 | under the ratio |
| fg3m 18 | n/a | 24 | 7 | 6 | under the ratio |
| blk 5 | n/a | 7 | 7 | 5 | under the ratio and under the floor |
| blk 9 | n/a | 14 | 12 | 3 | under the ratio |
| blk 18 | n/a | 16 | 11 | 3 | under the ratio |
| tov 5 | n/a | 5 | 11 | 1 | under the ratio and under the floor |
| tov 9 | n/a | 9 | 7 | 4 | under the ratio and under the floor |
| tov 18 | n/a | 8 | 4 | 2 | under the ratio and under the floor |
| ft_pct 5 | 20 | 2 | 0 | 3 | under the floor |
| ft_pct 9 | 20 | 7 | 2 | 0 | under the ratio and under the floor |
| ts_pct 5 | 20 | 5 | 6 | 7 | true shooting: hidden in every window (and under the floor) |
| ts_pct 9 | 20 | 4 | 10 | 3 | true shooting: hidden in every window (and under the floor) |
| ts_pct 18 | 20 | 6 | 5 | 3 | true shooting: hidden in every window (and under the floor) |

Views kept by each cut-off (real listings at least that many times the fixed-denominator listings):

| Ratio | Without the floor | With the floor |
|---|---|---|
| 2 times | 23 | 20 |
| 3 times | 20 | 18 |
| 4 times | 16 | 15 |

## Question

- **Question:** for each new Change board view (the stats in the rules over the last 5, 9 and 18 games), does the board stay quiet when nothing has changed, and for free-throw and true-shooting percentage, which attempt minimum is needed for that?
- **Unit:** one view (a stat and a window) on one night.
- **Population:** NBA regular season, ESPN seasons 2017 to 2026 without 2019-20: the completed seasons in the rules (Data section). The 2026-27 rows were dropped unread by the loader; nothing of that season was computed or printed.
- **Primary (pre-registered):** mean players listed per view per night on shuffled seasons. A view without a minimum passes if the upper end of its season-block interval at the family level (upper quantile 0.999242, set by the 33 views) is at most 1 on the shuffled seasons; its fixed-denominator and season-left-out results are reported, not gates. A free-throw or true-shooting view passes if a proposed minimum exists (next bullet).
- **Minimums (pre-registered):** free throws (`ft_pct`, attempts) and true shooting (`ts_pct`, attempts as the board counts them: `ts_den` over two) each try the rules' candidate minimums per stretch; the proposed minimum is the smallest at which the shuffled run and the fixed-denominator run pass the family rule, and both still pass with each season left out. When every candidate passes, the rule's tie-break picks the smallest.
- **Smallest difference that matters:** 1 listed player per view per night.

## Per-view verdicts

Pre-registered: family rule over 33 views. Beside it, for the owner: the plain 95% upper end (season blocks), the two one-in-ten guides with their listing counts (in the next table: fixed denominators over real games, pre-registered in the rules' secondary; shuffled over real on the same nights, added after the run, exploratory), and a column for 45 tests: **exploratory, added after the rules commit, at the owner's request** (upper quantile 1 - 0.025/45; rules Amendment 4). That column changes no verdict.

| Stat | Window | Verdict (family rule) | Proposed minimum (attempts) | Fixed-denominator pass | Each season left out | Passes at 45 tests (exploratory, added after the rules commit, at the owner's request) | Proposed minimum at 45 tests (exploratory) |
|---|---|---|---|---|---|---|---|
| pts | 5 | yes | n/a | yes | yes | yes | n/a |
| pts | 9 | yes | n/a | yes | yes | yes | n/a |
| pts | 18 | yes | n/a | yes | yes | yes | n/a |
| reb | 5 | yes | n/a | yes | yes | yes | n/a |
| reb | 9 | yes | n/a | yes | yes | yes | n/a |
| reb | 18 | yes | n/a | yes | yes | yes | n/a |
| oreb | 5 | yes | n/a | yes | yes | yes | n/a |
| oreb | 9 | yes | n/a | yes | yes | yes | n/a |
| oreb | 18 | yes | n/a | yes | yes | yes | n/a |
| dreb | 5 | yes | n/a | yes | yes | yes | n/a |
| dreb | 9 | yes | n/a | yes | yes | yes | n/a |
| dreb | 18 | yes | n/a | yes | yes | yes | n/a |
| ast | 5 | yes | n/a | yes | yes | yes | n/a |
| ast | 9 | yes | n/a | yes | yes | yes | n/a |
| ast | 18 | yes | n/a | yes | yes | yes | n/a |
| fg3m | 5 | yes | n/a | yes | yes | yes | n/a |
| fg3m | 9 | yes | n/a | yes | yes | yes | n/a |
| fg3m | 18 | yes | n/a | yes | yes | yes | n/a |
| blk | 5 | yes | n/a | yes | yes | yes | n/a |
| blk | 9 | yes | n/a | yes | yes | yes | n/a |
| blk | 18 | yes | n/a | yes | yes | yes | n/a |
| tov | 5 | yes | n/a | yes | yes | yes | n/a |
| tov | 9 | yes | n/a | yes | yes | yes | n/a |
| tov | 18 | yes | n/a | yes | yes | yes | n/a |
| ft_pct | 5 | yes | 10 | n/a | n/a | yes | 10 |
| ft_pct | 9 | yes | 10 | n/a | n/a | yes | 10 |
| ft_pct | 18 | yes | 10 | n/a | n/a | yes | 10 |
| ts_pct | 5 | yes | 10 | n/a | n/a | yes | 10 |
| ts_pct | 9 | yes | 10 | n/a | n/a | yes | 10 |
| ts_pct | 18 | yes | 10 | n/a | n/a | yes | 10 |
| usg | 5 | yes | n/a | yes | yes | yes | n/a |
| usg | 9 | yes | n/a | yes | yes | yes | n/a |
| usg | 18 | yes | n/a | yes | yes | yes | n/a |

For `ft_pct` and `ts_pct` the fixed-denominator and season-left-out results are per candidate, in the next table ("n/a" here).

### Every test: shuffled seasons, fixed denominators, and the guides

| View | Mean listed a night (shuffled) | 95% upper end (season blocks, optimistic) | Family upper end (season blocks, optimistic) | Family pass | Fixed-denominator mean | Fixed-denominator family upper end | Fixed-denominator pass | Real-games mean | Listed on the real-order nights: real / shuffled / fixed denominators | Fixed-denominator / real (rules secondary) | Shuffled / real, same nights (exploratory) | Upper end at 45 tests, shuffled / fixed (exploratory, added after the rules commit, at the owner's request) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| pts 5 | 0.10 | 0.17 | 0.21 | yes | 0.09 | 0.22 | yes | 0.21 | 11 / 7 / 4 | 0.36 | 0.64 | 0.21 / 0.22 |
| pts 9 | 0.17 | 0.26 | 0.32 | yes | 0.06 | 0.15 | yes | 0.55 | 29 / 12 / 2 | 0.07 | 0.41 | 0.33 / 0.15 |
| pts 18 | 0.11 | 0.17 | 0.20 | yes | 0.11 | 0.31 | yes | 1.43 | 76 / 9 / 4 | 0.05 | 0.12 | 0.21 / 0.32 |
| reb 5 | 0.13 | 0.23 | 0.30 | yes | 0.11 | 0.25 | yes | 0.30 | 16 / 4 / 9 | 0.56 | 0.25 | 0.30 / 0.25 |
| reb 9 | 0.05 | 0.11 | 0.16 | yes | 0.06 | 0.17 | yes | 0.38 | 20 / 3 / 3 | 0.15 | 0.15 | 0.16 / 0.18 |
| reb 18 | 0.12 | 0.19 | 0.23 | yes | 0.06 | 0.14 | yes | 0.87 | 46 / 4 / 3 | 0.07 | 0.09 | 0.23 / 0.14 |
| oreb 5 | 0.09 | 0.15 | 0.19 | yes | 0.15 | 0.27 | yes | 0.21 | 11 / 5 / 8 | 0.73 | 0.45 | 0.19 / 0.27 |
| oreb 9 | 0.05 | 0.09 | 0.11 | yes | 0.11 | 0.24 | yes | 0.38 | 20 / 4 / 5 | 0.25 | 0.20 | 0.12 / 0.25 |
| oreb 18 | 0.07 | 0.11 | 0.14 | yes | 0.09 | 0.25 | yes | 0.38 | 20 / 4 / 6 | 0.30 | 0.20 | 0.14 / 0.25 |
| dreb 5 | 0.16 | 0.23 | 0.28 | yes | 0.10 | 0.20 | yes | 0.53 | 28 / 7 / 7 | 0.25 | 0.25 | 0.28 / 0.20 |
| dreb 9 | 0.09 | 0.18 | 0.23 | yes | 0.11 | 0.22 | yes | 0.32 | 17 / 5 / 4 | 0.24 | 0.29 | 0.23 / 0.22 |
| dreb 18 | 0.05 | 0.08 | 0.09 | yes | 0.08 | 0.19 | yes | 0.85 | 45 / 2 / 5 | 0.11 | 0.04 | 0.09 / 0.20 |
| ast 5 | 0.07 | 0.13 | 0.17 | yes | 0.08 | 0.22 | yes | 0.53 | 28 / 2 / 3 | 0.11 | 0.07 | 0.17 / 0.23 |
| ast 9 | 0.11 | 0.19 | 0.23 | yes | 0.05 | 0.13 | yes | 0.98 | 52 / 8 / 2 | 0.04 | 0.15 | 0.24 / 0.14 |
| ast 18 | 0.04 | 0.08 | 0.11 | yes | 0.09 | 0.24 | yes | 2.23 | 118 / 3 / 4 | 0.03 | 0.03 | 0.12 / 0.24 |
| fg3m 5 | 0.08 | 0.13 | 0.16 | yes | 0.12 | 0.21 | yes | 0.28 | 15 / 4 / 6 | 0.40 | 0.27 | 0.16 / 0.21 |
| fg3m 9 | 0.08 | 0.18 | 0.24 | yes | 0.07 | 0.17 | yes | 0.32 | 17 / 5 / 5 | 0.29 | 0.29 | 0.25 / 0.17 |
| fg3m 18 | 0.07 | 0.13 | 0.17 | yes | 0.14 | 0.41 | yes | 0.45 | 24 / 6 / 7 | 0.29 | 0.25 | 0.18 / 0.41 |
| blk 5 | 0.08 | 0.15 | 0.19 | yes | 0.12 | 0.21 | yes | 0.13 | 7 / 5 / 7 | 1.00 | 0.71 | 0.20 / 0.23 |
| blk 9 | 0.07 | 0.13 | 0.18 | yes | 0.19 | 0.33 | yes | 0.26 | 14 / 3 / 12 | 0.86 | 0.21 | 0.18 / 0.33 |
| blk 18 | 0.06 | 0.11 | 0.14 | yes | 0.22 | 0.43 | yes | 0.30 | 16 / 3 / 11 | 0.69 | 0.19 | 0.14 / 0.43 |
| tov 5 | 0.05 | 0.09 | 0.12 | yes | 0.13 | 0.29 | yes | 0.09 | 5 / 1 / 11 | 2.20 | 0.20 | 0.12 / 0.29 |
| tov 9 | 0.13 | 0.19 | 0.23 | yes | 0.10 | 0.20 | yes | 0.17 | 9 / 4 / 7 | 0.78 | 0.44 | 0.24 / 0.20 |
| tov 18 | 0.05 | 0.09 | 0.12 | yes | 0.11 | 0.17 | yes | 0.15 | 8 / 2 / 4 | 0.50 | 0.25 | 0.12 / 0.17 |
| ft_pct 5 m10 | 0.00 | 0.00 | 0.00 | yes | 0.02 | 0.06 | yes | 0.06 | 3 / 0 / 0 | 0.00 | 0.00 | 0.00 / 0.06 |
| ft_pct 5 m20 | 0.04 | 0.08 | 0.11 | yes | 0.03 | 0.08 | yes | 0.04 | 2 / 3 / 0 | 0.00 | 1.50 | 0.11 / 0.08 |
| ft_pct 5 m40 | 0.04 | 0.08 | 0.12 | yes | 0.08 | 0.18 | yes | 0.02 | 1 / 1 / 4 | 4.00 | 1.00 | 0.12 / 0.19 |
| ft_pct 9 m10 | 0.03 | 0.06 | 0.08 | yes | 0.06 | 0.13 | yes | 0.13 | 7 / 1 / 3 | 0.43 | 0.14 | 0.08 / 0.13 |
| ft_pct 9 m20 | 0.04 | 0.08 | 0.11 | yes | 0.04 | 0.12 | yes | 0.13 | 7 / 0 / 2 | 0.29 | 0.00 | 0.12 / 0.12 |
| ft_pct 9 m40 | 0.06 | 0.11 | 0.14 | yes | 0.09 | 0.17 | yes | 0.06 | 3 / 4 / 4 | 1.33 | 1.33 | 0.14 / 0.17 |
| ft_pct 18 m10 | 0.11 | 0.18 | 0.22 | yes | 0.11 | 0.26 | yes | 0.26 | 14 / 6 / 7 | 0.50 | 0.43 | 0.23 / 0.27 |
| ft_pct 18 m20 | 0.07 | 0.13 | 0.17 | yes | 0.07 | 0.14 | yes | 0.23 | 12 / 5 / 3 | 0.25 | 0.42 | 0.18 / 0.15 |
| ft_pct 18 m40 | 0.09 | 0.19 | 0.26 | yes | 0.05 | 0.20 | yes | 0.17 | 9 / 7 / 4 | 0.44 | 0.78 | 0.27 / 0.21 |
| ts_pct 5 m10 | 0.14 | 0.21 | 0.25 | yes | 0.13 | 0.23 | yes | 0.09 | 5 / 6 / 7 | 1.40 | 1.20 | 0.26 / 0.24 |
| ts_pct 5 m20 | 0.15 | 0.21 | 0.25 | yes | 0.11 | 0.22 | yes | 0.09 | 5 / 7 / 6 | 1.20 | 1.40 | 0.26 / 0.22 |
| ts_pct 5 m40 | 0.09 | 0.15 | 0.20 | yes | 0.11 | 0.21 | yes | 0.09 | 5 / 3 / 6 | 1.20 | 0.60 | 0.19 / 0.21 |
| ts_pct 9 m10 | 0.06 | 0.11 | 0.15 | yes | 0.18 | 0.52 | yes | 0.08 | 4 / 3 / 10 | 2.50 | 0.75 | 0.15 / 0.52 |
| ts_pct 9 m20 | 0.06 | 0.11 | 0.15 | yes | 0.18 | 0.49 | yes | 0.08 | 4 / 3 / 10 | 2.50 | 0.75 | 0.15 / 0.52 |
| ts_pct 9 m40 | 0.07 | 0.12 | 0.15 | yes | 0.14 | 0.48 | yes | 0.08 | 4 / 4 / 6 | 1.50 | 1.00 | 0.15 / 0.48 |
| ts_pct 18 m10 | 0.07 | 0.12 | 0.15 | yes | 0.12 | 0.26 | yes | 0.11 | 6 / 3 / 5 | 0.83 | 0.50 | 0.15 / 0.27 |
| ts_pct 18 m20 | 0.07 | 0.12 | 0.14 | yes | 0.12 | 0.26 | yes | 0.11 | 6 / 3 / 5 | 0.83 | 0.50 | 0.15 / 0.27 |
| ts_pct 18 m40 | 0.07 | 0.12 | 0.15 | yes | 0.12 | 0.26 | yes | 0.09 | 5 / 3 / 5 | 1.00 | 0.60 | 0.14 / 0.26 |
| usg 5 | 0.03 | 0.07 | 0.12 | yes | 0.07 | 0.20 | yes | 1.43 | 76 / 3 / 3 | 0.04 | 0.04 | 0.12 / 0.21 |
| usg 9 | 0.08 | 0.15 | 0.19 | yes | 0.07 | 0.16 | yes | 3.66 | 194 / 5 / 6 | 0.03 | 0.03 | 0.19 / 0.16 |
| usg 18 | 0.09 | 0.17 | 0.23 | yes | 0.14 | 0.31 | yes | 7.58 | 402 / 7 / 5 | 0.01 | 0.02 | 0.23 / 0.33 |

Over the 18 free-throw and true-shooting tests (which overlap across candidates), the real games list 102 players on the real-order nights, the shuffled seasons 62 and the fixed denominators 87; no single test lists more than 14 on real games. Counts this small cannot separate chance from change for any one percentage view.

### Free-throw and true-shooting minimums

| Stat | Window | Candidate (attempts per stretch) | Minimum denominator | Shuffled pass | Fixed-denominator pass | Each season left out | All three | Players tested a night (real games) | Listed on the real-order nights: real / shuffled | All three at 45 tests (exploratory, added after the rules commit, at the owner's request) |
|---|---|---|---|---|---|---|---|---|---|---|
| ft_pct | 5 | 10 | 10 | yes | yes | yes | yes | 114 | 3 / 0 | yes |
| ft_pct | 5 | 20 | 20 | yes | yes | yes | yes | 45 | 2 / 3 | yes |
| ft_pct | 5 | 40 | 40 | yes | yes | yes | yes | 7 | 1 / 1 | yes |
| ft_pct | 9 | 10 | 10 | yes | yes | yes | yes | 157 | 7 / 1 | yes |
| ft_pct | 9 | 20 | 20 | yes | yes | yes | yes | 96 | 7 / 0 | yes |
| ft_pct | 9 | 40 | 40 | yes | yes | yes | yes | 34 | 3 / 4 | yes |
| ft_pct | 18 | 10 | 10 | yes | yes | yes | yes | 145 | 14 / 6 | yes |
| ft_pct | 18 | 20 | 20 | yes | yes | yes | yes | 118 | 12 / 5 | yes |
| ft_pct | 18 | 40 | 40 | yes | yes | yes | yes | 67 | 9 / 7 | yes |
| ts_pct | 5 | 10 | 20 | yes | yes | yes | yes | 208 | 5 / 6 | yes |
| ts_pct | 5 | 20 | 40 | yes | yes | yes | yes | 202 | 5 / 7 | yes |
| ts_pct | 5 | 40 | 80 | yes | yes | yes | yes | 144 | 5 / 3 | yes |
| ts_pct | 9 | 10 | 20 | yes | yes | yes | yes | 201 | 4 / 3 | yes |
| ts_pct | 9 | 20 | 40 | yes | yes | yes | yes | 201 | 4 / 3 | yes |
| ts_pct | 9 | 40 | 80 | yes | yes | yes | yes | 193 | 4 / 4 | yes |
| ts_pct | 18 | 10 | 20 | yes | yes | yes | yes | 156 | 6 / 3 | yes |
| ts_pct | 18 | 20 | 40 | yes | yes | yes | yes | 156 | 6 / 3 | yes |
| ts_pct | 18 | 40 | 80 | yes | yes | yes | yes | 155 | 5 / 3 | yes |

**Nothing measured separates the candidates.** Every candidate passes all three tests in every window, so the proposed minimum is the rule's tie-break (the smallest), not a finding that the smallest is enough and a larger one is not. What differs is coverage: how many players each candidate tests (column above). The owner chooses the minimum, trading coverage against how many attempts a percentage change must rest on.

Proposed by the tie-break: `ft_pct` 10, 10, 10 attempts over the three windows; `ts_pct` 10, 10, 10.

### Smallest denominators tested

Rows tested on any night, by run: the smallest recent and earlier denominator, and the first percentile. For usage the denominator is the player's share of team plays (`usg_den`); for the two percentages at the smallest candidate it is attempts.

| Run | Stat | Window | Minimum (attempts) | Rows tested | Smallest recent | Smallest earlier | First percentile recent | First percentile earlier |
|---|---|---|---|---|---|---|---|---|
| fixden | ft_pct | 5 | 10 | 12134 | 10.00 | 10.00 | 10.00 | 15.00 |
| real | ft_pct | 5 | 10 | 6025 | 10.00 | 10.00 | 10.00 | 16.00 |
| shuffle1 | ft_pct | 5 | 10 | 12470 | 10.00 | 10.00 | 10.00 | 15.00 |
| fixden | ts_pct | 5 | 10 | 22241 | 20.00 | 40.64 | 32.00 | 112.40 |
| real | ts_pct | 5 | 10 | 11004 | 20.00 | 56.00 | 32.00 | 123.29 |
| shuffle1 | ts_pct | 5 | 10 | 23692 | 20.00 | 28.00 | 32.88 | 114.96 |
| fixden | ft_pct | 9 | 10 | 15738 | 10.00 | 10.00 | 10.00 | 12.37 |
| real | ft_pct | 9 | 10 | 8310 | 10.00 | 10.00 | 10.00 | 12.00 |
| shuffle1 | ft_pct | 9 | 10 | 16682 | 10.00 | 10.00 | 10.00 | 13.00 |
| fixden | ts_pct | 9 | 10 | 20166 | 28.80 | 36.64 | 61.28 | 117.62 |
| real | ts_pct | 9 | 10 | 10651 | 28.80 | 40.64 | 61.28 | 115.08 |
| shuffle1 | ts_pct | 9 | 10 | 21533 | 30.64 | 28.00 | 61.76 | 119.92 |
| fixden | ft_pct | 18 | 10 | 15212 | 10.00 | 10.00 | 10.00 | 11.00 |
| real | ft_pct | 18 | 10 | 7684 | 10.00 | 10.00 | 10.00 | 11.00 |
| shuffle1 | ft_pct | 18 | 10 | 16140 | 10.00 | 10.00 | 10.00 | 11.00 |
| fixden | ts_pct | 18 | 10 | 16413 | 60.00 | 52.88 | 128.83 | 107.54 |
| real | ts_pct | 18 | 10 | 8257 | 88.16 | 58.16 | 130.09 | 117.44 |
| shuffle1 | ts_pct | 18 | 10 | 17484 | 76.16 | 42.96 | 129.35 | 108.47 |
| fixden | ft_pct | 5 | 20 | 4833 | 20.00 | 20.00 | 20.00 | 29.32 |
| real | ft_pct | 5 | 20 | 2403 | 20.00 | 21.00 | 20.00 | 34.00 |
| shuffle1 | ft_pct | 5 | 20 | 4815 | 20.00 | 20.00 | 20.00 | 28.00 |
| fixden | ts_pct | 5 | 20 | 21620 | 40.00 | 66.40 | 42.64 | 120.32 |
| real | ts_pct | 5 | 20 | 10683 | 40.00 | 67.68 | 42.00 | 131.73 |
| shuffle1 | ts_pct | 5 | 20 | 22994 | 40.00 | 60.32 | 42.40 | 121.34 |
| fixden | ft_pct | 9 | 20 | 9611 | 20.00 | 20.00 | 20.00 | 23.00 |
| real | ft_pct | 9 | 20 | 5080 | 20.00 | 20.00 | 20.00 | 22.00 |
| shuffle1 | ft_pct | 9 | 20 | 9806 | 20.00 | 20.00 | 20.00 | 23.00 |
| fixden | ts_pct | 9 | 20 | 20153 | 40.00 | 40.64 | 61.76 | 118.12 |
| real | ts_pct | 9 | 20 | 10644 | 40.00 | 40.64 | 62.07 | 115.06 |
| shuffle1 | ts_pct | 9 | 20 | 21522 | 40.00 | 42.96 | 62.21 | 120.26 |
| fixden | ft_pct | 18 | 20 | 12291 | 20.00 | 20.00 | 20.00 | 21.00 |
| real | ft_pct | 18 | 20 | 6234 | 20.00 | 20.00 | 20.00 | 21.00 |
| shuffle1 | ft_pct | 18 | 20 | 12850 | 20.00 | 20.00 | 20.00 | 21.00 |
| fixden | ts_pct | 18 | 20 | 16413 | 60.00 | 52.88 | 128.83 | 107.54 |
| real | ts_pct | 18 | 20 | 8257 | 88.16 | 58.16 | 130.09 | 117.44 |
| shuffle1 | ts_pct | 18 | 20 | 17484 | 76.16 | 42.96 | 129.35 | 108.47 |
| fixden | ft_pct | 5 | 40 | 712 | 40.00 | 48.00 | 40.00 | 64.11 |
| real | ft_pct | 5 | 40 | 364 | 40.00 | 66.00 | 40.00 | 79.89 |
| shuffle1 | ft_pct | 5 | 40 | 681 | 40.00 | 42.00 | 40.00 | 55.20 |
| fixden | ts_pct | 5 | 40 | 15471 | 80.00 | 91.84 | 80.64 | 170.77 |
| real | ts_pct | 5 | 40 | 7607 | 80.00 | 91.84 | 80.80 | 197.47 |
| shuffle1 | ts_pct | 5 | 40 | 15594 | 80.00 | 88.72 | 80.71 | 170.38 |
| fixden | ft_pct | 9 | 40 | 3375 | 40.00 | 40.00 | 40.00 | 45.00 |
| real | ft_pct | 9 | 40 | 1786 | 40.00 | 40.00 | 40.00 | 43.00 |
| shuffle1 | ft_pct | 9 | 40 | 3284 | 40.00 | 40.00 | 40.00 | 45.00 |
| fixden | ts_pct | 9 | 40 | 19348 | 80.00 | 80.80 | 83.52 | 131.12 |
| real | ts_pct | 9 | 40 | 10216 | 80.00 | 83.20 | 83.93 | 125.50 |
| shuffle1 | ts_pct | 9 | 40 | 20616 | 80.00 | 81.28 | 83.28 | 132.33 |
| fixden | ft_pct | 18 | 40 | 6967 | 40.00 | 40.00 | 40.00 | 41.00 |
| real | ft_pct | 18 | 40 | 3569 | 40.00 | 40.00 | 40.00 | 41.00 |
| shuffle1 | ft_pct | 18 | 40 | 7123 | 40.00 | 40.00 | 40.00 | 41.00 |
| fixden | ts_pct | 18 | 40 | 16373 | 80.40 | 80.32 | 130.28 | 112.09 |
| real | ts_pct | 18 | 40 | 8239 | 88.16 | 80.32 | 131.04 | 125.90 |
| shuffle1 | ts_pct | 18 | 40 | 17454 | 80.88 | 80.00 | 130.80 | 111.93 |
| fixden | usg | 5 | n/a | 22256 | 155.70 | 335.25 | 175.40 | 468.73 |
| real | usg | 5 | n/a | 11011 | 157.97 | 335.25 | 175.92 | 502.07 |
| shuffle1 | usg | 5 | n/a | 23707 | 158.64 | 325.36 | 175.34 | 461.05 |
| fixden | usg | 9 | n/a | 20166 | 283.30 | 337.19 | 316.31 | 477.70 |
| real | usg | 9 | n/a | 10651 | 289.49 | 337.19 | 317.01 | 471.12 |
| shuffle1 | usg | 9 | n/a | 21533 | 290.49 | 335.86 | 317.36 | 476.91 |
| fixden | usg | 18 | n/a | 16413 | 573.21 | 339.66 | 635.52 | 451.69 |
| real | usg | 18 | n/a | 8257 | 582.87 | 346.69 | 636.40 | 477.60 |
| shuffle1 | usg | 18 | n/a | 17484 | 580.51 | 335.89 | 635.61 | 445.71 |

## Checks

### Three-game runs instead of single games

the two no-change runs differ by 1 or less a night in every view (largest difference 0.24).

| View | Mean, three-game runs | Difference from single games | 95% interval, season blocks |
|---|---|---|---|
| pts 5 | 0.22 | +0.12 | -0.01 to 0.23 |
| pts 9 | 0.15 | -0.02 | -0.17 to 0.11 |
| pts 18 | 0.08 | -0.03 | -0.09 to 0.03 |
| reb 5 | 0.15 | +0.02 | -0.09 to 0.14 |
| reb 9 | 0.20 | +0.15 | 0.03 to 0.25 |
| reb 18 | 0.12 | +0.00 | -0.12 to 0.12 |
| oreb 5 | 0.19 | +0.10 | 0.01 to 0.19 |
| oreb 9 | 0.12 | +0.07 | -0.02 to 0.16 |
| oreb 18 | 0.09 | +0.02 | -0.08 to 0.15 |
| dreb 5 | 0.15 | -0.01 | -0.12 to 0.11 |
| dreb 9 | 0.16 | +0.07 | -0.03 to 0.18 |
| dreb 18 | 0.09 | +0.04 | -0.02 to 0.10 |
| ast 5 | 0.10 | +0.03 | -0.07 to 0.13 |
| ast 9 | 0.15 | +0.04 | -0.07 to 0.14 |
| ast 18 | 0.19 | +0.15 | 0.04 to 0.27 |
| fg3m 5 | 0.09 | +0.01 | -0.07 to 0.09 |
| fg3m 9 | 0.08 | +0.00 | -0.12 to 0.10 |
| fg3m 18 | 0.13 | +0.06 | -0.07 to 0.19 |
| blk 5 | 0.15 | +0.07 | -0.04 to 0.19 |
| blk 9 | 0.10 | +0.03 | -0.04 to 0.09 |
| blk 18 | 0.07 | +0.01 | -0.06 to 0.09 |
| tov 5 | 0.07 | +0.02 | -0.03 to 0.08 |
| tov 9 | 0.10 | -0.03 | -0.11 to 0.06 |
| tov 18 | 0.02 | -0.03 | -0.08 to 0.02 |
| ft_pct 5 m10 | 0.02 | +0.02 | 0.00 to 0.05 |
| ft_pct 5 m20 | 0.05 | +0.01 | -0.04 to 0.06 |
| ft_pct 5 m40 | 0.06 | +0.02 | -0.04 to 0.10 |
| ft_pct 9 m10 | 0.05 | +0.02 | -0.02 to 0.07 |
| ft_pct 9 m20 | 0.06 | +0.02 | -0.05 to 0.09 |
| ft_pct 9 m40 | 0.10 | +0.04 | -0.05 to 0.14 |
| ft_pct 18 m10 | 0.09 | -0.02 | -0.11 to 0.08 |
| ft_pct 18 m20 | 0.13 | +0.06 | -0.06 to 0.19 |
| ft_pct 18 m40 | 0.08 | -0.01 | -0.10 to 0.08 |
| ts_pct 5 m10 | 0.14 | +0.00 | -0.09 to 0.09 |
| ts_pct 5 m20 | 0.14 | -0.01 | -0.10 to 0.07 |
| ts_pct 5 m40 | 0.12 | +0.03 | -0.09 to 0.16 |
| ts_pct 9 m10 | 0.13 | +0.07 | -0.03 to 0.17 |
| ts_pct 9 m20 | 0.13 | +0.07 | -0.03 to 0.17 |
| ts_pct 9 m40 | 0.13 | +0.06 | -0.04 to 0.16 |
| ts_pct 18 m10 | 0.12 | +0.05 | -0.02 to 0.13 |
| ts_pct 18 m20 | 0.12 | +0.05 | -0.02 to 0.13 |
| ts_pct 18 m40 | 0.12 | +0.05 | -0.02 to 0.13 |
| usg 5 | 0.23 | +0.20 | 0.09 to 0.35 |
| usg 9 | 0.32 | +0.24 | 0.13 to 0.35 |
| usg 18 | 0.21 | +0.12 | 0.01 to 0.24 |

### Each season left out

every view still passes with any one season left out (worst view mean 0.19). The table shows the shuffled run. The fixed-denominator run with each season left out also passes in every view: worst mean 0.24, worst family upper end 0.57, failing 0.

| Season left out | Highest view mean | In view | Views failing the family rule | Failing |
|---|---|---|---|---|
| 2017 | 0.15 | dreb 5 | 0 |  |
| 2018 | 0.17 | pts 9 | 0 |  |
| 2019 | 0.18 | pts 9 | 0 |  |
| 2021 | 0.16 | pts 9 | 0 |  |
| 2022 | 0.16 | pts 9 | 0 |  |
| 2023 | 0.19 | pts 9 | 0 |  |
| 2024 | 0.18 | dreb 5 | 0 |  |
| 2025 | 0.19 | pts 9 | 0 |  |
| 2026 | 0.17 | pts 9 | 0 |  |

### No single season reaches the bar

A check that does not rest on the bootstrap: the highest single-season mean in any view, per no-change run. None reaches 1. Ties are broken by view order.

| Run | Highest single-season mean | View | Season |
|---|---|---|---|
| shuffle1 | 0.45 | pts 9 | 2017 |
| shuffle3 | 0.73 | usg 5 | 2026 |
| fixden | 0.82 | ts_pct 9 m10 | 2023 |

The means count view-nights on which nobody could be tested (708 of 4500, such as early nights in the longest window). Over tested nights only, the highest shuffled mean is 0.19 (pts 9).

### Other checks

- **Minimum equivalence:** 108 cases (each season's first night on which the largest candidate tests anyone, per view), the subset of the smallest-candidate test against `cb_test_view()` called with that minimum: all the same yes; one player dropped as a planted error caught in every case yes.
- **Planted reconstruction:** pts, 5 games, 2016-12-12, 248 players, 3 planted: same p-values and listed set yes; planted error caught yes.
- **Rerun of the views #613 passed** (known scores in the rules). Both studies use the same nights: the no-change nights are the same set (yes), and on the 53 real-order nights the players tested are the same in every one of the 10 shared views (yes), with listed totals within shuffle-p noise (second table). So the board's path for these views is unchanged. The gap in the shuffled means comes from the new shuffle seed alone, and its size shows that one shuffle's season-block interval understates how far two shuffles can differ (Limits).

| Stat | Window | Mean now | 95% upper end now | Fixed-denominator mean now | Mean in #613 | Upper end in #613 | Fixed-minutes mean in #613 |
|---|---|---|---|---|---|---|---|
| pts | 9 | 0.17 | 0.26 | 0.06 | 0.09 | 0.17 | 0.08 |
| pts | 18 | 0.11 | 0.17 | 0.11 | 0.07 | 0.15 | 0.11 |
| reb | 9 | 0.05 | 0.11 | 0.06 | 0.14 | 0.24 | 0.13 |
| reb | 18 | 0.12 | 0.19 | 0.06 | 0.08 | 0.14 | 0.20 |
| ast | 9 | 0.11 | 0.19 | 0.05 | 0.16 | 0.26 | 0.10 |
| ast | 18 | 0.04 | 0.08 | 0.09 | 0.17 | 0.31 | 0.13 |
| fg3m | 9 | 0.08 | 0.18 | 0.07 | 0.15 | 0.21 | 0.13 |
| fg3m | 18 | 0.07 | 0.13 | 0.14 | 0.08 | 0.16 | 0.17 |
| blk | 9 | 0.07 | 0.13 | 0.19 | 0.10 | 0.19 | 0.09 |
| blk | 18 | 0.06 | 0.11 | 0.22 | 0.07 | 0.12 | 0.10 |


| View | Real-order nights | Nights with the same players tested | Listed in #613 | Listed now |
|---|---|---|---|---|
| ast 18 | 53 | 53 | 117 | 118 |
| ast 9 | 53 | 53 | 57 | 52 |
| blk 18 | 53 | 53 | 16 | 16 |
| blk 9 | 53 | 53 | 14 | 14 |
| fg3m 18 | 53 | 53 | 26 | 24 |
| fg3m 9 | 53 | 53 | 16 | 17 |
| pts 18 | 53 | 53 | 76 | 76 |
| pts 9 | 53 | 53 | 27 | 29 |
| reb 18 | 53 | 53 | 42 | 46 |
| reb 9 | 53 | 53 | 21 | 20 |

## Secondary: the real games

1426 listed rows over 53 nights; 455 of 2385 view-nights listed anyone. Verdict: lists players on real games.

| View | Nights | Mean listed a night | 95% interval, season blocks | Median | Most in a night | Nights with anyone | Players tested a night (mean) |
|---|---|---|---|---|---|---|---|
| pts 5 | 53 | 0.21 | 0.00 to 0.43 | 0 | 4 | 5 | 208 |
| pts 9 | 53 | 0.55 | 0.28 to 0.85 | 0 | 6 | 14 | 201 |
| pts 18 | 53 | 1.43 | 0.96 to 1.83 | 0 | 10 | 21 | 156 |
| reb 5 | 53 | 0.30 | 0.15 to 0.51 | 0 | 4 | 9 | 208 |
| reb 9 | 53 | 0.38 | 0.30 to 0.45 | 0 | 3 | 16 | 201 |
| reb 18 | 53 | 0.87 | 0.43 to 1.35 | 0 | 7 | 18 | 156 |
| oreb 5 | 53 | 0.21 | 0.13 to 0.28 | 0 | 2 | 8 | 208 |
| oreb 9 | 53 | 0.38 | 0.22 to 0.56 | 0 | 4 | 14 | 201 |
| oreb 18 | 53 | 0.38 | 0.19 to 0.58 | 0 | 5 | 11 | 156 |
| dreb 5 | 53 | 0.53 | 0.22 to 0.88 | 0 | 6 | 11 | 208 |
| dreb 9 | 53 | 0.32 | 0.13 to 0.54 | 0 | 3 | 12 | 201 |
| dreb 18 | 53 | 0.85 | 0.37 to 1.34 | 0 | 8 | 16 | 156 |
| ast 5 | 53 | 0.53 | 0.17 to 0.93 | 0 | 6 | 13 | 208 |
| ast 9 | 53 | 0.98 | 0.60 to 1.30 | 0 | 9 | 15 | 201 |
| ast 18 | 53 | 2.23 | 1.50 to 3.11 | 1 | 23 | 27 | 156 |
| fg3m 5 | 53 | 0.28 | 0.14 to 0.43 | 0 | 3 | 10 | 208 |
| fg3m 9 | 53 | 0.32 | 0.19 to 0.48 | 0 | 4 | 12 | 201 |
| fg3m 18 | 53 | 0.45 | 0.19 to 0.74 | 0 | 6 | 13 | 156 |
| blk 5 | 53 | 0.13 | 0.04 to 0.23 | 0 | 2 | 5 | 208 |
| blk 9 | 53 | 0.26 | 0.15 to 0.40 | 0 | 4 | 10 | 201 |
| blk 18 | 53 | 0.30 | 0.17 to 0.42 | 0 | 3 | 12 | 156 |
| tov 5 | 53 | 0.09 | 0.00 to 0.19 | 0 | 2 | 4 | 208 |
| tov 9 | 53 | 0.17 | 0.00 to 0.40 | 0 | 3 | 6 | 201 |
| tov 18 | 53 | 0.15 | 0.06 to 0.25 | 0 | 2 | 7 | 156 |
| ft_pct 5 m10 | 53 | 0.06 | 0.00 to 0.12 | 0 | 1 | 3 | 114 |
| ft_pct 5 m20 | 53 | 0.04 | 0.00 to 0.09 | 0 | 1 | 2 | 45 |
| ft_pct 5 m40 | 53 | 0.02 | 0.00 to 0.06 | 0 | 1 | 1 | 7 |
| ft_pct 9 m10 | 53 | 0.13 | 0.06 to 0.22 | 0 | 2 | 5 | 157 |
| ft_pct 9 m20 | 53 | 0.13 | 0.04 to 0.25 | 0 | 2 | 6 | 96 |
| ft_pct 9 m40 | 53 | 0.06 | 0.00 to 0.14 | 0 | 1 | 3 | 34 |
| ft_pct 18 m10 | 53 | 0.26 | 0.04 to 0.53 | 0 | 3 | 9 | 145 |
| ft_pct 18 m20 | 53 | 0.23 | 0.04 to 0.44 | 0 | 2 | 8 | 118 |
| ft_pct 18 m40 | 53 | 0.17 | 0.00 to 0.35 | 0 | 2 | 6 | 67 |
| ts_pct 5 m10 | 53 | 0.09 | 0.00 to 0.21 | 0 | 3 | 3 | 208 |
| ts_pct 5 m20 | 53 | 0.09 | 0.00 to 0.21 | 0 | 3 | 3 | 202 |
| ts_pct 5 m40 | 53 | 0.09 | 0.02 to 0.19 | 0 | 2 | 3 | 144 |
| ts_pct 9 m10 | 53 | 0.08 | 0.02 to 0.13 | 0 | 1 | 4 | 201 |
| ts_pct 9 m20 | 53 | 0.08 | 0.02 to 0.13 | 0 | 1 | 4 | 201 |
| ts_pct 9 m40 | 53 | 0.08 | 0.02 to 0.13 | 0 | 1 | 4 | 193 |
| ts_pct 18 m10 | 53 | 0.11 | 0.04 to 0.19 | 0 | 2 | 5 | 156 |
| ts_pct 18 m20 | 53 | 0.11 | 0.04 to 0.19 | 0 | 2 | 5 | 156 |
| ts_pct 18 m40 | 53 | 0.09 | 0.04 to 0.15 | 0 | 1 | 5 | 155 |
| usg 5 | 53 | 1.43 | 1.02 to 1.85 | 0 | 9 | 23 | 208 |
| usg 9 | 53 | 3.66 | 2.62 to 4.64 | 1 | 23 | 31 | 201 |
| usg 18 | 53 | 7.58 | 6.20 to 9.24 | 5 | 42 | 33 | 156 |

By month, all views pooled:

| Month | View-nights | Nights | Mean | Median | Range |
|---|---|---|---|---|---|
| 01 | 585 | 13 | 0.43 | 0 | 0 to 10 |
| 02 | 405 | 9 | 0.59 | 0 | 0 to 17 |
| 03 | 495 | 11 | 1.24 | 0 | 0 to 42 |
| 04 | 135 | 3 | 1.40 | 0 | 0 to 29 |
| 05 | 45 | 1 | 1.89 | 0 | 0 to 29 |
| 11 | 360 | 8 | 0.00 | 0 | 0 to 0 |
| 12 | 360 | 8 | 0.14 | 0 | 0 to 4 |

## Secondary: dating planted changes

5475 planted changes of the typical listed size; 468 listed in the planted direction, 0 in the other, and 5007 not listed at all: most planted changes of the typical listed size are missed, so a player missing from the board is not evidence that nothing changed. Estimated start off by a median of 0.0 games (95% interval 0.0 to 1.0), upper-decile error 4.0 (4.0 to 5.0). Per-thirty-six stats: median 1.0, upper-decile error 7.7 (134 listed); rate stats: median 0.0, upper-decile error 3.0 (334 listed). The range beside the date held the true start in 299 of 468. Display rule: **date**; views whose own median is coarser: oreb 5, oreb 9, blk 18, tov 18.

| View | Planted | Listed | Median error | Upper-decile error | Display |
|---|---|---|---|---|---|
| pts 5 | 132 | 10 | 0.0 | 1.1 | date |
| pts 9 | 132 | 12 | 1.0 | 3.8 | date |
| pts 18 | 105 | 10 | 0.0 | 9.3 | date |
| reb 5 | 132 | 5 | 0.0 | 15.8 | date |
| reb 9 | 132 | 9 | 2.0 | 9.2 | date |
| reb 18 | 105 | 7 | 0.0 | 2.0 | date |
| oreb 5 | 132 | 1 | 6.0 | 6.0 | week |
| oreb 9 | 132 | 4 | 9.0 | 13.1 | month |
| oreb 18 | 105 | 3 | 3.0 | 7.0 | date |
| dreb 5 | 132 | 3 | 0.0 | 1.6 | date |
| dreb 9 | 132 | 10 | 0.5 | 4.4 | date |
| dreb 18 | 105 | 9 | 1.0 | 2.2 | date |
| ast 5 | 132 | 6 | 3.0 | 6.5 | date |
| ast 9 | 132 | 5 | 0.0 | 17.8 | date |
| ast 18 | 105 | 7 | 0.0 | 2.2 | date |
| fg3m 5 | 122 | 3 | 0.0 | 0.0 | date |
| fg3m 9 | 118 | 6 | 1.5 | 4.0 | date |
| fg3m 18 | 96 | 7 | 2.0 | 4.4 | date |
| blk 5 | 129 | 0 | n/a | n/a | none: no planted change was listed |
| blk 9 | 126 | 0 | n/a | n/a | none: no planted change was listed |
| blk 18 | 103 | 1 | 5.0 | 5.0 | week |
| tov 5 | 132 | 3 | 3.0 | 3.0 | date |
| tov 9 | 132 | 2 | 2.0 | 3.6 | date |
| tov 18 | 105 | 11 | 4.0 | 12.0 | week |
| ft_pct 5 m10 | 125 | 7 | 0.0 | 0.8 | date |
| ft_pct 5 m20 | 132 | 15 | 0.0 | 1.6 | date |
| ft_pct 5 m40 | 131 | 21 | 1.0 | 3.0 | date |
| ft_pct 9 m10 | 127 | 20 | 0.0 | 1.1 | date |
| ft_pct 9 m20 | 132 | 12 | 0.0 | 2.0 | date |
| ft_pct 9 m40 | 132 | 36 | 0.0 | 3.0 | date |
| ft_pct 18 m10 | 102 | 15 | 0.0 | 6.2 | date |
| ft_pct 18 m20 | 105 | 14 | 0.0 | 1.0 | date |
| ft_pct 18 m40 | 105 | 22 | 1.0 | 5.8 | date |
| ts_pct 5 m10 | 132 | 9 | 0.0 | 2.0 | date |
| ts_pct 5 m20 | 132 | 13 | 0.0 | 1.8 | date |
| ts_pct 5 m40 | 132 | 13 | 0.0 | 2.6 | date |
| ts_pct 9 m10 | 132 | 11 | 1.0 | 2.0 | date |
| ts_pct 9 m20 | 132 | 12 | 0.5 | 4.9 | date |
| ts_pct 9 m40 | 132 | 13 | 1.0 | 16.2 | date |
| ts_pct 18 m10 | 105 | 28 | 1.0 | 3.0 | date |
| ts_pct 18 m20 | 105 | 25 | 1.0 | 4.0 | date |
| ts_pct 18 m40 | 105 | 18 | 0.0 | 1.6 | date |
| usg 5 | 132 | 7 | 0.0 | 0.4 | date |
| usg 9 | 132 | 13 | 1.0 | 3.6 | date |
| usg 18 | 105 | 10 | 1.0 | 4.7 | date |

## Data

Player box scores (ESPN via hoopR), read-only from the player-trends study cache (`HP_BOX_DIR`); loader `readRDS()`, `hp_clean_box()` and `cb_box_fields()`. Nothing was fetched. The script stops if a file is missing or its md5 differs.

| File | Bytes | md5 |
|---|---|---|
| `player_box_2017.rds` | 837877 | `12d0d87e164a0897e13a2dced393c4a3` |
| `player_box_2018.rds` | 839113 | `8565404249665dc7386951e9c29e7e22` |
| `player_box_2019.rds` | 843840 | `8561fc3222f3c8e7935d257bd2727dbe` |
| `player_box_2021.rds` | 806635 | `2776f2fa0a9f681c6dce8bb423188de7` |
| `player_box_2022.rds` | 887048 | `7197f956ef5b56d01d8edc488e30c447` |
| `player_box_2023.rds` | 884216 | `2e6a05d81acdc882a96ac8c3e68b446b` |
| `player_box_2024_2026.rds` | 2875747 | `783764ae5cdce1dafa2149a3b2249409` |

| Season | Raw rows | Regular-season rows | Played rows | Exact copies dropped | Rows kept | Players | Games | First date | Last date |
|---|---|---|---|---|---|---|---|---|---|
| 2017 | 33631 | 31584 | 26027 | 0 | 26027 | 486 | 1229 | 2016-10-25 | 2017-04-12 |
| 2018 | 33119 | 31009 | 25981 | 0 | 25981 | 540 | 1229 | 2017-10-17 | 2018-04-11 |
| 2019 | 32985 | 30865 | 26016 | 28 | 25988 | 530 | 1229 | 2018-10-16 | 2019-04-10 |
| 2021 | 31593 | 28906 | 22969 | 0 | 22969 | 540 | 1080 | 2020-12-22 | 2021-05-16 |
| 2022 | 33880 | 31353 | 25955 | 0 | 25955 | 605 | 1230 | 2021-10-19 | 2022-04-10 |
| 2023 | 34057 | 31575 | 25818 | 0 | 25818 | 539 | 1230 | 2022-10-18 | 2023-04-09 |
| 2024 | 35028 | 32552 | 26309 | 0 | 26309 | 571 | 1231 | 2023-10-24 | 2024-04-14 |
| 2025 | 35250 | 32662 | 26231 | 0 | 26231 | 569 | 1231 | 2024-10-22 | 2025-04-13 |
| 2026 | 34883 | 32294 | 26565 | 0 | 26565 | 582 | 1231 | 2025-10-21 | 2026-04-12 |

## Method

- **The board, unchanged:** `cb_test_view()` from `R/change_board.R` at the source commit (ratio of sums over the recent and earlier stretches; shuffle p with the shuffle counts and the escalation set in `cb_test_view()`; Benjamini-Hochberg at 0.10 per view). The percentages count only stretches meeting the minimum in both.
- **Nights:** every 14 days from the first night with the league minimum of games for the no-change runs (100 nights), every 28 days for the real order and planted changes (53 nights).
- **Runs:** shuffled seasons (primary), three-game runs (check), fixed denominators (each player keeps the real games and denominators; each numerator is shared out in proportion to the denominator, so the level is constant), the real order, and planted changes on the shuffled seasons (3 per view per night).
- **Intervals:** block bootstrap over nights, 20000 resamples, season blocks (9, so intervals are optimistic) and season-month blocks. Seed 620 (the issue).
- **Runtime:** 209 minutes with 4 R processes, through the shared compute lock, outside the no-run windows.
- Settings tried: one. Nothing was tuned; the minimums were picked by the pre-set rule.

## Verification

- **Second derivation** (`tools/change_board_rederive.R`; night fixed in the rules before any result: season 2023, night 2023-01-02). Own eligibility, rates, shuffle p and Benjamini-Hochberg; no `cb_*` call. Shared with the study: the loader, the denominators `ts_den` and `usg_den`, which `cb_box_fields()` computes (now checked from the raw rows; next bullet), and the run's tie band `tol <- 1e-9 * max(obs, 1e-12)`, which the second path's shuffle p copies, so it cannot catch the tie-band issue of rules Amendment 5. Same players tested in every view: yes. Listed by the study 10, by the second path 9, by both 8; largest change difference 0.0000. The listed sets differ only where the two paths' own shuffle p-values fall either side of the Benjamini-Hochberg cut: reb 18, listed by the study only (p 0.000465 in the study, 0.000540 on the second path); oreb 5, listed by the study only (p 0.000370 in the study, 0.000455 on the second path); blk 5, listed by the second path only (p 0.000365). Headline figures from the committed CSVs: largest difference in the primary means 0.0000, in the three-game-run differences 0.0000; dating median 0.0 (JSON 0.0) and upper-decile error 4.0 (JSON 4.0).
- **Constructions, added after the review** (`tools/change_board_stats_crosscheck.R`, under the lock; property checks, not a second implementation): the shuffled seasons rebuilt at the study's seed, 18 season-runs: ids, dates, games and teams unchanged yes; each player's rows a permutation of the real rows with every box field moved together yes; three-game runs moved whole yes; share of player-seasons reordered 0.948. The fixed-denominator seasons, 99 season-stat cases: denominators and other fields unchanged yes; missing values kept yes; numerator totals per player-season conserved (largest difference 4.5e-13; free throws are drawn at the season rate by design, so their totals are not conserved: 380134 made drawn against 380500 real); whole counts yes; negative values 0; makes above attempts 0. Denominators from the raw box columns with the script's own arithmetic, 231843 rows: largest `ts_den` difference 0.0e+00, largest `usg_den` difference 0.0e+00, same missing rows yes.
- **Hand-check (`change_board_stats_handcheck.csv`): 30 listed real-order rows drawn with the rules' seed; read 30; 30 correct, 0 wrong, 0 unclear (reader: the implementing agent session, not the owner).
- **Automated check (scripted recomputation) of rate rows, added after the review:** the hand-check draw held no free-throw or true-shooting row, so 10 rate rows were drawn (`change_board_stats_handcheck_rate.csv`, `tools/change_board_stats_handcheck_rate.R`): a separate seeded draw from the committed listed rows, 5 free-throw and 5 true-shooting, each recomputed from the raw rows with arithmetic typed in that script. 10 of 10 correct, 0 wrong.
- **Render check:** `tools/change_board_render.R --check` with `CB_RULES_JSON` set to the #620 rules re-renders this file and the PR body from the committed JSON and CSVs.
- **Fabrication guard:** not scanned. The aggregator's `check_fabrication_idioms.mjs` selects R files that write published web data, pipeline stages and `build_*`/`export_*` files. Run on a copy of the study tools, the board's `R/` files and these study files laid out as CI does (under `nba/`), it selected none ("No target R files found"), as for #613. Nothing here writes to `web/public/data`.
- **Independent review:** `docs/research/change_board_stats_review.md`; verdict: findings addressed after one fix round. That review came before the owner decision and before rules Amendment 5 and does not cover them; the pull request's later review does.

## Run log

- real run at 75068a49: 209 minutes, through the lock.
- R/change_board.R changed after the rules commit, before any run: 74612bb4 at 10:07: fix(change): min_den checked and described as both stretches; test the zero-den count rule (an input guard on min_den and a comment; nothing changes for valid input; no amendment recorded it).
- tools/change_board_addendum.R on the made-up full-scale seasons wrote cache/change_board_stats_smoke_full/change_board_stats_addendum.json at 12:26:04, during the real run and outside the lock (light, made-up data only).
- The checks added after the review ran under the lock, after the real run.
- Rules Amendment 5 (after the results, the review and the owner decision): the run used the tie band `tol <- 1e-9 * max(obs, 1e-12)` (commit 75068a49); commit 8d6c88dc changes it to `tol <- 1e-9 * max(obs, abs(earlier), abs(recent), 1e-12)`. The study was not rerun: results reported are from the old code, and the fix cannot lower any p.

## What could be shown

- Every view meets the pre-registered bar, so the bar alone does not narrow the choice. The fixed-denominator guide is the clearest separator. Usage and most counting stats list several times more players on real games than with fixed denominators. The percentage views list few players at all, with counts beside each ratio in the tables.
- **Minimums:** all candidates fit the data equally. The smallest is the rule's default, not a measured answer. The choice is a trade between coverage (players tested a night) and how many attempts a listed percentage change must rest on, and it is the owner's.
- **Dating:** the display rule is **date**. The views whose own median error is coarser are oreb 5, oreb 9, blk 18, tov 18.
- The chance figures behind these comparisons come from the run's code and are upper limits for the fixed code (rules Amendment 5); see Limits.

## Limits

- The season-block intervals rest on 9 seasons, so they are optimistic, and the rerun of #613's views shows by how much.
  - The two studies use the same nights and differ only in the shuffle seed. Even so, #613's mean for ast 18 (0.17) is above this run's family upper end for that view (0.11).
  - So a second shuffle can land above the first one's upper end.
  - The firmer support for "passes" is that no single season's own mean reaches the bar in any no-change run (Checks).
- The shuffled seasons remove real change and keep each player's games. They do not model a gradual drift, so a view can pass here and still list drift as change on real games.
- The percentage views list so few players, on real games and on the no-change runs alike, that their per-view ratios cannot separate chance from change. The board misses most changes: of 5475 planted changes, 5007 were not listed (Secondary: dating). oreb 9 is shown to the day, though its own median dating error on planted changes is 9 games.
- Nights are sampled every few days, not every night.
- The hand-check was read by the implementing agent session, not the owner. The rate rows are an automated check (scripted recomputation), added after the review, not a hand-check.
- The fabrication guard did not scan the study files (outside its selection).
- **Tie band (rules Amendment 5).** The tie band in the run's shuffle test, `tol <- 1e-9 * max(obs, 1e-12)`, could give a very small p (about 4.999975e-06 in one example, 1 after the fix) to a player whose true change is exactly zero. Found after the results had been seen. The fix (8d6c88dc) only widens the tie band, so p can only rise and a listing can only disappear.
  - Real run: 0 of 1426 listings have a change below 1e-6 x max(|earlier|, |recent|), and 0 have a change of exactly zero (smallest change relative to the larger level: 0.093).
  - The shuffled and fixed-denominator runs are stored as counts only and cannot be checked this way; with p only rising, their counts can only stay the same or fall. So no verdict and no owner-decision view can move toward showing more.
  - The owner accepted the fix without a rerun on one condition: the chance figures are not exact for the fixed code. They come from the run's code and are upper limits for the fixed code (listings a night, upper ends, single-season means). The ratios of real to chance listings (such as "4 times") are therefore lower limits: for the fixed code they can only stay the same or rise.
  - For the owner's rule (real listings at least 4 times the fixed-denominator listings, and at least 10), a lower fixed-denominator count can only make a view pass more easily, so no shown view can fail as a result of the fix. Hidden views might pass on a rerun, but they stay hidden by the owner's decision, which was made on these figures.

## Not checked

- **The 2026-27 season.** The loader dropped it unread; nothing of it was computed or printed.
- **What any listed player did after the night they were listed.**
- **The shuffle and fixed-denominator constructions have one implementation.** They were checked by their properties (Verification), not by a second implementation.
- **No near-miss set of players just outside the listing was hand-checked for false negatives.**
- **Playoff games, and any league other than the NBA.**
- **Views or windows beyond those in the rules.**
- **Reliability (split-half) was not measured,** a departure from the house rule for ranked figures: the board lists changes against a player's own earlier games and ranks no player against others, so the study measured chance listings and dating instead. The candidate minimums are the round numbers set in the rules, not points where a reliability curve crosses a bar.

## Reproduce

`CB_RULES_JSON=docs/research/change_board_stats_rules.json FO_COMPUTE_LOCK=<lock folder> HP_BOX_DIR=<folder of player_box_*.rds> CBS_NIGHT_MARGIN_MIN=<minutes> Rscript tools/change_board_study.R` from the repo root (about 209 minutes; per-season files in `cache/change_board_stats_study/<commit>/`). Then, with the same `CB_RULES_JSON`: `tools/change_board_addendum.R`, `tools/change_board_rederive.R` (with the lock and `HP_BOX_DIR`), `tools/change_board_handcheck.R`, and `tools/change_board_render.R --check`.
