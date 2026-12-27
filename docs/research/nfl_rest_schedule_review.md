# Review: rest, schedule and travel term in the NFL forecast (NFL_analytics#484)

Commit reviewed: `72359056b654697da33b189bc48e278347a1274e`. Date: 2026-12-25.
The reviewer is a separate Claude agent. It did not write the study, its code or its write-up.
Line numbers are for that commit.

**Result.** Every headline figure was reproduced. The verdict "do not adopt" follows from the rules. No blocker was found.
Two statements about what the test could find are wrong or go too far, and should be fixed before merge. Seven points are minor.

## What was recomputed
The reviewer wrote new Python that reads the committed per-game CSVs. It does not use `tools/nfl_rest_schedule_recheck.py`.
Intervals are the reviewer's own bootstrap, 2,000 resamples with another random stream, so the last digit or two can differ.

| Figure | Write-up | Reviewer |
|---|---|---|
| Games scored, ties left out | 4,023 and 12 | 4,023 and 12 |
| Production Brier, log loss, slope | 0.22041, 0.63059, 1.085 | 0.22041, 0.63059, 1.085 |
| Production winners picked | 2,583 | 2,583 |
| Primary Brier, log loss, slope | 0.22070, 0.63118, 1.070 | 0.22070, 0.63118, 1.070 |
| Primary winners picked | 2,586 | 2,586 |
| Primary difference | +0.00029 | +0.00029 |
| Season-week interval | -0.00024 to +0.00084 (294 blocks) | -0.00028 to +0.00083 (294 blocks) |
| Home-club-season interval | -0.00019 to +0.00075 (518) | -0.00021 to +0.00076 (518) |
| Season interval | -0.00027 to +0.00095 (17) | -0.00026 to +0.00096 (17) |
| Detectable size | 0.00061 | 0.00061 |
| Old term, full strength | +0.00121, +0.00059 to +0.00183 | +0.00121, +0.00060 to +0.00182 |
| Old term, half strength | +0.00050, +0.00019 to +0.00081 | +0.00050, +0.00019 to +0.00080 |
| Travel from home base | +0.00072, +0.00010 to +0.00140 | +0.00072, +0.00009 to +0.00138 |
| Other seven secondary differences | as in the table | all match |
| 2009 to 2013, exploratory | 1,051 games, 0.81 points, +0.00085 | same |
| 2014 to 2025, exploratory | 2,972 games, 0.07 points, +0.00009 | same |
| Postseason primary | 195 games, -0.00130, -0.00485 to +0.00174 (68) | 195 games, -0.00130, -0.00481 to +0.00166 (68) |
| 2026 production | 224 games, 0.21705, 140 winners | same |
| 2026 primary | -0.00063, -0.00166 to +0.00027 (16) | -0.00063, -0.00157 to +0.00022 (16) |
| Gain with an even chance, and four in five | 0.0008 and 0.0011 | 0.00081 and 0.00107 |

No headline failed to reproduce.

## Findings

### Blockers
None.

### Should fix
**1. "Waiting for more seasons will not settle it" is not supported, and "159 seasons" rests on an assumption that does not hold here.**
`nfl_rest_schedule_study.md:87`, `nfl_rest_schedule_pr_body.md:7`, and the `.tmpl` files behind both.
The count assumes each new season brings as much noise as the average past season. The study's own season table shows otherwise.
- 2009 to 2013 supplies about 95% of the variance of the mean difference (season-week blocks). Those are 1,051 of 4,023 games.
- The reviewer's intervals for 2014 to 2025 are -0.00006 to +0.00025 (season-weeks), -0.00005 to +0.00022 (home-club-seasons) and
  -0.00007 to +0.00029 (12 season blocks, optimistic). This split was made after seeing results, so it is exploratory.
- Half of the widest of those is about 0.00018. That is already under 0.0002, with 12 seasons.
- If later seasons added almost no noise, the pooled interval would reach 0.0002 at about 52 seasons in all, not 159.

The reason to stop is a different one: since 2014 the fit has moved forecasts by 0.07 points on average, so it changes very little.
Suggested fix: drop the bold sentence and the 159 from both files. Or state the assumption, and say that the noise is mostly from
2009 to 2013 and that the count is not a forecast of how long it would take. If the 2014 to 2025 interval is added, label it exploratory and
change "No interval was computed for either" at line 116.

**2. The sentence on gains "between zero and those sizes" is wrong for the upper part of that range.**
`nfl_rest_schedule_study.md:86`. "Those sizes" are 0.0008 and 0.0011. The line says such a gain "would most likely have been reported as it is here".
But line 84 gives a gain of 0.0011 four chances in five of being adopted. With the study's interval width:

| True gain | Chance the interval lies wholly on the better side | Chance it is also beyond 0.0002 |
|---|---|---|
| 0.0002 | 9% | 2% |
| 0.0004 | 25% | 9% |
| 0.0006 | 49% | 25% |
| 0.0008 | 73% | 49% |
| 0.0011 | 94% | 82% |

These use the all-seasons interval only. The demand that every check agree lowers them by an amount not worked out here.
Suggested fix: "a true gain of up to about 0.0006 would more often than not have been reported as it is here".

### Minor
**3. Wrong date in the rules.** `nfl_rest_schedule_rules.md:94` says 226 games "through 2026-12-24". The listed schedule file has 226 completed
games through 2026-12-25. The write-up (line 158) has the right date. Neither amendment mentions it. Suggested fix: one line in the write-up; leave the rules as committed.

**4. A second check just clears zero and is not mentioned.** `nfl_rest_schedule_study.md:73` says the checks disagree in one place "at the precision shown".
That is true after rounding to five decimals. In the JSON, home-club-season blocks without 2010 also start just above zero (+0.0000037).
The verdict is the same. Suggested fix: name it as a second near miss.

**5. "Whose dates moved" covers only half of the 14 rows.** `nfl_rest_schedule_study.md:192`. Four games moved by a day.
Seven of the 14 rows are in those games. The other seven are the same clubs' next games, where the rest changed but the date did not.
All are unplayed, as stated. Suggested fix: "all for unplayed games that moved, or that follow one that moved".

**6. The rules commit is typed by hand in the render script.** `tools/nfl_rest_schedule_render.R:46`. The value is right.
The other two commits come from the results files. Suggested fix: read it from the rules or results JSON.

**7. The Answer does not say where the noise comes from.** `nfl_rest_schedule_study.md:9-16`. A reader who stops there will think the width applies evenly to all
seasons. Suggested fix: add one sentence pointing to the season table. This goes with finding 1.

**8. An earlier result in this repo is not mentioned.** `momentum_measures_study.md:363-365` tested a bye flag beyond Elo and did not keep it.
It does not conflict with this study. The write-up has no line on related studies. Suggested fix: add one.

**9. Advice on a "narrower candidate" needs a limit.** `nfl_rest_schedule_study.md:89`. A candidate that moves forecasts less has a tighter interval,
but it also has less room to gain. Suggested fix: say so in the same sentence.

## Checked and found sound
- **Verdicts.** The phrases match section 11 of the skill and the JSON. "Cannot be told apart (checks disagree)" is right for the primary.
  "Do not adopt" is right. "Worse" for the old term at full strength holds in every check (lowest end +0.00043). At half strength the lowest end is +0.00011, so "by less than the difference that matters" is right.
- **Look-ahead.** No leak was found. Rest and travel inputs use dates and sites only. Weights and penalties use earlier seasons only. Elo is read before each game's update.
  The 2026 weights were frozen and committed before scoring.
- **One suspected leak was tested and cleared.** The baseline scales ratings by the average number of plays over all seasons, future ones included.
  Changing that number from 82.8 to 82.0 moved no ridge margin of 2009 to 2025 by more than 0.0000000000001 points.
- **Order of work.** Git history shows rules, then baseline, then both amendments, then the fit, the receipt, the marker and the 2026 scores. There is one receipt line and one marker commit.
- **Look-ahead test.** It passes. It was in the script commits of both runs.
- **Schedule facts.** Rest gaps, rest differences, 61 neutral games, 9 moved home games, 684 dropped games, 34 rows that differ from nflverse, and the abandoned 2022 game all check out.
- **Second derivation.** The committed script was rerun for 2009 to 2025 and the postseason: "ALL AGREE". A saved log shows a failing run too.
- **Render check.** It passes, so the write-up and PR body match their JSON.
- **Hand-check file.** 90 rows, thirty per group, all marked correct. Eight drawn at random agree with the study's inputs.
- **Wording.** No causal or betting words describe a result. Nothing reads as "leans" or "slightly better". No team-level figure is ranked. The terms are explained well enough for a plain reader.
- **Private details.** No private path, email address or machine name was found in the files added since `origin/main`, apart from the standard no-reply commit address and an invalid test address.

## Write-up checklist
As far as the files show, all lines are met or do not apply, with these notes.
- Every code version's result is reported: met. No rest or travel score came before the amendments.
- Upper bound and settings tried: met. Eleven candidates are counted.
- Second derivation and shared parts named: met. The ridge margin, quarterback adjustment and old term are shared, and the write-up says so.
- Review file committed, and findings fixed or listed: open until this file is committed and answered.
- Conflicts with other studies: no conflict found. See finding 8.
- Posted PR body equals the rendered file: cannot be checked, as nothing was posted.

## Not checked
- The harness's per-game file, the quarterback adjustment and the ridge margin were taken as given.
- The Elo K refit was checked only through the study's second script.
- The 2026 part of the second script was not rerun. The 2026 scores were recomputed from the committed game file instead.
- The fabrication guard and the web prepush were not rerun.
- Stadium coordinates and trip miles were not checked against an outside source.
- The nflverse source data was not compared with another source. No network was used.
- The chances in finding 2 use a normal approximation.

## Answers from the study session
Written by the session that wrote the study, after the review above. The reviewer has not reread the fixes. No verdict, score or interval in the reviewed version changed.

1. Fixed. The season count and the bold sentence are gone from both files. The write-up now says how much of the variation comes from 2009 to 2013, and gives the 2014 to 2025 intervals, labelled exploratory.
2. Fixed as suggested.
3. Fixed with a sentence under "Data". The rules stay as committed.
4. Fixed. The second near miss is named with its figure.
5. Fixed as suggested.
6. Fixed in two steps. The first fix read the rules commit from git history, which would have failed after a squash merge. It is now stored as `rules_commit` in `nfl_rest_schedule_rules.json` (third amendment), and the render script reads it from there.
7. Fixed. The Answer now says where most of the width comes from.
8. Fixed. See "Related study".
9. Fixed. The limit is in the same paragraph.
