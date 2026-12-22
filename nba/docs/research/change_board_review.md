# Change board study: independent review (NBA_analytics#613)

Reviewer: an agent session that did not write the study (stat-study v1.3, section 10). Reviewed:
commits `2ffd276c..c9af9719` on `feat/change-board`, the approved design
(`2026-12-21-change-board-design.md`, "The test", "When the change started", "Validation before launch"),
the Task 3 brief and report, the rules, results, CSVs, scripts and rendered files. The recomputation
below used my own R code on the committed CSVs (no `cb_*` function, no study script). Nothing was
fetched; no other file was edited.

## Findings

### Critical

None. Every headline recomputes exactly from the committed CSVs, and the order of operations holds
(see "Order of operations").

### Important

1. **The displayed date range covers the true start about half the time, and the headline does not say
   so.** (`change_board_results.json` `secondary.dating.true_in_range` = 60 of 124, share 0.48;
   `change_board.md` "Secondary: dating planted changes", "What could be shown"; `change_board_pr_body.md`
   "Dating".) The page shows a 10th to 90th percentile range ("between X and Y"), which a reader takes as
   roughly 80% coverage; on planted changes it held the true start in 60 of 124. The write-up reports
   this once, labelled exploratory, yet still recommends "dates ... with the range", and neither the
   Answer nor the PR body mentions it. The DATE rule itself is applied as the design says (pooled median
   1 game; its whole interval 1 to 2 is at or under 3; optimistic, 9 season blocks), so "date" is the
   honest result of the pre-set rule. But it rests on 124 listed of 1,633 planted, the 90th percentile
   (8.7, interval 6.0 to 14.8) is past the week cut, and per view: stl 18 median 11 (4 listed),
   blk 18 median 11 (2 listed), blk 9 none listed (0 of 130), fg3m 9 and 18 and ast 9 at the cut (3).
   Fix: put the range coverage (60 of 124) and the per-view spread in the Answer and the PR body, so
   the owner decides on the range display (show, widen, or drop it) with it in view.

2. **Role-change listings are not measured, and the issue is wider than "rare stats".**
   (`change_board.md` "Limits", first bullet; `change_board_handcheck.csv` row
   `2024|2024-01-09|fg3m|18|4222252`; `R/change_board.R` `cb_shuffle_p()`.) The shuffle test's null is
   that a player's (stat, minutes) game pairs are interchangeable. A minutes shift alone breaks that,
   whatever the per-minute level does. I checked the hand-check case by hand: 1 three in 324 earlier
   minutes, 0 in 572 recent. With the three outside the drawn "recent" set, a shuffle is at least as
   extreme only if its recent minutes reach about 572, which only the actual top-minutes split does;
   with the three inside, the drawn set's minutes must fall to about 324 or less, also rare. So
   p = 1.5e-5 comes from the minutes split, as the implementer says. The characterisation is right, but
   the scope is not measured. 43 of 580 listed real rows have a minutes-per-game change of 8 or more,
   and 16 have a zero rate on one side (11 blocks, 5 threes). Both no-change runs move minutes together
   with the stats, so neither can see this; they do not test the design's anti-goal "a role change
   presented as better play". Suggest, as an owner decision (not a change to this study): before launch,
   a check that keeps each player's real minutes in real order and redraws the stat at a constant
   per-minute rate (for example, the season total spread over games in proportion to minutes). Then
   count what the board lists.

3. **The anti-goal concern is missing from the headline verdict.** (`change_board.md` "Answer",
   "Secondary: the real games", "What could be shown"; `change_board_pr_body.md` "No change (primary)".)
   "Study verdict: show" is the correct pre-set verdict: the rules' verdict depends only on the
   no-change bar. But the design also names an anti-goal: "more than about 1 in 10 listed players there
   by chance". By the study's own exploratory ratio, paired on the same 53 nights (finding 4), every
   9-game view is above 1 in 10 (blk 9 0.14 to fg3m 9 0.63), and stl 18 is 1.50. That also bears on
   the page's planned "about 1 in 10 of whom may still be luck" line. The write-up says this only under
   "What could be shown", and the PR body not at all. Fix: one sentence in the Answer and in the PR body.

### Minor

4. **The exploratory chance ratio compares different nights.** (`tools/change_board_study.R`
   `explore`; `change_board.md` last column of the real-games table.) It divides the shuffled mean over
   100 nights (every 14 days) by the real mean over 53 nights (every 28 days). Paired on the same 53
   nights: stl 9 0.58 (shown 0.84), stl 18 1.50 (1.59), fg3m 9 0.63 (0.50), reb 9 0.43 (0.35),
   blk 9 0.14 (0.38), pra 18 0.05 (0.06). The conclusions keep their direction. But "the steals views
   list about as many players on real games as on shuffled seasons" holds for stl 18 only; stl 9 is
   about 0.6.

5. **The primary means include nights when no one was eligible.** 266 of the 1,400 shuffled
   view-nights tested 0 players: early season, because eligibility needs n + 10 games and 15+ minutes in
   both stretches. These nights count as zeros in every mean and in "138 of 1,400". Over nights with at
   least one player tested, the largest view mean is 0.25, still far under the bar. Say so beside the
   primary.

6. **The "Limits" reason for low listing of planted changes is not supported by the data.**
   (`change_board.md`: "listed ones, which tend to be changes that began inside the window".) In
   `change_board_planted.csv`:
   - Share listed: 8.5% when the true start is within the window, 6.9% when it is not.
   - Median true games since: 16 for listed plants, 15 for unlisted ones.

   Listing is low at the planted size whatever the start. The planted size is the median listed real
   change, and the listing step selects real changes for being large, so this median likely runs high.
   Reword the sentence, or drop it.

7. **"The 2026-27 season was not read"** (`change_board.md` "Question"). The script `readRDS()`s the
   whole `player_box_2024_2026.rds` and drops rows outside the nine seasons (`raw$season %in% SEASONS`)
   before cleaning. Nothing of 2026-27 is computed or printed (also true of `change_board_rederive.R`
   and `change_board_handcheck.R`). "Loaded and dropped before cleaning", as the Data section says, is
   the accurate wording.

8. **The second derivation's "night fixed before any result was seen" cannot be checked from history.**
   `tools/change_board_rederive.R` was first committed in `f1d7753d`, after the results commit
   `5b501654`. The report says so ("committed after"), but the write-up states the claim without that
   caveat.

9. **Night thinning departs from the approved design.** The design says every 7 days; the study used 14
   days (no-change runs) and 28 days (real order and planted). This was recorded in the rules commit
   before the run and is disclosed, so it is acceptable. It is still a departure from the approved
   design, not just a runtime setting, and the owner should see it named as one; the report does name
   it. No further action.

10. **The PR body's headlines lack intervals and counts.** The 0.19 appears without "100 nights" or its
    interval (0.10 to 0.29, optimistic, 9 blocks). Median error 1 appears without its interval and block
    count. That fails the writeup-template checklist line "every headline has an interval and block
    count".

11. **Cosmetic:** rendered verdict strings start sentences in lowercase ("pass: 1 or fewer ...",
    "lists players on real games.", "the two no-change runs differ ...").

### Implementer's concerns, assessed

- **Rare stat plus minutes change (Hartenstein fg3m 18):** correctly characterised as a property of the
  test (finding 2), but the scope is wider than rare stats and is not measured.
- **Steals list about as much on real as shuffled data:** true for stl 18 (paired 1.50); overstated for
  stl 9 (paired 0.58, not 0.84) (finding 4).
- **Board empty before January:** correct. November lists 0 on all 112 real view-nights, and December's
  mean is 0.07 (range 0 to 2). The cause is eligibility: a view needs n + 10 player games, and the
  18-game views need 28, which most players reach in late December. The 150-game league gate is not
  what holds the board empty. Expect the same in production each autumn.
- **Listing near the cut depends on shuffle draws:** correct, and the size is plausible. The three extra
  rows in the second derivation differ in p between the two paths by about 2 combined Monte Carlo
  standard errors or less at 200,000 shuffles.

## Recomputation (own R code on the committed CSVs)

| Figure | Study | Recomputed | Result |
|---|---|---|---|
| No-change mean per view, highest (stl 9) | 0.19 | 0.19 | match |
| No-change means, all 14 views | 0.07 to 0.19 | 0.07 to 0.19 (each view equal) | match |
| No-change nights per view | 100 | 100 | match |
| View-nights with anyone listed | 138 of 1,400 | 138 of 1,400 | match |
| Per view, nights with anyone | 6 (pts 18, fg3m 18) to 16 (stl 9) of 100 | 6 to 16, same views | match |
| Each season left out, worst | 0.21 (without 2017, stl 9) | 0.2135 (without 2017, stl 9) | match |
| 3-game runs minus single games, largest | +0.27 (fg3m 18) | +0.27 (fg3m 18), 1,400 paired rows | match |
| Real-order listed rows | 580 | 580 | match |
| Real-order nights / view-nights | 53 / 742 | 53 / 742 | match |
| Real mean per view, range | 0.11 (stl 18) to 2.21 (ast 18) | 0.113 to 2.208, same views | match |
| By month, median and range | Nov 0 (0-0), Dec 0 (0-2), Jan 0 (0-6), Feb 0 (0-9), Mar 0 (0-23), Apr 1 (0-8), May 0 (0-5) | identical | match |
| Planted / listed in direction / wrong direction | 1,633 / 124 / 0 | 1,633 / 124 / 0 | match |
| Median dating error | 1 game | 1 | match |
| 90th percentile dating error | 8.7 | 8.7 | match |
| Exact / within 3 / within 7 | 35 / 91 / 110 | 35 / 91 / 110 | match |
| True start inside shown range | 60 of 124 | 60 of 124 | match |
| Zero rate on one side, real listed | 16 (11 blk, 5 fg3m) | 16 (11 blk, 5 fg3m) | match |
| Interval: stl 9 primary, season blocks (own block bootstrap, 2,000 resamples) | 0.10 to 0.29 (9 blocks) | 0.10 to 0.28 | match within resampling noise |
| Interval: ast 18 primary, season blocks | 0.07 to 0.31 | 0.07 to 0.30 | match within resampling noise |
| Interval: median dating error, season blocks | 1 to 2 (9 blocks) | 1 to 2 | match |
| Interval: 90th percentile, season blocks | 6.0 to 14.8 | 6 to 14 | match within resampling noise |

Rendered files: `Rscript tools/change_board_render.R --check` printed "render check passed" (exit 0).
Spot-checked against `change_board_results.json` by key; every value matches the write-up:

| Key | Value |
|---|---|
| `primary.max_mean` | 0.19 |
| `primary.max_view` | stl 9 |
| `primary.max_season_high` | 0.3077 (shown 0.31) |
| `primary.nights_any_total` | 138 |
| `primary.view_nights` | 1400 |
| `checks.shuffle3.max_abs_diff` | 0.27 |
| `checks.season_left_out.worst` | 0.2135 (0.21) |
| `secondary.real.listed_rows` | 580 |
| `secondary.dating.planted` | 1633 |
| `secondary.dating.listed` | 124 |
| `secondary.dating.p90_error.estimate` | 8.7 |
| `secondary.dating.true_in_range` | 60 |
| `audit.runtime_minutes` | 67 |
| `primary.by_view[1]` blocks | 9 season / 50 season-month |

## Order of operations

- The rules commit `2ee904d1` (21:13) precedes the script `afbad4f1` (21:18) and the results `5b501654`
  (22:26, after a 67-minute run). The 14/28-day thinning, the 4 processes and the synthetic timing are
  in the rules commit.
- `R/change_board.R` was last changed in `2ffd276c`, the rules commit's parent, so the board is
  unchanged.
- `audit.source_commit` = `afbad4f1b346803a44b2d1a2f1cfad2d37dde068`, the script commit. The script
  stops on `git status --porcelain --untracked-files=no` output and writes the commit itself.
- md5 of the seven files in the player-trends study cache: all seven equal the rules and
  `tools/hot_players_reliability.R`. `player_box_2020.rds` (different md5) is not listed and not read.
- 2026-27 rows are dropped by `raw$season %in% SEASONS` right after `readRDS()`, before cleaning
  (finding 7 is about wording only).

## Method against the design

- **No-change shuffle:** a per-player, single-game shuffle of whole stat lines (minutes and the seven
  stats) across the player's own dates, which is what the design asks.
- **The board's test:** `cb_test_view()` as built, called unchanged:
  - 2,000 shuffles, then a fresh 200,000 when p < 0.01;
  - two-sided, with +1 in the numerator and denominator;
  - BH at 0.10 per view;
  - eligibility n + 10 games, 15+ minutes a game in both stretches, a game within 14 days;
  - first night at 150 league games.
- **3-game runs:** cut per player in date order, the last run may be shorter; as the design says.
- **Planted equivalence:** checked on one view (2017, 2016-12-12, pra 9, 218 players): same p-values
  and listed set; shown failing once.
- **Dating rule:** applied as written. See findings 1 to 3 for what the verdict leaves out.

## Wording

- **Banned terms:** I grepped `change_board.md` and `change_board_pr_body.md` for the repo's banned
  betting terms and for causal and forecast words (because, caused, due to, leads to, drives, will,
  breakout, significant). No hits.
- **Counts beside rates:** present in the write-up.
- **Block counts and "optimistic":** given beside the season-block intervals (9 blocks). The
  season-month intervals use 50 and 33 blocks, over 30, so no label is needed.
- **Exception:** the PR body's headlines (finding 10).

Review verdict: fixes needed before the owner sees it

## Re-review (fix round 1)

Scope: commit `60e7fae3` (diff `a321313d..60e7fae3`, 8 files). Same reviewer, same rule: my own R code
on the committed CSVs, no `cb_*` function and no study or addendum script used for the figures.

| Finding | Verdict | Evidence |
|---|---|---|
| 1 (date-range coverage, per-view dating) | ADDRESSED | Answer and PR body "Dating" now give 60 of 124, stl 18 median 11 (4 listed), blk 18 median 11 (2), blk 9 0 of 130, fg3m 9/18 and ast 9 at the cut. They also state that the owner decides to show, widen or drop the range. |
| 2 (role-change listings) | ADDRESSED | "Limits" rewritten: the null is that games are interchangeable, and a minutes shift alone breaks it. Gives 43 of 580 with a change of 8+ minutes per game and 16 with a zero rate on one side. Says neither no-change run tests the anti-goal. The fixed-minutes check is listed as an open owner decision, in "Not checked" and in the PR body. |
| 3 (anti-goal in the headline) | ADDRESSED | New Answer paragraph and PR body bullet: 10 of 14 views above one in ten, by the paired guide. States that the pre-set verdict does not move, and refers the page's "one in ten" sentence to the owner. |
| 4 (chance ratio on different nights) | ADDRESSED | The table column is now paired on the same 53 nights; every row equals my recomputation. The prose is corrected: stl 18 1.50, stl 9 0.58. |
| 5 (empty view-nights in the means) | ADDRESSED | Answer and PR body: 266 of 1,400 view-nights had nobody tested; over the rest the largest mean is 0.25 (stl 18). |
| 6 (unsupported "inside the window" reason) | ADDRESSED | Replaced with 61 of 719 (start inside the window) and 63 of 914 (before it), plus the note that the planted size is selected and may run high. |
| 7 ("2026-27 not read") | ADDRESSED | Now "loaded and dropped before cleaning; nothing of it was computed or printed". |
| 8 (second-derivation night not checkable) | ADDRESSED | Verification now adds "the script was committed after the results, so the history cannot show it". |
| 10 (PR body intervals and counts) | ADDRESSED | 0.19 with 100 nights and 0.10 to 0.29 (optimistic, 9 season blocks); the median error with 1 to 2 (9 blocks); the ast 18 interval; 100 paired nights for the 3-game check. |

Recomputed addendum figures (own code, committed CSVs), all **match**
`change_board_addendum.json` and the rendered text:
- **Paired-night ratios** (14 views): pra 9 0.20, pra 18 0.05, pts 9 0.19, pts 18 0.04, reb 9 0.43,
  reb 18 0.02, ast 9 0.25, ast 18 0.06, fg3m 9 0.62(5), fg3m 18 0.15, stl 9 0.58, stl 18 1.50,
  blk 9 0.14, blk 18 0.19. 10 of 14 views are above 0.1.
- **Empty view-nights:** 266 of 1,400 had nobody tested. The largest mean over tested nights is
  0.2466, in stl 18.
- **Role changes:** 43 of 580 listed rows with a minutes change of 8 or more; 16 with a zero rate on one
  side.
- **Range coverage:** the true start was inside the shown range in 60 of 124.
- **Listing by start:** 61 of 719 listed when the true start is inside the window, 63 of 914 when it is
  before it. Median true games since: 16 listed, 15 not listed.
- **Per-view dating spread:** as in `results.json` `secondary.dating.by_view`.

Checks run:
- `Rscript tools/change_board_render.R --check`: "render check passed" (exit 0). This review file is not
  part of the render check; the check covers only `change_board.md` and `change_board_pr_body.md`.
- `Rscript tools/change_board_addendum.R --selftest`: the planted error is caught, and the script passes
  on clean inputs.
- Banned-word grep of the rendered files: no hits.

New findings in this diff: none.

Deferred (not from this diff):
- Finding 9 (night thinning named as a design departure) and finding 11 (lowercase verdict strings),
  both deferred by the coordinator.
- `change_board.md` still says "Independent review: pending" (Verification and "Not checked"). These
  lines predate the diff and should be updated when the review is final.

Review verdict: write-up stands

## Review of the fixed-minutes check

Scope: commits `53969091..a6fb1cca`, which add:
- `ab336568`: rules Amendment 1;
- `2c7b6eb5`: `tools/change_board_minutes_check.R`;
- `a628da3d`: results;
- `2b5a27d5`: `tools/change_board_minutes_rederive.R`;
- `a6fb1cca`: write-up and PR body.

Design reference: the owner's "Amendment 1" section of `2026-12-21-change-board-design.md`, item 2.

I used my own R code on the new CSVs. For one night I also wrote my own reimplementation from the raw
box file: my own redistribution, eligibility, shuffles and BH. It shares only the loader
(`hp_clean_box()`) and the `HP_*` constants, and calls no `cb_*` function and no study script.

### Order of operations and method: what holds

- **Commit order:** Amendment `ab336568` (00:36:02) precedes the script `2c7b6eb5` (00:37:08). The
  results `a628da3d` (00:58:15) are consistent with a 19.5-minute run that started after both.
- **Source commit:** `audit.source_commit` = `2c7b6eb5e95d07c4fb53674b0eb18942193dff3a`, the script
  commit. The script stops on uncommitted tracked changes and checks the md5s.
- **The board is unchanged:** `R/change_board.R` has not changed since `2ffd276c`, and
  `cb_test_view()` is called unchanged.
- **The script matches the amendment:**
  - real games, dates and minutes stay in real order;
  - per player-season and per stat, one `rmultinom(1, S, prob = min / sum(min))` draw;
  - players in sorted-id order, stats in the amendment's order;
  - `pra` is drawn from its own total;
  - seed `613 + 1000 * (season - 2000) + 5`, set once per season;
  - six stats x 9/18;
  - nights are `season_nights(real, 14)`, identical to the primary's 100 nights (set-equal, checked);
  - the nightly seed is unchanged;
  - bootstrap `set.seed(613)`, 1,000 resamples, season and season-month blocks;
  - 2026-27 rows are dropped right after `readRDS()`, and the CSV's latest season is 2026.
- **My reimplementation reproduces the draw:** for season 2018 it gives the same per-player data. On
  2018-02-13, reb 18: the same 239 players tested, and `change36` identical for all 10 listed rows.
  With my own 20,000-shuffle p values, BH lists 9 of those 10. The tenth (`4251`) is at p 0.0042,
  just past its cut, which is Monte Carlo noise at the boundary.

### Findings

**Critical:** none.

**Important**

1. **The header and the PR body now name the wrong rules commit for the first run.**
   (`change_board.md` line 3; `change_board_pr_body.md` "Write-up" line; `tools/change_board_render.R`
   line 99.) The header now reads "Source commit `afbad4f1...` Rules commit `ab336568...`", but
   `afbad4f1` ran under the rules commit `2ee904d1`. `ab336568` is Amendment 1, committed after that
   run. The render takes the "rules commit" from `git log -1` of the rules JSON, so the amendment
   commit silently replaced the original. This misstates the order of operations that the skill's
   receipt exists to show.
   Fix: give both commits, "rules `2ee904d1`; Amendment 1 `ab336568`", for example by binding the
   original to the first commit that touched the file, or to a value stored in the results JSON.

2. **"A role change alone rarely gets a player listed" stands in the Answer without the secondary (a)
   caveat.** (`change_board.md` Answer, and the "Limits" line "no view goes above the bar".)
   - **Where it is honest:** in absolute terms. Every view is at 0.20 a night or less. In 10 of 12
     views the fixed-minutes mean is at or below, or within 0.04 of, the shuffled-season mean for the
     same view:
     - pra 18: 0.06 vs 0.12;
     - ast 9: 0.10 vs 0.16;
     - pts 18: 0.11 vs 0.07.

     So a role change at a constant level adds little beyond chance listings. The exceptions are
     fg3m 18 (0.17 vs 0.08) and reb 18 (0.20 vs 0.08), and reb 18's excess is one night (finding 3).
     Among the 142 fixed-minutes listed rows, only 10 have a minutes change of 8 or more.
   - **What it leaves out:** the share of the list. Secondary (a) puts 8 of 12 views above one tenth of
     the real-games mean: blk 9 0.36, fg3m 18 0.35, fg3m 9 0.31, reb 9 0.29, reb 18 0.21, blk 18 0.19,
     pts 9 0.15, pra 9 0.13. That includes three of the 18-game views (threes, rebounds, blocks), and 18
     games is the board's default window.

   The PR body gives (a) one bullet later, but the write-up's Answer does not. The reader takes "rarely"
   as "the list is rarely role changes", which (a) does not support for those views.
   Fix: one clause in the Answer, for example "rarely in absolute terms (at most 0.20 a night, about as
   often as chance alone), but in 8 of 12 views such listings would be more than one in ten of what the
   board lists on real games".

**Minor**

3. **The busiest view is one night of one draw.** reb 18's 0.20 is 10 listings on a single night
   (2018 season, 2018-02-13); the other 99 nights give 10 more, so without that night it is 0.10. That
   night lists 15 of the 142 rows across all views.
   - I reproduced it independently (above). On that night 10 of 239 players have p < 0.005, against
     about 1.2 expected.
   - Redrawing the redistribution with another seed, the same night gives 1 with p < 0.005 and 11
     with p < 0.05.
   - So it belongs to this one multinomial draw. The intervals resample nights, not draws, so they do
     not carry draw-to-draw variation.

   The write-up says "one night that listed 10" but does not say that it halves the headline view or
   that it is specific to the draw. The pass does not depend on it.

4. **The second derivation of the fixed-minutes check re-aggregates the CSVs only.**
   `tools/change_board_minutes_rederive.R` recomputes the means, ratios and counts. It does not
   recompute any night's list on another path, as the first study's `change_board_rederive.R` did. My
   one-night reimplementation (above) fills that gap for one view-night. Record it, or add one in the
   script.

5. **The amendment states "00:40", but its commit is at 00:36:02** (`change_board_rules.md` and
   `.json`, `amendment_1.time`). This is cosmetic; the commit order is what counts, and it holds.

6. **"Not checked" will be stale.** It says the review of the fixed-minutes section is "separate, not
   part of `change_board_review.md`", but this section is in that file. The earlier stale "Independent
   review: pending" lines are fixed (Verification and PR body "Checks").

### Recomputation (own code, new CSVs)

| Figure | Study | Recomputed | Result |
|---|---|---|---|
| View-nights / per view | 1200 / 100 | 1200 / 100 | match |
| Per-view means (12) | pra 0.12/0.06, pts 0.08/0.11, reb 0.13/0.20, ast 0.10/0.13, fg3m 0.13/0.17, blk 0.09/0.10 (9/18) | identical | match |
| Busiest view | reb 18, 0.20 | reb 18, 0.20 | match |
| View-nights with anyone / tested nobody / listed total | 119 / 228 / 142 | 119 / 228 / 142 (= rows in listed CSV) | match |
| Each season left out, worst | 0.23 | 0.2273 (without 2025) | match |
| Paired nights / rows | 53 / 636 | 53 / 636 | match |
| (a) ratios, range | 0.02 to 0.36 | 0.019 (pra 18) to 0.357 (blk 9) | match |
| (a) views above 0.1 | 8 of 12 | 8 of 12 | match |
| (a) per view | as in the write-up table | identical (pts 18 0.092, ast 9 0.088, ast 18 0.077 below 0.1) | match |
| (b) listed rows / change of 8 or more minutes per game / zero on one side | 142 / 10 / 15 | 142 / 10 / 15 (zero side: 6 blk, 9 fg3m) | match |
| Interval: reb 18, season blocks (own bootstrap, 2,000 resamples) | 0.04 to 0.47 (9 blocks) | 0.04 to 0.46 | match within resampling noise |
| Interval: reb 18, season-month blocks | 0.04 to 0.45 | 0.04 to 0.45 (50 blocks) | match |

### Checks run

- `Rscript tools/change_board_render.R --check`: "render check passed" (exit 0). This review file is not
  in the render check.
- `Rscript tools/change_board_minutes_rederive.R`: passed, with the same figures.
- **Rendered text against the JSON:** the new write-up section, the Answer sentence (0.20, reb 18,
  0.47) and the PR body section (0.04 to 0.47, 0.23, 8 of 12, 0.02 to 0.36, 10 of 142, 15) match
  `change_board_minutes_results.json`.
- **Wording:** the banned-word and causal-word grep of both rendered files found no hits. Counts are
  beside rates, and season-block intervals are marked "optimistic, 9 blocks". "Pass" is the pre-set
  bar's word, not a comparison.

Deferred (not from this diff): findings 9 and 11 of the first review (coordinator's choice).

Review verdict: fixes needed before the owner sees it

## Re-review (fixed-minutes fixes)

Scope: commit `26a051b5` (diff `1f659b61..26a051b5`, 6 files: the write-up and its template, the PR body
and its template, the literals, and `tools/change_board_render.R`).

| Finding | Verdict | Evidence |
|---|---|---|
| Important 1 (wrong rules commit) | ADDRESSED | Header: first run `afbad4f1` with rules `2ee904d1`; fixed-minutes `2c7b6eb5` with Amendment 1 `ab336568`. The PR body gives the same pairs. See "Rules commits" below. |
| Important 2 ("rarely" without the share caveat) | ADDRESSED | The Answer, the fixed-minutes "Result", Limits and the PR body now say "rare in absolute terms (at most 0.20 a night, and in 10 of 12 views no more than 0.04 a night above the shuffled-season mean), but in 8 of 12 views ... more than one in ten of what the board lists on real games, including 3 of the 18-game views (reb, fg3m, blk)". The shuffled comparison is labelled exploratory. |
| Minor 3 (one night of one draw) | ADDRESSED | Write-up and PR body: 2018-02-13 listed 10, against 10 over the other 99 nights; 0.10 without it. They also say the intervals resample nights, not draws, and that the pass does not depend on that night. |
| Minor 4 (rederive re-aggregates only) | ADDRESSED | Verification and the PR body say the script re-aggregates the CSVs only. They name the reviewer's one-view-night independent reimplementation (2018-02-13, reb 18). |
| Minor 5 (amendment time) | ADDRESSED | The write-up gives the commit time 00:36:02 and notes the amendment's own later time; the rules are left unedited, which is correct. Minor wording nit, not a finding: "written before the commit" sits oddly beside a later clock time, but nothing rests on it. |
| Minor 6 (stale "Not checked") | ADDRESSED | Now points to this file's section and states that only one view-night was recomputed on an independent path. Verification and PR body "Checks" are updated the same way. |

**Rules commits.** The render now binds them in a way that later edits cannot move:
- The first run's rules commit is the commit that added the rules JSON
  (`git log --diff-filter=A` → `2ee904d1`).
- Amendment 1 is the commit that added `amendment_1` (`git log -Samendment_1`, oldest → `ab336568`; it
  is the only commit with that change).
- `receipt_problems()` requires each rules commit to be an ancestor of its run's source commit,
  Amendment 1 not to be an ancestor of `afbad4f1`, and the two commits to differ.
- `--selftest` swaps the two commits and catches it (4 problems).

**My recomputation of the new figures from the CSVs** (unchanged from the previous section):

Fixed-minutes mean minus shuffled-season mean, per view:

| View | 9 games | 18 games |
|---|---|---|
| pra | -0.03 | -0.06 |
| pts | -0.01 | +0.04 |
| reb | -0.01 | +0.12 |
| ast | -0.06 | -0.04 |
| fg3m | -0.02 | +0.09 |
| blk | -0.01 | +0.03 |

- 10 of 12 views are at or below +0.04, which matches; the exceptions are reb 18 and fg3m 18.
- The 18-game views above 0.1 of the real mean are reb 0.21, fg3m 0.35 and blk 0.19 (3 views; pts 18 is
  0.09). This matches.
- reb 18: 10 listed on 2018-02-13, 10 over the other 99 nights, 0.10 without that night. This matches.

**Checks**
- `Rscript tools/change_board_render.R --check`: "render check passed" (exit 0).
- `--selftest`: SELFTEST PASSED. The baseline has 0 problems, and all five planted errors are caught,
  including the new swapped-rules-commits case.
- The banned-word and causal-word grep of both rendered files found no hits.
- This review file is not in the render check.

**New breakage in this diff:** none.

**Deferred:** findings 9 and 11 of the first review (coordinator's choice).

Review verdict: write-up stands
