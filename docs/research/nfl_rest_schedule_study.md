# Does a rest, schedule and travel term improve the NFL forecast? (NFL_analytics#484)

Skill: stat-study v1.3. Rules commit: `d9420b50`. Walk-forward scores: `bb0b10be`. Holdout: `2c23d744`. These commits live on the branch `research/484-rest-schedule-study`, which must be kept after the squash merge.
Script: `tools/nfl_rest_schedule_study.R`. Base: `main`. Run date: 2026-12-25, R 4.5.2.
Rules: `nfl_rest_schedule_rules.md` / `.json`. The first two amendments came before any rest or travel term was fitted or scored; the third, made after the results, only records the rules commit.
Research only: nothing here changes the forecast, the pipeline or the site. This file is rendered; edit the `.tmpl`.

## Answer
**Verdict under the rules: do not adopt.** Adding fitted rest, schedule and travel weights to today's forecast changed its
Brier score by +0.00029 per game over 4,023 regular-season games of 2009 to 2025 (above zero means the
forecast got worse; today's score is 0.22041). The 95% interval is -0.00024 to +0.00084; 294 blocks of season-weeks. In the
skill's words the two forecasts **cannot be told apart (checks disagree)**. The smallest difference this test could detect is about 0.00061,
3.1 times the 0.0002 set in advance as the smallest that matters.

So this is a "could not tell" for a gain of 0.0002 or so, and not proof that rest and travel play no part. It does speak against a gain
big enough for the rule to adopt: that would need about 0.0008, and the most favourable end of any of the three all-seasons intervals is -0.00027.
Most of the width comes from the seasons 2009 to 2013, when the fit had little to learn from and moved forecasts most; since 2014 it has moved them by 0.07 points on average.

The old hand-set term is **worse** at full strength (+0.00059 to +0.00183; 294 blocks), and
**worse, by less than the difference that matters** at half strength. Taking it out in November stands.

2026 to date, scored once (224 games), does not change the verdict: -0.00063,
interval -0.00166 to +0.00027; 16 blocks, optimistic.

## Question
If the forecast knew how much rest each team had, when the game is played and how far each team travelled, would its win
probabilities have been closer to what happened, in seasons it had not seen?

- **Unit:** one completed game; ties left out of scores (12 in the main population). **Population:** the regular-season games of 2009 to 2025 that production's harness scores.
- **Primary comparison:** `rest_schedule_travel` against production, mean paired difference in Brier.
- **Secondary:** the ten other candidates below. Anything else is exploratory and labelled so.
- **Smallest difference that matters:** 0.0002 Brier, about the effect of a typical move of 1.4 percentage points per game.
- **Blocks:** season-week, home-club-season, season. **Checks:** each season left out in turn (2020 and 2022 named), the moved clubs' games added back, neutral sites left out.
- **Rehearsal:** synthetic games only.

## Data
- The local schedule file (nflverse, read from the pipeline's cache) and the harness's per-game file. Sizes and md5 sums are in the rules JSON, and the script stops
  if one differs. Nothing was downloaded.
- 2004 on trains the weights; 2003 is left out as its ridge half is a fallback. 2026 was held out.
  The rules give 2026-12-24 as the last date of its completed games; the file listed there runs to 2026-12-25, with the same number of games.
- **Games production's harness drops.** Of 6,232 completed games of 2003 to 2025, it scores 5,548. The missing 684 all involve Oakland, San Diego or
  St. Louis before their moves: the schedule has the old codes, the ratings only the new ones. The main result keeps production's population, and a check adds the games
  back. The rules commit gave a wrong count; the second amendment corrects it. By season: `nfl_rest_schedule_dropped_games.csv`.

## Method
- **Production's score was reproduced first**, on all 5,548 games: Brier 0.222289 against the harness's 0.222289, log loss 0.635279 against 0.635279.
- **Candidate** = production margin + adjustment, then the same normal curve (sigma 12.60). For each test season the weights are fitted to production's leftover margin in
  earlier seasons only. The fitted constant is not applied, so no candidate can win by re-setting the home term.
- The primary is fitted by ridge regression, which shrinks weights toward zero; the penalty is picked inside the training seasons, and "no adjustment" is one of the choices.
- **Rest days** are the calendar gap to the club's previous game, capped at 14 days, with no difference for an opener. Short week: 5 days or fewer. Off a bye: 12 or more.
- **Travel** is measured from home base and, separately, from the previous game's site. It is zero at neutral sites.
- **Intervals:** paired block bootstrap, 2,000 resamples, seed 484. Season blocks are few, so labelled optimistic.
- **Candidates tried:** 11, all listed in the rules before any fit. None was added.
- **Production is not blind to these seasons:** its sigma, Elo K and quarterback adjustment were chosen on 2003 to 2025. Both forecasts share them.
- **Holdout stage:** frozen weights and fit results were committed and the tree was clean; receipt lines: 1; the scoring marker was committed before the first score. It ran once.
  Production's own 2026 scores were known beforehand (see the rules).

## Findings

### Primary: rest, schedule and travel together
| | Production | With the term |
|---|---|---|
| Brier | 0.22041 | 0.22070 |
| Log loss | 0.63059 | 0.63118 |
| Winner picked | 2,583 of 4,023 (64.2%) | 2,586 of 4,023 (64.3%) |
| Calibration slope (one is ideal) | 1.085 | 1.070 |

| Difference, by block choice | Brier | Log loss |
|---|---|---|
| season-week | -0.00024 to +0.00084; 294 blocks | -0.00059 to +0.00183; 294 blocks |
| home-club-season | -0.00019 to +0.00075; 518 blocks | -0.00048 to +0.00162; 518 blocks |
| season | -0.00027 to +0.00095; 17 blocks, optimistic | -0.00063 to +0.00206; 17 blocks, optimistic |

Verdict: Brier "cannot be told apart (checks disagree)", detectable size 0.00061; log loss "cannot be told apart", detectable size 0.00134.
At the precision shown, the checks disagree in one place: with 2010 left out and seasons as blocks, the interval is +0.00001 to +0.00109; 16 blocks, optimistic, just on the worse side.
With 2010 left out, home-club-season blocks also start just above zero, by less than the precision shown (+0.0000037).

| Check | Games | Difference | Interval, season-week blocks |
|---|---|---|---|
| Without 2020 | 3,768 | +0.00031 | -0.00027 to +0.00089; 277 blocks |
| Without 2022 | 3,754 | +0.00031 | -0.00025 to +0.00091; 276 blocks |
| Without neutral sites | 3,969 | +0.00029 | -0.00025 to +0.00085; 294 blocks |
| Moved clubs' games added | 4,418 | +0.00018 | -0.00023 to +0.00061; 294 blocks |

### How large a gain this test could find
The rule adopts only when the whole interval is beyond 0.0002 on the better side. With an interval reaching 0.00061 either way:
- a true gain of about **0.0008** Brier would have an even chance of being adopted, and about **0.0011** four chances in five.
  Both are floors, as the rule also asks every check to agree;
- a true gain of up to about 0.0006 would more often than not have been reported as it is here.

**What would settle it.** The width is not shared evenly: about 95.3% of the variation behind the interval (season-week blocks) comes from the seasons 2009 to 2013,
1,051 of the 4,023 games, when few training seasons were available. So the count of further seasons needed cannot be read off this interval. In 2014 to 2025 alone the widest
half-width is 0.00017 (exploratory, see the next section), and there the fitted term barely moves the forecast. The practical question is therefore less "more seasons" than
"a term with more to say". That would be a narrower candidate, or a finer record of trips and rest than the schedule holds, fixed in advance and tested in a new study. A candidate
that moves forecasts less has a tighter interval, but also less room to gain.

### What the fit did, season by season (descriptive)
Difference is candidate minus production. The last column is the ridge penalty chosen from earlier seasons; larger means a smaller adjustment.

| Season | Games | Brier difference | Mean move, points | Largest move, points | Penalty |
|---|---|---|---|---|---|
| 2009 | 210 | -0.00078 | 1.00 | 4.58 | 0.562 |
| 2010 | 212 | -0.00276 | 0.98 | 6.60 | 0.562 |
| 2011 | 210 | +0.00458 | 1.06 | 4.37 | 0.562 |
| 2012 | 210 | +0.00211 | 0.70 | 3.25 | 1 |
| 2013 | 209 | +0.00113 | 0.29 | 1.70 | 3.16 |
| 2014 | 211 | +0.00053 | 0.14 | 0.76 | 5.62 |
| 2015 | 210 | -0.00004 | 0.01 | 0.04 | 100 |
| 2016 | 224 | -0.00032 | 0.15 | 0.85 | 5.62 |
| 2017 | 240 | +0.00007 | 0.12 | 0.79 | 5.62 |
| 2018 | 238 | -0.00018 | 0.11 | 0.62 | 5.62 |
| 2019 | 239 | +0.00100 | 0.18 | 0.99 | 3.16 |
| 2020 | 255 | -0.00004 | 0.04 | 0.23 | 17.8 |
| 2021 | 271 | +0.00000 | 0.00 | 0.00 | no adjustment |
| 2022 | 269 | +0.00000 | 0.00 | 0.00 | no adjustment |
| 2023 | 272 | +0.00000 | 0.00 | 0.00 | no adjustment |
| 2024 | 272 | +0.00005 | 0.05 | 0.31 | 10 |
| 2025 | 271 | +0.00002 | 0.09 | 0.48 | 5.62 |

Most of the movement is in the first years, when few training seasons were available. With more of them the fit settled on small adjustments, and on none in 2021 to 2023.
Split after seeing the results, so **exploratory**: 2009 to 2013, 1,051 games, mean move 0.81 points, difference +0.00085;
2014 to 2025, 2,972 games, mean move 0.07 points, difference +0.00009. Intervals for 2014 to 2025: -0.00007 to +0.00024; 209 blocks (season-weeks);
-0.00005 to +0.00023; 373 blocks (home-club-seasons); -0.00005 to +0.00028; 12 blocks, optimistic (seasons).

### Secondary candidates
11 candidates were tried in all. Under the rules none of these can be adopted from this study.

| Candidate | Difference | season-week | home-club-season | season | Detectable | Verdict | Slope |
|---|---|---|---|---|---|---|---|
| rest days, short week, off a bye (`rest`) | +0.00018 | -0.00058 to +0.00092; 294 blocks | -0.00051 to +0.00085; 518 blocks | -0.00058 to +0.00091; 17 blocks, optimistic | 0.00075 | cannot be told apart | 1.066 |
| Thursday, Monday, both short, opener (`schedule`) | +0.00014 | -0.00019 to +0.00049; 294 blocks | -0.00019 to +0.00047; 518 blocks | -0.00013 to +0.00047; 17 blocks, optimistic | 0.00034 | cannot be told apart | 1.077 |
| travel from home base (`travel_home`) | +0.00072 | +0.00010 to +0.00140; 294 blocks | +0.00015 to +0.00128; 518 blocks | +0.00011 to +0.00149; 17 blocks, optimistic | 0.00069 | cannot be told apart (checks disagree) | 1.056 |
| travel from the previous site (`travel_prev`) | +0.00002 | -0.00035 to +0.00038; 294 blocks | -0.00033 to +0.00039; 518 blocks | -0.00047 to +0.00055; 17 blocks, optimistic | 0.00051 | cannot be told apart | 1.079 |
| neutral site (`neutral`) | +0.00002 | -0.00020 to +0.00023; 294 blocks | -0.00021 to +0.00023; 518 blocks | -0.00012 to +0.00016; 17 blocks, optimistic | 0.00022 | cannot be told apart | 1.082 |
| all three, travel from the previous site (`rest_schedule_travel_prev`) | -0.00002 | -0.00029 to +0.00026; 294 blocks | -0.00025 to +0.00021; 518 blocks | -0.00028 to +0.00026; 17 blocks, optimistic | 0.00028 | cannot be told apart | 1.083 |
| all three, plus neutral site (`rest_schedule_travel_neutral`) | +0.00023 | -0.00027 to +0.00075; 294 blocks | -0.00023 to +0.00069; 518 blocks | -0.00031 to +0.00086; 17 blocks, optimistic | 0.00059 | cannot be told apart | 1.072 |
| old hand-set term, full strength (`old_term_full`) | +0.00121 | +0.00059 to +0.00183; 294 blocks | +0.00063 to +0.00181; 518 blocks | +0.00065 to +0.00177; 17 blocks, optimistic | 0.00062 | worse | 1.050 |
| old hand-set term, half strength (`old_term_half`) | +0.00050 | +0.00019 to +0.00081; 294 blocks | +0.00021 to +0.00080; 518 blocks | +0.00022 to +0.00078; 17 blocks, optimistic | 0.00031 | worse, by less than the difference that matters | 1.072 |
| re-set home constant alone (`constant_only`) | -0.00004 | -0.00016 to +0.00008; 294 blocks | -0.00019 to +0.00009; 518 blocks | -0.00016 to +0.00009; 17 blocks, optimistic | 0.00014 | cannot be told apart | 1.085 |

### Calibration by tenth of forecast (home win)
| Forecast | Games, production | Mean forecast | Home wins | Games, with the term | Mean forecast | Home wins |
|---|---|---|---|---|---|---|
| from 0.1 | 27 | 16.8% | 7 of 27 (25.9%) | 28 | 16.7% | 7 of 28 (25.0%) |
| from 0.2 | 162 | 25.5% | 42 of 162 (25.9%) | 160 | 25.5% | 41 of 160 (25.6%) |
| from 0.3 | 427 | 35.7% | 131 of 427 (30.7%) | 432 | 35.6% | 134 of 432 (31.0%) |
| from 0.4 | 746 | 45.4% | 324 of 746 (43.4%) | 745 | 45.3% | 322 of 745 (43.2%) |
| from 0.5 | 948 | 55.0% | 511 of 948 (53.9%) | 949 | 55.0% | 518 of 949 (54.6%) |
| from 0.6 | 897 | 64.8% | 570 of 897 (63.5%) | 899 | 64.8% | 568 of 899 (63.2%) |
| from 0.7 | 585 | 74.5% | 446 of 585 (76.2%) | 571 | 74.6% | 431 of 571 (75.5%) |
| from 0.8 | 210 | 83.6% | 178 of 210 (84.8%) | 217 | 83.6% | 187 of 217 (86.2%) |
| from 0.9 | 21 | 91.3% | 20 of 21 (95.2%) | 22 | 91.3% | 21 of 22 (95.5%) |

### Elo K
K (28 today) was tuned with the old term present. Refitted without it by the same optimiser, on 6,232 games, it comes to **23.1**; using only seasons before each test
season, 22.4 to 24.8. **The comparison does not depend on it:** with K refitted on all seasons the primary difference is +0.00029 (-0.00024 to +0.00085; 294 blocks),
and with earlier seasons only +0.00029 (-0.00024 to +0.00085; 294 blocks): "cannot be told apart (checks disagree)" and "cannot be told apart (checks disagree)", detectable sizes 0.00064 and 0.00064.
Exploratory: production at the refitted K scored +0.00021 against production at 28 (-0.00003 to +0.00045; 294 blocks). This study gives no reason to change K. Keeping it is the no-change default, not a finding for that figure.

### Postseason (too few to judge)
195 games of 2009 to 2025. Production's Brier is 0.22512; the primary's difference is -0.00130 (-0.00485 to +0.00174; 68 blocks).
The interval contains zero. No other postseason figure is judged; all are in the results JSON.

### 2026 to date (held out, scored once)
224 games from 2026-09-09 to 2026-12-25, 2 ties left out. Production: Brier 0.21705, 140 of 224 winners (62.5%).

| Candidate | Difference | season-week | home-club-season | Detectable | Verdict in the JSON |
|---|---|---|---|---|---|
| `rest_schedule_travel` | -0.00063 | -0.00166 to +0.00027; 16 blocks, optimistic | -0.00174 to +0.00029; 32 blocks | 0.00101 | cannot be told apart (checks disagree) |
| `rest` | -0.00162 | -0.00461 to +0.00130; 16 blocks, optimistic | -0.00433 to +0.00074; 32 blocks | 0.00295 | cannot be told apart (checks disagree) |
| `schedule` | +0.00142 | -0.00020 to +0.00316; 16 blocks, optimistic | -0.00041 to +0.00371; 32 blocks | 0.00206 | cannot be told apart (checks disagree) |
| `travel_home` | -0.00009 | -0.00110 to +0.00099; 16 blocks, optimistic | -0.00096 to +0.00078; 32 blocks | 0.00105 | cannot be told apart (checks disagree) |
| `travel_prev` | -0.00123 | -0.00337 to +0.00107; 16 blocks, optimistic | -0.00313 to +0.00066; 32 blocks | 0.00222 | cannot be told apart (checks disagree) |
| `neutral` | -0.00029 | -0.00064 to +0.00007; 16 blocks, optimistic | -0.00065 to +0.00004; 32 blocks | 0.00035 | cannot be told apart (checks disagree) |
| `rest_schedule_travel_prev` | -0.00152 | -0.00354 to +0.00037; 16 blocks, optimistic | -0.00373 to +0.00042; 32 blocks | 0.00208 | cannot be told apart (checks disagree) |
| `rest_schedule_travel_neutral` | -0.00049 | -0.00118 to +0.00013; 16 blocks, optimistic | -0.00122 to +0.00014; 32 blocks | 0.00068 | cannot be told apart (checks disagree) |
| `old_term_full` | +0.00285 | +0.00072 to +0.00505; 16 blocks, optimistic | +0.00024 to +0.00551; 32 blocks | 0.00263 | worse |
| `old_term_half` | +0.00130 | +0.00024 to +0.00239; 16 blocks, optimistic | +0.00002 to +0.00263; 32 blocks | 0.00131 | worse, by less than the difference that matters |
| `constant_only` | -0.00042 | -0.00097 to +0.00025; 16 blocks, optimistic | -0.00121 to +0.00038; 32 blocks | 0.00080 | cannot be told apart (checks disagree) |

One season is a single season block, so that block choice has no interval; its bare point is what makes the JSON say "checks disagree" here. For the candidates so marked, both
intervals shown contain zero. The primary's point is on the better side in 2026 and on the worse side in 2009 to 2025; neither can be told from zero.

### Related study
`momentum_measures_study.md` tested a bye flag beyond Elo and did not keep it for next-game results. Nothing here conflicts with that.

## Verification
- **Second derivation:** `tools/nfl_rest_schedule_recheck.py` starts from the schedule and shares no function with `R/nfl_rest_schedule.R`: its own rest and travel inputs (another distance formula), Elo, least squares, ridge, scores and bootstrap.
  It agrees for the 2009 to 2025, postseason and 2026 figures. It takes the ridge margin, quarterback adjustment and old term as given, and reads stadium coordinates from the same file. Slopes are allowed a wider gap than means, set after
  one slope missed the first limit by a rounding-size amount. With one game moved by a day (`--planted`) it fails, as it should.
- **Hand-check:** 90 of 90 drawn games read against the schedule rows, thirty per season group; 0 wrong. `nfl_rest_schedule_handcheck.csv`. The reader was the session that wrote the study.
  Dates, sites, rest and time zones were read; miles were only judged plausible.
- **Look-ahead test:** `tests/test_nfl_rest_schedule_lookahead.R` runs the study's own functions on synthetic games, changes the results of a planted future season, and requires every earlier figure and penalty to stay the same. It was in the script commit of both runs.
- **Render check:** `Rscript tools/nfl_rest_schedule_render.R --check`. **Independent review:** `nfl_rest_schedule_review.md`, by a separate Claude agent; no blocker, and its findings were fixed here (answers at its end).
- **Fabrication guard:** the site-wide run passes, but its rules do not select this study's files (they publish nothing to the site), so there they are "not scanned". The study's three R files were then scanned as renamed copies, with an empty allowlist: no hits. The Python scripts are not scanned.

## Data quality
Per season in `nfl_rest_schedule_data_checks.csv`, 2002 to 2026.
- Missing dates or kickoff times: 0. Weekday not matching the date: 0. Duplicate games stop the script.
- Neutral-site regular-season games: 61 in 2009 to 2025, 9 scheduled in 2026. The schedule marks San Francisco's 2020 games in Arizona and Buffalo's 2014 and 2022 games in Detroit as neutral.
- Listed as a home game but played elsewhere: 9, all 2005 to 2012 (New Orleans in 2005, Buffalo in Toronto, Minnesota in 2010). Their travel is measured to the usual stadium.
- Rest days match the pipeline's own file for every season before 2026. In 2026, 14 team rows differ, all for unplayed games that moved after that file was built, or that follow one that moved.
- nflverse's own rest columns differ in 34 team rows of 2019, 2021 and 2022, where games were moved; this study follows the dates played.
- Buffalo at Cincinnati in 2022 was abandoned and is not in the schedule, so rest for both clubs' next game counts from the game before.

## What could be shown
Nothing new. Rest days, byes and travel can stay on the site as schedule facts, with no claim that the forecast uses them.

## Limits
- The schedule records dates and home cities. It does not record when a team flew, where it stayed between games, or who rested.
- Weights are fitted to production's leftover margin, not together with the ridge and Elo parts.
- Distances use the clubs' present stadiums; neutral-site trips count as zero for both teams.
- The word "production" here means today's constants applied to past seasons, not forecasts published at the time.

## Not checked
- **The quarterback adjustment is not independent of the harness file.** The starter table was not downloaded; each game's adjustment was recovered from the harness's own per-game file. If that file is wrong, both forecasts here share the error. For the moved clubs' games it is not known and set to zero.
- The ridge margin comes from the repo's own function and was not derived a second way. The same is true of the old hand-set term, the moved-clubs check and the K optimiser itself.
- The 2026 quarterback adjustment is as logged: zero in weeks before the log had that flag.
- Neutral-site trips by real distance, altitude as a new input, and weights fitted jointly with the ridge or Elo parts.
- No person has read the hand-check sample.

## Reproduce
From the repo root: `Rscript tools/nfl_rest_schedule_study.R baseline`, then `data`, then `fit`. The `holdout` phase refuses to run again. Then
`python tools/nfl_rest_schedule_recheck.py <schedule.csv>` and `Rscript tools/nfl_rest_schedule_render.R --check`.
