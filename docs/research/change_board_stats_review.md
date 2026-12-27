# Change board stats study: independent review (NBA_analytics#620)

Skill: stat-study v1.3 (sections 7 and 10). Reviewer: an agent session that wrote none of the study, its
rules, code or write-up. This is also the task-review gate for plan Task 3 part B.

Reviewed at `e712b733` on `feat/change-board-stats`: the rules (`bb95bfc8`) and their four amendments
(Amendment 4 is `75068a49`, the run's source commit), the results, addendum and rederive JSON, the six
CSVs, the literals list, the two templates and their rendered files, the Task 3 report ("Part B"), and
`git diff de59cdda..HEAD -- tools R`. The recomputation used my own Python on the committed CSVs. It calls
no `cb_*` or `cbs_*` function and nothing from the study scripts. Nothing was fetched, no shuffle was run,
the 2026-27 season was not read, and no listed player's later games were looked up. The only file
written is this one.

## Verdict

**Needs fixes, all of them in the write-up.** Every headline recomputes from the CSVs. Point figures
match exactly. Bootstrap ends match within Monte Carlo noise, and no pass or fail flips. The order of
operations holds. No finding changes a verdict, because no no-change run has a single season whose own
mean reaches 1. But four Important findings change what the owner is told. Each one would make a view
or a minimum look better measured than it is.

## Findings

### Critical

None.

### Important

1. **The second derivation does not reach the primary headline's construction.**
   (`change_board_stats_rederive.json` `night`, `path2`, `shared`; `change_board_stats.md:453`,
   "Not checked" at `:475-481`.)
   - The one night that was re-derived (2023-01-02) is a real-order night. It checks the board's
     nightly test by an independent path, and that check is good: 45 of 45 tested sets agree, and the
     change values agree to 5e-15.
   - It never re-derives the two things that make the primary and the fixed-denominator figures:
     the season shuffle (`cbs_shuffle_season()`) and the fixed-denominator draw (`cbs_fixed_den()`,
     `cbs_share()`). Each of them has one path only.
   - The study's "headline figures from the committed CSVs" are the means only (`headlines` holds
     primary, shuffle3 and dating). The family upper ends, the season-left-out results and the ratios
     were not re-derived by the study. This review now covers them (see "Recomputation").
   - `shared` calls `cb_box_fields()` a loader. It also *computes* `ts_den = 2 x (FGA + 0.44 FTA)` and
     `usg_den` (`R/change_board_fields.R:29-34`), so both paths share those denominators. I read lines
     29-34 against the rules' definitions, and they agree.
   - On that night the two paths list 10 and 9 players, with 8 in both. The write-up prints the numbers
     but not the reason. All three differences are shuffle p-values near the Benjamini-Hochberg cut:
     reb 18 at 0.000465 and 0.000540, oreb 5 at 0.00037 and 0.000455, blk 5 at 0.000365 on path 2 only.
   - Fix:
     - (a) Add a property check on regenerated or cached seasons, as an automated check. Each
       player-season's shuffled box must be a permutation of the real games, with the dates kept. Under
       fixed denominators, each player's numerator total and every denominator must equal the real
       ones, and makes must never exceed attempts. If that is not done, list "shuffle and
       fixed-denominator constructions: one path" under "Not checked".
     - (b) Name `ts_den` and `usg_den` as shared computation.
     - (c) Say in one line why the listed sets differ (p near the cut).
2. **The rate views' guide is shown without counts, and the Answer leans on the exploratory guide
   rather than the pre-registered one.** (`change_board_stats.md:11`, `:68-114` columns "One-in-ten
   guide" and "Fixed-denominator / real", `:461`, `:469`; `change_board_stats_pr_body.md:7`;
   `addendum.chance_ratio.by_view`; rules `secondary.fixed_denominator` "One in ten".)
   - Every percentage test's ratio rests on very few listings. Over the 53 nights, the shuffled and
     real counts are 0 against 3 (ft_pct 5 m10), 3 against 2 (5 m20), 1 against 1 (5 m40) and 4 against
     3 (9 m40). The largest is 7 against 9 (ft_pct 18 m40), and true shooting is 3 to 7 against 4 to 6.
   - Section 3 requires a count beside every rate. With counts like these, no single percentage test
     can tell chance apart from real change. So "A listed percentage change is therefore often no more
     likely to be real than chance" (`:11`) claims more than the data shows.
   - Pooled over the 18 rate tests, which overlap across candidates, real games list about 102 and the
     shuffled seasons about 62 on the same nights. That is the honest summary: the rate views list
     somewhat more than chance, and the counts are too small to say more per view.
   - The ratio the rules pre-registered is fixed denominator over real. The Answer leads with the
     shuffled-over-real guide, which was added after the run. Both say the same thing for the rate
     views, but the pre-registered one should lead, or the text should say that the two agree.
   - Fix: add counts (listed real, listed shuffled) beside both ratios, and replace the sentence at `:11`
     with the pooled counts plus "too few to separate chance from change per view". Lead with the
     pre-registered ratio.
3. **"The rule proposes 10" reads as a finding, but nothing measured separates the candidates.**
   (`change_board_stats.md:9`, `:139`, `:462`; `pr_body.md:6`; `minimums.*.by_window`.)
   - All 18 candidate tests pass all three parts of the rule, with family upper ends of 0.00 to 0.26
     (fixed denominator up to 0.52). The smallest candidate wins by the rule's tie-break, not by any
     difference in the data.
   - For `ts_pct` 9 and 18 games, 10 and 20 attempts are in effect one test. At 18 games they test the
     same players, because the smallest recent denominator tested at 10 is already 88.16, which is 44
     attempts. At 9 games they test almost the same players: the smallest is 28.80 (14 attempts), and
     both candidates average 201 players a night on real games. The listed means are identical.
   - What differs by candidate is coverage, and for `ft_pct` it differs a lot: at 5 games, 114, 45 and 7
     players a night. The guide cannot separate the candidates (finding 2). The planted-change listing
     rates cannot either, because each candidate's plant size is its own median listed change: ft_pct 5
     is 39.2, 30.4 and 14.7 points.
   - Fix: say this in the Answer and in "What could be shown". All three candidates fit the data
     equally. 10 is the rule's default, not a finding that 10 is enough and 20 is not. The choice is a
     trade between coverage and how much a percentage change must be worth showing, and that choice is
     the owner's. This is the reliability analogue of section 11's last sentence.
4. **The explanation for the #613 re-run is wrong, and the re-run shows the intervals are narrower than
   they look.** (`change_board_stats.md:472`, `:287-298`; `checks.rerun_613`; Task 3 report.)
   - "Different nights" is not true. #613 and #620 use the same seasons and the same 100 no-change and
     53 real-order nights. On the 53 real-order nights the tested counts are identical in all 10 shared
     views, and the listed totals agree within shuffle-p noise (pts 18: 76 and 76; ast 18: 117 and 118;
     reb 18: 42 and 46). So the board's code path for these views is unchanged, which is not a defect.
     The gap on the shuffled seasons comes from the new shuffle seed alone.
   - The gap is large next to the 9-block intervals. #613's ast 18 mean (0.17) is above this run's ast 18
     family upper end (0.11) and its 95% upper end (0.08). This run's pts 9 mean (0.17) equals #613's
     95% upper end (0.1685). One shuffle's season-block interval understates the variation between
     shuffles. The rules call it "optimistic", and the owner should know by how much.
   - The verdict holds on a check that does not depend on the bootstrap. In no no-change run does any
     single season's own mean reach 1. The worst are 0.45 in shuffle1 (reb 5, 2017), 0.73 in shuffle3
     (usg 5, 2026) and 0.82 under fixed denominators (ts_pct 9 m40, 2023).
   - Fix:
     - Correct `:472` and the report: same nights, different shuffles.
     - Add the real-order agreement as the evidence.
     - Add to "Limits" that a second shuffle can land above the first's upper end.
     - Give the worst single-season mean per run as the robust support for "passes".

### Minor

1. `change_board_stats.md:20` states the pass rule as shuffled, fixed-denominator and season-left-out
   for every view. Under the rules (`primary.pass`), the 27 views without a minimum pass on the family
   rule alone, and their fixed-denominator and season-left-out results are reported, not gates. The
   code (`change_board_study.R:363-365`) follows the rules. Only the sentence is wrong, and with
   everything passing the verdicts do not change.
2. The means count view-nights where nobody could be tested: 708 of 4,500 (`addendum.primary_untested`),
   such as early nights in the 18-game window. Over tested nights only, the highest mean is 0.191
   (pts 9). That figure is in the addendum but not in the write-up. Add one line.
3. Hand-check (`change_board_stats_handcheck.csv`). It meets recipe 5 as written: a seeded 30 from one
   season group. But it holds no `ft_pct` or `ts_pct` row, although 102 of the 1,426 listed rows (49
   distinct player-view-nights) are rate rows. A draw of 30 misses all of them about 11% of the time.
   - There is no near-miss set for false negatives (recipe 5, "Error rate"), and the draw's commit is
     not recorded.
   - Recommended: 10 extra rate rows drawn with a stated seed, labelled "added after review". Otherwise
     add "rate-stat rows: not hand-checked" to "Not checked".
4. Numbers written as words escape the typed-number check of `--check`: "forty-five", "thirty-three",
   "eleven", "two thousand", "two hundred thousand", "one in a hundred", "forty-four hundredths",
   "Amendment four" and "ninetieth". They appear at `change_board_stats.md:11-13, 17, 21, 26, 28, 68, 118,
   366, 444` and `pr_body.md:8`. Each value is correct, but each should be a placeholder
   (`addendum.family_45.tests`, `settings.family_size`, ...) or a listed literal.
5. `pr_body.md:10` says "stat-study v1.3", where the skill asks for "Skill: stat-study v1.3".
6. `docs/research/STUDIES.md` has no line for #620 yet (section 10).
7. `R/change_board.R` changed after the rules commit (`74612bb4`, 10:07): an input guard on `min_den`
   and a comment. It was committed before any run and changes nothing for valid input, but no amendment
   records it. The rules say "at the rules commit, unchanged by the study", and Amendment 4 says no
   analysis code changed. Add a line.
8. An R process ran beside the real run, outside the lock. It was the addendum on made-up seasons:
   `cache/change_board_stats_smoke_full/change_board_stats_addendum.json` was written at 12:26:04, two
   minutes into the real run (12:23:56). It was light work on synthetic data, but it was a sixth R
   process, and neither the report nor the write-up mentions it. Say so.
9. The family-upper-end columns (`:68`, `:28`) carry no block count and no "optimistic interval: 9
   blocks" label (section 3). The label appears only in Method and Limits.
10. The season-left-out table (`:269-279`) shows only the shuffled run. The fixed-denominator rows also
    pass (worst family upper end 0.57, worst mean 0.24), but the write-up does not show them. Add one
    line.
11. The Task 3 report says the rederive gave "the same players listed" in every view. It did not: 10,
    9 and 8 (Important 1). The report also says "14 usage rows", where the hand-check CSV has 16 `usg`
    rows. The write-up gives the right figures.

## Checks, with both sides

| Check | Side A (source) | Side B (source) | Result |
|---|---|---|---|
| Rules before results | rules `bb95bfc8` 10:06; amendments at 10:22, 10:34, 11:31 and 12:21 (`git log`) | cache folder `change_board_stats_study` created 12:23:57, first real job log 12:36 (`ls --full-time`) | holds; every amendment's "seen" line ("nothing" or "nothing real") fits |
| Rules changes are append-only | `git diff bb95bfc8 75068a49 -- *_rules.json` | only `amendment_1..4` blocks added, no field edited | holds |
| Run commit and clean tree | `audit.source_commit` = `75068a49…` | script stops on tracked changes (`change_board_study.R` main, `git status --porcelain`); later commits `c738cd50` and `5e1df2b7` touch only addendum and render | holds |
| Data md5 | rules `data_files` (7 files) | `audit.data_files` | all 7 bytes and md5 equal |
| Family rule as written | rules: season blocks, 20,000 resamples, upper 1 − 0.025/33 | `settings.family_upper_quantile` 0.999242, `PROBS` in `change_board_study.R:58-59`, `cbs_boot_mean()` | holds |
| Minimum rule as written | rules `minimums.rule` | `change_board_study.R:341-358`: all_pass = primary & fixed-denominator & every season-left-out row of both runs | holds |
| Season left out | rules `checks.season_left_out` (8 blocks, both runs) | `checks.season_left_out.rows` (810 = 2 × 9 × 45) | holds; nothing fails |
| 45-test column | rules Amendment 4 `exploratory_45` | `addendum.family_45`, md `:13`, `:26`, `:28`, `:118`, pr_body `:8` | labelled exploratory each time; changes no verdict (`view_verdicts` uses only the 33 family) |
| Render | committed `.md` and pr_body | `CB_RULES_JSON=… Rscript tools/change_board_render.R --check` (run by me, 16:08) | "render check passed"; no banned-word hits listed |
| Wording (sections 9 and 11, betting terms) | repo CLAUDE.md policy; render `BANNED` list | my grep of both files for those terms and section 11's | none found; "Skill: stat-study v1.3" at md `:3` (pr_body: Minor 5) |
| Lock path and privacy | owner's lock rules (Amendment 3) | `git grep` of the 21 files changed in `de59cdda..HEAD` for the user folder, `compute-lock`, `Users/`, `AppData` | no hits; path read only from `FO_COMPUTE_LOCK` |
| Longest night under the margin | Amendment 4 margin of 20 min | `shuffle3_2023.log` steps: longest 382 s (03-13 to 03-27) | holds |
| Re-run against #613 | `change_board_nightly_counts.csv` (#613) | `change_board_stats_nightly_counts.csv` | same nights; real-order tested counts identical in all 10 views (Important 4) |

## Recomputation (own Python on the committed CSVs)

The method is independent. From `change_board_stats_nightly_counts.csv` I grouped by run × stat × window ×
minimum. The mean is the sum of listed over nights. For intervals, I resampled seasons with replacement
(numpy, my own seed, 20,000 draws), took each draw's mean as summed listed over summed nights, and read
the quantiles at 0.975, 1 − 0.025/33 and 1 − 0.025/45. For the season-left-out results I did the same on 8
seasons. The ratios use the fixed-denominator mean on the real-order nights over the real mean.

| Figure | JSON | Mine | Difference |
|---|---|---|---|
| Means, nights (shuffle1, shuffle3, fixed denominator, real; 180 tests) | `*.by_view.mean`, `nights` | same | 0 (at most 5e-7) |
| Highest shuffled mean | `primary.max_mean` 0.17, pts 9 | 0.17, pts 9 | 0 |
| 95% season-block upper ends | `season_high` | — | at most 0.002 (shuffle1), 0.003 (fixed denominator), 0.003 (shuffle3), 0.029 (real) |
| Family upper ends (1 − 0.025/33) | `family_high` | — | at most 0.013 (shuffle1), 0.018 (fixed denominator), 0.013 (shuffle3); real usg 18 10.30 against 10.40 |
| Pass and fail, primary and fixed denominator | `pass_family` | — | no flip; highest upper end 0.32 (primary), 0.52 (fixed denominator) |
| Season-left-out means and family upper ends (810 rows) | `checks.season_left_out.rows` | — | means 0 (5e-7); upper ends at most 0.067; no pass flip; worst mean 0.193182 in both |
| 45-test upper ends | `addendum.family_45.by_variant` | — | at most 0.012 (primary), 0.017 (fixed denominator) |
| Fixed denominator over real ratio | `secondary.fixed_denominator.by_view.ratio`, `views_above_tenth` 35 | same, 35 | 0 |
| Real games | `listed_rows` 1426, `nights_any_total` 455, `view_nights` 2385 | 1426, 455, 2385 | 0 |

Every difference beyond rounding is in a bootstrap end, and each fits Monte Carlo noise: an extreme
quantile of 9 blocks drawn from two independent random streams. None moves a pass or fail. The largest
(real usg 18, about 1%) is far above the bar in any case.

## The four gaps the implementer named

1. **The second derivation on one night.** It is not enough for "each headline". It re-derives the
   nightly test on real games and nothing about the shuffled or fixed-denominator seasons, and the
   study's CSV re-derivation covers means only. This review closes the bootstrap, season-left-out and
   ratio side. The shuffle and fixed-denominator constructions still have one path (Important 1).
2. **No rate row in the hand-check.** The skill's letter does not require closing it: recipe 5 asks for
   a seeded 30 per season group. The rate eligibility and changes did agree across two paths on one
   night, with `ts_den` shared. A stratified extra of 10 rate rows is cheap and recommended. If it is not
   done, list it under "Not checked" (Minor 3).
3. **The #613 means are not reproduced.** This is not a defect. The real-order nights reproduce exactly
   (same tested counts on all 53 nights in 10 views). The stated reason, "different nights", is wrong,
   and the size of the gap shows the season-block intervals understate the variation between shuffles
   (Important 4).
4. **The minimum rule passes every candidate.** Nothing in the study separates 10, 20 and 40 on the
   no-change bar, and the guide cannot either (0 to 14 listings per test). Only coverage differs, and for
   `ts_pct` 9 and 18 even 10 and 20 test (almost) the same players. 10 is the rule's default, not a finding
   (Important 3).

## Re-review (study fix round 1, `2928ccb3` on `1bca3e39`)

I read:
- `git diff 1bca3e39..2928ccb3` (CSV bodies skipped, except the new `_handcheck_rate.csv`);
- the report's "Study fix round 1" section;
- the two new scripts;
- the re-rendered `.md`, the PR body and `STUDIES.md`.

Checks I ran:
- `render.R --check`: passed, 16:23.
- The new pooled counts, recomputed with my own Python from the nightly CSV:
  - rate tests: real 102, fixed denominator 87, shuffled 62;
  - usg 18: real 402, fixed denominator 5, shuffled 7.

  Both match `crosscheck.summary`. The worst-season means and the season-left-out figures match my
  earlier recomputation.

The report names different views for the worst seasons (pts 9 for shuffle1, ts_pct 9 m10 for fixed
denominators). These are ties at the same means as the ones I named.

### The earlier findings

| Finding | Status | Where |
|---|---|---|
| Important 1: second derivation | ADDRESSED | `change_board_stats.md:485` (shared `ts_den`/`usg_den` named; the 10/9/8 split explained with the p-values); `:486` (property checks of the shuffle and fixed-denominator constructions; denominators from raw rows, difference 0); `:519` (one implementation, under "Not checked") |
| Important 2: rate guide counts | ADDRESSED | `:13` (leads with the pre-registered guide; pooled 102/87/62; "too small to say more per view"); `:70` (listing-count column real/shuffled/fixed beside both ratios); `pr_body.md:7` |
| Important 3: minimum not separated | ADDRESSED | `:11`, `:143`, `:501`; `pr_body.md:6`; players tested per candidate in the minimums table |
| Important 4: #613 re-run | ADDRESSED | `:303` (same nights, same tested players on all 53 nights in 10 views) and the table after it; `:507-510` (ast 18 above this run's family upper end; worst single-season mean as support); `:9` |
| Minor 1: pass-rule sentence | ADDRESSED | `:22` |
| Minor 2: untested nights | ADDRESSED | `:297` (708 of 4500; tested-only maximum 0.19) |
| Minor 3: rate rows in the hand-check, near-miss set | ADDRESSED, with a new labelling point (New 1) | `:487`, `change_board_stats_handcheck_rate.csv`; near-miss set at `:522` |
| Minor 4: numbers as words | ADDRESSED | placeholders or `section` literals (`_literals.csv`: amendment numbers on lines 4 and 28 only) |
| Minor 5: "Skill:" in the PR body | ADDRESSED | `pr_body.md:16` |
| Minor 6: STUDIES.md | ADDRESSED | `STUDIES.md:7` |
| Minor 7: board guard not recorded | ADDRESSED | `:495` (Run log) |
| Minor 8: R process beside the run | ADDRESSED | `:496` |
| Minor 9: optimistic label | ADDRESSED | `:70` column headers |
| Minor 10: fixed-denominator season left out | ADDRESSED | `:273` |
| Minor 11: report errors | ADDRESSED | report, "Study fix round 1", item 11 |

### The fix itself

- **The cross-check avoids the study's computing functions where it must.**
  `tools/change_board_stats_crosscheck.R` has to call `cbs_shuffle_season()` and `cbs_fixed_den()`,
  because it checks what they produce. Every property it reports is computed with its own code:
  - the row signatures and sorted-permutation test;
  - the whole-runs-of-3 search;
  - the per-player totals;
  - the count, sign and FTM ≤ FTA checks.

  The denominators come from the raw columns with its own arithmetic, compared against the loader's
  output. It calls no `cb_test_view`, `cb_shuffle_p` or bootstrap. The write-up calls this "property
  checks, not a second implementation" (`:486`) and lists one implementation under "Not checked"
  (`:519`). That is the honest label.
- **The new figures are bound to keys.** 253 distinct `crosscheck.*` placeholders, the render check
  passes, and the only new literals are amendment numbers.
- **The rate hand-check recomputes on its own.** `tools/change_board_stats_handcheck_rate.R`:
  - checks the data md5s;
  - filters the raw rows with its own rules (regular season, both teams NBA, played minutes, game
    deduplication);
  - computes FTM/FTA and PTS/(2(FGA+0.44FTA)) with its own arithmetic;
  - calls no `cb_*`, `cbs_*` or `hp_*` function.

  It draws 5 ft_pct and 5 ts_pct rows with seed 621 from the 49 distinct rows. All 10 agree on rates,
  minimums and direction.
- **Wording:** one claim is still a little stronger than its counts (New 4).

### New findings (all Minor)

1. **The rate rows are an automated check, not a hand-check.** The script fills each verdict by a
   tolerance test; nobody read the rows. Recipe 5 says such rows belong in an "automated check" table.
   It is still called a hand-check at `change_board_stats.md:487`, `:514` ("Both hand-checks were read
   by …"), in the report's "0 of 40 over both hand-checks", and in `STUDIES.md:7` ("plus 10 of 10 rate
   rows"). Relabel it "automated check of 10 rate rows, 10 of 10 agree". Keep the 30 read rows as the
   hand-check.
2. **A stale line:** `change_board_stats.md:490` still says "Independent review: dispatched by the
   controller after this write-up". Point it to `change_board_stats_review.md` and its verdict.
3. **The script header claims more than the code checks.** `tools/change_board_stats_crosscheck.R:12-13`
   says that for usage FGA, FTA and TOV are each conserved. The code checks only the total of the usage
   numerator `usg_num`. Either check the three parts or correct the comment. The write-up's claim
   ("numerator totals conserved") is right as it stands.
4. **"Somewhat more than chance" needs its caveat beside it** (`change_board_stats.md:13`). The pooled
   102 against 87 and 62 comes from 18 overlapping tests with no interval, and the fixed-denominator
   figure is close to the real one. Say "more than on the no-change runs (102 against 87 and 62;
   overlapping tests, no interval)", or drop "than chance". The PR body (`:7`) phrases it safely.
5. **The PR body's source list is incomplete.** `pr_body.md:16` lists the files the write-up is
   rendered from, but not `change_board_stats_crosscheck.json` or `change_board_stats_handcheck_rate.csv`.

### Re-review verdict

**All earlier findings are addressed, and there is no new Critical or Important finding.** There are 5
new Minor items, listed above. Fixing them would not change any figure or verdict.
