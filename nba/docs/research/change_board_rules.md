# Change board: past-seasons check, rules (2026-12-21)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#613 (seed 613). Design:
`docs/superpowers/specs/2026-12-21-change-board-design.md`, sections "The test", "When the change
started" and "Validation before launch". Written and committed before any figure of this study is
computed on real games. The machine-readable copy is `change_board_rules.json`; where the two differ,
the JSON governs.

## Question

When no player has really changed, how many players does the Change board list on a night? And when a
player has changed, how far off is the board's estimate of when the change began?

- **Unit:** one view on one night (a view is one stat and one window: 7 stats x windows of 9 and 18
  games = 14 views). The blocks for intervals are seasons and season-months (below).
- **Population:** NBA regular season, 2016-17 to 2025-26 without 2019-20 (shutdown and bubble): nine
  completed seasons (ESPN season 2017, 2018, 2019, 2021, 2022, 2023, 2024, 2025, 2026). The 2026-27
  season is not read, computed or printed (its rows are dropped from the 2024-26 file before cleaning).
- **The board, as built:** `R/change_board.R` from Tasks 1-2 at the rules commit, unchanged:
  `cb_test_view()` (eligibility `cb_eligible()`, per-minute rates `cb_rates()`, shuffle p
  `cb_shuffle_p()` with 2,000 shuffles then 200,000 when p < 0.01, Benjamini-Hochberg at 10% per view)
  and `cb_start()` (1,000 resamples) for dating. The study calls these; it does not change them.

## Nights

In each season, the first night is the first date on which the cleaned box (`hp_clean_box()`) holds
150 distinct regular-season games (`HP_MIN_LEAGUE_GAMES`). The design says every 7 days.

**Runtime decision (made here, before any real run; not an amendment).** One night was timed on
synthetic data shaped like a season (450 made-up players, no real games read): 16 s at day 60, 63 s at
day 120, 114 s at day 165 under no change, most of it the 200,000-shuffle second step (about 1.7 s per
test). With 7-day nights, three full runs over nine seasons would take well over 10 hours, so:
- seasons run in parallel R processes, at most 4 at once (does not change any result);
- **no-change runs** (both kinds of shuffle): every **14** days from the first night through the season's
  last regular-season date;
- **real-order run and planted changes:** every **28** days (the 1st, 3rd, 5th ... of the 14-day nights),
  because real changes send many more tests to the 200,000-shuffle step.

## Runs

1. **No change, single games (primary):** in each player-season, the player's games keep their dates
   but the stat lines (minutes and all seven stats together) are shuffled across those dates once
   (seeded), which removes any real change. The board is then run on each night.
2. **No change, 3-game runs (check):** as 1, but the season's games, in date order, are cut into runs
   of 3 (the last run may be shorter) and the runs are shuffled. The nightly test is unchanged and still
   shuffles single games.
3. **Real order (secondary):** the board on the real games.
4. **Planted changes (secondary):** on the run-1 shuffled seasons, on the 28-day nights, in every view,
   3 eligible players are drawn at random (seeded). For each, a true start is drawn uniformly from the
   candidate starts `cb_start()` itself searches (3 to 40 games back, never leaving fewer than 10
   earlier games). Direction up or down with equal chance. The stat in the games from the true start on
   is multiplied by f = 1 +/- m / e, where e is the player's per-36 rate in the games before the true
   start and m is the **median |change per 36| of the rows listed in that view in run 3** (all seasons
   and nights pooled). If e = 0 the player is skipped and counted; if a down change would make f <= 0 it
   is planted up instead and counted. Minutes are not changed, so eligibility is unchanged. The other
   players keep their run-1 p-values (same data, same seed); the planted players' p-values are computed
   with `cb_shuffle_p()` called exactly as `cb_test_view()` calls it, and Benjamini-Hochberg is redone
   over the whole view. An automated check runs `cb_test_view()` itself on one planted night and view
   and requires the same p-values and listed set. For every planted player listed in the planted
   direction, `cb_start()` (sign = planted direction) gives the estimated start; **dating error** =
   |games since (estimate) - games since (true start)|, in games. A view with no listed row in run 3
   has no m and is not planted (reported).

## Primary

Mean number of players listed (Improved plus Slumped) per view per night in run 1, over all nights of
all nine seasons, for each of the 14 views. **Pass: the mean is 1 or less in every view.** Also
reported: the share of nights with anyone listed, as a count ("k of N nights"), per view. A failure is
reported to the owner and blocks launch until the owner decides; the method is not changed by this
study.

## Secondary

- Real-order listed count per view per night (run 3): median and range by calendar month (October to
  April, plus May for 2020-21), and overall per view.
- Dating error on planted changes (run 4), pooled over views: median and 90th percentile, in games,
  with the number of planted changes, the number listed in the planted direction, and per view.
- **Display rule (from the pooled median dating error):** 3 games or fewer: show the date; 4 to 7: show
  the week ("week of Dec 1"); more than 7: show only the month.

## Checks (pre-set)

- **3-game runs:** run 2 against run 1, per view: mean listed per night (run 2 minus run 1, nights
  paired). If they differ by more than 1 listed player a night in any view, it is reported to the
  owner.
- **Each season left out in turn:** the primary mean per view recomputed without each season; reported
  for every season, with the season named if dropping it moves any view above 1.
- **Planted-check equivalence:** described under run 4, shown failing once on a planted error.

## Intervals and blocks

95% intervals by block bootstrap over nights grouped in blocks, 1,000 resamples (descriptive work),
for every headline mean, difference and dating-error figure. Blocks (`blocks`): **season** (9 blocks,
labelled "optimistic interval: 9 blocks") and **season-month** (about 50 blocks). Both are reported;
the season block is the one that holds many games of each team and player. A share of nights is given
with its count and the season-block interval.

## Smallest difference that matters

1 listed player per view per night: the design's no-change bar and its 3-game-run threshold. For the
dating error, the display-rule cut points (3 and 7 games) are the differences that matter.

## Verdict

- Primary pass and no check reported: **show** (the board may launch when the owner agrees).
- Primary fail: **do not show** until the owner decides.
- Run 3 nearly always zero (median 0 in every view and month): reported; the owner decides whether to
  keep the board.

## Scores already known (`known_scores`)

None. No Change-board figure on any of the nine seasons has been computed or seen. Tasks 1-2 ran only
on made-up players. The timing above ran on synthetic data. The Hot Players reliability study read the
same files, but measured other quantities (split-half r of window averages).

## Data (`data_files`)

The seven files from `tools/hot_players_reliability.R`, read-only from the player-trends study cache
(`HP_BOX_DIR`), md5 as listed in the JSON. `player_box_2020.rds` is not read. Nothing is fetched. The
script stops if a file is missing or its md5 differs. Loader: `readRDS()` then `hp_clean_box()`
(`R/hot_players.R`).

## Rehearsal

Synthetic seasons generated by the study script when `CB_SYNTHETIC=1`, written to a temporary folder;
`CB_N_BOOT` shrinks the shuffle and resample counts and is refused unless `CB_SYNTHETIC=1`. No dry run
on real games.

## Seeds

All from 613: season shuffle `613 + 1000 * (season - 2000) + run` (run 1 or 2); nightly test seed
`613 + days since 2000-01-01` (date-based, like production); plant draws `613 + 1000 * (season - 2000) + 4`;
bootstrap `set.seed(613)`.

## Base

Branch `feat/change-board` on top of `main`; not stacked on an unmerged PR.

## Amendment 1 (2026-12-22, 00:40)

Owner, 2026-12-22, "Yes" (design Amendment 1, item 2): a fixed-minutes check runs before launch.
Written and committed before this check computes anything on real data.

**Seen by then:** the whole first run (`change_board_results.json` and its CSVs: shuffled-season,
three-game-run, real-order and planted results), the second derivation, the hand-check, the figures
added after the run (`change_board_addendum.json`: 43 of 580 listed real rows with a minutes-per-game
change of 8 or more, 16 with a zero rate on one side, paired chance ratios) and the independent review
and re-review (`change_board_review.md`). Nothing of the fixed-minutes check itself.

- **Question:** when a player's per-minute level never changes but his minutes do (his real role), how
  often does the board list him?
- **Data:** within each player-season, his real games, dates and minutes stay in real order. For each
  stat, his season total S is redistributed across his games as one draw of
  `rmultinom(1, S, prob = minutes / sum(minutes))`, so his per-minute rate is the same in every game in
  expectation; any listing is a role change or chance alone. One draw per player-season per stat
  (players in id order, stats in the order below), seed `613 + 1000 * (season - 2000) + 5`, set once per
  season. `pra` is redistributed from its own total like the other stats.
- **Views:** `pra`, `pts`, `reb`, `ast`, `fg3m`, `blk` x windows 9 and 18 (12 views; steals dropped by the
  owner). **Nights:** the same nights as the shuffled-season primary (from 150 league games, every 14
  days). **Board:** `cb_test_view()` unchanged, nightly seed as before (613 + days since 2000-01-01).
- **Pre-set measure and bar:** mean listed per view per night, 1 or less in every view (the primary's
  bar), with 95% intervals from 1,000 block-bootstrap resamples over season (9 blocks, optimistic) and
  season-month blocks, and each season left out in turn.
- **Pre-set secondary:** (a) per view, this check's mean divided by the real-games mean on the same nights
  (the 28-day real nights, which are every second 14-day night), against the "about 1 in 10" guide;
  (b) among this check's listed rows, the share with a minutes-per-game change (recent minus earlier) of
  8 or more, and the share with a zero rate on one side.
- **What it means:** pass = a role change alone rarely gets a player listed. Fail = reported; any change
  to the board is the owner's decision.
- **Compute:** at most 4 parallel R processes (one season per job). Synthetic timing of one night, 12
  views, 450 made-up players with fixed-minutes data: 19 s (day 60), 68 s (day 120), 91 s (day 165).
  Expected about 8 to 10 minutes per season, so about 25 to 35 minutes in all.
- **Rehearsal:** made-up seasons (`CB_SYNTHETIC`), as before. Script: `tools/change_board_minutes_check.R`.
