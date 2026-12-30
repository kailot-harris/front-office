# Rules: lopsided late plays in the team ratings (NFL_analytics#528)

Committed before any forecast without these plays was built or scored. Skill: stat-study v1.3. Seed 528.
The machine-readable copy, with every data file's size and md5, is `garbage_time_rules.json`; it holds the
exact definitions. Research only: nothing here changes the pipeline, `config.R` or the site.

**Question.** Do our team ratings forecast later games better when plays from lopsided late-game situations are left
out or count for less?

**What counts as an answer.** One of the skill's verdict phrases for the primary comparison, with its interval.
"Cannot be told apart" is an answer.

**Units.** A game for the forecasts; a team-season for the plays left out.

**Games.** Completed games with a winner, seasons 2003 to 2025: 5,953 regular season (the answer) and 265 postseason
(reported apart). 14 ties are not scored. 2026 is neither fitted nor scored.

## What a lopsided late play is

Read from the quarter and the score before the snap, in the game the play belongs to. A forecast uses earlier games
only, so nothing about the forecast game is involved, its result least of all.

| | Quarter | Points apart | Why |
|---|---|---|---|
| **A, main** | 4th or overtime | more than 16 | `GARBAGE_TIME_ABS_SCORE_DIFF` in `config.R`; production uses it for pass-rate figures, never for the ratings |
| B, stricter | 4th or overtime | more than 24 | one more score |
| C, looser | 4th or overtime | more than 8 | one score fewer |
| D, earlier | 3rd or later | more than 16 | a longer stretch of the game |

**Not tested: win probability and time left.** The issue names them as an example. The cached play-by-play has neither
field, and nothing may be fetched. Quarter and score answer the question as asked.

## Versions of the forecast

Production is half ratings (a ridge model on expected points per play, last four games) and half Elo (scores only),
plus the quarterback adjustment. Only the expected-points averages change. The ridge half is trained again for each
version, on earlier seasons only. Production's own functions are used unmodified, and the production version must
match the published forecasts of issue 517 to six decimals or the script stops before scoring.

Seven versions: A, B, C and D left out; A at half weight; A left out of the offence rating only; A left out of the
defence rating only. All are reported. None is picked after scoring.

**Known limit.** Elo never sees plays, so half the forecast cannot move. Differences will be small.

## Comparisons

**Primary.** Mean Brier score on regular-season games, A left out minus production. Below zero means the forecasts
without those plays were better.

**Secondary (17).** The same for log loss; the same for the ratings half alone; the other six versions against
production, Brier and log loss; offence only against defence only, Brier; and A left out on playoff games, Brier and
log loss, where too few games to judge is the likely result.

**Shown without a verdict.** Calibration, correct picks and size of the change for every version; the primary
difference by season; plays left out under each definition; plain and adjusted expected points per play by
team-season, never ranked.

Eighteen comparisons are tested at 95% with no correction. The answer rests on the primary one.

## Smallest difference that matters

Regular season: 0.0005 Brier, 0.0012 log loss. Postseason: 0.002 and 0.005. These are the sizes issues 498 and 517 set.

## Intervals and checks

2,000 resamples, seed 528, whole blocks, two ways: the home club's season (736 blocks) and the season (23 blocks,
optimistic). Each is crossed with: all games, without 2020, without neutral-site games, and each season left out in
turn. Verdict words follow section 11 of the skill. "Too few to judge" is added where a comparison cannot be told
apart and its detectable size is above the smallest difference.

## No untouched season

Issues 439 (2016 to 2025), 484, 498, 517 and 535 scored these games, and the constants were set on seasons through
2025. All seasons are treated alike, there is no holdout stage, every figure is a backtest, and this is one more look
at the same games.

## Scores already known

Production's own: regular season Brier 0.22079, log loss 0.63193, 3,828 of 5,953 correct; postseason 0.22274,
0.63615, 174 of 265. No score of any version without these plays was known, computed or found in the repo.

## Data seen before these rules

Counts only, on 2026-12-29. No forecast was built and no score worked out.

- The cached play-by-play has 25 columns and every game of 2002 to 2025. No play is listed twice. 0 plays feed
  the ratings.
- Plays that feed the ratings, by definition (share of all; team-seasons' range on offence):
  A 68,310 (6.3%; 0.2% to 14.8%), B 24,116 (2.2%; 0% to 10.1%), C 146,541 (13.6%; 5.7% to 21.9%),
  D 117,595 (10.9%; 1.6% to 24.1%). No team-game loses all its plays; the fewest left on offence is 19 (D).
- 187 rows that feed the ratings have no score, one a game, 2002 to 2018. All are the row that opens the game, in the first
  quarter. Production counts them, so they stay in every version, and they are never late.
- The score before the last play equals the final margin in 6,018 of 6,727 finished games (2026 included), as it should
  except where the last play scored.

## Checks on the work

- **Look-ahead test** on made-up seasons, running the functions the study calls.
- **Second derivation** in Python from the exported plays, sharing no function with the R code but the file reader.
- **Hand-check** of a seeded 30 plays (15 marked late under A, 15 not) against the plays around them.
- **Independent review** by an agent that did not write the study.

## Amendment 1 (2026-12-29)

Before any score; no forecast had been built. The number of plays that feed the ratings, 2002 to 2025, was written as 0 by
a slip in the script that filled it in. It is 1,076,951. The study's own guard caught it and stopped. The shares above were
worked out from the right number and do not change.

## Correction after the results (2026-12-29, evening)

Every score had been seen. Nothing in the test changes. The text above says issues 498 and 517 set the four sizes. Issue 517
used all four; issue 498 set only Brier sizes (0.0005 for all games, 0.002 for neutral sites). The JSON has the same slip and
is left as it was. Amendment 1 was committed at 19:05 EST; the first scores were written after that, by the run on that commit.
