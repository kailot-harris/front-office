# First-three-quarters forecast backtest: rules fixed before any forecast is scored (NBA_analytics#559)

Skill: stat-study v1.2. Written from `Q13_PHASE=rules Rscript tools/q13_forecast_study.R`, which
reads fit seasons only, computes no rating and scores no forecast. Machine-readable copy:
`docs/research/q13_forecast_rules.json`. The commit that adds this note is the point after which
no rule changes. The holdout seasons (2024-25, 2025-26) had not been loaded by this study when it
was made. Everything in this study is a **backtest**; nothing in it is a ledger forecast.

Branch note: this work starts from the head of PR NBA_analytics#557 (`0e3659c7`), which was open
and not on `main`, because it reuses `R/fourth_quarter.R` from that PR.

## The question
Does a team-strength figure built only from the first three quarters forecast NBA game results
better, out of sample, than the figures the production forecast uses now? Unit: the game.
Population: NBA regular-season games in the fit and holdout seasons below; postseason apart.

## What the production pre-game forecast uses (read from the code, not guessed)
The chain, from the published file back to its inputs:

1. `tools/build_forecast_ledger.R` writes `forecast_ledger.json` from
   `cache/prediction_accuracy_log.rds` (column `predicted_home_win_prob`).
2. That log is filled by `log_todays_predictions()` in `prediction_accuracy_logger.R`, which runs
   `tools/project_week_predictions.R` once a week (Tuesdays, for the Tuesday-to-Monday week). The
   game-day path (`tools/daily_forecast_logger.R`, #515) is switched off
   (`NBA_DAILY_FORECAST_ENABLED <- FALSE` in `config.R`).
3. The projector's forecast is
   `pnorm(margin / sqrt(11.8^2 + sd_home^2 + sd_away^2))` with
   `margin = ensemble_net_rating(home) - ensemble_net_rating(away) + 2.40 + schedule term`
   (home advantage 2.40 points, `MARGIN_SIGMA` 11.8; the schedule term is the two sides'
   travel-and-rest drag from `fatigue_travel_engine.R`; `sd` is each team's
   `rating_disagreement_sd`).
4. `ensemble_net_rating` comes from `cache/ensemble_team_ratings.rds`, written by
   `season_simulator.R` as a weighted blend of four team ratings, weights renormalised per team
   over the ones it has:
   - 0.35 **bottom-up**: `Net_Rating` in `projected_30_team_standings.rds`
     (`roster_bottom_up_engine.R`: player ratings summed over the projected rotation).
   - 0.25 **RAPM**: player ratings in `rapm_ratings.rds`, summed over a 10-man rotation.
   - 0.20 **shot quality and travel**: the bottom-up rating plus 0.60 x
     `regression_edge_pts` from `team_shot_quality.rds` plus a road-travel term.
   - 0.20 **style**: the bottom-up rating plus a term from `team_similarity_matrix.csv`.

So the production team-strength input is a **player-based blend**. It uses no team
points-per-possession figure, from any quarter, and no team win-loss record. The ledger's
`baseline_home_record` (season record shrunk by 5 wins and 5 losses, log5, previous season's
home win share) is a baseline printed beside the forecast, not an input to it.

What this means for the comparison: the production figure cannot be rebuilt for past seasons
without look-ahead (rosters, injuries and the fitted constants have no history; see the #515
backtest notes). It exists only as logged: the ledger's `genuine` rows for 2026-27. The
production comparison is therefore made on those games only, shown and not fitted, and the
verdicts over past seasons are against the home-record baseline and against the full-game figure.

## Seasons
- Fit: the 13 usable fit seasons of #556 (`fourth_quarter_rules.json`): 2006-07 to 2011-12,
  2013-14, 2017-18, 2018-19, 2020-21 to 2023-24. 2019-20 dropped by rule (no with/without run).
- Holdout, scored once: 2024-25 and 2025-26. Shown, never fitted: 2026-27.
- Play-by-play: the #556 download in that worktree's `cache/q4/` (read with `readRDS` only; the
  md5 of each fit-season file equals the one #556 recorded), and the project cache for 2025-26 and
  2026-27. This study downloads nothing.

## Games
Game checks, possession count, regulation-only sums and the garbage-time rule are those of #556
(`qf_team_games()` in `R/q13_forecast.R` repeats them and the fit phase checks its table equal
to #556's). Fit seasons hold 15,567 regular-season games in the files; 80 fail a game check and
15 are All-Star or other non-league games, leaving **15,472**. Postseason: 1,084 less 6, **1,078**.
The game result is the final running score, overtime included; the ratings use regulation only.
No final is tied in a fit season.

- Early games: a regular-season game where either team has played fewer than 20 games that
  season: 4,024 of 15,472. Later games: 11,448.
- No team has two games on one date in the fit seasons, so "games on an earlier date" and
  "games before this one" are the same thing.

## Candidate ratings
Each is net points per 100 possessions (points scored per possession minus points allowed per
possession) over the team's games **of the same season on a strictly earlier date**, regular
season and postseason alike. A team with no earlier game gets 0, the league mean of a net figure.

- **a** full game (regulation).
- **b** quarters 1-3.
- **c** full game with garbage time dropped: quarters 1-3 plus the fourth quarter up to the
  first play where the 25/20/15 rule in `R/fourth_quarter.R` triggers.
- **d** quarter 1.
- **a_shrunk, b_shrunk, c_shrunk, d_shrunk**: the rating times `n / (n + k)`, n the team's games
  so far. k comes from that candidate's reliability curve: odd/even games in date order within
  each team-season, the first n games of each half, n = 1 to 41, Pearson r across team-seasons
  (at least 30), and a least-squares fit of `r(n) = n / (n + k)` to the curve. The plain r at n
  per half is the reliability of an n-game figure, so `n / (n + k)` is the share of an n-game
  figure to keep. Fit seasons only; when a season is left out, its team-seasons are left out of
  the curve too.

Sensitivity runs, shown beside and given no verdict: a and b with possessions from the box-score
estimate (FGA + 0.44 FTA + TOV - OREB) instead of the event count; a and b as points margin per
game with no possession count at all. These answer the known limit that the event count is off
by 1 to 3 possessions in a third or more of the quarters hand-checked in #556.

## From rating to forecast
`P(home win) = plogis(intercept + slope x (home rating - away rating))`, intercept and slope by
logistic regression on regular-season games. The intercept is the home advantage.
- Fit seasons: leave one season out. The season's games are forecast with an intercept, slope
  and k fitted on the other 12 seasons.
- Holdout and 2026-27: intercept, slope and k fitted on all 13 fit seasons, written to
  `q13_forecast_frozen.json` and committed before the holdout is loaded.

## Baselines
- **coin_flip**: 0.5.
- **home_record**: the ledger's own function `baseline_home_record()` from
  `tools/build_forecast_ledger.R`, called with results from earlier dates only: each team's record
  so far shrunk by 5 wins and 5 losses, log5, shifted by the previous regular season's home win
  share. Those shares come from the previous season's games that pass the game checks (0.54 to
  0.62; table in the JSON); for 2020-21 the previous season has no play-by-play file and the
  share is from the team box-score cache, the ledger's own source. Five games of 2005-06 with a
  tied final score in the release are left out of that season's share.
- **production**: the ledger's `genuine` rows with a final result, 2026-27 only (see above).

## Scores and intervals
- Main: Brier score (mean squared error of the probability) and log-loss (probabilities clamped
  to 1e-6, as the prediction log does); calibration by fifth of the forecast. Secondary: accuracy
  (a forecast of exactly 0.5 scores half).
- Intervals: 95% percentile, game bootstrap with 2,000 resamples (games resampled whole, so every
  model is scored on the same resampled games), seed 559. Paired differences are candidate minus
  reference on the same resamples; a negative Brier or log-loss difference means the candidate
  scored better. The bootstrap does not refit the intercept, slope or k.
- Sets, each reported apart: all regular-season games; early games; later games; postseason.
  A set with fewer than 30 games is "too few to judge".

## Verdict rule
Per candidate, on regular-season Brier, against **home_record** and, separately, against
**a** (the full-game figure):
- **better** if the 95% interval of the paired difference is wholly below 0, **worse** if wholly
  above, **no different** otherwise.
- The verdict is read on the holdout seasons pooled and on the fit seasons (leave one season
  out). Same answer: that is the verdict. Different answers: both shown, and the stated verdict
  is "no different (checks disagree)".
- Early games, later games and the postseason are shown with their intervals and do not decide.

## Look-ahead tests
1. A seeded sample of 600 team-games has its ratings recomputed the slow way (filter the team's
   earlier dates, then sum) and compared with the walk-forward code.
2. Every sum on or after each season's median date is replaced by a random value and the ratings
   recomputed: no rating on or before that date may move.
3. A deliberately leaking control, **b_leak** (quarters 1-3 over the whole season, the game
   itself included), is scored beside the candidates to show what a leak would look like.

## Second derivation and checks
- Winners and home points against the team box-score cache (a different source), seasons from
  2018-19 on.
- The team-game table against #556's own cached table, column by column.
- The headline holdout Brier re-derived by a separate script that counts possessions with the
  per-play `possession_states()` in `R/live_possession.R` and takes winners from the box cache.
