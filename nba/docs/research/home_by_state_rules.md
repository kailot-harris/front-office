# Home advantage by game state: rules fixed before any result (NBA_analytics#564)

Skill: stat-study v1.2. Seed 564 (issue number). This note is committed before the study
script exists and before any play-by-play has been read by this study. Nothing below may
change after this commit; anything added later is labelled "added after the rules" and
decides nothing.

Branch note: this branch starts from the head of PR NBA_analytics#560 (`edb38ab3`, branch
`research/q13-forecast-559`), which is open and not on `main`. This study does not edit any
file of that PR. The #556 helpers it reuses (`R/fourth_quarter.R`) are on `main`.

## Question
Where in a game does home advantage show up: by quarter, by score margin at the start of a
quarter, and late in close games? Unit: the game (every figure is a sum over games), reported
by league-season group. Regular season; postseason reported apart.

## Seasons (the #556 and #559 sets, unchanged)
- Older (fit) seasons: the 13 usable seasons of #556: 2006-07 to 2011-12, 2013-14, 2017-18,
  2018-19, 2020-21 to 2023-24. Main pooled group: all 13.
- 2020-21 had few or no fans in most arenas. Fixed now: it is also shown on its own, and the
  older group is shown without it (12 seasons) as a sensitivity, beside the main 13.
- Holdout seasons: 2024-25 and 2025-26, pooled and each.
- 2026-27 (in progress): shown with the same checks; small samples said plainly.
- 2019-20 dropped by rule. No season is fitted to anything here (nothing is predicted), so
  "fit" and "holdout" only name the season groups the owner asked to compare.

## Data and game checks (as #556)
Play-by-play from the #556 download (`.nba-worktrees/fourth-quarter-556/cache/q4/pbp_<season>.rds`,
read with `readRDS` only, md5 checked against its `manifest.csv`) and the project cache for 2025-26
and 2026-27 (read only). No download. Play order by `pbp_apply_play_order()` in memory.
A game is dropped (and counted, by reason) when: the running score decreases in play order; the
final running score differs from points summed from scoring plays by side (made free throws count
1); fewer than 90% of action plays carry a home or away team; it lacks any of the four quarters;
or a side is a non-league team (fewer than 20 regular-season games).

## Possessions
Event-counted, `fq_states()` / `fq_possessions()` from `R/fourth_quarter.R` (the
`R/live_possession.R` rules), every period including overtime. A play belongs to the possession
in progress (the latest possession start in that game at or before it); points on a play go to
the side that scored them and to the segment of the possession in progress.

## Cuts
1. **Quarter**: 1, 2, 3, 4, overtime (all overtime periods together), from the period of the
   possession start.
2. **Margin bucket at the start of a quarter** (quarters 2, 3, 4; quarter 1 always starts at 0):
   the #556 buckets on the absolute margin, 0-5, 6-10, 11-15, 16+. Margin = home minus road after
   the last play of the previous quarter. Main: absolute bucket. Secondary: home ahead, road
   ahead, tied, within each bucket (a side that leads tends to score less afterwards for many
   reasons; this split is descriptive only).
3. **Close and late**, defined once: a possession that starts in the fourth quarter with 5:00 or
   less on the clock, or in any overtime period, with the absolute home-minus-road margin of
   **5 or fewer** before the possession's first play. Everything else is "rest of game".

## Garbage time
The #556 main rule (fourth quarter only): from the first play where, before the play, the margin is
at least 25 with more than 9:00 left, 20 from 9:00 to more than 6:00, or 15 at 6:00 or less, the
rest of that fourth quarter is garbage time. Every table is given twice, garbage time dropped and
kept. Overtime is never garbage time. Dropped is listed first; neither decides anything.

## Measures (all home minus road)
- Points per 100 possessions: 100 x (home points / home possessions - road points / road
  possessions), summed over the games in the cell. Possession counts printed beside.
- Points per game in the cell: mean over games of (home points - road points) in that segment;
  number of games beside. For overtime and close-and-late also per game played overall.
- Free-throw attempts (every `Free Throw` play, by shooter's side) and personal fouls (plays whose
  type contains `Foul`, not `Technical`; offensive fouls and charges included; by the fouling
  team's side), home minus road per game in the cell and per 100 possessions. Counts by foul type
  are listed. Wording is descriptive only: who shot and who was charged, not why.

## Intervals
95% percentile intervals from block bootstraps, 1,000 resamples, seed 564: one resampling whole
games, one resampling whole dates (all games on a date together). Both shown. Env var
`HBS_N_BOOT` shrinks resamples for a smoke run.

## Comparisons fixed now
- **Seasons**: per quarter, holdout minus older (and 2026-27 minus older) with game-bootstrap
  intervals; per-season table of the by-quarter figure. "Has it changed" is answered only by
  whether those intervals exclude zero; fewer than 300 games in a cell is called too small.
- **Close and late vs rest** (main test): paired difference, by game, of the home-minus-road per-100
  figure in close-and-late possessions minus the same figure in the rest of the game (garbage
  dropped from the rest), older seasons; holdout and 2026-27 shown. "Beyond chance" means the 95%
  game-bootstrap interval excludes zero.
- **Per team**: only after a split-half reliability check (skill section 5): team-season figure =
  the team's close-and-late net points per 100 at home minus on the road; odd vs even games in date
  order; Pearson r over team-seasons with at least 30; bars rank 0.7, early read 0.5. Expected
  verdict: do not rank.

## Hand-check
30 close-and-late stretches (one game's close-and-late possessions each), seeded 564, drawn from
the older and holdout seasons, exported with play text. Possessions per side and points per side
are counted by reading the text and compared with the event count. Error rate reported as
"k of 30 stretches differ" and as possessions off per stretch. Known limit (#556): event-counted
possessions differ from a hand count by 1 to 3 in a third or more of quarters.

## Second derivation
The headline close-and-late figures (older seasons) recomputed by a separate script that walks
plays with `possession_states()` from `R/live_possession.R` (the per-play loop) instead of the
vectorised helpers.

## Amendments made after results (appended 2026-12-18, after review of NBA_analytics#577)
Everything above is unchanged from the rules commit. Each item below was decided after real-data
figures, holdout included, had been printed (see the write-up, "What was seen before the final run").
1. **Margin fix (14:12 EST, after run 1 and the round-1 hand-check):** the margin "before the
   possession's first play" is read after the row that hands over the ball (`hbs_start_margin()`).
2. **Play assignment (14:42 EST, after run 2):** a hand-over play (made basket, last free throw,
   defensive rebound, turnover) is credited to the possession it ends (`hbs_play_row()`). This
   departs from "Possessions" above, which assigns a play to the latest possession start at or
   before it. A sensitivity run with the literal assignment and the margin fix only
   (`HBS_PLAY_ASSIGN=literal`) is reported beside the main test.
3. **Paired difference:** computed as the difference of the two pooled per-100 figures over the
   same resampled games (paired through the bootstrap), not as a mean of per-game differences.
4. **Added after the third look (decide nothing):** a third bootstrap block (home team-season, so
   several games of one team), block counts beside intervals, a verdict over the three block
   choices, quarter-against-quarter comparisons, the who-led split and the `pf2` foul count. The
   main test's verdict stays the rule above: the game-bootstrap interval.
5. **Branch:** the branch note above is out of date. Before its first push the branch was moved onto
   `main` (`a1fe5241`); it contains no file of NBA_analytics#560.
6. **Hand-check round 2** was drawn by the run-2 code, whose close-and-late flag was wrong, so only
   15 of its 30 stretches contain a close-and-late possession; it is reported on those 15.
