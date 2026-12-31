# How fast older games fade in the team ratings (kailot-harris/NFL_analytics#536)

Skill: stat-study v1.3. Source commit: `4126dc1c30c5767ef0efade7a15e5458d811710e`. Rules commit: `a9a2d260260a834f823eca9605b7b97b0c5f6455`. Script: `tools/game_fade_study.R`.
Base: `main` at `679c1d5aec35bf8fb3854a6e4e74c65fae03120f`.
Rules: `docs/research/game_fade_rules.md` and `.json`, with one correction to a count in the text, made after the results. It changes nothing in the test.
Research only: nothing here changes the pipeline, `config.R` or the site.

## Answer
**A longer memory forecast better in the backtest, but by less than the difference that matters, so today's four-game window stays as the no-change default.** Which longer memory to use is not settled.

- Today the current-form part of a club's rating is the plain average of its last 4 games. The test compared that with a fade picked, for each season, from earlier seasons only.
- Average Brier score (squared miss of the win chance; lower is better) over 4,673 regular-season games, 2008 to 2025: 0.21978 today, 0.21820 with the picked fade. The difference is −0.00158 (−0.00279 to −0.00040; 576 home-club season blocks); below zero means the picked fade did better.
- All 40 ranges, across every check and both block choices, exclude zero. But they allow a gain as small as 0.00016, and the smallest difference that matters was set beforehand at 0.0005. The rules said anything short of a plain "better" keeps today's window.
- No one rate can be named. The pick was "this season only, no fade" for 2008 to 2015, a half-life of 16 games for 2016 to 2020, and 8 games for 2021 to 2025. It was never the four-game window, and never a half-life of 4 games or shorter.
- **Hot finish or full season?** This backtest does not settle it. Counting every game of this season alike, the rules' test of "full season", against the last four games: "cannot be told apart (checks disagree); too few to judge" on Brier over the whole regular season (detectable 0.0013) and "cannot be told apart (checks disagree); too few to judge" on log loss (detectable 0.0030). In the late regular season it was "cannot be told apart; too few to judge" (detectable 0.0027 Brier), and in the postseason "cannot be told apart (checks disagree); too few to judge" (detectable 0.0084).
- **In between.** Fixed half-lives of 4 and 16 games read "better, by less than the difference that matters" on Brier. A half-life of 8 games reads "better", which held in 29 of 40 other random seeds.

This is a backtest on seasons already seen when the model's constants were set.

### What the site can say
| May say | May not say |
|---|---|
| The current-form part of our team ratings uses each club's last four games; last season's closing rating also counts, less as the season goes on | That four games is the right number |
| In a backtest, ratings with a longer memory, its length picked from earlier seasons, forecast better, by less than the difference we set as mattering | That a hot finish means nothing, or that the full season is what counts in the playoffs: the test could not tell |

## Question
How quickly should older games lose weight in the team ratings, and does a rating tuned that way forecast later games better than today's?

- Unit: a game. Population: completed games with a winner, 2008 to 2025, regular season; postseason apart.
- Primary comparison: mean Brier score on regular-season games, picked fade minus production.
- Secondary: 22 more, all in the tables below. All 23 are tested at 95% with no correction; the answer rests on the primary one.
- Smallest difference that matters: 0.0005 Brier and 0.0012 log loss (a score that punishes confident misses harder) in the regular season; 0.002 and 0.005 in the postseason.
- Blocks: the home club's season, and the season. Checks: all games; without neutral-site games; each season left out in turn.

| Version | Weight of a game |
|---|---|
| Last four games (today) | the last four alike, older ones nothing |
| Half-life 1, 2, 4, 8 or 16 | halves every 1, 2, 4, 8 or 16 games, running across seasons |
| No fade, this season only | every game of this season alike; before the first one, last season's average |

These weights build a club's current rating. **Every version's forecast also uses a second figure all season: last season's closing rating**, built with the same fade. For today's version that is the last four games of last season; for "no fade" it is last season's full average. So no version forgets last season entirely, and "this season only" describes the current rating, not the forecast.

## Data
- Schedules, team efficiency per game, rest and depth charts from nflverse, from existing local copies: 27 files, with size and md5 in the rules JSON. The script stops if one is missing or different. Nothing was downloaded, and no Pro Football Reference figure is used.
- 6,232 games rated since 2003, 14 ties not scored. 4,883 scored: 4,673 regular season, 210 postseason. 2026 is neither fitted nor scored.
- One small exception to "earlier games only": the average number of plays a game, which turns the ratings half into points, is taken over the whole file, 2026 included, as production does. It is the same number in every version.
- Clubs that moved are handled as production handles them. The 2020 season stays in, with a check without it.

## Method
- **What changes.** Production is half ratings (a ridge model on expected points per play, from the current rating and last season's closing rating) and half Elo (scores only), plus the backup-quarterback adjustment. Only the expected-points averages change. The ridge half is trained again for each version, on earlier seasons only.
- **The pick.** For season S, the version with the lowest mean Brier score on regular-season games from 2004 to S-1, production included. The first pick had 1,024 games to go on, the last 5,426. A gate stops the run if a game of S or later reaches it.
- **Half the forecast cannot move.** Elo has its own fade, tuned on these seasons and not varied here, so differences are small by construction. The ratings half alone is compared too.
- **Functions.** Production's own, unmodified, called through `R/neutral_home_term.R`; the fades are in `R/game_fade.R`.
- **Ranges.** 95%, from 2,000 resamples of whole blocks, seed 536. Under thirty blocks a range is labelled optimistic. Verdict words follow section 11 of the skill.
- **No untouched season.** Earlier studies scored these games, and the constants were set on them. There is no holdout, and this is one more look at the same games.

## Verification
- **Same ratings and forecasts as production.** The four-game ratings rebuilt here match production's table in all 12,998 team-games, and the forecasts match the per-game file of kailot-harris/NFL_analytics#517 in all 6,232 games, to the six decimals of that file. The script stops before scoring if either fails.
- **Second derivation.** `tools/game_fade_check.py` starts again from the exported team-games, in Python with its own random numbers, sharing no function with the R code but the file reader. It rebuilds every fade's ratings, the inputs, win chances, scores, picks, differences, ranges, verdicts and pick shares: 3,901 figures, of which **3 do not agree, so it exits with an error**. All 3 rest on the random draws. Two are verdict words: half-life 1, Brier, and half-life 16, log loss, came out "cannot be told apart (checks disagree)" there. One is a detectable size (half-life 2, Brier), 12.9% apart against a tolerance of 12%. The author set that tolerance before running the check, but the file was first committed with the results, so git does not show it. Every score, pick and difference agrees, and so does the primary verdict. With planted errors, 127 figures fail.
- **Forty seeds.** Added after that result: every verdict was worked out again under 40 other random seeds (`game_fade_seeds.json`; last column of the tables). The primary verdict held in 40 of 40.
- **What the second derivation takes from the study.** The Elo margin and the quarterback shift. It does not train the ridge model again: it tests that each season's ridge margins are the straight-line function of the rebuilt inputs that they should be.
- **Hand-check.** 30 games drawn with seed 536, after the results were seen (`game_fade_handcheck.csv`). The agent that wrote the study read each game's result, the home club's number of earlier games and its last five games against a separate listing of the raw schedule: 0 of 30 wrong (column `reading`, filled in after the independent review). The arithmetic was done by code, not by hand: two ratings of the home club (last four games, and half-life 8) worked out from those rows, 0 of 30 different (column `verdict`).
- **Look-ahead test.** `tests/test_game_fade.R` (GFS-01 to GFS-17) runs the study's functions on made-up seasons, changes the last one, and requires every earlier forecast and pick to stay the same. A planted leak is caught.
- **Rendering.** Every figure comes from the results, rules, seeds and hand-check files or the list of typed literals; `Rscript tools/game_fade_render.R --check` compares.
- **Independent review.** `docs/research/game_fade_review.md`.
- **Fabrication guard.** Run on a copy of this repo's R files: no violations in the 73 files it scanned. This study's files are **not scanned** by it: they write only under `docs/research/` and a scratch folder, through the `write_*_atomic` helpers.

## Data quality
- No missing expected-points figure and no repeated team-game in the 12,998 team-games used.
- 2003 is left out of the picks: it has no earlier season to train on, so production's simpler formula stands in, with constants set for the four-game window.
- For 62 team-weeks of scheduled games the depth charts name no starting quarterback; they get no adjustment, in every version alike.

## Findings

### Regular season
Differences are the version minus production. Below zero is better. "Seeds" is how many of the other random seeds gave the same verdict words.

| Comparison | Today | Version | Difference, home-club season blocks | Season blocks | Detectable | Verdict | Seeds |
|---|---|---|---|---|---|---|---|
| Picked fade, Brier (primary) | 0.21978 | 0.21820 | −0.00158 (−0.00279 to −0.00040; 576 home-club season blocks) | −0.00158 (−0.00258 to −0.00052; 18 season blocks, optimistic) | 0.00120 | better, by less than the difference that matters | 40 of 40 |
| Picked fade, log loss | 0.62913 | 0.62590 | −0.00323 (−0.00601 to −0.00045; 576 home-club season blocks) | −0.00323 (−0.00548 to −0.00098; 18 season blocks, optimistic) | 0.00278 | cannot be told apart (checks disagree); too few to judge | 38 of 40 |
| Picked fade, ratings half alone, Brier | 0.22695 | 0.21987 | −0.00709 (−0.00950 to −0.00461; 576 home-club season blocks) | −0.00709 (−0.00917 to −0.00499; 18 season blocks, optimistic) | 0.00245 | better | 40 of 40 |
| Half-life 1, Brier | 0.21978 | 0.22084 | 0.00105 (0.00017 to 0.00194; 576 home-club season blocks) | 0.00105 (0.00029 to 0.00174; 18 season blocks, optimistic) | 0.00088 | worse, by less than the difference that matters | 2 of 40 |
| Half-life 1, log loss | 0.62913 | 0.63133 | 0.00220 (0.00016 to 0.00422; 576 home-club season blocks) | 0.00220 (0.00065 to 0.00371; 18 season blocks, optimistic) | 0.00203 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| Half-life 2, Brier | 0.21978 | 0.21950 | −0.00028 (−0.00085 to 0.00033; 576 home-club season blocks) | −0.00028 (−0.00083 to 0.00029; 18 season blocks, optimistic) | 0.00059 | cannot be told apart; too few to judge | 40 of 40 |
| Half-life 2, log loss | 0.62913 | 0.62841 | −0.00072 (−0.00201 to 0.00069; 576 home-club season blocks) | −0.00072 (−0.00195 to 0.00053; 18 season blocks, optimistic) | 0.00135 | cannot be told apart; too few to judge | 38 of 40 |
| Half-life 4, Brier | 0.21978 | 0.21841 | −0.00137 (−0.00218 to −0.00053; 576 home-club season blocks) | −0.00137 (−0.00203 to −0.00066; 18 season blocks, optimistic) | 0.00082 | better, by less than the difference that matters | 40 of 40 |
| Half-life 4, log loss | 0.62913 | 0.62617 | −0.00296 (−0.00486 to −0.00103; 576 home-club season blocks) | −0.00296 (−0.00438 to −0.00147; 18 season blocks, optimistic) | 0.00191 | better, by less than the difference that matters | 40 of 40 |
| Half-life 8, Brier | 0.21978 | 0.21793 | −0.00185 (−0.00291 to −0.00074; 576 home-club season blocks) | −0.00185 (−0.00280 to −0.00086; 18 season blocks, optimistic) | 0.00109 | better | 29 of 40 |
| Half-life 8, log loss | 0.62913 | 0.62526 | −0.00387 (−0.00639 to −0.00128; 576 home-club season blocks) | −0.00387 (−0.00591 to −0.00174; 18 season blocks, optimistic) | 0.00255 | better, by less than the difference that matters | 40 of 40 |
| Half-life 16, Brier | 0.21978 | 0.21799 | −0.00179 (−0.00303 to −0.00046; 576 home-club season blocks) | −0.00179 (−0.00298 to −0.00060; 18 season blocks, optimistic) | 0.00129 | better, by less than the difference that matters | 40 of 40 |
| Half-life 16, log loss | 0.62913 | 0.62543 | −0.00371 (−0.00654 to −0.00068; 576 home-club season blocks) | −0.00371 (−0.00636 to −0.00104; 18 season blocks, optimistic) | 0.00293 | better, by less than the difference that matters | 19 of 40 |
| No fade, this season only, Brier | 0.21978 | 0.21844 | −0.00134 (−0.00261 to −0.00006; 576 home-club season blocks) | −0.00134 (−0.00242 to −0.00014; 18 season blocks, optimistic) | 0.00127 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| No fade, this season only, log loss | 0.62913 | 0.62643 | −0.00271 (−0.00559 to 0.00032; 576 home-club season blocks) | −0.00271 (−0.00518 to −0.00021; 18 season blocks, optimistic) | 0.00295 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |

- **A lead, not a reason to change.** A fixed half-life of 8 games reads "better" on Brier, and "better, by less than the difference that matters" on log loss. The rules said beforehand that a fixed version is a lead for new seasons when the primary comparison is not a plain "better". The plain "better" held in 29 of 40 other seeds, and was "better, by less than the difference that matters" in the rest. The half-life was ahead of production in 14 of 18 seasons.
- **Two verdict words rest on the random draw and should not be relied on.** Half-life 1, Brier ("worse, by less than the difference that matters") held in only 2 of 40 other seeds, and half-life 16, log loss ("better, by less than the difference that matters") in 19. In the others both were "cannot be told apart (checks disagree)".
- **The picked fade's log loss** excludes zero in 39 of 40 ranges, and one that touches zero is enough for "checks disagree".
- **The ratings half alone** moved more, from 0.22695 to 0.21987. Elo makes up the other half of the forecast and is the same in every version.

### Early, middle and late season
Weeks 1 to 6, 7 to 12, and 13 on.

| Comparison | Today | Version | Difference, home-club season blocks | Season blocks | Detectable | Verdict | Seeds |
|---|---|---|---|---|---|---|---|
| Picked fade, early season, Brier | 0.23003 | 0.22775 | −0.00228 (−0.00426 to −0.00015; 576 home-club season blocks) | −0.00228 (−0.00405 to −0.00044; 18 season blocks, optimistic) | 0.00206 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| Picked fade, middle season, Brier | 0.21384 | 0.21208 | −0.00176 (−0.00362 to 0.00010; 576 home-club season blocks) | −0.00176 (−0.00343 to 0.00007; 18 season blocks, optimistic) | 0.00186 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| Picked fade, late season, Brier | 0.21464 | 0.21400 | −0.00065 (−0.00300 to 0.00179; 576 home-club season blocks) | −0.00065 (−0.00306 to 0.00177; 18 season blocks, optimistic) | 0.00241 | cannot be told apart; too few to judge | 40 of 40 |
| No fade, this season only, late season, Brier | 0.21464 | 0.21413 | −0.00051 (−0.00304 to 0.00211; 576 home-club season blocks) | −0.00051 (−0.00308 to 0.00226; 18 season blocks, optimistic) | 0.00267 | cannot be told apart; too few to judge | 40 of 40 |

### Postseason
210 games are too few to judge.

| Comparison | Today | Version | Difference, home-club season blocks | Season blocks | Detectable | Verdict | Seeds |
|---|---|---|---|---|---|---|---|
| Picked fade, postseason, Brier | 0.22652 | 0.22095 | −0.00557 (−0.01305 to 0.00210; 146 home-club season blocks) | −0.00557 (−0.01181 to 0.00123; 18 season blocks, optimistic) | 0.00758 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| Picked fade, postseason, log loss | 0.64403 | 0.63245 | −0.01158 (−0.02755 to 0.00526; 146 home-club season blocks) | −0.01158 (−0.02527 to 0.00343; 18 season blocks, optimistic) | 0.01640 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| No fade, this season only, postseason, Brier | 0.22652 | 0.22092 | −0.00560 (−0.01384 to 0.00292; 146 home-club season blocks) | −0.00560 (−0.01213 to 0.00158; 18 season blocks, optimistic) | 0.00838 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |
| No fade, this season only, postseason, log loss | 0.64403 | 0.63236 | −0.01167 (−0.02949 to 0.00702; 146 home-club season blocks) | −0.01167 (−0.02554 to 0.00386; 18 season blocks, optimistic) | 0.01825 | cannot be told apart (checks disagree); too few to judge | 40 of 40 |

### Is one rate settled?
No. The rules asked for the same pick in all 18 seasons and in at least 95% of resamples. On all seasons to 2025, a half-life of 8 games was lowest in 45.6% of resamples with home-club season blocks and 54.5% with season blocks; a half-life of 16 in 39.6% and 37.0%. The range that fits the data: the smallest group holding at least 95% of resamples is half-life 8, half-life 16 and no fade, with either block choice. The four-game window was lowest in 0.0% and 0.0%.

Share of resamples (%, home-club season blocks) in which each version was lowest on the seasons before the one named:

| Season | Picked | Today | Half-life 1 | 2 | 4 | 8 | 16 | No fade |
|---|---|---|---|---|---|---|---|---|
| 2008 | No fade, this season only | 0.1 | 0.4 | 0.4 | 0.8 | 0.9 | 4.4 | 92.8 |
| 2009 | No fade, this season only | 0.1 | 0.2 | 0.4 | 0.4 | 0.7 | 5.9 | 92.4 |
| 2010 | No fade, this season only | 0.2 | 0.4 | 1.5 | 1.8 | 1.8 | 8.6 | 85.8 |
| 2011 | No fade, this season only | 0.0 | 0.0 | 0.1 | 0.3 | 0.4 | 28.1 | 71.0 |
| 2012 | No fade, this season only | 0.1 | 0.1 | 0.2 | 1.1 | 3.0 | 23.2 | 72.2 |
| 2013 | No fade, this season only | 0.6 | 0.0 | 0.4 | 2.5 | 4.9 | 33.4 | 58.2 |
| 2014 | No fade, this season only | 0.7 | 0.1 | 0.5 | 2.9 | 6.9 | 26.0 | 62.9 |
| 2015 | No fade, this season only | 0.2 | 0.0 | 0.2 | 3.0 | 16.0 | 36.9 | 43.8 |
| 2016 | Half-life 16 | 0.1 | 0.0 | 0.1 | 3.4 | 18.1 | 40.7 | 37.4 |
| 2017 | Half-life 16 | 0.0 | 0.0 | 0.2 | 2.9 | 19.1 | 46.0 | 31.8 |
| 2018 | Half-life 16 | 0.0 | 0.0 | 0.0 | 1.8 | 21.5 | 51.2 | 25.4 |
| 2019 | Half-life 16 | 0.0 | 0.0 | 0.0 | 1.5 | 23.5 | 42.4 | 32.5 |
| 2020 | Half-life 16 | 0.0 | 0.0 | 0.0 | 1.4 | 24.6 | 43.0 | 31.1 |
| 2021 | Half-life 8 | 0.0 | 0.0 | 0.0 | 1.0 | 29.5 | 33.2 | 36.2 |
| 2022 | Half-life 8 | 0.0 | 0.0 | 0.0 | 1.2 | 38.8 | 36.8 | 23.2 |
| 2023 | Half-life 8 | 0.0 | 0.0 | 0.0 | 1.5 | 41.2 | 36.4 | 21.0 |
| 2024 | Half-life 8 | 0.0 | 0.0 | 0.0 | 1.0 | 44.6 | 36.0 | 18.3 |
| 2025 | Half-life 8 | 0.0 | 0.0 | 0.0 | 0.4 | 39.0 | 42.6 | 18.0 |

### Every version (no verdict)
A calibration slope of one and an intercept of zero are perfect. "Moved" is the change in the win chance from production, in percentage points.

Regular season:

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Picked each season | 0.21820 | 0.62590 | 3,027 of 4,673 (64.8%) | 0.967 | −0.017 | 3.60 | 18.1 | 351 |
| Last four games (today) | 0.21978 | 0.62913 | 3,004 of 4,673 (64.3%) | 1.045 | −0.040 | 0.00 | 0.0 | 0 |
| Half-life 1 | 0.22084 | 0.63133 | 2,960 of 4,673 (63.3%) | 1.096 | −0.057 | 2.60 | 14.9 | 284 |
| Half-life 2 | 0.21950 | 0.62841 | 2,995 of 4,673 (64.1%) | 1.004 | −0.031 | 1.84 | 10.8 | 191 |
| Half-life 4 | 0.21841 | 0.62617 | 3,022 of 4,673 (64.7%) | 0.966 | −0.019 | 2.52 | 12.8 | 238 |
| Half-life 8 | 0.21793 | 0.62526 | 3,030 of 4,673 (64.8%) | 0.964 | −0.017 | 3.31 | 14.7 | 320 |
| Half-life 16 | 0.21799 | 0.62543 | 3,030 of 4,673 (64.8%) | 0.988 | −0.023 | 3.82 | 16.7 | 392 |
| No fade, this season only | 0.21844 | 0.62643 | 3,029 of 4,673 (64.8%) | 0.957 | −0.015 | 3.74 | 18.1 | 377 |

Late regular season (weeks 13 on):

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Picked each season | 0.21400 | 0.61720 | 988 of 1,499 (65.9%) | 0.896 | −0.020 | 4.20 | 18.1 | 123 |
| Last four games (today) | 0.21464 | 0.61820 | 985 of 1,499 (65.7%) | 1.007 | −0.044 | 0.00 | 0.0 | 0 |
| Half-life 1 | 0.21526 | 0.61913 | 961 of 1,499 (64.1%) | 1.078 | −0.063 | 2.86 | 14.9 | 78 |
| Half-life 2 | 0.21453 | 0.61775 | 977 of 1,499 (65.2%) | 0.965 | −0.034 | 2.04 | 10.8 | 54 |
| Half-life 4 | 0.21401 | 0.61682 | 983 of 1,499 (65.6%) | 0.912 | −0.021 | 2.84 | 12.8 | 70 |
| Half-life 8 | 0.21381 | 0.61661 | 984 of 1,499 (65.6%) | 0.896 | −0.019 | 3.73 | 14.7 | 107 |
| Half-life 16 | 0.21363 | 0.61631 | 987 of 1,499 (65.8%) | 0.907 | −0.023 | 4.19 | 16.7 | 124 |
| No fade, this season only | 0.21413 | 0.61756 | 990 of 1,499 (66.0%) | 0.891 | −0.018 | 4.56 | 18.1 | 133 |

Postseason:

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Picked each season | 0.22095 | 0.63245 | 141 of 210 (67.1%) | 1.032 | 0.066 | 4.79 | 15.3 | 24 |
| Last four games (today) | 0.22652 | 0.64403 | 135 of 210 (64.3%) | 0.931 | 0.158 | 0.00 | 0.0 | 0 |
| Half-life 1 | 0.22461 | 0.64010 | 138 of 210 (65.7%) | 1.078 | 0.114 | 3.14 | 12.6 | 23 |
| Half-life 2 | 0.22416 | 0.63889 | 138 of 210 (65.7%) | 0.963 | 0.132 | 2.35 | 8.4 | 13 |
| Half-life 4 | 0.22317 | 0.63684 | 140 of 210 (66.7%) | 0.944 | 0.121 | 3.08 | 9.7 | 17 |
| Half-life 8 | 0.22257 | 0.63575 | 140 of 210 (66.7%) | 0.955 | 0.105 | 4.12 | 14.2 | 21 |
| Half-life 16 | 0.22225 | 0.63520 | 142 of 210 (67.6%) | 0.974 | 0.094 | 4.78 | 16.2 | 23 |
| No fade, this season only | 0.22092 | 0.63236 | 138 of 210 (65.7%) | 1.024 | 0.069 | 5.32 | 19.1 | 27 |

Early and middle season are in the results JSON. Ten equal groups of regular-season games, by the home side's forecast:

| Group | Games | Production forecast | Home side won | Games | Picked fade, forecast | Home side won |
|---|---|---|---|---|---|---|
| 1 | 467 | 27.8% | 139 of 467 (29.8%) | 467 | 25.1% | 131 of 467 (28.1%) |
| 2 | 467 | 38.9% | 156 of 467 (33.4%) | 467 | 36.9% | 154 of 467 (33.0%) |
| 3 | 467 | 45.2% | 211 of 467 (45.2%) | 467 | 44.0% | 217 of 467 (46.5%) |
| 4 | 468 | 50.2% | 228 of 468 (48.7%) | 468 | 49.4% | 221 of 468 (47.2%) |
| 5 | 467 | 54.6% | 243 of 467 (52.0%) | 467 | 54.3% | 261 of 467 (55.9%) |
| 6 | 467 | 59.0% | 274 of 467 (58.7%) | 467 | 59.1% | 252 of 467 (54.0%) |
| 7 | 468 | 63.3% | 293 of 468 (62.6%) | 468 | 64.0% | 296 of 468 (63.2%) |
| 8 | 467 | 67.9% | 312 of 467 (66.8%) | 467 | 68.9% | 320 of 467 (68.5%) |
| 9 | 467 | 73.6% | 349 of 467 (74.7%) | 467 | 75.2% | 354 of 467 (75.8%) |
| 10 | 468 | 82.3% | 394 of 468 (84.2%) | 468 | 84.4% | 393 of 468 (84.0%) |

### Each season (no verdict)
Brier score, regular season. One season says very little.

| Season | Games | Today | Half-life 1 | 2 | 4 | 8 | 16 | No fade | Lowest | Picked beforehand | Picked minus today |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 2004 | 256 | 0.2232 | 0.2232 | 0.2229 | 0.2230 | 0.2235 | 0.2242 | 0.2237 | Half-life 2 | none, fitting only |  |
| 2005 | 256 | 0.2098 | 0.2102 | 0.2087 | 0.2073 | 0.2069 | 0.2073 | 0.2058 | No fade, this season only | none, fitting only |  |
| 2006 | 256 | 0.2400 | 0.2388 | 0.2383 | 0.2369 | 0.2353 | 0.2339 | 0.2335 | No fade, this season only | none, fitting only |  |
| 2007 | 256 | 0.2128 | 0.2138 | 0.2128 | 0.2127 | 0.2124 | 0.2125 | 0.2112 | No fade, this season only | none, fitting only |  |
| 2008 | 255 | 0.2185 | 0.2189 | 0.2176 | 0.2170 | 0.2168 | 0.2166 | 0.2156 | No fade, this season only | No fade, this season only | −0.00292 |
| 2009 | 256 | 0.2076 | 0.2081 | 0.2065 | 0.2063 | 0.2067 | 0.2070 | 0.2074 | Half-life 4 | No fade, this season only | −0.00022 |
| 2010 | 256 | 0.2353 | 0.2364 | 0.2355 | 0.2330 | 0.2301 | 0.2277 | 0.2297 | Half-life 16 | No fade, this season only | −0.00559 |
| 2011 | 256 | 0.2061 | 0.2055 | 0.2045 | 0.2042 | 0.2047 | 0.2062 | 0.2056 | Half-life 4 | No fade, this season only | −0.00057 |
| 2012 | 255 | 0.2132 | 0.2171 | 0.2157 | 0.2149 | 0.2146 | 0.2145 | 0.2157 | Last four games (today) | No fade, this season only | 0.00244 |
| 2013 | 255 | 0.2140 | 0.2159 | 0.2143 | 0.2139 | 0.2145 | 0.2153 | 0.2143 | Half-life 4 | No fade, this season only | 0.00040 |
| 2014 | 255 | 0.2098 | 0.2119 | 0.2089 | 0.2064 | 0.2052 | 0.2053 | 0.2073 | Half-life 8 | No fade, this season only | −0.00254 |
| 2015 | 256 | 0.2237 | 0.2250 | 0.2243 | 0.2238 | 0.2234 | 0.2233 | 0.2241 | Half-life 16 | No fade, this season only | 0.00041 |
| 2016 | 254 | 0.2233 | 0.2224 | 0.2218 | 0.2211 | 0.2205 | 0.2202 | 0.2213 | Half-life 16 | Half-life 16 | −0.00311 |
| 2017 | 256 | 0.2194 | 0.2189 | 0.2177 | 0.2164 | 0.2152 | 0.2150 | 0.2161 | Half-life 16 | Half-life 16 | −0.00440 |
| 2018 | 254 | 0.2201 | 0.2224 | 0.2205 | 0.2188 | 0.2183 | 0.2189 | 0.2177 | No fade, this season only | Half-life 16 | −0.00122 |
| 2019 | 255 | 0.2204 | 0.2233 | 0.2216 | 0.2202 | 0.2198 | 0.2200 | 0.2200 | Half-life 8 | Half-life 16 | −0.00036 |
| 2020 | 255 | 0.2182 | 0.2201 | 0.2179 | 0.2155 | 0.2148 | 0.2157 | 0.2143 | No fade, this season only | Half-life 16 | −0.00252 |
| 2021 | 271 | 0.2284 | 0.2310 | 0.2297 | 0.2290 | 0.2286 | 0.2286 | 0.2307 | Last four games (today) | Half-life 8 | 0.00021 |
| 2022 | 269 | 0.2279 | 0.2255 | 0.2256 | 0.2252 | 0.2250 | 0.2252 | 0.2258 | Half-life 8 | Half-life 8 | −0.00291 |
| 2023 | 272 | 0.2351 | 0.2356 | 0.2342 | 0.2327 | 0.2319 | 0.2320 | 0.2325 | Half-life 8 | Half-life 8 | −0.00320 |
| 2024 | 272 | 0.2159 | 0.2171 | 0.2156 | 0.2134 | 0.2117 | 0.2109 | 0.2116 | Half-life 16 | Half-life 8 | −0.00415 |
| 2025 | 271 | 0.2175 | 0.2184 | 0.2175 | 0.2182 | 0.2193 | 0.2199 | 0.2206 | Last four games (today) | Half-life 8 | 0.00178 |

## What could be shown
Nothing new. If the site describes the ratings, it can use the first row of the table above. No rating under another fade should be shown.

## Limits
- "Detectable" is half the width of the wider main range, not a power calculation.
- Some verdict words depend on the random seed; the last column of the tables says how often. The wording "checks disagree" needs only one of 40 ranges to touch zero.
- Season blocks are only 18, so those ranges are optimistic.
- Seven versions were tried. The fixed ones are compared on the same seasons that show which is lowest, so their gains may be flattered; the picked fade avoids that, though the list of rates was drawn up after kailot-harris/NFL_analytics#227 had shown longer windows doing well on some of these seasons.
- The answer is for this forecast, which is half Elo. Elo's own fade was not varied.
- A half-life counts games and runs across seasons at one rate. A separate cut between seasons was not tried.
- The rules used one fade for offence and defence alike.
- Production's constants were set on these seasons with the four-game window, which may flatter production.

## Recommendation to the owner
1. Keep the four-game window for now. That is the no-change default, not a finding for that number. The range that fits this backtest is a half-life of 8 games, a half-life of 16, or no fade within a season; the four-game window is outside it.
2. If you want to pursue it, freeze a half-life of 8 games now and score it beside production on new seasons only. One season will not settle it: with about 270 games the detectable size would be near 0.0045, against a gain of 0.0018 here.

## Overlaps with other studies
- kailot-harris/NFL_analytics#227 looked at longer windows and found they followed later margins better but added nothing beyond Elo. This study asks a different question, the finished forecast's score, and finds a gain with a near end below the difference that matters.
- kailot-harris/NFL_analytics#527 (turnover luck) and kailot-harris/NFL_analytics#528 (lopsided late plays) also change the ratings half and score the same games. These are looks at the same data, not independent evidence.

## Not checked
- The ridge model, the Elo margins and the quarterback shifts were not built a second time.
- No person did the hand-check; an agent did. It read the same nflverse figures the study uses, not a second source, and only the home club's side.
- Whether nflverse's own expected-points model was fitted on seasons later than the plays it scores. If so, every version shares that.
- Whether the gain would hold with Elo's step size tuned again beside a longer memory.
- The live pipeline, the full R suite, the production web build and the site's browser tests were not run.
- Changes made after the independent review were not reviewed again by that reviewer.

## Reproduce
`Rscript tools/game_fade_study.R` from the repo root on a clean tree, with `GFS_DATA_DIR` naming the folder that holds the files listed in the rules JSON and `GFS_EXPORT_DIR` naming a scratch folder (`GFS_N_BOOT` shrinks the resamples for a smoke run). Then `python tools/game_fade_check.py <scratch folder> --seeds` and `Rscript tools/game_fade_render.R`.
