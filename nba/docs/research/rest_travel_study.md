# Rest and travel in NBA results, and the size of production's travel-and-rest term (kailot-harris/NBA_analytics#570)

<!-- Rendered from docs/research/rest_travel_study.template.md by tools/rest_travel_added_checks.R.
     Edit the template, not this file: every decimal figure below is read from a key in a results JSON. -->

Skill: stat-study v1.2. Source commits: rules `c20d60f1`, frozen model `27130777`, holdout and first
write-up `1052b5c9`; this revision after review on the same branch. Scripts: `tools/rest_travel_study.R`,
and, added after review and deciding nothing, `tools/rest_travel_added_checks.R` and
`tools/rest_travel_render.R`; helpers `R/rest_travel.R`; tests `tests/test_rest_travel.R`,
`tests/test_rest_travel_lookahead.R` and `tests/test_rest_travel_render.R`. Rules: `docs/research/rest_travel_rules.md`. Research only: nothing
here changes the pipeline or the site. Everything is a **backtest**. All wording is descriptive ("in
games where"), not causal.

**Revision note (review of kailot-harris/NBA_analytics#574).** The first write-up quoted the term-size, component and era
intervals from a 40-resample smoke run (`RT_N_BOOT=40`, output in the uncommitted `cache/rt/smoke`)
instead of the committed 2,000- and 1,000-resample results. This file is now rendered from a template in
which every decimal figure and most counts are keys into a committed results JSON;
`tests/test_rest_travel_render.R` re-renders it from the committed JSONs and fails if the write-up
differs, if a decimal was typed into the template, or if one of the words two to twelve, half, once or
twice appears outside a fixed list of method phrases. It does not catch typed integers or words such as
one, both, none, zero or neither: verdict words, "all four production versions", "both intervals
contain 1", dates and season names are typed text, checked by reading. Point estimates, Brier differences and verdicts were already right and do not change.

## Answer
- **Production's travel-and-rest term cannot be told from the right size, and the data allow a wide
  range.** Per point the term gives the home side, the home margin was 1.05 points higher in the
  fit seasons (95% interval 0.78 to 1.33 by game, 0.79 to 1.32 by date block;
  8,396 regular-season games) and 1.14 on the holdout (0.58 to 1.69 by game,
  0.55 to 1.67 by date; 2,458 games). Both intervals contain 1, so a term of
  production's size fits; so does any size from 0.78 to 1.33 times it (fit seasons, by game).
  A departure from 1 smaller than that cannot be detected with these games.
- **The back-to-back part is the clearest.** In games where only the visitor was on the second night of
  a back-to-back, the home margin was 2.24 points above the average game after allowing for team
  strength (1,412 games); where only the home side was, 2.32 points below (801 games).
  Refitted inside production's formula, the back-to-back constant is 2.26 points
  (1.69 to 2.86) against production's 1.85, which is inside the interval.
- **The other parts are unclear, or disagree between periods.** On the fit seasons the distance and
  time-zone constants cannot be told from zero (fit-season intervals by game, points: per 1,000 miles
  -0.71 to +0.63, per zone east -0.49 to +0.61, per zone west -0.62 to +0.58; constants inside those ranges
  cannot be told apart), and the longest trips run against the term (visitors
  after 2-3 time zones east, 441 games: home margin -1.46, date interval -2.79 to -0.14).
  On the holdout the east time-zone constant is 1.62 (0.56 to 2.68), the term's way and
  larger than production's 0.35. Altitude changes sign between the fit seasons and the holdout.
- **As a forecast, the term adds little.** Leaving one fit season out, every rest variant and every
  version of production's term lowered Brier by 0.0011 to 0.0014, intervals wholly below zero;
  on the holdout by 0.0002 to 0.0006, intervals including zero. By the pre-set rule the verdict
  is **no different (checks disagree)** for rest, both and all four production versions, and **no
  different** for travel alone.
- **Across seasons:** back-to-backs were 589 of 2,414 team-games in 2006-07 (24%),
  421 of 2,450 in 2023-24 (17%) and 123 of 798 so far in 2026-27 (15%).
  The visitor back-to-back gap cannot be told apart across eras (2.49, 2.49 and
  2.10 points, overlapping date-block intervals 1.6 to 2.5 points wide); a difference
  between eras smaller than those widths could not be seen.

## Question
How much do rest and travel go with NBA results, and is the production forecast's travel-and-rest term
the right size? Unit: the game. Population: NBA regular-season games of the fit seasons 2013-14,
2017-18, 2018-19, 2020-21 to 2023-24 (the kailot-harris/NBA_analytics#556/#559 fit seasons whose arenas are all in production's
table), holdout 2024-25 and 2025-26, 2026-27 shown; rest-only season trend from 2006-07. Postseason
shown apart. Seed 570.

Builds on kailot-harris/NBA_analytics#518 (PR kailot-harris/NBA_analytics#535, player rest counts; cited, not recomputed) and kailot-harris/NBA_analytics#547 (which used
back-to-back and rest difference as baseline terms without reporting their size). The sibling
home-advantage study kailot-harris/NBA_analytics#561 has a small schedule-terms variant inside its home-term work; this study does
not repeat its home-term questions.

## Production's term (read from the code)
`fatigue_travel_engine.R::calculate_travel_fatigue()`, called per side by
`tools/project_week_predictions.R::.pwp_compute_schedule_adjustments()`. Per side, from the previous
game's arena to this one, in points: 0.40 per 1,000 miles; 0.35 per time zone east or 0.15 per zone
west; altitude (destination at least 4,000 ft, origin under 2,000 ft) 2.1 on a back-to-back, else 1.2;
back-to-back 1.85; rounded to the second decimal; first game 0. The term `S = visitor drag - home drag` is added to the
margin beside the home term (`2.40` in `tools/project_week_predictions.R`), which production sets to 0 at a neutral site (`neutral_site` in its
spine), then `pnorm(margin / sqrt(11.8^2 + sd^2 + sd^2))`. The schedule term itself places every game at
the home team's arena. The reproduction `rt_prod_drag()` equals `calculate_travel_fatigue()` on every
arena pair and rest value (unit test) and on 18,086 of 18,086 fit-season team-games (study run).

## Data
- Play-by-play: kailot-harris/NBA_analytics#556's download (read only) and the project cache for 2025-26 and 2026-27 (md5 in the
  holdout JSON). Loader: kailot-harris/NBA_analytics#559's `qf_team_games()`. Nothing downloaded.
- Arenas: `ARENA_DB` in `fatigue_travel_engine.R` (current 30 arenas). No New Jersey or Seattle arena,
  so 2006-07 to 2011-12 are used for rest only. Arenas that moved within the seasons used are placed at
  today's arena: Golden State (Oakland to 2018-19, so in 2013-14, 2017-18 and 2018-19), Sacramento (old
  arena in 2013-14), the Clippers (new arena from 2024-25).
- Schedule: every league game in the file, including games failing kailot-harris/NBA_analytics#559's score checks. Scored: games
  passing the checks. Fit 8,396 regular-season games (587 postseason); holdout 2,458 (169);
  2026-27 399 regular-season games to 2026-12-17.
- 2019-20 dropped (bubble). No imputation.

## Method
- Features (dates and arenas only; this game and earlier games): rest days (capped at 3; first game
  counts 3), rest difference, back-to-back, third game in four nights, visitor's time zones crossed and
  direction, miles since the previous arena, game number in the road trip or home stand.
- Strength: kailot-harris/NBA_analytics#559's `a_shrunk`; k = 11.1465 on all fit seasons (10.0747 to 11.8821 by fold).
- Descriptive and term-size figures use constants (strength adjustment, lambda, components) fitted **in
  sample** on the same games: fit seasons for the fit tables, holdout seasons for the holdout tables.
  Only the forecast comparison is out of sample.
- Descriptive: per feature value, home win share and margin raw and strength-adjusted; 95% percentile
  intervals, 1,000 resamples, by game and by date block.
- Term size: `home margin = c0 + c1 x rating difference + lambda x S`, least squares; 2,000 resamples by
  game and by date block. Components refitted the same way.
- Forecast: logistic regression, reference = rating difference + intercept; variants rest, travel, both,
  `prod_own`, `prod_addon`, `prod_scaled`, `prod_refit` (rules note). Leave one fit season out; holdout
  and 2026-27 from the frozen fit committed before the holdout was read. Brier and log-loss, paired
  differences, 2,000 resamples by game and by date block; verdict per the rules note.

## Verification
- **Second path for the headline** (added check): lambda recomputed from the committed
  `rest_travel_games_fit.csv` by normal equations, a different code path on a different file:
  1.0530 (8,396 games), against 1.0530 in the study. Binned view: the
  strength-adjusted margin rises with S (-0.98 in the 2,149 games with S below 0,
  +2.72 in the 664 with S from 2 to 3); the weighted slope across the 5 bins is
  1.02 (table in `rest_travel_added_checks.json`).
- **Against production's own log.** For the 184 `LOGGED_PREGAME` 2026-27 games already played,
  production's logged `comp_schedule` equals this reproduction to the second decimal in 182; 2 differ (both
  2026-12-13). Not traced.
- **Holdout Brier differences** recomputed by a plain loop over the saved forecasts: equal to the main
  path for all 7 variants (`second_derivation_brier_diff` in the holdout JSON).
- **Look-ahead tests.** (1) Each fit season's schedule cut at its median date: 9,090 of
  9,090 team-games on or before the cut have identical features. (2) 300 seeded ratings
  recomputed the slow way: largest difference 0. (3) Added after review:
  `tests/test_rest_travel_lookahead.R` runs the study script's own `build_tables()` and `fit_core()` (k
  by fold, leave-one-season-out forecasts, frozen fit) and the holdout's scoring calls on three synthetic
  fit seasons plus a planted later season. Changing every outcome of the later season leaves k, every
  fold forecast and the frozen coefficients identical; changing outcomes after the median date of the
  last fit season leaves that fold's k and its earlier forecasts identical; the same holds for the later
  season's frozen-model forecasts; a control (changing an earlier fit season) does move the forecasts.
  The rules' third test ("the feature code receives no score column") was only a sentence in the script
  and is not counted. `fit_core()` was split out of the fit phase for this test; a re-run of that
  round's script (head `8c57e58d`) into a scratch folder, 20 resamples, not committed, gave a
  byte-identical `rest_travel_games_fit.csv` (every forecast) and identical k, fold and frozen
  coefficients. The next round's fit-phase changes (`write_frozen()` and the `write_rds_atomic()`
  cache writes) have not been run at this head.
- **Automated check of 30 sampled team-games** (`rest_travel_handcheck.csv`, seed 571). This is a
  self-consistency check, not a hand-check: rest days, back-to-back, third-in-four and trip index were
  read against the team's previous games in the same play-by-play schedule, and miles against the
  script's own haversine. Nobody checked them by eye against an outside source. 1 of the 30 rows
  has miles measured from or to Toronto in 2020-21, when Toronto's home games were in Tampa, so its miles are
  wrong; no row's miles were checked against an outside distance source. Added check: rest days of the sampled rows against the team box-score cache (a
  different ESPN feed, which starts in 2018-19): 18 of the 30 rows are in that cache and 18 of
  those agree; the other rows (2013-14 and 2017-18) were not checked this way.
- **Toronto 2020-21.** Leaving out the games at "Toronto" gave lambda 1.04 (0.78 to 1.31 by
  game; 8,360 games). The added check also leaves out every 2020-21 game whose previous game, for
  either side, was at "Toronto" (82 games out, 8,314 left): lambda 1.02 (0.76 to 1.29 by game).
- **Added interval check, decides nothing:** the Brier pairs resampled by season-week and by home
  team-season (a date block never holds more than one game of a team). See Findings.
- **Tests:** `tests/test_rest_travel.R`, `tests/test_rest_travel_lookahead.R` and
  `tests/test_rest_travel_render.R` (counts in the PR body).
- **The holdout was computed twice and seen once.** The first holdout run computed the scores and then
  stopped in the descriptive table (a feature value with under 30 games returned a shorter row); it
  wrote no file and printed no score, and no log of it is committed. The table code was fixed with no
  rule change, and the second run is the one written. The guard in force when the holdout ran was only a
  check that the output file did not exist. `holdout_gate()` was added after review: it also refuses
  when a holdout result exists in `docs/research` or is tracked by git, and needs the frozen and fit
  files tracked and unchanged against HEAD. It does not require a clean tree, nor a committed script,
  helpers or rules file, and its passing path has never run (only its refusals are tested). What git does show: the frozen settings and coefficients
  (`rest_travel_frozen.json`) and the fit results were committed in `27130777`, before any holdout file
  appears (in `1052b5c9`), and the holdout files have not changed since.

## Data quality
- Regular-season games in the file, of 1,230 (missing games): 2006-07 1,214; 2007-08 1,217;
  2008-09 1,228; 2009-10 1,225; 2010-11 1,226; 2013-14 1,225; 2017-18 1,226. A missing game
  makes the next game's rest look longer for both teams. 2018-19 and 2020-21 to 2022-23 are complete for
  their season length. 2023-24 has 1,231 (the NBA Cup final is in the file as a regular-season game).
- Games failing kailot-harris/NBA_analytics#559's score checks (kept in the schedule, not scored): 2013-14 23, 2017-18
  15, 2018-19 3, 2020-21 0, 2021-22 3, 2022-23 6, 2023-24 6.
- Neutral sites: the play-by-play and the repo's caches hold no venue for past seasons, so international
  games and NBA Cup knockout games in Las Vegas could not be counted for the seasons used; they are
  placed at the home team's arena, as production does (see Not checked).
- No team plays more than one game on a date (the script stops if one does).

## Findings

### Each feature, fit seasons (home margin in points, adjusted for strength; 95% by game; by date block)
| Feature | Value | Games | Home wins | Raw margin | Adjusted margin |
|---|---|---:|---:|---:|---|
| Back-to-back | neither | 5,752 | 3,204 (55.7%) | +1.86 | -0.27 (-0.61 to +0.08; -0.63 to +0.08) |
|  | visitor only | 1,412 | 897 (63.5%) | +4.33 | +2.24 (+1.57 to +2.91; +1.58 to +2.89) |
|  | home only | 801 | 399 (49.8%) | -0.10 | -2.32 (-3.28 to -1.35; -3.32 to -1.33) |
|  | both | 431 | 260 (60.3%) | +2.59 | +0.56 (-0.71 to +1.88; -0.64 to +1.77) |
| Rest difference (home minus visitor) | -3 | 36 | 15 (41.7%) | -4.69 | -7.17 (-11.73 to -2.12; -11.91 to -2.01) |
|  | -2 | 291 | 155 (53.3%) | +1.05 | -1.06 (-2.74 to +0.39; -2.53 to +0.56) |
|  | -1 | 1,318 | 709 (53.8%) | +1.10 | -1.24 (-2.00 to -0.53; -1.97 to -0.51) |
|  | 0 | 4,378 | 2,438 (55.7%) | +1.91 | -0.19 (-0.57 to +0.19; -0.56 to +0.22) |
|  | +1 | 1,790 | 1,079 (60.3%) | +3.10 | +1.00 (+0.40 to +1.64; +0.39 to +1.64) |
|  | +2 | 485 | 307 (63.3%) | +4.18 | +2.29 (+1.10 to +3.39; +1.04 to +3.50) |
|  | +3 | 98 | 57 (58.2%) | +2.89 | +1.45 (-0.56 to +3.46; -0.51 to +3.70) |
| Third game in four nights | neither | 4,754 | 2,639 (55.5%) | +1.82 | -0.24 (-0.62 to +0.13; -0.64 to +0.11) |
|  | visitor only | 1,592 | 971 (61.0%) | +3.80 | +1.55 (+0.86 to +2.24; +0.88 to +2.18) |
|  | home only | 1,268 | 687 (54.2%) | +0.73 | -1.45 (-2.18 to -0.66; -2.21 to -0.73) |
|  | both | 782 | 463 (59.2%) | +2.81 | +0.68 (-0.23 to +1.57; -0.14 to +1.50) |
| Visitor time zones | 2-3 west | 377 | 218 (57.8%) | +1.85 | -0.63 (-1.94 to +0.69; -2.07 to +0.77) |
|  | 1 west | 1,484 | 891 (60.0%) | +2.72 | +0.24 (-0.45 to +0.90; -0.46 to +0.94) |
|  | none | 4,614 | 2,610 (56.6%) | +2.14 | +0.01 (-0.35 to +0.40; -0.39 to +0.41) |
|  | 1 east | 1,480 | 835 (56.4%) | +2.22 | +0.31 (-0.33 to +0.99; -0.36 to +1.02) |
|  | 2-3 east | 441 | 206 (46.7%) | -0.12 | -1.46 (-2.70 to -0.21; -2.79 to -0.14) |
| Visitor miles | 0-250 | 1,412 | 778 (55.1%) | +1.69 | -0.36 (-1.06 to +0.34; -1.08 to +0.34) |
|  | 250-750 | 3,851 | 2,216 (57.5%) | +2.35 | +0.22 (-0.20 to +0.65; -0.21 to +0.67) |
|  | 750-1,250 | 2,144 | 1,247 (58.2%) | +2.52 | +0.28 (-0.29 to +0.82; -0.30 to +0.81) |
|  | 1,250-1,750 | 661 | 350 (52.9%) | +1.31 | -0.76 (-1.82 to +0.30; -1.82 to +0.27) |
|  | 1,750+ | 328 | 169 (51.5%) | +0.38 | -1.30 (-2.61 to +0.07; -2.81 to +0.14) |

Road-trip game 1 to 5+ (3,777 / 2,230 / 1,248 / 663 / 478 games) and home-stand game 1 to 5+ (3,777 / 2,280 / 1,231 / 641 / 467): their adjusted
margins and intervals are in the JSON.

Reading: rest difference, third-in-four and back-to-back overlap (a visitor on a back-to-back is usually
short of rest). The longest trips run **against** production's term: where the visitor crossed 2-3 time
zones east the home side did 1.46 points worse than an average game, interval excluding 0, and
after 1,750+ miles 1.30 worse, date interval reaching +0.14. These rows mix travel with who
travels (western teams going east); the strength adjustment does not separate them. The adjusted
figures are relative to the average game, whose home side already gains about 1.8 points.

### Production's term, constants refitted (points; 95% by game)
| Component (visitor minus home) | Production | Fit seasons | Holdout | Games with it (fit / holdout) |
|---|---:|---|---|---:|
| per 1,000 miles | 0.40 | -0.04 (-0.71 to +0.63) | -0.62 (-2.05 to +0.76) | 7,862 / 2,298 |
| per zone east | 0.35 | +0.07 (-0.49 to +0.61) | +1.62 (+0.56 to +2.68) | 2,371 / 701 |
| per zone west | 0.15 | -0.02 (-0.62 to +0.58) | +0.72 (-0.49 to +2.01) | 2,145 / 586 |
| altitude, back-to-back | 2.10 | +3.50 (+1.05 to +5.81) | -4.38 (-10.32 to +1.32) | 104 / 32 |
| altitude, rested | 1.20 | +2.19 (+0.60 to +3.77) | -3.56 (-7.17 to -0.10) | 291 / 89 |
| back-to-back | 1.85 | +2.26 (+1.69 to +2.86) | +2.82 (+1.61 to +4.00) | 2,213 / 607 |

Production constants outside their fit-season interval: 0. On the holdout, constants outside their interval:
3 (east time zone, altitude on a back-to-back, altitude rested; games with it: 701, 32, 89). The altitude
intervals on the holdout rest on 32 and 89 games. Only the back-to-back is clearly above zero in
the fit seasons and the holdout alike. Date-block intervals are in the JSONs and tell the same
story. These are team-level model figures, not a ranking of anything.

### Forecasts (regular season, Brier; difference against the reference, 95% by game)
| Variant | Fit seasons, leave one out (8,396) | Holdout (2,458) | Verdict |
|---|---|---|---|
| reference | 0.2208 | 0.2089 | |
| rest | -0.0013 (-0.0021 to -0.0005) | -0.0005 (-0.0018 to +0.0008) | no different (checks disagree) |
| travel | -0.0001 (-0.0005 to +0.0003) | +0.0002 (-0.0005 to +0.0008) | no different |
| both | -0.0014 (-0.0022 to -0.0005) | -0.0004 (-0.0018 to +0.0012) | no different (checks disagree) |
| prod_own | -0.0012 (-0.0019 to -0.0005) | -0.0006 (-0.0018 to +0.0005) | no different (checks disagree) |
| prod_addon | -0.0011 (-0.0018 to -0.0004) | -0.0002 (-0.0014 to +0.0010) | no different (checks disagree) |
| prod_scaled | -0.0012 (-0.0019 to -0.0005) | -0.0006 (-0.0019 to +0.0006) | no different (checks disagree) |
| prod_refit | -0.0013 (-0.0021 to -0.0005) | -0.0004 (-0.0017 to +0.0010) | no different (checks disagree) |

Date-block intervals agree with the game intervals on every verdict (JSON). Added check, decides
nothing: resampled by season-week (173 fit blocks, 50 holdout) and by home team-season
(210 and 60), every fit-season interval except travel stays wholly below zero (for
example rest -0.0021 to -0.0005 by home team-season) and every holdout interval includes
zero (for example `prod_own` -0.0021 to 0.0009), the same pattern as the game and date blocks.
Log-loss tells the same story. Postseason: every difference includes 0. 2026-27 (shown, never fitted,
399 games): `prod_own` -0.0012 (-0.0042 to 0.0019), `rest` -0.0019
(-0.0049 to 0.0013); in its later games (both teams past 20 games, 91 games) `rest` is
-0.0078 (-0.0140 to -0.0018), shown only, a small set.

### Across seasons (visitor back-to-back gap, adjusted points; game bootstrap)
| Season | Back-to-back team-games | Visitor b2b games | Visitor b2b gap | lambda |
|---|---:|---:|---|---|
| 2006-07 | 589 of 2,414 | 400 | +1.85 (-0.23 to +4.11) | no arena (New Jersey, Seattle) |
| 2007-08 | 580 of 2,426 | 396 | +2.98 (+1.10 to +5.05) | no arena (New Jersey, Seattle) |
| 2008-09 | 576 of 2,456 | 394 | +0.72 (-1.30 to +2.72) | no arena (New Jersey, Seattle) |
| 2009-10 | 596 of 2,448 | 407 | +3.69 (+1.69 to +5.72) | no arena (New Jersey, Seattle) |
| 2010-11 | 597 of 2,436 | 412 | +3.31 (+1.39 to +5.17) | no arena (New Jersey, Seattle) |
| 2011-12 (66 games) | 611 of 1,972 | 360 | +1.98 (-0.53 to +4.33) | no arena (New Jersey, Seattle) |
| 2013-14 | 548 of 2,404 | 375 | +2.58 (+0.49 to +4.51) | 0.94 (0.25 to 1.57) |
| 2017-18 | 429 of 2,422 | 283 | +2.61 (+0.48 to +4.77) | 0.79 (0.18 to 1.48) |
| 2018-19 | 397 of 2,454 | 245 | +2.33 (-0.06 to +4.83) | 0.73 (0.13 to 1.42) |
| 2020-21 | 457 of 2,160 | 238 | +2.14 (-0.81 to +4.93) | 0.77 (0.02 to 1.53) |
| 2021-22 | 422 of 2,454 | 246 | +1.22 (-1.40 to +3.67) | 1.57 (0.85 to 2.28) |
| 2022-23 | 401 of 2,448 | 238 | +3.21 (+0.96 to +5.52) | 1.05 (0.32 to 1.72) |
| 2023-24 | 421 of 2,450 | 218 | +2.03 (-0.82 to +4.81) | 1.46 (0.68 to 2.19) |
| 2024-25 (holdout) | 450 of 2,458 | 229 | +3.51 (+0.93 to +6.02) | 1.49 (0.76 to 2.23) |
| 2025-26 (holdout) | 439 of 2,458 | 225 | +0.94 (-1.94 to +3.82) | 0.76 (-0.06 to 1.58) |
| 2026-27 (to Dec 17) | 123 of 798 | 63 | +1.83 (-3.09 to +6.49) | 1.10 (-0.19 to 2.56) |

By era (date block, all rest terms together): 2006-07 to 2011-12 +2.49 (+1.71 to +3.28; 2,369 visitor back-to-back games); 2013-14 to
2018-19 +2.49 (+1.28 to +3.69; 903 visitor back-to-back games); 2020-21 to 2023-24 +2.10 (+0.84 to +3.33; 940 visitor back-to-back games). The
eras cannot be told apart; each season's own interval (2006-07 to 2023-24) is 3.8 to 5.7 points wide, so one season is too few to
see a change of a point. kailot-harris/NBA_analytics#518 found players resting much more often on the second night of a
back-to-back in recent seasons (its own figures, not recomputed here); that does not show as a larger
team gap here, and these games cannot separate a rested player from a tired team.

Game tables: `docs/research/rest_travel_games_fit.csv`, `docs/research/rest_travel_games_holdout.csv`.

## What could be shown
Nothing new for the site. Recommendation only.

## Recommendations for the owner
1. **Keep production's travel-and-rest term for now.** Its overall size cannot be told from right
   (lambda 1.05, 0.78 to 1.33 fit; 1.14, 0.58 to 1.69 holdout); both intervals are wide.
2. **Do not retune its parts on this evidence.** The back-to-back constant (1.85) is inside its interval
   (1.69 to 2.86). Distance and time zones cannot be told from zero on the fit seasons (per 1,000 miles
   -0.71 to +0.63, per zone east -0.49 to +0.61, per zone west -0.62 to +0.58 points), the longest
   trips run against the term there, and the east time zone and altitude disagree between fit and
   holdout. A back-to-back-only term was not a pre-set variant and is not tested.
3. **Do not expect accuracy from it.** On the holdout it lowers Brier by about 0.0006, an interval
   that includes 0.
4. **If the term is kept, fix placement:** NBA Cup knockout and international games at their real venue;
   daylight saving (Phoenix); arenas that moved (Golden State to 2018-19, Clippers from 2024-25).
5. **Trace the 2 of 184 2026-27 games** where the logged term differs from this reproduction.

## Limits
- Current arenas only; no neutral sites; no daylight saving; no travel the schedule does not show.
- Games missing from the release make some rest values too long.
- The strength adjustment comes from earlier games of the same season and is weak early on.
- Player rest is not observed; the team figure includes it. Descriptive rows mix travel with who travels.
- `prod_own` uses `11.8` alone as production's sigma, the largest the term can be in production.
- Production's whole forecast is player-based and cannot be rebuilt for past seasons; the term is tested
  beside kailot-harris/NBA_analytics#559's team rating, not inside production's forecast.

## Not checked
- Rest days against an outside schedule read by a person: the 30-row check is automated, and the
  box-score comparison covers rest days only, and only the 18 rows from 2018-19 on.
- Miles against any outside distance source: none was used; miles come only from the script's own
  haversine on `ARENA_DB`.
- Number of neutral-site, international and Las Vegas NBA Cup games in the seasons used (no venue data in
  the repo).
- The 2 differing 2026-27 logged terms.
- Which games are missing from the release.
- kailot-harris/NBA_analytics#561's schedule-terms results.

## Reproduce
From a worktree beside `fourth-quarter-556`: `RT_PHASE=rules|fit Rscript tools/rest_travel_study.R`; the
holdout phase refuses while its results file exists. Then `Rscript tools/rest_travel_added_checks.R`,
which writes the added-checks JSON, re-renders this file from its template and fails if they differ.
