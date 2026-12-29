# Playoff games in the power ratings (kailot-harris/NFL_analytics#517)

Skill: stat-study v1.3. Source commit: `b3dc83deb3bdea49cdd3d06ccc5ad1611469766d`. Rules commit: `047862ed`. Script: `tools/postseason_ratings_study.R`.
Base: `main` at `db3bffe603cdcb10552b3c5ee970ea9ae59c0eab`.
Rules: `docs/research/postseason_ratings_rules.md` and `.json`. No amendments before the run; one correction after it, dated 2026-12-28, on the quarterback adjustment for playoff games. It changes no score or verdict.
Research only: nothing here changes the pipeline, `config.R` or the site.

## Answer
**Cannot tell.** Over 6,218 games, 2003 to 2025, leaving playoff games out of the ratings cannot be told apart from today's rule, which counts them like any other game.

- Average Brier score (squared miss of the win chance; lower is better): 0.22087 with playoff games, 0.22081 without. The difference is −0.00006 (−0.00069 to 0.00055; 736 home-club season blocks).
- The detectable size is about 0.00062: how far the widest range reaches on either side. A true difference of that size would still often be missed. The smallest that matters was set at 0.0005, so this is also too few to judge: a difference that matters, either way, is not ruled out.
- The same verdict holds for regular-season games, playoff games and weeks 1 to 4 of the next season, on both scores.
- By the rules, today's rule stays as the no-change default and the owner's stated choice. That is not a finding for it.

This is a backtest on seasons already seen, with the constants tuned under today's rule.

## Question
Do our power ratings make better pre-game win chances when last season's and this season's playoff games are part of the ratings, or when the ratings use regular-season games only?

- Unit: one game. Population: Completed NFL games with a decided winner, seasons 2003 to 2025, regular season and postseason, that the walk-forward table can rate. Ties are not scored, as production grading does; they still update ratings. The 2026 season is neither fitted nor scored.
- Primary comparison: mean Brier score, B minus A, over all scored games. Below zero means regular season only scores better.
- Secondary: all_logloss: log loss, B minus A, all scored games; regular_brier: Brier, B minus A, regular-season games; regular_logloss: log loss, B minus A, regular-season games; postseason_brier: Brier, B minus A, postseason games; postseason_logloss: log loss, B minus A, postseason games; weeks_1_4_brier: Brier, B minus A, regular-season weeks 1 to 4; weeks_1_4_logloss: log loss, B minus A, regular-season weeks 1 to 4.
- Smallest difference that matters: Brier 0.0005 for all games and the regular season, 0.002 for the postseason and weeks 1 to 4; log loss 0.0012 and 0.005. 0.0005 for all games is the size the study of issue 498 set, below which nobody reading the site would notice. Weeks 1 to 4 are about a quarter of the games, so 0.002 there is the same total. Postseason games use 0.002, as issue 498 did for its small group. Log loss moves about 2.4 times as far as Brier in this model (sigma change: 0.00107 against 0.00044), so its sizes are 2.4 times larger, rounded.
- Blocks: the home club's season, the season, and the carry-over year (week 5 of one season to week 4 of the next). Checks: all games in the set; without 2020; each season left out in turn.
- Rehearsal: synthetic games in tests only; no real season is scored before the study run.

| Name | Playoff games are |
|---|---|
| A | today's rule and the baseline: every completed game, playoff games included, feeds Elo, the efficiency window, games played, the prior-season rating and the ridge training rows |
| B | regular season only in every rating input |
| C1 | playoff games left out of Elo updates only |
| C2 | playoff games left out of the efficiency window, games played and prior-season rating only |
| C3 | playoff games left out of the ridge training rows only |
| D1 | playoff games at weight 1/3 in every input |
| D2 | playoff games at weight 2/3 in every input |

## Data
- Schedules, team efficiency per game and depth charts from nflverse, read from existing local copies: the 27 files listed with size and md5 in the rules JSON. The script stops if one is missing or different. Nothing was downloaded, and no Pro Football Reference data was used.
- 6,232 completed games could be rated, 2003 to 2025. 14 were ties, which update ratings but are not scored, as in production grading. That leaves 6,218: 5,953 regular season (1,429 in weeks 1 to 4) and 265 postseason. These are the counts written in the rules beforehand.
- The ratings start with 2002, so 276 playoff games of 2002 to 2025 are at stake.
- 2026 is neither fitted nor scored. Its games reach the study only through the average number of plays per game, one scale for every variant.
- Clubs that moved are followed under today's code (OAK as LV, SD as LAC, STL as LA) in the efficiency ratings. Elo starts such a club afresh under its new code, as production does.

## Method
- The forecast is the production blend: half ridge model, half Elo, with the backup-quarterback adjustment. The ridge half is trained on earlier seasons only; Elo and the efficiency ratings use earlier games only.
- A weight for playoff games multiplies the Elo change after the game, blends the four-game efficiency window with a regular-season-only window, counts in games played, and weights the game's row in the ridge fit. Regular season only is weight 0; today's rule is weight 1.
- No constant was re-tuned: every one is the one in use, for every variant. The ridge coefficients and penalty are refitted for each season and variant, as in production.
- For 2003, the first scored season, there are no earlier seasons to train the ridge half on, so production's simpler formula stands in for it. Two in-between weights and three single routes were tried; none was picked by its score.
- Ranges are from 2,000 resamples of whole blocks, seed 517: 95% for the primary and secondary comparisons, 99% for the exploratory ones. A range end that rounds to zero at 5 decimals counts as touching zero. Under thirty blocks a range is labelled optimistic.
- No holdout stage: the production constants were set on seasons through 2025 with playoff games in the ratings, so no season is untouched, and today's rule was tuned on the games it is scored on here.

## Verification
- **Baseline check, before any score.** The study's own code at weight 1 gives production's forecasts from the unmodified functions, game by game (largest gap in the win chance 0, 6,232 games). It also matches the published forecasts of kailot-harris/NFL_analytics#498 for all 5,947 games of 2003 to 2024 to the six decimals of that file. For 2025 they differ by up to 5.1 percentage points, as expected: that study had no quarterback record for 2025.
- **Second derivation.** `tools/postseason_ratings_check.py` rebuilds the regular-season-only ratings from scores and per-game efficiency, refits the ridge half in closed form, and works out the scores, differences, ranges, verdicts and decision again. It shares no function with the R code except the file reader. It takes three things from the study: the ridge penalty for each season, the quarterback shift, and today's-rule forecasts (which the baseline check covers). Result: every figure agrees. The rebuilt ratings match to rounding, the ridge margins within 0.024 points and the win chances within 0.036 percentage points; both range tolerances were set before the run. A planted wrong result makes the script fail.
- **Look-ahead test.** `tests/test_postseason_ratings.R` calls the study's own functions on made-up seasons, changes every result of the last one, and requires every variant's earlier forecasts to stay the same. It also changes playoff results: the regular-season-only forecasts must not move and all others must.
- **Regular season only against production.** The same test runs production's own code on a made-up league with its playoff games deleted, and gets the same forecasts as weight 0.
- **Hand-check.** None. There is no event list to read; the checks above are automated.
- **Rendering.** Every figure here comes from the results JSON, the per-game file or the short list of typed literals, each with its reason; `Rscript tools/postseason_ratings_render.R --check` compares.
- **Independent review.** `docs/research/postseason_ratings_review.md`.
- **Fabrication guard.** Run on a copy of this repo's R files: no violations. It scanned 72 files and none of this study's, so the study's files are **not scanned**. They are out of its scope: they write only under `docs/research/`, through the `write_*_atomic` helpers, and name no published path.

## Data quality
- Duplicate game ids: 0. Missing game type: 0. Missing date: 0.
- Team efficiency rows: 12,998; duplicates 0, missing values 0, completed games without exactly two rows 0.
- A starting quarterback was on record for 5,937 of 5,967 (99.5%) home sides and 5,935 of 5,967 (99.5%) away sides in the regular season. The adjustment changed 1,458 regular-season forecasts.
- **The rules were wrong on one point.** They say no playoff game gets a backup-quarterback adjustment. In fact 15 of 265 did, all in the wild-card round. In most seasons the depth charts carry one extra week, labelled regular season, whose number is the wild-card round's. The adjustment is the same in every variant and is also in the issue 498 forecasts, so the comparison stays like for like and nothing was run again; the rules now carry a dated correction. With it taken out of those games, the postseason Brier difference is 0.00264 instead of 0.00265; the all-games one is −0.00006 either way (exploratory, worked out after the result was seen). The adjustment follows who the depth chart lists first, which is not always who played.

## Findings
Each difference is regular season only minus today's rule; below zero, regular season only scores better.

| Comparison | Games | Today's rule | Regular season only | Difference, home-club season blocks | Difference, season blocks | Difference, carry-over year blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|---|---|
| all_brier (primary) | 6,218 | 0.22087 | 0.22081 | −0.00006 (−0.00069 to 0.00055; 736 home-club season blocks) | −0.00006 (−0.00065 to 0.00053; 23 season blocks, optimistic) | −0.00006 (−0.00056 to 0.00042; 24 carry-over year blocks, optimistic) | 0.00062 | cannot be told apart; too few to judge |
| regular_brier | 5,953 | 0.22079 | 0.22061 | −0.00018 (−0.00079 to 0.00039; 736 home-club season blocks) | −0.00018 (−0.00073 to 0.00032; 23 season blocks, optimistic) | −0.00018 (−0.00065 to 0.00023; 24 carry-over year blocks, optimistic) | 0.00059 | cannot be told apart; too few to judge |
| postseason_brier | 265 | 0.22274 | 0.22539 | 0.00265 (−0.00284 to 0.00813; 187 home-club season blocks) | 0.00265 (−0.00310 to 0.00882; 23 season blocks, optimistic) | 0.00265 (−0.00310 to 0.00882; 23 carry-over year blocks, optimistic) | 0.00596 | cannot be told apart; too few to judge |
| weeks_1_4_brier | 1,429 | 0.22962 | 0.22967 | 0.00005 (−0.00173 to 0.00190; 735 home-club season blocks) | 0.00005 (−0.00129 to 0.00136; 23 season blocks, optimistic) | 0.00005 (−0.00129 to 0.00136; 23 carry-over year blocks, optimistic) | 0.00182 | cannot be told apart |
| all_logloss | 6,218 | 0.63211 | 0.63200 | −0.00011 (−0.00170 to 0.00141; 736 home-club season blocks) | −0.00011 (−0.00140 to 0.00120; 23 season blocks, optimistic) | −0.00011 (−0.00122 to 0.00092; 24 carry-over year blocks, optimistic) | 0.00155 | cannot be told apart; too few to judge |
| regular_logloss | 5,953 | 0.63193 | 0.63155 | −0.00038 (−0.00191 to 0.00109; 736 home-club season blocks) | −0.00038 (−0.00162 to 0.00072; 23 season blocks, optimistic) | −0.00038 (−0.00140 to 0.00052; 24 carry-over year blocks, optimistic) | 0.00150 | cannot be told apart; too few to judge |
| postseason_logloss | 265 | 0.63615 | 0.64207 | 0.00592 (−0.00616 to 0.01799; 187 home-club season blocks) | 0.00592 (−0.00667 to 0.01951; 23 season blocks, optimistic) | 0.00592 (−0.00667 to 0.01951; 23 carry-over year blocks, optimistic) | 0.01309 | cannot be told apart; too few to judge |
| weeks_1_4_logloss | 1,429 | 0.65174 | 0.65194 | 0.00020 (−0.00413 to 0.00459; 735 home-club season blocks) | 0.00020 (−0.00262 to 0.00302; 23 season blocks, optimistic) | 0.00020 (−0.00262 to 0.00302; 23 carry-over year blocks, optimistic) | 0.00436 | cannot be told apart |

For the postseason and weeks 1 to 4 the season and carry-over year blocks are the same blocks. Names ending in `_brier` and `_logloss` are the two scores: squared miss and log loss.

"Too few to judge" marks a group whose detectable size is above the smallest difference that matters.

Every range of every comparison contains or touches zero: all games, without 2020, and with each season left out in turn, for all three block choices. Across those checks the all-games Brier difference runs from −0.00020 (without season 2007) to 0.00006 (without season 2003). Its sign is not stable: leaving out any one of 5 seasons (2003, 2010, 2013, 2015, 2022) turns it positive. Its range ends reach −0.00086 and 0.00067, beyond the smallest difference that matters, so the study does not show that the two rules score within 0.0005 of each other.

The largest single move is 2003_01_TB_PHI, from 23.3% to 60.6% for the home side. In 2003 the simpler formula stands in for the ridge half, and in week 1 it rests on the last four games of the season before. For Tampa Bay three of those were playoff wins, and for Philadelphia two were playoff games. The Elo half moved the same way.

### Calibration and correct picks (no verdict)
A slope of 1 and an intercept of 0 are perfect.

| Games | Today's rule: slope, intercept | Regular season only: slope, intercept | Today's rule: correct picks | Regular season only: correct picks | Mean move in the win chance, points | Largest move, points | Picks that change side |
|---|---|---|---|---|---|---|---|
| all | 1.001, −0.014 | 0.986, −0.010 | 4,002 of 6,218 (64.4%) | 3,991 of 6,218 (64.2%) | 1.40 | 37.3 | 159 |
| regular | 0.996, −0.018 | 0.988, −0.012 | 3,828 of 5,953 (64.3%) | 3,820 of 5,953 (64.2%) | 1.33 | 37.3 | 146 |
| postseason | 1.162, 0.042 | 0.909, 0.063 | 174 of 265 (65.7%) | 171 of 265 (64.5%) | 3.00 | 20.6 | 13 |
| weeks_1_4 | 0.926, −0.009 | 0.916, −0.001 | 884 of 1,429 (61.9%) | 880 of 1,429 (61.6%) | 2.36 | 37.3 | 76 |

Ten equal groups by forecast, all games: mean forecast home win chance against how often the home side won.

| Group | Games | Today's rule: forecast | Home side won | Regular season only: forecast | Home side won |
|---|---|---|---|---|---|
| 1 | 621 | 27.7% | 191 (30.8%) | 27.4% | 188 (30.3%) |
| 2 | 622 | 39.4% | 215 (34.6%) | 39.2% | 220 (35.4%) |
| 3 | 622 | 45.7% | 269 (43.2%) | 45.4% | 286 (46.0%) |
| 4 | 622 | 50.7% | 327 (52.6%) | 50.5% | 302 (48.6%) |
| 5 | 622 | 55.1% | 336 (54.0%) | 55.0% | 336 (54.0%) |
| 6 | 621 | 59.3% | 363 (58.5%) | 59.3% | 364 (58.6%) |
| 7 | 622 | 63.5% | 398 (64.0%) | 63.5% | 394 (63.3%) |
| 8 | 622 | 68.0% | 414 (66.6%) | 68.2% | 415 (66.7%) |
| 9 | 622 | 73.6% | 464 (74.6%) | 73.7% | 476 (76.5%) |
| 10 | 622 | 82.4% | 518 (83.3%) | 82.7% | 514 (82.6%) |

### Exploratory
None of the figures in this section is a finding. The rules allow them to prompt a new study at most.

Difference from today's rule, 99% ranges, home-club season blocks:

| Variant | Playoff games are | All games, Brier | Regular season, Brier | Postseason, Brier | Weeks 1 to 4, Brier | All games, log loss | Verdict |
|---|---|---|---|---|---|---|---|
| C1 | left out of Elo updates only | 0.00000 (−0.00033 to 0.00029) | 0.00002 (−0.00029 to 0.00029) | −0.00042 (−0.00317 to 0.00227) | 0.00023 (−0.00060 to 0.00104) | −0.00002 (−0.00074 to 0.00065) | exploratory |
| C2 | left out of the efficiency window, games played and prior-season rating only | −0.00014 (−0.00079 to 0.00047) | −0.00025 (−0.00085 to 0.00036) | 0.00234 (−0.00311 to 0.00766) | −0.00037 (−0.00229 to 0.00156) | −0.00031 (−0.00207 to 0.00126) | exploratory |
| C3 | left out of the ridge training rows only | −0.00005 (−0.00014 to 0.00005) | −0.00005 (−0.00014 to 0.00004) | 0.00004 (−0.00075 to 0.00087) | −0.00012 (−0.00027 to 0.00003) | −0.00009 (−0.00033 to 0.00015) | exploratory |
| D1 | at weight 1/3 in every input | −0.00011 (−0.00066 to 0.00041) | −0.00017 (−0.00070 to 0.00034) | 0.00137 (−0.00338 to 0.00637) | −0.00016 (−0.00186 to 0.00146) | −0.00025 (−0.00172 to 0.00110) | exploratory |
| D2 | at weight 2/3 in every input | −0.00010 (−0.00037 to 0.00017) | −0.00013 (−0.00039 to 0.00013) | 0.00052 (−0.00189 to 0.00298) | −0.00023 (−0.00109 to 0.00058) | −0.00024 (−0.00098 to 0.00044) | exploratory |

Season and carry-over year blocks, and the remaining log loss rows, are in the results JSON.

Fold seeds. The ridge fit splits its training rows at random, and dropping rows changes the split. With seeds 518 to 522 for both rules the all-games Brier difference is −0.00003, −0.00004, −0.00005, −0.00004, −0.00006, against −0.00006 with production's seed.

## What could be shown
Nothing. This is a choice about how ratings are built, not a figure for the site.

## Limits
- **Most playoff forecasts have no backup-quarterback adjustment.** 250 of the 265 playoff games get none, in any variant, while the live model can apply one. In 44 of the 265 at least one club's last depth chart on record listed a backup as starter, and 29 of those had no adjustment: a rough count from depth-chart listings, which can name the backup of a rested starter. It is not a count of games a backup started.
- Today's rule was tuned with playoff games in the ratings and the other variants were not given their own constants. That may favour today's rule; the size and direction cannot be measured here.
- Every season had been seen before, so this is a backtest. The first untouched games are the 2026 postseason and the 2027 season.
- 265 playoff games are few: the detectable postseason Brier difference is 0.0060, against 0.002 that would matter.
- "Detectable" is half the width of the widest range, not a power calculation.
- One way of weighting a playoff game was tested. Weights above 1, or a different window, were not.

## Recommendation to the owner
1. Keep today's rule: playoff games count in the ratings. This is the no-change default, not a finding for it. The range of weights that fits the data is all four tried: 0, 1/3, 2/3 and 1.
2. Do not run more weights on these seasons. They have been seen, and 265 playoff games cannot separate the choices.
3. If the question still matters, write rules now for scoring both ways on games not yet played, starting with the 2026 postseason. One season adds 13 playoff games, against 265 here, which were too few, so we expect an answer to take many years.

## Not checked
- The ridge penalty, chosen by random splits, was taken from the study in the second derivation, not chosen again.
- The quarterback starter table was not rebuilt on a second path, and whether production should ignore the extra depth-chart week was not looked into.
- No game was read by hand (automated check).
- Who actually started the playoff games with an adjustment was not checked; some listings look out of date.
- The changes made to this write-up after the independent review were not reviewed again by that reviewer.
- The live pipeline was not run, and the full R and site test suites were not run.
- `tools/model_backtest_harness.R` was not run: it rewrites published files.

## Reproduce
`Rscript tools/postseason_ratings_study.R` from the repo root on a clean tree, with `PSR_DATA_DIR` naming the folder that holds the files listed in the rules JSON and, for the second derivation, `PSR_EXPORT_DIR` naming a scratch folder. Then `python tools/postseason_ratings_check.py <scratch folder>` and `Rscript tools/postseason_ratings_render.R`.
