# NFL home advantage by season, and the size of the forecast's home term (NFL_analytics#439)

Skill: stat-study v1.2. Source commit recorded in the results: `6d8e5e06d819d1b8f2fe56663bb0e7ef671e4255`; the holdout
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
- **Keep 1.93: it is the no-change default, and nothing tested beat it.** The current home term
  (1.93 points) cannot be told apart from right. Two cautions. First, 1.93 was itself set from
  2016-2025, the very seasons held out here, so as the comparator it is partly in-sample there
  (this favours it); the same holds for the forecast's sigma (12.60) and for the
  Elo K (28), both fitted on 2003-2025. Second, many other sizes fit about as
  well. Post hoc (added at review, `home_advantage_supplement.json`), a fixed term is "not shown
  worse than 1.93" when neither block interval of its Brier difference lies wholly above 0: on the
  holdout (2,593 non-neutral regular-season games) that holds from
  0.0 to 2.4 points, without 2020 from
  0.2 to 2.7, and on the
  fit seasons 2005-2015 from 1.9 to 4.0
  (the top of the range tried). Only about 1.9 to
  2.4 is not shown worse in both periods.
- No other size or moving term forecast better on the holdout. A term that follows the last
  5 seasons (Brier difference −0.0003,
  week-block interval −0.0008 to 0.0003 (175 blocks)) and an Elo-style
  term that moves with every home result (0.0000,
  −0.0003 to 0.0003 (175 blocks)) cannot be told apart from 1.93: on week
  blocks, Brier differences smaller than about 0.0006
  and 0.0003 (half the interval width) could not be
  detected. The larger fixed term fitted on 2002-2015 (2.59 points) did worse with 2020 included
  (0.0008, 0.0001 to 0.0014 (175 blocks))
  and cannot be told apart without 2020 (detectable on week blocks: about
  0.0007). A term of 0 cannot be told apart
  with 2020 (detectable: about 0.0020) and is worse without it.
- **The home win share is lower in recent seasons; a fall in the margin is not shown.** Home teams won 57.4%
  of 3,555 games in 2002-2015 and
  55.2% of 2,340
  in 2016-2025 without 2020; the mean home margin was 2.58
  and 1.97 points. Only one figure excludes
  no change: the season-by-season win share falls by about
  0.20 points of share a season (interval
  0.05 to 0.32,
  23 season blocks, fewer than 30, so rough). Without 2020 the margin and
  adjusted-margin slopes' intervals touch 0, and every difference between the two periods crosses 0.
  The adjusted-margin difference without 2020 is borderline: its week-block interval
  (−1.35 to 0.02 (396 blocks)) ends just above 0 on
  1,000 resamples, and a different seed could flip it. With 2020 in (amendment)
  it lies below 0 on both blocks (−0.88 points, week-block interval
  −1.53 to −0.25 (413 blocks)).
  2020 (empty or limited stadiums) had almost no home advantage
  (0.14 points), and neither did
  2019 (−0.05).
- **Home advantage is not a team trait that can be measured here: do not rank.** Within a season the
  odd/even split-half r is at most −0.01 (bar for an early read: 0.5),
  and across seasons −0.07 (670 pairs).
  The real share of the variance between team-seasons is −9.5%
  (interval −21.5 to 0.9%): no team signal is
  found beyond what game-to-game variation (which includes opponent strength) gives.
- **Neutral and international games** get the full home term in production. On
  66 such games (2016 to 2026), a term of 0 instead cannot be told
  apart (game interval −0.0153 to 0.0114 (66 blocks); differences under about
  0.0134 could not be detected on game blocks).

## Question
Is the fixed home term in the NFL game forecast still the right size, and has the home side's
advantage changed over the seasons? Units: the game (parts 2, 4, 5) and the team-season
(part 3). Population: NFL games 2002 to 2026 from the schedules cache; regular season is the
main set, postseason apart. A valid outcome is "the current figure cannot be told from right".
Issue NFL_analytics#439; seed 439. Companion to NBA_analytics#561 (PR NBA_analytics#571).

## How production sets the home term (part 1)
- `config.R`: `NFL_HCA <- 1.93`, the mean home margin over 2016-2025 from
  `tools/derive_nfl_constants.R`.
- The game forecast is made in `run_team_ratings()` (`team_ratings_engine.R`) and combined by
  `compute_game_forecast()` (`tools/forecast_engine.R`): half ridge margin plus half Elo margin,
  then `pnorm(margin / NFL_MARGIN_SIGMA)`, sigma 12.60.
  - Ridge half (`fit_ridge_massey()`, `tools/ridge_massey_model.R`): no explicit home term; the
    glmnet intercept learns one from earlier seasons at each run. `NFL_HCA` is used only if the
    ridge fit fails.
  - Elo half: `ELO_HCA_POINTS` = 48 Elo points (`tools/elo_model.R`),
    divided by 25: 1.92
    points, a FiveThirtyEight reference figure, not re-derived in this repo. K = 28
    (`ELO_K_FACTOR`) was chosen by Brier on 2003-2025, which includes the holdout.
  - `NFL_HCA` is used directly by `playoff_odds_engine.R`, `playoff_simulator.R` (none in the
    Super Bowl), as the fallback intercept in `prediction_accuracy_logger.R`, and is published by
    `export_live_params.R` and `export_web_datasets.R`.
- Neutral sites: no forecast path reads `location`; a neutral-site or international game gets the
  full home term for the team listed as home.
- Rest and travel: not in the forecast (`tests/test_forecast_engine.R` checks fatigue has no
  effect on it).

So the single home term of this study stands for both halves: the Elo half's 1.92 and `NFL_HCA`'s
1.93 differ by 0.01 point. The ridge intercept is not logged and was not examined.

## Data
- Schedules cache (`CACHE_SCHEDULES`, `nflreadr::load_schedules()`), read in place from the primary
  checkout's cache; nothing downloaded. Its hash and time were not recorded when the study read it;
  the cache is rewritten by the daily pipeline, so the file found later (hash in
  `home_advantage_amendment.json`) need not be the one read. The per-game file holds every input
  the scores use. Seasons 2002-2026; 2026 is in progress (shown, never fitted).
- The ledger (part 5) was read from this branch's base commit `8d37e045`
  (blob `3f8fd18d`); the amendment re-reads it there and reproduces
  part 5's count and Brier.
- Fit seasons 2002-2015 (scored walk-forward 2005-2015); holdout 2016-2025, forecast once; 2026
  to date shown once.
- Neutral games: 100 flagged `Neutral` in the cache
  (75 regular season, 24
  Super Bowls, 1 wild-card game, 2024 season, played in
  Arizona) and 9 listed as home games but played away from the home team's
  main stadium (all 2005-2012:
  4 2005 New Orleans home games at Giants Stadium and
  the Alamodome, 4 Buffalo home games at Toronto's
  Rogers Centre, 1 2010 Minnesota home game at TCF Bank
  Stadium). All are left out of home-advantage figures and the main scores; every one is listed in
  the results JSON (`audit.neutral_and_elsewhere`). None of the played-elsewhere kind falls in the
  holdout, so the "counted as home" sensitivity run is the same as the main one there.
- Ties count as half a home win and as an outcome of 0.5:
  16 in all (9 in the holdout main set).

## Method
- Strength: production's own Elo walk (`run_elo_walkforward()`, K = 28, from 2002,
  regular season and postseason), unchanged and the same in every variant; its own updates use
  production's 48 Elo points of home term in every variant. Pre-game difference
  `d` = (home Elo - away Elo) / 25, with no home term. Forecast `pnorm((d + h) / 12.60)`;
  only `h` differs. Adjusted margin = home margin - `d`.
- Variants: **ref** `h` = 1.93; **zero** `h` = 0; **fixed** 2002-2015 mean adjusted margin
  (2.59); **season_prev** mean adjusted margin of the previous W seasons
  (W = 5, chosen from 1, 2, 3, 5, 8); **dynamic** an Elo-style league term,
  `h <- h + lambda x (adjusted margin - h)` after each home game, lambda = 5e-04 chosen
  from 5e-04, 0.001, 0.002, 0.005, 0.01, 0.02. **lambda is the smallest value in the grid**: the fit seasons preferred
  the slowest-moving term on offer, which is close to a fixed term.
- Tuning is walk-forward only (each fit season scored with settings chosen on earlier fit
  seasons); final settings chosen on 2003-2015 and committed before the holdout was loaded.
- Scores: Brier (main) and log-loss. Intervals: 95% percentile, paired against ref,
  2,000 resamples, three ways: game; week block (all games of a
  season-week; a week holds at most one game of each team, so it does not keep a team's games
  together); and home team-season block, the multi-game block (all home games of one team in
  one season: 4 to
  9 non-neutral games;
  48
  of 736 team-seasons, 2002-2025 without 2020, have fewer than
  the most common count, 8). It keeps a team's home games together but leaves the visiting team's games in
  other blocks. Intervals on fewer than 30 blocks are labelled so. Verdict on the holdout: **better** or **worse** only if
  both block intervals agree, otherwise "cannot be told apart". Season figures: 1,000 resamples.
- Part 3: team-season figure = mean home margin - mean road margin, odd/even split within season,
  1 to 4 games of each kind per half; across-season r; variance split. Bars: rank at r >= 0.7,
  early read 0.5 to 0.7.

## Verification
- Look-ahead: unit tests (`tests/test_home_advantage_helpers.R`) check that later results never
  move an earlier term and that a walk-forward choice for a season never reads that season or a
  later one. In the fit phase, replacing every result from 2010-09-09 on
  changed no earlier strength figure (largest change 0),
  no earlier home term (0), and no choice of W or lambda
  for 2005-2010 (unchanged: TRUE).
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
  (largest difference 0); the holdout Brier of ref
  (0.2213) and of the dynamic term
  (0.2213) recomputed by a separate loop that
  rebuilds the dynamic path itself; both match to within 1e-12. The rules asked for the best
  variant's Brier: that is season_prev, recomputed in the amendment by a plain loop that
  rebuilds its term from the per-game file's own residuals, so it checks the averaging and the
  scoring, not the residuals themselves (0.22102, difference
  3.9e-16).
- Hand-check of neutral labels: all 109 neutral and played-elsewhere games were read by the
  study author against the stadium name in the same table (not an outside source). No record of
  that reading was kept beyond the list itself, so it is asserted, not shown. None looked wrongly
  flagged. In 7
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
Non-neutral regular-season games. Intervals: week block (17
or 18 blocks a season, fewer than 30, so rough; team-season
blocks and game intervals in the JSON). Adjusted = home margin minus the Elo expectation.

| Season | Games | Home wins | Ties | Win share | Mean margin | Week-block interval (blocks) | Adjusted |
|---|---|---|---|---|---|---|---|
| 2002 | 256 | 148 | 1 | 58.0% | 2.25 | 0.22 to 4.24 (17) | 2.45 |
| 2003 | 255 | 157 | 0 | 61.6% | 3.63 | 1.84 to 5.43 (17) | 3.73 |
| 2004 | 256 | 145 | 0 | 56.6% | 2.51 | 1.06 to 4.10 (17) | 2.63 |
| 2005 | 251 | 149 | 0 | 59.4% | 3.69 | 2.05 to 5.17 (17) | 3.92 |
| 2006 | 256 | 136 | 0 | 53.1% | 0.85 | −1.30 to 3.11 (17) | 0.52 |
| 2007 | 255 | 147 | 0 | 57.6% | 2.89 | 1.64 to 4.14 (17) | 2.91 |
| 2008 | 254 | 145 | 1 | 57.3% | 2.61 | 0.16 to 4.96 (17) | 2.66 |
| 2009 | 254 | 146 | 0 | 57.5% | 2.36 | 0.35 to 4.51 (17) | 2.38 |
| 2010 | 252 | 142 | 0 | 56.4% | 2.08 | 0.59 to 3.50 (17) | 2.22 |
| 2011 | 254 | 144 | 0 | 56.7% | 3.22 | 1.24 to 5.16 (17) | 3.02 |
| 2012 | 254 | 146 | 1 | 57.7% | 2.73 | 0.86 to 4.77 (17) | 2.69 |
| 2013 | 253 | 152 | 1 | 60.3% | 3.25 | 1.76 to 4.90 (17) | 3.21 |
| 2014 | 252 | 144 | 1 | 57.3% | 2.54 | 0.35 to 4.62 (17) | 2.45 |
| 2015 | 253 | 136 | 0 | 53.8% | 1.48 | −0.00 to 2.89 (17) | 1.55 |
| 2016 | 252 | 145 | 1 | 57.7% | 2.60 | 1.46 to 3.82 (17) | 2.79 |
| 2017 | 251 | 143 | 0 | 57.0% | 2.50 | 1.41 to 3.66 (17) | 2.29 |
| 2018 | 253 | 152 | 2 | 60.5% | 2.34 | 0.88 to 3.83 (17) | 2.33 |
| 2019 | 251 | 130 | 1 | 52.0% | −0.05 | −1.60 to 1.61 (17) | −0.21 |
| 2020 | 253 | 127 | 1 | 50.4% | 0.14 | −1.02 to 1.20 (17) | −0.00 |
| 2021 | 269 | 137 | 1 | 51.1% | 1.57 | −0.46 to 3.65 (18) | 1.37 |
| 2022 | 265 | 149 | 2 | 56.6% | 2.12 | 0.54 to 3.57 (18) | 2.14 |
| 2023 | 267 | 149 | 0 | 55.8% | 2.71 | 1.06 to 3.95 (18) | 2.66 |
| 2024 | 267 | 140 | 0 | 52.4% | 1.72 | −0.22 to 3.69 (18) | 1.62 |
| 2025 | 265 | 142 | 1 | 53.8% | 2.18 | −0.05 to 4.14 (18) | 2.04 |
| 2026 | 200 | 106 | 1 | 53.2% | 1.12 | −1.34 to 3.59 (15) | 0.90 |

2026 is to date and never fitted. Trend, 2002-2025 without 2020 (with 2020 in brackets; the
win-share and adjusted rows' with-2020 figures are from the amendment), by leave-one-season-out
squared error of the season means:

| Measure | Constant | Linear trend | One step | Slope a season | Season-block interval (23 or 24 blocks, fewer than 30) |
|---|---|---|---|---|---|
| Mean margin | 0.740 (0.914) | 0.706 (0.839) | 0.807 (0.777) | −0.042 (−0.053) | −0.086 to 0.006 (−0.108 to −0.004) |
| Win share | 0.00080 (0.00092) | 0.00060 (0.00071) | 0.00060 (0.00065) | −0.0020 (−0.0022) | −0.0032 to −0.0005 (−0.0037 to −0.0008) |
| Adjusted margin | 0.879 (1.071) | 0.811 (0.950) | 1.032 (1.026) | −0.051 (−0.062) | −0.099 to 0.000 (−0.121 to −0.008) |

The best single break is at 2019 (before
2.56, after 1.73
points), but without 2020 a step forecasts left-out seasons worse than a linear trend or a
constant; with 2020 in, the step at 2019 does best, carried by the low 2019 and 2020 seasons. Of
the three, the linear trend has the lowest left-out error, but that is not a shown fall: without
2020 only the win share's slope interval lies below 0; the margin's and the adjusted margin's
touch 0.

Fit period against holdout period (holdout minus fit; intervals resample blocks within each period):

| Measure | 2002-2015 | 2016-2025 | Difference | Week-block interval | Team-season interval |
|---|---|---|---|---|---|
| Margin, without 2020 | 2.58 | 1.97 | −0.61 | −1.34 to 0.21 (396 blocks) | −1.63 to 0.43 (736 blocks) |
| Margin, with 2020 | 2.58 | 1.79 | −0.79 | −1.47 to −0.06 (413 blocks) | −1.77 to 0.19 (768 blocks) |
| Win share, without 2020 | 57.4% | 55.2% | −2.2 points | −4.7 to 0.2 | −5.4 to 0.9 |
| Win share, with 2020 (amendment) | 57.4% | 54.7% | −2.7 points | −5.0 to −0.4 | −5.7 to 0.5 |
| Adjusted, without 2020 | 2.59 | 1.90 | −0.70 | −1.35 to 0.02 (396 blocks) | −1.42 to 0.02 (736 blocks) |
| Adjusted, with 2020 (amendment) | 2.59 | 1.71 | −0.88 | −1.53 to −0.25 (413 blocks) | −1.57 to −0.22 (768 blocks) |

Read these intervals against 0: a period difference is shown only where both lie wholly on one side.

### Part 3: is home advantage a team trait?
736 team-seasons (2002-2025 without 2020). Split-half r (Spearman-Brown in brackets):

| Games per half (home + road) | Games played | r, raw | r, adjusted | Team-seasons |
|---|---|---|---|---|
| 1 + 1 | 4 | −0.08 (−0.16) | −0.07 (−0.16) | 736 |
| 2 + 2 | 8 | −0.01 (−0.03) | −0.01 (−0.01) | 736 |
| 3 + 3 | 12 | −0.04 (−0.08) | −0.02 (−0.04) | 735 |
| 4 + 4 | 16 | −0.03 (−0.07) | 0.00 (0.00) | 628 |

Across seasons: r = −0.07 (interval −0.14 to 0.02,
670 team pairs). Variance split: observed variance
42.9, chance alone 47.0;
real share −9.5% (interval −21.5 to 0.9%,
736 team-season blocks). **Verdict: do not rank.** No team list is given, by rule.

With 2020 (amendment; 768 team-seasons): split-half r, raw, at most
−0.02; across seasons −0.06
(733 pairs, interval −0.13 to 0.01);
real share −10.8% (interval
−22.6 to −0.4%). Verdict the same: do not rank.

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
Holdout 2016-2025, non-neutral regular season (2,593 games, ties
9). Brier (lower is better) and log-loss. The comparator, ref =
1.93, was set from these same seasons' mean margin, so it is partly in-sample here:

| Variant | Home term | Brier | Log-loss | Minus ref | Game interval | Week-block interval | Team-season interval | Verdict |
|---|---|---|---|---|---|---|---|---|
| ref | 1.93 | 0.2213 | 0.6353 | | | | | |
| zero | 0 | 0.2231 | 0.6399 | 0.0017 | −0.0002 to 0.0037 (2,593 blocks) | −0.0002 to 0.0037 (175 blocks) | −0.0002 to 0.0037 (320 blocks) | cannot be told apart (detectable, week blocks: 0.0020) |
| fixed | 2.59 | 0.2221 | 0.6369 | 0.0008 | 0.0001 to 0.0014 (2,593 blocks) | 0.0001 to 0.0014 (175 blocks) | 0.0001 to 0.0014 (320 blocks) | worse |
| season_prev | last 5 seasons | 0.2210 | 0.6348 | −0.0003 | −0.0009 to 0.0003 (2,593 blocks) | −0.0008 to 0.0003 (175 blocks) | −0.0009 to 0.0003 (320 blocks) | cannot be told apart (detectable, week blocks: 0.0006) |
| dynamic | moves, lambda 5e-04 | 0.2213 | 0.6353 | 0.0000 | −0.0004 to 0.0003 (2,593 blocks) | −0.0003 to 0.0003 (175 blocks) | −0.0003 to 0.0003 (320 blocks) | cannot be told apart (detectable, week blocks: 0.0003) |

Other sets (Brier minus ref; week-block interval; verdict, with the detectable size on week
blocks where the verdict is "cannot be told apart"):

| Set | Games | zero | fixed | season_prev | dynamic |
|---|---|---|---|---|---|
| fit seasons 2005-2015, non-neutral regular season | 2,788 | 0.0047; 0.0029 to 0.0067 (187 blocks); worse | −0.0002; −0.0010 to 0.0007 (187 blocks); cannot be told apart, detectable 0.0009 | −0.0001; −0.0011 to 0.0008 (187 blocks); cannot be told apart, detectable 0.0010 | 0.0000; −0.0007 to 0.0008 (187 blocks); cannot be told apart, detectable 0.0008 |
| holdout without 2020 | 2,340 | 0.0022; 0.0002 to 0.0041 (158 blocks); worse | 0.0006; −0.0001 to 0.0013 (158 blocks); cannot be told apart, detectable 0.0007 | −0.0003; −0.0009 to 0.0003 (158 blocks); cannot be told apart, detectable 0.0006 | −0.0001; −0.0004 to 0.0003 (158 blocks); cannot be told apart, detectable 0.0004 |
| 2020 only | 253 | −0.0026; −0.0088 to 0.0038 (17 blocks, fewer than 30); cannot be told apart, detectable 0.0063 | 0.0023; 0.0001 to 0.0044 (17 blocks, fewer than 30); worse | −0.0005; −0.0011 to 0.0001 (17 blocks, fewer than 30); cannot be told apart, detectable 0.0006 | 0.0004; −0.0001 to 0.0009 (17 blocks, fewer than 30); cannot be told apart, detectable 0.0005 |
| holdout postseason, non-neutral | 111 | 0.0064; −0.0040 to 0.0174 (30 blocks); cannot be told apart, detectable 0.0107 | −0.0007; −0.0044 to 0.0028 (30 blocks); cannot be told apart, detectable 0.0036 | 0.0010; −0.0019 to 0.0038 (30 blocks); cannot be told apart, detectable 0.0029 | −0.0006; −0.0026 to 0.0014 (30 blocks); cannot be told apart, detectable 0.0020 |
| 2026 to date, shown once | 200 | −0.0009; −0.0085 to 0.0083 (15 blocks, fewer than 30); cannot be told apart, detectable 0.0084 | 0.0017; −0.0015 to 0.0043 (15 blocks, fewer than 30); cannot be told apart, detectable 0.0029 | 0.0001; −0.0001 to 0.0002 (15 blocks, fewer than 30); cannot be told apart, detectable 0.0002 | 0.0000; −0.0003 to 0.0004 (15 blocks, fewer than 30); cannot be told apart, detectable 0.0004 |

- Fixed terms not shown worse than 1.93 (post hoc, `home_advantage_supplement.json`): holdout
  0.0 to 2.4 (lowest Brier at 1.5;
  without 2020 0.2 to 2.7); fit
  seasons 1.9 to 4.0 (lowest at
  2.5). Grid 0 to 4 in steps of 0.1; a range ending at 0 or 4 is cut by the grid.
- Without 2020 the larger fixed term moves from "worse" to "cannot be told apart", and a term of
  0 becomes "worse": both of these verdicts turn on one season. In every set, the two
  moving terms cannot be told apart from the constant.
- Postseason (111 games) and 2026 to date
  (200 games, scored once) are too few to separate any variant.
- Calibration by fifth of the ref forecast, holdout (forecast against home win share):
  29.5% vs 34.8% (519 games); 45.5% vs 41.1% (518 games); 56.4% vs 54.7% (519 games); 66.6% vs 64.8% (518 games); 80.3% vs 78.1% (519 games).
  The outer fifths are less extreme in results than in forecasts. That sits in the strength
  part (Elo), which every variant shares (all variants: JSON `calibration_holdout`).
- Neutral games, 2016 to 2026 (66; listed home side won
  31, ties 1): Brier with
  production's term 0.2249, with 0 0.2233;
  difference −0.0016, game interval
  −0.0153 to 0.0114 (66 blocks), week-block −0.0142 to 0.0123 (65 blocks):
  cannot be told apart; differences under about 0.0134
  (game blocks) could not be detected. Without 2020's neutral games
  (62 games, amendment): difference −0.0000,
  game interval −0.0136 to 0.0138 (62 blocks).
- Neutral games for every variant, each with its own term (amendment; Brier, minus ref, the game
  interval and the detectable size on game blocks): zero 0.2233, −0.0016, −0.0153 to 0.0114 (66 blocks), detectable 0.0133; fixed 0.2269, 0.0021, −0.0024 to 0.0068 (66 blocks), detectable 0.0046; season_prev 0.2269, 0.0020, −0.0018 to 0.0055 (66 blocks), detectable 0.0036; dynamic 0.2258, 0.0009, −0.0011 to 0.0029 (66 blocks), detectable 0.0020.
  Without 2020 (62 games; minus ref, game interval): zero −0.0000, −0.0136 to 0.0138 (62 blocks); fixed 0.0015, −0.0032 to 0.0062 (62 blocks); season_prev 0.0023, −0.0016 to 0.0062 (62 blocks); dynamic 0.0009, −0.0012 to 0.0032 (62 blocks).
  None can be told apart from ref on these games, with or without 2020.

Per-game forecasts for every variant: `docs/research/home_advantage_study_games.csv`.

### Part 5: production's logged forecasts (in-sample)
60 genuine ledger rows with a result, all 2026 (1
neutral). Home teams won 63.3%; the mean logged home probability was
56.5%. Brier 0.2043. Moving every
forecast by a home-term change of delta points, the lowest Brier is at delta =
2.2 (0.2004); difference
−0.0039, game interval −0.0180 to 0.0115 (60 blocks),
week-block −0.0248 to 0.0181 (6 blocks, fewer than 30). **Too few to judge**: 6
week blocks, and the delta is chosen on the same games it is scored on.
The neutral row apart (amendment): `2026_11_MIN_SF`, logged probability 60.4%, home side won, Brier 0.1567.
Without it: 59 rows, Brier 0.2051,
lowest at delta = 2.0; also too few to judge.

## What could be shown
Nothing new on the site. A team home-advantage figure should not be shown or ranked (part 3).
The league home win share by season, with its count and interval, could be shown as labelled
context if the owner wants it; that is an owner decision, not part of this study.

## Recommendations for the owner
1. Keep `NFL_HCA` at 1.93 and the Elo half's 48 Elo points, as the no-change default: no tested
   alternative forecast better on ten held-out seasons. This is not evidence that 1.93 is the best
   size: post hoc, about 1.9 to 2.4
   points are not shown worse than 1.93 in either period, and 1.93 was set from the held-out seasons.
2. Do not add a season-updated or Elo-style moving home term: no gain, more to maintain.
3. Decide whether neutral-site and international games should get the home term. The data here
   cannot separate the two choices (66 games), so this is a
   decision about what the forecast should mean, not a measured gain.
4. Re-run this study after 2027; the win share is drifting down by about
   0.20 points of share a season (on
   23 season blocks, fewer than 30), though the difference between the two periods
   crosses 0, so 1.93 could become too large over several seasons.
5. Do not rank teams by home advantage.

## Data quality
- No duplicated game ids, no completed game with one score missing, no missing `location` or
  `stadium_id` (the script stops on any of these).
- Postseason counts: 11 games a season to 2019,
  13 from 2020; regular season
  256 games a season to 2020 and
  271 or 272 from 2021
  (2022:
  271;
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
