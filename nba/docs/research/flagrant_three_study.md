# Flagrant fouls on 3-point attempts, and all fouls on threes (front-office#459)

Skill: stat-study v1 (front-office#460; v1.1 wording edits landed during the run and are not material here). Source commit: `5b0155cc3646ee970d4c9be64e1d85cd70aaf2ef`.
Script: `tools/flagrant_three_study.R`, helper `R/three_point_fouls.R`, test `tests/test_three_point_fouls.R`.
Results: `docs/research/flagrant_three_study_results.json`. Events: `docs/research/flagrant_three_events.csv`.
Hand-check verdicts: `docs/research/flagrant_three_handcheck.csv`.
Research only: nothing here changes the pipeline or the site.

## Answer

In 2026-27, through 2026-12-10, 21 of the season's 77 flagrant fouls came on a 3-point attempt. That is 27% (95% interval 18 to 37%). It works out to 5.9 per 100 games (3.4 to 8.5) and 0.77 per 1,000 three-point attempts (0.44 to 1.11). Of the 21, 10 came on made threes and 11 on missed threes.

The team that was fouled scored a mean of 4.3 points before losing the ball (3.6 to 5.1). Seven of the 21 trips reached 6 or more points (33%, Wilson 17 to 55%). Three reached 7 points (14%, 5 to 35): Tatum on 11-11, Grant on 11-13 and Curry on 12-10.

Across 2023-24 to 2025-26 combined there were 143 such fouls in 3,700 games, a rate of 0.52 per 1,000 threes (0.43 to 0.61). The mean was 4.05 points (3.80 to 4.29, n = 140). 21% of trips reached 6 or more (14.8 to 28.2) and 2.9% reached 7 (1.1 to 7.1). The rate rose from 2023-24 to 2025-26: the ratio per 1,000 threes is 2.65 (1.76 to 4.41). This season is level with last (0.91, 0.52 to 1.41).

Verdicts:
- **Flagrant fouls on threes: do not rank.** A player is involved in 0 to 4 of them a season, so there is no curve to draw. Show event lists, not rankings.
- **Extension, all fouls on threes, drawn per game: reliable.** The split-half r reaches 0.7 at 16 games per half (bootstrap 12 to 32) and 0.5 at 8 games per half (8 to 12).
- **Extension, committed per game: hidden.** The largest r is 0.27, so the 0.5 bar is never reached.

The detection rule had no disagreement with the hand-check on 60 items drawn before the rule was revised. The 95% upper bound on its error rate is 6%. 14 items could not be settled from the play text. The first rule (v1) missed 6 of the 21 current-season events.

## Question

The question is how often a flagrant foul lands on a 3-point attempt, and how many points the fouled team scores before the other team gets the ball. That is the "6- or 7-point possession" from the issue. The second question is whether drawing or committing fouls on threes in general is stable enough per player to rank.

Unit: one foul on a 3-point attempt, made or missed. For reliability the unit is the player-season.

Population: NBA regular-season games in ESPN play-by-play for 2023-24, 2024-25 and 2025-26 (completed) and 2026-27 through 2026-12-10 (in progress, shown but never fitted).

## Data

**Source.** ESPN play-by-play loaded through hoopR with `load_pbp_season_cached()` (`pbp_cache_utils.R`).
- 2025-26 and 2026-27 were copied from the primary checkout's `cache/`.
- 2023-24 and 2024-25 were fetched into this worktree's `cache/` only.
- The current season is cut at `FTS_CUTOFF` (2026-12-10) and is never refetched, so a re-run reproduces the numbers.

**Rows** (rows in, regular season kept, repeated `(game_id, sequence_number)` rows dropped):

| season | rows in | regular season | duplicates dropped | games |
|---|---|---|---|---|
| 2023-24 | 614,447 | 574,746 | 1 | 1,232 |
| 2024-25 | 624,997 | 581,985 | 0 | 1,234 |
| 2025-26 | 642,472 | 597,823 | 2 | 1,234 |
| 2026-27 | 175,637 | 175,637 | 0 | 355 |

**Comparability across seasons.** Per-game counts of the row types the rule uses:

| type, per game | 23-24 | 24-25 | 25-26 | 26-27 |
|---|---|---|---|---|
| Flagrant Foul Type 1 | 0.091 | 0.105 | 0.190 | 0.208 |
| Flagrant Foul Type 2 | 0.015 | 0.015 | 0.007 | 0.008 |
| Shooting Foul | 19.6 | 19.5 | 20.8 | 20.1 |
| Free Throw - Flagrant 1 of 1 | 0.011 | 0.015 | 0.027 | 0.042 |
| Free Throw - Flagrant 1 of 3 | 0.016 | 0.020 | 0.043 | 0.020 |
| Free Throw - 1 of 3 | 0.515 | 0.661 | 0.756 | 0.901 |
| 3-point attempts | 70.6 | 75.1 | 74.7 | 76.1 |

What the table shows:
- Flagrant Type 1 calls doubled from 2024-25 to 2025-26.
- Regular three-shot trips rose every season.
- Both counts come straight from row types that do not change in meaning, so the trend is in the data, not in the rule.
- The 2025-26 cache has 68 columns; the others have 165 to 170. Every column used is present in all four.

**Missing values and fallbacks.**
- ESPN's `points_attempted` is missing on 217,892 of 219,159 shots in 2023-24.
- For that season, 3-point attempts come from the play text ("three point", "three pointer"). If the text names no two-point shot type, they come from the court position instead (more than 22.5 ft from the basket).
- In seasons where `points_attempted` exists, this fallback agrees with it on 99.6 to 99.75% of shots (`three_attempt_fallback_check` in the JSON).
- Only rate denominators use it.
- No numbered free-throw row lacks a team, and no row lacks a clock.

## Method

**Detection (rule v2, `R/three_point_fouls.R`).** A foul on a missed three leaves no shot row, so every foul is read from its free-throw trip. A trip is the rows with the same game, period, clock, shooter, kind and n.
- **Missed three:** a trip of 3 free throws, flagrant or regular. Only a missed three earns three.
- **Made three:** a trip of 1 free throw, where the same player made a three in the same period, earlier in play order, 0 to 2 seconds of game clock before. There must also be a non-technical foul by the other team at the free throw's moment.
- **Missed three, typed as technical:** a flagrant foul with no numbered flagrant trip, where one player of the other team shoots exactly 3 rows typed "Free Throw - Technical" at that moment and no technical foul was called. This was found 4 times, all in 2026-27.
- **Fouler:** the foul row at the same moment on the other team. Flagrant trips look for "Flagrant Foul Type 1/2"; other trips prefer "Shooting Foul".
- **Linking:** each flagrant foul is linked to the nearest flagrant trip of the other team at its moment.

Rule v1 used the same clock only, needed no foul, and did not read technical-typed trips. It is kept so its error rate can be reported. v2 came from the hand-check (see Verification).

**Points on the trip.** These use the possession rules in `R/live_possession.R`, where a flagrant free throw keeps the ball.
- The trip runs from the shot (made) or the foul (missed) to the first play, at or after the last free throw, that leaves the ball with the other side, loose after the other side's miss, or with nobody. A trip never crosses a period.
- Points are the shooting team's scoring plays in that span.
- Technical free throws that are not the trip's own are left out (1 point, 1 event).
- A trip is flagged out of order when its span holds a shot, rebound or turnover logged at another clock between its free throws. Flagged trips are counted and left out of the points means: 3 flagrant trips and 73 non-flagrant trips.

**Intervals.**
- Rates, shares of flagrants, mean points and trend ratios: 95% percentile game-block bootstrap, 1,000 resamples.
- Shares reaching 6+ and 7 points: Wilson intervals, treating the events as unclustered (about 1 per game).
- Seed `set.seed(459)`.

**Reliability (extension only).**
- Each player-season's games are split odd/even in date order and sampled at n per half.
- The measure is Pearson r across player-seasons, with at least 30 per grid point.
- Bars: 0.7 (rank) and 0.5 (early read) on the plain r at n per half. Spearman-Brown `2r/(1+r)` is reported beside each r, labelled "sb".
- The interval on r and on the crossing comes from a player-season block bootstrap (1,000 resamples, the same weights at every grid point).
- Rest-of-season check: the first n games correlated with the rest.
- Grid: 4 to 40 games per half, and 25 to 400 three-point attempts per half for the per-attempt measure.

Flagrant fouls on threes were not run through this. No player has more than 9 in three seasons, so the skill's "one or two events" rule applies and the verdict is "do not rank".

## Verification

**Hand-check.** The context sheet came from `FTS_HANDCHECK_SHEET`. Each item was read in the play text (about 10 rows around the event) and given one of four verdicts: on3_made, on3_missed, not_on3 or unclear. The 180 verdicts and notes are in `flagrant_three_handcheck.csv`. The script stops if any target has no verdict.

| set | items | unclear | disagree with v2 | disagree with v1 |
|---|---|---|---|---|
| every 2026-27 flagrant foul | 77 | 2 | 0 | 6 (all missed) |
| earlier seasons, random 30 of the v1 detections (seed 459) | 30 | 0 | 0 | 0 |
| earlier seasons, near misses under v1 (1-FT trips or a 3-point shot at the moment) | 28 | 12 | 0 | 3 (all missed) |
| non-flagrant fouls on threes, random 30 of v1 | 30 | 0 | 0 | 0 |
| non-flagrant fouls only v2 finds, random 15 | 14 (+1 below) | 0 | 0 | 14 (all missed) |

**Detection error rate.**
- *Before revision:* 0 errors in the 60 random items drawn before the rule was changed (30 flagrant, 30 non-flagrant). The 95% upper bound (Clopper-Pearson) is 6%.
- *Items that informed v2:* 0 disagreements in 105 judged items (75 current, 16 near-miss, 14 v2-added). This is not an independent check, because v2 was written after reading the current-season and near-miss items. The v2-added sample also first surfaced one lone free throw after a flopping technical. Clock tolerance without a foul check had counted it, which is why v2 requires a foul.
- *Rule v1:* it missed 6 of 21 true current-season events (29%):
  - 2 and-ones with a 1-second gap between the made three and the free throw (Harden 12-10, Curry 12-10);
  - 4 flagrant trips typed "Technical" (Flagg, Powell, Harden twice).

  It also missed 3 earlier and-ones with a 1-second gap. It had no false positives.
- *Unclear (14 items), two patterns:*
  - In 8 items, a teammate made a three 0 to 2 seconds before the flagrant, but the single flagrant free throw was shot by another player, so the text does not say who was fouled. Two are current-season, both on 11-04 (CHA@BKN, TOR@DEN).
  - In 6 items, the same shooter made a three at the same clock and then shot two flagrant free throws, not one.

  The current-season count is therefore 21, possibly 23. The JSON `sensitivity` block counts both patterns per season.

**Second derivations.**
- *Counts:* trip-centred and foul-centred counts agree in every season (28, 36, 79, 21).
- *1-of-3 trips:* 2026-27 has 11 missed-three events but only 7 "Flagrant 1 of 3" rows. The other 4 are the technical-typed trips.
- *Points:* re-derived from the score columns, points agree on 162 of 164 flagrant events. The pooled mean is 4.02 by score versus 4.10 by events, both before excluding out-of-order trips.
  - 2026:401809962 (Mitchell): ESPN dropped the third free-throw row, so the trip is flagged and excluded.
  - 2027:401937109 (Haliburton, 12-10): a mislogged 8:30 row just before the shot carries a stale score, which throws off the score re-derivation. The event count of 6 (three, free throw, Siakam layup) matches the play text.
- *Re-add check:* shot + free throws made + points after equals the trip total on 163 of 164 events. The exception is the Mitchell trip.

**Tests.** `Rscript tests/test_three_point_fouls.R` runs 24 checks on a synthetic game, all passing:
- free-throw parsing, duplicate drop, trip grouping;
- the 1-second and-one, the technical-typed flagrant, and the flopping-technical free throw;
- points with and without a layup after;
- the period boundary;
- flagrant linking.

**First pass in the issue.**
- The issue counted 77 flagrant fouls and 19 on threes (12 made, 7 missed). This study confirms 77, finds 21 (10 made, 11 missed), and checks all of them by hand.
- The issue's rule of a made three within 1 second gives 12 made. Two of those are not counted here:
  - 11-13 (17410): Harper's 23-foot running jumper was a two, and the flagrant came with an offensive-foul turnover;
  - 11-04 (82213): the free throw was shot by another player (unclear).
- The four extra misses are the technical-typed trips.
- The 7-point trips are the same as the issue's. Of the issue's 6-point trips, Vassell, Poole and Haliburton are confirmed, and Brunson on 11-17 is added.

## Findings

**Flagrant fouls on 3-point attempts, league rate** (95% game-block bootstrap):

| season | games | flagrant fouls | on threes (made / missed) | per 100 games | per 1,000 threes | share of flagrants |
|---|---|---|---|---|---|---|
| 2023-24 | 1,232 | 130 | 28 (8 / 20) | 2.27 (1.38-3.17) | 0.32 (0.20-0.45) | 21.5% (14.5-28.8) |
| 2024-25 | 1,234 | 148 | 36 (11 / 25) | 2.92 (2.02-3.97) | 0.39 (0.26-0.51) | 24.3% (17.4-31.5) |
| 2025-26 | 1,234 | 244 | 79 (26 / 53) | 6.40 (5.02-7.86) | 0.85 (0.66-1.04) | 32.4% (26.1-38.5) |
| 2023-26 pooled | 3,700 | 522 | 143 (45 / 98) | 3.86 (3.24-4.51) | 0.52 (0.43-0.61) | 27.4% (23.4-31.4) |
| 2026-27 to 12-10 | 355 | 77 | 21 (10 / 11) | 5.92 (3.38-8.45) | 0.77 (0.44-1.11) | 27.3% (17.6-36.9) |

Trend in the rate per 1,000 threes:
- 2025-26 over 2023-24: 2.65 (1.76-4.41).
- 2026-27 over 2025-26: 0.91 (0.52-1.41).
- 2026-27 over the 2023-26 pool: 1.47 (0.86-2.29).

**Points before the other team gets the ball** (trips out of order excluded):

| group | n | mean (95%) | median | 6+ (Wilson 95%) | 7 (Wilson 95%) |
|---|---|---|---|---|---|
| 2023-24 | 28 | 4.14 (3.74-4.54) | 4 | 4, 14% (6-32) | 0 (0-12) |
| 2024-25 | 35 | 4.14 (3.57-4.69) | 4 | 10, 29% (16-45) | 3, 8.6% (3.0-22.4) |
| 2025-26 | 77 | 3.97 (3.66-4.30) | 4 | 15, 19% (12-30) | 1, 1.3% (0.2-7.0) |
| 2023-26 pooled | 140 | 4.05 (3.80-4.29) | 4 | 29, 21% (15-28) | 4, 2.9% (1.1-7.1) |
| pooled, made three | 45 | 5.13 (4.80-5.47) | 6 | 23, 51% (37-65) | 4, 8.9% (3.5-20.7) |
| pooled, missed three | 95 | 3.54 (3.28-3.79) | 3 | 6, 6.3% (2.9-13.1) | 0 (0-3.9) |
| 2026-27 to 12-10 | 21 | 4.29 (3.55-5.05) | 4 | 7, 33% (17-55) | 3, 14% (5-35) |
| non-flagrant fouls on threes, 2023-26 pooled (context) | 2,961 | 2.84 (2.81-2.87) | 3 | 4, 0.1% | 0 |

Pooled distribution, from 1 to 7 points: 3, 18, 34, 32, 24, 25, 4. No trip scored 0 or more than 7.

**Who drew and committed them.** These are counts only, with no rates and no ranking.

2026-27:
- 16 players drew one. Harden drew 4; Brunson and Josh Green drew 2 each.
- 19 players committed one. Zion Williamson and Day'Ron Sharpe committed 2 each.

2023-27 pooled:
- 78 players drew one. Brunson drew 9; Champagnie and Aldama drew 8 each; Harden drew 7.
- 110 players committed one; Tari Eason committed the most, with 4.

The full lists are in the JSON (`players_flagrant`), and every event is in `flagrant_three_events.csv`. Each CSV row has:
- game, date, period and clock;
- shooter and fouler;
- made or missed;
- free throws made and attempted;
- points after the free throws and the trip total;
- flags for out of order, technical-typed and v1-detected;
- the play text for the shot, the foul, the free throws and the plays after.

**Extension: all fouls on 3-point attempts.**
- 3,592 events: 858, 1,059, 1,260 and 415 by season.
- 11.6 per 1,000 threes in the 2023-26 pool (11.2-12.0, n = 3,177), rising from 9.8 in 2023-24 to 15.2 in 2026-27 (13.9-16.6).
- 5 events have no fouler found.

Split-half reliability (plain r, with 95% bootstrap and Spearman-Brown):

| measure | n per half | player-seasons | r (95%) | sb |
|---|---|---|---|---|
| drawn per game | 8 games | 1,407 | 0.59 (0.48-0.68) | 0.74 |
| | 12 | 1,291 | 0.67 (0.58-0.73) | 0.80 |
| | 16 | 1,198 | 0.71 (0.64-0.76) | 0.83 |
| | 24 | 925 | 0.73 (0.67-0.78) | 0.84 |
| committed per game | 8 games | 1,407 | 0.08 (0.03-0.15) | 0.16 |
| | 16 | 1,198 | 0.16 (0.10-0.22) | 0.28 |
| | 36 | 334 | 0.27 (0.16-0.38) | 0.43 |
| drawn per 3-point attempt | 75 attempts | 684 | 0.55 (0.45-0.63) | 0.71 |
| | 200 | 156 | 0.74 (0.65-0.81) | 0.85 |

**Crossings** (bootstrap 95% on the crossing):
- *Drawn per game:* 0.7 at 16 games per half (12-32), 0.5 at 8 (8-12). Rest-of-season r at 16 is 0.69.
- *Drawn per attempt:* 0.7 at 200 attempts per half (125-250; 13% of resamples never cross), 0.5 at 75 (50-100).
- *Committed per game:* never reaches 0.5 (0.6% of resamples do). The curve climbs slowly, from 0.06 at 4 games to 0.27 at 36. Even a full season (about 40 games per half) would stay near 0.3 on plain r, so more data would not move it into the early-read band within one season. A formal variance split was not run.

The current-season leaders in fouls drawn on threes are:

| player | fouls drawn | games |
|---|---|---|
| Harden | 22 | 22 |
| Lillard | 13 | 18 |
| Powell | 11 | 14 |
| Curry | 11 | 12 |

The full top 10 is in the JSON.

**Landing-space reason.** The play text does not record it:
- ESPN writes "<name> flagrant foul type 1".
- NBA stats playbyplayv3 writes "<name> FLAGRANT.FOUL.TYPE1 (P1.T2) (referee)" (checked in 4 games).

So the share of these fouls that were for landing space is unknown from play-by-play.

## What could be shown

This section is a recommendation for the owner. It covers the current season only and changes nothing.
- **Flagrant fouls on threes:** a short event list for the season, one line per event, with date, teams, shooter, fouler, made or missed, free throws and trip points, and the 6- and 7-point trips marked. Do not show a ranking, leader board or per-player rate. Do not describe the cause (landing space) as recorded.
- **Fouls drawn on threes, per game:** could be shown with a reliability label.
  - Under the skill's rule (bars on the plain r at n per half, minimum n), the ranked minimum is 16 games and the early-read minimum is 8 games. The owner sets the constants.
  - As of 12-10, no player has more than 25 games, about 12 per half, where r is 0.67. A ranked view would rest on the 16-game minimum, not on this season's own halves.
  - Whether "16 games" means 16 per half (32 played) or 16 played is the open conflict in the skill's conflicts.md #1. It is not settled here.
- **Fouls committed on threes:** do not rank or show as a player trait.

## Limits

- **Missed and-one flagrant free throws look unrecorded.** Every "Free Throw - Flagrant 1 of 1" in four seasons is made: 79 of 79. Regular "1 of 1" free throws are made 76% of the time, and flagrant 1-of-2 and 1-of-3 free throws show misses. ESPN probably drops or retypes a missed flagrant 1-of-1, so made-three flagrant fouls may be undercounted. If so, the made-three points mean (5.13) is biased up, because a missed free throw would give 3 or more points, not 4 or more. No flagrant foul was found without a free throw that would explain the gap (7 flagrants have no free throw at their moment; none follows a made three).
- **The cause is not recorded** (landing space, swipe, contact after the shot).
- **14 events could not be classified** from the text (see Verification). The current-season count is 21 to 23.
- **Out-of-order ESPN rows:** 3 flagrant and 73 non-flagrant trips are excluded from points means. ESPN also dropped one free-throw row (Mitchell, 2025-26).
- **Small current-season sample:** 21 events, so the 6+ and 7 shares have wide intervals.
- The rise in flagrant Type 1 calls in 2025-26 drives the trend. This study does not say why calls rose.
- 2023-24 three-point attempts use a text and position fallback (99.6% agreement elsewhere).
- Shares of 6+ and 7 use Wilson intervals that ignore game clustering. With about 1 event per game this should matter little, but it was not checked.

## Not checked

- The league's flagrant-foul review releases or video, for the landing-space reason or for the 14 unclear events.
- Whether missed flagrant 1-of-1 free throws exist in NBA stats play-by-play.
- Playoff games.
- The detection error rate of v2 on a fresh random sample drawn after the revision. The 60-item figure is from samples drawn under v1. They agree under v2, but they are not a sample of v2's own detections.
- How many non-flagrant fouls on threes v1 missed in total. Only a sample of 15 v2-only events was read.
- Points for the 73 out-of-order non-flagrant trips.
- A formal variance split for fouls committed.
- Seasons before 2023-24.

## Reproduce

From the repo root, with the four play-by-play caches in `cache/` (`nba_pbp_2024.rds` to `nba_pbp_2027.rds`):

```
Rscript tools/flagrant_three_study.R                 # full run, 1,000 resamples (about 2.5 min)
FTS_N_BOOT=50 Rscript tools/flagrant_three_study.R   # smoke run
FTS_HANDCHECK_SHEET=sheet.txt Rscript tools/flagrant_three_study.R   # write the hand-check sheet and stop
Rscript tests/test_three_point_fouls.R
```

`FTS_CUTOFF` (default 2026-12-10) and `FTS_CACHE_DIR` (default `cache`) can be overridden. The run stops if any of these happens:
- a column is missing;
- duplicate rows exceed 0.1%;
- a flagrant free-throw row has no "k of n";
- a trip scores fewer points than its shot plus free throws;
- a hand-check target has no verdict.
