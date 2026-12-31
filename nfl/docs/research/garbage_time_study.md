# Lopsided late plays in the team ratings (kailot-harris/NFL_analytics#528)

Skill: stat-study v1.3. Source commit: `02323ce86c643c2019d6c316eef2f281f1e9f974`. Rules commit: `21df1d6cbf9ce27e08c03b42aa6e81860231e400`. Script: `tools/garbage_time_study.R`.
Base: `main` at `e42ef3da1073ee6222e0518a65d98846197cba3d`.
Rules: `docs/research/garbage_time_rules.md` and `.json`, with one amendment, made before any score (it corrected a count of plays), and one correction to the text after the results, which changes nothing in the test.
Research only: nothing here changes the pipeline, `config.R` or the site.

## Answer
**Cannot tell, and nothing here supports a change.** With lopsided late plays left out of the team ratings, forecasts of later games cannot be told apart from today's (checks disagree; too few games to judge).

- "Lopsided late" means the fourth quarter or overtime with the teams more than 16 points apart. That is 68,310 of 1,076,951 (6.3%) plays that feed the ratings.
- Average Brier score (squared miss of the win chance; lower is better) over 5,953 regular-season games, 2003 to 2025: 0.22079 today, 0.22119 without those plays. The difference is 0.00041 (0.00000 to 0.00083; 736 home-club season blocks); above zero means worse without them.
- The detectable size is 0.00059, above the 0.0005 set beforehand as the smallest difference that matters. So this does not show the two are equal.
- One season carries much of that difference. Without 2003, the one season forecast by a simpler formula, it is 0.00013 (−0.00020 to 0.00049; 704 home-club season blocks).
- Three other definitions, half weight, offence alone and defence alone were tried too. All 17 other comparisons also ended "cannot be told apart", some with the checks disagreeing. Of the 884 ranges against production, across every check, none excluded zero on the better side.
- Offence against defence: leaving the plays out of one cannot be told apart from leaving them out of the other.

This is a backtest on seasons already seen when the model's constants were set.

### What the site can say
| May say | May not say |
|---|---|
| Our team ratings count lopsided late plays like any other play | That garbage time makes our ratings worse, or that leaving it out would improve them |
| That we tested leaving those plays out, on past games, and could not tell the forecasts apart | That it makes no difference: the test could not see a difference as small as the one that matters |

## Question
Do our team ratings forecast later games better when plays from lopsided late-game situations are left out or count for less?

- Unit: a game for the forecasts, a team-season for the plays left out. Population: completed games with a winner, 2003 to 2025, regular season; playoff games apart.
- Primary comparison: mean Brier score on regular-season games, definition A left out minus production. Below zero would mean better without those plays.
- Secondary: 17 more, all in the tables below. All 18 are tested at 95% with no correction; the answer rests on the primary one.
- Smallest difference that matters: 0.0005 Brier and 0.0012 log loss (a score that punishes confident misses harder) in the regular season; 0.002 and 0.005 in the playoffs. Issue 517 used the same four.
- Blocks: the home club's season, and the season. Checks: all games; without 2020; without neutral-site games; each season left out in turn.

| Definition | Quarter | Points apart, before the snap |
|---|---|---|
| A, main | fourth or overtime | more than 16 |
| B, stricter | fourth or overtime | more than 24 |
| C, looser | fourth or overtime | more than 8 |
| D, earlier | third or later | more than 16 |

A is `GARBAGE_TIME_ABS_SCORE_DIFF` in `config.R`, which production uses for pass-rate figures and not for the ratings. All four were fixed before scoring. They read only the game a play belongs to, and a forecast uses earlier games only, so the forecast game's result is not involved.

## Data
- Play-by-play, schedules, team efficiency per game and depth charts from nflverse, from existing local copies: 28 files, with size and md5 in the rules JSON. The script stops if one is missing or different. Nothing was downloaded, and no Pro Football Reference figure is used.
- Seasons 2002 to 2025 feed the ratings; 2003 to 2025 are scored. 2026 is neither fitted nor scored. One small exception to "earlier games only": the average number of plays a game, which turns the ratings half into points, is taken over the whole file, 2026 included, as production does. It is the same number in every version.
- 6,232 games rated, 14 ties not scored, 6,218 scored: 5,953 regular season, 265 playoffs.
- 1,143,032 play rows, of which 1,076,951 feed the ratings.
- Clubs that moved are handled as production handles them. The 2020 season stays in, with a check without it.
- **Not tested: win probability and time left**, which the issue names as an example. The cached play-by-play has neither field, and nothing could be fetched.

## Method
- **What changes.** Production is half ratings (a ridge model on expected points per play over the last four games) and half Elo (scores only), plus the backup-quarterback adjustment. Only the expected-points averages change. The ridge half is trained again for each version, on earlier seasons only. 2003 has no earlier season, so production's simpler formula, with constants set for all plays, stands in.
- **Half the forecast cannot move.** Elo never sees plays, so differences are small by construction. The ratings half alone is compared too.
- **Versions.** Seven against production: A, B, C and D left out; A at half weight; A left out of the offence rating only; A left out of the defence rating only. All are reported and none was picked afterwards.
- **Functions.** Production's own, unmodified, called through `R/neutral_home_term.R`; the plays are handled in `R/garbage_time.R`.
- **Ranges.** 95%, from 2,000 resamples of whole blocks, seed 528. Under thirty blocks a range is labelled optimistic. Verdict words follow section 11 of the skill.
- **No untouched season.** Issues 439 (2016 to 2025), 484, 498, 517 and 535 scored these games, and the constants were set on them. There is no holdout, and this is one more look at the same games.

## Verification
- **Same ratings and forecasts as production.** Averages rebuilt from the plays match production's table in all 12,998 team-games. The production forecasts match the per-game file of kailot-harris/NFL_analytics#517, column `p_A`, in all 6,232 games, to the six decimals of that file. The script stops before scoring if either fails.
- **Second derivation.** `tools/garbage_time_check.py` starts again from the exported plays, in Python with its own random numbers, sharing no function with the R code but the file reader. It rebuilds the late flags, averages, trailing ratings, scores, differences, ranges, verdicts, calibration and counts: 3,183 figures, all agree. Range ends had a tolerance of 12% of the range's width, set before the run; the largest gap was 6.9%. With planted errors it fails. It takes the Elo margin and the quarterback shift from the study. It does not train the ridge model again: it tests that each season's ridge margins are the straight-line function of the rebuilt inputs that they should be.
- **Hand-check.** 15 plays marked late under A and 15 not, drawn at random from 2002 to 2025, were read against the plays around them and the final score by the agent that wrote the study: 0 of 30 wrong (`garbage_time_handcheck.csv`; the code that drew them is not kept). They were drawn after the results were seen, and the plays not marked late are random ones, not near-misses.
- **Look-ahead test.** `tests/test_garbage_time.R` (GTS-01 to GTS-17) runs the study's functions on made-up seasons, changes the last one, and requires every earlier forecast to stay the same.
- **Rendering.** Every figure comes from the results, rules, per-game, team-season and hand-check files or the list of typed literals; `Rscript tools/garbage_time_render.R --check` compares.
- **Independent review.** `docs/research/garbage_time_review.md`.
- **Fabrication guard.** Run on a copy of this repo's R files: no violations. This study's files are **not scanned** by it: they write only under `docs/research/` and a scratch folder, through the `write_*_atomic` helpers.

## Data quality
- No play is listed twice. Every game of 2002 to 2025 is in the plays. No play that feeds the ratings lacks a quarter.
- 187 rows that feed the ratings have no score, one a game, all in 2002 to 2018. Each is the row that opens the game. Production counts them, so they stay in every version and are never late.
- 6,371 rows have a team but no expected-points figure. Production's averages skip them, and so does every version here.
- No team-game loses all its plays. The fewest left on offence is 19, under definition D.

## Findings

### How many plays each definition leaves out
Shares are for 768 team-seasons, 2002 to 2025, playoff games included.

| Definition | Plays | Games with any | Offence: median share (range) | Defence: median share (range) |
|---|---|---|---|---|
| A | 68,310 of 1,076,951 (6.3%) | 2,474 of 6,499 (38.1%) | 6.2% (0.2% to 14.8%) | 6.1% (0.8% to 14.0%) |
| B | 24,116 of 1,076,951 (2.2%) | 937 of 6,499 (14.4%) | 2.0% (0.0% to 10.1%) | 2.0% (0.0% to 8.4%) |
| C | 146,541 of 1,076,951 (13.6%) | 4,771 of 6,499 (73.4%) | 13.7% (5.7% to 21.9%) | 13.5% (4.4% to 22.5%) |
| D | 117,595 of 1,076,951 (10.9%) | 2,735 of 6,499 (42.1%) | 10.6% (1.6% to 24.1%) | 10.5% (0.8% to 24.5%) |

### Regular-season games
Differences are the version minus production, or offence minus defence in the last row. Above zero is worse. Log loss and Brier are different scales.

| Comparison | Before | After | Difference, home-club season blocks | Season blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|
| A left out, Brier (primary) | 0.22079 | 0.22119 | 0.00041 (0.00000 to 0.00083; 736 home-club season blocks) | 0.00041 (−0.00010 to 0.00109; 23 season blocks, optimistic) | 0.00059 | cannot be told apart (checks disagree); too few to judge |
| A left out, log loss | 0.63193 | 0.63316 | 0.00124 (0.00019 to 0.00236; 736 home-club season blocks) | 0.00124 (−0.00020 to 0.00345; 23 season blocks, optimistic) | 0.00182 | cannot be told apart (checks disagree); too few to judge |
| A left out, ratings half alone, Brier | 0.22906 | 0.23022 | 0.00116 (0.00033 to 0.00202; 736 home-club season blocks) | 0.00116 (0.00008 to 0.00265; 23 season blocks, optimistic) | 0.00129 | cannot be told apart (checks disagree); too few to judge |
| B left out, Brier | 0.22079 | 0.22093 | 0.00014 (−0.00012 to 0.00040; 736 home-club season blocks) | 0.00014 (−0.00020 to 0.00060; 23 season blocks, optimistic) | 0.00040 | cannot be told apart |
| B left out, log loss | 0.63193 | 0.63250 | 0.00057 (−0.00011 to 0.00129; 736 home-club season blocks) | 0.00057 (−0.00040 to 0.00203; 23 season blocks, optimistic) | 0.00121 | cannot be told apart (checks disagree); too few to judge |
| C left out, Brier | 0.22079 | 0.22158 | 0.00079 (0.00022 to 0.00142; 736 home-club season blocks) | 0.00079 (0.00009 to 0.00175; 23 season blocks, optimistic) | 0.00083 | cannot be told apart (checks disagree); too few to judge |
| C left out, log loss | 0.63193 | 0.63402 | 0.00210 (0.00069 to 0.00359; 736 home-club season blocks) | 0.00210 (0.00026 to 0.00484; 23 season blocks, optimistic) | 0.00229 | cannot be told apart (checks disagree); too few to judge |
| D left out, Brier | 0.22079 | 0.22163 | 0.00085 (0.00031 to 0.00142; 736 home-club season blocks) | 0.00085 (0.00012 to 0.00196; 23 season blocks, optimistic) | 0.00092 | cannot be told apart (checks disagree); too few to judge |
| D left out, log loss | 0.63193 | 0.63475 | 0.00282 (0.00120 to 0.00467; 736 home-club season blocks) | 0.00282 (0.00029 to 0.00717; 23 season blocks, optimistic) | 0.00344 | cannot be told apart (checks disagree); too few to judge |
| A at half weight, Brier | 0.22079 | 0.22092 | 0.00013 (−0.00005 to 0.00033; 736 home-club season blocks) | 0.00013 (−0.00009 to 0.00042; 23 season blocks, optimistic) | 0.00025 | cannot be told apart |
| A at half weight, log loss | 0.63193 | 0.63236 | 0.00043 (−0.00005 to 0.00093; 736 home-club season blocks) | 0.00043 (−0.00018 to 0.00130; 23 season blocks, optimistic) | 0.00074 | cannot be told apart (checks disagree) |
| A left out, offence only, Brier | 0.22079 | 0.22110 | 0.00031 (−0.00002 to 0.00065; 736 home-club season blocks) | 0.00031 (−0.00014 to 0.00089; 23 season blocks, optimistic) | 0.00051 | cannot be told apart (checks disagree); too few to judge |
| A left out, offence only, log loss | 0.63193 | 0.63278 | 0.00085 (0.00007 to 0.00168; 736 home-club season blocks) | 0.00085 (−0.00032 to 0.00248; 23 season blocks, optimistic) | 0.00140 | cannot be told apart (checks disagree); too few to judge |
| A left out, defence only, Brier | 0.22079 | 0.22094 | 0.00015 (−0.00016 to 0.00046; 736 home-club season blocks) | 0.00015 (−0.00009 to 0.00042; 23 season blocks, optimistic) | 0.00031 | cannot be told apart |
| A left out, defence only, log loss | 0.63193 | 0.63244 | 0.00052 (−0.00028 to 0.00139; 736 home-club season blocks) | 0.00052 (−0.00012 to 0.00133; 23 season blocks, optimistic) | 0.00084 | cannot be told apart (checks disagree) |
| Offence only against defence only, Brier | 0.22094 | 0.22110 | 0.00016 (−0.00031 to 0.00063; 736 home-club season blocks) | 0.00016 (−0.00034 to 0.00068; 23 season blocks, optimistic) | 0.00051 | cannot be told apart; too few to judge |

In the last row, "before" is defence only and "after" is offence only.

**Where the checks disagree.** Each comparison has 52 ranges: every check with both block choices. For the primary one, 11 exclude zero, all on the worse side and all with home-club season blocks. The main one starts at 0.00000 to five decimals, which counts as touching zero.

**C and D have the fewest Brier ranges that touch zero.** The Brier range touches zero for C only in these checks: without season 2003, without season 2022. For D: without season 2003. By the pre-set rule, one check that disagrees is enough for "cannot be told apart".

**The first season.** In every regular-season comparison with production, the difference is smallest without 2003. That season's own difference under A is 0.00651, several times any other season's. Its simpler formula was set for ratings that count every play and is not trained again here, so it may treat the other versions unfairly. That is a possible reason, not a tested one.

### Playoff games
265 games are too few to judge.

| Comparison | Before | After | Difference, home-club season blocks | Season blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|
| Playoff games: A left out, Brier | 0.22274 | 0.22368 | 0.00094 (−0.00139 to 0.00341; 187 home-club season blocks) | 0.00094 (−0.00251 to 0.00382; 23 season blocks, optimistic) | 0.00317 | cannot be told apart (checks disagree); too few to judge |
| Playoff games: A left out, log loss | 0.63615 | 0.63865 | 0.00251 (−0.00256 to 0.00784; 187 home-club season blocks) | 0.00251 (−0.00483 to 0.00885; 23 season blocks, optimistic) | 0.00684 | cannot be told apart (checks disagree); too few to judge |

### Every version (no verdict)
A calibration slope of one and an intercept of zero are perfect. "Moved" is the change in the win chance from production, in percentage points.

Regular season:

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Production | 0.22079 | 0.63193 | 3,828 of 5,953 (64.3%) | 0.996 | −0.018 | 0.00 | 0.0 | 0 |
| A left out | 0.22119 | 0.63316 | 3,816 of 5,953 (64.1%) | 0.988 | −0.016 | 1.14 | 10.7 | 172 |
| B left out | 0.22093 | 0.63250 | 3,833 of 5,953 (64.4%) | 0.998 | −0.019 | 0.74 | 9.1 | 105 |
| C left out | 0.22158 | 0.63402 | 3,823 of 5,953 (64.2%) | 0.983 | −0.015 | 1.65 | 15.2 | 243 |
| D left out | 0.22163 | 0.63475 | 3,818 of 5,953 (64.1%) | 0.983 | −0.015 | 1.55 | 19.4 | 196 |
| A at half weight | 0.22092 | 0.63236 | 3,827 of 5,953 (64.3%) | 0.991 | −0.017 | 0.54 | 4.8 | 69 |
| A left out, offence only | 0.22110 | 0.63278 | 3,820 of 5,953 (64.2%) | 0.992 | −0.017 | 0.91 | 10.1 | 108 |
| A left out, defence only | 0.22094 | 0.63244 | 3,821 of 5,953 (64.2%) | 0.995 | −0.018 | 0.90 | 9.6 | 131 |

Playoffs:

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Production | 0.22274 | 0.63615 | 174 of 265 (65.7%) | 1.162 | 0.042 | 0.00 | 0.0 | 0 |
| A left out | 0.22368 | 0.63865 | 175 of 265 (66.0%) | 1.102 | 0.064 | 1.48 | 10.0 | 9 |
| B left out | 0.22376 | 0.63865 | 175 of 265 (66.0%) | 1.115 | 0.052 | 1.09 | 6.4 | 5 |
| C left out | 0.22323 | 0.63791 | 176 of 265 (66.4%) | 1.111 | 0.062 | 2.02 | 16.7 | 16 |
| D left out | 0.22306 | 0.63705 | 177 of 265 (66.8%) | 1.159 | 0.046 | 2.00 | 17.0 | 15 |
| A at half weight | 0.22314 | 0.63724 | 173 of 265 (65.3%) | 1.134 | 0.053 | 0.70 | 4.6 | 7 |
| A left out, offence only | 0.22289 | 0.63671 | 173 of 265 (65.3%) | 1.136 | 0.060 | 1.04 | 5.7 | 9 |
| A left out, defence only | 0.22370 | 0.63843 | 172 of 265 (64.9%) | 1.127 | 0.047 | 1.31 | 6.4 | 6 |

Ten equal groups of regular-season games, by the home side's forecast:

| Group | Games | Production forecast | Home side won | Games | A left out, forecast | Home side won |
|---|---|---|---|---|---|---|
| 1 | 595 | 27.5% | 183 of 595 (30.8%) | 595 | 27.5% | 182 of 595 (30.6%) |
| 2 | 595 | 39.1% | 200 of 595 (33.6%) | 595 | 39.3% | 210 of 595 (35.3%) |
| 3 | 595 | 45.4% | 263 of 595 (44.2%) | 595 | 45.6% | 260 of 595 (43.7%) |
| 4 | 596 | 50.5% | 307 of 596 (51.5%) | 596 | 50.5% | 303 of 596 (50.8%) |
| 5 | 595 | 54.9% | 316 of 595 (53.1%) | 595 | 54.9% | 319 of 595 (53.6%) |
| 6 | 595 | 59.2% | 347 of 595 (58.3%) | 595 | 59.2% | 345 of 595 (58.0%) |
| 7 | 596 | 63.5% | 379 of 596 (63.6%) | 596 | 63.4% | 375 of 596 (62.9%) |
| 8 | 595 | 68.1% | 397 of 595 (66.7%) | 595 | 67.9% | 397 of 595 (66.7%) |
| 9 | 595 | 73.8% | 448 of 595 (75.3%) | 595 | 73.6% | 453 of 595 (76.1%) |
| 10 | 596 | 82.5% | 495 of 596 (83.1%) | 596 | 82.4% | 491 of 596 (82.4%) |

### Each season (no verdict)
Brier score, regular season. One season says very little.

| Season | Games | Production | A left out | Difference |
|---|---|---|---|---|
| 2003 | 256 | 0.2365 | 0.2430 | 0.00651 |
| 2004 | 256 | 0.2232 | 0.2240 | 0.00082 |
| 2005 | 256 | 0.2098 | 0.2105 | 0.00075 |
| 2006 | 256 | 0.2400 | 0.2409 | 0.00086 |
| 2007 | 256 | 0.2128 | 0.2131 | 0.00026 |
| 2008 | 255 | 0.2185 | 0.2192 | 0.00069 |
| 2009 | 256 | 0.2076 | 0.2073 | −0.00034 |
| 2010 | 256 | 0.2353 | 0.2356 | 0.00030 |
| 2011 | 256 | 0.2061 | 0.2074 | 0.00129 |
| 2012 | 255 | 0.2132 | 0.2126 | −0.00061 |
| 2013 | 255 | 0.2140 | 0.2133 | −0.00069 |
| 2014 | 255 | 0.2098 | 0.2094 | −0.00047 |
| 2015 | 256 | 0.2237 | 0.2243 | 0.00054 |
| 2016 | 254 | 0.2233 | 0.2223 | −0.00105 |
| 2017 | 256 | 0.2194 | 0.2197 | 0.00037 |
| 2018 | 254 | 0.2201 | 0.2205 | 0.00041 |
| 2019 | 255 | 0.2204 | 0.2208 | 0.00040 |
| 2020 | 255 | 0.2182 | 0.2172 | −0.00101 |
| 2021 | 271 | 0.2284 | 0.2284 | 0.00004 |
| 2022 | 269 | 0.2279 | 0.2288 | 0.00086 |
| 2023 | 272 | 0.2351 | 0.2346 | −0.00049 |
| 2024 | 272 | 0.2159 | 0.2170 | 0.00112 |
| 2025 | 271 | 0.2175 | 0.2164 | −0.00113 |

### Plays left out by club (definition A, not ranked)
All seasons from 2002 to 2025 together, in alphabetical order.

| Club | On offence | On defence |
|---|---|---|
| ARI | 2,385 of 33,335 (7.2%) | 2,228 of 33,465 (6.7%) |
| ATL | 1,869 of 33,367 (5.6%) | 1,848 of 33,144 (5.6%) |
| BAL | 1,984 of 34,851 (5.7%) | 2,145 of 34,368 (6.2%) |
| BUF | 2,216 of 33,236 (6.7%) | 2,445 of 33,562 (7.3%) |
| CAR | 2,259 of 33,147 (6.8%) | 2,143 of 33,234 (6.4%) |
| CHI | 2,085 of 32,725 (6.4%) | 1,961 of 32,980 (5.9%) |
| CIN | 1,853 of 33,428 (5.5%) | 1,932 of 33,245 (5.8%) |
| CLE | 1,937 of 32,266 (6.0%) | 1,790 of 32,871 (5.4%) |
| DAL | 2,281 of 33,794 (6.7%) | 2,310 of 33,199 (7.0%) |
| DEN | 2,462 of 34,121 (7.2%) | 2,309 of 33,825 (6.8%) |
| DET | 1,998 of 32,897 (6.1%) | 1,812 of 33,186 (5.5%) |
| GB | 2,045 of 34,866 (5.9%) | 2,398 of 34,308 (7.0%) |
| HOU | 2,215 of 33,597 (6.6%) | 2,082 of 33,418 (6.2%) |
| IND | 2,172 of 34,575 (6.3%) | 2,340 of 34,159 (6.9%) |
| JAX | 2,490 of 32,750 (7.6%) | 2,215 of 32,924 (6.7%) |
| KC | 1,981 of 34,540 (5.7%) | 2,206 of 34,757 (6.3%) |
| LA | 2,444 of 33,896 (7.2%) | 2,220 of 33,712 (6.6%) |
| LAC | 1,801 of 33,524 (5.4%) | 1,902 of 33,024 (5.8%) |
| LV | 2,149 of 32,618 (6.6%) | 1,962 of 33,040 (5.9%) |
| MIA | 2,146 of 31,979 (6.7%) | 1,930 of 32,785 (5.9%) |
| MIN | 1,906 of 33,189 (5.7%) | 2,092 of 33,352 (6.3%) |
| NE | 2,628 of 36,589 (7.2%) | 2,931 of 35,531 (8.2%) |
| NO | 2,214 of 34,318 (6.5%) | 2,087 of 33,481 (6.2%) |
| NYG | 2,185 of 33,754 (6.5%) | 2,002 of 33,868 (5.9%) |
| NYJ | 2,336 of 32,558 (7.2%) | 1,993 of 33,280 (6.0%) |
| PHI | 2,216 of 35,496 (6.2%) | 2,384 of 35,399 (6.7%) |
| PIT | 1,730 of 34,491 (5.0%) | 1,958 of 33,747 (5.8%) |
| SEA | 2,077 of 34,482 (6.0%) | 2,245 of 35,368 (6.3%) |
| SF | 2,404 of 33,419 (7.2%) | 2,551 of 34,306 (7.4%) |
| TB | 1,945 of 33,548 (5.8%) | 1,979 of 33,125 (6.0%) |
| TEN | 2,191 of 32,603 (6.7%) | 2,273 of 33,614 (6.8%) |
| WAS | 1,706 of 32,992 (5.2%) | 1,637 of 32,674 (5.0%) |

### Plain and adjusted averages (definition A, not ranked)
Expected points per play over 768 team-seasons, 2002 to 2025: median (range). "Adjusted" has the plays of A left out. Defence is what opponents gained.

| Side | Plain | Adjusted | Adjusted minus plain |
|---|---|---|---|
| Offence | −0.008 (−0.212 to 0.197) | −0.006 (−0.210 to 0.219) | 0.005 (−0.035 to 0.038) |
| Defence | −0.006 (−0.178 to 0.146) | −0.001 (−0.170 to 0.150) | 0.004 (−0.034 to 0.035) |

Every team-season, both ways, is in `garbage_time_study_team_seasons.csv`.

## What could be shown
Nothing new. If the site explains its ratings, it can say they count lopsided late plays like any other, and that in a backtest forecasts without those plays could not be told apart from today's. Adjusted ratings should not be shown as an improvement.

## Limits
- "Detectable" is half the width of the wider main range, not a power calculation.
- The ranges depend a little on the random seed. The reviewer tried 40 seeds: no "cannot be told apart" changed, but the primary range's lower end fell on either side of zero, and some "checks disagree" and "too few to judge" labels came and went.
- Season blocks are only 23, so those ranges are optimistic.
- The answer is for this forecast, which looks back four games and is half Elo. Ratings built another way could answer differently.
- Quarter and score are a rough stand-in for a decided game: ten points behind with a minute left counts as close under A.
- "Without 2020" and "without season 2020" are the same check, listed twice in the rules, so the counts of ranges include it twice.
- A backtest may flatter production: its constants were set on these seasons with every play counted.

## Recommendation to the owner
Keep counting these plays. That is the no-change default, not a finding that it is right. A definition by win probability and time left would need play-by-play with those fields, and the owner's word to fetch it.

## Overlaps with other studies
- kailot-harris/NFL_analytics#527 (turnover luck) also changes the ratings half and would score the same games. Its result and this one would be two looks at the same data, not independent evidence.
- kailot-harris/NFL_analytics#535 scores the same production forecasts on the same games. Its question is playoffs against regular season, so the answers do not conflict.

## Not checked
- The ridge model, the Elo margins and the quarterback shifts were not built a second time.
- The hand-check read the same nflverse plays the study uses, not a second source.
- Whether nflverse's own expected-points model was fitted on seasons later than the plays it scores. If so, every version shares that.
- Why 2003 stands out was not tested.
- The live pipeline, the full R suite, the production web build and the site's browser tests were not run.
- Changes made after the independent review were not reviewed again by that reviewer.

## Reproduce
`Rscript tools/garbage_time_study.R` from the repo root on a clean tree, with `GTS_DATA_DIR` naming the folder that holds the files listed in the rules JSON and `GTS_EXPORT_DIR` naming a scratch folder (`GTS_N_BOOT` shrinks the resamples for a smoke run). Then `python tools/garbage_time_check.py <scratch folder>` and `Rscript tools/garbage_time_render.R`.
