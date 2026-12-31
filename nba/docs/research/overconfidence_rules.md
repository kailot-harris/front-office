# Were past seasons' forecasts overconfident too? (rules)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, step 3. Seed: 637.
Written while the forecasts were still being rebuilt and before any of them was compared with a result.

**Question.** When today's forecast is rebuilt for past seasons, are its win chances too extreme, and does that get worse as a season goes on?

**Unit and population.** One regular-season game, 2018-19 to 2023-24, 6,972 planned. 2019-20 stops at 11 March 2020. The 2023-24 Cup final (9 Dec 2023) is not an official regular-season game: it is left out, and added back as a check. **2024-25 and 2025-26 are the holdout; the scorer stops if it meets them.**

## Main figure and gate
- **Calibration slope:** the slope of a logistic regression of the home result on the forecast's log-odds. 1 is right, below 1 is too extreme, 0.85 means the log-odds should shrink by 15%.
- **Primary:** the slope for all six seasons together, using the forecast made on the day of each game.
- **Gate (from the issue):** go on to fitting a fix only if the 95% interval is wholly below 1 under both block choices. Otherwise stop and go back to the owner. A fault found only late in seasons also goes back to the owner. Nothing is fitted in this step.
- **Smallest slope difference that matters: 0.15.** With forecasts as spread out as this season's, a perfect shrink gains about 0.002 log-loss at a slope of 0.85, the size the issue asks of a fix, but only about 0.0009 at 0.90. So the gate can open for a fault too small for any shrink to clear the later bar.

## Does it get worse during a season? (secondary)
- Change in the slope per 30 days since the season's first game, each season with its own level. Smallest that matters: 0.05, about 0.27 over a season.
- Change per 30 days in **excess log-loss**: the actual log-loss minus the log-loss the forecast itself expected. Plain log-loss also moves when games get closer; this does not. Smallest that matters: 0.002.
- Thirds of each season are shown as description only. This season's evidence looks like a step in mid-November, not a steady slide, so a straight line may miss a step.

## Intervals
2,000 resamples, two block choices, both printed with block counts; under 30 blocks is labelled "optimistic".
1. **Calendar weeks** within a season.
2. **Team-seasons.** Teams are drawn; a game's weight is the product of how often its two teams were drawn (the repo's earlier practice in `tools/absence_forecast_added_checks.R`).

Chosen on simulated outcomes only (`tools/overconfidence_blocks_sim.R`, log beside it). When some teams are misjudged all season, weeks alone cover the truth in about 8 of 10 runs, not 9.5. The product weights cover it in 99% or more, so they are cautious. They still find a true slope of 0.85 in about 9 of 10 runs, but 0.90 in only 5 to 6 of 10. **A "stop" therefore does not show that the forecasts were fine.**

## Checks and wording
Checks: each season left out in turn; weekly forecasts; without each team's first 10 games; without games before 27 October; with the Cup final. The gate uses the main run only, as the issue says. The verdict words use every check under both blocks:
- "below 1" only if every interval is below 1; add "by less than the difference that matters" if any near end is above 0.85;
- "cannot be told apart from 1" if every interval holds 1; "(checks disagree)" if they differ.
- If the gate opens but the checks disagree, that goes to the owner before any fitting.

Each season, first-10 games and early games are reported separately without a verdict.

## What was known, and limits
- Known scores are listed in the JSON. The 17 November check was reviewed on 26 December: its figures hold, but "worse as the season goes on" was too strong.
- **Settings chosen with later seasons in view can flatter past seasons and hide overconfidence.** See `overconfidence_settings.md`; the ridge penalty was tuned on 2025-26.
- These are reconstructions, not forecasts made at the time. Rosters come from games played, with no injury news. The matching check passed on its main bar, but its repairs were partly fitted to this season, it had no independent review, and rebuilt forecasts were slightly less confident than the live ones, which could hide some overconfidence.
- Six 2019-20 games have no shot data (24 Feb to 1 Mar 2020). Four shots with no team were dropped (two each in 2022-23 and 2023-24), and two in 2018-19. One game is missing from the box scores in each of 2016-17, 2017-18 and 2018-19. The 2023-24 box file was cut from a larger file with no value changed.

## Before the score
The rebuilt files are hashed into `overconfidence_forecasts.json` and committed. The scorer refuses to run unless all six seasons are complete with no missing rating, inputs and forecasts match their hashes, and tracked files are clean. A second derivation in Python and an independent review follow the score.
