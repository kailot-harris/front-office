# Playoff forecasts against regular-season forecasts (kailot-harris/NFL_analytics#535)

Skill: stat-study v1.3. Source commit: `e9886a420adceaf173a8ac2d3ec4ccc7d9dfff2e`. Rules commit: `6abfae3f6923a0b979dd26e898c4f9725a7c4e29`. Script: `tools/january_forecast_study.R`.
Base: `main` at `b7476769ed449c07c470f7ef949ea27ba388d6d7`.
Rules: `docs/research/january_forecast_rules.md` and `.json`, with two amendments: one before any score was worked out, one after, which changed only the checking script.
Research only: nothing here changes the pipeline, `config.R` or the site.

## Answer
**Cannot tell.** Our pre-game win chances on 265 past playoff games cannot be told apart, in accuracy, from those on 5,953 regular-season games (2003 to 2025). There are too few playoff games to judge.

- They picked the winner in 174 of 265 (65.7%) playoff games and 3,828 of 5,953 (64.3%) regular-season games.
- Average Brier score (squared miss of the win chance; lower is better): 0.2227 for playoff games, 0.2208 for regular-season games. The difference is 0.0020 (−0.0142 to 0.0193; 736 home-club season blocks).
- The detectable size is about 0.017, some 8 times the 0.002 set beforehand as the smallest that matters. So this does not show the two are equal.
- On playoff games the forecast was better than a coin flip: Brier difference −0.0273 (−0.0418 to −0.0117; 187 home-club season blocks). Against giving the home club its usual winning share, or the better seed its usual share, it cannot be told apart (checks disagree; detectable about 0.013 and 0.016).
- Calibration: too few playoff games to say. The calibration slope (one is perfect) is 1.16 (0.68 to 1.73) on playoff games and 1.00 (0.91 to 1.09) on regular-season games; the difference is 0.17 (−0.31 to 0.74). The rules set no verdict for calibration.

This is a backtest: forecasts rebuilt for past games, on seasons already seen when the model's constants were set. They were not made before those games.

### What the site can say about January
| May say | May not say |
|---|---|
| The playoff record with its count, called a backtest: "In a backtest, our model picked 174 of 265 past playoff winners" | That playoff forecasts are as accurate as, more accurate than or less accurate than regular-season ones |
| That in a backtest our playoff forecasts did better than a coin flip, which is a low bar | That they did better than going by home field or by seed |
| That there are too few playoff games to compare playoff accuracy with the regular season | A regular-season accuracy figure beside a playoff game as if it applied there |

## Question
Were our pre-game win chances as accurate and as well calibrated on past playoff games as on regular-season games?

- Unit: one game. Population: Completed NFL games with a decided winner, seasons 2003 to 2025, regular season and postseason, that the walk-forward table can rate. Ties are not scored, as in production grading; they still update ratings. The 2026 season is neither fitted nor scored.
- Primary comparison: mean Brier score of playoff games minus mean Brier score of regular-season games. Above zero means playoff games were forecast worse.
- Secondary: the same for log loss (a score that punishes confident misses harder); the same for the Brier score beyond what the forecasts themselves expect, which takes out how close the match-ups were; and, on playoff games only, the forecast against three baselines on both scores.
- Smallest difference that matters: 0.002 Brier, 0.005 log loss. The sizes issues 498 and 517 set for small groups of games. Kept so the studies can be read together; they were not chosen for what 265 games can detect.
- Blocks: the home club's season, the season and the single game. Checks: all games; without 2020; without neutral-site games; each season left out in turn.
- Settings tried: one, the production forecast rebuilt as in Method. Nine comparisons are tested at 95% with no correction; the answer rests on the primary one.

## Data
- Schedules, team efficiency per game and depth charts from nflverse, from existing local copies: the 27 files listed with size and md5 in the rules JSON. The script stops if one is missing or different. Nothing was downloaded, and no Pro Football Reference figure is used.
- 6,232 completed games could be rated; none was left out as unrated. 14 ties are not scored, as in production grading. That leaves 6,218, the counts written in the rules beforehand.
- Playoff games a year: 11 to 2019, 13 since 2020. 24 were at neutral sites: 23 Super Bowls and one wild-card game (`2024_19_MIN_LA`).
- 2026 is neither fitted nor scored.
- The model reads efficiency per game, schedules and depth charts, not the play-by-play cache, so that cache's limited columns do not matter here.
- Clubs that moved are handled as production handles them. The 2020 season, played mostly without crowds, stays in, with a check that leaves it out.

## Method
- **Forecast.** Production's own unmodified functions, called through `nht_forecasts()` in `R/neutral_home_term.R`: half ridge model, half Elo, plus the backup-quarterback adjustment. Each game uses earlier games only. The ridge half for a season is trained on earlier seasons; 2003 has none, so production's simpler formula stands in.
- **Not the same as the daily grading.** This study reads starting quarterbacks with `get_qb_starter_table()`. The site's daily grading uses `get_qb_starter_table_weekly_only()`, which has no 2025 rows. So 2025 win chances here can differ from the graded ones: issue 517 found gaps of up to 5.1 percentage points against forecasts without a 2025 quarterback record. The counts above should not be set beside the site's graded record as if they were one series.
- **Neutral sites.** No home term, as in production.
- **Coin flip.** 50% in every game.
- **Home record.** The share of earlier regular-season games the home club won, from 2002; 50% at neutral sites. It ran from 56.4% to 60.2% on playoff games.
- **Better seed.** The share of earlier playoff games before the Super Bowl that the better seed won, from 2002; 50% in Super Bowls. The better seed is the listed home club. This share rests on few games in the early years: it starts at 80% and ends at 64.2%.
- **Ranges.** 95%, from 2,000 resamples of whole blocks, seed 535. Under thirty blocks a range is labelled optimistic. Verdict words follow section 11 of the skill.
- **No untouched season.** These games were scored before (issue 439 for 2016 onward, issue 498 and issue 517 for all seasons), and the constants were set on them. All seasons are treated alike and there is no holdout.

## Verification
- **Same forecasts as published.** Before scoring, the rebuilt win chances had to match the per-game file of kailot-harris/NFL_analytics#517, column `p_A`. They do, for all 6,232 games, to the six decimals of that file.
- **Second derivation.** `tools/january_forecast_check.py` works out the game list, win chances, baselines, scores, differences, ranges, verdicts and calibration again, in Python with its own random numbers. It shares no function with the R code except the file reader. It takes two things from the study, the forecast margin and the quarterback shift. Every figure it compares agrees; the tolerance for ranges was set before the run. With planted errors it fails. It does not test everything: detectable sizes are taken from the study's own ranges, and the ranges of each group's scores and calibration, the baseline averages and the scores without the quarterback adjustment are not compared. The independent reviewer recomputed those, apart from the baseline averages and the ranges of the calibration differences and of home wins beyond forecast, and they agree.
- **A fault in that check.** Its first run disagreed on the home-record baseline. It had read neutral sites from the schedule alone, which lists 12 New Orleans and Buffalo games of 2005 to 2012 as home games, while `config.R` names them neutral. The check was corrected (Amendment 2 of the rules); the study's code and results were not changed.
- **Game list.** Every rated game matches the schedule file on teams, date, round and score, and every season has the expected number of playoff games.
- **Hand-check.** 30 playoff and 30 regular-season rows, drawn at random, were read against the schedule by the agent that wrote the study (the rows are listed, the code that drew them is not kept): 0 of 60 wrong (`january_forecast_handcheck.csv`).
- **Better seed.** The repo's tiebreak code agrees that the home club was the better seed in 241 of 242 (99.6%) games before the Super Bowl. The exception, `2014_19_DAL_GB`, was a fault in the tiebreak code, fixed since (see Data quality).
- **Look-ahead test.** `tests/test_january_forecast.R` (JFS-01 to JFS-18) runs the study's own functions on made-up seasons, changes the last one's results, and requires every earlier forecast and baseline to stay the same.
- **Rendering.** Every figure comes from the results JSON, the rules JSON, the per-game file, the hand-check file or the short list of typed literals; `Rscript tools/january_forecast_render.R --check` compares.
- **Independent review.** `docs/research/january_forecast_review.md`.
- **Fabrication guard.** Run on a copy of this repo's R files: no violations. This study's files are **not scanned** by it: they write only under `docs/research/`, through the `write_*_atomic` helpers.

## Data quality
- Duplicate games: 0. Missing scores, dates or forecasts among rated games: 0.
- 15 of the 265 playoff forecasts carry a backup-quarterback adjustment, all in the wild-card round. They arise by accident: the depth-chart files carry an extra week, marked regular season, whose number matches the wild-card round, and some of its listings look out of date. The live model can apply one in any round, so these rebuilt forecasts are not exactly what the site would have shown. kailot-harris/NFL_analytics#520 covers why. Exploratory: without any adjustment the playoff Brier score is 0.2231 instead of 0.2227, with 173 correct picks instead of 174.
- **Found in passing.** At the source commit, `nfl_tiebreakers.R` gave Dallas the NFC's top seed in 2014. Seattle, Green Bay and Dallas tied on wins, and Dallas had beaten Seattle but not played Green Bay. The league counts head-to-head among three clubs only if one beat, or lost to, both others. It did not touch this study. It was reported as kailot-harris/NFL_analytics#540 and fixed on `main` by kailot-harris/NFL_analytics#543 after this study ran.

## Findings

### Playoff games against regular-season games
| Comparison | Playoff | Regular | Difference, home-club season blocks | Season blocks | Single-game blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|---|
| Brier, playoff minus regular (primary) | 0.2227 | 0.2208 | 0.0020 (−0.0142 to 0.0193; 736 home-club season blocks) | 0.0020 (−0.0126 to 0.0156; 23 season blocks, optimistic) | 0.0020 (−0.0134 to 0.0185; 6,218 single-game blocks) | 0.0167 | cannot be told apart; too few to judge |
| Log loss, playoff minus regular | 0.6361 | 0.6319 | 0.0042 (−0.0305 to 0.0413; 736 home-club season blocks) | 0.0042 (−0.0269 to 0.0335; 23 season blocks, optimistic) | 0.0042 (−0.0286 to 0.0396; 6,218 single-game blocks) | 0.0359 | cannot be told apart; too few to judge |
| Brier beyond the forecasts' own expectation, playoff minus regular | −0.0069 | 0.0004 | −0.0072 (−0.0228 to 0.0095; 736 home-club season blocks) | −0.0072 (−0.0217 to 0.0069; 23 season blocks, optimistic) | −0.0072 (−0.0223 to 0.0094; 6,218 single-game blocks) | 0.0162 | cannot be told apart; too few to judge |

Every range of all three comparisons contains zero, in every check. The primary difference runs from −0.0001 (without season 2012) to 0.0048 (without season 2016). Without neutral-site games it is 0.0001 (−0.0175 to 0.0169; 735 home-club season blocks). Playoff games fill 187 of the 736 home-club season blocks.

By our own forecasts, playoff match-ups were closer: the average favourite had 61.9%, against 64.1% in the regular season.

### Playoff games against simple baselines
| Comparison | Forecast | Baseline | Difference, home-club season blocks | Season blocks | Single-game blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|---|
| Brier, forecast minus coin flip | 0.2227 | 0.2500 | −0.0273 (−0.0418 to −0.0117; 187 home-club season blocks) | −0.0273 (−0.0401 to −0.0147; 23 season blocks, optimistic) | −0.0273 (−0.0429 to −0.0120; 265 single-game blocks) | 0.0154 | better |
| Brier, forecast minus home record | 0.2227 | 0.2381 | −0.0153 (−0.0269 to −0.0028; 187 home-club season blocks) | −0.0153 (−0.0279 to −0.0031; 23 season blocks, optimistic) | −0.0153 (−0.0278 to −0.0025; 265 single-game blocks) | 0.0126 | cannot be told apart (checks disagree); too few to judge |
| Brier, forecast minus better seed | 0.2227 | 0.2390 | −0.0163 (−0.0304 to −0.0022; 187 home-club season blocks) | −0.0163 (−0.0332 to −0.0005; 23 season blocks, optimistic) | −0.0163 (−0.0308 to −0.0018; 265 single-game blocks) | 0.0164 | cannot be told apart (checks disagree); too few to judge |
| Log loss, forecast minus coin flip | 0.6361 | 0.6931 | −0.0570 (−0.0881 to −0.0237; 187 home-club season blocks) | −0.0570 (−0.0842 to −0.0299; 23 season blocks, optimistic) | −0.0570 (−0.0901 to −0.0241; 265 single-game blocks) | 0.0330 | better |
| Log loss, forecast minus home record | 0.6361 | 0.6692 | −0.0330 (−0.0578 to −0.0062; 187 home-club season blocks) | −0.0330 (−0.0593 to −0.0073; 23 season blocks, optimistic) | −0.0330 (−0.0598 to −0.0057; 265 single-game blocks) | 0.0271 | cannot be told apart (checks disagree); too few to judge |
| Log loss, forecast minus better seed | 0.6361 | 0.6722 | −0.0361 (−0.0659 to −0.0058; 187 home-club season blocks) | −0.0361 (−0.0716 to −0.0024; 23 season blocks, optimistic) | −0.0361 (−0.0670 to −0.0049; 265 single-game blocks) | 0.0346 | cannot be told apart (checks disagree); too few to judge |

Where the checks disagree, the range touches zero in these, for at least one block choice:

- Home record, Brier: without season 2005, without season 2016, without season 2025.
- Home record, log loss: without season 2016.
- Better seed, Brier: without 2020, without season 2003, without season 2004, without season 2005, without season 2006, without season 2007, without season 2008, without season 2010, without season 2013, without season 2015, without season 2016, without season 2018, without season 2020, without season 2022, without season 2025.
- Better seed, log loss: without 2020, without season 2003, without season 2004, without season 2005, without season 2007, without season 2010, without season 2013, without season 2016, without season 2018, without season 2020, without season 2022, without season 2025.

The home-record log loss verdict hangs on one range out of 78, which touches zero by 0.00025. The independent reviewer's run, with other random numbers, had none touching. Other random numbers could change that verdict to "better, by less than the difference that matters". It stands here as the pre-set rule and seed gave it.

### Scores and calibration by group (no verdict)
Ranges use home-club season blocks. A slope of one and an intercept of zero are perfect; a slope above one means forecasts too close to even.

| Figure | Playoff games | Regular-season games |
|---|---|---|
| Games | 265 | 5,953 |
| Brier | 0.2227 (0.2082 to 0.2383) | 0.2208 (0.2164 to 0.2250) |
| Log loss | 0.6361 (0.6051 to 0.6695) | 0.6319 (0.6220 to 0.6413) |
| Correct picks, % | 65.7 (59.9 to 71.6) | 64.3 (63.0 to 65.6) |
| Calibration slope | 1.16 (0.68 to 1.73) | 1.00 (0.91 to 1.09) |
| Calibration intercept | 0.04 (−0.26 to 0.31) | −0.02 (−0.08 to 0.04) |
| Home wins beyond forecast, points | 2.1 (−3.5 to 7.4) | −0.4 (−1.7 to 0.8) |

Differences, playoff minus regular: slope 0.17 (−0.31 to 0.74); intercept 0.06 (−0.24 to 0.35); home wins beyond forecast 2.5 (−3.2 to 8.2) points. The calibration ranges resample all 736 home-club season blocks, of which 187 hold playoff games.

On regular-season games the coin flip scores 0.2500 Brier and 0.6931 log loss, and the home record 0.2463 and 0.6858.

The playoff slope's range is wide enough to hold forecasts that are clearly too bold and forecasts that are clearly too cautious.

Playoff games in five equal groups, by the home side's forecast:

| Group | Games | Mean forecast | Home side won |
|---|---|---|---|
| 1 | 53 | 41.2% | 17 of 53 (32.1%) |
| 2 | 53 | 52.5% | 37 of 53 (69.8%) |
| 3 | 53 | 58.7% | 31 of 53 (58.5%) |
| 4 | 53 | 65.1% | 39 of 53 (73.6%) |
| 5 | 53 | 73.8% | 36 of 53 (67.9%) |

Regular-season games in ten equal groups:

| Group | Games | Mean forecast | Home side won |
|---|---|---|---|
| 1 | 595 | 27.5% | 183 of 595 (30.8%) |
| 2 | 595 | 39.1% | 200 of 595 (33.6%) |
| 3 | 595 | 45.4% | 263 of 595 (44.2%) |
| 4 | 596 | 50.5% | 307 of 596 (51.5%) |
| 5 | 595 | 54.9% | 316 of 595 (53.1%) |
| 6 | 595 | 59.2% | 347 of 595 (58.3%) |
| 7 | 596 | 63.5% | 379 of 596 (63.6%) |
| 8 | 595 | 68.1% | 397 of 595 (66.7%) |
| 9 | 595 | 73.8% | 448 of 595 (75.3%) |
| 10 | 596 | 82.5% | 495 of 596 (83.1%) |

### Each postseason (no verdict)
"Expected" is the Brier score the forecasts would average if their chances were right. A year is 11 or 13 games, so it says very little, and January's result will too.

| Season | Games | Brier | Expected | Correct picks |
|---|---|---|---|---|
| 2003 | 11 | 0.189 | 0.228 | 9 of 11 (81.8%) |
| 2004 | 11 | 0.233 | 0.227 | 7 of 11 (63.6%) |
| 2005 | 11 | 0.194 | 0.242 | 8 of 11 (72.7%) |
| 2006 | 11 | 0.187 | 0.231 | 9 of 11 (81.8%) |
| 2007 | 11 | 0.238 | 0.228 | 6 of 11 (54.5%) |
| 2008 | 11 | 0.262 | 0.243 | 5 of 11 (45.5%) |
| 2009 | 11 | 0.254 | 0.240 | 5 of 11 (45.5%) |
| 2010 | 11 | 0.252 | 0.233 | 8 of 11 (72.7%) |
| 2011 | 11 | 0.253 | 0.216 | 5 of 11 (45.5%) |
| 2012 | 11 | 0.263 | 0.232 | 5 of 11 (45.5%) |
| 2013 | 11 | 0.193 | 0.237 | 9 of 11 (81.8%) |
| 2014 | 11 | 0.208 | 0.222 | 7 of 11 (63.6%) |
| 2015 | 11 | 0.236 | 0.244 | 7 of 11 (63.6%) |
| 2016 | 11 | 0.160 | 0.226 | 10 of 11 (90.9%) |
| 2017 | 11 | 0.229 | 0.220 | 7 of 11 (63.6%) |
| 2018 | 11 | 0.244 | 0.244 | 7 of 11 (63.6%) |
| 2019 | 11 | 0.263 | 0.220 | 7 of 11 (63.6%) |
| 2020 | 13 | 0.209 | 0.228 | 8 of 13 (61.5%) |
| 2021 | 13 | 0.254 | 0.219 | 7 of 13 (53.8%) |
| 2022 | 13 | 0.180 | 0.219 | 10 of 13 (76.9%) |
| 2023 | 13 | 0.207 | 0.235 | 10 of 13 (76.9%) |
| 2024 | 13 | 0.233 | 0.221 | 7 of 13 (53.8%) |
| 2025 | 13 | 0.192 | 0.231 | 11 of 13 (84.6%) |

## What could be shown
The playoff record as a plain count, labelled a backtest: 174 of 265 (65.7%) winners picked. No playoff accuracy score should stand beside a regular-season one as a comparison.

## Limits
- 265 playoff games are few. The rules worked out that about 16,000 would be needed to detect the smallest difference that matters; a season adds 13.
- "Detectable" is half the width of the widest range, not a power calculation.
- "Without 2020" and "without season 2020" are the same check, listed twice in the rules.
- A backtest may flatter the forecast: its constants were set on these seasons, playoff games included.
- The rebuilt forecasts may miss quarterback changes in the playoffs. Rested starters and injuries are not recorded here.
- The verdicts are about accuracy scores. Calibration has ranges but no verdict of its own.

## Recommendation to the owner
1. In January, show playoff forecasts without an accuracy claim borrowed from the regular season. If a record is shown, use the count above and the word backtest.
2. Change nothing in the model for the playoffs. That is the no-change default, not a finding that it suits them.
3. Record the January forecasts in the ledger before each kickoff. The 2026 postseason is the first untouched one, though one year will not settle the question.

The rebuilt forecasts are the same as column `p_A` of the per-game file of kailot-harris/NFL_analytics#517, so the two studies share one set.

## Not checked
- The forecast margins and quarterback shifts were taken from production's code in the second derivation, not built again.
- Who actually started at quarterback in the playoff games was not looked up.
- The hand-check read the study's rows against the same nflverse schedule the study uses, not against a second source.
- The live pipeline, the full R suite and the site tests were not run.
- The study was not run again after `main` was merged in.
- Changes made after the independent review were not reviewed again by that reviewer.

## Reproduce
`Rscript tools/january_forecast_study.R` from the repo root on a clean tree, with `JFS_DATA_DIR` naming the folder that holds the files listed in the rules JSON and `JFS_EXPORT_DIR` naming a scratch folder. Then `python tools/january_forecast_check.py <scratch folder>` and `Rscript tools/january_forecast_render.R`.
