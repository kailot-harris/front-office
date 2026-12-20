# Home advantage by season and team, and an Elo-style home term: rules fixed before any forecast is scored (NBA_analytics#561)

Skill: stat-study v1.2. Written from `HA_PHASE=rules Rscript tools/home_advantage_study.R`, which
reads fit seasons only, fits nothing and scores no forecast. Machine-readable copy:
`docs/research/home_advantage_rules.json`. The commit that adds this note is the point after which
no rule changes. Everything in this study is a **backtest**; nothing in it is a ledger forecast,
apart from question 4, which reads the ledger's genuine rows.

Branch note: PR NBA_analytics#560 (#559) was open and not on `main` when this began, so this
branch starts from its head (`813e4a8156471ac739c24a92bf81f0d0ad8f33bb`) to reuse
`R/q13_forecast.R` and #559's committed tables. None of #559's files is edited.

**The holdout is not blind for home advantage.** #559 had already scored 2024-25 and 2025-26 and
its write-up printed the league home win shares (54.9% in those two seasons, 50.9% so far in
2026-27); the brief for this study repeats them. No forecast of this study has been scored on
them, but the reader should weigh the holdout verdicts knowing the headline drop was seen first.

## Questions
1. How large is home advantage each season, league-wide, in win share and in points margin per
   game? Is the fall a trend or a step? 2020-21 (limited crowds) is reported apart.
2. Is a team's own home advantage a repeatable trait?
3. Does a home term that moves with results forecast better, out of sample, than a fixed one?
4. What would the production forecast's Brier score have been in 2026-27 with a smaller home term?

Units: the game (1, 3, 4); the team-season (2). Population: NBA regular-season games; postseason
apart.

## Seasons and games
- Fit: the 13 usable fit seasons of #556 and #559 (2006-07 to 2011-12, 2013-14, 2017-18, 2018-19,
  2020-21 to 2023-24); 2019-20 dropped by rule. Holdout, scored once: 2024-25 and 2025-26.
  Shown, never fitted: 2026-27.
- Game checks and team-game tables are #559's `qf_team_games()`; the rules phase checks every
  fit season's table is identical to #559's cached one (it is: 13 of 13). 15,472 regular-season
  and 1,078 postseason games in the fit seasons (4,024 early, 11,448 later; "early" = either team
  has played fewer than 20 games).
- Margin = the final score, overtime included (home minus away). No possession count is used in
  any home-advantage figure, because event-counted possessions are off by 1 to 3 in a third or
  more of the quarters hand-checked in #556. Team strength (`a_shrunk`) is #559's figure, which
  does count possessions; it is the same in every variant.
- Question 1 also reports 2019-20 from the team box-score cache (no play-by-play file), split at
  the 2020-03-11 suspension into the part before and the bubble games, and repeats every season
  from 2018-19 on from the box-score cache as a second source.

## Question 1
Per season: games, home wins, win share, mean home margin, each with a 95% interval from a game
bootstrap and from a date-block bootstrap (all games of a date resampled together), 1,000
resamples. Trend or step: season means (weighted by games), 2020-21 and 2026-27 left out, three
models (constant; straight line in the season; one step at the season that fits best) compared by
leave-one-season-out error, the step's season chosen again inside each fold.

## Question 2
Trait: a team-season's mean home margin minus its mean road margin (team strength cancels;
halved, it is the team's own home advantage in points against a neutral floor).
- Within season: home games and road games each split odd/even in date order; half A is the first
  n odd home and n odd road games, half B the even ones; Pearson r across team-seasons at n = 1 to
  20 per half (at least 30 team-seasons). Bars: rank at r >= 0.7, early read 0.5 to 0.7, hidden
  below 0.5 (plain r; Spearman-Brown shown, labelled).
- Across seasons: the team's figure minus that season's league mean, season s against s+1, both
  seasons in the study set and the same team code (moved or renamed clubs drop out).
- Variance split: observed variance of the season-centred figure across team-seasons against the
  variance chance alone gives (home-margin variance / home games + road-margin variance / road
  games, averaged); real share = (observed - chance) / observed, team-season bootstrap.
- Denver (DEN) and Utah (UTAH) were named before any result (altitude) and are reported by name
  with every other team, not picked out afterwards.

## Question 3: variants
Every variant forecasts `plogis(h + slope x D)`, `D` = home minus away `a_shrunk` (#559: net
points per 100 possessions over earlier dates, times `n / (n + k)`, k from the odd/even curve).
Only the home term `h` differs (f also refits the slope; see below).
- **a** fixed `h` and slope from logistic regression on the training seasons: #559's `a_shrunk`
  exactly (reference).
- **b** previous season's league term: `h_a + logit(previous season's home win share) -
  mean logit(home win share) over the training seasons`. Previous shares: #559's table for fit
  seasons and 2024-25 (2020-21's previous season, 2019-20, is the box-score cache with its
  bubble games); this study's own tables for 2025-26 and 2026-27.
- **c_win / c_margin** league term, Elo-style: starts at `h_a` at the first fit season and carries
  across seasons (and across gaps between study seasons). Every game on a date is forecast with
  the term after the previous date; then `h += K x (result - forecast)` for each regular-season
  game of the date (win), or `h += K x c x (margin - (h / c + beta x D))` (margin; `beta` and the
  points intercept from a least-squares fit of margin on D, `c = slope / beta` logit units per
  point). K from a grid (in the JSON) by training-season Brier.
- **d_win / d_margin** the same per team: each team's term starts at `h_a` and moves only on its
  own home games; grid in the JSON.
- **e_season** per-team term from this season's earlier home and road games:
  `h_a + c x w x dev`, dev = (mean home margin - mean road margin) / 2 - the training seasons'
  mean home margin, `w = m / (m + k_ha)`, m = the smaller of home and road games so far, k_ha
  fitted to question 2's within-season curve (negative points set to 0) on training seasons.
- **e_prev** per-team term from last season: `h_a + c x r_across x dev_prev`, r_across the
  across-season r of question 2 on training seasons (floored at 0); 0 when last season is not in
  the study set.
- **f** fixed league term plus schedule: logistic regression of the result on 1, D, rest-day
  difference (days since the team's previous game, capped at 3, first game 3), home back-to-back,
  away back-to-back, and time zones crossed by the visitor (from its previous game's arena, or its
  home arena before its first game). Fit-season counts: home back-to-backs 2,403, away 4,192;
  visitor crossing 0/1/2/3 zones in 8,538 / 5,442 / 1,121 / 371 games. What is missing: no venue
  field (neutral-site games count at the listed home arena), standard-time offsets all season
  (Arizona ignored), no flight data. Offsets come from `ARENA_DB` in `fatigue_travel_engine.R`;
  NJ is placed at Brooklyn's zone and SEA at Portland's (both the same zone as their city).

Fit seasons: leave one season out (every fitted piece, K, k, k_ha, r_across and the f
coefficients from the other 12). Holdout and 2026-27: everything fitted on all 13 fit seasons,
written to `home_advantage_frozen.json` and committed before this study loads the holdout; the
c and d paths run from 2006-07 through the holdout with the frozen K (results of earlier dates
only).

## Scores, intervals, verdicts
- Brier and log-loss (clamp 1e-6), calibration by fifth. Sets: all regular-season games, early,
  later, postseason; fewer than 30 games is "too few to judge".
- Intervals: 95% percentile, 2,000 resamples, seed 561, two ways side by side: game bootstrap,
  and date-block bootstrap (all games of a date together), because team errors repeat across
  games. Paired differences are variant minus reference on the same resamples.
- Verdict per variant against **a** and, separately, against **b**, on regular-season Brier: the
  **date-block** interval decides (the wider one); **better** if wholly below 0, **worse** if
  wholly above, **no different** otherwise. Read on fit seasons (leave one season out) and on the
  holdout pooled; same answer is the verdict, different answers are "no different (checks
  disagree)".

## Look-ahead tests
Unit tests compare the Elo paths with a plain loop and flip results after a date; the fit phase
replaces every result on or after each fit season's median date at random and checks no forecast
up to the first cut moves, and no e_season forecast on or before its season's cut moves.

## Question 4
Production = the ledger's `genuine` rows with a result (2026-27). Each logged probability is moved
on the probit scale by (H - 2.40) / 11.8 for H = 0 to 3 points in steps of 0.1, ignoring the
per-team sd terms (the true denominator is larger, so the shift is overstated slightly). Brier
curve with game and date-block intervals, the difference against 2.40, and the H with the lowest
Brier with bootstrap intervals. **In-sample, one partial season**: no recommendation beyond what
the interval allows.

## Second derivation and checks
- Question 1 from the box-score cache (different source), 2018-19 on.
- The holdout headline (variant c_win and a) re-derived by a separate script with a plain
  game-by-game loop.
- a_shrunk's k on all fit seasons against #559's frozen k.
