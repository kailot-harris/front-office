# Which one fix makes the forecast less overconfident? (rules)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, steps 4 and 5. Seed: 637.
Written after the overconfidence check was scored (its figures are listed under `known_scores` in the JSON) and before any fix was fitted or scored. The owner said to write these rules and run this test on 27 December 2026.

**Question.** Of three planned changes to the forecast, does any one make its win chances better and less extreme on past seasons?

**Unit and population.** One regular-season game, using the forecast made on the day. 2018-19 is for learning only. **Scored: 2019-20 to 2023-24.** 2019-20 stops at 11 March 2020. The 2023-24 Cup final is left out of learning and scoring, and added back as a check. **2024-25 and 2025-26 are the holdout; every function that learns or scores stops if it meets them.**

**Comparator.** The rebuilt current forecast, exactly as scored in the overconfidence check.

## The three fixes
Current margin = rating gap + home advantage (2.40; 0 at a neutral site) + travel and rest. Win chance = pnorm(margin / game sigma). Everything a fix does not name stays as it is.

1. **Home advantage.** The 2.40 becomes one learned number. It does not vary by team or date.
2. **Shrink the rating gap.** The gap is multiplied by `a + b x days`, days counted from the season's first game. `a` and `b` are learned together; `b` may come out near zero. The multiplier is not allowed below 0.
3. **Player ratings with this season's games.** The box-score formula is unchanged, but this season's regular-season games played before the forecast date join the three earlier seasons. One learned setting: the weight on this season's games, picked from **1.5, 3, 6 or 12** (1.5 is what the live code gives its two latest seasons; older ones get 1). The weight enters only where the live formula uses season weights: the per-36 figures, not the minutes. Rosters are the same as in the comparator.

Fixes 1 and 2 are learned as probit regressions with the rest of the margin held fixed, so there is one best answer and no search. Fix 3 picks the weight with the lowest log-loss.

**Walk-forward.** For each scored season, settings are learned from all earlier seasons together, from 2018-19 on, daily forecasts only, and then frozen for that season. Weekly forecasts use the settings learned on daily ones.

**Why fix 3 needs no full rebuild.** The shot/fatigue and team-profile ratings are the box-score rating plus an add-on that does not depend on it, and possession ratings do not use it. A new box-score rating therefore moves those two by the same amount. The blend, the disagreement figure and the game sigma are then recomputed as the live code does. This replaces the five-hour rebuild told to the owner, and must be proved first, without results:
- the fast box-score code with no new games gives the stored rating for every team on every date, within 0.02 points on at least 99.9% of team-dates;
- with new games it matches the live functions in `roster_bottom_up_engine.R` (run with the same inputs) within 0.02 on two dates per season, for weights 1.5 and 6;
- the recomputed blend gives the stored win chances within 0.0002.
If any proof fails, nothing is scored until it is repaired or the full rebuild is run.

## Picking a winner
**Primary, one per fix:** mean log-loss of the current forecast minus that of the fixed forecast, over all scored seasons together. Positive means the fix is better.

A fix passes only if all of these hold (from the issue):
- the gain is at least **0.002**;
- its 95% interval is wholly above zero under both block choices;
- its calibration slope is closer to 1 than the current forecast's on the same games.

The winner is the passing fix with the largest gain. **No combinations.** The gap between the winner and each other passing fix is reported with an interval, as description. Three fixes were tried; no correction is made for that, and the holdout is the guard.

**Backup, only if all three fail:** re-weight the four rating sources. Weights are 0 or more, sum to 1, on a 0.05 grid (1,771 choices), lowest log-loss on earlier seasons, tried once, same bar. If it fails too, the answer is **"no fix found"**.

## Over-shrinking check on the winner
Rebuilt rosters come from games played, without injury news, so they contain mistakes the live forecast makes less often. With the players who really appeared, the rebuilt slope rises from 0.54 to 0.71. A fix that learned to correct the worse line-ups could over-correct the live forecast.
- Line-ups are replaced by the players who actually appeared, for the comparator and the winner alike (box-score part only; ratings still come from before the game). The winner keeps the settings already learned.
- **It passes only if** log-loss is still better than the same comparator, the slope is closer to 1, and the slope's interval is not wholly above 1 under either block choice.
- If it fails, the winner is reported as "passes the bar, fails the over-shrinking check" and goes back to the owner. The holdout is not recommended, and no other fix is promoted in its place.
- Every fix gets the same figures as description, plus the settings that would have been learned on these line-ups.
- This check uses information from after tip-off. It is not a forecast score.

## Intervals, checks and wording
2,000 resamples, two block choices, both printed with block counts: calendar weeks within a season, and team-seasons (product weights), as in the overconfidence check. Under 30 blocks is "optimistic".

Checks for each fix: each scored season left out in turn (this includes "without 2019-20", which the issue asks for); weekly forecasts; without each team's first 10 games; with the Cup final. The pass bar uses the main run. The verdict words use every check under both blocks, with 0.002 as the smallest difference that matters:
- "better" only if every interval is above zero and every near end is beyond 0.002; "better, by less than the difference that matters" if a near end is inside it; "cannot be told apart", with "(checks disagree)" when they differ; "worse" the other way round.
- A fix can pass the issue's bar without earning the word "better". Both are reported.
- **If the weekly result disagrees with the daily one, that goes to the owner before any approval is asked.**

Reported without a verdict: each season, each team's first 10 games, Brier score, favorites' win share, and every learned setting.

## Limits
- The comparator's settings were chosen with these seasons possibly in view (`overconfidence_settings.md`), which can only make a fix look smaller.
- These are reconstructions. A pass here does not say that the live forecast improves by the same amount; the holdout and the side-by-side log are for that.
- 2020-21 was mostly played without crowds, which pulls the learned home advantage down for later seasons.
- The slope with actual line-ups, home margins and single-source slopes were seen before these rules. They make fix 2 and the backup unsurprising candidates to do well; the fixes themselves were set in the issue before any of this was seen. The weight choices for fix 3 were set here.
- One game has no box score, so it drops out of the over-shrinking check.

## Before the score
Fix 3 ratings are built and proved without reading a result, hashed into `overconfidence_fix_ratings.json`, and committed. The scorer refuses to run unless rules, scripts and manifests are committed, tracked files are clean and all hashes match. A test on made-up seasons changes a later season's results and requires every earlier setting and forecast to stay the same. A second derivation in Python and an independent review follow.

**The holdout is not opened in this step, whatever the result.** Opening it needs the owner's word.
