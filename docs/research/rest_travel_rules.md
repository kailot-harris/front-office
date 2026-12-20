# Rest and travel study: rules fixed before any forecast is scored (NBA_analytics#570)

Skill: stat-study v1.2. Written from `RT_PHASE=rules Rscript tools/rest_travel_study.R`, which
reads fit seasons only, scores no forecast and puts no result into any figure. Machine-readable
copy: `docs/research/rest_travel_rules.json`. The commit that adds this note is the point after
which no rule changes. Everything in this study is a **backtest**; nothing in it is a ledger
forecast.

Branch note: PR NBA_analytics#560 (#559) is open and not on `main`. This branch starts from its
head (`edb38ab3`) because it reuses `R/q13_forecast.R` (the shrunk full-game rating `a_shrunk`).
No file of #559 is edited.

## Question
How much do rest and travel move NBA results, and is the production forecast's travel-and-rest
term the right size? Unit: the game. Population: NBA regular-season games of the seasons below;
postseason shown apart.

## Production's travel-and-rest term, read from the code
- **Where:** `fatigue_travel_engine.R::calculate_travel_fatigue(team_code, origin_team_code,
  days_rest, is_back_to_back)`, called once per side per game by
  `tools/project_week_predictions.R::.pwp_compute_schedule_adjustments()` (the weekly projector
  that fills the forecast ledger) and, by its own comment, the same calculation in
  `build_matchups_dataset.R`.
- **Inputs per side:** the team's previous game in the season's schedule spine (any game, home or
  away, in date order). Origin = the previous game's home team's arena; destination = this game's
  home team's arena. `days_rest = max(0, round(days since previous game) - 1)`;
  `is_back_to_back = days_rest == 0`. A team's first game in the spine gets drag 0.
- **Drag, in points of margin, per side** (`round(..., 2)`):
  - distance: `0.40 x miles / 1000`, miles = haversine between arena coordinates in `ARENA_DB`,
    earth radius 3958.8 miles;
  - time zones: `tz_shift = destination offset - origin offset` (hours, `ARENA_DB$timezone_offset`,
    standard time, no daylight saving); `0.35 x tz_shift` when travelling east (`tz_shift > 0`),
    else `0.15 x |tz_shift|`;
  - altitude: if destination >= 4,000 ft and origin < 2,000 ft (in practice Denver and Utah),
    `2.1` on a back-to-back, else `1.2`;
  - back-to-back: `1.85`.
- **Term in the forecast:** `schedule_adjustment = away drag - home drag` (points to the home side),
  added to `margin = rating(home) - rating(away) + 2.40 + schedule_adjustment`, probability
  `pnorm(margin / sqrt(11.8^2 + sd_home^2 + sd_away^2))`. Logged as `comp_schedule`. NA on either
  side (an arena not in `ARENA_DB`) leaves the term out.
- **Not the same term:** `season_simulator.R` also uses the drag, averaged over a team's road
  games, inside the "shot quality and travel" rating; that is a season-long rating input, not this
  per-game term, and is not studied here.

## Arenas
`ARENA_DB` in `fatigue_travel_engine.R` (30 current arenas: latitude, longitude, standard time
offset, altitude), with production's `arena_code()` for ESPN codes. Nothing is fetched. It has no
New Jersey (Nets to 2011-12) and no Seattle (to 2007-08) arena, and no neutral-site information
(international games, NBA Cup knockout games in Las Vegas, Toronto's 2020-21 home games in Tampa).
Every game is placed at the home team's arena, as production does.

## Seasons
- **Fit** (forecast, descriptive, the term's size): the #556/#559 fit seasons in which every
  arena is in `ARENA_DB`: 2013-14, 2017-18, 2018-19, 2020-21 to 2023-24 (7 seasons).
- **Rest-only trend** (rest features need no arena; season effects only, no forecast):
  2006-07 to 2011-12.
- **Holdout, scored once:** 2024-25 and 2025-26. **Shown, never fitted:** 2026-27.
- Dropped: 2019-20 (bubble, rule); 2012-13, 2014-15 to 2016-17 (not #556 fit seasons).
- Play-by-play: the #556 download in `../fourth-quarter-556/cache/q4/` (read only) and the project
  cache for 2025-26 and 2026-27. This study downloads nothing.

## Schedule
The schedule is every league game in the play-by-play file, regular season and postseason,
including games that fail #559's score checks (they still happened and set the next game's rest).
Scored games are those that pass the checks. Completeness per team and season is in the JSON
(`schedule_completeness`). Preseason games are not in the files, so a team's first regular-season
game has no previous game.

## Features (per side; dates and arenas only, the game itself and earlier games)
- rest days (days without a game since the previous one; first game: none), capped at 3 in models
  ("3+"; a first game counts as 3+); rest difference = home minus visitor, -3 to +3;
- second night of a back-to-back (rest 0);
- third game in four nights (this game and two earlier games within the last 4 days, today included);
- time zones crossed since the previous game and direction (east positive), from `ARENA_DB`;
- miles since the previous game's arena;
- game number in the current road trip (visitor) or home stand (home), capped at 5;
- production's drag per side and its term `S = visitor drag - home drag`, by the vectorised copy
  `rt_prod_drag()` (`R/rest_travel.R`), tested equal to `calculate_travel_fatigue()` on all 3,600
  arena pairs x rest values.

## Strength adjustment
`a_shrunk` from #559: the team's net points per 100 possessions over earlier dates of the same
season, times `n / (n + k)`, k fitted to the odd/even split-half curve on fit seasons (refitted
without the left-out season in each fold). `dA` = home minus visitor. No game's own result enters
its rating.

## Descriptive part (fit seasons; later the holdout seasons the same way)
Per feature value: games, home wins and home win share, mean home margin (raw), and the
strength-adjusted margin (home margin minus `c0 + c1 x dA`, least squares on the same games), and
the adjusted win share (home win minus the logistic `plogis(b0 + b1 x dA)`). Intervals: 95%
percentile, 1,000 resamples, both by game and by date block (whole dates resampled). A value with
fewer than 30 games is "too few".

## Forecast part
`P(home win) = plogis(intercept + slope x dA + terms)`, logistic regression on regular-season games.
- **ref**: no terms (the intercept is the home term).
- **rest**: + home b2b, visitor b2b, rest difference, home and visitor third-in-four.
- **travel**: + visitor miles/1000, home miles/1000, visitor time zones east, visitor time zones
  west, visitor road-trip game - 1, home-stand game - 1.
- **both**: rest + travel.
- **prod_own**: production's term at its own constants, as an offset `C x S`, `C = 1.702 / 11.8`
  (production's `pnorm(margin / 11.8)` in log-odds by the standard logistic approximation;
  production's game sigma is at least 11.8, so this is the largest the term can be in production);
  intercept and slope refitted around it.
- **prod_addon**: the reference's probability with `C x S` added in log-odds, nothing refitted
  (production adds the term on top of a fixed home term).
- **prod_scaled**: + `lambda x S`, lambda refitted.
- **prod_refit**: production's formula with its six constants refitted: visitor minus home
  miles/1000, east hours, west hours, altitude on a back-to-back, altitude rested, back-to-back.
- Leave one fit season out (k too). Holdout and 2026-27: all fit seasons, written to
  `rest_travel_frozen.json` and committed before the holdout is loaded.

## Scores, intervals, verdicts
- Brier (main) and log-loss (clamped to 1e-6), accuracy secondary; calibration by fifth.
- Paired difference variant minus ref on the same resamples, 2,000 resamples, by game and by date
  block. Negative = the variant scored better.
- **Verdict per variant** on regular-season Brier: better if the interval is wholly below 0, worse
  if wholly above, else no different; read four ways (fit seasons leave-one-season-out and
  holdout pooled, each by game and by date block). All four agree: that verdict. Otherwise "no
  different (checks disagree)".
- Early games (either team under 20 games), later games and the postseason shown, not deciding.
  Fewer than 30 games: "too few to judge".

## Is production's term the right size?
`home margin = c0 + c1 x dA + lambda x S` (least squares, regular season). lambda = 1: the term is
the size the results support; below 1: production's term is too large. Interval by game and by
date block, 2,000 resamples. Called **too large** if the interval is wholly below 1, **too small**
if wholly above, **about right** if it contains 1; read on fit seasons and on the holdout. The six
constants are also refitted in points (same model with the components in place of S) beside
production's. The logistic lambda (`coefficient / C`) is shown beside it. Sensitivity: without
Toronto's 2020-21 home games.

## Across seasons
Per season (2006-07 to 2011-12 rest only; fit, holdout and 2026-27 with S): visitor b2b, home
b2b and rest difference in points, strength-adjusted, game bootstrap; by era, date block. Seasons
with fewer than 30 back-to-back games on either side are "too few". Player rest counts from #518
(PR NBA_analytics#535) are cited beside it, not recomputed.

## Look-ahead tests
1. Each fit season's schedule cut at its median date: every feature on or before it must be
   identical to the full-season value.
2. A seeded 300 team-games' ratings recomputed the slow way.
3. The feature code is given no score column at all.

## Second derivation and checks
- Production's drag recomputed row by row with `calculate_travel_fatigue()` itself, and lambda
  refitted with `lm()`.
- Production's logged `comp_schedule` for 2026-27 `LOGGED_PREGAME` games against this reproduction.
- Holdout Brier differences recomputed by a plain loop.
- Hand-check: a seeded 30 team-games' rest days and trip miles read against the schedule.

## Counts from the rules run (schedule only; no result read into any figure)
- Fit seasons: **8,396** regular-season games pass the checks and are scored. Every fit-season
  arena is in `ARENA_DB`. In 2006-07 to 2011-12 the New Jersey and Seattle games (and only those)
  have no arena: rest features only there, as planned.
- Schedule gaps: some games are missing from the play-by-play release itself (2006-07 1,214 of
  1,230; 2007-08 1,217; 2013-14 1,225; 2017-18 1,226; 2008-09 to 2010-11 1,225 to 1,228). A missing
  game makes the next game's rest look one game longer for both teams; counted per team in the JSON
  and listed under the write-up's limits. 2023-24 has 1,231 (the NBA Cup final is in the file as a
  regular-season game; Indiana and the Lakers 83).
- Games per feature value (fit seasons): back-to-back neither 5,752, visitor only 1,412, home only
  801, both 431. Third in four nights neither 4,754, visitor only 1,592, home only 1,268, both 782.
  Rest difference -3: 36, -2: 291, -1: 1,318, 0: 4,378, +1: 1,790, +2: 485, +3: 98. Visitor time
  zones 2-3 west 377, 1 west 1,484, none 4,614, 1 east 1,480, 2-3 east 441. Visitor miles 0-250:
  1,412, 250-750: 3,851, 750-1,250: 2,144, 1,250-1,750: 661, 1,750+: 328. Production's term below 0:
  2,149, 0-1: 4,316, 1-2: 1,217, 2-3: 664, 3+: 50.
