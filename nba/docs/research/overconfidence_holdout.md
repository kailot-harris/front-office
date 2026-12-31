# Does the player-ratings fix hold up on two seasons it has not seen?

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, step 5. Seed 637, 2,000 resamples. Scored once at commit `fca7beca` (2026-12-27 11:19). Rules: `overconfidence_holdout_rules.md`. Research only; nothing live changed.

**Answer: it passes the rule set in the issue.** Over 2,460 games of 2024-25 and 2025-26, adding this season's games to the player ratings (weight 12) lowers log-loss by **0.0554**, from 0.6850 to 0.6297. The 95% interval leaves out zero under both block choices.

**The study's stricter wording is "cannot be told apart (checks disagree)".** "Better" needs every pre-set interval to leave out zero. 11 of 12 do. The other, 2024-25 alone by team-season, just touches it (-0.0006 to 0.0857; 30 blocks). Detectable size: 0.0320, the half-width of the wider main interval.

**The forecast is still overconfident.** The calibration slope goes from 0.51 to 0.79, where 1 is right.

**Part of the gain comes from a weak starting point.** In 2025-26 the current forecast's log-loss (0.7043) was worse than giving every home team that season's home win rate, known only afterwards (0.6872) (exploratory).

## Pass or fail
| Test, on the daily forecasts | Needed | Result | |
|---|---|---|---|
| Log-loss gain, both seasons | at least 0.001 | 0.0554 | pass |
| Each season | not worse by more than 0.002 | gains of 0.0385 (2024-25) and 0.0722 (2025-26) | pass |
| Slope | closer to 1 | 0.51 to 0.79 | pass |

The weekly forecasts pass the same three tests: log-loss 0.6849 to 0.6324, slope 0.51 to 0.77.

## Every pre-set check of the gain
Log-loss saved per game, with 95% intervals.

| Check | Games | Gain | By week | By team-season |
|---|---|---|---|---|
| main | 2,460 | 0.0554 | 0.0436 to 0.0672; 50 blocks | 0.0256 to 0.0896; 60 blocks |
| 2024-25 alone | 1,230 | 0.0385 | 0.0267 to 0.0498; 25 blocks, optimistic | -0.0006 to 0.0857; 30 blocks |
| 2025-26 alone | 1,230 | 0.0722 | 0.0522 to 0.0913; 25 blocks, optimistic | 0.0284 to 0.1231; 30 blocks |
| weekly forecasts | 2,460 | 0.0525 | 0.0411 to 0.0643; 50 blocks | 0.0233 to 0.0855; 60 blocks |
| without each team's first 10 games | 2,150 | 0.0600 | 0.0474 to 0.0734; 46 blocks | 0.0264 to 0.0988; 60 blocks |
| with the Cup finals | 2,462 | 0.0550 | 0.0430 to 0.0669; 50 blocks | 0.0250 to 0.0892; 60 blocks |

Slope with the fix: 0.70 to 0.89; 50 blocks by week and 0.59 to 1.00; 60 blocks by team-season. The current forecast: 0.43 to 0.60; 50 blocks and 0.23 to 0.81; 60 blocks.

## By part (description, no verdict)
| Part | Games | Log-loss: current | With the fix | Brier: current | With the fix | Slope: current | With the fix |
|---|---|---|---|---|---|---|---|
| both seasons, daily | 2,460 | 0.6850 | 0.6297 | 0.2440 | 0.2194 | 0.51 | 0.79 |
| both seasons, weekly | 2,460 | 0.6849 | 0.6324 | 0.2439 | 0.2206 | 0.51 | 0.77 |
| 2024-25 | 1,230 | 0.6657 | 0.6272 | 0.2356 | 0.2188 | 0.67 | 0.82 |
| 2025-26 | 1,230 | 0.7043 | 0.6322 | 0.2524 | 0.2200 | 0.39 | 0.76 |
| a team's first 10 games | 310 | 0.6479 | 0.6246 | 0.2283 | 0.2180 | 0.68 | 0.80 |
| players who appeared | 2,460 | 0.6417 | 0.6051 | 0.2240 | 0.2079 | 0.72 | 0.81 |

- Favorites: the current forecast's were given 66.6% and won 1,465 of 2,460 (59.6%); the fix's were given 68.3% and won 1,590 of 2,460 (64.6%).
- "Players who appeared" uses line-ups known only after tip-off, so it is not a forecast score.

## Where the gain comes from (exploratory, added after the review)
- With line-ups of players who appeared, the gain falls to 0.0366. In 2024-25 the slope then does not improve (0.81 to 0.80); in 2025-26 it does (0.65 to 0.81).
- 53 of 60 team-seasons and 13 of 14 months gain. A few teams matter a lot: without the games of the top 3, 5 or 10 team-seasons, 0.037, 0.026 or 0.012 is left. Those teams were picked after seeing the results, which overstates how fragile the gain is.

## Limits
- These are rebuilt forecasts. Line-ups come from earlier games, with no injury news, so the live forecast may gain less or more.
- The gain is larger than the 0.0290 on the choosing seasons, and it varies a lot by season. Do not expect this exact size live.
- Weight 12 was the largest of the four tried, so the best weight may be higher. That needs a new study, and these two seasons can no longer serve as its unseen test.
- Home win shares and simple models' scores for these seasons were already seen (kailot-harris/NBA_analytics#561), and the live settings may have been chosen with these seasons in view.
- 2025-26: one game has no play-by-play, and 9 team-games have fewer than 235 recorded minutes. Nothing was filled in.

## How it was checked
- Rules, settings and code were committed before any forecast for these seasons was rebuilt or scored. The hashes of the forecasts and ratings were committed before scoring. The scoring script refuses a second run.
- The full path was first rehearsed on 2022-23 and 2023-24, and gave the scores already committed for them. The script and output were committed later, from a rerun, because the review asked for the evidence (`overconfidence_holdout/rehearsal.log`).
- The new ratings were proved without results: stored ratings and win chances reproduced on every date, and the live functions matched on two dates a season (`overconfidence_holdout_inputs.json`).
- A second calculation in Python rebuilt the fix from raw box scores on 10 dates, and recomputed every forecast, score and main interval (`overconfidence_holdout/second.log`). Its export script lacked four columns, which were added after the run; that script does not feed the result.
- An independent review rebuilt both forecasts for every game, daily and weekly, and found no leak (`overconfidence_holdout_review.md`).
- The front-office fabrication guard does not scan this study's files, because they write no published data: **not scanned**.
- Not checked: the possession, shot and team-profile ratings and the travel and rest figure were taken as stored.

Data: SportsDataverse (sportsdataverse.org), CC BY 4.0.
