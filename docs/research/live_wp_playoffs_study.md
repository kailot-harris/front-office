# The live win chance on playoff games (kailot-harris/NFL_analytics#516)

Skill: stat-study v1.3. Source commit: `2890f1c573ed69d5b8720b913337114330e844c5`. Rules commit: `9ae2497f39a8b43b18d8ca6ef69278411d655cb1`. Script: `tools/live_wp_playoffs_study.R`.
Base: `main` at `4cb2254dfe2b85e45b0f96ea703c4d284e907831`.
Rules: `docs/research/live_wp_playoffs_rules.md` and `.json`, with four amendments (listed in the `.md` only). The first came before any playoff score was seen and lets the code run on early seasons. The other three came after the results: the second changed only the checking script, the third and fourth record wording, labelling and rendering changes.
Research only: nothing here changes the site, the shipped model file or the pipeline.

## Answer
**Yes.** By the pass mark set beforehand, the live win chance can be shown on playoff games, up to the end of the fourth quarter, without the "regular-season games only" note. Overtime was not studied.

| What was asked | Result, with 95% range | Detectable | Verdict |
|---|---|---|---|
| Live model minus baseline on playoff plays, log loss (primary) | −0.0533 (−0.0803 to −0.0273; 146 home-club season blocks) | 0.0276 | better |
| The same difference, playoffs minus regular season | −0.0082 (−0.0350 to 0.0182; 576 home-club season blocks) | 0.0282 | cannot be told apart; too few to judge |
| Brier beyond the model's own expectation, playoffs minus regular season | 0.0048 (−0.0131 to 0.0224; 576 home-club season blocks) | 0.0185 | cannot be told apart; too few to judge |
| Live model minus baseline on playoff plays, Brier | −0.0094 (−0.0129 to −0.0059; 146 home-club season blocks) | 0.0035 | better |

- **Primary result.** On 210 past playoff games (30,777 plays, 2008 to 2025) the live model was better than a simple score-and-clock model. Log loss, which punishes confident misses harder and is lower for better forecasts, was 0.477 against 0.531.
- **Compared with the regular season.** The size of that advantage cannot be told apart from its size on 4,673 regular-season games. This is not proof that the two are equal: a change smaller than about 0.028 would not show.
- **What the yes rests on.** The model had to keep at least half of its advantage. The range allows a loss of up to 0.019, under the limit of 0.025 but not far under. Without the 19 playoff and 66 regular-season games at neutral sites, a check the pass mark does not count, the range reaches 0.027, just past the limit, and the estimate itself moves from −0.0082 to 0.0039. Both ends come from single-game blocks, the furthest of the three block choices; with home-club season blocks they are 0.018 and 0.026. 18 of those 19 playoff games are Super Bowls. The first comparison stays "better" without them.
- **Where the advantage comes from.** The 18 playoff games that went to overtime supply −0.0265 of the −0.0533. Over the other 192 games the difference is −0.0293 (no verdict).
- **Backtest.** The model was refitted for each season on earlier regular seasons, and the pre-game margins are rebuilt forecasts. None of these chances was shown to anyone during those games.

### Pass mark
| Condition, set before any score | Found | Met |
|---|---|---|
| None of the first three comparisons in the table above reads "worse" | 0 of 3 do | yes |
| The live model is "better" than the baseline on playoff plays | "better" | yes |
| It kept at least half of its advantage: the range of the change ends below 0.025 for every block choice, all games in | highest end 0.0189 | yes |
| Its calibration error on playoff plays is no higher than the baseline's | 0.025 against 0.052 | yes |
| On 2018 to 2025 alone (100 games) the advantage is below zero and the change below 0.025 | −0.0486 and −0.0022 | yes |

The last two conditions compare single figures, as the rules set them; neither carries a range.

## Question
Does our live win chance work on playoff games, up to the end of the fourth quarter, well enough to drop the note that says it was built on regular-season games only?

- Unit: game (a play is a row, never an independent observation). Population: NFL games with a winner, scored seasons 2008 to 2025, regular season and postseason, plays in quarters 1 to 4. Overtime is out of scope. 2026 is neither fitted nor scored.
- Primary comparison: playoff regulation plays: mean log loss of the live model minus mean log loss of the score-and-clock baseline, per play. Below zero means the live model was more accurate.
- Secondary: the change in that advantage from the regular season to the playoffs; the Brier score (squared miss) beyond what the model's own chances expect, playoffs minus regular season; and the primary in Brier score.
- Smallest difference that matters: 0.005 log loss, 0.002 Brier: the sizes issues 498, 517 and 535 used, kept so the studies can be read together; not chosen for what 210 games can detect.
- Blocks: the home club's season, the season and the single game. Checks: all games; without 2020; without neutral-site games; each season left out in turn.
- The rehearsal used made-up data only.
- Settings tried: one: the shipped specification. Four comparisons are tested at 95% with no correction; the answer rests on the pass mark above.

## Data
- nflverse play-by-play, from an existing local copy, and the pre-game margins of the issue 535 study: the 25 files listed with size and md5 in the rules JSON. The script stops if one is missing or different. Nothing was downloaded, and no Pro Football Reference figure is used.
- Playoff games: 84 wild-card, 72 divisional, 36 conference championship games and 18 Super Bowls. 19 were at neutral sites.
- Quarters one to four only. 18 of the 210 went on to overtime and keep their first four quarters.
- The 14 ties of 2008 to 2025 are left out. 2026 is neither fitted nor scored.
- Clubs that moved keep one identity, through the club codes the pre-game file carries. The 2020 season, played mostly without crowds, stays in, with a check that leaves it out.

## Method
- **Live model.** The shipped specification, a logistic model with timeouts and an expected-points table, built with the repo's own `lw_*` functions. For each scored season it is fitted on the regular seasons from 2003 to the year before: 189,327 plays for 2008, 844,015 for 2025. No playoff play is ever trained on.
- **The shipped coefficients are not scored.** They were fitted on 2002 to 2025, so they have seen those seasons. On the same playoff plays the shipped file's chances differ from the refitted ones by 0.7 percentage points on average and 11.1 at most.
- **Baseline:** the bake-off's score-and-clock model, lw_old_wp(), sigma 12.6, same pre-game margin, nothing fitted.
- **Pre-game margin.** `margin_forecast` from `docs/research/january_forecast_study_games.csv`: a **backtest**, production's pre-game model replayed from earlier games only. Training, both groups and both models use it.
- **One coefficient set to zero.** In the fits for 2008 to 2012 every training play in overtime was tied, so the overtime lead term had nothing to learn from. It is zero on every regulation play, so no scored chance depends on it (Amendment 1).
- **Ranges.** 95%, from 2,000 resamples of whole blocks, both groups together, seed 516. Under thirty blocks a range is labelled optimistic. Verdict words follow section 11 of the skill and need every block choice and check to agree.
- **No untouched season.** The model family was picked on the 2018 to 2025 regular seasons, and production's constants were set on seasons through 2025. There is no holdout. No live-model score on a playoff play existed before this study.

## Verification
- **Same model as the bake-off.** Before any playoff score, the same code scored the bake-off's regular-season plays for 2018 to 2025. Each season had to be within 0.005 log loss of the published figure. The largest gap is 0.0032.
- **Second derivation.** `tools/live_wp_playoffs_check.py` works out the play list, features, fits, baseline, scores, differences, ranges, verdict words and answer again, in Python with its own solver and random numbers. It shares no function with the R code except the file reader. It takes from the study the exported raw rows, the pre-game margins and the expected-points tables. All 1,397 comparisons agree: scores to 0.00001, range ends to 12% of the range's width, both limits set in the rules (the largest range-end gap was 7.7%). With one swapped winner and one season of turned-round scores planted, 759 fail.
- **A fault in that check.** Its first run stopped on the 2013 fit, before it had compared anything. In the 2012 season whoever led in overtime won, on every training play, so one weight has no finite answer. Its stopping rule was changed after the study's results had been seen (Amendment 2). The study's code and results were not changed.
- **Planted wrong club.** With the live chance given to the wrong club in 42 of the 210 playoff games, the answer is "no", as it should be.
- **Automated check of single plays; no hand check was made.** 30 playoff and 30 regular-season plays, drawn at random, were compared field by field with the raw rows by a script that the study's author (an agent) ran: 0 of 60 wrong (`live_wp_playoffs_handcheck.csv`; the name is the skill's, the content is an automated check). The rules planned a hand check. A second automated check, of all 210 playoff winners against the schedule's scores, is part of the second derivation and found none wrong.
- **Look-ahead test.** `tests/test_live_wp_playoffs_lookahead.R` (LWP-01 to LWP-21) runs the study's own fold function on made-up seasons, changes the last season's results, and requires every chance to stay the same. With the guard off and the scored season let into training, it fails, as it should.
- **Rendering.** Every figure in this page and in the pull request text (`live_wp_playoffs_pr_body.md`) comes from the results JSON, the rules JSON, the single-play check file or the short list of typed literals; `Rscript tools/live_wp_playoffs_render.R --check` compares both. It was seen to fail on a changed figure in each page and on a number typed into a template.
- **Independent review.** `docs/research/live_wp_playoffs_review.md`.
- **Fabrication guard: pass, 0 violations.** It scanned 74 files, among them `tools/live_wp_playoffs_study.R`. `R/live_wp_playoffs.R`, the render script, the test and the Python check are **not scanned** by it.
  - History: the first run gave 2 hits, both on the seeded random draw of the 60 single plays in `tools/live_wp_playoffs_study.R`. The draw picks which plays to compare and feeds no figure. After the study was finished the owner approved an entry for it in the guard's list of reviewed exceptions (kailot-harris/front-office#544, merged). The study script was not changed.

## Data quality
- Duplicate plays: 0. Plays dropped for a missing field: 0, after the bake-off's own play filter.
- 13 of the 210 playoff margins carry a backup-quarterback adjustment that arose by accident (see the issue 535 study). Exploratory: without it the playoff log loss is 0.4772 for the live model and 0.5305 for the baseline, against 0.4773 and 0.5306 with it.
- 41 regular-season plays and no playoff play were snapped with zero on the clock. They carry 0.03% of the baseline's regular-season log loss.

## Findings

### The four comparisons
| Comparison | Home-club season blocks | Season blocks | Single-game blocks | Detectable | Verdict |
|---|---|---|---|---|---|
| Live model minus baseline on playoff plays, log loss (primary) | −0.0533 (−0.0803 to −0.0273; 146 home-club season blocks) | −0.0533 (−0.0772 to −0.0327; 18 season blocks, optimistic) | −0.0533 (−0.0823 to −0.0272; 210 single-game blocks) | 0.0276 | better |
| The same difference, playoffs minus regular season | −0.0082 (−0.0350 to 0.0182; 576 home-club season blocks) | −0.0082 (−0.0311 to 0.0123; 18 season blocks, optimistic) | −0.0082 (−0.0375 to 0.0189; 4,883 single-game blocks) | 0.0282 | cannot be told apart; too few to judge |
| Brier beyond the model's own expectation, playoffs minus regular season | 0.0048 (−0.0131 to 0.0224; 576 home-club season blocks) | 0.0048 (−0.0075 to 0.0183; 18 season blocks, optimistic) | 0.0048 (−0.0135 to 0.0236; 4,883 single-game blocks) | 0.0185 | cannot be told apart; too few to judge |
| Live model minus baseline on playoff plays, Brier | −0.0094 (−0.0129 to −0.0059; 146 home-club season blocks) | −0.0094 (−0.0127 to −0.0066; 18 season blocks, optimistic) | −0.0094 (−0.0127 to −0.0060; 210 single-game blocks) | 0.0035 | better |

Across every block choice and check:

| Comparison | Lowest end | Highest end | Ranges that hold zero |
|---|---|---|---|
| Live model minus baseline on playoff plays, log loss (primary) | −0.0881 | −0.0192 | 0 of 63 |
| The same difference, playoffs minus regular season | −0.0443 | 0.0271 | 63 of 63 |
| Brier beyond the model's own expectation, playoffs minus regular season | −0.0170 | 0.0273 | 63 of 63 |
| Live model minus baseline on playoff plays, Brier | −0.0137 | −0.0046 | 0 of 63 |

**A check that the pass mark does not count.** The kept-half condition was set on all games. In 2 of the 60 leave-out ranges the end is past 0.025: without neutral-site games (home-club season blocks, −0.0201 to 0.0265); without neutral-site games (single-game blocks, −0.0204 to 0.0271).

### Scores by group (no verdict)
Calibration error is the average gap between the chance shown and how often the home club won, over ten equal groups of plays.

| Group | Games | Plays | Live, log loss | Baseline, log loss | Difference | Calibration error, live / baseline |
|---|---|---|---|---|---|---|
| Playoffs | 210 | 30,777 | 0.4773 | 0.5306 | −0.0533 | 0.025 / 0.052 |
| Regular season | 4,673 | 689,131 | 0.4569 | 0.5020 | −0.0451 | 0.007 / 0.036 |
| Playoffs, quarter 1 | 210 | 6,977 | 0.6177 | 0.6260 | −0.0083 | 0.046 / 0.056 |
| Playoffs, quarter 2 | 210 | 8,371 | 0.5603 | 0.5961 | −0.0358 | 0.037 / 0.071 |
| Playoffs, quarter 3 | 210 | 7,036 | 0.4616 | 0.5184 | −0.0568 | 0.038 / 0.069 |
| Playoffs, quarter 4 | 210 | 8,393 | 0.2909 | 0.3962 | −0.1053 | 0.028 / 0.060 |
| Conference championship | 36 | 5,270 | 0.5438 | 0.6113 | −0.0675 | 0.098 / 0.130 |
| Divisional | 72 | 10,548 | 0.4195 | 0.4391 | −0.0196 | 0.041 / 0.056 |
| Super Bowl | 18 | 2,650 | 0.6051 | 0.7900 | −0.1849 | 0.149 / 0.189 |
| Wild card | 84 | 12,309 | 0.4709 | 0.5186 | −0.0478 | 0.047 / 0.062 |
| Playoffs, went to overtime | 18 | 2,647 | 0.9873 | 1.2954 | −0.3082 | 0.290 / 0.345 |
| Playoffs, decided in regulation | 192 | 28,130 | 0.4293 | 0.4587 | −0.0293 | 0.028 / 0.030 |

- Calibration error of the live model is 0.025 on playoff plays and 0.007 in the regular season. A sample this small gives a figure of this size by chance: the reviewer scored random sets of regular-season games of the same number, and the middle set came out no lower. The two figures do not show that the model is less exact in the playoffs.
- Games that went to overtime are close by nature, and which games those are is known only afterwards. No conclusion follows from those rows. But a large part of the overall advantage comes from them: those 18 games supply −0.0265 of the −0.0533, and the other 192 games supply the rest.

### Neutral sites and the Super Bowl (no verdict)
At a neutral site only the pre-game margin leaves out the home advantage. The live model itself has no term for a neutral site: its constant (the intercept) and its weights are fitted on all regular-season games together, nearly all played at a club's home, and are used unchanged. Whether that constant is right for neutral sites was not tested.

**What this means for the last playoff game: the yes is weakest there.** Super Bowls have the highest calibration error of any round: the live model's chance and how often the listed home club won were 0.149 apart on average, about 15 percentage points, against 0.189 for the baseline. That is only 18 games, too few to tell a fault in the model from chance. The overall yes includes these games, but it is not evidence that the chance shown in a Super Bowl is accurate.

### Is a shown chance about right? (no verdict)
Playoff plays in ten equal groups, by the live model's chance for the home club. Many plays in a group come from the same games, so these shares are rough. In the lowest two groups the home club won more often than the chance shown; those groups hold 74 and 108 games, partly the same ones, and no conclusion follows.

| Group | Plays | Games | Average chance shown | Home club won |
|---|---|---|---|---|
| 1 | 3,077 | 74 | 5.5% | 12.0% |
| 2 | 3,078 | 108 | 22.7% | 28.4% |
| 3 | 3,078 | 139 | 37.9% | 36.7% |
| 4 | 3,077 | 163 | 49.3% | 50.7% |
| 5 | 3,078 | 178 | 59.0% | 61.3% |
| 6 | 3,078 | 175 | 68.1% | 66.1% |
| 7 | 3,077 | 165 | 76.4% | 76.7% |
| 8 | 3,078 | 147 | 85.3% | 89.0% |
| 9 | 3,078 | 123 | 94.0% | 92.9% |
| 10 | 3,078 | 99 | 99.2% | 99.6% |

### Each postseason (no verdict)
| Season | Games | Plays | Live, log loss | Baseline, log loss | Difference | Calibration error, live / baseline |
|---|---|---|---|---|---|---|
| 2008 | 11 | 1,612 | 0.4330 | 0.4490 | −0.0161 | 0.082 / 0.086 |
| 2009 | 11 | 1,592 | 0.4244 | 0.4316 | −0.0072 | 0.096 / 0.137 |
| 2010 | 11 | 1,593 | 0.4426 | 0.4662 | −0.0237 | 0.085 / 0.115 |
| 2011 | 11 | 1,660 | 0.4848 | 0.5065 | −0.0217 | 0.109 / 0.122 |
| 2012 | 11 | 1,646 | 0.5979 | 0.6640 | −0.0661 | 0.163 / 0.144 |
| 2013 | 11 | 1,590 | 0.4687 | 0.5271 | −0.0584 | 0.102 / 0.124 |
| 2014 | 11 | 1,631 | 0.6480 | 0.8163 | −0.1682 | 0.160 / 0.216 |
| 2015 | 11 | 1,672 | 0.4128 | 0.4103 | 0.0025 | 0.076 / 0.061 |
| 2016 | 11 | 1,620 | 0.3965 | 0.5499 | −0.1534 | 0.117 / 0.118 |
| 2017 | 11 | 1,657 | 0.5100 | 0.5736 | −0.0636 | 0.133 / 0.126 |
| 2018 | 11 | 1,655 | 0.4842 | 0.5616 | −0.0774 | 0.126 / 0.131 |
| 2019 | 11 | 1,567 | 0.5930 | 0.6443 | −0.0513 | 0.128 / 0.178 |
| 2020 | 13 | 1,921 | 0.3279 | 0.3183 | 0.0096 | 0.101 / 0.053 |
| 2021 | 13 | 1,873 | 0.5354 | 0.6083 | −0.0728 | 0.111 / 0.131 |
| 2022 | 13 | 1,900 | 0.4674 | 0.5485 | −0.0811 | 0.113 / 0.097 |
| 2023 | 13 | 1,865 | 0.4672 | 0.5121 | −0.0449 | 0.161 / 0.162 |
| 2024 | 13 | 1,832 | 0.3820 | 0.3726 | 0.0093 | 0.109 / 0.115 |
| 2025 | 13 | 1,891 | 0.5396 | 0.6228 | −0.0832 | 0.140 / 0.156 |

The live model had a higher log loss than the baseline in 3 of the 18 postseasons. One postseason is 11 or 13 games, so January alone will say little. Scores differ widely between them.

### Bake-off match
| Season | Here | Published | Gap |
|---|---|---|---|
| 2018 | 0.4407 | 0.4389 | 0.0018 |
| 2019 | 0.4242 | 0.4244 | −0.0002 |
| 2020 | 0.4505 | 0.4519 | −0.0014 |
| 2021 | 0.4433 | 0.4424 | 0.0009 |
| 2022 | 0.5424 | 0.5407 | 0.0017 |
| 2023 | 0.4700 | 0.4720 | −0.0020 |
| 2024 | 0.4398 | 0.4366 | 0.0032 |
| 2025 | 0.4745 | 0.4747 | −0.0002 |

## What could be shown
The live win chance on playoff games, quarters one to four, without the note. A recommendation for the owner, not a change.

| May say | May not say |
|---|---|
| In a backtest on 210 past playoff games, the live model was better than a simple score-and-clock model | That it is as accurate in the playoffs as in the regular season |
| That the playoff check covers the first four quarters | Anything about playoff overtime |

## Limits
- 210 games are few. Changes smaller than the detectable sizes above would not show.
- "Detectable" is half the width of the widest range, not a power calculation.
- The yes means better than a simple baseline, with at least half of the advantage kept. It does not mean that each chance is exact.
- The scored model is the shipped recipe refitted each season, not the shipped file itself. Early fits had fewer seasons to learn from.
- The model family was picked on regular seasons that are scored here. That may flatter the regular-season side, which works against a yes.
- The expected-points figures come from the play data's own model, fitted by its publisher on many seasons, so later seasons may have shaped it. The same holds for both groups.
- The baseline's sigma constant was set on seasons that include some scored here, which may help the baseline.
- "Without 2020" and "without season 2020" are the same check, listed twice.
- The issue 535 study asked whether pre-game forecasts hold up in the playoffs and answered "cannot tell". This study asks about the chance during a game, so the two do not conflict.

## Not checked
- Playoff overtime.
- The live feed: whether the site reads score, clock, down and timeouts correctly during a playoff game.
- The site's JavaScript scorer on playoff plays; only the R functions were run.
- No person read the 60 single plays, and nobody but the author's script and the independent reviewer's script compared them. Neither is a reading. The check cannot be repeated from this repo: `tools/live_wp_playoffs_study.R` only draws the plays into a work folder, and neither the author's script, which wrote the verdicts, nor the reviewer's is committed.
- That the pre-game margins are free of later games is taken over from the study of kailot-harris/NFL_analytics#535. It was not proven again here.
- The raw rows the study exports, which the second derivation reads, were not compared with the original play files.
- The second derivation takes the expected-points tables and the pre-game margins from the study's own code. The independent reviewer rebuilt the tables for 3 of the 18 seasons only (2010, 2016 and 2023); the margins were not rebuilt.
- Whether the live model's constant suits neutral sites.
- Quarterback changes and injuries in the playoffs were not looked up.
- The play data was not compared with a second source.
- The full R suite, the production build, the browser suite and the live pipeline were not run by the author.
- Changes made after the independent review were not reviewed again by that reviewer.

## Reproduce
`Rscript tools/live_wp_playoffs_study.R` from the repo root on a clean tree, with `NFL_LIVE_WP_DATA_DIR` naming the folder that holds the play files and `NFL_LWP_WORK_DIR` naming a scratch folder. Then `python tools/live_wp_playoffs_check.py <scratch folder>` and `Rscript tools/live_wp_playoffs_render.R`. `NFL_LWP_N_BOOT` shrinks the resamples for a smoke run.
