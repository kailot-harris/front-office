# Rules: turnover luck (NFL_analytics#527)

Committed before any reliability figure, variance split or forecast score was computed. Skill: stat-study v1.3.
Seed 527. `turnover_luck_rules.json` is the machine-readable copy: exact definitions, counts, and every data file's
size and md5. Research only: nothing here changes the pipeline, `config.R` or the site.

**Question.** How much of a team's turnover margin carries over, and which of this season's teams owe wins to
takeaways that history says will not repeat?

**What counts as an answer.** For each part of turnover margin: rank, early read or do not rank, and "mostly chance",
"mostly lasting" or "cannot tell". For the forecast: one of the skill's section 11 phrases. "Do not rank" and
"cannot be told apart" are answers.

**Units and population.** Team-half-seasons and team-seasons, regular season, 1999 to 2025: 6,964 games, 861
team-seasons. Three games of 1999 and 2000 are not in the source, so six team-seasons have 15 games. The forecast
part uses the 2003 to 2025 games production can rate. The 2026 season is shown, never fitted.

## What counts as a turnover, and as luck

- **Turnover:** an interception (charged to the team with the ball) or a fumble lost (charged to the team that fumbled
  first). Special teams count. This is the convention the momentum board already uses.
- **Loose ball:** a fumble that did not go out of bounds, so someone recovered it.
- **Turnover luck:** a count minus what the league rate would give for the same games, loose balls, attempts or plays.
  It names a difference from average, not a cause.

## Measures

Per game: turnover margin, takeaways, giveaways, interceptions thrown and caught, own fumbles, fumbles forced, own
fumbles lost, opponent fumbles recovered. Per 100 passes: interceptions thrown and caught. Shares: loose balls
recovered, all, own and opponent. Point difference per game is a yardstick, not a turnover measure.

The main figure is adjusted: each value minus its season's league average. Recovery shares are compared with the
league rate for each kind of loose ball (pass, run, other plays, or lost by the defence). Plain values stand beside it.

## Reliability

**Primary.** The split-half curve of turnover margin per game, and the first games per half where it reaches 0.7
(rank) and 0.5 (early read). Smallest difference: 2 games of minimum.

Odd against even games, 1 to 8 a half, Pearson r over team-seasons, at least 30 units a point. The bars apply to the
plain r at n games a half, and n is the minimum. Spearman-Brown is shown, labelled. Also: the first 8 games against
the rest, one season against the franchise's next, and the variance split. The other measures are secondary.

**Variance split.** "Mostly chance" needs the whole 95% interval of the chance share above 50%; "mostly lasting" all
below; anything else is "cannot tell". Turnover margin is also split for 2002 to 2013 alone, the years of an outside
figure that this study re-derives and does not cite.

## Forecast

The walk-forward production forecast is rebuilt with production's own functions. It must match the published issue 517
forecasts to six decimals, or the script stops before scoring. Four versions change only the ratings' expected points:

| Version | Set to the league rate |
|---|---|
| Recoveries (main) | who recovers a loose ball, by kind |
| Fumbles | the offence's fumbles lost, per play |
| Interceptions | interceptions, per pass thrown |
| Turnovers | the last two together |

Rates and points per event for a season come from the three seasons before it only. All versions are reported whatever
the reliability part finds, and none is picked after scoring. The answer to "does replacing it help" reads only the
versions whose part turns out mostly chance.

**Known limit.** Half the forecast is Elo, which sees scores and not turnovers, so it cannot move.

**Comparisons (20).** Each version minus production: Brier and log loss, regular season and postseason, and Brier for the
ratings half alone. The main one is recoveries, Brier, regular season. No correction for 20 looks.

**Smallest difference.** 0.0005 Brier and 0.0012 log loss; 0.002 and 0.005 in the postseason, as issues 498, 517, 528 and
535 used.

## Intervals and checks

Seed 527. Reliability: 1,000 resamples of team-seasons (861), and of seasons (27, optimistic); year to year uses
franchises (32) and seasons. Forecast: 2,000 resamples of the home club's seasons (736) and of seasons (23,
optimistic).

Checks. Reliability: without 2020, 2002 on, and each season left out in turn for turnover margin. Forecast: without 2020,
without neutral sites, each season left out in turn.

## This season's teams

A list in alphabetical order, never ranked: games, wins, margin, loose balls, recovered, expected, and wins tied to
them. A second wins figure adds every one of the four parts (interceptions thrown, caught, own fumbles lost, opponent
fumbles recovered) that never reaches 0.5 and is mostly chance.

Wins = turnovers above the league rate x points per turnover (2023 to 2025) / points per win (slope of wins on
point difference, team-seasons 1999 to 2025).

## Data

- **1999 to 2025 play-by-play:** 27 season files from the nflverse-data release (CC BY 4.0), 406,685,654 bytes, fetched
  2026-12-29 with the owner's permission into this study's own ignored folder. The NFL owns the underlying data.
  26 files match the published SHA-256; the 1999 file has none published, so only its size was checked.
- **The pipeline's cache, read only:** plays 2002 on, schedule, ratings, rest, depth charts, 2026 plays.
- **Do the two agree?** From 2002 to 2025 every interception and fumble lost is the same, play by play. Expected points
  are not: the cache holds another version of that model (correlation 0.96 to 0.99 in four seasons checked). So turnover
  fields come from the fetched files, and expected points in the forecast come from the cache.

## Seen before these rules

Counts only: per season, interceptions, fumbles, forced, lost, out of bounds, two-fumble plays, fumbles by play type,
missing values, duplicates (none); average expected points of an intercepted pass in four seasons; the same turnover
totals for 2026 so far. No team's figure, no correlation and no score.

**Already known.** Production's own scores on these games. Earlier studies here found that fumble recovery and turnover
margin did not settle in short windows (`rolling_window_study.md`). No season is untouched: seven earlier studies used
seasons from 2002 on, and production's constants were set knowing seasons through 2025. There is no holdout, and every
forecast figure is a backtest. Issue 528 scores the same games with another change to the same ratings; its results
were not read before these rules.

## Checks on the work

- Look-ahead test on made-up seasons, running the functions the study calls.
- Second derivation in Python from exported plays, sharing no function with the R code but the file reader.
- Hand-check of a seeded 30 fumble or interception plays from 1999 to 2025 and 30 from 2026, against the play text.
  Only field values and verdicts are written down.
- Independent review by an agent that did not write the study.

## Amendment 1 (2026-12-29, 20:30 EST)

Written after every result, the write-up's draft and the independent review had been seen. The rules above are unchanged.

- **Season blocks added.** The rules set season blocks for all agreement figures; the script had left them out for the
  first eight games against the rest. They are now worked out there and in the second derivation. The change adds two
  columns and is not meant to alter any earlier figure; the write-up says whether any changed.
- **"Too few to judge".** The script adds these words to "cannot be told apart" when the detectable size is larger than
  the smallest difference that matters. The code did this before any score (46a4d6bf), but these rules did not say so.
- **Earlier changes, listed here for completeness.** 509939d4 fixed a crash before any result was printed. aa782a2f
  made the second derivation read blank team names as missing, after its first comparison; the study was not changed.
  The draw of plays the fields may miss, and the counts of muffed kicks, were added after the results. They change no figure.
- **Correction:** this heading first gave 20:35, a mistyped time; it now gives the time of the commit (e35b98f0).
