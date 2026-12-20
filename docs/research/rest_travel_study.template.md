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
  range.** Per point the term gives the home side, the home margin was {{S:term_size.lambda|d2}} points higher in the
  fit seasons (95% interval {{S:term_size.lambda_game.1|d2}} to {{S:term_size.lambda_game.2|d2}} by game, {{S:term_size.lambda_date.1|d2}} to {{S:term_size.lambda_date.2|d2}} by date block;
  {{S:games.regular|i}} regular-season games) and {{H:term_size_holdout.lambda|d2}} on the holdout ({{H:term_size_holdout.lambda_game.1|d2}} to {{H:term_size_holdout.lambda_game.2|d2}} by game,
  {{H:term_size_holdout.lambda_date.1|d2}} to {{H:term_size_holdout.lambda_date.2|d2}} by date; {{H:games.holdout_regular|i}} games). Both intervals contain 1, so a term of
  production's size fits; so does any size from {{S:term_size.lambda_game.1|d2}} to {{S:term_size.lambda_game.2|d2}} times it (fit seasons, by game).
  A departure from 1 smaller than that cannot be detected with these games.
- **The back-to-back part is the clearest.** In games where only the visitor was on the second night of
  a back-to-back, the home margin was {{S:descriptive[feature=b2b&value=visitor only].adj_margin|d2}} points above the average game after allowing for team
  strength ({{S:descriptive[feature=b2b&value=visitor only].games|i}} games); where only the home side was, {{S:descriptive[feature=b2b&value=home only].adj_margin|a2}} points below ({{S:descriptive[feature=b2b&value=home only].games|i}} games).
  Refitted inside production's formula, the back-to-back constant is {{S:term_size.components[component=d_b2b].fitted_points|d2}} points
  ({{S:term_size.components[component=d_b2b].game_lo|d2}} to {{S:term_size.components[component=d_b2b].game_hi|d2}}) against production's {{R:prod_constants.b2b|d2}}, which is inside the interval.
- **The other parts are unclear, or disagree between periods.** On the fit seasons the distance and
  time-zone constants cannot be told from zero (fit-season intervals by game, points: per 1,000 miles
  {{S:term_size.components[component=d_k_miles].game_lo|s2}} to {{S:term_size.components[component=d_k_miles].game_hi|s2}}, per zone east {{S:term_size.components[component=d_tz_east].game_lo|s2}} to {{S:term_size.components[component=d_tz_east].game_hi|s2}}, per zone west {{S:term_size.components[component=d_tz_west].game_lo|s2}} to {{S:term_size.components[component=d_tz_west].game_hi|s2}}; constants inside those ranges
  cannot be told apart), and the longest trips run against the term (visitors
  after 2-3 time zones east, {{S:descriptive[feature=visitor_tz&value=2-3 east].games|i}} games: home margin {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_margin|s2}}, date interval {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_date_hi|s2}}).
  On the holdout the east time-zone constant is {{H:term_size_holdout.components[component=d_tz_east].fitted_points|d2}} ({{H:term_size_holdout.components[component=d_tz_east].game_lo|d2}} to {{H:term_size_holdout.components[component=d_tz_east].game_hi|d2}}), the term's way and
  larger than production's {{R:prod_constants.east_per_hour|d2}}. Altitude changes sign between the fit seasons and the holdout.
- **As a forecast, the term adds little.** Leaving one fit season out, every rest variant and every
  version of production's term lowered Brier by {{S:loso.diffs[set=fit_loso_regular_all&model=prod_addon].brier_diff|a4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=both].brier_diff|a4}}, intervals wholly below zero;
  on the holdout by {{H:holdout.diffs[set=holdout_regular_all&model=prod_addon].brier_diff|a4}} to {{H:holdout.diffs[set=holdout_regular_all&model=prod_own].brier_diff|a4}}, intervals including zero. By the pre-set rule the verdict
  is **no different (checks disagree)** for rest, both and all four production versions, and **no
  different** for travel alone.
- **Across seasons:** back-to-backs were {{S:schedule_load[season=2007].b2b_team_games|i}} of {{S:schedule_load[season=2007].team_games|i}} team-games in 2006-07 ({{S:schedule_load[season=2007].b2b_team_games/S:schedule_load[season=2007].team_games|p0}}%),
  {{S:schedule_load[season=2024].b2b_team_games|i}} of {{S:schedule_load[season=2024].team_games|i}} in 2023-24 ({{S:schedule_load[season=2024].b2b_team_games/S:schedule_load[season=2024].team_games|p0}}%) and {{H:schedule_load[season=2027].b2b_team_games|i}} of {{H:schedule_load[season=2027].team_games|i}} so far in 2026-27 ({{H:schedule_load[season=2027].b2b_team_games/H:schedule_load[season=2027].team_games|p0}}%).
  The visitor back-to-back gap cannot be told apart across eras ({{S:era_effects[era=2006-07 to 2011-12].visitor_b2b_points|d2}}, {{S:era_effects[era=2013-14 to 2018-19].visitor_b2b_points|d2}} and
  {{S:era_effects[era=2020-21 to 2023-24].visitor_b2b_points|d2}} points, overlapping date-block intervals {{A:derived.era_gap_width_min|d1}} to {{A:derived.era_gap_width_max|d1}} points wide); a difference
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
game's arena to this one, in points: {{R:prod_constants.per_1000_miles|d2}} per 1,000 miles; {{R:prod_constants.east_per_hour|d2}} per time zone east or {{R:prod_constants.west_per_hour|d2}} per zone
west; altitude (destination at least {{R:prod_constants.altitude_dest_min_ft|i}} ft, origin under {{R:prod_constants.altitude_orig_max_ft|i}} ft) {{R:prod_constants.altitude_b2b|d1}} on a back-to-back, else {{R:prod_constants.altitude_rested|d1}};
back-to-back {{R:prod_constants.b2b|d2}}; rounded to the second decimal; first game 0. The term `S = visitor drag - home drag` is added to the
margin beside the home term (`2.40` in `tools/project_week_predictions.R`), which production sets to 0 at a neutral site (`neutral_site` in its
spine), then `pnorm(margin / sqrt(11.8^2 + sd^2 + sd^2))`. The schedule term itself places every game at
the home team's arena. The reproduction `rt_prod_drag()` equals `calculate_travel_fatigue()` on every
arena pair and rest value (unit test) and on {{S:second_derivation.drag_equal_to_production_function|i}} of {{S:second_derivation.team_games|i}} fit-season team-games (study run).

## Data
- Play-by-play: kailot-harris/NBA_analytics#556's download (read only) and the project cache for 2025-26 and 2026-27 (md5 in the
  holdout JSON). Loader: kailot-harris/NBA_analytics#559's `qf_team_games()`. Nothing downloaded.
- Arenas: `ARENA_DB` in `fatigue_travel_engine.R` (current 30 arenas). No New Jersey or Seattle arena,
  so 2006-07 to 2011-12 are used for rest only. Arenas that moved within the seasons used are placed at
  today's arena: Golden State (Oakland to 2018-19, so in 2013-14, 2017-18 and 2018-19), Sacramento (old
  arena in 2013-14), the Clippers (new arena from 2024-25).
- Schedule: every league game in the file, including games failing kailot-harris/NBA_analytics#559's score checks. Scored: games
  passing the checks. Fit {{S:games.regular|i}} regular-season games ({{S:games.postseason|i}} postseason); holdout {{H:games.holdout_regular|i}} ({{H:games.holdout_post|i}});
  2026-27 {{H:games.current_regular|i}} regular-season games to 2026-12-17.
- 2019-20 dropped (bubble). No imputation.

## Method
- Features (dates and arenas only; this game and earlier games): rest days (capped at 3; first game
  counts 3), rest difference, back-to-back, third game in four nights, visitor's time zones crossed and
  direction, miles since the previous arena, game number in the road trip or home stand.
- Strength: kailot-harris/NBA_analytics#559's `a_shrunk`; k = {{S:settings.k_all|d4}} on all fit seasons ({{S:settings.k_fold.2021|d4}} to {{S:settings.k_fold.2014|d4}} by fold).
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
  {{A:lambda_second_path.lambda_normal_equations_from_csv|d4}} ({{A:lambda_second_path.games|i}} games), against {{S:term_size.lambda|d4}} in the study. Binned view: the
  strength-adjusted margin rises with S ({{A:lambda_second_path.binned[row=1].mean_adjusted_margin|s2}} in the {{A:lambda_second_path.binned[row=1].games|i}} games with S below 0,
  {{A:lambda_second_path.binned[row=4].mean_adjusted_margin|s2}} in the {{A:lambda_second_path.binned[row=4].games|i}} with S from 2 to 3); the weighted slope across the {{A:derived.binned_slope_bins|i}} bins is
  {{A:lambda_second_path.lambda_from_five_bins|d2}} (table in `rest_travel_added_checks.json`).
- **Against production's own log.** For the {{S:production_log_2027.matched|i}} `LOGGED_PREGAME` 2026-27 games already played,
  production's logged `comp_schedule` equals this reproduction to the second decimal in {{S:production_log_2027.equal_to_0_01|i}}; {{S:production_log_2027.differ|i}} differ (both
  2026-12-13). Not traced.
- **Holdout Brier differences** recomputed by a plain loop over the saved forecasts: equal to the main
  path for all {{A:derived.verdict_variants|i}} variants (`second_derivation_brier_diff` in the holdout JSON).
- **Look-ahead tests.** (1) Each fit season's schedule cut at its median date: {{S:lookahead.truncation.identical|ti}} of
  {{S:lookahead.truncation.team_games_checked|ti}} team-games on or before the cut have identical features. (2) {{S:lookahead.rating_slow_way.team_games|i}} seeded ratings
  recomputed the slow way: largest difference {{S:lookahead.rating_slow_way.max_abs_difference|i}}. (3) Added after review:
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
- **Automated check of {{A:derived.handcheck_rows|i}} sampled team-games** (`rest_travel_handcheck.csv`, seed 571). This is a
  self-consistency check, not a hand-check: rest days, back-to-back, third-in-four and trip index were
  read against the team's previous games in the same play-by-play schedule, and miles against the
  script's own haversine. Nobody checked them by eye against an outside source. {{A:derived.handcheck_tampa_miles_rows|i}} of the {{A:derived.handcheck_rows|i}} rows
  has miles measured from or to Toronto in 2020-21, when Toronto's home games were in Tampa, so its miles are
  wrong; no row's miles were checked against an outside distance source. Added check: rest days of the sampled rows against the team box-score cache (a
  different ESPN feed, which starts in 2018-19): {{A:handcheck_box.in_box|ti}} of the {{A:derived.handcheck_rows|i}} rows are in that cache and {{A:handcheck_box.agree|ti}} of
  those agree; the other rows (2013-14 and 2017-18) were not checked this way.
- **Toronto 2020-21.** Leaving out the games at "Toronto" gave lambda {{S:term_size_without_tampa.lambda|d2}} ({{S:term_size_without_tampa.lambda_game.1|d2}} to {{S:term_size_without_tampa.lambda_game.2|d2}} by
  game; {{S:term_size_without_tampa.games|i}} games). The added check also leaves out every 2020-21 game whose previous game, for
  either side, was at "Toronto" ({{A:toronto_extended.games_left_out|i}} games out, {{A:toronto_extended.games|i}} left): lambda {{A:toronto_extended.lambda|d2}} ({{A:toronto_extended.lambda_game.1|d2}} to {{A:toronto_extended.lambda_game.2|d2}} by game).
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
- Regular-season games in the file, of 1,230 (missing games): 2006-07 {{R:schedule_completeness[season=2007].regular_games|i}}; 2007-08 {{R:schedule_completeness[season=2008].regular_games|i}};
  2008-09 {{R:schedule_completeness[season=2009].regular_games|i}}; 2009-10 {{R:schedule_completeness[season=2010].regular_games|i}}; 2010-11 {{R:schedule_completeness[season=2011].regular_games|i}}; 2013-14 {{R:schedule_completeness[season=2014].regular_games|i}}; 2017-18 {{R:schedule_completeness[season=2018].regular_games|i}}. A missing game
  makes the next game's rest look longer for both teams. 2018-19 and 2020-21 to 2022-23 are complete for
  their season length. 2023-24 has {{R:schedule_completeness[season=2024].regular_games|i}} (the NBA Cup final is in the file as a regular-season game).
- Games failing kailot-harris/NBA_analytics#559's score checks (kept in the schedule, not scored): 2013-14 {{R:schedule_completeness[season=2014].failed_checks|i}}, 2017-18
  {{R:schedule_completeness[season=2018].failed_checks|i}}, 2018-19 {{R:schedule_completeness[season=2019].failed_checks|i}}, 2020-21 {{R:schedule_completeness[season=2021].failed_checks|i}}, 2021-22 {{R:schedule_completeness[season=2022].failed_checks|i}}, 2022-23 {{R:schedule_completeness[season=2023].failed_checks|i}}, 2023-24 {{R:schedule_completeness[season=2024].failed_checks|i}}.
- Neutral sites: the play-by-play and the repo's caches hold no venue for past seasons, so international
  games and NBA Cup knockout games in Las Vegas could not be counted for the seasons used; they are
  placed at the home team's arena, as production does (see Not checked).
- No team plays more than one game on a date (the script stops if one does).

## Findings

### Each feature, fit seasons (home margin in points, adjusted for strength; 95% by game; by date block)
| Feature | Value | Games | Home wins | Raw margin | Adjusted margin |
|---|---|---:|---:|---:|---|
| Back-to-back | neither | {{S:descriptive[feature=b2b&value=neither].games|i}} | {{S:descriptive[feature=b2b&value=neither].home_wins|i}} ({{S:descriptive[feature=b2b&value=neither].home_win_share|p1}}%) | {{S:descriptive[feature=b2b&value=neither].mean_margin|s2}} | {{S:descriptive[feature=b2b&value=neither].adj_margin|s2}} ({{S:descriptive[feature=b2b&value=neither].adj_game_lo|s2}} to {{S:descriptive[feature=b2b&value=neither].adj_game_hi|s2}}; {{S:descriptive[feature=b2b&value=neither].adj_date_lo|s2}} to {{S:descriptive[feature=b2b&value=neither].adj_date_hi|s2}}) |
|  | visitor only | {{S:descriptive[feature=b2b&value=visitor only].games|i}} | {{S:descriptive[feature=b2b&value=visitor only].home_wins|i}} ({{S:descriptive[feature=b2b&value=visitor only].home_win_share|p1}}%) | {{S:descriptive[feature=b2b&value=visitor only].mean_margin|s2}} | {{S:descriptive[feature=b2b&value=visitor only].adj_margin|s2}} ({{S:descriptive[feature=b2b&value=visitor only].adj_game_lo|s2}} to {{S:descriptive[feature=b2b&value=visitor only].adj_game_hi|s2}}; {{S:descriptive[feature=b2b&value=visitor only].adj_date_lo|s2}} to {{S:descriptive[feature=b2b&value=visitor only].adj_date_hi|s2}}) |
|  | home only | {{S:descriptive[feature=b2b&value=home only].games|i}} | {{S:descriptive[feature=b2b&value=home only].home_wins|i}} ({{S:descriptive[feature=b2b&value=home only].home_win_share|p1}}%) | {{S:descriptive[feature=b2b&value=home only].mean_margin|s2}} | {{S:descriptive[feature=b2b&value=home only].adj_margin|s2}} ({{S:descriptive[feature=b2b&value=home only].adj_game_lo|s2}} to {{S:descriptive[feature=b2b&value=home only].adj_game_hi|s2}}; {{S:descriptive[feature=b2b&value=home only].adj_date_lo|s2}} to {{S:descriptive[feature=b2b&value=home only].adj_date_hi|s2}}) |
|  | both | {{S:descriptive[feature=b2b&value=both].games|i}} | {{S:descriptive[feature=b2b&value=both].home_wins|i}} ({{S:descriptive[feature=b2b&value=both].home_win_share|p1}}%) | {{S:descriptive[feature=b2b&value=both].mean_margin|s2}} | {{S:descriptive[feature=b2b&value=both].adj_margin|s2}} ({{S:descriptive[feature=b2b&value=both].adj_game_lo|s2}} to {{S:descriptive[feature=b2b&value=both].adj_game_hi|s2}}; {{S:descriptive[feature=b2b&value=both].adj_date_lo|s2}} to {{S:descriptive[feature=b2b&value=both].adj_date_hi|s2}}) |
| Rest difference (home minus visitor) | -3 | {{S:descriptive[feature=rest_diff&value=-3].games|i}} | {{S:descriptive[feature=rest_diff&value=-3].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=-3].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=-3].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=-3].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=-3].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=-3].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=-3].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=-3].adj_date_hi|s2}}) |
|  | -2 | {{S:descriptive[feature=rest_diff&value=-2].games|i}} | {{S:descriptive[feature=rest_diff&value=-2].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=-2].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=-2].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=-2].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=-2].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=-2].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=-2].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=-2].adj_date_hi|s2}}) |
|  | -1 | {{S:descriptive[feature=rest_diff&value=-1].games|i}} | {{S:descriptive[feature=rest_diff&value=-1].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=-1].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=-1].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=-1].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=-1].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=-1].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=-1].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=-1].adj_date_hi|s2}}) |
|  | 0 | {{S:descriptive[feature=rest_diff&value=+0].games|i}} | {{S:descriptive[feature=rest_diff&value=+0].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=+0].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=+0].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=+0].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=+0].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+0].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=+0].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+0].adj_date_hi|s2}}) |
|  | +1 | {{S:descriptive[feature=rest_diff&value=+1].games|i}} | {{S:descriptive[feature=rest_diff&value=+1].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=+1].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=+1].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=+1].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=+1].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+1].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=+1].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+1].adj_date_hi|s2}}) |
|  | +2 | {{S:descriptive[feature=rest_diff&value=+2].games|i}} | {{S:descriptive[feature=rest_diff&value=+2].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=+2].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=+2].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=+2].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=+2].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+2].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=+2].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+2].adj_date_hi|s2}}) |
|  | +3 | {{S:descriptive[feature=rest_diff&value=+3].games|i}} | {{S:descriptive[feature=rest_diff&value=+3].home_wins|i}} ({{S:descriptive[feature=rest_diff&value=+3].home_win_share|p1}}%) | {{S:descriptive[feature=rest_diff&value=+3].mean_margin|s2}} | {{S:descriptive[feature=rest_diff&value=+3].adj_margin|s2}} ({{S:descriptive[feature=rest_diff&value=+3].adj_game_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+3].adj_game_hi|s2}}; {{S:descriptive[feature=rest_diff&value=+3].adj_date_lo|s2}} to {{S:descriptive[feature=rest_diff&value=+3].adj_date_hi|s2}}) |
| Third game in four nights | neither | {{S:descriptive[feature=three_in_four&value=neither].games|i}} | {{S:descriptive[feature=three_in_four&value=neither].home_wins|i}} ({{S:descriptive[feature=three_in_four&value=neither].home_win_share|p1}}%) | {{S:descriptive[feature=three_in_four&value=neither].mean_margin|s2}} | {{S:descriptive[feature=three_in_four&value=neither].adj_margin|s2}} ({{S:descriptive[feature=three_in_four&value=neither].adj_game_lo|s2}} to {{S:descriptive[feature=three_in_four&value=neither].adj_game_hi|s2}}; {{S:descriptive[feature=three_in_four&value=neither].adj_date_lo|s2}} to {{S:descriptive[feature=three_in_four&value=neither].adj_date_hi|s2}}) |
|  | visitor only | {{S:descriptive[feature=three_in_four&value=visitor only].games|i}} | {{S:descriptive[feature=three_in_four&value=visitor only].home_wins|i}} ({{S:descriptive[feature=three_in_four&value=visitor only].home_win_share|p1}}%) | {{S:descriptive[feature=three_in_four&value=visitor only].mean_margin|s2}} | {{S:descriptive[feature=three_in_four&value=visitor only].adj_margin|s2}} ({{S:descriptive[feature=three_in_four&value=visitor only].adj_game_lo|s2}} to {{S:descriptive[feature=three_in_four&value=visitor only].adj_game_hi|s2}}; {{S:descriptive[feature=three_in_four&value=visitor only].adj_date_lo|s2}} to {{S:descriptive[feature=three_in_four&value=visitor only].adj_date_hi|s2}}) |
|  | home only | {{S:descriptive[feature=three_in_four&value=home only].games|i}} | {{S:descriptive[feature=three_in_four&value=home only].home_wins|i}} ({{S:descriptive[feature=three_in_four&value=home only].home_win_share|p1}}%) | {{S:descriptive[feature=three_in_four&value=home only].mean_margin|s2}} | {{S:descriptive[feature=three_in_four&value=home only].adj_margin|s2}} ({{S:descriptive[feature=three_in_four&value=home only].adj_game_lo|s2}} to {{S:descriptive[feature=three_in_four&value=home only].adj_game_hi|s2}}; {{S:descriptive[feature=three_in_four&value=home only].adj_date_lo|s2}} to {{S:descriptive[feature=three_in_four&value=home only].adj_date_hi|s2}}) |
|  | both | {{S:descriptive[feature=three_in_four&value=both].games|i}} | {{S:descriptive[feature=three_in_four&value=both].home_wins|i}} ({{S:descriptive[feature=three_in_four&value=both].home_win_share|p1}}%) | {{S:descriptive[feature=three_in_four&value=both].mean_margin|s2}} | {{S:descriptive[feature=three_in_four&value=both].adj_margin|s2}} ({{S:descriptive[feature=three_in_four&value=both].adj_game_lo|s2}} to {{S:descriptive[feature=three_in_four&value=both].adj_game_hi|s2}}; {{S:descriptive[feature=three_in_four&value=both].adj_date_lo|s2}} to {{S:descriptive[feature=three_in_four&value=both].adj_date_hi|s2}}) |
| Visitor time zones | 2-3 west | {{S:descriptive[feature=visitor_tz&value=2-3 west].games|i}} | {{S:descriptive[feature=visitor_tz&value=2-3 west].home_wins|i}} ({{S:descriptive[feature=visitor_tz&value=2-3 west].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_tz&value=2-3 west].mean_margin|s2}} | {{S:descriptive[feature=visitor_tz&value=2-3 west].adj_margin|s2}} ({{S:descriptive[feature=visitor_tz&value=2-3 west].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=2-3 west].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_tz&value=2-3 west].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=2-3 west].adj_date_hi|s2}}) |
|  | 1 west | {{S:descriptive[feature=visitor_tz&value=1 west].games|i}} | {{S:descriptive[feature=visitor_tz&value=1 west].home_wins|i}} ({{S:descriptive[feature=visitor_tz&value=1 west].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_tz&value=1 west].mean_margin|s2}} | {{S:descriptive[feature=visitor_tz&value=1 west].adj_margin|s2}} ({{S:descriptive[feature=visitor_tz&value=1 west].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=1 west].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_tz&value=1 west].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=1 west].adj_date_hi|s2}}) |
|  | none | {{S:descriptive[feature=visitor_tz&value=none].games|i}} | {{S:descriptive[feature=visitor_tz&value=none].home_wins|i}} ({{S:descriptive[feature=visitor_tz&value=none].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_tz&value=none].mean_margin|s2}} | {{S:descriptive[feature=visitor_tz&value=none].adj_margin|s2}} ({{S:descriptive[feature=visitor_tz&value=none].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=none].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_tz&value=none].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=none].adj_date_hi|s2}}) |
|  | 1 east | {{S:descriptive[feature=visitor_tz&value=1 east].games|i}} | {{S:descriptive[feature=visitor_tz&value=1 east].home_wins|i}} ({{S:descriptive[feature=visitor_tz&value=1 east].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_tz&value=1 east].mean_margin|s2}} | {{S:descriptive[feature=visitor_tz&value=1 east].adj_margin|s2}} ({{S:descriptive[feature=visitor_tz&value=1 east].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=1 east].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_tz&value=1 east].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=1 east].adj_date_hi|s2}}) |
|  | 2-3 east | {{S:descriptive[feature=visitor_tz&value=2-3 east].games|i}} | {{S:descriptive[feature=visitor_tz&value=2-3 east].home_wins|i}} ({{S:descriptive[feature=visitor_tz&value=2-3 east].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_tz&value=2-3 east].mean_margin|s2}} | {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_margin|s2}} ({{S:descriptive[feature=visitor_tz&value=2-3 east].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_date_hi|s2}}) |
| Visitor miles | 0-250 | {{S:descriptive[feature=visitor_miles&value=0-250].games|i}} | {{S:descriptive[feature=visitor_miles&value=0-250].home_wins|i}} ({{S:descriptive[feature=visitor_miles&value=0-250].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_miles&value=0-250].mean_margin|s2}} | {{S:descriptive[feature=visitor_miles&value=0-250].adj_margin|s2}} ({{S:descriptive[feature=visitor_miles&value=0-250].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=0-250].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_miles&value=0-250].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=0-250].adj_date_hi|s2}}) |
|  | 250-750 | {{S:descriptive[feature=visitor_miles&value=250-750].games|i}} | {{S:descriptive[feature=visitor_miles&value=250-750].home_wins|i}} ({{S:descriptive[feature=visitor_miles&value=250-750].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_miles&value=250-750].mean_margin|s2}} | {{S:descriptive[feature=visitor_miles&value=250-750].adj_margin|s2}} ({{S:descriptive[feature=visitor_miles&value=250-750].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=250-750].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_miles&value=250-750].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=250-750].adj_date_hi|s2}}) |
|  | 750-1,250 | {{S:descriptive[feature=visitor_miles&value=750-1250].games|i}} | {{S:descriptive[feature=visitor_miles&value=750-1250].home_wins|i}} ({{S:descriptive[feature=visitor_miles&value=750-1250].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_miles&value=750-1250].mean_margin|s2}} | {{S:descriptive[feature=visitor_miles&value=750-1250].adj_margin|s2}} ({{S:descriptive[feature=visitor_miles&value=750-1250].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=750-1250].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_miles&value=750-1250].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=750-1250].adj_date_hi|s2}}) |
|  | 1,250-1,750 | {{S:descriptive[feature=visitor_miles&value=1250-1750].games|i}} | {{S:descriptive[feature=visitor_miles&value=1250-1750].home_wins|i}} ({{S:descriptive[feature=visitor_miles&value=1250-1750].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_miles&value=1250-1750].mean_margin|s2}} | {{S:descriptive[feature=visitor_miles&value=1250-1750].adj_margin|s2}} ({{S:descriptive[feature=visitor_miles&value=1250-1750].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=1250-1750].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_miles&value=1250-1750].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=1250-1750].adj_date_hi|s2}}) |
|  | 1,750+ | {{S:descriptive[feature=visitor_miles&value=1750+].games|i}} | {{S:descriptive[feature=visitor_miles&value=1750+].home_wins|i}} ({{S:descriptive[feature=visitor_miles&value=1750+].home_win_share|p1}}%) | {{S:descriptive[feature=visitor_miles&value=1750+].mean_margin|s2}} | {{S:descriptive[feature=visitor_miles&value=1750+].adj_margin|s2}} ({{S:descriptive[feature=visitor_miles&value=1750+].adj_game_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=1750+].adj_game_hi|s2}}; {{S:descriptive[feature=visitor_miles&value=1750+].adj_date_lo|s2}} to {{S:descriptive[feature=visitor_miles&value=1750+].adj_date_hi|s2}}) |

Road-trip game 1 to 5+ ({{S:descriptive[feature=visitor_trip_game&value=1].games|i}} / {{S:descriptive[feature=visitor_trip_game&value=2].games|i}} / {{S:descriptive[feature=visitor_trip_game&value=3].games|i}} / {{S:descriptive[feature=visitor_trip_game&value=4].games|i}} / {{S:descriptive[feature=visitor_trip_game&value=5+].games|i}} games) and home-stand game 1 to 5+ ({{S:descriptive[feature=home_stand_game&value=1].games|i}} / {{S:descriptive[feature=home_stand_game&value=2].games|i}} / {{S:descriptive[feature=home_stand_game&value=3].games|i}} / {{S:descriptive[feature=home_stand_game&value=4].games|i}} / {{S:descriptive[feature=home_stand_game&value=5+].games|i}}): their adjusted
margins and intervals are in the JSON.

Reading: rest difference, third-in-four and back-to-back overlap (a visitor on a back-to-back is usually
short of rest). The longest trips run **against** production's term: where the visitor crossed 2-3 time
zones east the home side did {{S:descriptive[feature=visitor_tz&value=2-3 east].adj_margin|a2}} points worse than an average game, interval excluding 0, and
after 1,750+ miles {{S:descriptive[feature=visitor_miles&value=1750+].adj_margin|a2}} worse, date interval reaching {{S:descriptive[feature=visitor_miles&value=1750+].adj_date_hi|s2}}. These rows mix travel with who
travels (western teams going east); the strength adjustment does not separate them. The adjusted
figures are relative to the average game, whose home side already gains about {{S:term_size.home_term_points|d1}} points.

### Production's term, constants refitted (points; 95% by game)
| Component (visitor minus home) | Production | Fit seasons | Holdout | Games with it (fit / holdout) |
|---|---:|---|---|---:|
| per 1,000 miles | {{R:prod_constants.per_1000_miles|d2}} | {{S:term_size.components[component=d_k_miles].fitted_points|s2}} ({{S:term_size.components[component=d_k_miles].game_lo|s2}} to {{S:term_size.components[component=d_k_miles].game_hi|s2}}) | {{H:term_size_holdout.components[component=d_k_miles].fitted_points|s2}} ({{H:term_size_holdout.components[component=d_k_miles].game_lo|s2}} to {{H:term_size_holdout.components[component=d_k_miles].game_hi|s2}}) | {{S:term_size.components[component=d_k_miles].games_nonzero|i}} / {{H:term_size_holdout.components[component=d_k_miles].games_nonzero|i}} |
| per zone east | {{R:prod_constants.east_per_hour|d2}} | {{S:term_size.components[component=d_tz_east].fitted_points|s2}} ({{S:term_size.components[component=d_tz_east].game_lo|s2}} to {{S:term_size.components[component=d_tz_east].game_hi|s2}}) | {{H:term_size_holdout.components[component=d_tz_east].fitted_points|s2}} ({{H:term_size_holdout.components[component=d_tz_east].game_lo|s2}} to {{H:term_size_holdout.components[component=d_tz_east].game_hi|s2}}) | {{S:term_size.components[component=d_tz_east].games_nonzero|i}} / {{H:term_size_holdout.components[component=d_tz_east].games_nonzero|i}} |
| per zone west | {{R:prod_constants.west_per_hour|d2}} | {{S:term_size.components[component=d_tz_west].fitted_points|s2}} ({{S:term_size.components[component=d_tz_west].game_lo|s2}} to {{S:term_size.components[component=d_tz_west].game_hi|s2}}) | {{H:term_size_holdout.components[component=d_tz_west].fitted_points|s2}} ({{H:term_size_holdout.components[component=d_tz_west].game_lo|s2}} to {{H:term_size_holdout.components[component=d_tz_west].game_hi|s2}}) | {{S:term_size.components[component=d_tz_west].games_nonzero|i}} / {{H:term_size_holdout.components[component=d_tz_west].games_nonzero|i}} |
| altitude, back-to-back | {{R:prod_constants.altitude_b2b|d2}} | {{S:term_size.components[component=d_alt_b2b].fitted_points|s2}} ({{S:term_size.components[component=d_alt_b2b].game_lo|s2}} to {{S:term_size.components[component=d_alt_b2b].game_hi|s2}}) | {{H:term_size_holdout.components[component=d_alt_b2b].fitted_points|s2}} ({{H:term_size_holdout.components[component=d_alt_b2b].game_lo|s2}} to {{H:term_size_holdout.components[component=d_alt_b2b].game_hi|s2}}) | {{S:term_size.components[component=d_alt_b2b].games_nonzero|i}} / {{H:term_size_holdout.components[component=d_alt_b2b].games_nonzero|i}} |
| altitude, rested | {{R:prod_constants.altitude_rested|d2}} | {{S:term_size.components[component=d_alt_rested].fitted_points|s2}} ({{S:term_size.components[component=d_alt_rested].game_lo|s2}} to {{S:term_size.components[component=d_alt_rested].game_hi|s2}}) | {{H:term_size_holdout.components[component=d_alt_rested].fitted_points|s2}} ({{H:term_size_holdout.components[component=d_alt_rested].game_lo|s2}} to {{H:term_size_holdout.components[component=d_alt_rested].game_hi|s2}}) | {{S:term_size.components[component=d_alt_rested].games_nonzero|i}} / {{H:term_size_holdout.components[component=d_alt_rested].games_nonzero|i}} |
| back-to-back | {{R:prod_constants.b2b|d2}} | {{S:term_size.components[component=d_b2b].fitted_points|s2}} ({{S:term_size.components[component=d_b2b].game_lo|s2}} to {{S:term_size.components[component=d_b2b].game_hi|s2}}) | {{H:term_size_holdout.components[component=d_b2b].fitted_points|s2}} ({{H:term_size_holdout.components[component=d_b2b].game_lo|s2}} to {{H:term_size_holdout.components[component=d_b2b].game_hi|s2}}) | {{S:term_size.components[component=d_b2b].games_nonzero|i}} / {{H:term_size_holdout.components[component=d_b2b].games_nonzero|i}} |

Production constants outside their fit-season interval: {{A:derived.fit_components_outside.count|i}}. On the holdout, constants outside their interval:
{{A:derived.holdout_components_outside.count|i}} ({{A:derived.holdout_components_outside.names|w}}; games with it: {{A:derived.holdout_components_outside.games|w}}). The altitude
intervals on the holdout rest on {{H:term_size_holdout.components[component=d_alt_b2b].games_nonzero|i}} and {{H:term_size_holdout.components[component=d_alt_rested].games_nonzero|i}} games. Only the back-to-back is clearly above zero in
the fit seasons and the holdout alike. Date-block intervals are in the JSONs and tell the same
story. These are team-level model figures, not a ranking of anything.

### Forecasts (regular season, Brier; difference against the reference, 95% by game)
| Variant | Fit seasons, leave one out ({{S:loso.diffs[set=fit_loso_regular_all&model=rest].games|i}}) | Holdout ({{H:holdout.diffs[set=holdout_regular_all&model=rest].games|i}}) | Verdict |
|---|---|---|---|
| reference | {{S:loso.scores[set=fit_loso_regular_all&model=ref].brier|d4}} | {{H:holdout.scores[set=holdout_regular_all&model=ref].brier|d4}} | |
| rest | {{S:loso.diffs[set=fit_loso_regular_all&model=rest].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=rest].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=rest].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=rest].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=rest].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=rest].game_hi|s4}}) | no different (checks disagree) |
| travel | {{S:loso.diffs[set=fit_loso_regular_all&model=travel].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=travel].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=travel].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=travel].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=travel].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=travel].game_hi|s4}}) | no different |
| both | {{S:loso.diffs[set=fit_loso_regular_all&model=both].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=both].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=both].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=both].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=both].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=both].game_hi|s4}}) | no different (checks disagree) |
| prod_own | {{S:loso.diffs[set=fit_loso_regular_all&model=prod_own].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=prod_own].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=prod_own].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=prod_own].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=prod_own].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=prod_own].game_hi|s4}}) | no different (checks disagree) |
| prod_addon | {{S:loso.diffs[set=fit_loso_regular_all&model=prod_addon].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=prod_addon].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=prod_addon].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=prod_addon].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=prod_addon].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=prod_addon].game_hi|s4}}) | no different (checks disagree) |
| prod_scaled | {{S:loso.diffs[set=fit_loso_regular_all&model=prod_scaled].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=prod_scaled].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=prod_scaled].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=prod_scaled].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=prod_scaled].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=prod_scaled].game_hi|s4}}) | no different (checks disagree) |
| prod_refit | {{S:loso.diffs[set=fit_loso_regular_all&model=prod_refit].brier_diff|s4}} ({{S:loso.diffs[set=fit_loso_regular_all&model=prod_refit].game_lo|s4}} to {{S:loso.diffs[set=fit_loso_regular_all&model=prod_refit].game_hi|s4}}) | {{H:holdout.diffs[set=holdout_regular_all&model=prod_refit].brier_diff|s4}} ({{H:holdout.diffs[set=holdout_regular_all&model=prod_refit].game_lo|s4}} to {{H:holdout.diffs[set=holdout_regular_all&model=prod_refit].game_hi|s4}}) | no different (checks disagree) |

Date-block intervals agree with the game intervals on every verdict (JSON). Added check, decides
nothing: resampled by season-week ({{A:brier_pairs[set=fit_loso_regular_all&block=season_week&variant=rest].blocks|i}} fit blocks, {{A:brier_pairs[set=holdout_regular_all&block=season_week&variant=rest].blocks|i}} holdout) and by home team-season
({{A:brier_pairs[set=fit_loso_regular_all&block=home_team_season&variant=rest].blocks|i}} and {{A:brier_pairs[set=holdout_regular_all&block=home_team_season&variant=rest].blocks|i}}), every fit-season interval except travel stays wholly below zero (for
example rest {{A:brier_pairs[set=fit_loso_regular_all&block=home_team_season&variant=rest].lo|d4}} to {{A:brier_pairs[set=fit_loso_regular_all&block=home_team_season&variant=rest].hi|d4}} by home team-season) and every holdout interval includes
zero (for example `prod_own` {{A:brier_pairs[set=holdout_regular_all&block=home_team_season&variant=prod_own].lo|d4}} to {{A:brier_pairs[set=holdout_regular_all&block=home_team_season&variant=prod_own].hi|d4}}), the same pattern as the game and date blocks.
Log-loss tells the same story. Postseason: every difference includes 0. 2026-27 (shown, never fitted,
{{H:games.current_regular|i}} games): `prod_own` {{H:current.diffs[set=current_regular_all&model=prod_own].brier_diff|d4}} ({{H:current.diffs[set=current_regular_all&model=prod_own].game_lo|d4}} to {{H:current.diffs[set=current_regular_all&model=prod_own].game_hi|d4}}), `rest` {{H:current.diffs[set=current_regular_all&model=rest].brier_diff|d4}}
({{H:current.diffs[set=current_regular_all&model=rest].game_lo|d4}} to {{H:current.diffs[set=current_regular_all&model=rest].game_hi|d4}}); in its later games (both teams past 20 games, {{H:current.diffs[set=current_regular_later&model=rest].games|i}} games) `rest` is
{{H:current.diffs[set=current_regular_later&model=rest].brier_diff|d4}} ({{H:current.diffs[set=current_regular_later&model=rest].game_lo|d4}} to {{H:current.diffs[set=current_regular_later&model=rest].game_hi|d4}}), shown only, a small set.

### Across seasons (visitor back-to-back gap, adjusted points; game bootstrap)
| Season | Back-to-back team-games | Visitor b2b games | Visitor b2b gap | lambda |
|---|---:|---:|---|---|
| 2006-07 | {{S:schedule_load[season=2007].b2b_team_games|i}} of {{S:schedule_load[season=2007].team_games|i}} | {{S:season_effects[season=2007].visitor_b2b_games|i}} | {{S:season_effects[season=2007].visitor_b2b_points|s2}} ({{S:season_effects[season=2007].visitor_b2b_lo|s2}} to {{S:season_effects[season=2007].visitor_b2b_hi|s2}}) | no arena (New Jersey, Seattle) |
| 2007-08 | {{S:schedule_load[season=2008].b2b_team_games|i}} of {{S:schedule_load[season=2008].team_games|i}} | {{S:season_effects[season=2008].visitor_b2b_games|i}} | {{S:season_effects[season=2008].visitor_b2b_points|s2}} ({{S:season_effects[season=2008].visitor_b2b_lo|s2}} to {{S:season_effects[season=2008].visitor_b2b_hi|s2}}) | no arena (New Jersey, Seattle) |
| 2008-09 | {{S:schedule_load[season=2009].b2b_team_games|i}} of {{S:schedule_load[season=2009].team_games|i}} | {{S:season_effects[season=2009].visitor_b2b_games|i}} | {{S:season_effects[season=2009].visitor_b2b_points|s2}} ({{S:season_effects[season=2009].visitor_b2b_lo|s2}} to {{S:season_effects[season=2009].visitor_b2b_hi|s2}}) | no arena (New Jersey, Seattle) |
| 2009-10 | {{S:schedule_load[season=2010].b2b_team_games|i}} of {{S:schedule_load[season=2010].team_games|i}} | {{S:season_effects[season=2010].visitor_b2b_games|i}} | {{S:season_effects[season=2010].visitor_b2b_points|s2}} ({{S:season_effects[season=2010].visitor_b2b_lo|s2}} to {{S:season_effects[season=2010].visitor_b2b_hi|s2}}) | no arena (New Jersey, Seattle) |
| 2010-11 | {{S:schedule_load[season=2011].b2b_team_games|i}} of {{S:schedule_load[season=2011].team_games|i}} | {{S:season_effects[season=2011].visitor_b2b_games|i}} | {{S:season_effects[season=2011].visitor_b2b_points|s2}} ({{S:season_effects[season=2011].visitor_b2b_lo|s2}} to {{S:season_effects[season=2011].visitor_b2b_hi|s2}}) | no arena (New Jersey, Seattle) |
| 2011-12 (66 games) | {{S:schedule_load[season=2012].b2b_team_games|i}} of {{S:schedule_load[season=2012].team_games|i}} | {{S:season_effects[season=2012].visitor_b2b_games|i}} | {{S:season_effects[season=2012].visitor_b2b_points|s2}} ({{S:season_effects[season=2012].visitor_b2b_lo|s2}} to {{S:season_effects[season=2012].visitor_b2b_hi|s2}}) | no arena (New Jersey, Seattle) |
| 2013-14 | {{S:schedule_load[season=2014].b2b_team_games|i}} of {{S:schedule_load[season=2014].team_games|i}} | {{S:season_effects[season=2014].visitor_b2b_games|i}} | {{S:season_effects[season=2014].visitor_b2b_points|s2}} ({{S:season_effects[season=2014].visitor_b2b_lo|s2}} to {{S:season_effects[season=2014].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2014].lambda|d2}} ({{S:season_effects[season=2014].lambda_lo|d2}} to {{S:season_effects[season=2014].lambda_hi|d2}}) |
| 2017-18 | {{S:schedule_load[season=2018].b2b_team_games|i}} of {{S:schedule_load[season=2018].team_games|i}} | {{S:season_effects[season=2018].visitor_b2b_games|i}} | {{S:season_effects[season=2018].visitor_b2b_points|s2}} ({{S:season_effects[season=2018].visitor_b2b_lo|s2}} to {{S:season_effects[season=2018].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2018].lambda|d2}} ({{S:season_effects[season=2018].lambda_lo|d2}} to {{S:season_effects[season=2018].lambda_hi|d2}}) |
| 2018-19 | {{S:schedule_load[season=2019].b2b_team_games|i}} of {{S:schedule_load[season=2019].team_games|i}} | {{S:season_effects[season=2019].visitor_b2b_games|i}} | {{S:season_effects[season=2019].visitor_b2b_points|s2}} ({{S:season_effects[season=2019].visitor_b2b_lo|s2}} to {{S:season_effects[season=2019].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2019].lambda|d2}} ({{S:season_effects[season=2019].lambda_lo|d2}} to {{S:season_effects[season=2019].lambda_hi|d2}}) |
| 2020-21 | {{S:schedule_load[season=2021].b2b_team_games|i}} of {{S:schedule_load[season=2021].team_games|i}} | {{S:season_effects[season=2021].visitor_b2b_games|i}} | {{S:season_effects[season=2021].visitor_b2b_points|s2}} ({{S:season_effects[season=2021].visitor_b2b_lo|s2}} to {{S:season_effects[season=2021].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2021].lambda|d2}} ({{S:season_effects[season=2021].lambda_lo|d2}} to {{S:season_effects[season=2021].lambda_hi|d2}}) |
| 2021-22 | {{S:schedule_load[season=2022].b2b_team_games|i}} of {{S:schedule_load[season=2022].team_games|i}} | {{S:season_effects[season=2022].visitor_b2b_games|i}} | {{S:season_effects[season=2022].visitor_b2b_points|s2}} ({{S:season_effects[season=2022].visitor_b2b_lo|s2}} to {{S:season_effects[season=2022].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2022].lambda|d2}} ({{S:season_effects[season=2022].lambda_lo|d2}} to {{S:season_effects[season=2022].lambda_hi|d2}}) |
| 2022-23 | {{S:schedule_load[season=2023].b2b_team_games|i}} of {{S:schedule_load[season=2023].team_games|i}} | {{S:season_effects[season=2023].visitor_b2b_games|i}} | {{S:season_effects[season=2023].visitor_b2b_points|s2}} ({{S:season_effects[season=2023].visitor_b2b_lo|s2}} to {{S:season_effects[season=2023].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2023].lambda|d2}} ({{S:season_effects[season=2023].lambda_lo|d2}} to {{S:season_effects[season=2023].lambda_hi|d2}}) |
| 2023-24 | {{S:schedule_load[season=2024].b2b_team_games|i}} of {{S:schedule_load[season=2024].team_games|i}} | {{S:season_effects[season=2024].visitor_b2b_games|i}} | {{S:season_effects[season=2024].visitor_b2b_points|s2}} ({{S:season_effects[season=2024].visitor_b2b_lo|s2}} to {{S:season_effects[season=2024].visitor_b2b_hi|s2}}) | {{S:season_effects[season=2024].lambda|d2}} ({{S:season_effects[season=2024].lambda_lo|d2}} to {{S:season_effects[season=2024].lambda_hi|d2}}) |
| 2024-25 (holdout) | {{H:schedule_load[season=2025].b2b_team_games|i}} of {{H:schedule_load[season=2025].team_games|i}} | {{H:season_effects[season=2025].visitor_b2b_games|i}} | {{H:season_effects[season=2025].visitor_b2b_points|s2}} ({{H:season_effects[season=2025].visitor_b2b_lo|s2}} to {{H:season_effects[season=2025].visitor_b2b_hi|s2}}) | {{H:season_effects[season=2025].lambda|d2}} ({{H:season_effects[season=2025].lambda_lo|d2}} to {{H:season_effects[season=2025].lambda_hi|d2}}) |
| 2025-26 (holdout) | {{H:schedule_load[season=2026].b2b_team_games|i}} of {{H:schedule_load[season=2026].team_games|i}} | {{H:season_effects[season=2026].visitor_b2b_games|i}} | {{H:season_effects[season=2026].visitor_b2b_points|s2}} ({{H:season_effects[season=2026].visitor_b2b_lo|s2}} to {{H:season_effects[season=2026].visitor_b2b_hi|s2}}) | {{H:season_effects[season=2026].lambda|d2}} ({{H:season_effects[season=2026].lambda_lo|d2}} to {{H:season_effects[season=2026].lambda_hi|d2}}) |
| 2026-27 (to Dec 17) | {{H:schedule_load[season=2027].b2b_team_games|i}} of {{H:schedule_load[season=2027].team_games|i}} | {{H:season_effects[season=2027].visitor_b2b_games|i}} | {{H:season_effects[season=2027].visitor_b2b_points|s2}} ({{H:season_effects[season=2027].visitor_b2b_lo|s2}} to {{H:season_effects[season=2027].visitor_b2b_hi|s2}}) | {{H:season_effects[season=2027].lambda|d2}} ({{H:season_effects[season=2027].lambda_lo|d2}} to {{H:season_effects[season=2027].lambda_hi|d2}}) |

By era (date block, all rest terms together): 2006-07 to 2011-12 {{S:era_effects[era=2006-07 to 2011-12].visitor_b2b_points|s2}} ({{S:era_effects[era=2006-07 to 2011-12].visitor_b2b_date_lo|s2}} to {{S:era_effects[era=2006-07 to 2011-12].visitor_b2b_date_hi|s2}}; {{S:era_effects[era=2006-07 to 2011-12].visitor_b2b_games|i}} visitor back-to-back games); 2013-14 to
2018-19 {{S:era_effects[era=2013-14 to 2018-19].visitor_b2b_points|s2}} ({{S:era_effects[era=2013-14 to 2018-19].visitor_b2b_date_lo|s2}} to {{S:era_effects[era=2013-14 to 2018-19].visitor_b2b_date_hi|s2}}; {{S:era_effects[era=2013-14 to 2018-19].visitor_b2b_games|i}} visitor back-to-back games); 2020-21 to 2023-24 {{S:era_effects[era=2020-21 to 2023-24].visitor_b2b_points|s2}} ({{S:era_effects[era=2020-21 to 2023-24].visitor_b2b_date_lo|s2}} to {{S:era_effects[era=2020-21 to 2023-24].visitor_b2b_date_hi|s2}}; {{S:era_effects[era=2020-21 to 2023-24].visitor_b2b_games|i}} visitor back-to-back games). The
eras cannot be told apart; each season's own interval (2006-07 to 2023-24) is {{A:derived.season_gap_width_min|d1}} to {{A:derived.season_gap_width_max|d1}} points wide, so one season is too few to
see a change of a point. kailot-harris/NBA_analytics#518 found players resting much more often on the second night of a
back-to-back in recent seasons (its own figures, not recomputed here); that does not show as a larger
team gap here, and these games cannot separate a rested player from a tired team.

Game tables: `docs/research/rest_travel_games_fit.csv`, `docs/research/rest_travel_games_holdout.csv`.

## What could be shown
Nothing new for the site. Recommendation only.

## Recommendations for the owner
1. **Keep production's travel-and-rest term for now.** Its overall size cannot be told from right
   (lambda {{S:term_size.lambda|d2}}, {{S:term_size.lambda_game.1|d2}} to {{S:term_size.lambda_game.2|d2}} fit; {{H:term_size_holdout.lambda|d2}}, {{H:term_size_holdout.lambda_game.1|d2}} to {{H:term_size_holdout.lambda_game.2|d2}} holdout); both intervals are wide.
2. **Do not retune its parts on this evidence.** The back-to-back constant ({{R:prod_constants.b2b|d2}}) is inside its interval
   ({{S:term_size.components[component=d_b2b].game_lo|d2}} to {{S:term_size.components[component=d_b2b].game_hi|d2}}). Distance and time zones cannot be told from zero on the fit seasons (per 1,000 miles
   {{S:term_size.components[component=d_k_miles].game_lo|s2}} to {{S:term_size.components[component=d_k_miles].game_hi|s2}}, per zone east {{S:term_size.components[component=d_tz_east].game_lo|s2}} to {{S:term_size.components[component=d_tz_east].game_hi|s2}}, per zone west {{S:term_size.components[component=d_tz_west].game_lo|s2}} to {{S:term_size.components[component=d_tz_west].game_hi|s2}} points), the longest
   trips run against the term there, and the east time zone and altitude disagree between fit and
   holdout. A back-to-back-only term was not a pre-set variant and is not tested.
3. **Do not expect accuracy from it.** On the holdout it lowers Brier by about {{H:holdout.diffs[set=holdout_regular_all&model=prod_own].brier_diff|a4}}, an interval
   that includes 0.
4. **If the term is kept, fix placement:** NBA Cup knockout and international games at their real venue;
   daylight saving (Phoenix); arenas that moved (Golden State to 2018-19, Clippers from 2024-25).
5. **Trace the {{S:production_log_2027.differ|i}} of {{S:production_log_2027.matched|i}} 2026-27 games** where the logged term differs from this reproduction.

## Limits
- Current arenas only; no neutral sites; no daylight saving; no travel the schedule does not show.
- Games missing from the release make some rest values too long.
- The strength adjustment comes from earlier games of the same season and is weak early on.
- Player rest is not observed; the team figure includes it. Descriptive rows mix travel with who travels.
- `prod_own` uses `11.8` alone as production's sigma, the largest the term can be in production.
- Production's whole forecast is player-based and cannot be rebuilt for past seasons; the term is tested
  beside kailot-harris/NBA_analytics#559's team rating, not inside production's forecast.

## Not checked
- Rest days against an outside schedule read by a person: the {{A:derived.handcheck_rows|i}}-row check is automated, and the
  box-score comparison covers rest days only, and only the {{A:handcheck_box.in_box|ti}} rows from 2018-19 on.
- Miles against any outside distance source: none was used; miles come only from the script's own
  haversine on `ARENA_DB`.
- Number of neutral-site, international and Las Vegas NBA Cup games in the seasons used (no venue data in
  the repo).
- The {{S:production_log_2027.differ|i}} differing 2026-27 logged terms.
- Which games are missing from the release.
- kailot-harris/NBA_analytics#561's schedule-terms results.

## Reproduce
From a worktree beside `fourth-quarter-556`: `RT_PHASE=rules|fit Rscript tools/rest_travel_study.R`; the
holdout phase refuses while its results file exists. Then `Rscript tools/rest_travel_added_checks.R`,
which writes the added-checks JSON, re-renders this file from its template and fails if they differ.
