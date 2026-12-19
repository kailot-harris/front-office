# NFL home advantage by season, and the size of the forecast's home term (NFL_analytics#439)

Skill: stat-study v1.2. Source commit recorded in the results: `{{r$source_commit}}`; the holdout
ran with uncommitted script edits on top of it (committed later in `4e50340c`; see "What ran, and when"). Script: `tools/home_advantage_study.R`
(helpers `tools/home_advantage_helpers.R`). Research only: nothing here changes the pipeline or
the site. Rules: `docs/research/home_advantage_rules.md`, committed before any forecast of this
study was scored. Every figure below is filled in from the committed JSON files
(`home_advantage_study_results.json`, `_frozen.json`, `_fit.json`, and the post-hoc
`_supplement.json` and `_amendment.json`) by `tools/home_advantage_render.R` (template
`docs/research/home_advantage_study.template.md`). `--check` fails if this file and the JSON
disagree, and the render stops if the template types a number outside a placeholder (other than
years, the numbers 0 to 5 and the rule constants listed in the render script).

## Answer
- **Keep {{n(r$settings$h_ref)}}: it is the no-change default, and nothing tested beat it.** The current home term
  ({{n(r$settings$h_ref)}} points) cannot be told apart from right. Two cautions. First, {{n(r$settings$h_ref)}} was itself set from
  2016-2025, the very seasons held out here, so as the comparator it is partly in-sample there
  (this favours it); the same holds for the forecast's sigma ({{n(r$settings$sigma)}}) and for the
  Elo K ({{r$settings$elo_k}}), both fitted on 2003-2025. Second, many other sizes fit about as
  well. Post hoc (added at review, `home_advantage_supplement.json`), a fixed term is "not shown
  worse than {{n(r$settings$h_ref)}}" when neither block interval of its Brier difference lies wholly above 0: on the
  holdout ({{cnt(r$part4$holdout_main$games)}} non-neutral regular-season games) that holds from
  {{n(sp$holdout$equal_low, 1)}} to {{n(sp$holdout$equal_high, 1)}} points, without 2020 from
  {{n(sp$holdout_without_2020$equal_low, 1)}} to {{n(sp$holdout_without_2020$equal_high, 1)}}, and on the
  fit seasons 2005-2015 from {{n(sp$fit_seasons$equal_low, 1)}} to {{n(sp$fit_seasons$equal_high, 1)}}
  (the top of the range tried). Only about {{n(max(sp$fit_seasons$equal_low, sp$holdout$equal_low), 1)}} to
  {{n(min(sp$fit_seasons$equal_high, sp$holdout$equal_high), 1)}} is not shown worse in both periods.
- No other size or moving term forecast better on the holdout. A term that follows the last
  {{fz$W}} seasons (Brier difference {{n(r$part4$holdout_main$diff_vs_ref$season_prev$mean, 4)}},
  week-block interval {{ivb(r$part4$holdout_main$diff_vs_ref$season_prev$week)}}) and an Elo-style
  term that moves with every home result ({{n(r$part4$holdout_main$diff_vs_ref$dynamic$mean, 4)}},
  {{ivb(r$part4$holdout_main$diff_vs_ref$dynamic$week)}}) cannot be told apart from {{n(r$settings$h_ref)}}: on week
  blocks, Brier differences smaller than about {{hw(r$part4$holdout_main$diff_vs_ref$season_prev$week)}}
  and {{hw(r$part4$holdout_main$diff_vs_ref$dynamic$week)}} (half the interval width) could not be
  detected. The larger fixed term fitted on 2002-2015 ({{n(fz$h_fixed, 2)}} points) did worse with 2020 included
  ({{n(r$part4$holdout_main$diff_vs_ref$fixed$mean, 4)}}, {{ivb(r$part4$holdout_main$diff_vs_ref$fixed$week)}})
  and cannot be told apart without 2020 (detectable on week blocks: about
  {{hw(r$part4$holdout_main_without_2020$diff_vs_ref$fixed$week)}}). A term of 0 cannot be told apart
  with 2020 (detectable: about {{hw(r$part4$holdout_main$diff_vs_ref$zero$week)}}) and is worse without it.
- **The home win share is lower in recent seasons; a fall in the margin is not shown.** Home teams won {{pc(r$part2$fit_vs_holdout$win_share_without_2020$fit_mean)}}
  of {{cnt(r$part2$fit_vs_holdout$win_share_without_2020$fit_games)}} games in 2002-2015 and
  {{pc(r$part2$fit_vs_holdout$win_share_without_2020$holdout_mean)}} of {{cnt(r$part2$fit_vs_holdout$win_share_without_2020$holdout_games)}}
  in 2016-2025 without 2020; the mean home margin was {{n(r$part2$fit_vs_holdout$margin_without_2020$fit_mean)}}
  and {{n(r$part2$fit_vs_holdout$margin_without_2020$holdout_mean)}} points. Only one figure excludes
  no change: the season-by-season win share falls by about
  {{n(-100*r$part2$trend$win_share_without_2020$slope_per_season, 2)}} points of share a season (interval
  {{iv(-100*r$part2$trend$win_share_without_2020$slope_hi, -100*r$part2$trend$win_share_without_2020$slope_lo, 2)}},
  {{r$part2$trend$win_share_without_2020$season_blocks}} season blocks, fewer than 30, so rough). Without 2020 the margin and
  adjusted-margin slopes' intervals touch 0, and every difference between the two periods crosses 0.
  The adjusted-margin difference without 2020 is borderline: its week-block interval
  ({{ivb(r$part2$fit_vs_holdout$adjusted_without_2020$week, 2)}}) ends just above 0 on
  {{cnt(r$settings$n_boot)}} resamples, and a different seed could flip it. With 2020 in (amendment)
  it lies below 0 on both blocks ({{n(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$diff)}} points, week-block interval
  {{ivb(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$week, 2)}}).
  2020 (empty or limited stadiums) had almost no home advantage
  ({{n(r$part2$by_season$mean_margin[r$part2$by_season$season == 2020])}} points), and neither did
  2019 ({{n(r$part2$by_season$mean_margin[r$part2$by_season$season == 2019])}}).
- **Home advantage is not a team trait that can be measured here: do not rank.** Within a season the
  odd/even split-half r is at most {{n(max(r$part3$split_half$r_raw), 2)}} (bar for an early read: 0.5),
  and across seasons {{n(r$part3$across_seasons$r, 2)}} ({{cnt(r$part3$across_seasons$pairs)}} pairs).
  The real share of the variance between team-seasons is {{pc(r$part3$variance_split$real_share)}}
  (interval {{iv(100*r$part3$variance_split$lo, 100*r$part3$variance_split$hi, 1)}}%): no team signal is
  found beyond what game-to-game variation (which includes opponent strength) gives.
- **Neutral and international games** get the full home term in production. On
  {{cnt(r$part4$neutral_games$games)}} such games (2016 to 2026), a term of 0 instead cannot be told
  apart (game interval {{ivb(r$part4$neutral_games$diff_zero_minus_ref$game)}}; differences under about
  {{hw(r$part4$neutral_games$diff_zero_minus_ref$game)}} could not be detected on game blocks).

## Question
Is the fixed home term in the NFL game forecast still the right size, and has the home side's
advantage changed over the seasons? Units: the game (parts 2, 4, 5) and the team-season
(part 3). Population: NFL games 2002 to 2026 from the schedules cache; regular season is the
main set, postseason apart. A valid outcome is "the current figure cannot be told from right".
Issue NFL_analytics#439; seed {{r$settings$seed}}. Companion to NBA_analytics#561 (PR NBA_analytics#571).

## How production sets the home term (part 1)
- `config.R`: `NFL_HCA <- {{n(r$settings$h_ref)}}`, the mean home margin over 2016-2025 from
  `tools/derive_nfl_constants.R`.
- The game forecast is made in `run_team_ratings()` (`team_ratings_engine.R`) and combined by
  `compute_game_forecast()` (`tools/forecast_engine.R`): half ridge margin plus half Elo margin,
  then `pnorm(margin / NFL_MARGIN_SIGMA)`, sigma {{n(r$settings$sigma)}}.
  - Ridge half (`fit_ridge_massey()`, `tools/ridge_massey_model.R`): no explicit home term; the
    glmnet intercept learns one from earlier seasons at each run. `NFL_HCA` is used only if the
    ridge fit fails.
  - Elo half: `ELO_HCA_POINTS` = {{r$settings$elo_hca_points}} Elo points (`tools/elo_model.R`),
    divided by {{r$settings$elo_points_per_margin_pt}}: {{n(r$audit$production_home_term_elo_points)}}
    points, a FiveThirtyEight reference figure, not re-derived in this repo. K = {{r$settings$elo_k}}
    (`ELO_K_FACTOR`) was chosen by Brier on 2003-2025, which includes the holdout.
  - `NFL_HCA` is used directly by `playoff_odds_engine.R`, `playoff_simulator.R` (none in the
    Super Bowl), as the fallback intercept in `prediction_accuracy_logger.R`, and is published by
    `export_live_params.R` and `export_web_datasets.R`.
- Neutral sites: no forecast path reads `location`; a neutral-site or international game gets the
  full home term for the team listed as home.
- Rest and travel: not in the forecast (`tests/test_forecast_engine.R` checks fatigue has no
  effect on it).

So the single home term of this study stands for both halves: the Elo half's {{n(r$audit$production_home_term_elo_points)}} and `NFL_HCA`'s
{{n(r$settings$h_ref)}} differ by {{n(abs(r$settings$h_ref - r$audit$production_home_term_elo_points))}} point. The ridge intercept is not logged and was not examined.

## Data
- Schedules cache (`CACHE_SCHEDULES`, `nflreadr::load_schedules()`), read in place from the primary
  checkout's cache; nothing downloaded. Its hash and time were not recorded when the study read it;
  the cache is rewritten by the daily pipeline, so the file found later (hash in
  `home_advantage_amendment.json`) need not be the one read. The per-game file holds every input
  the scores use. Seasons 2002-2026; 2026 is in progress (shown, never fitted).
- The ledger (part 5) was read from this branch's base commit `{{am$part5_neutral$ledger_commit}}`
  (blob `{{substr(am$part5_neutral$ledger_blob, 1, 8)}}`); the amendment re-reads it there and reproduces
  part 5's count and Brier.
- Fit seasons 2002-2015 (scored walk-forward 2005-2015); holdout 2016-2025, forecast once; 2026
  to date shown once.
- Neutral games: {{cnt(sum(ne$neutral))}} flagged `Neutral` in the cache
  ({{cnt(sum(ne$neutral & ne$game_type == "REG"))}} regular season, {{cnt(sum(ne$game_type == "SB"))}}
  Super Bowls, {{cnt(sum(ne$neutral & ne$game_type == "WC"))}} wild-card game, 2024 season, played in
  Arizona) and {{cnt(sum(ne$elsewhere))}} listed as home games but played away from the home team's
  main stadium (all {{min(ne$season[ne$elsewhere])}}-{{max(ne$season[ne$elsewhere])}}:
  {{cnt(sum(ne$elsewhere & ne$home_team == "NO"))}} 2005 New Orleans home games at Giants Stadium and
  the Alamodome, {{cnt(sum(ne$elsewhere & ne$home_team == "BUF"))}} Buffalo home games at Toronto's
  Rogers Centre, {{cnt(sum(ne$elsewhere & ne$home_team == "MIN"))}} 2010 Minnesota home game at TCF Bank
  Stadium). All are left out of home-advantage figures and the main scores; every one is listed in
  the results JSON (`audit.neutral_and_elsewhere`). None of the played-elsewhere kind falls in the
  holdout, so the "counted as home" sensitivity run is the same as the main one there.
- Ties count as half a home win and as an outcome of 0.5:
  {{cnt(sum(sc$ties))}} in all ({{cnt(r$part4$holdout_main$ties)}} in the holdout main set).

## Method
- Strength: production's own Elo walk (`run_elo_walkforward()`, K = {{r$settings$elo_k}}, from 2002,
  regular season and postseason), unchanged and the same in every variant; its own updates use
  production's {{r$settings$elo_hca_points}} Elo points of home term in every variant. Pre-game difference
  `d` = (home Elo - away Elo) / {{r$settings$elo_points_per_margin_pt}}, with no home term. Forecast `pnorm((d + h) / {{n(r$settings$sigma)}})`;
  only `h` differs. Adjusted margin = home margin - `d`.
- Variants: **ref** `h` = {{n(r$settings$h_ref)}}; **zero** `h` = 0; **fixed** 2002-2015 mean adjusted margin
  ({{n(fz$h_fixed, 2)}}); **season_prev** mean adjusted margin of the previous W seasons
  (W = {{fz$W}}, chosen from {{paste(ru$settings$w_grid, collapse = ", ")}}); **dynamic** an Elo-style league term,
  `h <- h + lambda x (adjusted margin - h)` after each home game, lambda = {{fz$lambda}} chosen
  from {{paste(ru$settings$lambda_grid, collapse = ", ")}}. **lambda is the smallest value in the grid**: the fit seasons preferred
  the slowest-moving term on offer, which is close to a fixed term.
- Tuning is walk-forward only (each fit season scored with settings chosen on earlier fit
  seasons); final settings chosen on 2003-2015 and committed before the holdout was loaded.
- Scores: Brier (main) and log-loss. Intervals: 95% percentile, paired against ref,
  {{cnt(r$settings$n_boot_pred)}} resamples, three ways: game; week block (all games of a
  season-week; a week holds at most one game of each team, so it does not keep a team's games
  together); and home team-season block, the multi-game block (all home games of one team in
  one season: {{min(as.integer(names(am$home_games_per_team_season_without_2020)))}} to
  {{max(as.integer(names(am$home_games_per_team_season_without_2020)))}} non-neutral games;
  {{cnt(sum(unlist(am$home_games_per_team_season_without_2020)[as.integer(names(am$home_games_per_team_season_without_2020)) < as.integer(names(which.max(unlist(am$home_games_per_team_season_without_2020))))]))}}
  of {{cnt(sum(unlist(am$home_games_per_team_season_without_2020)))}} team-seasons, 2002-2025 without 2020, have fewer than
  the most common count, {{names(which.max(unlist(am$home_games_per_team_season_without_2020)))}}). It keeps a team's home games together but leaves the visiting team's games in
  other blocks. Intervals on fewer than 30 blocks are labelled so. Verdict on the holdout: **better** or **worse** only if
  both block intervals agree, otherwise "cannot be told apart". Season figures: {{cnt(r$settings$n_boot)}} resamples.
- Part 3: team-season figure = mean home margin - mean road margin, odd/even split within season,
  1 to 4 games of each kind per half; across-season r; variance split. Bars: rank at r >= 0.7,
  early read 0.5 to 0.7.

## Verification
- Look-ahead: unit tests (`tests/test_home_advantage_helpers.R`) check that later results never
  move an earlier term and that a walk-forward choice for a season never reads that season or a
  later one. In the fit phase, replacing every result from {{fit$lookahead_check$cut_date}} on
  changed no earlier strength figure (largest change {{fit$lookahead_check$max_change_strength}}),
  no earlier home term ({{fit$lookahead_check$max_change_terms}}), and no choice of W or lambda
  for 2005-2010 (unchanged: {{fit$lookahead_check$choices_unchanged}}).
- Look-ahead through the study's own path (added at review): `tests/test_home_advantage_core.R`
  runs the fit stage's tuning and scoring code (`ha_fit_core()` in `tools/home_advantage_core.R`,
  which the study script calls) on a synthetic schedule, and also runs
  `tools/home_advantage_study.R` itself (fit stage, end to end) on a synthetic cache. A planted
  later season with changed results leaves every fit figure, choice and frozen setting identical;
  changed results from a mid-season date leave all earlier figures and that season's choice
  unchanged; a control shows a changed fit season does change the output. With the season filter
  in `ha_fit_core()` removed, the first test fails (checked once by hand). The runner
  (`.github/scripts/run-tests.R`) runs every `tests/test_*.R`, so both test files are included.
- The refactor into `tools/home_advantage_core.R` did not change the fit: the fit stage re-run on
  the real data into a scratch folder gave a frozen file identical to the committed one and a fit
  file identical apart from `source_commit`.
- Second derivation: per-season mean home margins recomputed by a plain loop over the raw cache
  (largest difference {{r$second_derivation$season_margin_max_abs_diff}}); the holdout Brier of ref
  ({{n(r$second_derivation$holdout_brier_ref_loop, 4)}}) and of the dynamic term
  ({{n(r$second_derivation$holdout_brier_dynamic_loop, 4)}}) recomputed by a separate loop that
  rebuilds the dynamic path itself; both match to within 1e-12. The rules asked for the best
  variant's Brier: that is {{am$second_derivation_best$variant}}, recomputed in the amendment by a plain loop that
  rebuilds its term from the per-game file's own residuals, so it checks the averaging and the
  scoring, not the residuals themselves ({{n(am$second_derivation_best$brier_loop, 5)}}, difference
  {{format(am$second_derivation_best$abs_diff, digits = 2)}}).
- Hand-check of neutral labels: all {{cnt(nrow(ne))}} neutral and played-elsewhere games were read by the
  study author against the stadium name in the same table (not an outside source). No record of
  that reading was kept beyond the list itself, so it is asserted, not shown. None looked wrongly
  flagged. In {{cnt(sum(ne$season == 2025 & ne$game_type == "REG"))}}
  of them, all 2025 regular-season games, the stadium field names the listed home team's own
  stadium although the game is flagged neutral; the study goes by the flag.

## What ran, and when
Local time, 2026-12-18, from the session transcript and file times.
- Before the rules commit (`f2653d98`, 15:12:53):
  - 15:03:52: a print of `config.R`'s comment blocks around `NFL_MARGIN_SIGMA` and `NFL_HCA`
    showed production's own figures: its Brier on 2016-2025 before and after a change to sigma,
    its 2026 Brier, and mean home margins over 2002-2025 and 2016-2025 (the derivation of `NFL_HCA`).
  - 15:04 to 15:06: an inspection printed column names, game counts for a few seasons, a table of
    location by game type, neutral-game counts by season, the first part of the list of neutral
    regular-season games by stadium, the missing-score table, and the structure of the ledger
    including its first few logged probabilities and results; one more print showed one ledger row
    (a backtest row: its probability and result) and the count of rows by kind. No margin, win
    share or score was printed.
  - The rules stage printed counts only.
  - So production's scores and margins had been seen; no score of this study's forecasts had
    been computed or printed.
- Fit: run 15:12:59 to 15:13:08, printing the fit-season scores; committed 15:13:13 (`6d8e5e06`).
  Nothing changed between the run and the commit.
- Holdout, three runs, all with the script at `6d8e5e06` plus uncommitted edits (committed later in
  `4e50340c`):
  1. 15:13:29, after one edit (`na.rm = TRUE` in part 3's variance split, which changes nothing: no
     team-season lacks home or road games). It wrote the per-game file, every holdout forecast
     beside its outcome, at 15:13:36, then stopped at the second-derivation check. It printed no
     score. The check failed because its plain loop started the dynamic term from the frozen
     start value, which the frozen file stores to 4 decimals (the results JSON keeps the crash
     note, `audit.holdout_crash_note`).
  2. About 15:16, after three edits: the plain loop starts from the exact start value with a check
     that it matches the frozen one, a print of the second derivation, and the crash note. It
     re-read the saved forecasts and printed the holdout Brier of ref and dynamic; the results were
     then printed in full.
  3. 15:29:46, after the print was removed and the crash note reworded: the results file as
     committed. The per-game file is unchanged since 15:13:36.
- None of the edits between runs touches a forecast, a setting or a choice. The owner's rule
  of 2026-12-18 is that a rerun after a crash stands only if the crashed run printed or wrote no
  scores; run 1 wrote forecasts beside outcomes, from which scores follow, though it printed none.
  **The owner decided on 2026-12-18 that the rerun stands**: the forecasts were made once and never
  changed; only the scoring step was repeated.
- Holdout outputs committed 18:57 (`4e50340c`); review changes after that. The holdout was not
  run again. A gate (`ha_holdout_gate()` in `tools/home_advantage_core.R`, tested by
  `tests/test_home_advantage_gate.R` in a throwaway repository) was added at review, after this
  study's holdout, and cannot run for it. It refuses once the results file is committed; unless
  the fit and frozen files are committed and unchanged, the script, helpers and core committed and
  the tree clean; and whenever a per-game file already exists, unless the owner's approval is
  passed (`HA_RESCORE_APPROVED`). Before any forecast it writes a "started" receipt (commit, time,
  git blob hashes), so a crashed run leaves one; the end of the run adds the finish time and the
  output hashes. No receipt exists for this study's holdout.

## Amendment (dated 2026-12-18, post hoc)
Added at the second review, after the holdout was scored, in `tools/home_advantage_amendment.R`
(`home_advantage_amendment.json`). It forecasts nothing; it first recomputes the without-2020
figures the results JSON holds and stops on any difference. It does four things the rules asked
for and the study script did not: 2020 with and without in part 3, the win-share and adjusted
trends and the fit-versus-holdout rows; neutral games scored for every variant; the best
variant's second derivation; and the ledger's neutral row reported apart. No rule or choice uses it.

## Findings

### Part 2: home win share and margin by season
Non-neutral regular-season games. Intervals: week block ({{min(r$part2$by_season$blocks_week[r$part2$by_season$season <= 2025])}}
or {{max(r$part2$by_season$blocks_week[r$part2$by_season$season <= 2025])}} blocks a season, fewer than 30, so rough; team-season
blocks and game intervals in the JSON). Adjusted = home margin minus the Elo expectation.

| Season | Games | Home wins | Ties | Win share | Mean margin | Week-block interval (blocks) | Adjusted |
|---|---|---|---|---|---|---|---|
{{paste(apply(r$part2$by_season, 1, function(x) paste0("| ", x[["season"]], " | ", cnt(as.numeric(x[["games"]])), " | ", cnt(as.numeric(x[["home_wins"]])), " | ", cnt(as.numeric(x[["ties"]])), " | ", pc(as.numeric(x[["win_share"]])), " | ", n(as.numeric(x[["mean_margin"]])), " | ", iv(as.numeric(x[["mean_margin_week_lo"]]), as.numeric(x[["mean_margin_week_hi"]])), " (", cnt(as.numeric(x[["blocks_week"]])), ") | ", n(as.numeric(x[["mean_adjusted"]])), " |")), collapse = "\n")}}

2026 is to date and never fitted. Trend, 2002-2025 without 2020 (with 2020 in brackets; the
win-share and adjusted rows' with-2020 figures are from the amendment), by leave-one-season-out
squared error of the season means:

| Measure | Constant | Linear trend | One step | Slope a season | Season-block interval ({{r$part2$trend$margin_without_2020$season_blocks}} or {{r$part2$trend$margin_with_2020$season_blocks}} blocks, fewer than 30) |
|---|---|---|---|---|---|
| Mean margin | {{n(r$part2$trend$margin_without_2020$loso_mse[1], 3)}} ({{n(r$part2$trend$margin_with_2020$loso_mse[1], 3)}}) | {{n(r$part2$trend$margin_without_2020$loso_mse[2], 3)}} ({{n(r$part2$trend$margin_with_2020$loso_mse[2], 3)}}) | {{n(r$part2$trend$margin_without_2020$loso_mse[3], 3)}} ({{n(r$part2$trend$margin_with_2020$loso_mse[3], 3)}}) | {{n(r$part2$trend$margin_without_2020$slope_per_season, 3)}} ({{n(r$part2$trend$margin_with_2020$slope_per_season, 3)}}) | {{iv(r$part2$trend$margin_without_2020$slope_lo, r$part2$trend$margin_without_2020$slope_hi, 3)}} ({{iv(r$part2$trend$margin_with_2020$slope_lo, r$part2$trend$margin_with_2020$slope_hi, 3)}}) |
| Win share | {{n(r$part2$trend$win_share_without_2020$loso_mse[1], 5)}} ({{n(am$part2_with_2020$trend$win_share_with_2020$loso_mse[1], 5)}}) | {{n(r$part2$trend$win_share_without_2020$loso_mse[2], 5)}} ({{n(am$part2_with_2020$trend$win_share_with_2020$loso_mse[2], 5)}}) | {{n(r$part2$trend$win_share_without_2020$loso_mse[3], 5)}} ({{n(am$part2_with_2020$trend$win_share_with_2020$loso_mse[3], 5)}}) | {{n(r$part2$trend$win_share_without_2020$slope_per_season, 4)}} ({{n(am$part2_with_2020$trend$win_share_with_2020$slope_per_season, 4)}}) | {{iv(r$part2$trend$win_share_without_2020$slope_lo, r$part2$trend$win_share_without_2020$slope_hi, 4)}} ({{iv(am$part2_with_2020$trend$win_share_with_2020$slope_lo, am$part2_with_2020$trend$win_share_with_2020$slope_hi, 4)}}) |
| Adjusted margin | {{n(r$part2$trend$adjusted_without_2020$loso_mse[1], 3)}} ({{n(am$part2_with_2020$trend$adjusted_with_2020$loso_mse[1], 3)}}) | {{n(r$part2$trend$adjusted_without_2020$loso_mse[2], 3)}} ({{n(am$part2_with_2020$trend$adjusted_with_2020$loso_mse[2], 3)}}) | {{n(r$part2$trend$adjusted_without_2020$loso_mse[3], 3)}} ({{n(am$part2_with_2020$trend$adjusted_with_2020$loso_mse[3], 3)}}) | {{n(r$part2$trend$adjusted_without_2020$slope_per_season, 3)}} ({{n(am$part2_with_2020$trend$adjusted_with_2020$slope_per_season, 3)}}) | {{iv(r$part2$trend$adjusted_without_2020$slope_lo, r$part2$trend$adjusted_without_2020$slope_hi, 3)}} ({{iv(am$part2_with_2020$trend$adjusted_with_2020$slope_lo, am$part2_with_2020$trend$adjusted_with_2020$slope_hi, 3)}}) |

The best single break is at {{r$part2$trend$margin_without_2020$step_season}} (before
{{n(r$part2$trend$margin_without_2020$step_before)}}, after {{n(r$part2$trend$margin_without_2020$step_after)}}
points), but without 2020 a step forecasts left-out seasons worse than a linear trend or a
constant; with 2020 in, the step at 2019 does best, carried by the low 2019 and 2020 seasons. Of
the three, the linear trend has the lowest left-out error, but that is not a shown fall: without
2020 only the win share's slope interval lies below 0; the margin's and the adjusted margin's
touch 0.

Fit period against holdout period (holdout minus fit; intervals resample blocks within each period):

| Measure | 2002-2015 | 2016-2025 | Difference | Week-block interval | Team-season interval |
|---|---|---|---|---|---|
| Margin, without 2020 | {{n(r$part2$fit_vs_holdout$margin_without_2020$fit_mean)}} | {{n(r$part2$fit_vs_holdout$margin_without_2020$holdout_mean)}} | {{n(r$part2$fit_vs_holdout$margin_without_2020$diff)}} | {{ivb(r$part2$fit_vs_holdout$margin_without_2020$week, 2)}} | {{ivb(r$part2$fit_vs_holdout$margin_without_2020$team_season, 2)}} |
| Margin, with 2020 | {{n(r$part2$fit_vs_holdout$margin_with_2020$fit_mean)}} | {{n(r$part2$fit_vs_holdout$margin_with_2020$holdout_mean)}} | {{n(r$part2$fit_vs_holdout$margin_with_2020$diff)}} | {{ivb(r$part2$fit_vs_holdout$margin_with_2020$week, 2)}} | {{ivb(r$part2$fit_vs_holdout$margin_with_2020$team_season, 2)}} |
| Win share, without 2020 | {{pc(r$part2$fit_vs_holdout$win_share_without_2020$fit_mean)}} | {{pc(r$part2$fit_vs_holdout$win_share_without_2020$holdout_mean)}} | {{n(100*r$part2$fit_vs_holdout$win_share_without_2020$diff, 1)}} points | {{iv(100*r$part2$fit_vs_holdout$win_share_without_2020$week$lo, 100*r$part2$fit_vs_holdout$win_share_without_2020$week$hi, 1)}} | {{iv(100*r$part2$fit_vs_holdout$win_share_without_2020$team_season$lo, 100*r$part2$fit_vs_holdout$win_share_without_2020$team_season$hi, 1)}} |
| Win share, with 2020 (amendment) | {{pc(am$part2_with_2020$fit_vs_holdout$win_share_with_2020$fit_mean)}} | {{pc(am$part2_with_2020$fit_vs_holdout$win_share_with_2020$holdout_mean)}} | {{n(100*am$part2_with_2020$fit_vs_holdout$win_share_with_2020$diff, 1)}} points | {{iv(100*am$part2_with_2020$fit_vs_holdout$win_share_with_2020$week$lo, 100*am$part2_with_2020$fit_vs_holdout$win_share_with_2020$week$hi, 1)}} | {{iv(100*am$part2_with_2020$fit_vs_holdout$win_share_with_2020$team_season$lo, 100*am$part2_with_2020$fit_vs_holdout$win_share_with_2020$team_season$hi, 1)}} |
| Adjusted, without 2020 | {{n(r$part2$fit_vs_holdout$adjusted_without_2020$fit_mean)}} | {{n(r$part2$fit_vs_holdout$adjusted_without_2020$holdout_mean)}} | {{n(r$part2$fit_vs_holdout$adjusted_without_2020$diff)}} | {{ivb(r$part2$fit_vs_holdout$adjusted_without_2020$week, 2)}} | {{ivb(r$part2$fit_vs_holdout$adjusted_without_2020$team_season, 2)}} |
| Adjusted, with 2020 (amendment) | {{n(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$fit_mean)}} | {{n(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$holdout_mean)}} | {{n(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$diff)}} | {{ivb(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$week, 2)}} | {{ivb(am$part2_with_2020$fit_vs_holdout$adjusted_with_2020$team_season, 2)}} |

Read these intervals against 0: a period difference is shown only where both lie wholly on one side.

### Part 3: is home advantage a team trait?
{{cnt(r$part3$team_seasons)}} team-seasons (2002-2025 without 2020). Split-half r (Spearman-Brown in brackets):

| Games per half (home + road) | Games played | r, raw | r, adjusted | Team-seasons |
|---|---|---|---|---|
{{paste(sprintf("| %s + %s | %s | %s (%s) | %s (%s) | %s |", r$part3$split_half$n_per_half, r$part3$split_half$n_per_half, r$part3$split_half$games_played, sapply(r$part3$split_half$r_raw, n), sapply(r$part3$split_half$sb_raw, n), sapply(r$part3$split_half$r_adjusted, n), sapply(r$part3$split_half$sb_adjusted, n), sapply(r$part3$split_half$team_seasons, cnt)), collapse = "\n")}}

Across seasons: r = {{n(r$part3$across_seasons$r)}} (interval {{iv(r$part3$across_seasons$lo, r$part3$across_seasons$hi)}},
{{cnt(r$part3$across_seasons$pairs)}} team pairs). Variance split: observed variance
{{n(r$part3$variance_split$observed_var, 1)}}, chance alone {{n(r$part3$variance_split$chance_var, 1)}};
real share {{pc(r$part3$variance_split$real_share)}} (interval {{iv(100*r$part3$variance_split$lo, 100*r$part3$variance_split$hi, 1)}}%,
{{cnt(r$part3$variance_split$team_season_blocks)}} team-season blocks). **Verdict: {{r$part3$verdict}}.** No team list is given, by rule.

With 2020 (amendment; {{cnt(am$part3_with_2020$team_seasons)}} team-seasons): split-half r, raw, at most
{{n(max(am$part3_with_2020$split_half$r_raw))}}; across seasons {{n(am$part3_with_2020$across_seasons$r)}}
({{cnt(am$part3_with_2020$across_seasons$pairs)}} pairs, interval {{iv(am$part3_with_2020$across_seasons$lo, am$part3_with_2020$across_seasons$hi)}});
real share {{pc(am$part3_with_2020$variance_split$real_share)}} (interval
{{iv(100*am$part3_with_2020$variance_split$lo, 100*am$part3_with_2020$variance_split$hi, 1)}}%). Verdict the same: {{am$part3_with_2020$verdict}}.

How to read this:
- Every raw split-half r is negative. This is not explained here. One possible reason, not
  tested: each team plays a fixed schedule, so a half with tougher home opponents leaves the
  other half with easier ones, which pushes the two halves apart.
- The "adjusted" figures subtract the Elo expectation, which is built from earlier results,
  including the same team-season's earlier games; part of the outcome is in the control.
- The "chance" variance is the game-to-game variance of margins, which includes differences in
  opponent strength, not only luck. A real share near or below 0 says no team signal is found
  beyond that, not that chance alone explains the differences.

### Part 4: forecasts with other home terms
Holdout 2016-2025, non-neutral regular season ({{cnt(r$part4$holdout_main$games)}} games, ties
{{cnt(r$part4$holdout_main$ties)}}). Brier (lower is better) and log-loss. The comparator, ref =
{{n(r$settings$h_ref)}}, was set from these same seasons' mean margin, so it is partly in-sample here:

| Variant | Home term | Brier | Log-loss | Minus ref | Game interval | Week-block interval | Team-season interval | Verdict |
|---|---|---|---|---|---|---|---|---|
| ref | {{n(r$settings$h_ref)}} | {{n(r$part4$holdout_main$brier[1], 4)}} | {{n(r$part4$holdout_main$logloss[1], 4)}} | | | | | |
{{paste(sapply(2:5, function(k) { v <- c("ref","zero","fixed","season_prev","dynamic")[k]; dd <- r$part4$holdout_main$diff_vs_ref[[v]]; term <- c("", "0", n(fz$h_fixed), paste0("last ", fz$W, " seasons"), paste0("moves, lambda ", fz$lambda))[k]; paste0("| ", v, " | ", term, " | ", n(r$part4$holdout_main$brier[k], 4), " | ", n(r$part4$holdout_main$logloss[k], 4), " | ", n(dd$mean, 4), " | ", ivb(dd$game), " | ", ivb(dd$week), " | ", ivb(dd$team_season), " | ", dd$verdict, if (dd$verdict == "cannot be told apart") paste0(" (detectable, week blocks: ", hw(dd$week), ")") else "", " |") }), collapse = "\n")}}

Other sets (Brier minus ref; week-block interval; verdict, with the detectable size on week
blocks where the verdict is "cannot be told apart"):

| Set | Games | zero | fixed | season_prev | dynamic |
|---|---|---|---|---|---|
{{paste(sapply(c("fit_seasons", "holdout_main_without_2020", "holdout_main_2020_only", "holdout_postseason", "shown_2026"), function(s) { x <- r$part4[[s]]; paste0("| ", x$label, " | ", cnt(x$games), " | ", paste(sapply(c("zero","fixed","season_prev","dynamic"), function(v) { dd <- x$diff_vs_ref[[v]]; paste0(n(dd$mean, 4), "; ", ivb(dd$week), "; ", dd$verdict, if (dd$verdict == "cannot be told apart") paste0(", detectable ", hw(dd$week)) else "") }), collapse = " | "), " |") }), collapse = "\n")}}

- Fixed terms not shown worse than {{n(r$settings$h_ref)}} (post hoc, `home_advantage_supplement.json`): holdout
  {{n(sp$holdout$equal_low, 1)}} to {{n(sp$holdout$equal_high, 1)}} (lowest Brier at {{n(sp$holdout$best_h, 1)}};
  without 2020 {{n(sp$holdout_without_2020$equal_low, 1)}} to {{n(sp$holdout_without_2020$equal_high, 1)}}); fit
  seasons {{n(sp$fit_seasons$equal_low, 1)}} to {{n(sp$fit_seasons$equal_high, 1)}} (lowest at
  {{n(sp$fit_seasons$best_h, 1)}}). Grid 0 to 4 in steps of 0.1; a range ending at 0 or 4 is cut by the grid.
- Without 2020 the larger fixed term moves from "worse" to "cannot be told apart", and a term of
  0 becomes "worse": both of these verdicts turn on one season. In every set, the two
  moving terms cannot be told apart from the constant.
- Postseason ({{cnt(r$part4$holdout_postseason$games)}} games) and 2026 to date
  ({{cnt(r$part4$shown_2026$games)}} games, scored once) are too few to separate any variant.
- Calibration by fifth of the ref forecast, holdout (forecast against home win share):
  {{paste(sprintf("%s vs %s (%s games)", sapply(r$part4$calibration_holdout$ref$mean_forecast, pc), sapply(r$part4$calibration_holdout$ref$home_win_share, pc), sapply(r$part4$calibration_holdout$ref$games, cnt)), collapse = "; ")}}.
  The outer fifths are less extreme in results than in forecasts. That sits in the strength
  part (Elo), which every variant shares (all variants: JSON `calibration_holdout`).
- Neutral games, 2016 to 2026 ({{cnt(r$part4$neutral_games$games)}}; listed home side won
  {{cnt(r$part4$neutral_games$listed_home_wins)}}, ties {{cnt(r$part4$neutral_games$ties)}}): Brier with
  production's term {{n(r$part4$neutral_games$brier_ref, 4)}}, with 0 {{n(r$part4$neutral_games$brier_zero, 4)}};
  difference {{n(r$part4$neutral_games$diff_zero_minus_ref$mean, 4)}}, game interval
  {{ivb(r$part4$neutral_games$diff_zero_minus_ref$game)}}, week-block {{ivb(r$part4$neutral_games$diff_zero_minus_ref$week)}}:
  cannot be told apart; differences under about {{hw(r$part4$neutral_games$diff_zero_minus_ref$game)}}
  (game blocks) could not be detected. Without 2020's neutral games
  ({{cnt(am$neutral_games$without_2020$games)}} games, amendment): difference {{n(am$neutral_games$without_2020$diff_zero_minus_ref$mean, 4)}},
  game interval {{ivb(am$neutral_games$without_2020$diff_zero_minus_ref$game)}}.
- Neutral games for every variant, each with its own term (amendment; Brier, minus ref, the game
  interval and the detectable size on game blocks): {{paste(sapply(c("zero","fixed","season_prev","dynamic"), function(v) { x <- am$neutral_games$by_variant[[v]]; paste0(v, " ", n(x$brier_own_term, 4), ", ", n(x$diff_vs_ref$mean, 4), ", ", ivb(x$diff_vs_ref$game), ", detectable ", hw(x$diff_vs_ref$game)) }), collapse = "; ")}}.
  Without 2020 ({{cnt(am$neutral_games$without_2020$games)}} games; minus ref, game interval): {{paste(sapply(c("zero","fixed","season_prev","dynamic"), function(v) { x <- am$neutral_games$without_2020$by_variant[[v]]; paste0(v, " ", n(x$mean, 4), ", ", ivb(x$game)) }), collapse = "; ")}}.
  None can be told apart from ref on these games, with or without 2020.

Per-game forecasts for every variant: `docs/research/home_advantage_study_games.csv`.

### Part 5: production's logged forecasts (in-sample)
{{cnt(r$part5$games)}} genuine ledger rows with a result, all 2026 ({{cnt(r$part5$neutral_games)}}
neutral). Home teams won {{pc(r$part5$home_win_share)}}; the mean logged home probability was
{{pc(r$part5$mean_logged_probability)}}. Brier {{n(r$part5$brier_logged, 4)}}. Moving every
forecast by a home-term change of delta points, the lowest Brier is at delta =
{{n(r$part5$best_delta, 1)}} ({{n(r$part5$brier_at_best, 4)}}); difference
{{n(r$part5$diff_best_minus_logged$mean, 4)}}, game interval {{ivb(r$part5$diff_best_minus_logged$game)}},
week-block {{ivb(r$part5$diff_best_minus_logged$week)}}. **Too few to judge**: {{cnt(r$part5$diff_best_minus_logged$week$n_blocks)}}
week blocks, and the delta is chosen on the same games it is scored on.
The neutral row apart (amendment): {{with(as.data.frame(am$part5_neutral$neutral_rows), paste(sapply(seq_along(game_id), function(i) paste0("`", game_id[i], "`, logged probability ", pc(logged_probability[i]), ", home side ", if (home_won[i] == 1) "won" else "did not win", ", Brier ", n(brier[i], 4))), collapse = "; "))}}.
Without it: {{cnt(am$part5_neutral$without_neutral$games)}} rows, Brier {{n(am$part5_neutral$without_neutral$brier_logged, 4)}},
lowest at delta = {{n(am$part5_neutral$without_neutral$best_delta, 1)}}; also too few to judge.

## What could be shown
Nothing new on the site. A team home-advantage figure should not be shown or ranked (part 3).
The league home win share by season, with its count and interval, could be shown as labelled
context if the owner wants it; that is an owner decision, not part of this study.

## Recommendations for the owner
1. Keep `NFL_HCA` at {{n(r$settings$h_ref)}} and the Elo half's {{r$settings$elo_hca_points}} Elo points, as the no-change default: no tested
   alternative forecast better on ten held-out seasons. This is not evidence that {{n(r$settings$h_ref)}} is the best
   size: post hoc, about {{n(max(sp$fit_seasons$equal_low, sp$holdout$equal_low), 1)}} to {{n(min(sp$fit_seasons$equal_high, sp$holdout$equal_high), 1)}}
   points are not shown worse than {{n(r$settings$h_ref)}} in either period, and {{n(r$settings$h_ref)}} was set from the held-out seasons.
2. Do not add a season-updated or Elo-style moving home term: no gain, more to maintain.
3. Decide whether neutral-site and international games should get the home term. The data here
   cannot separate the two choices ({{cnt(r$part4$neutral_games$games)}} games), so this is a
   decision about what the forecast should mean, not a measured gain.
4. Re-run this study after 2027; the win share is drifting down by about
   {{n(-100*r$part2$trend$win_share_without_2020$slope_per_season, 2)}} points of share a season (on
   {{r$part2$trend$win_share_without_2020$season_blocks}} season blocks, fewer than 30), though the difference between the two periods
   crosses 0, so {{n(r$settings$h_ref)}} could become too large over several seasons.
5. Do not rank teams by home advantage.

## Data quality
- No duplicated game ids, no completed game with one score missing, no missing `location` or
  `stadium_id` (the script stops on any of these).
- Postseason counts: {{paste(unique(sc$postseason[sc$season <= 2019]), collapse = " or ")}} games a season to 2019,
  {{paste(unique(sc$postseason[sc$season >= 2020 & sc$season <= 2025]), collapse = " or ")}} from 2020; regular season
  {{paste(unique(sc$regular[sc$season <= 2020]), collapse = " or ")}} games a season to 2020 and
  {{paste(sort(unique(sc$regular[sc$season >= 2021 & sc$season <= 2025])), collapse = " or ")}} from 2021
  ({{paste(sc$season[sc$season >= 2021 & sc$season <= 2025 & sc$regular != max(sc$regular)], collapse = ", ")}}:
  {{paste(sc$regular[sc$season >= 2021 & sc$season <= 2025 & sc$regular != max(sc$regular)], collapse = ", ")}};
  the main-set counts above are lower by the neutral games).
- 2025 international games: stadium field wrong, as above.
- Relocated clubs change code (SD to LAC, STL to LA, OAK to LV); production's Elo restarts those
  at its starting rating, and this study does the same. Across-season pairs drop them for the move year.

## Limits
- One strength model (production's Elo). The ridge half's own learned intercept was not
  examined; its size in each run is not logged.
- `NFL_HCA`, `NFL_MARGIN_SIGMA` and the Elo K were derived on seasons that include the holdout, so
  the ref forecast is partly in-sample there; that favours ref.
- Intervals on fewer than 30 blocks (season-block trend intervals, per-season week blocks, 2020
  alone, 2026, the ledger) are labelled; read them as rough.
- lambda was chosen at the low end of its grid (the slowest term offered).
- Rest, travel, time zones, altitude, weather and crowds are not modelled; production does not use
  them either.
- 2020 and 2019 both show little home advantage; with one or two seasons it is not possible to
  say whether 2019 was a dip or the start of a lower level.
- Brier differences here are a few ten-thousandths; the JSON keeps 4 decimals, so the smallest
  differences are shown rounded.

## Fabrication guard
The aggregator's guard (`tools/check_fabrication_idioms.mjs`) selects R files that call
`write_json`, `writeLines` or `saveRDS` and name a published path. Run locally over this study's
R files, it selects none of them ("No target R files found"), so it checked nothing here; CI's
run on the branch scanned other files and reported no violations. The study, supplement,
amendment and render scripts write only through `write_lines_atomic()` and `write_csv_atomic()`,
which the guard does not look for today (kailot-harris/front-office#494). Once it does, the study
script will be selected (it names the ledger path, which it reads), and by the reviewer's
emulation it would then flag the typed grids and the synthetic scores of the look-ahead check in
the study script, the typed grids in the core file, and the seeded resampling calls. Nothing was
changed to avoid the scan and no allowlist entry was added.

## Not checked
- The neutral flag against an outside source (only read against the stadium field in the same
  table). Games played away from home but listed as home at the home team's own stadium name
  would not be found by either rule.
- The 2025 international games' real stadiums.
- The production ridge intercept and its home term in each run.
- That the schedules cache read at 15:13 is the file present now (its hash was not recorded then).

## Reproduce
From the repo root, with the schedules cache in `cache/` (or `HA_CACHE_DIR` pointing at it):
`HA_PHASE=rules Rscript tools/home_advantage_study.R`, then `HA_PHASE=fit`, then
`HA_PHASE=holdout` (needs the frozen file committed and a clean tree; refuses once the results are
committed). `HA_N_BOOT` shrinks resamples for a smoke run. Post hoc:
`Rscript tools/home_advantage_supplement.R`, `Rscript tools/home_advantage_amendment.R`. Write-up:
`Rscript tools/home_advantage_render.R docs/research/home_advantage_study.template.md docs/research/home_advantage_study.md`;
check: add `--check`. PR body: the same with `docs/research/home_advantage_pr_body.template.md`.
