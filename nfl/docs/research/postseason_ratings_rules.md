# Rules: playoff games in the power ratings (NFL_analytics#517)

Written and committed before any score was computed for this study. Skill: stat-study v1.3. Seed 517.
Base: `origin/main` at `db3bffe603cdcb10552b3c5ee970ea9ae59c0eab`. The machine-readable copy, with every
data file's size and md5, is `postseason_ratings_rules.json`. Research only: nothing here changes the
pipeline, `config.R` or the site.

**Question.** Do our power ratings make better pre-game win chances when playoff games are part of the
ratings, or when the ratings use regular-season games only?

**Games scored.** Completed games with a decided winner, seasons 2003 to 2025. From the per-game file of
the issue 498 study (same model, same data files) that should be 6,218 games: 5,953 regular season, of
which 1,429 in weeks 1 to 4, and 265 postseason. The 14 ties are not scored but still update ratings. Every
variant is scored on the same games; the script stops if they differ. 2026 is neither fitted nor scored.

## Variants

Today no rating input looks at season type, so today's rule already treats a playoff game as an
ordinary game. The issue's first two variants are therefore the same one.

| Name | Playoff games are... | Role |
|---|---|---|
| A | ordinary games in every input: production as it stands | baseline |
| B | left out of every input (regular season only) | **primary, against A** |
| C1 | left out of Elo updates only | exploratory |
| C2 | left out of the efficiency window, games played and prior-season rating only | exploratory |
| C3 | left out of the ridge training rows only | exploratory |
| D1 | weight 1/3 in every input | exploratory |
| D2 | weight 2/3 in every input | exploratory |

What a weight `w` for playoff games means (A is `w` = 1, B is `w` = 0; regular-season games are always 1):

- **Elo:** the rating change after a playoff game is multiplied by `w`. The game is still forecast from the
  ratings before it. Season carryover is unchanged.
- **Efficiency window:** the rolling figure is `w` times today's figure (last four games of any type) plus
  `1 - w` times the mean of the last four regular-season games. The prior-season rating and the league
  averages are built from that figure the way production builds them.
- **Games played:** regular-season games plus `w` times playoff games. This changes playoff forecasts only.
- **Ridge training rows:** a playoff game has weight `w`; at 0 the row is dropped.

Two weights and three single routes are all that will be run. No other weight will be tried, including
weights above 1, and no weight is picked by its score.

**Same for every variant.** The neutral-site rule on `origin/main` (pull request 499); the backup-quarterback
adjustment; the 50/50 blend; the plays-per-game scale; and every constant (K 28, shrinkage 3.6, sigma 12.60, home
terms 1.93 and 48, carryover 2/3, four-game window). Nothing is refitted.

## Comparisons

**Primary.** Mean Brier score, B minus A, all scored games. Below zero means regular season only scores
better. All games are used because the choice is one rule for the whole model.

**Secondary, all B minus A.** Log loss on all games, then Brier and log loss separately on regular-season
games, postseason games, and weeks 1 to 4 of the following season.

**Exploratory.** C and D minus A in the same groups, and B minus A with five other ridge fold seeds (518 to
522), because dropping rows reshuffles the ridge folds and could move scores by itself.

Calibration (slope, intercept and a ten-group table) and accuracy are shown for A and B in each group
without a verdict.

**Several tests.** The decision rests on one primary comparison at 95%. The seven secondary intervals
are also 95%, are not corrected, and can only block a change, never cause one. The five exploratory variants use
99% intervals (5% divided by five) and are always called "exploratory", never "better" or "worse". With 265
playoff games there is not enough data to choose between them. With 2,000 resamples each end of a 99%
interval rests on about ten of them, so it is rough.

## Smallest difference that matters

| Group | Brier | Log loss |
|---|---|---|
| All games, regular season | 0.0005 | 0.0012 |
| Postseason, weeks 1 to 4 | 0.002 | 0.005 |

0.0005 is the size the issue 498 study set, below which nobody reading the site would notice. Weeks 1 to 4
are about a quarter of the games, so 0.002 there is the same total. Postseason uses 0.002 as issue 498 did
for its small group. Log loss moves about 2.4 times as far as Brier in this model, so its sizes are scaled by that.

Most forecasts should barely move, so a gain of 0.0005 over all games is a high bar, and "cannot be
told apart" is a likely answer.

## Intervals and checks

2,000 resamples, seed 517, resampling whole blocks, three ways:

- the home club's season (736 blocks);
- the season (23 blocks, labelled optimistic);
- the carry-over year (24 blocks, labelled optimistic): week 5 of one season to week 4 of the next, which keeps a
  postseason with the early games it feeds into.

Each is crossed with three checks: all games, without 2020, and each season left out in turn. Verdict words are
the skill's exact ones, and "better" or "worse" needs every combination to agree. "Cannot be told apart" is
always given with the detectable size. If that size is above the smallest difference for a group, the write-up
adds "too few to judge".

## What each result means

- **Adopt regular season only:** the primary reads "better" and no secondary reads "worse" in either form. Even then
  the recommendation is to score it forward on games not yet played before changing anything.
- **Keep today's rule:** the primary reads "worse" in either form, or "better, by less than the difference that
  matters", or "better" with a secondary that reads "worse".
- **Cannot tell:** the primary reads "cannot be told apart" in any form. Today's rule stays because it is the no-change
  default and the owner's stated choice, not because it was found better. If every interval of the primary lies
  within 0.0005 of zero, the write-up also says the two rules score within 0.0005 of each other.

C and D cannot lead to "adopt". At most they lead to a new study with its own rules.

## No untouched test season

K, the shrinkage constant and sigma were all set on seasons through 2025 with playoff games in the ratings,
and scores for A on every season here were already known. So A was tuned on the games it is scored on, and B, C and D
run with constants chosen for A. That may well favour A, but the size, and even the direction, cannot be measured here.
There is no holdout stage because no season would be a real one.

What can still be concluded:

- the scores compare the rules **with today's constants**, which is the choice in front of the owner;
- "worse" for B would not show that regular-season-only ratings are worse in general, since B was not
  given its own constants;
- "better" for B would be a reason to test it on new games, not proof of a gain on future ones.

Games played after this commit are the first untouched ones: the 2026 postseason and the 2027 season.
Scoring them is outside this study.

## Scores already known

- A, game by game, 2003 to 2026: `neutral_home_term_study_games.csv` (issue 498, `p_new`).
- Production harness, 2003-2025, n = 5,548: Brier 0.2223, log loss 0.6353, accuracy 0.6406.
- The derivations of sigma, K and the shrinkage constant, and the figures of issues 110, 439 and 484. All
  are in the JSON or the file it names.
- Production's published figures for 2025 and 2026.
- No score of B, C or D. Stage 1 of this study only counted games.

## Data

27 files, listed in the JSON: the copies used by the issue 498 study, without the 2026 depth charts. The
script reads them from a folder named by an environment variable, stops if one is missing or has a different md5, and
downloads nothing. No Pro Football Reference data is used.

- The ratings file includes 2026 games. They reach the scored seasons only through the average number of plays per
  game, a scale taken over the whole file as in production's backtest, and it is the same for every variant.
- The backup-quarterback adjustment covers regular-season games only, because the starter table has no playoff
  rows. Playoff forecasts get no adjustment in any variant; the live model can apply one.

## Checks on the work

- **Baseline:** the study's own weighted functions at `w` = 1 must give production's forecasts from the unmodified
  functions, game by game. A must also match `p_new` for 2003 to 2024 to the file's six decimals.
  2025 can differ, because the reader for that season's depth charts changed (issue 489).
- **Look-ahead:** a test runs the study's own functions on synthetic games, changes later results, and requires
  every earlier forecast to stay the same. It also changes a playoff result and requires B not to move and A to move.
- **Second derivation:** B's ratings and the headline differences are worked out again by separate code that
  shares only the file loader.
- **Rehearsal:** synthetic games in tests only.

## Kept apart from the track record

The study grades playoff games only in its own files under `docs/research/`. It does not call the exporters, the
accuracy history or the prediction log, and does not change which games the published track record counts
(regular season only, issue 506).

## Correction, 2026-12-28

Added after the study run, with every result seen. The text above is as first committed and is not edited.

- **What the rules said:** the backup-quarterback adjustment covers regular-season games only, because the starter
  table has no playoff rows, and playoff forecasts get no adjustment in any variant.
- **What is true:** 15 of the 265 scored playoff games got one, all in the wild-card round. In 17 of the 23 scored
  seasons (2007 to 2013 and 2015 to 2024) the depth charts carry one extra week labelled regular season, with the
  same week number as the wild-card round, so the starter table does have rows for some of those clubs.
- **How it was found:** in the study's own counts, after the run.
- **What changes:** no score, range or verdict. The adjustment is the same in every variant, the code was not
  changed, and nothing was run again. The other 250 playoff games got none.
