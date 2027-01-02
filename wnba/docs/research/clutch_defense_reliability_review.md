# Review of the clutch and defense reliability study (front-office#384)

Reviewer: an independent agent that did not write the study. Date: 2027-01-01.
Commit reviewed: `ff78fc2210c6cf03359b2196e88323ba26aa3009`.

## Result

The figures reproduce, and every status and minimum follows from the rules and Amendment 2. No leak between halves was found. Two statements must be corrected: the unit of the clutch-points minimum, and the claim that the published shot-position mix is steadier. The early reads for rim shooting and shot-position mix are weaker than the text says.

## What was recomputed

New code, from the raw files, without the study's functions.

| Figure | Study | Recomputed |
|---|---|---|
| `clutchPoints`, 14 games | 0.516, 575 player-seasons | 0.5158, 575 |
| `clutchPoints`, 10, 12 and 16 games | 0.462, 0.481, 0.527 | 0.4622, 0.4806, 0.5268 |
| `rimDfgDelta`, 1,000 rim shots | 0.507, 46 players | 0.5070, 46 |
| `rimDfgDelta`, 800 rim shots | 0.391, 73 | 0.3913, 73 |
| `versatilityScore`, 1,000 shots | 0.777, 130 | 0.7767, 130 |
| `versatilityScore_named`, 1,000 shots | 0.545, 130 | 0.5448, 130 |

These counts also match: 11,866 clutch plays, 726 player-seasons, 187,725 shots, 69,868 rim shots, 421 of 429 names matched.

Extra checks by the reviewer. They are exploratory and not in the rules.

- **Shot-position mix, default positions.** The share of a player's shots that got the default position has a split-half r of 0.91. Its correlation with the published score is -0.94. With that share taken out of both halves, the score's r falls from 0.78 to 0.15.
- **Shot-position mix, seasons.** A score predicted only from the league's shooter mix in the seasons she played was subtracted from each half. The r falls to -0.15 (published form) and 0.39 (matched by name).
- **Rim shooting, other splits.** 200 random splits of each player's games, at 1,000 rim shots: mean r 0.40, middle 90% from 0.23 to 0.58. 18% reach 0.5.
- **Clutch points, other splits.** 40 random splits at 14 games: mean r 0.51, from 0.42 to 0.57. Half reach 0.5.
- **Clutch points, intervals.** Resampling players instead of player-seasons gives 0.46 to 0.58, so the published interval is not too narrow.
- **Rim shooting by season.** Taking out each season's league rim percentage leaves r at 0.51.

## Findings

1. **Must fix. Wrong unit for the clutch-points minimum.** The 14 games are all games she played, with zero points where she had no clutch play. The clutch methodology page says "14 clutch games played". The write-up and the PR body say the site needs the number of clutch games per player. All three should say games played.
2. **Must fix. The published shot-position mix is called "steadier".** Its higher r comes mostly from the default position. The default covers 46% of shots in 2019 and 6% in 2025, so the score largely records which seasons she played. The write-up should say so and not offer 0.78 as a strength.
3. **Should fix. The name-matched mix also carries a season effect.** It falls to 0.39 once the league mix of her seasons is taken out. Its curve also drops below 0.5 again at 2,500 and 3,000 shots (0.39 and 0.44). The results file records this (`stays_above_early` is false); the write-up does not. Report both, and add this figure to the owner decision.
4. **Should fix. Rim shooting depends on the odd/even split.** Most random splits fall short of 0.5. Report this beside the result as exploratory. The status still follows the rules.
5. **Should fix. The defense methodology page understates the checks.** It says rim shooting falls below 0.5 in "several" checks. It does so in 11 of 14: all but three of the seasons-left-out runs. The write-up says "most".
6. **Should fix. Defensive plus-minus is described wrongly in two places.** The write-up says possessions with missing defenders are used. The plus-minus fit drops them. It also says each half takes whole games until it holds n units. The plus-minus uses all games in each half and keeps players with at least n.
7. **Should fix. "1381 games" is the number of games read.** Clutch plays come from 686 of them.
8. **Should fix. "Some seasons-left-out runs" is one run.** The published mix drops to early read only without 2019.
9. **Should fix. The hand-check reader was the session that ran the study.** The write-up says only "an agent".
10. **Should fix. "Not a lasting skill" on the clutch methodology page is too strong.** The clutch rates could be tested only up to 20 attempts per half. The study shows they are not steady at those samples, not that no skill exists.
11. **Note. Position-alone checks for rim shooting stop early.** They end at 50 (centers), 600 (forwards) and 800 (guards) rim shots, below the 1,000 where the full group reaches the bar. They could not have confirmed it.
12. **Note. Clutch points are tested per game; the site shows a season total.** The two order players alike only at equal games played. A score view should use the per-game figure.

## What was checked and found right

- All ten statuses, both bars, the first grid n, the lower-of-two-forms rule and the Amendment 2 minimum.
- Both score files carry the same statuses and minimums. Every percentile and z-score field in the two data files is null.
- "All other checks agree" for clutch points, the named rim-shooting checks, and the named seasons for the name-matched mix.
- No player appears for two teams in one game, so no game falls in both halves.
- Season filters, team filters and position averages.
- No betting terms. "Because" and the other listed words do not appear in a banned sense. No causal claim beyond finding 2.
- The render check passes.

## Not checked

- The plus-minus fit, rim deterrence and the four clutch rates were not recomputed. The bootstrap was repeated only for clutch points at 14 games.
- The hand-check rows were not reread.
- The R tests, web tests, build and the full study were not run.
- The numbers still to be filled in the PR body.

## How each finding was handled

Written by the session that ran the study, after the review. No status or minimum changed.

- **1, 2, 3, 4, 6, 7, 8, 9, 11, 12:** corrected or added in the write-up, and in the PR body where it repeats them. The reviewer's extra figures are in `clutch_defense_reliability_review_checks.json` and labelled exploratory. The reviewer's script was run again and gave the same figures.
- **1, 10:** the clutch methodology page now says "games played", and that a figure cannot be told apart from chance swings.
- **5:** the defense methodology page now says "most of our checks".
- **3, 4:** both fragile early reads were put to the owner, who decided on 2027-01-01 to hide them. The study's verdicts are unchanged.
