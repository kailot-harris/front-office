# Rules: how fast older games fade in the team ratings (NFL_analytics#536)

Committed before any forecast with another fade was built or scored. Skill: stat-study v1.3 (the request named v1.2;
the skill says a rules commit made now follows the newest version). Seed 536. `game_fade_rules.json` is the
machine-readable copy, with every data file's size and md5. Research only: nothing here changes the pipeline,
`config.R` or the site.

**Question.** How quickly should older games lose weight in the team ratings, and does a rating tuned that way
forecast later games better than today's?

**What counts as an answer.** One of the skill's section 11 phrases for the primary comparison, with its interval, and
whether one fade rate is settled or not. "Cannot be told apart" is an answer.

**Unit and games.** A game. Completed games with a winner, 2008 to 2025: 4,673 regular season (the answer) and 210
postseason (apart). 14 ties are not scored. 2026 is neither fitted nor scored.

## The fades

Today a club's rating is the plain average of its last four games, and a fifth game counts for nothing. `config.R`
calls that window a starting placeholder that was never tuned. The grid is fixed here and is not a search:

| Version | Weight of a game | About as many games as a plain average of |
|---|---|---|
| Production | last 4 alike, older 0 | 4 |
| Half-life 1 | halves every game | 3 |
| Half-life 2 | halves every 2 games | 6 |
| Half-life 4 | halves every 4 games | 12 |
| Half-life 8 | halves every 8 games | 23 |
| Half-life 16 | halves every 16 games | 46 |
| No fade | this season's games alike, earlier seasons 0 | all played this season |

Production and the half-lives run across seasons. Under "no fade" a club's rating before its first game of a season is
last season's average. Playoff games count, as today.

**What changes.** Only the two expected-points averages. The ridge half is trained again for each version on earlier
seasons only. The Elo half (scores only) and the quarterback adjustment stay.

**Known limit.** Elo is half the forecast and has its own fade, its step size, which was tuned on these seasons. It is not
varied, so differences will be small.

## Fitting and scoring

For each season S from 2008 to 2025 the fade is the version with the lowest mean Brier score on regular-season games of
2004 to S-1. Production is one of the seven, so "keep today's" can be picked. A gate stops the run if a game of S or later
reaches the pick. Fitting starts in 2004: 2003 has no earlier season to train on and is forecast by a simpler formula
whose constants were set for the four-game window.

## Comparisons

**Primary.** Mean Brier score, regular season, picked fade minus production. Below zero means the picked fade was better.

**Secondary (21).** Picked fade: log loss; ratings half alone; early (weeks 1 to 6), middle (7 to 12) and late (13 on)
regular season; postseason, Brier and log loss. Each of the six other versions, fixed: Brier and log loss. No fade against
production, "full season or hot finish": late regular season, and postseason, Brier and log loss.

**Shown without a verdict.** Brier, log loss, correct picks and calibration of every version, by part of season and
postseason; the primary difference by season.

22 comparisons are tested at 95% with no correction. The answer rests on the primary one.

**Is the rate settled?** Only if one version is picked for all 18 scored seasons and in at least 95% of block resamples of
2004 to 2025, under both block choices. Otherwise: no one rate can be named. The shares are shown season by season.

## What would mean "change nothing"

Any primary verdict other than "better" keeps the four-game window, as the no-change default. A fixed version that reads
"better" when the primary does not is a lead for new seasons, not a reason to change.

## Smallest difference that matters

Regular season and its parts: 0.0005 Brier, 0.0012 log loss. Postseason: 0.002 and 0.005. Issues 498, 517, 527 and 528
used the same.

## Intervals and checks

2,000 resamples, seed 536, whole blocks, two ways: the home club's season (576 blocks) and the season (18 blocks,
optimistic). Each is crossed with: all games, without neutral-site games, and each season left out in turn (2020 among
them). Checks drop scored games; the picks are not made again. "Too few to judge" is added when a comparison cannot be told
apart and its detectable size is above the smallest difference.

## No untouched season, and scores already known

Issues 439, 484, 498, 517, 527, 528 and 535 scored these games, and production's constants were set knowing seasons
through 2025. There is no holdout, every figure is a backtest, and this is one more look. Known before these rules:
production's scores (regular season Brier 0.22079, log loss 0.63193; postseason 0.22274, 0.63615; 2003 to 2025), its Brier by
season, and the window study of issue 227: longer windows followed later margins better, but added nothing beyond Elo. No
score of this forecast under another fade was known, computed or found.

## Data

27 files already on this machine: schedule, team efficiency per game, rest, and depth charts 2002 to 2025. They are the
bytes issues 527 and 528 used. The columns needed are there: team, season, week, date, expected points per play on offence and
allowed on defence. Expected points come from nflverse play-by-play. No Pro Football Reference figure is used, and
nothing is downloaded. Seen before these rules: file sizes and counts of games only.

## Checks on the work

- The production forecast must match the published one of issue 517 to six decimals, or the script stops before scoring.
- Look-ahead test on made-up seasons, running the functions the study calls, the pick included, with a planted leak that
  the test must catch.
- Second derivation in Python, sharing no function with the R code but the file reader.
- Hand-check of a seeded 30 games.
- Independent review by an agent that did not write the study.

## Correction to the text (2026-12-30, 20:46), after the results were seen

A count only; no comparison, setting or line of code changes. The list of secondary comparisons above, and in the JSON,
holds 22 entries, not 21. With the primary one, 23 comparisons are tested, not 22.

## Clarification to the text (2026-12-30, after the results and the independent review)

No comparison, setting or line of code changes. The descriptions above of what older games count for ("a fifth game
counts for nothing", "earlier seasons 0") hold for the current rating only. In production and in every version the
forecast also uses last season's closing rating, all season long.
