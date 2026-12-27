# How NBA home arenas differ in recording shot location (NBA_analytics#627)

Skill: stat-study v1.3. Source commit: 4190563172db3a22ab7a7f3b8ae337271a5a4558. Rules commit: fa478136a1d96473554f2353767e9d5d17296487. Script: `tools/arena_shot_location_study.R`.
Base: `main`. Rules: `docs/research/arena_shot_location_rules.md` and `.json`, with five amendments, each saying what had been seen.
Research only: nothing here changes the pipeline or the site.

## Answer

**Yes: arenas differ, and home and visiting teams shift together.** After accounting for who is shooting and who is defending, the share of shots recorded at the rim (within 4 feet) typically sits 2.73 percentage points above or below the average arena, for home teams and visitors alike (95% interval 2.18 to 3.26 by team, 30 team blocks; 2.30 to 3.14 by season, 15 season blocks, optimistic). Verdict: **arenas differ**. That comes from 3,096,505 shots in 18,038 regular-season games over 15 seasons. It averages two levels: about 2.0 points through 2018-19 and 3.6 since 2020-21 (exploratory).

Most of it is a trade across the 4-foot cutoff: for each extra point at the rim, the share in the 4 to 9 foot lane changes by -0.77 points. Since 2020-21, much of the shift looks like recording and not play: dunks happen at the hoop everywhere, yet arenas with fewer rim shots also record dunks farther out. Before then the dunks do not show this, so the evidence is weaker. The rim shift is in NBA Stats coordinates too (r 0.99 with ESPN's), so ESPN did not add it; both feeds seem to carry one original recording. It mostly carries over to the next season (r 0.77) but fades over five (r 0.40), with sudden changes in some arenas.

## Question

Do NBA home arenas differ in where they record shots, over and above which teams are playing? The unit is one arena in one season. The population is regular-season games from 2010-11 to 2025-26, without 2019-20; 2026-27 is shown but never pooled.

- **Primary:** the shared arena shift in rim share, the part that home shots and visitors' shots have in common.
- **Smallest difference that matters:** 1.0 percentage point for shares, 0.25 feet for distances, 0.2 for correlations.
- **Blocks:** whole teams and whole seasons. **Checks:** each season left out in turn (which covers 2020-21 and 2025-26), and NBA Stats coordinates in place of ESPN's.
- **Secondary:** the six questions in the issue, listed in the rules. Rehearsal used synthetic games only.

## Data

- ESPN play-by-play files, and NBA Stats shot files for nine seasons, all already on this machine. Nothing was downloaded. The owner allowed copying the older files; sizes and md5 sums are in the rules JSON, and the script stops if a file differs.
- Dropped: 22 All-Star or exhibition games with a non-NBA team, named per season in the results JSON, 510 shots stored at a stand-in point behind the baseline, and 1 with no team recorded.
- Seasons before 2010-11 were left out: many more of their shots sit exactly on the hoop point. 2019-20 was left out for the bubble.
- An arena means the listed home team's building. No file holds a venue, so neutral-site games count at the listed home arena.
- NBA Stats games were joined by game id. The 2025-26 ESPN file has no such id, so its games were paired on teams and shot times, never on location (the second amendment). 10,827 of 10,920 NBA Stats games were joined.

## Method

Zones come from recorded location alone, under one rule for both sources. The sources still differ by about a foot (section 4), so 91.1% of paired shots land in the same zone. For each season and measure, a weighted regression on team-games gives each arena two figures: one from the home team's shots and one from visitors' shots, after a term for the shooting team, the defending team and home teams in general. If an arena records shots differently, both figures move. If only the home team plays differently at home, only one does.

The "shared arena shift" is the square root of the covariance of the two figures, with its sign kept. Random noise in one figure should mostly not carry to the other. Both come from the same games, though, so this was tested: with home and visitor shots taken from different games the shift is 2.70 and 2.73 points, against 2.73 (exploratory). Intervals use 1000 resamples, seed 627. Pooled intervals resample teams or seasons; each arena's own interval resamples two-week runs of games and refits (5 to 13 blocks a season, so optimistic). In a repeat draw, 0 of 15,000 such refits failed.

Reused repo functions: `espn_raw_to_legacy()`; the rim cutoff equals the site's own, by test.

## Verification

- **Second derivation:** `tools/arena_shot_location_rederive.R` rebuilds the shot table, the zones, the fit (with `lm()`) and the pooling without calling any study function. It shares only `readRDS()` and the data files. All 8 headline figures agree, and the largest difference in any arena-season is below a hundredth of a point. A planted one-point error was seen.
- **A cruder view agrees:** using plain home-minus-road rim shares with no model, the shared shift is 2.85 points and home and visitor figures have r 0.79.
- **Rehearsal:** `tests/test_arena_shot_location.R` plants a recording shift, no shift, and home behaviour alone in synthetic games. The first is recovered; the other two give a shared shift near zero.
- **Hand-check:** `arena_shot_location_handcheck.csv`, 60 of 60 drawn plays read against their play text (half from 2026-27, half from earlier seasons). 2 of the 49 that could be judged (4%) disagree with their recorded zone: both are three-pointers in the text but sit just inside the arc on ESPN's map. The other 11 cannot be judged, since the text gives no distance or one exactly on a cutoff. Layups with no distance were judged by shot type, not fully evenly. The reader was the study's author, and the text comes from the same feed, so this checks how the feed is read, not where the shot was really taken.
- **Render check:** `Rscript tools/arena_shot_location_render.R --check`; `--self-test` shows a hand edit, a typed figure and a missing key each being caught.
- **Independent review:** `arena_shot_location_review.md`. It recomputed the headlines and refitted seven seasons from the raw files, and all matched. Its corrections to the wording and its extra checks are in this version; the extra checks come from `tools/arena_shot_location_extras.R` at commit 9f7887b871c1191abdd05a3a20c11e61cb6d62b8.
- **Fabrication guard:** passes for this branch, but it did **not scan** any of this study's files, since they are neither pipeline stages nor writers of published data.
- **Versions:** there were three complete runs. The first two gave a primary of 2.7319 (2.19 to 3.26 by team) and 2.7319 (2.18 to 3.26). The third, reported here, drops the stand-in locations: 2.7314. The primary verdict was the same each time. Verdicts that differ from the first run: one secondary persistence verdict, for average side-to-side position (persist_mean_x, second run: "persists" became "persists, weakly"; persist_mean_x, third run: "persists" became "persists, weakly"), which moved with the resampling only. The second derivation led to this: it first disagreed by three shots.

## Data quality

482 rows repeat a game and sequence number. They were counted and kept, since separate events can share a number. In 2014-15, 2015-16 and 2016-17 nearly all dunks are stored at one point, so those seasons are left out of the dunk checks. The stand-in point, about eight feet behind the baseline, is mostly a 2015-16 fault.

| Season | Games | Shots | Dropped shots | Dropped games | Rim, shared shift | Home vs visitor r |
|---|---|---|---|---|---|---|
| 2010-11 | 1226 | 199068 | 2 | 1 | 2.09 | 0.68 |
| 2011-12 | 990 | 161154 | 2 | 1 | 1.85 | 0.69 |
| 2012-13 | 1226 | 200462 | 66 | 1 | 1.53 | 0.44 |
| 2013-14 | 1225 | 203267 | 4 | 1 | 2.04 | 0.61 |
| 2014-15 | 1226 | 204887 | 10 | 1 | 1.87 | 0.57 |
| 2015-16 | 1227 | 203526 | 416 | 1 | 2.48 | 0.78 |
| 2016-17 | 1230 | 210053 | 11 | 1 | 1.88 | 0.71 |
| 2017-18 | 1226 | 210927 | 0 | 2 | 1.78 | 0.55 |
| 2018-19 | 1230 | 219462 | 0 | 2 | 2.20 | 0.75 |
| 2020-21 | 1080 | 190968 | 0 | 1 | 3.42 | 0.80 |
| 2021-22 | 1230 | 216715 | 0 | 1 | 3.06 | 0.79 |
| 2022-23 | 1230 | 217161 | 0 | 1 | 3.51 | 0.80 |
| 2023-24 | 1231 | 218870 | 0 | 1 | 3.86 | 0.93 |
| 2024-25 | 1231 | 219694 | 0 | 3 | 3.80 | 0.90 |
| 2025-26 | 1230 | 220291 | 0 | 4 | 3.70 | 0.85 |

## Findings

### 1. How much each arena shifts location

| Measure | Shared arena shift, typical size | 95% interval, by team | 95% interval, by season | Home vs visitor r | Lasting home part | Next-season r | NBA Stats, shared shift | Verdict |
|---|---|---|---|---|---|---|---|---|
| Rim, within 4 ft (%) | 2.73 | 2.18 to 3.26 | 2.30 to 3.14 | 0.77 | 0.46 | 0.77 | 3.35 | arenas differ |
| Lane, 4 to 9 ft (%) | 2.31 | 1.88 to 2.82 | 1.89 to 2.69 | 0.87 | 0.32 | 0.78 | 2.94 | arenas differ |
| Lane, past 9 ft (%) | 0.76 | 0.64 to 0.87 | 0.70 to 0.82 | 0.63 | 0.13 | 0.63 | 0.97 | arenas differ, by less than the difference that matters |
| Mid-range (%) | 2.02 | 1.66 to 2.36 | 1.58 to 2.41 | 0.75 | -0.22 | 0.73 | 0.97 | arenas differ, by less than the difference that matters |
| Corner 3 area (%) | 0.64 | 0.47 to 0.79 | 0.54 to 0.73 | 0.40 | 0.13 | 0.60 | 0.63 | arenas differ, by less than the difference that matters |
| Other 3 area, under 27 ft (%) | 1.92 | 1.57 to 2.32 | 1.55 to 2.22 | 0.75 | -0.09 | 0.68 | 2.60 | arenas differ |
| 3 area, 27 to 40 ft (%) | 1.25 | 0.99 to 1.49 | 0.92 to 1.52 | 0.87 | 0.20 | 0.76 | 2.87 | arenas differ, by less than the difference that matters |
| Past 40 ft (%) | -0.05 | -0.06 to -0.03 | -0.06 to -0.03 | -0.14 | -0.02 | -0.05 | -0.03 | cannot be told apart (checks disagree); detectable size 0.02 |
| Rim plus lane to 9 ft (%) | 1.12 | 0.86 to 1.34 | 0.96 to 1.27 | 0.34 | 0.45 | 0.56 | 1.35 | arenas differ, by less than the difference that matters |
| All beyond the arc (%) | 1.71 | 1.30 to 2.13 | 1.20 to 2.13 | 0.63 | 0.28 | 0.67 | -0.06 | cannot be told apart (checks disagree); detectable size 0.47 |
| Average distance (ft) | 0.27 | 0.20 to 0.33 | 0.24 to 0.31 | 0.43 | 0.09 | 0.60 | 0.32 | arenas differ, by less than the difference that matters |
| Average distance, 3s past the corners (ft) | 0.35 | 0.29 to 0.40 | 0.32 to 0.37 | 0.92 | 0.03 | 0.86 | 0.41 | arenas differ |
| 3s within 25 degrees of centre (%) | 5.32 | 4.60 to 6.00 | 4.71 to 5.81 | 0.79 | 0.20 | 0.68 | 4.65 | arenas differ |
| Shots left of the hoop (%) | 2.31 | 1.92 to 2.72 | 2.02 to 2.62 | 0.70 | 0.62 | 0.41 | 1.49 | arenas differ, by less than the difference that matters |
| Average side-to-side position (ft) | 0.19 | 0.10 to 0.26 | 0.02 to 0.28 | 0.22 | 0.17 | 0.44 | -0.08 | cannot be told apart (checks disagree); detectable size 0.13 |
| Average dunk distance (ft) | 0.36 | 0.28 to 0.45 | 0.28 to 0.44 | 0.93 | -0.01 | 0.75 | not held | arenas differ, by less than the difference that matters |
| Dunks recorded past 2 ft (%) | 14.76 | 12.02 to 17.57 | 12.02 to 16.99 | 0.93 | -0.59 | 0.78 | not held | arenas differ |
| Make rate at the rim (%) | 1.83 | 1.41 to 2.27 | 1.71 to 1.96 | 0.41 | 0.31 | 0.57 | 2.21 | arenas differ |
| Make rate, lane 4 to 9 ft (%) | 2.21 | 1.54 to 2.78 | 1.76 to 2.59 | 0.25 | 0.82 | 0.33 | 2.96 | arenas differ |

All shares are of all shots, except the three-point angle (of threes past the corners), the dunk figures (of dunks) and the make rates. Intervals: 30 team blocks and 15 season blocks (optimistic). "Home vs visitor r" compares the two separate estimates for the same arena. "Lasting home part" is the home-only shift that repeats from one season to the next; a negative figure means no repeating home part was found. "NBA Stats" uses that source's coordinates.

- **Close shots:** the rim and the 4 to 9 foot lane each differ. Added together they move much less (1.12 points: arenas differ, by less than the difference that matters).
- **Angle:** the share of threes recorded within 25 degrees of straight ahead also differs (arenas differ).
- **Threes as a whole:** cannot be told apart (checks disagree). In ESPN's coordinates the share of shots beyond the arc moves with the arena; in NBA Stats coordinates it does not (-0.06). Some ESPN threes are placed just inside the arc. The site takes threes from the points attempted, so this does not reach its three-point totals.

**Each arena.** Percentage points above or below an average arena, shared by home and visiting teams, with 95% intervals. The average covers 2021-22 to 2025-26; "last season" is 2025-26 (about forty home games each). Arenas are in alphabetical order and are not ranked. 23 of 30 five-season rim intervals exclude zero, as do 16 of 30 for last season. About one or two of 30 would do so by chance alone.

| Home team | Rim, five-season average | Rim, last season | Lane 4 to 9 ft, five-season average | Lane 4 to 9 ft, last season |
|---|---|---|---|---|
| ATL | +3.7 (+2.8 to +4.5) | +5.1 (+3.9 to +6.7) | -3.7 (-4.5 to -3.0) | -4.4 (-5.8 to -3.1) |
| BKN | +0.9 (-0.1 to +1.9) | +1.3 (-0.8 to +3.3) | -0.3 (-1.0 to +0.4) | -0.7 (-2.1 to +0.8) |
| BOS | -3.7 (-4.8 to -2.7) | -3.7 (-5.5 to -2.3) | +2.6 (+1.8 to +3.3) | +3.5 (+1.5 to +5.8) |
| CHA | +4.6 (+3.7 to +5.5) | +1.8 (-0.0 to +4.2) | -1.8 (-2.5 to -1.1) | -0.2 (-2.1 to +1.7) |
| CHI | +2.9 (+1.9 to +3.9) | +1.8 (-0.2 to +3.6) | -2.0 (-2.8 to -1.2) | -2.4 (-4.4 to -1.1) |
| CLE | +2.3 (+1.4 to +3.3) | +3.9 (+1.3 to +6.9) | -3.6 (-4.5 to -2.9) | -4.6 (-6.7 to -2.7) |
| DAL | -0.4 (-1.2 to +0.3) | -0.6 (-2.1 to +1.0) | +0.4 (-0.2 to +1.1) | +1.1 (-0.3 to +2.4) |
| DEN | -1.1 (-1.9 to -0.4) | -0.0 (-1.5 to +1.2) | +0.9 (+0.1 to +1.6) | +0.3 (-1.0 to +1.5) |
| DET | -1.2 (-2.2 to -0.2) | -3.3 (-5.7 to -0.4) | +3.6 (+2.8 to +4.3) | +7.5 (+5.7 to +9.2) |
| GS | -8.0 (-9.2 to -6.8) | -4.1 (-6.4 to -2.0) | +8.3 (+7.3 to +9.3) | +5.3 (+3.5 to +7.0) |
| HOU | -1.9 (-2.9 to -1.1) | -3.8 (-5.8 to -2.1) | +0.7 (+0.1 to +1.4) | +3.0 (+1.1 to +4.7) |
| IND | +1.1 (+0.2 to +1.9) | +0.3 (-1.1 to +1.6) | -1.8 (-2.4 to -1.2) | -0.8 (-1.7 to +0.3) |
| LAC | +1.3 (+0.3 to +2.2) | +1.2 (-0.7 to +2.7) | -0.4 (-1.1 to +0.4) | -0.6 (-2.9 to +1.5) |
| LAL | +1.3 (+0.4 to +2.2) | +0.9 (-0.8 to +2.5) | +0.1 (-0.6 to +0.8) | +0.2 (-1.3 to +2.0) |
| MEM | -0.2 (-1.1 to +0.7) | -0.7 (-2.9 to +1.5) | -0.6 (-1.4 to +0.1) | -0.3 (-2.0 to +1.5) |
| MIA | +0.6 (-0.6 to +1.7) | +0.4 (-1.5 to +2.8) | +0.6 (-0.6 to +1.7) | +0.4 (-2.4 to +2.4) |
| MIL | +0.5 (-0.4 to +1.3) | +0.6 (-1.5 to +2.3) | -3.5 (-4.1 to -2.8) | -3.5 (-4.7 to -2.3) |
| MIN | +1.3 (+0.4 to +2.1) | +1.7 (-0.4 to +3.7) | -1.5 (-2.3 to -0.7) | -1.5 (-3.5 to +0.3) |
| NO | +2.2 (+1.4 to +3.2) | +6.8 (+5.3 to +8.2) | -1.4 (-2.2 to -0.7) | -4.2 (-5.8 to -2.8) |
| NY | +5.1 (+4.3 to +5.9) | +5.6 (+3.7 to +7.6) | -3.8 (-4.4 to -3.2) | -4.9 (-6.6 to -3.1) |
| OKC | -0.2 (-1.3 to +1.0) | +2.3 (+0.2 to +4.2) | +0.8 (-0.1 to +1.8) | -1.5 (-2.6 to -0.1) |
| ORL | +0.2 (-0.7 to +1.0) | +2.5 (+0.4 to +4.4) | -0.7 (-1.5 to -0.0) | -2.6 (-4.6 to -0.7) |
| PHI | +3.7 (+2.8 to +4.7) | +3.6 (+0.8 to +6.3) | -2.5 (-3.3 to -1.8) | -4.0 (-6.1 to -2.4) |
| PHX | -2.0 (-3.1 to -0.5) | -3.2 (-5.3 to -0.6) | +1.6 (+0.5 to +2.7) | +1.9 (-0.4 to +3.9) |
| POR | +2.0 (+1.1 to +3.0) | +0.2 (-1.8 to +2.3) | -2.8 (-3.5 to -2.1) | -2.1 (-3.6 to -0.4) |
| SA | +3.6 (+2.7 to +4.5) | +3.4 (+1.2 to +5.6) | -3.2 (-3.9 to -2.6) | -3.6 (-4.9 to -2.1) |
| SAC | -4.2 (-5.1 to -3.2) | -9.8 (-11.5 to -8.5) | +3.5 (+2.7 to +4.3) | +6.6 (+4.7 to +8.2) |
| TOR | -1.5 (-2.5 to -0.6) | -1.3 (-3.4 to +0.7) | +1.8 (+1.0 to +2.5) | +1.3 (-0.0 to +2.5) |
| UTAH | -7.7 (-8.5 to -7.0) | -9.1 (-11.1 to -6.7) | +5.8 (+5.0 to +6.5) | +7.4 (+5.7 to +9.0) |
| WSH | -5.1 (-6.2 to -4.0) | -3.7 (-6.1 to -1.2) | +3.2 (+2.6 to +3.9) | +3.6 (+2.2 to +5.1) |

`arena_shot_location_per_arena.csv` adds the two three-point zones, the separate home and visitor figures, game counts, and 2026-27 so far. `arena_shot_location_arena_seasons.csv` has every arena, season and measure.

**Is one arena's figure solid?** Splitting each arena's home games into odd and even halves gives r 0.79 at about 20 home games per half (0.69 to 0.84 by team), which meets the usual bar for ranking (0.7 or above), though the lower end falls just short of it.

### 2. Does it last, or change in steps?

Both. Rim shift verdict: persists.

| Seasons apart | Pairs | r | 95% interval, by team |
|---|---|---|---|
| 1 | 390 | 0.77 | 0.69 to 0.82 |
| 2 | 360 | 0.65 | 0.55 to 0.71 |
| 3 | 330 | 0.54 | 0.42 to 0.63 |
| 4 | 300 | 0.48 | 0.32 to 0.58 |
| 5 | 270 | 0.40 | 0.25 to 0.52 |
| 6 | 240 | 0.33 | 0.14 to 0.47 |
| 7 | 240 | 0.28 | 0.09 to 0.43 |
| 8 | 210 | 0.28 | 0.06 to 0.43 |
| 9 | 180 | 0.34 | 0.12 to 0.50 |
| 10 | 180 | 0.39 | 0.17 to 0.55 |

A step search, set so that one steady series in twenty would show a false step, found 48 steps in 25 of 30 arenas. 9 of them begin in 2020-21. That rate assumes no slow drift. Real drift also produces steps, so the count is probably too high and the dates are approximate.

| Home team | First season at the new level | Before | After |
|---|---|---|---|
| ATL | 2013-14 | +1.9 | -0.5 |
| ATL | 2022-23 | -0.5 | +4.6 |
| BKN | 2015-16 | -0.2 | -2.2 |
| BKN | 2020-21 | -2.2 | +1.2 |
| BOS | 2013-14 | +3.3 | +1.1 |
| BOS | 2020-21 | +1.1 | -3.6 |
| CHA | 2015-16 | +3.6 | +1.4 |
| CHA | 2017-18 | +1.4 | +4.1 |
| CHI | 2018-19 | +0.7 | +3.2 |
| CLE | 2020-21 | -1.3 | +1.4 |
| CLE | 2023-24 | +1.4 | +3.5 |
| DAL | 2022-23 | -1.5 | -0.1 |
| DEN | 2015-16 | +0.8 | +2.5 |
| DEN | 2020-21 | +2.5 | -3.6 |
| DEN | 2022-23 | -3.6 | -0.4 |
| DET | 2023-24 | +0.0 | -2.2 |
| GS | 2018-19 | -1.6 | -4.6 |
| GS | 2021-22 | -4.6 | -9.1 |
| GS | 2024-25 | -9.1 | -4.9 |
| LAC | 2013-14 | +0.1 | +2.1 |
| LAL | 2015-16 | +1.4 | +3.8 |
| LAL | 2022-23 | +3.8 | +0.7 |
| MIA | 2021-22 | -1.5 | +0.5 |
| MIL | 2012-13 | +0.4 | +2.9 |
| MIL | 2018-19 | +2.9 | +0.1 |
| MIN | 2021-22 | -0.7 | +1.2 |
| NO | 2012-13 | -0.5 | +2.2 |
| NO | 2025-26 | +2.2 | +6.8 |
| NY | 2020-21 | +1.9 | +5.0 |
| OKC | 2021-22 | +2.0 | -6.8 |
| OKC | 2022-23 | -6.8 | +1.5 |
| PHI | 2020-21 | -0.9 | +3.6 |
| PHX | 2012-13 | -5.6 | -1.7 |
| PHX | 2016-17 | -1.7 | +1.2 |
| PHX | 2020-21 | +1.2 | -1.7 |
| SA | 2021-22 | -0.5 | +3.6 |
| SAC | 2013-14 | -4.7 | -7.8 |
| SAC | 2016-17 | -7.8 | -4.6 |
| SAC | 2018-19 | -4.6 | -0.6 |
| SAC | 2024-25 | -0.6 | -9.6 |
| TOR | 2018-19 | -0.3 | +3.0 |
| TOR | 2020-21 | +3.0 | -1.7 |
| UTAH | 2016-17 | -1.8 | +1.0 |
| UTAH | 2017-18 | +1.0 | -4.0 |
| UTAH | 2023-24 | -4.0 | -10.0 |
| WSH | 2012-13 | -2.5 | -0.2 |
| WSH | 2020-21 | -0.2 | -11.1 |
| WSH | 2021-22 | -11.1 | -5.5 |

Figures for 2026-27 so far (453 games) agree closely with 2025-26 (r 0.86 across arenas).

### 3. Is it a shift in recorded distance?

Near the hoop, mostly yes. When the rim share is one point higher in an arena, the other zones move by:

| Zone | Change per 1 point more at the rim | 95% interval, by team |
|---|---|---|
| Lane, 4 to 9 ft (%) | -0.77 | -0.86 to -0.68 |
| Lane, past 9 ft (%) | -0.06 | -0.12 to -0.01 |
| Mid-range (%) | -0.16 | -0.31 to -0.02 |
| Corner 3 area (%) | +0.03 | -0.01 to +0.09 |
| Other 3 area, under 27 ft (%) | +0.09 | -0.02 to +0.21 |
| 3 area, 27 to 40 ft (%) | -0.14 | -0.26 to -0.02 |
| Past 40 ft (%) | +0.00 | -0.00 to +0.00 |

Among threes, two things happen. The average recorded distance differs between arenas (0.35 feet: arenas differ), and deep threes (27 to 40 feet) trade partly with other threes (-0.33 per point; -0.47 to -0.13 by team, but -0.49 to +0.11 by season, which includes zero). Ordinary threes trade mainly with mid-range (-0.82): in some arenas more threes are placed just inside the arc.

### 4. Source or ESPN only?

For close shots, in the source both feeds share. In 1,826,042 shots paired one to one (95.7% of ESPN's shots in shared games), the two feeds sit a median of 1.0 foot apart, and 99.9% are within two feet. Arena rim shifts from the two feeds have r 0.985, and the shared shift is as large in NBA Stats coordinates (3.35 against 3.13 points in the same seasons). ESPN does not add the rim effect. This is not a second opinion: the fixed gap described below suggests both feeds carry one original recording.

It does not hold as well farther out. The mid-range shift is 2.02 points in ESPN (all seasons) against 0.97 in NBA Stats (its nine seasons), and for threes under 27 feet the arena figures have r only 0.49.

ESPN's converted positions sit -0.95 foot from NBA Stats along the length of the court (negative means nearer the baseline). The gap is the same in 239 of 270 arena-seasons and between -1.25 and -0.85 in all. The likely source is this repo's own conversion: `espn_raw_to_legacy()` places the hoop 1.25 feet up ESPN's scale, and NBA Stats implies about 0.30. The arena finding does not depend on it. With the hoop moved, the shared rim shift is 3.10 points (2.45 to 3.69 by team; exploratory), and arena figures have r 0.99 with those reported. The same conversion feeds the site's shot zones, which needs its own check.

### 5. Recording or real home behaviour?

Not fully separable. Several signs point to recording, most clearly since 2020-21:

- **Visitors shift too.** Home and visitor rim figures have r 0.77. The part that is only the home team, and that repeats, is 0.46 points, against 2.55 for the shared part.
- **Dunks, since 2020-21.** Average recorded dunk distance differs by 0.36 feet between arenas, and arenas with longer recorded dunks record fewer rim shots (r -0.67, 12 seasons). That hides two periods (exploratory split): r -0.12 through 2018-19 (-0.29 to 0.05 by team), and -0.81 since 2020-21 (-0.90 to -0.67).
- **Make rates.** The check named in the rules was the short-lane make rate: if rim shots are recorded farther out, it should be higher where the rim share is low. It is, but weakly (r -0.20; -0.32 to -0.06 by team), and hardly at all through 2018-19 (-0.03, against -0.33 since). Exploratory: where fewer shots are recorded at the rim, those that are go in more often (r -0.61; -0.40 and -0.51 when the two figures come from opposite teams).
- **Sudden shared changes (exploratory).** In Sacramento, from 2023-24 to 2024-25 the home team's rim figure went from -0.7 to -9.3 and visitors' from -3.0 to -9.1.

Building moves do not settle it. The typical change at the 8 moves was 1.7 points against 1.2 in other season pairs, and 3 of 8 were more than twice their standard error.

| Home team | Move | Season before | Season after | Before | After | Change |
|---|---|---|---|---|---|---|
| BKN | Brooklyn | 2011-12 | 2012-13 | +0.1 | +1.0 | +1.0 |
| SAC | new building | 2015-16 | 2016-17 | -8.4 | -5.5 | +2.9 |
| DET | new building | 2016-17 | 2017-18 | +0.5 | -1.7 | -2.1 |
| MIL | new building | 2017-18 | 2018-19 | +3.8 | +1.1 | -2.7 |
| GSW | new building (opened in the dropped 2019-20 season) | 2018-19 | 2020-21 | -5.2 | -3.8 | +1.4 |
| TOR | Tampa, one season | 2018-19 | 2020-21 | +3.0 | -2.5 | -5.4 |
| TOR | back to Toronto | 2020-21 | 2021-22 | -2.5 | -1.7 | +0.8 |
| LAC | own building, after sharing with LAL | 2023-24 | 2024-25 | +0.5 | +1.4 | +1.0 |

The Lakers and Clippers shared a building for 13 of these seasons. Their rim figures were 1.5 points apart on average; only 25 of 435 pairs of arenas were closer (typical pair 2.8). Their season-to-season movements agree only moderately (r 0.42). That mildly fits a building or crew effect, from one pair only.

### 6. Site features that could inherit it

Read from the code only, in `arena_shot_location_inventory.md`. Exposed: team shot defence, the rim deterrence index, team shot quality, the Momentum page's shot mix, the shot-quality rating variant, player shot charts, rotation rim and mid-range splits, and three animated charts. `tools/plot_shot_chart.R` draws any shot locations it is given.

### Exploratory

The shared rim shift was 1.99 points through 2018-19 and 3.57 from 2020-21. This split was chosen after seeing the season table.

## What could be shown

For the owner; nothing is changed here.

- A team's own home arena supplies half of its games, so a rim share built from all games carries roughly half of its arena's shift. The effect on published team figures is issue 626's subject.
- The hoop position in `espn_raw_to_legacy()` looks about a foot off. It affects every arena alike, but it shifts which shots count as rim shots on the site.
- Rim plus lane out to 9 feet varies less from arena to arena than rim alone.
- An arena correction is possible in principle, since the figure holds within a season. It would need a separate study of whether it improves anything, and must allow for steps between seasons.

## Limits

- No file records where a shot was really taken. The dunk and make-rate checks are indirect.
- Something real that affects both teams in a building would look the same as recording. This matters most before 2020-21, where only the visitor pattern and the rim make rate point to recording.
- The model gives an arena one figure per season. A change during a season is averaged.
- Per-arena intervals rest on few two-week blocks and are optimistic; 30 arenas are shown at once.
- Zones start from whole-foot ESPN positions, so cutoffs are coarse.

## Not checked

- Video, or any record of who entered each game's shots.
- Neutral-site games: no file marks them.
- Playoff games.
- Building opening dates come from public history, not from a file in this repo.
- Most hand-check rows were not looked up a second time by the reviewer.
- Whether correcting for the arena improves any published figure or forecast.

## Reproduce

`Rscript tools/arena_shot_location_study.R`, then `tools/arena_shot_location_rederive.R`, `tools/arena_shot_location_extras.R` and `tools/arena_shot_location_render.R`, from the repo root with the listed files in `cache/arena627/`. `ASL_N_BOOT` shrinks the resamples for a smoke run.
