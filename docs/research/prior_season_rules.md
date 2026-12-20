# Carrying last season's rating into the forecast: rules fixed before any score (NBA_analytics#563)

Skill: stat-study v1.2. Written from `PS_PHASE=rules Rscript tools/prior_season_study.R`, which
computes no rating and scores no forecast (machine-readable copy: `prior_season_rules.json`).
The commit that adds this note is the point after which no rule changes. Everything in this
study is a **backtest**; nothing in it is a ledger forecast.

Branch note: this branch starts from the head of PR NBA_analytics#560 (`edb38ab3`, #559), which
is open and not on `main`, because it reuses `R/q13_forecast.R`, that study's team-game tables
and its results. No file of #559 is edited.

## The question
Does starting each team from last season's rating, instead of from the league average, forecast
NBA games better, and for how many games does last season still tell you more than this one?
Unit: the game (forecasts) and the team-season (correlations). Population: NBA regular-season
games of the seasons below; postseason reported apart.

## Data
- Team-game tables of #559 (`cache/q13/tg_<season>.rds` in that worktree, copied byte for byte
  to `cache/ps563/`; md5 of each in the rules JSON). Same game checks and possession count as
  #559 and #556. Nothing is downloaded or rebuilt.
- Rating: #559's full-game rating `a`, net points per 100 possessions over regulation, from the
  team's games on strictly earlier dates in the same season.
- **Last season's final rating** ("the prior"): the same rating over all of the franchise's
  regular-season games of the previous season that passed the checks. It counts only if the
  franchise has at least 20 such games.
- Franchises: SEA became OKC (2008-09), NJ became BKN (2012-13); all other abbreviations are
  the same across these seasons (`abbreviations_by_season` in the JSON). The map is
  `PS_FRANCHISE` in `R/prior_season.R`.

## Seasons
- Fit (13): 2006-07 to 2011-12, 2013-14, 2017-18, 2018-19, 2020-21 to 2023-24 (as #559).
- Previous seasons loaded only as priors and Elo warm-up, never scored: 2005-06, 2012-13 (a
  partial season: 791 of its regular-season games pass the checks; every team has at least 20),
  2016-17.
- Holdout, scored once: 2024-25 and 2025-26 (their priors are 2023-24 and 2024-25, both known
  before those seasons began). Shown, never fitted: 2026-27 (prior 2025-26).
- Missing: 2014-15, 2015-16 (no usable play-by-play), 2019-20 (dropped by rule).

## Fallback where there is no previous season
**2020-21** is the only fit season with no usable previous season (2019-20 is dropped). There,
every team starts at the league average: candidates b and c reduce to `n / (n + m) x rating`
with their own fitted m, and Elo restarts every team at 1500. These 1,080 games are reported
apart (`regular_no_prior`), and the main comparison of whether the prior helps is also shown
on the 14,392 games where both teams have one (`regular_with_prior`). Every holdout and
2026-27 team has a previous season.

## Candidates (inputs strictly from earlier dates)
- **(a) `a_shrunk`**, the reference: #559's rating times `n / (n + k)` (n = games so far, k from
  the odd/even split-half curve), then a logistic map from the home-minus-away difference to a
  probability. Refitted here with #559's own fold rule; it must reproduce #559's score.
- **(b) `b_prior`**: `(n x rating + m x rho x prior) / (n + m)`. rho (how much of last season
  carries over, 0 to 1.5) and m (what the prior is worth in games, 0.5 to 400) are fitted
  together with the logistic map, by log-loss on fit-season regular-season games. With no prior
  it is `n / (n + m) x rating`, so (a) is (b) with rho = 0.
- **(c) `c_fade`**: as (b) with the prior's pull fading: `m x exp(-n / tau) x rho x prior` in
  the numerator; tau (1 to 1000 games) fitted as well. Large tau = (b).
- **(d) `d_elo`**: a plain Elo (no score margin): forecast `1 / (1 + 10^(-(R_home + H - R_away)/400))`,
  both ratings move by `K x (result - forecast)` after each game, postseason included. At each
  season start every rating is pulled toward 1500 by a fitted share; after a missing season
  every team restarts at 1500. K (1 to 80), H (0 to 250) and the pull (0 to 1) are fitted by
  log-loss. The run starts at 1500 in 2005-06.
- Baselines shown beside them: the ledger's home-record baseline (as in #559) and a coin flip.

## Out-of-sample design
- Leave-one-season-out on the 13 fit seasons. For (a), constants come from the other 12
  seasons (#559's rule). For (b), (c), (d), the season after the left-out one is also left out
  of the fit, because its prior (or its opening Elo) is built from the left-out season. Elo
  states of later seasons still carry a faint trace of it; this is named in the write-up.
- Frozen constants: refitted on all 13 fit seasons before the holdout is loaded
  (`prior_season_frozen.json`). The holdout is scored once; the script refuses a second run.
  A dry run on two fit seasons (`PS_DRY=1`) rehearses the holdout code first.
- Look-ahead tests: a seeded 600 team-games recomputed by filter-and-sum (rating, games so far,
  prior); and a scramble of every 2022-23 game on or after its median date (sums times a
  random factor, half the results flipped), after which no forecast on or before the cut, in
  that season or earlier, may move.

## Scores and verdicts
- Brier and log-loss (clamp 1e-6), accuracy secondary. Paired differences against (a) and
  against the home-record baseline, with 95% intervals from a game bootstrap and from a date
  block bootstrap (whole dates resampled), 2000 resamples each, seed 563.
- Sets: all regular-season games; **early** = either team has played fewer than 20 games
  ("each team's first 20 games"); **later** = both have played 20 or more; with prior; no
  prior; postseason (usually too few to judge). Also by games played (0-4, 5-9, 10-19, 20-29,
  30-39, 40-59, 60+) on fit seasons.
- A verdict against (a) is "better" only if the Brier difference interval is below zero in the
  leave-one-season-out fit seasons, in the holdout by game bootstrap and in the holdout by date
  block; "worse" if all three are above zero; otherwise "no different" (or "checks disagree").
- Calibration by fifth of the forecast, regular season.
- 2026-27 genuine ledger rows: production beside every candidate, the best candidate named by
  the lowest pooled holdout Brier. Labelled "too few games to rank" if the interval of its
  difference from production includes zero.

## Correlations and the crossover (descriptive; fit seasons only)
- Pairs: every fit season with a previous season (12 pairs, 360 team-seasons), team-block
  bootstrap over franchises, 1000 resamples.
- Season to season: correlation and regression slope of a team's final rating on its previous
  final rating.
- Crossover, headline: for n = 1 to 41, correlation of the rating after the first n games with
  the rating over the **rest of the season** (games n + 1 on), against the correlation of last
  season's final rating with that same rest of season. The crossover is the first n where this
  season's figure is at least as good. The rest-of-season target is used for the headline
  because the season's final rating contains the first n games themselves, which flatters this
  season's figure; the comparison against the final rating, as asked, is shown beside it.
