# Missing-players forecast study: rules fixed before any forecast is scored (NBA_analytics#569)

Skill: stat-study v1.2. Written alongside `ABS_PHASE=rules Rscript tools/absence_forecast_study.R`,
which reads the fit seasons and 2026-27, builds the absence tables, the data checks and the
hand-check lists, and scores no forecast. Machine-readable copy: `docs/research/absence_forecast_rules.json`.
The commit that adds this note is the point after which no rule changes. The holdout seasons
(2024-25, 2025-26) are not loaded by the rules phase. Everything here is a **backtest**; nothing
in it is a ledger forecast.

Branch note: this work starts from the head of PR NBA_analytics#560 (`edb38ab3`, branch
`research/q13-forecast-559`), which is open and not on `main`, because it reuses
`R/q13_forecast.R` and #559's saved forecasts. No file of that PR is edited.

## The question
How wrong is a results-based team rating when key players are missing, and does knowing who is
out improve the forecast? Unit: the game. Population: NBA regular-season games of the #559 fit
seasons (13), holdout seasons (2024-25, 2025-26) and 2026-27 (shown only); postseason apart.

## What has already been studied, and what is new here
NBA_analytics#547 (`docs/research/injury_forecast_signal_study.md`) added the morning official
injury report to a point-in-time team rating for 2024-25 and 2025-26 and found a small Brier gain.
That study needed the report. This one measures absence from who actually played, which exists
for every season back to 2006-07, and asks how much of the reference rating's error sits in
games with absences, using #559's reference and design.

## Absence, without look-ahead
- Source: play-by-play (the #556 download for fit seasons; the project cache for 2025-26 and
  2026-27). Player box scores are used only as a check (they exist from 2023-24).
- A player **appeared** in a game if his id is on any play of it. Seconds on the floor come from
  substitutions and period-start lineups (`ab_player_games()` in `R/absence_forecast.R`).
- **Weight**: his seconds over the team's player-seconds in the team's games of the same season on
  a strictly earlier date (postseason games count as earlier games for postseason forecasts).
- **Regular**: weight at least **0.05** (about 12 minutes a game), and the team has played at
  least **3** earlier games; otherwise the team-game has no regulars and a missing share of 0.
- **Absent**: a regular who did not appear, unless his most recent appearance before this date
  was for another team (he has left the roster; counted apart as `left_roster`).
- **Missing share**: the summed weight of absent regulars. **Missing-share difference** = away
  minus home (positive: the away side is missing more).
- This is an **upper bound** on what a pre-game model could know: who sits is not always known
  before tip-off (late scratches, minutes limits, blowouts where a regular does not enter).

## Player value (variant 2)
On-floor plus-minus per 48 minutes over the team's earlier games, shrunk toward 0 by adding 500
minutes of zero (`2880 * pm / (secs + 30000)`), minus the team's own net per 48 over the same
games. The value-weighted missing figure is the sum over absent regulars of weight times value.
Why this one: it needs only the score and who was on the floor, so it is computable for every
season from play-by-play with no fitted constants, and it uses earlier games only. It is noisy
and shares credit among teammates; it ignores who the minutes came against. The shrinkage
constant is set here, not tuned.

## Stricter version
`data/history/injury_history.csv` holds report snapshots with `saved_at` timestamps for
2026-12-14 to 2026-12-18 only. On those dates an absent regular counts only if listed `Out` for
that date in a snapshot saved before his game's tip. Coverage is reported; too few games to
score. (The `#515` backfill reports for earlier 2026-27 dates carry no save time and are not used.)

## Models
`P(home win) = plogis(b0 + b1 D + ...)`, D = #559's `a_shrunk` difference
(`n/(n+k)` times the full-game net rating per 100 possessions, home minus away), fitted by
logistic regression on regular-season games.
- **ref**: b0 + b1 D (the #559 reference; checked equal to #559's saved forecasts).
- **miss**: ref + b2 x missing-share difference.
- **value**: miss + b3 x value-weighted difference.
- **miss_leak** (fit seasons only, shown, no verdict): `miss` with weights from the whole season,
  this game included, to show what a leak looks like.
Fit seasons: leave one season out (k and coefficients from the other 12). Holdout and 2026-27:
k and coefficients from all 13 fit seasons, written to `absence_forecast_frozen.json` and
committed before the holdout is loaded.

## Scores, intervals, verdicts
- Brier and log-loss (clamped at 1e-6); accuracy secondary. Calibration by fifth of the forecast
  and by fifth of the missing-share difference.
- Intervals: 95% percentile, 2,000 resamples, seed 569, two ways: by game, and by **week block**
  (Monday-start weeks resampled whole, because a team's absences persist across nearby games).
- Verdict per variant on regular-season Brier, **week-block** interval of the paired difference:
  better if wholly below 0, worse if wholly above, else no different. Read on the holdout pooled
  and on leave-one-season-out; if they disagree: "no different (checks disagree)". Comparisons:
  miss vs ref, value vs ref, value vs miss.
- Descriptive: error (home win minus forecast) of each model by bin of the missing-share
  difference: <= -0.20, -0.20 to -0.10, -0.10 to -0.03, within 0.03, 0.03 to 0.10, 0.10 to 0.20,
  >= 0.20. A set or bin under 30 games is "too few to judge".
- Postseason and the large-gap subset (|difference| >= 0.10) are shown and do not decide.

## Production comparison (2026-27, shown only)
The forecast ledger's `genuine` rows with a result, matched to the play-by-play games. Parts:
all; small gap (|difference| < 0.10); large gap (>= 0.10); home missing more by >= 0.10; away
missing more by >= 0.10. In each: production's Brier, `ref`'s and `miss`'s, paired intervals.

## Look-ahead tests
1. 300 seeded team-games' missing shares recomputed the slow way (filter earlier dates, sum).
2. Seconds and plus-minus on or after each season's median date scrambled: no share or value
   before that date may move.
3. The leaking control above.

## Checks
- Play-by-play minutes and appearances against the player box score (2023-24, automated check).
- Period-start lineup counts (exactly five on the floor) per season.
- Hand-check: 30 seeded regular-season games from 2023-24 and 30 from 2026-27, each listed
  absent regular read against the box score (`absence_forecast_handcheck_list.csv`).
- Second derivation of the headline from the saved per-game CSV by a separate script.
