# Rules: playoff forecasts against regular-season forecasts (NFL_analytics#535)

Committed before this study computed any interval or baseline score. Skill: stat-study v1.3. Seed 535.
The machine-readable copy, with every data file's size and md5, is `january_forecast_rules.json`; it
holds the exact definitions. Research only: nothing here changes the pipeline, `config.R` or the site.

**Question.** Were our pre-game win chances as accurate and as well calibrated on past playoff games as on
regular-season games?

**What counts as an answer.** One of the skill's verdict phrases for the primary comparison, with its interval.
"Cannot be told apart, too few to judge" is an answer.

**Games.** Completed games with a winner, seasons 2003 to 2025: 5,953 regular season and 265 postseason
(11 a year to 2019, 13 a year since 2020). 14 ties are not scored. 2026 is neither fitted nor scored.

## The forecast

Rebuilt with production's own unmodified functions through `nht_forecasts()` in `R/neutral_home_term.R`, each game
from earlier information only. It must match column `p_A` of the issue 517 per-game file to six decimals, or
the script stops before scoring. The ridge half for a season is trained on earlier seasons only; nothing is tuned.

Neutral sites follow production: no home term. That is all 23 Super Bowls and one wild-card game.

## Comparisons

**Primary.** Mean Brier score, playoff games minus regular-season games. Below zero means playoff games were
forecast better.

**Secondary.** The same for log loss. The same for the Brier score beyond what the forecasts themselves expect,
which takes out how close the match-ups were. Then, on playoff games only, our forecast against three baselines
on both scores:

| Baseline | Chance given |
|---|---|
| Coin flip | 50% in every game |
| Home record | how often home clubs won regular-season games in earlier seasons; 50% at neutral sites |
| Better seed | how often the better seed won playoff games in earlier seasons; 50% in Super Bowls |

No seed file is on disk. Before the Super Bowl the better seed always hosts, so it is the listed home club.

**Shown without a verdict.** Scores and calibration for each group with intervals, and each single postseason.
**Exploratory.** The postseason scores without the backup-quarterback adjustment.

Nine comparisons are tested at 95% with no correction. The answer rests on the primary one.

## Smallest difference that matters

0.002 Brier and 0.005 log loss, the sizes issues 498 and 517 set for small groups of games.

**What 265 playoff games can detect.** From the published forecasts alone, about 0.016 Brier either way: eight times
the size that matters. Detecting 0.002 would take about 16,000 playoff games. So "cannot be told apart, too few
to judge" is the likely answer to the primary question, and it is not evidence that the two are equal.

## Intervals and checks

2,000 resamples, seed 535, whole blocks, both groups resampled together, three ways: the home club's season (736
blocks), the season (23 blocks, optimistic) and the single game (6,218). Each is crossed with: all games, without
2020, without neutral-site games, and each season left out in turn. Verdict words follow section 11 of the skill.

## What each result lets the site say

- **Worse:** regular-season accuracy must not be carried over to playoff forecasts without saying they were less accurate.
- **Better:** the site may say past playoff forecasts were not less accurate. It may not promise that for January.
- **Cannot be told apart:** the site may give the playoff record with its count, called a backtest. It may not say
  playoff forecasts are more, less or equally accurate.

## No untouched season

Issues 439 (2016 to 2025), 498 and 517 (all seasons) scored these games, and the constants were set on seasons
through 2025, playoff games included. All seasons are treated alike, there is no holdout stage, and every figure is a
backtest that may flatter the forecast. The 2026 postseason is the first untouched one.

## Scores already known

The primary difference itself, about 0.00195, follows from figures issue 517 published; so do the log loss
difference, both calibration slopes, the correct picks and the coin-flip comparison. The planning step also showed
that the third difference (beyond the forecasts' own expectation) is about -0.007. Not known: every interval, and every score
of the home and better-seed baselines. The full list is in the JSON.

## Checks on the work

- **Look-ahead test** on made-up seasons, running the functions the study calls.
- **Second derivation** in Python from the per-game file, sharing no function with the R code.
- **Game list:** every scored game checked against the schedule file by script; a seeded 30 playoff and 30
  regular-season rows read by hand.
- **Better seed:** the listed home club checked against seeds worked out by the repo's tiebreak code.
- **Independent review** by an agent that did not write the study.

## Amendment 1 (2026-12-29)

Before any score. Written while the script was being built; no real forecast had been rebuilt or scored.
The mark "too few to judge" is put only on a comparison that reads "cannot be told apart" and whose detectable size is
above the smallest difference. The JSON put it on every comparison with such a detectable size, which could mark a
comparison whose every range excludes zero. The detectable size is still printed for all of them.

## Amendment 2 (2026-12-29)

After the results were seen (`january_forecast_study_results.json`). It changes only `tools/january_forecast_check.py`,
the second derivation. Its first run read neutral sites from the schedule alone and disagreed with the study on the
home-record baseline. It now also reads the relocated games named in `config.R`, as production does. The study's code,
settings and results are the same before and after, so there is no second set of figures to report.
