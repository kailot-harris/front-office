# Does the player-ratings fix hold up on two seasons it has not seen? (rules)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, step 5. Seed: 637. Machine-readable copy: `overconfidence_holdout_frozen.json`.
Written on 27 December 2026, after the owner said to download the files and run the final test. The eight files had been downloaded and their hashes checked, but none had been opened, and no forecast for these seasons existed.

**Question.** With this season's games added to the player ratings at weight 12, are the win chances for 2024-25 and 2025-26 better, and less extreme, than the current forecast's?

**Unit and population.** One regular-season game, using the forecast made on the day. Both seasons are full 82-game ones. The two Cup finals are left out and added back as a check.

**Comparator.** The current forecast, rebuilt for these seasons with the same code (commit c2e9aabf) and method as 2018-19 to 2023-24. The rebuild uses only what was known before each game.

**What is frozen.** One fix, "player ratings with this season's games", at weight 12. Home advantage 2.40, base sigma 11.8 and the four source weights stay at their live values. Nothing is learned from these two seasons. No other fix, weight or combination is scored on them.

## Pass or fail (from the issue)
It passes only if all three hold on the daily forecasts, both seasons together:
1. log-loss improves by at least **0.001**;
2. neither season is worse by more than **0.002**;
3. the calibration slope is closer to 1 than the current forecast's.

Anything else is a fail. The result is reported either way.
- The 95% interval of the gain is reported whatever happens. If it includes zero under either block choice, the owner is told that the gain cannot be told apart from zero before deciding.
- The weekly forecasts get the same three tests. The daily result decides. If the weekly one disagrees, that is raised before any approval is asked.
- A pass means "better, and somewhat less overconfident", not "cured": better team picking alone can move the slope towards 1.
- A pass does not put anything live. The owner decides that separately.

## Intervals, checks and wording
2,000 resamples, two block choices with counts printed: calendar weeks within a season, and team-seasons. Under 30 blocks is "optimistic"; each season alone will be, by week.
Checks: main; each season alone; weekly forecasts; without each team's first 10 games; with the Cup finals. The words follow stat-study section 11 with 0.001 as the smallest difference: "better" needs every check under both block choices to agree.

**What this test can and cannot see.** On 5,741 choosing games the interval of the gain was about 0.008 either side by week and 0.017 by team-season. With 2,460 games it will be wider, so a real gain near 0.001 could not be told from chance. The pass bar is a point estimate for that reason, and the interval is reported beside it.

Reported without a verdict: each season, first 10 games, Brier score, favorites' win share, and both forecasts with line-ups of the players who really appeared (information from after tip-off).

## Limits known beforehand
- Weight 12 was the largest of the four tried, so the best weight may be higher. That is a new study, not part of this one.
- Home win shares and simple models' scores for these seasons were already seen (kailot-harris/NBA_analytics#561), and the live settings were chosen with these seasons possibly in view. Production is not blind to them.
- Rebuilt rosters come from games played, without injury news.
- Files: box scores and play-by-play for these two seasons come straight from SportsDataverse. Several earlier seasons came from local copies of the same source, saved earlier. Values were not changed in either case.

## Order of work
1. Commit these rules, the frozen settings, the code and its test.
2. Quality-check the files without printing results, list them by hash, rebuild both seasons.
3. Build the new ratings and prove them without results, for both seasons: stored ratings reproduced within 0.02 on at least 99.9% of team-dates; the live functions matched within 0.02 on two dates per season at weights 1.5, 6 and 12; stored win chances reproduced within 0.0002. The same code must first reproduce the committed 2023-24 ratings exactly. If a proof fails, nothing is scored until it is repaired.
4. Commit the hashes of forecasts and ratings. Score **once**, through the guarded stage: receipt line, run log, committed marker. If the marker exists, the script refuses to run.
5. Second calculation in Python, independent review, write-up.

## Data notes (27 December 2026, before any forecast or score)
- All eight files have the same columns and types as earlier seasons, no duplicate rows, 1,231 completed games a season and a score for each.
- Box scores and shot counts equal those in local copies saved earlier from the same source.
- 2025-26: game 401810469 has no play-by-play, and 9 team-games have fewer than 235 recorded minutes. Nothing was filled in.
- The choosing seasons pick weight 12 again when read together (`overconfidence_holdout_fit_results.json`). The ratings code reproduced the committed 2023-24 ratings exactly.
