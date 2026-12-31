# Which one fix makes the forecast less overconfident?

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, steps 4 and 5. Seed 637, 2,000 resamples. Scored once at commit `8ee1a030`. Rules: `overconfidence_fix_rules.md`. Research only; not pushed, nothing live changed, holdout seasons not opened.

**Answer.** Winner: **updating player ratings with this season's games**. Over 5,741 games it lowers log-loss by **0.0290** (from 0.6803 to 0.6513), and it passes the over-shrinking check. Verdict: "better".

**It does not cure the overconfidence.** The calibration slope goes from 0.52 to 0.65, where 1 is right. It mostly picks better favorites: they were given 68.1%, won 60.9% before, and given 68.7%, won 63.6% after.

**The gain is uneven:** 0.007, 0.033, 0.045, 0.008, 0.048 by season. In 2019-20 and 2022-23 both intervals include zero (exploratory, added after the review).

## The three fixes
Gain is log-loss saved per game; the bar is 0.002. Intervals are 95%, by week (117 blocks) and by team-season (150 blocks).

| Forecast | Log-loss | Brier | Gain | By week | By team-season | Slope (by week; by team-season) | Bar; verdict |
|---|---|---|---|---|---|---|---|
| Current forecast | 0.6803 | 0.2407 |  |  |  | 0.52 (0.47 to 0.58; 0.37 to 0.69) |  |
| 1. Home advantage | 0.6798 | 0.2407 | 0.0005 | -0.0004 to 0.0014 | -0.0014 to 0.0023 | 0.52 (0.47 to 0.58; 0.37 to 0.69) | fails; "cannot be told apart (checks disagree)" |
| 2. Shrink the rating gap | 0.6609 | 0.2343 | 0.0194 | 0.0146 to 0.0242 | 0.0053 to 0.0341 | 0.92 (0.82 to 1.02; 0.65 to 1.22) | passes; "better, by less than the difference that matters" |
| 3. Player ratings with this season's games | 0.6513 | 0.2282 | 0.0290 | 0.0212 to 0.0371 | 0.0130 to 0.0472 | 0.65 (0.60 to 0.72; 0.52 to 0.79) | passes; "better" |

- Fix 3 beats fix 2 by 0.0096 (by week 0.0014 to 0.0183; by team-season -0.0071 to 0.0256). The two intervals disagree, so the order of the two is not settled.
- Fix 3's gain holds in all 9 pre-set checks; the lowest interval end is 0.0078. No combinations were tried, and the backup was not needed.
- Fix 1 cannot be told apart from the current forecast; the wider interval's half-width is 0.0019, and a true difference needs to be about 0.0027 for an 80% chance of being seen.
- **Weekly forecasts agree:** the same two fixes pass. Fix 3 lowers weekly log-loss from 0.6805 to 0.6517.

## Over-shrinking check: line-ups of players who actually appeared
Settings stay as learned. This uses information from after tip-off, so it is not a forecast score.

| Forecast | Log-loss | Gain (by week; by team-season) | Slope (by week; by team-season) | Check |
|---|---|---|---|---|
| Current forecast | 0.6458 |  | 0.72 (0.65 to 0.78; 0.57 to 0.87) |  |
| 1. Home advantage | 0.6452 | 0.0006 (-0.0003 to 0.0014; -0.0013 to 0.0024) | 0.71 (0.65 to 0.78; 0.57 to 0.86) | fails |
| 2. Shrink the rating gap | 0.6423 | 0.0035 (-0.0016 to 0.0086; -0.0072 to 0.0146) | 1.25 (1.13 to 1.37; 1.01 to 1.51) | fails |
| 3. Player ratings with this season's games | 0.6276 | 0.0182 (0.0111 to 0.0255; 0.0046 to 0.0313) | 0.76 (0.69 to 0.82; 0.65 to 0.87) | passes |

Fix 3 does not shrink win chances, so passing says little by itself. The useful figure is that its gain falls from 0.029 to 0.018 with better line-ups.

With better line-ups fix 2 goes too far: its win chances become too timid. A likely reason is that it learned to correct mistakes in the rebuilt line-ups. The rules set this check for the winner; the other fixes are shown as description.

## By season, with the learned weight
| Season | Games | Log-loss: current | Fix 1 | Fix 2 | Fix 3 | Slope: current | Fix 2 | Fix 3 | Weight on this season |
|---|---|---|---|---|---|---|---|---|---|
| 2019-20 | 971 | 0.671 | 0.672 | 0.656 | 0.663 | 0.57 | 0.91 | 0.57 | 12 |
| 2020-21 | 1,080 | 0.704 | 0.704 | 0.679 | 0.671 | 0.41 | 0.67 | 0.58 | 12 |
| 2021-22 | 1,230 | 0.702 | 0.700 | 0.670 | 0.657 | 0.43 | 0.80 | 0.62 | 12 |
| 2022-23 | 1,230 | 0.661 | 0.662 | 0.644 | 0.653 | 0.57 | 1.10 | 0.61 | 12 |
| 2023-24 | 1,230 | 0.664 | 0.662 | 0.657 | 0.616 | 0.66 | 1.22 | 0.92 | 12 |

In a team's first 10 games fix 3 has little to add: log-loss 0.686 against 0.692 (779 games). Fix 2 does better there, at 0.665.

Learned home advantage by season: 
2019-20 2.80; 2020-21 2.22; 2021-22 1.89; 2022-23 1.68; 2023-24 1.84

Learned gap multiplier (fix 2) at the season's start, and its change per 100 days: 
2019-20 0.62, 0.01; 2020-21 0.66, -0.06; 2021-22 0.54, 0.02; 2022-23 0.50, 0.02; 2023-24 0.49, 0.05

## Limits
- The learned weight is 12 in every season, the largest of the four allowed, so the best value may be higher. On line-ups of players who appeared, 6 would have been picked. A wider search needs its own rules and was not run. More than half the gain comes from adding this season's games at all: over all scored games a weight of 1.5 gives 0.016, 3 gives 0.022, 6 gives 0.026 and 12 gives 0.029 (exploratory).
- Season by season, fix 3 always lowers log-loss, but its slope ranges from 0.57 to 0.92.
- These are reconstructions. Rosters come from earlier games, with no injury news, so the live forecast may gain less or more.
- Three fixes were tried and no correction was made for that. The holdout seasons are the guard.
- The comparator's settings may have been chosen with these seasons in view, which can only make a fix look smaller.
- One Suns-Warriors game (1 March 2020) appears to carry the wrong date.
- 2024-25 and 2025-26 were not opened.

## Before opening the holdout
- Two seasons are few when season gains range from 0.007 to 0.048, so a small gain in one would not be surprising.
- Opening them uses up the only untouched test. Settle the weight first: keep 12, or run a wider search on 2018-19 to 2023-24 under new rules. The pass rule is already set in the issue.
- Home win shares and simple rating models' scores for both seasons were already seen (kailot-harris/NBA_analytics#561). This forecast has not been rebuilt or scored on them.
- A pass would still leave an overconfident forecast (slope about 0.65 here).

## How it was checked
- The faster way of rebuilding ratings was proved before scoring: it gives the stored rating on every team-date, matches the live functions at weights 1.5 and 6 on two dates a season, and gives the stored win chances (`overconfidence_fix_ratings.json`).
- A second calculation in Python rebuilt fix 3 from raw box scores on 30 dates, using the schedule date to decide what was already played, and recomputed the settings, forecasts, scores and intervals (`overconfidence_fix/second.log`).
- A test on made-up seasons shows that later results change no earlier setting or forecast. An independent review rebuilt fix 3 on every game day and found no leak (`overconfidence_fix_review.md`).
- The front-office fabrication guard passes on this branch's R files, but this study's files are **not scanned** by it, because they write no published data.
- Not checked: the possession, shot and team-profile ratings and the travel and rest figure were taken as stored.

Data: SportsDataverse (sportsdataverse.org), CC BY 4.0.
