<!-- Template for home_by_state_study.md. Edit this file, then run
     Rscript tools/home_by_state_render.R ; every double-brace token is a keyed lookup in the
     study's output files (see the renderer). Do not edit the .md by hand. -->
# Where in a game does NBA home advantage show up? (NBA_analytics#564)

Skill: stat-study v1.2. Source commit of the final run: `d4ee65d77eb54a87729d28a1892c43e18693edd2`
(results JSON `settings.source_commit`). Script: `tools/home_by_state_study.R`; statistics path and
helpers `R/home_by_state.R` (tests `tests/test_home_by_state.R`); second derivation
`tools/home_by_state_rederive.R`. This file is rendered from `home_by_state_study.template.md` by
`tools/home_by_state_render.R`: every figure below is a keyed lookup in the results files.
Rules: `docs/research/home_by_state_rules.md`, committed before any real-data figure was computed,
with dated amendments appended after results (see "What was seen before the final run").
Research only: nothing here changes the pipeline or the site.

Branch: from `main` (the #556 fourth-quarter code it uses is merged). It reads, read-only, the #556
download in the `fourth-quarter-556` worktree. Sibling study on home advantage by season and team:
NBA_analytics#561; this study does not repeat it and its home-win shares are context only.

Note on the holdout: the holdout seasons were printed in all three full runs and in the sensitivity
run (four code versions, one set of rules), so no holdout figure here is a once-only look. See "What was seen before the final run".

## Answer
**Read this first.** The sign of the main close-and-late result depends on how a play is assigned to
a possession, a choice made after the results were seen. Under the final assignment, close and late
minus rest is 1.1 (-0.3 to 2.5); under the rules' literal assignment it is
-6.7 (-8.6 to -4.7) (beyond chance). The close-and-late
part of this study is exploratory, not a confirmed test.

**By quarter** (13 older seasons, garbage time dropped), the home side scored more points per 100
possessions than the road side in every quarter: 3.3 (2.7 to 3.8) in the first,
2.9 (2.4 to 3.4) in the second, 3.0 (2.5 to 3.5) in the third and
2.1 (1.5 to 2.7) in the fourth (about 260,000 to 390,000 possessions a side
each). The fourth quarter is lower than the first, +1.2 (0.3 to 2.0): beyond chance, and the third,
+0.9 (0.1 to 1.7): beyond chance; quarters 1 to 3
against each other: +0.4 (-0.4 to 1.2): cannot be told apart, could detect about 1.1 (1 vs 2), -0.1 (-0.9 to 0.6): cannot be told apart, could detect about 1.1 (2 vs 3).
Of the six quarter pairs, those two (1 and 3 against 4) exclude zero; 2 against 4 is
+0.8 (-0.1 to 1.5): cannot be told apart, could detect about 1.2. So the home advantage is not shown to be even: quarters 1 to 3 cannot be
told apart, and the fourth (garbage time dropped) is lower than the first and the third. In points: 0.86,
0.68, 0.70 and
0.39 a quarter; 2.55 a game on final scores.

**Close and late** (last five minutes of the fourth quarter or overtime, margin 5 or fewer): home
4.0 (2.6 to 5.4) per 100 on 60,371 / 59,111 possessions in
7,522 games, against 2.8 in the rest of the
game. The main test, close and late minus rest, is **1.1 (-0.3 to 2.5)**
(game bootstrap, as the rules fix): cannot be told apart on all three block choices; this sample could detect a true
difference of about 2.0 per 100 (about 2.1
on the widest of the three block choices).
With garbage time kept: 1.4 (0.1 to 2.8): checks disagree, could detect about 2.2.

**This verdict moved with the code.** The same test, same rules, gave 3.73 (1.82 to 5.64)
in the first run (beyond chance on game and date blocks), -2.17 (-4.19 to -0.07) in the second
(beyond chance on game and date blocks) and 1.12 (-0.25 to 2.54) in the final run, after two
fixes made once those results were seen. With the rules' literal play assignment and only the
first fix (sensitivity run): -6.7 (-8.6 to -4.7), beyond chance. Under that
assignment a basket that ends a possession is classified by the next possession's state, so a basket
that takes the margin past 5 moves out of close and late; the final assignment classifies each play
with the possession that produced it. That choice was made after looking, and the sign of the main
test depends on it.

Arguments for the final assignment that do not rest on the result. They were made after the look,
not set in advance, so they do not turn the main test into a confirmed one:
- The literal rule classes a made basket by the margin after it, so whether a basket counts as close
  and late depends on the basket itself: it selects on the outcome.
- Both versions have the same close-and-late possessions (60,371 home, 59,111 road
  under the final assignment; 60,371 and 59,111 under the literal one), but the
  literal one credits them with 135,267 points against 129,221:
  it counts points scored on possessions that are not in the cell.
- On the 15 valid round-2 hand-check stretches, the reader's points equal the final assignment in
  14 and the literal assignment in 3 (same code, `round2_stretches` in the sensitivity file).

What the study concludes, under the final assignment: in the older seasons no extra close-and-late
home advantage is shown, 1.1 (-0.3 to 2.5), cannot be told apart,
detectable size about 2.1. In the holdout the same row is
5.2 (1.5 to 8.8), beyond chance: a close-and-late extra is
shown there. Holdout minus older on that row is +4.0 (0.0 to 7.7): checks disagree, could detect about 5.8
(without 2020-21: beyond chance). The holdout was seen four
times and the assignment was chosen after looking, so the holdout extra is not a confirmed result.

Holdout seasons (seen four times): close and late minus rest 5.2 (1.5 to 8.8)
on 8,381 / 8,367 possessions; holdout minus older on that difference,
+4.0 (0.0 to 7.7): checks disagree, could detect about 5.8, and without 2020-21 in the older group
+4.2 (0.3 to 7.8): beyond chance. The figure moved with the fixes; under the
literal assignment it is +10.9 (5.6 to 16.3). 2026-27 (180 games with a
close-and-late possession): close and late -4.7 (-13.7 to 3.7), too small to read.

Free throws and fouls, close and late, home minus road per 100 possessions: free-throw attempts
4.1 (3.1 to 5.2): beyond chance (rest of game 1.0 (0.8 to 1.1): beyond chance); fouls by the
rules' count -3.6 (-4.4 to -2.8): beyond chance; by `pf2` (added after the first look)
-3.4 (-4.1 to -2.6): beyond chance. These also depend on the play assignment: under the literal one,
free throws 3.0 (2.0 to 3.9): beyond chance, fouls (rules) -3.7 (-4.5 to -2.9): beyond chance,
`pf2` -3.4 (-4.1 to -2.6): beyond chance. Free throws close and
late go mostly to the side that is ahead; with the who-led rows balanced, the home figure is about
3.0 attempts per 100.

**Per team: do not rank** (split-half r 0.04,
-0.07 to 0.14); left unranked.

## Question
Where in a game does home advantage show up: by quarter, by score margin at the start of a quarter,
and late in close games? Unit: the game (every figure is a sum over games), reported by league-season
group. Population: NBA regular-season games in the 13 older (#556 "fit") seasons 2006-07 to 2011-12,
2013-14, 2017-18, 2018-19, 2020-21 to 2023-24; the holdout seasons 2024-25 and 2025-26; 2026-27 to
date (399 games). Postseason apart. A figure counts as
an answer when its 95% interval is given with its possession count; "too small" is a valid answer
(fewer than 300 games in a cell).

## Data
- Play-by-play from the #556 download (`.nba-worktrees/fourth-quarter-556/cache/q4/pbp_<season>.rds`,
  read with `readRDS` only) for 2006-07 to 2024-25, and the project cache (read only) for 2025-26 and
  2026-27. Nothing was downloaded. Each fit-season file's md5 equals the as-checked md5 #556 recorded
  in `fourth_quarter_rules.json` (the script stops otherwise). Deviation from the rules note: the rules
  said "manifest"; the manifest holds the download-time md5, which differs since #556's loader
  re-saved each file in play order. 2024-25 has no recorded as-checked md5; its md5 is listed.
- Same game checks as #556 (rules note). Games kept, regular season: 1,207 / 1,213 / 1,228 / 1,224 / 1,218 / 986 / 1,202 / 1,211 / 1,227 / 1,080 / 1,227 / 1,224 / 1,225 (older seasons
  in order), 1,229 / 1,229 (holdout), 399 (2026-27). Postseason games kept:
  1,078 older, 169 holdout.
- Comparability, per regular-season game (JSON `audit.checks.<season>.per_game`): personal fouls
  40 to 49, free throws 43 to 52, technical plays
  1.8 to 3.4; fouls without a team at most 0.08 a game,
  free throws without a team at most 0.002. Foul types are listed per season.
- 2019-20 dropped by rule (no with/without run). 2020-21 (few or no fans) is shown apart and the older
  group is shown without it.

## Method
- Possessions: event-counted with `fq_states()` / `fq_possessions()` (`R/fourth_quarter.R`, the
  `R/live_possession.R` rules), every period including overtime.
- A possession is close and late when it starts in the fourth quarter with 5:00 or less left, or in
  overtime, and the absolute margin before its first play is 5 or fewer. "Before its first play" is
  the running score after the play that handed over the ball (`hbs_start_margin()`; amendment 1). A
  play's points, free throws and fouls belong to the possession it ends or continues
  (`hbs_play_row()`; amendment 2, which departs from the rules' literal wording; sensitivity run below).
- Garbage time: #556 main rule (25/20/15), fourth quarter only. Every table is given dropped and kept.
- Measures, home minus road: points per 100 possessions (each side's own possessions), points per game
  in the cell and per game played, free-throw attempts and personal fouls per game and per 100.
- Intervals: 95% percentile, block bootstrap, 1,000 resamples, seed 564. Three block
  choices: the game, the date (all games that day) and, added after the third look, the home
  team-season (all of one team's home games in a season). Blocks in the older group (games / dates /
  team-seasons): 15,472 / 2,062 / 390; holdout 2,458 / 329 / 60; 2026-27 399 / 56 / 30.
  Tables show the game interval (the rules' choice); all three are in `home_by_state_cells.csv`
  with block counts, and cells with fewer than 30 blocks are flagged (`few_blocks`). Per-season rows use
  game blocks only. On the headline cells game and date intervals differ by at most
  0.16 per 100.
- The main test's difference is of the two pooled per-100 figures over the same resampled games
  (paired through the bootstrap), not a mean of per-game differences (amendment 3).
- Verdict words come from the results: "beyond chance" when every block choice's interval excludes
  zero, "cannot be told apart" when none does, "checks disagree" otherwise. Beside each "cannot be told
  apart" is the size the widest interval could detect: 2.8 standard errors (80% power at the 5% level),
  the standard error taken as the half-width divided by 1.96.
- Season changes: difference of independent bootstraps of the two groups.
- Per-team check: skill section 5 recipe at full halves (odd and even games in date order),
  team-season figure = close-and-late net points per 100 at home minus on the road.
- Added after the rules (decide nothing): the who-led split (`CLL` cells); the `pf2` foul count, which
  leaves out "Offensive Foul Turnover" (the turnover row ESPN logs beside an "Offensive Foul" row) and
  "No Foul", both matched by the rules' foul test. Added after the third look: the third block
  choice, the quarter-against-quarter comparisons and the sensitivity run.

## What was seen before the final run
The study fits and tunes nothing, and nothing is scored against the holdout: the holdout seasons
are described. But real-data figures were printed three times before the final tables (a smoke run without
the holdout, then runs 1 and 2 with it), and two code fixes were made after reading them (rules file, "Amendments"):
- **13:24 EST:** rules committed (`home_by_state_rules.md`).
- **13:53, smoke run** on 2021-22 and 2026-27 (20 resamples, first-pass code). Its second-derivation
  printout for 2021-22: close and late 1.72 per 100, rest 1.87,
  difference -0.155. No holdout season was in it.
- **13:58, run 1** (first-pass code; kept as `home_by_state_first_pass_*`): older close and late
  6.50 (4.64 to 8.40), minus rest 3.73 (1.82 to 5.64); holdout close and
  late 7.90 (2.88 to 12.77), minus rest 6.16 (0.92 to 11.18); 2026-27
  close and late -13.42 (-27.04 to -1.08). The who-led split (14:05) and `pf2` (14:06)
  were added after these tables. The round-1 hand-check then showed the margin was read before
  the hand-over play: **margin fix, 14:12** (amendment 1).
- **14:41, run 2** (margin fix; its files were overwritten, figures from the session printout,
  `home_by_state_printed_before_final.json`): older close and late 0.76 (-1.17 to 2.78), garbage
  kept -4.25 (-7.13 to -1.48); close and late minus rest -2.17 (-4.19 to -0.07);
  holdout close and late 11.13 (5.81 to 16.57), minus rest 9.53 (4.02 to 15.11).
  That run also had a coding fault (a length-1 `ifelse` result flagged every late possession as close
  in the play classification). Reading these results led to the vector fix and the **play-row fix,
  14:42** (amendment 2). The round-2 hand-check sample was drawn by this run.
- **14:48, run 3** (final code): the tables below. Rerun at 19:00 after the statistics path moved into
  `R/` (identical outputs, `home_by_state_refactor_check.json`), and again after the review additions.
- **After the final run, sensitivity run** (fourth code version, holdout printed): see Verification.
- **Re-run from committed code** (re-review of PR #577): the results were first produced on
  uncommitted code, so both modes were re-run from a committed head; `settings.source_commit` names it.

## Verification
- **Look-ahead test** (`tests/test_home_by_state.R`): runs the study's own statistics path
  (`hbs_summarise_group`, `hbs_compare`, `hbs_compare_within`, `hbs_team_rel`, `hbs_home_win`, with the
  script's seeds and row selection) on synthetic games with a planted future season, changes that
  season's outcomes and reruns: older-group estimates, all intervals, bootstrap draws, per-season
  tables, the comparisons, the per-team reliability and the home-win share are identical; the future
  group does change. There are no tuned values to check. Season files are derived one season at a
  time. The hand-check pool leaves out 2026-27 by code (`pools` skips the current season).
- **Refactor check:** moving the statistics path into `R/home_by_state.R` changed no output; md5 of the
  committed cells, per-season, comparison and round-2 stretch files before and after are in
  `home_by_state_refactor_check.json` (all identical).
- **Sensitivity run** (`HBS_PLAY_ASSIGN=literal`, `home_by_state_sensitivity_literal.json`): the rules'
  literal play assignment with the margin fix only. Older close and late -3.5 (-5.3 to -1.6), rest
  3.2 (2.9 to 3.5), difference -6.7 (-8.6 to -4.7); garbage kept
  -6.4 (-8.3 to -4.5). Holdout (seen four times) difference 4.2 (-0.9 to 9.4);
  holdout (seen four times) minus older on it +10.9 (5.6 to 16.3).
- **Second derivation** (`tools/home_by_state_rederive.R`): a per-play loop with `possession_states()`,
  its own clock, margin, garbage-time and possession-start code, over the same
  15,472 older-season games. Close and late, garbage kept: 3.9117 per 100
  against the study's 3.9117; dropped 3.9513 against
  3.9513; rest of game 2.4801 (kept) and
  2.8292 (dropped) against 2.4801 and
  2.8292; the difference 1.1221 against
  1.1221; possessions 61,082 /
  59,786 against 61,082 / 59,786. Whole-game points
  1,645,428 / 1,605,939 equal the study's sums of final scores.
  Limits of this check: it uses the study's loader and game list, and both fixes were applied to it
  in step with the study. It checks the code against the written decisions, not the decisions.
- **Hand-checks:** read play by play against the text by separate AI agents (Claude subagents), not
  by a person, without looking at the automated flags first. For points, both rounds' readers were
  told to count "points home and road during" the close-and-late possessions; that wording matches
  the final assignment, so argument (c) above shows the code matches the readers' brief, not what the
  rules meant.
- **Hand-check, round 1 (as found, first-pass code):** 30 stretches seeded 564
  (`home_by_state_round1_handcheck_*.csv`). Exact on both sides' possessions: **4 of
  30**; same total but split differs 6; total off by 1 in 12, by 2 in 3, by 3
  or more in 5; points differ in 17; hand 460 possessions against 467;
  4 stretches unclear (a "defensive rebound" credited to the shooting team with no row for the
  change of ball). The main cause was systematic: the first pass judged a possession's margin before
  the play that handed over the ball (for example game 401071214 at 1:36: Ibaka's tip-in leaves
  85-79, but the next Chicago possession was marked close). Redrawing with seed 564 under the final
  code gives a different sample (`handcheck_round1_sample_same`); the eligible games changed with the
  margin fix; the frozen round-1 sample stands as drawn.
- **Hand-check, round 2 (seed 5642, round-1 games excluded):** drawn by run 2, whose close-and-late flag
  was wrong, so 15 of its 30 stretches hold no close-and-late possession by hand or by the final
  code (0 and 0). On the 15 that do: possessions exact on both sides in **4 of 15**;
  off by 1 in 8, by 2 in 3, by 3 or more in 0; hand 248 possessions against
  258 (the event count is 4% high); 0 unclear. Points against the final code
  (`home_by_state_round2_handcheck_stretches_final.csv`): equal in 14 of 15 (280208001: hand 8-11, event 6-11).
  Causes of the 11 possession gaps (`home_by_state_round2_causes.csv`, classified from the reader's
  notes): an empty possession when a rebound, buzzer shot or turnover is the last play of the period
  (6; whether to count it is a definition choice); an and-one with a
  missed free throw split into extra possessions (2); a jump ball
  tagged to the wrong team (1); a team rebound labelled "defensive"
  for the shooting team (2). The round-2 points
  comparison in `home_by_state_round2_handcheck_stretches.csv` was made against the run-2 code and is
  superseded. The sample is fresh relative to the margin fix, but the play-row fix was found from
  results, not from these samples.
- Tests: `Rscript tests/test_home_by_state.R` (helpers and the look-ahead test) and
  `tests/test_home_by_state_render.R` (this file equals its render), both passing.
- Context check: home-win shares from these games equal the owner's figures
  (8,989 of 15,472,
  58.1%; holdout (seen four times) 1,350 of
  2,458, 54.9%;
  203 of
  399, 50.9%).

## Data quality
- Games dropped by the checks, regular season (older seasons in order): 8, 5, 1, 2, 9, 5, 24, 17, 5, 1, 4, 7, 7; holdout
  5, 5; 2026-27 0. Reasons, all regular seasons (a game can have
  several): running score falls in play order 74; final does not match summed
  scoring plays 56; too few plays with a team 1; a quarter missing
  8; non-league team (All-Star and Rising Stars) 22. Listed by id
  in the JSON (`audit.checks.<season>.dropped_regular_games_listed`).
- No exact duplicate rows; no duplicate `(game_id, game_play_number)` keys after play order.
- Clock text parsed on every fourth-quarter and overtime play.
- Foul and free-throw team tags: at most 0.080 fouls a game without a team.
- Mistyped rows seen in the hand-check: team rebounds labelled "defensive" for the shooting side,
  a jump ball tagged to the losing side, missing rebound rows after blocks.

## Findings
Home minus road, points per 100 possessions (95% game-bootstrap interval), garbage time dropped.
Possessions are home / road. Date and team-season intervals and the "kept" version:
`home_by_state_cells.csv`.

| Cut | Older 13 seasons | Holdout 2024-25 + 2025-26 (seen four times) | 2026-27 (399 games) |
|---|---|---|---|
| Quarter 1 | 3.3 (2.7 to 3.8); 381,059 / 380,218 | 2.2 (0.9 to 3.5); 63,148 / 63,111 | 2.6 (-0.7 to 6.1) |
| Quarter 2 | 2.9 (2.4 to 3.4); 376,766 / 377,013 | 0.9 (-0.4 to 2.2); 62,706 / 62,695 | -1.6 (-4.9 to 2.0) |
| Quarter 3 | 3.0 (2.5 to 3.5); 371,869 / 372,147 | 2.1 (0.7 to 3.5); 62,274 / 62,327 | 3.7 (0.2 to 7.2) |
| Quarter 4 | 2.1 (1.5 to 2.7); 267,592 / 267,612 | 2.7 (1.1 to 4.3); 40,342 / 40,349 | 0.9 (-2.9 to 4.8) |
| Quarter 4, garbage kept | 0.9 (0.4 to 1.4) | 1.4 (0.2 to 2.6) | 0.9 (-2.2 to 4.0) |
| Overtime (892 / 114 / 16 games) | 4.1 (1.2 to 7.3); 10,425 / 10,351 | 4.3 (-4.2 to 12.5), too small | too small |
| Whole game | 2.9 (2.6 to 3.1) | 1.9 (1.3 to 2.6) | 1.5 (-0.2 to 3.2) |
| Close and late | 4.0 (2.6 to 5.4); 60,371 / 59,111 | 6.9 (3.4 to 10.3); 8,381 / 8,367 | -4.7 (-13.7 to 3.7); 180 games, too small |
| Rest of game | 2.8 (2.6 to 3.1) | 1.7 (1.0 to 2.5) | 1.7 (0.0 to 3.4) |
| **Close and late minus rest** (sign depends on the play assignment; literal: -6.7 (-8.6 to -4.7)) | **1.1 (-0.3 to 2.5)** | 5.2 (1.5 to 8.8) | -6.4 (-15.7 to 2.4) |
| same, garbage kept | 1.4 (0.1 to 2.8) | 5.6 (2.1 to 9.0) | -6.5 (-15.8 to 1.9) |

Main test on the other block choices (older): date -0.1 to 2.5, home
team-season -0.4 to 2.6.

Quarters against each other (paired, same resampled games; added after the third look):
- Older: 1 minus 2 +0.4 (-0.4 to 1.2): cannot be told apart, could detect about 1.1; 1 minus 3 +0.3 (-0.5 to 1.0): cannot be told apart, could detect about 1.2;
  1 minus 4 +1.2 (0.3 to 2.0): beyond chance; 2 minus 3 -0.1 (-0.9 to 0.6): cannot be told apart, could detect about 1.1; 2 minus 4
  +0.8 (-0.1 to 1.5): cannot be told apart, could detect about 1.2; 3 minus 4 +0.9 (0.1 to 1.7): beyond chance.
- Holdout (seen four times): 1 minus 4 -0.4 (-2.5 to 1.6): cannot be told apart, could detect about 3.1; 2 minus 4 -1.7 (-3.7 to 0.3): cannot be told apart, could detect about 3.1.

Points per game in the cell (older seasons): 0.86,
0.68, 0.70 and
0.39 by quarter (fourth, garbage dropped),
2.64 a game (2.55 on final scores);
close and late 0.49 per game that had one
(0.24 per game played). Holdout (seen four times): 1.79
a game (1.69 on final scores); 2026-27:
1.30 (1.42).

Free throws and fouls, home minus road (older seasons; per 100 possessions). "Fouls, rules" is the
foul count fixed in the rules; `pf2` was added after the first look:

| Cut | Free-throw attempts | Fouls, rules | Fouls, `pf2` |
|---|---|---|---|
| Quarter 1 | +0.9 (0.7 to 1.2) | -0.8 (-1.0 to -0.6) | -0.7 (-0.9 to -0.6) |
| Quarter 2 | +0.9 (0.6 to 1.2) | -0.6 (-0.8 to -0.4) | -0.5 (-0.7 to -0.3) |
| Quarter 3 | +0.9 (0.6 to 1.2) | -0.6 (-0.8 to -0.4) | -0.5 (-0.7 to -0.4) |
| Quarter 4 (dropped) | +1.8 (1.4 to 2.3) | -1.3 (-1.6 to -1.0) | -1.2 (-1.4 to -0.9) |
| Close and late | +4.1 (3.1 to 5.2) | -3.6 (-4.4 to -2.8) | -3.4 (-4.1 to -2.6) |
| Rest of game | +1.0 (0.8 to 1.1) | -0.7 (-0.8 to -0.6) | -0.6 (-0.7 to -0.5) |
| Close and late minus rest | +3.1 (2.1 to 4.2) | -3.0 (-3.8 to -2.1) | -2.8 (-3.5 to -2.0) |

By who led at the possession's start (added after the rules; older seasons, per 100):

| Close and late, possession starts with | Games | Possessions | Points | Free throws | Fouls (`pf2`) |
|---|---|---|---|---|---|
| home ahead | 5,578 | 27,514 / 28,223 | +7.6 (5.8 to 9.4) | +27.1 | -13.4 |
| road ahead | 5,084 | 25,607 / 23,854 | +0.5 (-1.4 to 2.5) | -21.2 | +7.6 |
| tied | 3,191 | 7,250 / 7,034 | +1.9 (-1.6 to 5.4) | +2.0 | -1.7 |

Reading: the leading side gets most late free throws. The mean of the "home ahead" and "road ahead"
rows (a rough balance of who leads, no interval computed) gives a home figure of about
4.0 points, 3.0 free throws and -2.9 fouls per 100, near the raw figures.

Margin at the start of quarters 2-4 (`B` cells, older seasons): the home figure is positive in every
absolute-margin bucket, 0.4 to 3.4 per 100; within a bucket it is larger when the road side
leads (for example start of quarter 3, 6-10 points: road ahead 6.5,
home ahead 0.9). Shown, not interpreted.

Seasons (`home_by_state_per_season.csv`; differences in `home_by_state_comparisons.csv`). There are
200 season-comparison rows, 60 of them with a game interval that excludes zero; of the
5 holdout-minus-older quarter and overtime rows, 1 does. Read single rows with that in mind.
- Holdout (seen four times) minus older: quarter 1 -1.0 (-2.5 to 0.3): cannot be told apart, could detect about 3.0, quarter 2
  **-2.0 (-3.4 to -0.6): checks disagree, could detect about 3.0**, quarter 3 -0.9 (-2.4 to 0.6): cannot be told apart, could detect about 3.2,
  quarter 4 +0.6 (-1.2 to 2.3): cannot be told apart, could detect about 3.3, overtime +0.1 (-9.1 to 8.6): cannot be told apart, could detect about 12.7,
  whole game -1.0 (-1.6 to -0.2): checks disagree, could detect about 2.5, close and late
  +2.9 (-0.9 to 6.5): cannot be told apart, could detect about 5.7. Without 2020-21 in the older group: whole game
  -1.1 (-1.8 to -0.3): checks disagree, could detect about 2.6, quarter 2
  -2.0 (-3.5 to -0.6): checks disagree, could detect about 3.0.
- Free throws and fouls, holdout (seen four times) minus older, home minus road: free throws per game played
  -0.46 (-0.84 to -0.10): checks disagree, could detect about 0.91; per close-and-late game
  -0.22 (-0.47 to 0.01): cannot be told apart, could detect about 0.40. Fouls (`pf2`) per game played
  +0.32 (0.13 to 0.53): checks disagree, could detect about 0.58; per close-and-late game
  +0.08 (-0.05 to 0.22): cannot be told apart, could detect about 0.23. The two rows have different denominators.
- 2020-21 against the other 12 older seasons: whole game -1.9 (-3.0 to -0.8): checks disagree, could detect about 3.5,
  quarter 1 -2.6 (-4.7 to -0.6): checks disagree, could detect about 4.9, quarter 4
  -2.9 (-5.5 to -0.1): checks disagree, could detect about 4.2; close and late
  +1.0 (-4.3 to 6.5): cannot be told apart, could detect about 7.7.
- 2026-27 against older: quarter 2 -4.4 (-7.8 to -0.8): beyond chance; whole game
  -1.4 (-3.2 to 0.4): cannot be told apart, could detect about 4.1. With
  399 games, and
  180 with a close-and-late possession, these are too small to read a
  pattern from (the close-and-late interval is 17 points per 100 wide).
- Per season (older), close and late ranges from -0.4 to 7.6 per 100, with intervals
  9 points wide on average.

Per team: close-and-late home-minus-road net per 100, odd vs even games,
390 team-seasons, median
303 possessions per half:
r = 0.04 (-0.07 to
0.14), Spearman-Brown
0.08 (labelled: a full-season figure), share of
variance between team-seasons 4%.
Whole-game version for comparison: r = 0.17
(0.07 to 0.27),
also below the bar. **Verdict: do not rank** (left unranked, per the owner). More data per team cannot
help much: 96% of the variation
in a half-season figure is chance.

Postseason (apart): older seasons, 1,078 games, whole game
5.4 (4.5 to 6.4), close and late 1.9 (-3.0 to 6.8); holdout (seen four times)
169 games, too few to judge.

## Recommendations for the owner

1. Do not rank teams by late-game home advantage: split-half r =
   0.04 (whole game 0.17),
   far below the 0.5 bar.
2. Live win-probability model (`R/live_wp.R`, home court applied evenly over the time left through
   m times f): do not add a late-game home term on this study. The main test shows no extra
   close-and-late home advantage under the final assignment (1.1 (-0.3 to 2.5), could
   detect about 2.1), but its verdict moved with code fixes made after
   looking and turns negative under the rules' literal play assignment
   (-6.7 (-8.6 to -4.7)), so it is no basis for a change in either direction. The data do not support "even through the game" either: quarter 4 is lower than quarter 1
   (+1.2 (0.3 to 2.0): beyond chance). Whether the model should taper home court late is not answered here.
3. `HCA_POINTS` (2.40 in `config.R`; copies in `build_game_details.R` and `build_momentum_dataset.R`)
   against the final-score home margin per game: older 2.55 (2.33 to 2.77), holdout (seen four times) 1.69 (1.09 to 2.33),
   2026-27 1.42 (-0.09 to 2.90). Against the constant, the holdout interval
   (seen four times) is below it on the game and date blocks, contains it on the team-season block: checks disagree (team-season block 0.23 to 3.12); older, all three block intervals contain the constant. Two cautions: the
   constant was set with these seasons already known, and it is a home term inside a rating model,
   while these are raw home margins (no adjustment for who played whom). The size question belongs to
   the sibling study NBA_analytics#561.
4. A lead, from 15 stretches read by AI agents, not a measured error rate: the event possession count runs about 4% high in close-and-late play on the 15 valid round-2
   stretches (exact in 4 of 15). Two causes are definitional and fixable in `fq_possessions`:
   empty end-of-period possessions and an and-one with a missed free throw. Home-minus-road per 100 is
   less affected than either side's rate.
5. Future foul counts: consider `pf2` (no offensive-foul turnovers or "No Foul" rows), fixed in a rules
   note before use, since here it was added after the first look.

## What could be shown
Nothing per team. If anything, a league note in context: "home teams score about
3 more points per 100 possessions than visitors over a game". Older
seasons 2.9 (2.6 to 3.1), holdout (seen four times) 1.9 (1.3 to 2.6). It is not
current-season data, so it would be labelled context. Recommendation only.

## Limits
- Event-counted possessions: off by 1 or 2 in 11 of the 15 valid round-2 stretches; the event count
  runs about 4% high in close-and-late play. Both sides are affected alike, so home-minus-road per
  100 is less affected than either rate.
- The close-and-late state depends on the margin, and the margin depends on who just scored: a home
  basket can push the next road possession out of the state. This is in the rule itself. Per-100
  figures compare each side's own possessions, which is why they are the headline.
- Free throws and fouls are counts of who shot and who was charged. They say nothing about why.
- The main test's verdict changed across code versions; two fixes were made after looking; its sign
  depends on the play assignment (sensitivity run: -6.7 (-8.6 to -4.7)); the
  holdout was seen four times. See "What was seen before the final run".
- The "who led" balance has no interval and was added after the rules.
- 2026-27 is 399 games.

## Not checked
- No 2026-27 or postseason close-and-late stretch was hand-checked (the pool leaves out 2026-27;
  postseason games were not in it).
- Margin-bucket and quarter possession counts were not hand-checked here (they rest on #556's
  fourth-quarter hand-checks and this study's close-and-late ones).
- 15 of the 30 round-2 stretches hold no close-and-late possession; for them the reader checked the
  score columns, not every play.
- The round-1 reader's foul and free-throw team-tag tally is in the reader's report only, not a file.
- Some round-1 fouls named players who appear nowhere else in the window; the reader matched them to
  teams from memory.
- Summary phrases that join several rendered figures (for example "not shown to be even", "quarters
  1 to 3 cannot be told apart", "go mostly to the side that is ahead", "Not shown to be even" in the
  PR body, and recommendation 2's reading) were checked by hand against the rendered figures, not
  rendered from a key.
- No hand-check was read by a person; both rounds were read by AI agents.
- 2024-25's play-by-play file has no as-checked md5 from #556 to compare with.
- The "who led" balance and the `pf2` foul count were added after the rules and have no hand-check of
  their own.
- The round-2 cause classes were assigned from the reader's notes, not re-read against the plays.
- The second derivation shares the study's loader, game list and fixes, and was not rerun for the
  review additions: nothing independently checks the team-season intervals, the verdict and
  detectable-size columns, the quarter-pair rows or the sensitivity run (one code path each).
- Nothing about officials, crowd size or travel is in the data.

## Reproduce
From the repo root of a worktree beside `fourth-quarter-556`:
`Rscript tools/home_by_state_study.R`, `HBS_PLAY_ASSIGN=literal Rscript tools/home_by_state_study.R`
(sensitivity), `Rscript tools/home_by_state_rederive.R`, then `Rscript tools/home_by_state_render.R`
(and `--check` to confirm this file matches).
Env vars: `HBS_N_BOOT` (resamples, default 1000), `HBS_SEASONS` (limit seasons for a smoke run),
`HBS_Q4_CACHE`, `HBS_SHARED_CACHE`, `HBS_556_RULES` (paths). The script keeps the frozen round-1 and
round-2 hand-check files if present.
