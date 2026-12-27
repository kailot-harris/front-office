# Rules: how NBA home arenas differ in recording shot location (NBA_analytics#627)

Skill: stat-study v1.3. Seed 627. Written 2026-12-25, before any arena figure was computed in this session.
Machine-readable copy, with every known figure and file md5: `arena_shot_location_rules.json`.
Research only. Issue 626 covers the published team figures; this study covers the arenas.

## Question
Do NBA home arenas differ in where they record shots, over and above which teams are playing? Unit: arena-season (home team key and season). Population: NBA regular-season games between the 30 NBA teams, 2010-11 to 2025-26 without 2019-20; 2026-27 to 2026-12-23 displayed only.

"Arena" means the listed home team and season. No file held has a venue or neutral-site field, so neutral-site games
are counted at the listed home arena. ESPN team ids carry the New Jersey to Brooklyn, New Orleans and Charlotte renames.

## What was known before
All figures in issues 626 and 627 are in `known_scores`. They cover 2025-26 and 2026-27, so the expected answer in
those seasons is not blind. No arena figure for 2010-11 to 2022-23 or 2024-25 was known.

## Data
ESPN play-by-play copies for 15 seasons, plus NBA Stats shot files for nine. All were copied with the owner's
permission from two older worktrees; no download. The script stops if a file is missing or its md5 differs.
- Seasons before 2010-11 are not used: 22 to 27% of shots are stored exactly at the hoop point, against 6 to 10% later.
- 2019-20 is dropped. 2026-27 is displayed, never pooled.
- Games with a team outside the 30 NBA teams are dropped and named.

## Measures (recorded location only, so shot value is not needed)
Coordinates through `espn_raw_to_legacy()`; d is distance from the hoop in feet.
- Zones, shares of all field goal attempts, summing to 100%: rim (d <= 4); short lane (4 < d <= 9, |x| < 8 ft,
  y < 14.25 ft); long lane (d > 9 in the same box); mid-range (other, inside the arc); corner 3 area (|x| >= 22 ft,
  y <= 9.25 ft); near 3 area (beyond 23.75 ft, under 27 ft); deep 3 area (27 to 40 ft); far (over 40 ft).
  Rim and the lane match `classify_shot_zone()` (the site splits the lane nowhere).
- Distance: mean d of shots up to 40 ft; mean d of shots in the near and deep 3 areas.
- Angle: share of shots beyond the arc (excluding corners) within 25 degrees of straight ahead; share of all shots with
  x left of the hoop; mean x in feet.
- Recording checks: mean recorded distance of dunks (seasons where under half of dunks sit on one point);
  share of dunks recorded beyond 2 ft.
- Make rate of shots recorded in the short lane, and at the rim.

## Method
Per season and measure, weighted least squares on team-games (weight = attempts):
share = mean + home-shooter term + shooting team + defending team + U(arena), home team's shots + V(arena), visitors' shots,
each set summing to zero. Shooting-team and defending-team terms are identified by road games. U and V rest on
different shots, so their sampling errors are independent.
- Shared arena shift A = (U + V) / 2: recording, plus anything real that moves both teams' shots alike.
- Home part B = (U - V) / 2: anything that moves the two sides differently. Recording should not do this.
- Home, road and arena are reported as U, V and A.

## Primary comparison
Signed square root of the covariance, across arena-seasons, between the arena shift in rim share (recorded within 4 ft) seen in the home team's shots and the shift seen in visitors' shots, percentage points. Zero means arenas do not differ in a way both teams share.
Smallest difference that matters: 1.0 pp (1 pp is about one shot in 100, roughly one shot per team per game, and is smaller than the mean change of 1.5 pp that adjusting made to published team figures; r of 0.2 is the size below which a season says little about the next).

## Secondary
- Q1: the same shared SD, plus own/visitor r, for every other measure.
- Q1: per-arena shift with interval.
- Q2: season-to-season r of the arena shift at each lag; steps found by segmentation.
- Q3: where a rim shift goes (trade slopes over all zones, summing to -1); the same for the near and deep 3 areas.
- Q4: matched ESPN and NBA Stats shots; the same arena shift from both sources.
- Q5: home behaviour part (home minus visitor shift); dunk distance check; make-rate check; building moves; the shared Lakers and Clippers building.
- Odd/even split-half r of the arena rim shift.

Details fixed now:
- Lags: r of A between seasons s and s+L for the same home team, L = 1 to 10, and pairs across the 2019-20 gap at
  their calendar lag. "Persists" needs the lag-1 interval above 0.2.
- Steps: for each home team, the segmentation of A (rim) into constant pieces that minimises squared error over
  squared standard error plus a penalty. The penalty is set by simulation so that 5% of series with no change show
  one. Report each step's season and size. A step and a fast drift cannot be told apart with one value per season.
- Trade slopes: cov(U rim, V zone) plus cov(V rim, U zone), over twice cov(U rim, V rim). Using opposite sides keeps
  shared sampling error out. Over the other seven zones they sum to -1 by construction. A shift in recorded distance
  predicts most of it in the short lane; the same for the near 3 area with the deep 3 area.
- Sources: shots matched on game (`v3_game_id`), period, clock, side and order. Report the match rate, the gap between
  the two locations, and r and slope of A (rim) between sources. If they agree, the shift is upstream of ESPN.
- Moves (dates from public league history; the repo has no arena table to confirm them): compare |change in A| at a
  move with other year-to-year changes. Counts are small: described, no verdict words.
- Shared building: Lakers and Clippers, 2010-11 to 2023-24; r and mean absolute gap of A between them, against
  all other pairs of teams.
- Make rate: r across arena-seasons between A (rim share) and A (short-lane make rate). If rim shots are recorded
  farther out, arenas with low rim share should have a higher short-lane make rate.
- Reliability: A (rim) from odd and even home games in date order, r across arena-seasons. Bars 0.7 and 0.5.

## Intervals and checks
95% block bootstrap, 1000 resamples, seed 627. Blocks for pooled figures: franchise (30), and season (15,
"optimistic"). Per-arena intervals: two-week runs of games within a season, model refitted each time ("optimistic"
under 30 blocks). Checks: each season left out in turn; without 2020-21; without 2025-26; NBA Stats coordinates.

## Verdict words
There is no better or worse side here, so section 11 is applied as: interval above zero in every block choice and check
and near end beyond 1.0 pp: "arenas differ"; above zero everywhere but near end inside: "arenas differ, by less than the
difference that matters"; touching zero everywhere: "cannot be told apart" with the detectable size; mixed: "cannot be
told apart (checks disagree)". The per-arena table is in alphabetical order. Arena shifts are a data-recording
estimate, not a team quality figure; nothing is ranked. "Do not adjust or show per arena" is an acceptable outcome.

## What this cannot show
Shared real behaviour (a building where both teams really shoot closer) looks like recording in A. The dunk, make-rate,
trade and move checks bear on this, but do not settle it alone. The scoring crews are not in the data.

## Rehearsal
Synthetic games only (tests/test_arena_shot_location.R): planted arena shift of zero, planted recording shift, and planted home behaviour.

## Amendment 1 (2026-12-25, 22:20)
Seen by then: no real figure; only the synthetic rehearsal. Added:
- Smallest difference for measures in feet: 0.25 ft. For make rates: 1.0 pp, as for shares.
- "Persists" (lag-1 r of A): the interval must be above 0.2 for both block choices and with each season left out;
  above zero everywhere but not above 0.2 is "persists, weakly"; otherwise the section 11 words.
- Lasting home part: signed square root of the covariance of B in one season with B the season after. Sampling error
  does not carry over between seasons, so this measures home behaviour that repeats. The same is given for A.
- Franchise or season resampling uses the season estimates without refitting; week-run resampling refits.
- The recent average in the per-arena table is 2021-22 to 2025-26 (five seasons, equal weight).
- One-point dunk rule: seasons with half or more of dunks stored at a single point are left out of the dunk measures.

## Amendment 2 (2026-12-25, 22:35)
Seen by then: no figure (two runs stopped before printing or writing one; the log holds only "season N fitted").
- The 2025-26 ESPN file has no NBA game id. For that season, games are paired on the two teams and on shared shot
  times (period, clock second, team, made), never on location: the partner must share at least half of the ESPN
  shots and twice as many as any other game of the same two teams. Unpaired games are counted and left out of the
  source comparison only.
- Two crash fixes: the zone helper is loaded; the time in amendment 1 was written ahead (committed 22:17).

## Amendment 3 (2026-12-25, 22:50)
Seen by then: the full results of the first complete run (primary 2.73 points, by-team interval 2.19 to 3.26, by-season
2.32 to 3.13, "arenas differ"). No measure, model, check or verdict rule changes. Added, all exploratory: the shared
shift before and since 2020-21, how many steps start in each season, Sacramento as a worked example, and the NBA Stats
figure beside each measure. Presentation: steps listed alphabetically, "none" where no game was dropped, and a seeded
sample for the hand-check (drawn after the fits, so resampled intervals can move in the second decimal).

## Amendment 4 (2026-12-25, 22:55)
Seen by then: two complete runs, with the same estimates (primary 2.7319; by-team interval 2.19 to 3.26, then 2.18 to
3.26). While tracing three shots on which the second derivation disagreed (no team recorded), a stand-in location was
found: raw (25, -8), 8 feet behind the baseline, 415 times in 2015-16 (up to 55 in one arena, mostly layups) and at most
66 times in any other season. These shots were being counted as about 9 feet out. They have no real location, so they are
now dropped and counted. No measure, model, check or verdict rule changes. Old and new results are both reported.

## Amendment 5 (2026-12-25, 23:08)
Seen by then: all results of the third run, and the independent review with its own figures for some of these checks.
The study script, measures and verdict rules do not change. A separate script (tools/arena_shot_location_extras.R) adds,
all exploratory: the dunk and make-rate correlations split at 2019-20; the primary with home and visitor shots taken
from different games; the gap between sources by arena; the rim shift with the hoop moved to where NBA Stats puts it;
and how often a two-week resample cannot be fitted (a repeat draw, not the original resamples).
Corrections: amendments 3 and 4 carry times later than their commits (22:43 and 22:52). The hand-check sample is drawn
before each season's fit, not after. The rim make rate was not the make-rate check these rules named: the short-lane
make rate was, and the write-up now reports it first.
