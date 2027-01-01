# The live quarterback-backup rule on 2003-2025: rules fixed before any forecast is scored (NFL_analytics#490)

Skill: stat-study v1.3. Research only: nothing here changes the pipeline, the site or the ledger. Written 2026-12-26, 09:12.
Script: `tools/qb_backup_history_study.R` (functions in `R/qb_backup_history.R`). Machine-readable copy: `qb_backup_history_rules.json`.
Seed: 490. The owner approved this backtest after the 2026 study could not tell the two rules apart.

## Question
Had the live rule been used in 2003 to 2025, would the forecasts have scored differently from the same forecasts under the backtested rule?
Unit: a game. Population: completed regular-season games. Ties are counted and left out of scoring. Clubs that moved (OAK, SD, STL) are given
today's codes for ratings and starters, so the games the production harness drops (NFL_analytics#488) are included.

## Forecast
Production's formula, walk-forward: half ridge margin, half Elo margin, sigma 12.6, no fatigue. Each season's ridge fit uses earlier seasons
only; ratings use earlier games only. First step, before any new score: the same code with the codes as in the file and the harness's own
adjustments must reproduce the harness's Brier score within 0.000001, or the script stops.

## The two rules, with starters as listed in the schedules cache
Depth charts before 2025 are not on disk, so both rules use the same source, the listed starter.
- **Live**: this week's starter differs from the most common starter of the team's previous season (2002 for 2003). The comparison stays the same all season.
  The pipeline counts daily chart rows of last season; games started is the closest count available, and is checked for 2025.
- **Backtested**: `compute_qb_backup_flags()` unchanged: this week's starter differs from the most common starter in earlier weeks this season;
  all of last season if there are none.
- Ties go to the lowest player id. No starter on record: no flag. In week one the rules are the same.
- **Use**: 1.6 x (away flag - home flag) points on the home margin.
The game's own starter is known for certain only at kickoff, so every score is an **upper bound**, for both rules alike.

## Comparisons
- **Primary**: Brier, live minus backtested.
- **Secondary**: log loss for the same pair; each rule minus no adjustment (Brier, log loss); live minus backtested when each rule has its own
  points, fitted by lowest Brier on earlier seasons only, scored on 2009 to 2025.
- **Descriptive, no verdict**: points by which flagged teams fell short of the unadjusted forecast, by which rule flags them; flag counts and the
  difference by part of the season (week 1, 2 to 6, 7 to 12, 13 on); calibration; and the backtested rule on listed starters against the harness's
  depth-chart version, 2003 to 2024.
- Smallest difference that matters: 0.0002 Brier. The same number is used for the log loss labels.
- Blocks: season-week, and team-season (a game is weighted by the product of its two teams' draws). 2000 resamples, 95%.
- Checks: all games; ties for most common broken the other way; only the games the harness scores; each season left out in turn.
  Every check crossed with both block types must agree, or the verdict is "cannot be told apart (checks disagree)".

## What follows from each result (agreed before scoring)
- **Live better**: recommend keeping the live rule and moving the backtest to it.
- **Backtested better**: recommend aligning the live rule with the backtested one.
- **Cannot be told apart**: recommend aligning with the backtested rule for consistency, as its 1.6 points were derived that way, with no claim
  about accuracy. An interval of about plus or minus 0.0006 is expected, so a small difference probably cannot be settled.

## Known in advance
- 1.6 points were chosen on 2003 to 2025 under the backtested rule, so the primary comparison is **not blind** and favours that rule. The
  own-points comparison is the fairer one on this count.
- Scores already seen are listed in the JSON (`known_scores`). No score of the live rule on any 2003 to 2025 game has been seen.
- The schedules cache lists the wrong starter in some games (see the 2026 study).

## Amendment 1 (2026-12-26, 09:45 Eastern)
**Seen by then:** every result of this study (committed before this amendment), and the independent review's report, including its own
figures for the comparisons added below.
1. **Rounding.** The skill counts an interval end that rounds to zero at the precision shown as touching zero. The code tested the
   unrounded ends. Four decimals are shown. Expected changes, from the review: the primary Brier goes from 2 to 1 of 52 intervals without zero,
   verdict unchanged; own points, Brier, goes from 1 to 0 of 40 and from "cannot be told apart (checks disagree)" to "cannot be told apart".
   No score or interval changes. The write-up reports old and new.
2. **Added, exploratory:** on the harness's games of 2003 to 2024, the backtested rule on depth charts minus no adjustment, the same rule on
   listed starters minus no adjustment, and the live rule on listed starters minus the backtested rule on charts (which mixes sources).
The recommendation fixed above for each result does not change.
