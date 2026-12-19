<!-- Template for home_by_state_study.md. Edit this file, then run
     Rscript tools/home_by_state_render.R ; every double-brace token is a keyed lookup in the
     study's output files (see the renderer). Do not edit the .md by hand. -->
# Where in a game does NBA home advantage show up? (NBA_analytics#564)

Skill: stat-study v1.2. Source commit of the final run: `{{ J("settings", "source_commit") }}`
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
minus rest is {{ CI("older13", "CL_minus_REST|drop::per100") }}; under the rules' literal assignment it is
{{ SENS("older13", "CL_minus_REST|drop::per100") }} ({{ SENSV("older13", "CL_minus_REST|drop::per100") }}). The close-and-late
part of this study is exploratory, not a confirmed test.

**By quarter** (13 older seasons, garbage time dropped), the home side scored more points per 100
possessions than the road side in every quarter: {{ CI("older13", "Q1|drop::per100") }} in the first,
{{ CI("older13", "Q2|drop::per100") }} in the second, {{ CI("older13", "Q3|drop::per100") }} in the third and
{{ CI("older13", "Q4|drop::per100") }} in the fourth (about {{ QPOSS_RANGE("older13") }} possessions a side
each). The fourth quarter is lower than the first, {{ WCMP("older13", "Q1", "Q4") }}, and the third,
{{ WCMP("older13", "Q3", "Q4") }}; quarters 1 to 3
against each other: {{ WCMP("older13", "Q1", "Q2") }} (1 vs 2), {{ WCMP("older13", "Q2", "Q3") }} (2 vs 3).
Of the six quarter pairs, those two (1 and 3 against 4) exclude zero; 2 against 4 is
{{ WCMP("older13", "Q2", "Q4") }}. So the home advantage is not shown to be even: quarters 1 to 3 cannot be
told apart, and the fourth (garbage time dropped) is lower than the first and the third. In points: {{ f(C("older13", "Q1|drop::per_game"), 2) }},
{{ f(C("older13", "Q2|drop::per_game"), 2) }}, {{ f(C("older13", "Q3|drop::per_game"), 2) }} and
{{ f(C("older13", "Q4|drop::per_game"), 2) }} a quarter; {{ f(C("older13", "GAME|keep::per_game"), 2) }} a game on final scores.

**Close and late** (last five minutes of the fourth quarter or overtime, margin 5 or fewer): home
{{ CI("older13", "CL|drop::per100") }} per 100 on {{ POSS("older13", "CL|drop::per100") }} possessions in
{{ G_IN("older13", "CL|drop::per100") }} games, against {{ E("older13", "REST|drop::per100") }} in the rest of the
game. The main test, close and late minus rest, is **{{ CI("older13", "CL_minus_REST|drop::per100") }}**
(game bootstrap, as the rules fix): {{ V("older13", "CL_minus_REST|drop::per100") }} on all three block choices; this sample could detect a true
difference of about {{ MDE("older13", "CL_minus_REST|drop::per100") }} per 100 (about {{ VM("older13", "CL_minus_REST|drop::per100") }}
on the widest of the three block choices).
With garbage time kept: {{ CIV("older13", "CL_minus_REST|keep::per100") }}.

**This verdict moved with the code.** The same test, same rules, gave {{ FP("older13", "CL_minus_REST|drop::per100") }}
in the first run ({{ FPV("older13", "CL_minus_REST|drop::per100") }} on game and date blocks), {{ PB("older13", "CL_minus_REST|drop::per100") }} in the second
({{ PBV("older13", "CL_minus_REST|drop::per100") }} on game and date blocks) and {{ CI("older13", "CL_minus_REST|drop::per100", 2) }} in the final run, after two
fixes made once those results were seen. With the rules' literal play assignment and only the
first fix (sensitivity run): {{ SENS("older13", "CL_minus_REST|drop::per100") }}, {{ SENSV("older13", "CL_minus_REST|drop::per100") }}. Under that
assignment a basket that ends a possession is classified by the next possession's state, so a basket
that takes the margin past 5 moves out of close and late; the final assignment classifies each play
with the possession that produced it. That choice was made after looking, and the sign of the main
test depends on it.

Arguments for the final assignment that do not rest on the result. They were made after the look,
not set in advance, so they do not turn the main test into a confirmed one:
- The literal rule classes a made basket by the margin after it, so whether a basket counts as close
  and late depends on the basket itself: it selects on the outcome.
- Both versions have the same close-and-late possessions ({{ N(FIN("home_poss")) }} home, {{ N(FIN("road_poss")) }} road
  under the final assignment; {{ N(LIT("home_poss")) }} and {{ N(LIT("road_poss")) }} under the literal one), but the
  literal one credits them with {{ N(LIT("home_pts") + LIT("road_pts")) }} points against {{ N(FIN("home_pts") + FIN("road_pts")) }}:
  it counts points scored on possessions that are not in the cell.
- On the {{ H2R$n }} valid round-2 hand-check stretches, the reader's points equal the final assignment in
  {{ P2R_EQ }} and the literal assignment in {{ P2L_EQ }} (same code, `round2_stretches` in the sensitivity file).

What the study concludes, under the final assignment: in the older seasons no extra close-and-late
home advantage is shown, {{ CI("older13", "CL_minus_REST|drop::per100") }}, {{ V("older13", "CL_minus_REST|drop::per100") }},
detectable size about {{ VM("older13", "CL_minus_REST|drop::per100") }}. In the holdout the same row is
{{ CI("holdout", "CL_minus_REST|drop::per100") }}, {{ V("holdout", "CL_minus_REST|drop::per100") }}: a close-and-late extra is
shown there. Holdout minus older on that row is {{ CMPV("holdout minus older13", "CL_minus_REST|drop::per100") }}
(without 2020-21: {{ CV("holdout minus older12_no_2020_21", "CL_minus_REST|drop::per100") }}). The holdout was seen four
times and the assignment was chosen after looking, so the holdout extra is not a confirmed result.

Holdout seasons (seen four times): close and late minus rest {{ CI("holdout", "CL_minus_REST|drop::per100") }}
on {{ POSS("holdout", "CL|drop::per100") }} possessions; holdout minus older on that difference,
{{ CMPV("holdout minus older13", "CL_minus_REST|drop::per100") }}, and without 2020-21 in the older group
{{ CMPV("holdout minus older12_no_2020_21", "CL_minus_REST|drop::per100") }}. The figure moved with the fixes; under the
literal assignment it is {{ SENSCMP("holdout minus older13", "CL_minus_REST|drop::per100") }}. 2026-27 ({{ G_IN("s2026_27_in_progress", "CL|drop::per100") }} games with a
close-and-late possession): close and late {{ CI("s2026_27_in_progress", "CL|drop::per100") }}, too small to read.

Free throws and fouls, close and late, home minus road per 100 possessions: free-throw attempts
{{ SCIV("older13", "CL|drop::fta_per100") }} (rest of game {{ SCIV("older13", "REST|drop::fta_per100") }}); fouls by the
rules' count {{ SCIV("older13", "CL|drop::pf_per100") }}; by `pf2` (added after the first look)
{{ SCIV("older13", "CL|drop::pf2_per100") }}. These also depend on the play assignment: under the literal one,
free throws {{ SENSCIV("older13", "CL|drop::fta_per100") }}, fouls (rules) {{ SENSCIV("older13", "CL|drop::pf_per100") }},
`pf2` {{ SENSCIV("older13", "CL|drop::pf2_per100") }}. Free throws close and
late go mostly to the side that is ahead; with the who-led rows balanced, the home figure is about
{{ BAL("fta_per100") }} attempts per 100.

**Per team: do not rank** (split-half r {{ f(J("results", "reliability", "close_late", "r"), 2) }},
{{ f(J("results", "reliability", "close_late", "lo"), 2) }} to {{ f(J("results", "reliability", "close_late", "hi"), 2) }}); left unranked.

## Question
Where in a game does home advantage show up: by quarter, by score margin at the start of a quarter,
and late in close games? Unit: the game (every figure is a sum over games), reported by league-season
group. Population: NBA regular-season games in the 13 older (#556 "fit") seasons 2006-07 to 2011-12,
2013-14, 2017-18, 2018-19, 2020-21 to 2023-24; the holdout seasons 2024-25 and 2025-26; 2026-27 to
date ({{ N(J("results", "home_wins", "s2026_27_in_progress", "games")) }} games). Postseason apart. A figure counts as
an answer when its 95% interval is given with its possession count; "too small" is a valid answer
(fewer than 300 games in a cell).

## Data
- Play-by-play from the #556 download (`.nba-worktrees/fourth-quarter-556/cache/q4/pbp_<season>.rds`,
  read with `readRDS` only) for 2006-07 to 2024-25, and the project cache (read only) for 2025-26 and
  2026-27. Nothing was downloaded. Each fit-season file's md5 equals the as-checked md5 #556 recorded
  in `fourth_quarter_rules.json` (the script stops otherwise). Deviation from the rules note: the rules
  said "manifest"; the manifest holds the download-time md5, which differs since #556's loader
  re-saved each file in play order. 2024-25 has no recorded as-checked md5; its md5 is listed.
- Same game checks as #556 (rules note). Games kept, regular season: {{ KEPT_REG(OLDER) }} (older seasons
  in order), {{ KEPT_REG(HOLDOUT) }} (holdout), {{ KEPT_REG(CURRENT) }} (2026-27). Postseason games kept:
  {{ SUM_AUD(OLDER, "games_kept_post") }} older, {{ SUM_AUD(HOLDOUT, "games_kept_post") }} holdout.
- Comparability, per regular-season game (JSON `audit.checks.<season>.per_game`): personal fouls
  {{ PG_RANGE("personal_fouls") }}, free throws {{ PG_RANGE("free_throws") }}, technical plays
  {{ PG_RANGE("technical_plays", 1) }}; fouls without a team at most {{ PG_MAX("fouls_without_side", 2) }} a game,
  free throws without a team at most {{ PG_MAX("free_throws_without_side", 3) }}. Foul types are listed per season.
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
- Intervals: 95% percentile, block bootstrap, {{ N(J("settings", "n_boot")) }} resamples, seed 564. Three block
  choices: the game, the date (all games that day) and, added after the third look, the home
  team-season (all of one team's home games in a season). Blocks in the older group (games / dates /
  team-seasons): {{ BLK("older13") }}; holdout {{ BLK("holdout") }}; 2026-27 {{ BLK("s2026_27_in_progress") }}.
  Tables show the game interval (the rules' choice); all three are in `home_by_state_cells.csv`
  with block counts, and cells with fewer than 30 blocks are flagged (`few_blocks`). Per-season rows use
  game blocks only. On the headline cells game and date intervals differ by at most
  {{ DATE_GAP("older13", c("Q1|drop::per100", "Q2|drop::per100", "Q3|drop::per100", "Q4|drop::per100", "GAME|drop::per100", "CL|drop::per100", "REST|drop::per100", "CL_minus_REST|drop::per100"), 2) }} per 100.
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
  printout for 2021-22: close and late {{ SMK("cl_drop_per100") }} per 100, rest {{ SMK("rest_drop_per100") }},
  difference {{ SMK("cl_minus_rest_drop", 3) }}. No holdout season was in it.
- **13:58, run 1** (first-pass code; kept as `home_by_state_first_pass_*`): older close and late
  {{ FP("older13", "CL|drop::per100") }}, minus rest {{ FP("older13", "CL_minus_REST|drop::per100") }}; holdout close and
  late {{ FP("holdout", "CL|drop::per100") }}, minus rest {{ FP("holdout", "CL_minus_REST|drop::per100") }}; 2026-27
  close and late {{ FP("s2026_27_in_progress", "CL|drop::per100") }}. The who-led split (14:05) and `pf2` (14:06)
  were added after these tables. The round-1 hand-check then showed the margin was read before
  the hand-over play: **margin fix, 14:12** (amendment 1).
- **14:41, run 2** (margin fix; its files were overwritten, figures from the session printout,
  `home_by_state_printed_before_final.json`): older close and late {{ PB("older13", "CL|drop::per100") }}, garbage
  kept {{ PB("older13", "CL|keep::per100") }}; close and late minus rest {{ PB("older13", "CL_minus_REST|drop::per100") }};
  holdout close and late {{ PB("holdout", "CL|drop::per100") }}, minus rest {{ PB("holdout", "CL_minus_REST|drop::per100") }}.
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
  literal play assignment with the margin fix only. Older close and late {{ SENS("older13", "CL|drop::per100") }}, rest
  {{ SENS("older13", "REST|drop::per100") }}, difference {{ SENS("older13", "CL_minus_REST|drop::per100") }}; garbage kept
  {{ SENS("older13", "CL_minus_REST|keep::per100") }}. Holdout (seen four times) difference {{ SENS("holdout", "CL_minus_REST|drop::per100") }};
  holdout (seen four times) minus older on it {{ SENSCMP("holdout minus older13", "CL_minus_REST|drop::per100") }}.
- **Second derivation** (`tools/home_by_state_rederive.R`): a per-play loop with `possession_states()`,
  its own clock, margin, garbage-time and possession-start code, over the same
  {{ N(RJ("games")) }} older-season games. Close and late, garbage kept: {{ f(RJ("keep", "cl_per100"), 4) }} per 100
  against the study's {{ f(C("older13", "CL|keep::per100"), 4) }}; dropped {{ f(RJ("drop", "cl_per100"), 4) }} against
  {{ f(C("older13", "CL|drop::per100"), 4) }}; rest of game {{ f(RJ("keep", "rest_per100"), 4) }} (kept) and
  {{ f(RJ("drop", "rest_per100"), 4) }} (dropped) against {{ f(C("older13", "REST|keep::per100"), 4) }} and
  {{ f(C("older13", "REST|drop::per100"), 4) }}; the difference {{ f(RJ("drop", "cl_minus_rest"), 4) }} against
  {{ f(C("older13", "CL_minus_REST|drop::per100"), 4) }}; possessions {{ N(RJ("keep", "cl_home_poss")) }} /
  {{ N(RJ("keep", "cl_road_poss")) }} against {{ POSS("older13", "CL|keep::per100") }}. Whole-game points
  {{ N(RJ("study", "game_home_pts")) }} / {{ N(RJ("study", "game_road_pts")) }} equal the study's sums of final scores.
  Limits of this check: it uses the study's loader and game list, and both fixes were applied to it
  in step with the study. It checks the code against the written decisions, not the decisions.
- **Hand-checks:** read play by play against the text by separate AI agents (Claude subagents), not
  by a person, without looking at the automated flags first. For points, both rounds' readers were
  told to count "points home and road during" the close-and-late possessions; that wording matches
  the final assignment, so argument (c) above shows the code matches the readers' brief, not what the
  rules meant.
- **Hand-check, round 1 (as found, first-pass code):** {{ H1$n }} stretches seeded 564
  (`home_by_state_round1_handcheck_*.csv`). Exact on both sides' possessions: **{{ H1$exact }} of
  {{ H1$n }}**; same total but split differs {{ H1$split }}; total off by 1 in {{ H1$off1 }}, by 2 in {{ H1$off2 }}, by 3
  or more in {{ H1$off3 }}; points differ in {{ H1$pts_diff }}; hand {{ H1$hand }} possessions against {{ H1$event }};
  {{ H1$unclear }} stretches unclear (a "defensive rebound" credited to the shooting team with no row for the
  change of ball). The main cause was systematic: the first pass judged a possession's margin before
  the play that handed over the ball (for example game 401071214 at 1:36: Ibaka's tip-in leaves
  85-79, but the next Chicago possession was marked close). Redrawing with seed 564 under the final
  code gives {{ RC1_SAME }} (`handcheck_round1_sample_same`); the eligible games changed with the
  margin fix; the frozen round-1 sample stands as drawn.
- **Hand-check, round 2 (seed 5642, round-1 games excluded):** drawn by run 2, whose close-and-late flag
  was wrong, so {{ H2_ZERO }} of its {{ H2$n }} stretches hold no close-and-late possession by hand or by the final
  code (0 and 0). On the {{ H2R$n }} that do: possessions exact on both sides in **{{ H2R$exact }} of {{ H2R$n }}**;
  off by 1 in {{ H2R$off1 }}, by 2 in {{ H2R$off2 }}, by 3 or more in {{ H2R$off3 }}; hand {{ H2R$hand }} possessions against
  {{ H2R$event }} (the event count is {{ H2R_HIGH() }} high); {{ H2R$unclear }} unclear. Points against the final code
  (`home_by_state_round2_handcheck_stretches_final.csv`): equal in {{ P2R_EQ }} of {{ H2R$n }} ({{ P2_BAD_TXT }}).
  Causes of the {{ H2_OFF }} possession gaps (`home_by_state_round2_causes.csv`, classified from the reader's
  notes): an empty possession when a rebound, buzzer shot or turnover is the last play of the period
  ({{ CAUSE("empty end-of-period possession") }}; whether to count it is a definition choice); an and-one with a
  missed free throw split into extra possessions ({{ CAUSE("and-one with a missed free throw") }}); a jump ball
  tagged to the wrong team ({{ CAUSE("jump ball tagged to the wrong side") }}); a team rebound labelled "defensive"
  for the shooting team ({{ CAUSE("rebound labelled defensive for the shooting side") }}). The round-2 points
  comparison in `home_by_state_round2_handcheck_stretches.csv` was made against the run-2 code and is
  superseded. The sample is fresh relative to the margin fix, but the play-row fix was found from
  results, not from these samples.
- Tests: `Rscript tests/test_home_by_state.R` (helpers and the look-ahead test) and
  `tests/test_home_by_state_render.R` (this file equals its render), both passing.
- Context check: home-win shares from these games equal the owner's figures
  ({{ N(J("results", "home_wins", "older13", "home_wins")) }} of {{ N(J("results", "home_wins", "older13", "games")) }},
  {{ pct(J("results", "home_wins", "older13", "share")) }}; holdout (seen four times) {{ N(J("results", "home_wins", "holdout", "home_wins")) }} of
  {{ N(J("results", "home_wins", "holdout", "games")) }}, {{ pct(J("results", "home_wins", "holdout", "share")) }};
  {{ N(J("results", "home_wins", "s2026_27_in_progress", "home_wins")) }} of
  {{ N(J("results", "home_wins", "s2026_27_in_progress", "games")) }}, {{ pct(J("results", "home_wins", "s2026_27_in_progress", "share")) }}).

## Data quality
- Games dropped by the checks, regular season (older seasons in order): {{ DROP_REG(OLDER) }}; holdout
  {{ DROP_REG(HOLDOUT) }}; 2026-27 {{ DROP_REG(CURRENT) }}. Reasons, all regular seasons (a game can have
  several): running score falls in play order {{ DROP_WHY("score_decrease") }}; final does not match summed
  scoring plays {{ DROP_WHY("finals") }}; too few plays with a team {{ DROP_WHY("team_ids") }}; a quarter missing
  {{ DROP_WHY("short") }}; non-league team (All-Star and Rising Stars) {{ DROP_WHY("non_league") }}. Listed by id
  in the JSON (`audit.checks.<season>.dropped_regular_games_listed`).
- No exact duplicate rows; no duplicate `(game_id, game_play_number)` keys after play order.
- Clock text parsed on every fourth-quarter and overtime play.
- Foul and free-throw team tags: at most {{ PG_MAX("fouls_without_side", 3) }} fouls a game without a team.
- Mistyped rows seen in the hand-check: team rebounds labelled "defensive" for the shooting side,
  a jump ball tagged to the losing side, missing rebound rows after blocks.

## Findings
Home minus road, points per 100 possessions (95% game-bootstrap interval), garbage time dropped.
Possessions are home / road. Date and team-season intervals and the "kept" version:
`home_by_state_cells.csv`.

| Cut | Older 13 seasons | Holdout 2024-25 + 2025-26 (seen four times) | 2026-27 ({{ N(J("results", "home_wins", "s2026_27_in_progress", "games")) }} games) |
|---|---|---|---|
| Quarter 1 | {{ CI("older13", "Q1|drop::per100") }}; {{ POSS("older13", "Q1|drop::per100") }} | {{ CI("holdout", "Q1|drop::per100") }}; {{ POSS("holdout", "Q1|drop::per100") }} | {{ CI("s2026_27_in_progress", "Q1|drop::per100") }} |
| Quarter 2 | {{ CI("older13", "Q2|drop::per100") }}; {{ POSS("older13", "Q2|drop::per100") }} | {{ CI("holdout", "Q2|drop::per100") }}; {{ POSS("holdout", "Q2|drop::per100") }} | {{ CI("s2026_27_in_progress", "Q2|drop::per100") }} |
| Quarter 3 | {{ CI("older13", "Q3|drop::per100") }}; {{ POSS("older13", "Q3|drop::per100") }} | {{ CI("holdout", "Q3|drop::per100") }}; {{ POSS("holdout", "Q3|drop::per100") }} | {{ CI("s2026_27_in_progress", "Q3|drop::per100") }} |
| Quarter 4 | {{ CI("older13", "Q4|drop::per100") }}; {{ POSS("older13", "Q4|drop::per100") }} | {{ CI("holdout", "Q4|drop::per100") }}; {{ POSS("holdout", "Q4|drop::per100") }} | {{ CI("s2026_27_in_progress", "Q4|drop::per100") }} |
| Quarter 4, garbage kept | {{ CI("older13", "Q4|keep::per100") }} | {{ CI("holdout", "Q4|keep::per100") }} | {{ CI("s2026_27_in_progress", "Q4|keep::per100") }} |
| Overtime ({{ G_IN("older13", "OT|drop::per100") }} / {{ G_IN("holdout", "OT|drop::per100") }} / {{ G_IN("s2026_27_in_progress", "OT|drop::per100") }} games) | {{ CI("older13", "OT|drop::per100") }}; {{ POSS("older13", "OT|drop::per100") }} | {{ CI("holdout", "OT|drop::per100") }}, too small | too small |
| Whole game | {{ CI("older13", "GAME|drop::per100") }} | {{ CI("holdout", "GAME|drop::per100") }} | {{ CI("s2026_27_in_progress", "GAME|drop::per100") }} |
| Close and late | {{ CI("older13", "CL|drop::per100") }}; {{ POSS("older13", "CL|drop::per100") }} | {{ CI("holdout", "CL|drop::per100") }}; {{ POSS("holdout", "CL|drop::per100") }} | {{ CI("s2026_27_in_progress", "CL|drop::per100") }}; {{ G_IN("s2026_27_in_progress", "CL|drop::per100") }} games, too small |
| Rest of game | {{ CI("older13", "REST|drop::per100") }} | {{ CI("holdout", "REST|drop::per100") }} | {{ CI("s2026_27_in_progress", "REST|drop::per100") }} |
| **Close and late minus rest** (sign depends on the play assignment; literal: {{ SENS("older13", "CL_minus_REST|drop::per100") }}) | **{{ CI("older13", "CL_minus_REST|drop::per100") }}** | {{ CI("holdout", "CL_minus_REST|drop::per100") }} | {{ CI("s2026_27_in_progress", "CL_minus_REST|drop::per100") }} |
| same, garbage kept | {{ CI("older13", "CL_minus_REST|keep::per100") }} | {{ CI("holdout", "CL_minus_REST|keep::per100") }} | {{ CI("s2026_27_in_progress", "CL_minus_REST|keep::per100") }} |

Main test on the other block choices (older): date {{ DATECI("older13", "CL_minus_REST|drop::per100") }}, home
team-season {{ TEAMCI("older13", "CL_minus_REST|drop::per100") }}.

Quarters against each other (paired, same resampled games; added after the third look):
- Older: 1 minus 2 {{ WCMP("older13", "Q1", "Q2") }}; 1 minus 3 {{ WCMP("older13", "Q1", "Q3") }};
  1 minus 4 {{ WCMP("older13", "Q1", "Q4") }}; 2 minus 3 {{ WCMP("older13", "Q2", "Q3") }}; 2 minus 4
  {{ WCMP("older13", "Q2", "Q4") }}; 3 minus 4 {{ WCMP("older13", "Q3", "Q4") }}.
- Holdout (seen four times): 1 minus 4 {{ WCMP("holdout", "Q1", "Q4") }}; 2 minus 4 {{ WCMP("holdout", "Q2", "Q4") }}.

Points per game in the cell (older seasons): {{ f(C("older13", "Q1|drop::per_game"), 2) }},
{{ f(C("older13", "Q2|drop::per_game"), 2) }}, {{ f(C("older13", "Q3|drop::per_game"), 2) }} and
{{ f(C("older13", "Q4|drop::per_game"), 2) }} by quarter (fourth, garbage dropped),
{{ f(C("older13", "GAME|drop::per_game"), 2) }} a game ({{ f(C("older13", "GAME|keep::per_game"), 2) }} on final scores);
close and late {{ f(C("older13", "CL|drop::per_game"), 2) }} per game that had one
({{ f(C("older13", "CL|drop::per_all_games"), 2) }} per game played). Holdout (seen four times): {{ f(C("holdout", "GAME|drop::per_game"), 2) }}
a game ({{ f(C("holdout", "GAME|keep::per_game"), 2) }} on final scores); 2026-27:
{{ f(C("s2026_27_in_progress", "GAME|drop::per_game"), 2) }} ({{ f(C("s2026_27_in_progress", "GAME|keep::per_game"), 2) }}).

Free throws and fouls, home minus road (older seasons; per 100 possessions). "Fouls, rules" is the
foul count fixed in the rules; `pf2` was added after the first look:

| Cut | Free-throw attempts | Fouls, rules | Fouls, `pf2` |
|---|---|---|---|
| Quarter 1 | {{ SCI("older13", "Q1|drop::fta_per100") }} | {{ SCI("older13", "Q1|drop::pf_per100") }} | {{ SCI("older13", "Q1|drop::pf2_per100") }} |
| Quarter 2 | {{ SCI("older13", "Q2|drop::fta_per100") }} | {{ SCI("older13", "Q2|drop::pf_per100") }} | {{ SCI("older13", "Q2|drop::pf2_per100") }} |
| Quarter 3 | {{ SCI("older13", "Q3|drop::fta_per100") }} | {{ SCI("older13", "Q3|drop::pf_per100") }} | {{ SCI("older13", "Q3|drop::pf2_per100") }} |
| Quarter 4 (dropped) | {{ SCI("older13", "Q4|drop::fta_per100") }} | {{ SCI("older13", "Q4|drop::pf_per100") }} | {{ SCI("older13", "Q4|drop::pf2_per100") }} |
| Close and late | {{ SCI("older13", "CL|drop::fta_per100") }} | {{ SCI("older13", "CL|drop::pf_per100") }} | {{ SCI("older13", "CL|drop::pf2_per100") }} |
| Rest of game | {{ SCI("older13", "REST|drop::fta_per100") }} | {{ SCI("older13", "REST|drop::pf_per100") }} | {{ SCI("older13", "REST|drop::pf2_per100") }} |
| Close and late minus rest | {{ SCI("older13", "CL_minus_REST|drop::fta_per100") }} | {{ SCI("older13", "CL_minus_REST|drop::pf_per100") }} | {{ SCI("older13", "CL_minus_REST|drop::pf2_per100") }} |

By who led at the possession's start (added after the rules; older seasons, per 100):

| Close and late, possession starts with | Games | Possessions | Points | Free throws | Fouls (`pf2`) |
|---|---|---|---|---|---|
| home ahead | {{ G_IN("older13", "CLL home_ahead|drop::per100") }} | {{ POSS("older13", "CLL home_ahead|drop::per100") }} | {{ SCI("older13", "CLL home_ahead|drop::per100") }} | {{ sg(C("older13", "CLL home_ahead|drop::fta_per100")) }} | {{ sg(C("older13", "CLL home_ahead|drop::pf2_per100")) }} |
| road ahead | {{ G_IN("older13", "CLL road_ahead|drop::per100") }} | {{ POSS("older13", "CLL road_ahead|drop::per100") }} | {{ SCI("older13", "CLL road_ahead|drop::per100") }} | {{ sg(C("older13", "CLL road_ahead|drop::fta_per100")) }} | {{ sg(C("older13", "CLL road_ahead|drop::pf2_per100")) }} |
| tied | {{ G_IN("older13", "CLL tied|drop::per100") }} | {{ POSS("older13", "CLL tied|drop::per100") }} | {{ SCI("older13", "CLL tied|drop::per100") }} | {{ sg(C("older13", "CLL tied|drop::fta_per100")) }} | {{ sg(C("older13", "CLL tied|drop::pf2_per100")) }} |

Reading: the leading side gets most late free throws. The mean of the "home ahead" and "road ahead"
rows (a rough balance of who leads, no interval computed) gives a home figure of about
{{ BAL("per100") }} points, {{ BAL("fta_per100") }} free throws and {{ BAL("pf2_per100") }} fouls per 100, near the raw figures.

Margin at the start of quarters 2-4 (`B` cells, older seasons): the home figure is positive in every
absolute-margin bucket, {{ RANGE("older13", BKEYS()) }} per 100; within a bucket it is larger when the road side
leads (for example start of quarter 3, 6-10 points: road ahead {{ E("older13", "BQ3 6-10 road_ahead|drop::per100") }},
home ahead {{ E("older13", "BQ3 6-10 home_ahead|drop::per100") }}). Shown, not interpreted.

Seasons (`home_by_state_per_season.csv`; differences in `home_by_state_comparisons.csv`). There are
{{ N_CMP }} season-comparison rows, {{ N_CMP_EX }} of them with a game interval that excludes zero; of the
{{ N_QCMP }} holdout-minus-older quarter and overtime rows, {{ N_QCMP_EX }} does. Read single rows with that in mind.
- Holdout (seen four times) minus older: quarter 1 {{ CMPV("holdout minus older13", "Q1|drop::per100") }}, quarter 2
  **{{ CMPV("holdout minus older13", "Q2|drop::per100") }}**, quarter 3 {{ CMPV("holdout minus older13", "Q3|drop::per100") }},
  quarter 4 {{ CMPV("holdout minus older13", "Q4|drop::per100") }}, overtime {{ CMPV("holdout minus older13", "OT|drop::per100") }},
  whole game {{ CMPV("holdout minus older13", "GAME|drop::per100") }}, close and late
  {{ CMPV("holdout minus older13", "CL|drop::per100") }}. Without 2020-21 in the older group: whole game
  {{ CMPV("holdout minus older12_no_2020_21", "GAME|drop::per100") }}, quarter 2
  {{ CMPV("holdout minus older12_no_2020_21", "Q2|drop::per100") }}.
- Free throws and fouls, holdout (seen four times) minus older, home minus road: free throws per game played
  {{ CMPV("holdout minus older13", "GAME|drop::fta_per_game", 2) }}; per close-and-late game
  {{ CMPV("holdout minus older13", "CL|drop::fta_per_game", 2) }}. Fouls (`pf2`) per game played
  {{ CMPV("holdout minus older13", "GAME|drop::pf2_per_game", 2) }}; per close-and-late game
  {{ CMPV("holdout minus older13", "CL|drop::pf2_per_game", 2) }}. The two rows have different denominators.
- 2020-21 against the other 12 older seasons: whole game {{ CMPV("s2020_21 minus older12_no_2020_21", "GAME|drop::per100") }},
  quarter 1 {{ CMPV("s2020_21 minus older12_no_2020_21", "Q1|drop::per100") }}, quarter 4
  {{ CMPV("s2020_21 minus older12_no_2020_21", "Q4|drop::per100") }}; close and late
  {{ CMPV("s2020_21 minus older12_no_2020_21", "CL|drop::per100") }}.
- 2026-27 against older: quarter 2 {{ CMPV("s2026_27_in_progress minus older13", "Q2|drop::per100") }}; whole game
  {{ CMPV("s2026_27_in_progress minus older13", "GAME|drop::per100") }}. With
  {{ N(J("results", "home_wins", "s2026_27_in_progress", "games")) }} games, and
  {{ G_IN("s2026_27_in_progress", "CL|drop::per100") }} with a close-and-late possession, these are too small to read a
  pattern from (the close-and-late interval is {{ f(C("s2026_27_in_progress", "CL|drop::per100", "hi_game") - C("s2026_27_in_progress", "CL|drop::per100", "lo_game"), 0) }} points per 100 wide).
- Per season (older), close and late ranges from {{ PS_RANGE("CL|drop::per100") }} per 100, with intervals
  {{ PS_WIDTH("CL|drop::per100") }} points wide on average.

Per team: close-and-late home-minus-road net per 100, odd vs even games,
{{ N(J("results", "reliability", "close_late", "units")) }} team-seasons, median
{{ N(J("results", "reliability", "close_late", "median_possessions_per_half")) }} possessions per half:
r = {{ f(J("results", "reliability", "close_late", "r"), 2) }} ({{ f(J("results", "reliability", "close_late", "lo"), 2) }} to
{{ f(J("results", "reliability", "close_late", "hi"), 2) }}), Spearman-Brown
{{ f(J("results", "reliability", "close_late", "spearman_brown_full_season"), 2) }} (labelled: a full-season figure), share of
variance between team-seasons {{ pct(J("results", "reliability", "close_late", "share_of_variance_between_units"), 0) }}.
Whole-game version for comparison: r = {{ f(J("results", "reliability", "whole_game", "r"), 2) }}
({{ f(J("results", "reliability", "whole_game", "lo"), 2) }} to {{ f(J("results", "reliability", "whole_game", "hi"), 2) }}),
also below the bar. **Verdict: do not rank** (left unranked, per the owner). More data per team cannot
help much: {{ pct(1 - J("results", "reliability", "close_late", "share_of_variance_between_units"), 0) }} of the variation
in a half-season figure is chance.

Postseason (apart): older seasons, {{ N(J("results", "home_wins", "post_older13", "games")) }} games, whole game
{{ CI("post_older13", "GAME|drop::per100") }}, close and late {{ CI("post_older13", "CL|drop::per100") }}; holdout (seen four times)
{{ N(J("results", "home_wins", "post_holdout", "games")) }} games, too few to judge.

## Recommendations for the owner

1. Do not rank teams by late-game home advantage: split-half r =
   {{ f(J("results", "reliability", "close_late", "r"), 2) }} (whole game {{ f(J("results", "reliability", "whole_game", "r"), 2) }}),
   far below the 0.5 bar.
2. Live win-probability model (`R/live_wp.R`, home court applied evenly over the time left through
   m times f): do not add a late-game home term on this study. The main test shows no extra
   close-and-late home advantage under the final assignment ({{ CI("older13", "CL_minus_REST|drop::per100") }}, could
   detect about {{ VM("older13", "CL_minus_REST|drop::per100") }}), but its verdict moved with code fixes made after
   looking and turns negative under the rules' literal play assignment
   ({{ SENS("older13", "CL_minus_REST|drop::per100") }}), so it is no basis for a change in either direction. The data do not support "even through the game" either: quarter 4 is lower than quarter 1
   ({{ WCMP("older13", "Q1", "Q4") }}). Whether the model should taper home court late is not answered here.
3. `HCA_POINTS` ({{ f(HCA, 2) }} in `config.R`; copies in `build_game_details.R` and `build_momentum_dataset.R`)
   against the final-score home margin per game: older {{ FINAL_CI("older13") }}, holdout (seen four times) {{ FINAL_CI("holdout") }},
   2026-27 {{ FINAL_CI("s2026_27_in_progress") }}. Against the constant, the holdout interval
   (seen four times) is {{ HCAV("holdout") }} (team-season block {{ HCA_TEAM("holdout") }}); older, {{ HCAV("older13") }}. Two cautions: the
   constant was set with these seasons already known, and it is a home term inside a rating model,
   while these are raw home margins (no adjustment for who played whom). The size question belongs to
   the sibling study NBA_analytics#561.
4. A lead, from {{ H2R$n }} stretches read by AI agents, not a measured error rate: the event possession count runs about {{ H2R_HIGH() }} high in close-and-late play on the {{ H2R$n }} valid round-2
   stretches (exact in {{ H2R$exact }} of {{ H2R$n }}). Two causes are definitional and fixable in `fq_possessions`:
   empty end-of-period possessions and an and-one with a missed free throw. Home-minus-road per 100 is
   less affected than either side's rate.
5. Future foul counts: consider `pf2` (no offensive-foul turnovers or "No Foul" rows), fixed in a rules
   note before use, since here it was added after the first look.

## What could be shown
Nothing per team. If anything, a league note in context: "home teams score about
{{ f(C("older13", "GAME|drop::per100"), 0) }} more points per 100 possessions than visitors over a game". Older
seasons {{ CI("older13", "GAME|drop::per100") }}, holdout (seen four times) {{ CI("holdout", "GAME|drop::per100") }}. It is not
current-season data, so it would be labelled context. Recommendation only.

## Limits
- Event-counted possessions: off by 1 or 2 in {{ H2_OFF }} of the {{ H2R$n }} valid round-2 stretches; the event count
  runs about {{ H2R_HIGH() }} high in close-and-late play. Both sides are affected alike, so home-minus-road per
  100 is less affected than either rate.
- The close-and-late state depends on the margin, and the margin depends on who just scored: a home
  basket can push the next road possession out of the state. This is in the rule itself. Per-100
  figures compare each side's own possessions, which is why they are the headline.
- Free throws and fouls are counts of who shot and who was charged. They say nothing about why.
- The main test's verdict changed across code versions; two fixes were made after looking; its sign
  depends on the play assignment (sensitivity run: {{ SENS("older13", "CL_minus_REST|drop::per100") }}); the
  holdout was seen four times. See "What was seen before the final run".
- The "who led" balance has no interval and was added after the rules.
- 2026-27 is {{ N(J("results", "home_wins", "s2026_27_in_progress", "games")) }} games.

## Not checked
- No 2026-27 or postseason close-and-late stretch was hand-checked (the pool leaves out 2026-27;
  postseason games were not in it).
- Margin-bucket and quarter possession counts were not hand-checked here (they rest on #556's
  fourth-quarter hand-checks and this study's close-and-late ones).
- {{ H2_ZERO }} of the {{ H2$n }} round-2 stretches hold no close-and-late possession; for them the reader checked the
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
