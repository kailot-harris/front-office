# Home advantage by season and by team, and an Elo-style home term (NBA_analytics#561)

Skill: stat-study v1.2. Rules commit: `856da5fa` (before any forecast was scored). Frozen settings:
`08327841` (before this study loaded the holdout); holdout scored at `5c98a875` with the study
script as committed in `856da5fa`. The committed fit results are a re-run after review, at
`08241bb1` (see Verification). Script:
`tools/home_advantage_study.R`; helpers `R/home_advantage.R`; second derivation
`tools/home_advantage_rederive.R`; added checks after review `tools/home_advantage_added_checks.R`. Rules: `docs/research/home_advantage_rules.md`.
Research only: nothing here changes the pipeline or the site. Everything in questions 1 to 3 is a
**backtest**; question 4 reads the ledger's genuine forecasts and is **in-sample**.

Branch note: this branch started from PR NBA_analytics#560's head (`813e4a81`) to reuse
`R/q13_forecast.R`, `R/fourth_quarter.R` and #559's committed tables. #560 has since merged to
`main` (`57c49838`) and `main` is merged into this branch; none of #559's files is edited here.

## Answer
1. **Home teams win less often than they used to.** In the fit seasons from 2006-07 to 2011-12
   they won about 3 in 5 (578 of 986, 58.6%, to 747 of 1,228, 60.8%, a season); in 2024-25 and 2025-26 about 11 in 20 (668 of
   1,229, 54.4%, and 682 of 1,229, 55.5%); so far in 2026-27, 203 of 399 (50.9%, 95% 46.2% to
   55.6%). In points, the mean home margin fell from about 3 points a game (3.03 in 2006-07) to
   about 1.7 (1.65 and 1.74 in the last two complete seasons). Across the 14 complete study
   seasons the fall fits a **steady decline** (about 0.3 points of win share and 0.07 points of
   margin a season) better than a single step, by leave-one-season-out error; with 14 seasons and
   gaps that is a lean, not a proof. 2020-21 (few or no fans) was the lowest margin of any season,
   0.94 points (95% 0.12 to 1.79), and win share 587 of 1,080 (54.4%).
2. **A team's own home advantage is mostly noise within a season: do not rank.** Split-half
   reliability (home margin minus road margin, odd against even games) is r = 0.22 at 20 home and
   20 road games per half (95% 0.11 to 0.32), well under the 0.5 bar; from one season to the next
   r = 0.06 (269 pairs, -0.07 to 0.18). Of the difference between teams in one season, about 16% is
   real (4% to 27%) and the rest is what chance alone produces. Pooled over 13 seasons, the two
   teams named before any result, **Utah and Denver, are first and second of 32**: their home
   margin minus road margin is 3.6 (Utah, 2.0 to 5.2) and 2.7 points (Denver, 1.1 to 4.4) above
   the league's. That fits a lasting team-level difference for these two (this study cannot say
   what drives it), but no single season is long enough to see it.
3. **No Elo-style home term beat the fixed one on both checks.** On regular-season Brier, every
   variant is "no different" from the fixed term (a) on the holdout (2,458 games). On the fit
   seasons four were better (league term updated on margin, per-team term updated on margin,
   per-team term from this season's games, and the schedule terms), so their verdict is "no
   different (checks disagree)". The differences are tiny: the best holdout gain is 0.0009 Brier
   (schedule terms and previous-season term), about 0.4% of the score. The fixed term forecasts
   home wins too often on the holdout, by 1.7 to 4.2 points in each fifth (2,458 games, about 490 a
   fifth); every fifth's date-block interval includes 0, so this is a lean, not a proven
   miscalibration. The previous-season term (b) and the league Elo term (c_win) bring each fifth
   within 2.6 points.
4. **The production forecast's 2.40-point home term looks too large this season, in-sample.**
   On the 389 genuine 2026-27 ledger games, the Brier score is lowest at a home term of 0.2
   points (95% 0 to 2.1 by game, 0 to 2.0 by date; 2.0 is the end of that interval). 2.0 points would
   have scored 0.0012 better than 2.40 (0.0001 to 0.0023), but 2.0 is one of 31 values tried on the
   same games, so that interval is not a test; 3.0 points scores 0.0023 worse. Below about 1.5
   points the curve is flat within its interval. This is one partial season in which home teams
   have won only 196 of 389 (50.4%) of these games, so it supports "somewhat lower than 2.40", not a particular number.

## Question
1. How large is home advantage each season, league-wide? Unit: the game. 2. Is a team's own home
advantage a repeatable trait? Unit: the team-season. 3. Does a home term that moves with results
forecast better, out of sample, than a fixed one? Unit: the game. 4. What would production's
Brier have been in 2026-27 with a smaller home term? Unit: the ledger game. Population: NBA
regular-season games; postseason apart.

## Data
- Play-by-play: #556's download (`../fourth-quarter-556/cache/q4/pbp_<season>.rds`, read only) for
  the fit seasons, the project cache for 2025-26 and 2026-27; read with #559's `qf_team_games()`.
  Team-game tables written to this worktree's own `cache/ha/`; every fit-season table is identical
  to #559's (13 of 13, `home_advantage_rules.json`).
- Seasons: fit 2006-07 to 2011-12, 2013-14, 2017-18, 2018-19, 2020-21 to 2023-24 (#556's usable
  list; 2002-03 to 2005-06, 2012-13, 2014-15 to 2016-17 fail #556's game checks; 2019-20 dropped by
  rule). Holdout 2024-25 and 2025-26, scored once. 2026-27 through 2026-12-17 shown, never fitted.
- Games: 15,472 regular-season and 1,078 postseason games in the fit seasons (#559's counts);
  holdout 2,458 regular and 169 postseason; 2026-27, 399.
- 2019-20 from the team box-score cache only (`../../box_scores_cache.rds`): 971 games before
  the 2020-03-11 suspension and 88 bubble games.
- Forecast ledger (`../../web/public/data/forecast_ledger.json`, md5 `960404d1...`, generated
  2026-12-18T14:10:26Z): 389 genuine rows with a result, 2026-10-20 to 2026-12-17, 54 dates; all
  389 match a play-by-play game and all 389 results agree.
- Margins are final scores, overtime included. No home-advantage figure counts possessions
  (event-counted possessions are off by 1 to 3 in a third or more of #556's hand-checked
  quarters). Team strength in question 3 is #559's `a_shrunk`, which does; it is identical in
  every variant (k = 9.8423 on all fit seasons, equal to #559's frozen k).
- Schedule fields come from game dates and `ARENA_DB` in `fatigue_travel_engine.R` (time zones).
  Missing, so not used: venue (neutral-site games count at the listed home arena), daylight time
  (Arizona), flights. No downloads were made.

## Method
- Question 1: per-season win share and mean margin, 1,000 resamples, game bootstrap and
  date-block bootstrap side by side (seed 561). Trend or step: weighted season means, constant /
  straight line / one step at the best season, compared by leave-one-season-out error.
- Question 2: `ha_split_half()`: home and road games split odd/even in date order; at n per half
  the figure is the mean of n home margins minus the mean of n road margins; Pearson r across
  team-seasons (at least 30). Across seasons: season-centred figure in s against s+1. Variance
  split: observed between-team variance against chance variance (home variance / home games +
  road variance / road games). Bootstraps over team-seasons (1,000, curve included; the first run used 200 for the curve).
  Team table intervals are normal (1.96 x the chance standard error), not bootstrap.
- Question 3: nine variants (rules file), all `plogis(h + slope x D)` with D the `a_shrunk`
  difference; Elo-style paths by `ha_elo_league()` / `ha_elo_team()` (every game on a date sees
  the term after the previous date; regular-season games update it). Leave one season out on the
  fit seasons, every fitted piece and step size from the other 12; when tuning a step size, the
  left-out season's games do not update the term (it is held at its value before that season and
  carried across it, as across any gap in the study seasons); holdout with settings frozen
  on all 13. 2,000 resamples, game and date-block bootstraps; the date-block interval decides.
- Question 4: `ha_probit_shift()`: `pnorm(qnorm(p) + (H - 2.40) / 11.8)`, with 2.40 and 11.8
  read from `config.R` (`HCA_POINTS`, `MARGIN_SIGMA`), on each logged
  probability, H = 0 to 3 in 0.1 steps; the per-team sd terms in production's denominator are
  ignored, so the shift is slightly overstated.

## Verification
- Second derivation (`tools/home_advantage_rederive.R`, `home_advantage_rederive.json`):
  the holdout Brier of a and c_win recomputed with a plain game-by-game loop: 0.209447 and
  0.208786, equal to the study's 0.2094 and 0.2088 to the 4 decimals written. Question 2's r at 20 per half
  by a plain loop: 291 team-seasons, r 0.2235 (study 0.2235). Question 4's curve from the ledger
  file: 0.2256, 0.2261, 0.2280, 0.2293, 0.2315 at 0, 1, 2, 2.4, 3 points (study the same). Question 1 from the
  team box-score cache (different source), 2018-19 on: home wins agree within 0 to 5 games a
  season (the box cache keeps 0 to 6 games that fail the play-by-play checks; for example 2023-24
  669 of 1,231 against 664 of 1,225) and mean margins within 0.04 points.
- Look-ahead: unit tests flip results after a date and compare the paths with a plain loop; in the
  fit phase every result on or after each season's median date was replaced at random: all 605
  forecasts up to the first cut and all 7,779 e_season forecasts on or before their cut unchanged.
- Holdout rehearsal (`HA_DRY=1`) on two fit seasons before the holdout was loaded.
- Look-ahead in tuning (found in review): the first fit run let the left-out season's games
  update the term while step sizes were tuned. Fixed (`ha_update_mask()`); in every one of the 13
  folds the tuned step sizes are now identical when the left-out season's results are replaced at
  random (`audit$loso_tuning_blind_to_left_out_season`). Unit tests flip a left-out season's
  results for all four paths (league and team, win and margin): with the mask no term moves, and
  with the first version's rule (every regular-season game updates) later terms do. These helper
  tests cannot run on the first version of the code, where `ha_update_mask()` did not exist. Frozen settings (tuned on all 13 seasons, nothing left out)
  did not change; the holdout was not re-scored. The fit phase as committed then rewrote
  `home_advantage_frozen.json` every run; the re-run's copy matched the committed one apart from
  `generated_at`, and the committed file (generated before the holdout) was put back. The fit
  phase now writes its frozen settings to its own cache once the holdout is scored and stops if
  they differ from the committed file; the in-run blind check now also compares every step's
  Brier on the grid, and stops on a difference. A text check in the tests fails if a tuning call
  in the study script drops the mask.
- Holdout-phase code edited after the holdout was scored: the holdout JSON and CSV were made at
  `5c98a875` by the script as committed in `856da5fa`. Two later edits touch the holdout phase,
  both in `08241bb1`: it now requires `HA_LEDGER` (the default path to the published ledger was
  removed), and question 4 reads 2.40 and 11.8 from `config.R` (`HCA_POINTS`, `MARGIN_SIGMA`)
  instead of the typed 2.40 and the helper's default 11.8. The values are the same and
  `tools/home_advantage_rederive.R` reproduces the question 4 curve from the ledger to 4
  decimals, but the committed holdout code is not byte for byte the code that ran. The holdout
  was not re-run. `ca3b9bfb` and later change the fit phase only.
- `question3.tuning_grids_all_fit` in the fit JSON is written at 4 decimals, so the smallest
  margin steps (for example 2.5e-5 and 5e-5) print as 0 and the train Brier ties. The grid values
  are in `tools/home_advantage_study.R` lines 74-77 (the `K_GRID_*` lines; the rules file also prints them at 4 decimals) and the chosen steps in `home_advantage_frozen.json` at full precision;
  the fit JSON was left as it is.
- Unit tests: `tests/test_home_advantage.R`, 48 checks, all pass.
- Hand-check: none (see Not checked). The events here are game finals; they were checked against
  the box-score cache automatically, not read by a person.

## Data quality
Same checks as #556 and #559 (per-season counts in `home_advantage_rules.json` and the fit
JSON's audit block): 80 fit-season regular-season games fail a game check and 15 non-league games
are dropped; the play-order warnings (running score falling in play order: 0 to 24 games a season)
are the release's, as #559 reported. No tied finals. The box-score cache's 2019-20 includes the 88
bubble games, which feed 2020-21's previous-season share in variant b (rules).

## Findings

### 1. League home advantage by season (regular season)
| Season | Games | Home wins | Share (game / date 95%) | Mean home margin (game / date 95%) |
|---|---|---|---|---|
| 2006-07 | 1,207 | 712 | 59.0% (56.2-61.8 / 56.3-61.8) | 3.03 (2.31-3.74 / 2.31-3.77) |
| 2007-08 | 1,213 | 727 | 59.9% (57.2-62.7 / 57.4-62.4) | 3.31 (2.52-4.09 / 2.57-4.01) |
| 2008-09 | 1,228 | 747 | 60.8% (58.1-63.3 / 58.3-63.4) | 3.25 (2.52-3.95 / 2.51-4.00) |
| 2009-10 | 1,224 | 728 | 59.5% (56.7-62.3 / 57.1-62.0) | 2.71 (1.94-3.50 / 2.07-3.43) |
| 2010-11 | 1,218 | 737 | 60.5% (57.8-63.3 / 57.6-63.4) | 3.20 (2.48-3.96 / 2.51-3.84) |
| 2011-12 | 986 | 578 | 58.6% (55.4-61.8 / 55.5-61.8) | 2.82 (1.95-3.71 / 1.96-3.77) |
| 2013-14 | 1,202 | 700 | 58.2% (55.5-60.9 / 55.1-61.3) | 2.59 (1.86-3.31 / 1.80-3.39) |
| 2017-18 | 1,211 | 703 | 58.1% (55.4-61.1 / 55.5-60.5) | 2.14 (1.40-2.99 / 1.42-2.82) |
| 2018-19 | 1,227 | 726 | 59.2% (56.6-61.8 / 56.7-61.7) | 2.70 (1.92-3.49 / 1.93-3.45) |
| 2019-20 (box cache, before suspension) | 971 | 535 | 55.1% (Wilson 52.0-58.2) | 2.17 |
| 2019-20 bubble (box cache) | 88 | 49 | 55.7% (Wilson 45.3-65.6) | 1.65 |
| **2020-21 (limited crowds)** | 1,080 | 587 | 54.4% (51.4-57.5 / 51.6-57.1) | **0.94** (0.10-1.88 / 0.12-1.79) |
| 2021-22 | 1,227 | 668 | 54.4% (51.5-57.4 / 52.0-57.2) | 1.72 (0.88-2.62 / 1.05-2.48) |
| 2022-23 | 1,224 | 712 | 58.2% (55.5-60.9 / 55.5-61.1) | 2.51 (1.78-3.25 / 1.80-3.36) |
| 2023-24 | 1,225 | 664 | 54.2% (51.4-57.0 / 51.4-56.8) | 2.12 (1.28-3.00 / 1.21-3.00) |
| 2024-25 (holdout) | 1,229 | 668 | 54.4% (51.7-57.2 / 51.6-57.0) | 1.65 (0.83-2.54 / 0.77-2.47) |
| 2025-26 (holdout) | 1,229 | 682 | 55.5% (52.6-58.2 / 53.0-58.2) | 1.74 (0.81-2.63 / 0.85-2.54) |
| 2026-27 (in progress) | 399 | 203 | 50.9% (46.1-55.4 / 46.2-55.6) | 1.42 (0.00-2.91 / -0.24-2.92) |

Table: `docs/research/home_advantage_by_season.csv`. The game and date-block intervals are
nearly the same here: games on one date share no team, so they are close to independent.

Trend or step (14 complete seasons, 2020-21 and 2026-27 out): leave-one-season-out root mean
squared error, win share: constant 0.024, straight line 0.014, best step 0.019; margin: 0.60,
0.30, 0.48. The line falls 0.28 points of win share and 0.075 points of margin a season. The best
single step sits at 2021-22 for win share (59.3% before, 55.3% after) and at 2017-18 for margin
(2.99 before, 2.08 after), and moves between 2014, 2018, 2022 and 2024 when one season is left
out: a step does not have a stable place, a line does.

2020-21, with few or no fans in most arenas: the margin (0.94) was the lowest of any
season and about half the seasons either side (2.70 in 2018-19, 1.72 in 2021-22); the win share
(54.4%) was no lower than 2021-22 or 2023-24. In the 2019-20 bubble, where the "home" team had no
crowd and no travel advantage, it still won 49 of 88 (45% to 66%): too few games to say anything.

### 2. Is a team's home advantage a repeatable trait?
Within-season split-half r (390 team-seasons; 291 at 20 per half, since the 2011-12 lockout
season and a few others have fewer than 40 home games):

| Home + road games per half | 1 | 5 | 10 | 15 | 20 |
|---|---|---|---|---|---|
| r | 0.08 | 0.06 | 0.09 | 0.12 | 0.22 (0.11-0.32) |
| Spearman-Brown (2n games each way) | 0.15 | 0.11 | 0.16 | 0.22 | 0.37 |

Verdict: **do not rank** (r stays below 0.5 at every n a season allows; the fitted half-signal
point is k = 88 games each way, more than a season has). Across seasons: r = 0.06 (269 pairs,
-0.07 to 0.18). Variance split: observed between-team variance 10.4 squared points, chance alone
8.7, real 1.7 (0.4 to 3.1): **about 16% real** (4% to 27%). More seasons pooled can help (the
real part is not zero), one season cannot.

Teams pooled over their study seasons, home-minus-road margin against the league's (points;
normal 95% from chance variance), full table in the fit JSON (`question2.teams`):

| Rank | Team | Seasons | Above league | 95% |
|---|---|---|---|---|
| 1 | **Utah** | 13 | +3.58 | 1.96 to 5.21 |
| 2 | **Denver** | 13 | +2.75 | 1.14 to 4.36 |
| 3 | Indiana | 13 | +1.39 | -0.18 to 2.96 |
| 4 | Golden State | 13 | +1.36 | -0.37 to 3.10 |
| 32 | New Jersey (code NJ) | 6 | -2.23 | -4.43 to -0.03 |

Utah and Denver were named in the brief before any result, as the altitude candidates. With 32
team codes, about 1 or 2 would fall outside a 95% interval by chance alone, so the other names
(New Jersey's 6 seasons, for instance) mean little; the two pre-named teams landing first and
second is the notable part. The figure is the home-minus-road difference; half of it is the
team's own home advantage in points against a neutral floor (Utah about 1.8 points more than an
average team's).

### 3. Forecast test (regular season, Brier, variant minus a; date-block 95% / game 95%)
| Variant | Fit seasons, leave one out (15,472 games) | Holdout (2,458 games) | Verdict vs a |
|---|---|---|---|
| b previous season's league term | -0.0002 (-0.0006 to 0.0001) | -0.0009 (-0.0020 to 0.0003) | no different |
| c_win league Elo, wins | -0.0003 (-0.0006 to +0.0000) | -0.0007 (-0.0019 to 0.0006) | no different |
| c_margin league Elo, margin | -0.0003 (-0.0005 to -0.0001) | -0.0007 (-0.0015 to 0.0001) | no different (checks disagree) |
| d_win team Elo, wins | -0.0001 (-0.0005 to 0.0003) | -0.0003 (-0.0014 to 0.0007) | no different |
| d_margin team Elo, margin | -0.0007 (-0.0013 to -0.0002) | -0.0002 (-0.0018 to 0.0014) | no different (checks disagree) |
| e_season team, this season, shrunk | -0.0003 (-0.0005 to -0.0002) | +0.0001 (-0.0004 to 0.0005) | no different (checks disagree) |
| e_prev team, last season, shrunk | -0.0000 (0.0000 to 0.0000) | 0.0000 (-0.0002 to 0.0001) | no different |
| f league term + schedule | -0.0009 (-0.0014 to -0.0004) | -0.0009 (-0.0021 to 0.0002) | no different (checks disagree) |

Fit column after the look-ahead fix. First run against re-run (fit, vs a, date block): c_win
-0.0002 (-0.0005 to 0.0000) then -0.0003 (-0.0006 to +0.0000); d_win +0.0002 (-0.0001 to
0.0007) then -0.0001 (-0.0005 to 0.0003); against b, c_win +0.0000 then -0.0001 (-0.0003 to
0.0002) and d_win +0.0005 (0.0000 to 0.0010) then +0.0001 (-0.0004 to 0.0006). The fix changed
the chosen step in some folds of three variants: c_win (2021, 2022), d_win (9 of 13 folds: 2007, 2008, 2010, 2011, 2012, 2014, 2018, 2021, 2022) and
c_margin (2007, 2008 and 2018, from 0.0005 to 0.001 a point). c_margin's regular-season figures against
a and b are the same to 4 decimals; its 2018 Brier moved from 0.2192 to 0.2193 and its fit-season
postseason game-bootstrap interval against a from -0.0018 to 0.0001 to -0.0019 to 0.0002, and some of its
log-loss figures moved in the fourth decimal. d_margin did not change only because its
step was at the top of the grid in every fold, before and after. a, b, e_season, e_prev and f
have no tuned Elo step. No verdict changed. c_win against a on fit seasons has an upper bound that rounds to 0.0000:
no different, only just.

Game-bootstrap intervals are within 0.0002 of the date-block ones in every row (both in
`home_advantage_holdout_results.json`, `verdicts`; that table's fit columns are from the first fit
run. The current fit-side verdicts, after the re-run, are `verdicts_after_fit_rerun` in
`home_advantage_added_checks.json`: all 16 unchanged). That is expected, not reassuring: a date
block never holds two games of one team, so it cannot catch a team's games running together.
Coarser blocks, as a check that decides nothing (`home_advantage_added_checks.json`): on fit
seasons c_margin, d_margin, e_season and f stay below 0 against a with season-week blocks (317)
and home team-season blocks (390); with whole seasons as blocks (13) c_margin's interval reaches
0 (-0.0006 to +0.0000) and the other three stay below. On the holdout every variant stays no
different against a with season-week (50) and home team-season (60) blocks.
Against **b** (previous season's term): c_win is worse on the holdout (+0.0002, lower bound
0.0000, so only just; also worse with home team-season blocks, not with season-week blocks) and
no different on fit seasons; f is better on fit seasons (-0.0007) and no different on
the holdout; every other variant is no different on both. Verdicts against b: all "no different"
or "no different (checks disagree)" (c_win, f).

Absolute Brier, holdout: a 0.2094, b 0.2086, c_win 0.2088, c_margin 0.2087, d_win 0.2091,
d_margin 0.2093, e_season 0.2095, e_prev 0.2094, f 0.2085. Log-loss, holdout: f 0.6043, b 0.6045, c_win 0.6049, c_margin 0.6050, d_win 0.6060,
e_prev 0.6067, a 0.6068, e_season 0.6070, d_margin 0.6072: the same top two, but d_margin goes to
last.

What the Elo-style league term does: it starts at the fit seasons' 59.4% for equal teams, climbs
to about 62% by 2009-10, falls to 56-58% from 2020-21, and enters 2024-25 at about 55%; the margin
version moves less (57%). That is the decline of question 1, followed a season or so late, which
is also what "last season's share" (b) gives for free. The step sizes chosen on fit seasons:
league 0.005 a game (wins) and 0.0005 per point (margin); team 0.02 (wins) and 0.01 (margin).
**The team margin step was the top of its grid** (fixed in the rules), so a larger one was not
tried. Because the per-team Elo term moves on home results only, it also follows changes in team
strength that `a_shrunk` has not caught up with; its fit-season gain cannot be read as home
advantage. d_margin is over-confident at the extremes (fit-season fifths: forecast 31.4% against
33.1% observed in the lowest fifth, 82.1% against 80.8% in the highest; these are d_margin's figures).

Calibration by fifth, holdout: a forecasts home wins more often than they happened in every fifth (29.1% against
25.3%, 47.5% against 43.3%, 59.3% against 57.4%, 70.3% against 66.7%, 83.6% against 81.9%; gaps +3.8, +4.2, +1.9, +3.7, +1.7 points, date-block 95% -0.05 to
7.6, -0.4 to 8.6, -2.6 to 6.4, -0.3 to 7.9, -1.5 to 4.9: every interval includes 0). b and c_win
are within 2.6 points in each fifth (c_win 25.9/25.5, 43.4/43.1, 55.3/57.8, 66.8/66.9, 81.3/81.3;
the third fifth is off by 2.5 for c_win and 2.1 for b), all intervals including 0. Early games, later games and the postseason are in the JSON and decide
nothing; on later fit-season games (11,448) c_win, c_margin, d_margin, e_season and f all have
intervals below 0; on the postseason (1,078 fit, 169 holdout) two intervals exclude 0: f, worse on fit-season
postseason games (+0.0012, 0.0005 to 0.0019), and e_prev, better on holdout postseason games
(-0.0005, -0.0010 to -0.0001); with this few games, neither means much.

Schedule terms (all fit seasons; logit units): home team on the second night of a back-to-back
-0.26, visitor on the second night +0.36, rest-day difference -0.02, time zones crossed by the
visitor +0.008 (no clear association). Fit-season counts: 2,403 home and 4,192 away back-to-backs.

2026-27 (399 games, shown only): b, c_win, c_margin and d_win score 0.0028 to 0.0038 better
than a (date-block intervals below 0), the same direction as the holdout.

### 4. Production forecast with a different home term (in-sample, one partial season)
389 genuine ledger games, 196 home wins (50.4%), mean logged probability 56.2%. Brier as logged
(2.40 points): 0.2293.

| Home term (points) | 0 | 0.5 | 1.0 | 1.5 | 2.0 | 2.4 | 3.0 |
|---|---|---|---|---|---|---|---|
| Brier | 0.2256 | 0.2257 | 0.2261 | 0.2269 | 0.2280 | 0.2293 | 0.2315 |
| minus 2.40, date-block 95% | -0.0036 (-0.0101 to 0.0032) | -0.0036 (-0.0087 to 0.0018) | -0.0032 (-0.0070 to 0.0008) | -0.0024 (-0.0048 to 0.0002) | -0.0012 (-0.0023 to -0.0001) | 0 | +0.0023 (0.0005 to 0.0039) |

Game-bootstrap intervals are within 0.0004 of these (`question4.curve`). Lowest Brier at 0.2
points; its interval 0 to 2.1 (game) and 0 to 2.0 (date) excludes 2.40 only just, and 2.0 is its
end point. The 2.0 against 2.40 interval is one of 31 values tried in-sample. On the same
389 games, b, c_win, c_margin, d_win and d_margin score 0.0026 to 0.0036 better than production
and a scores 0.0005 worse, all with intervals about -0.02 to +0.015: no different.

## What could be shown
Nothing new on the site. If the owner wants it, the per-season table of question 1 (current
season with its count and interval, earlier seasons as labelled context) is solid enough to show.
A team home-advantage ranking is not (question 2).

## Recommendations for the owner
1. **Lower the production home term, but not on this evidence alone.** The recent sources point
   below 2.40 points: the last five complete seasons averaged 1.65 to 2.51 points of margin
   (the fit seasons as a whole do not: their intercept is 2.62 points and mean home margin 2.55), the fit-season league term forecast home wins too often on the holdout in every fifth (each
   interval including 0), and production's own 2026-27 games
   score best well below 2.40. The only interval in home points here is question 4's: its lowest point's date-block interval
   is 0 to 2.0, so 2.0 is its end point (the other figures are season means and calibration gaps); the exact
   figure should come from a fit of production's own margin model, which this study cannot rebuild.
2. **An Elo-style home term is not worth carrying as a model piece.** At the league level it only
   tracks the slow decline, and "last season's league share" (b) does the same with nothing to
   tune; neither beat the fixed term on both checks. If the term is to move at all, update it once
   a season from the previous season (b), or refit it on recent seasons.
3. **No per-team Elo home term.** Team home advantage is about 16% real within a season; the team
   Elo term mostly follows team form. If anything per team, test a fixed altitude term for Denver
   and Utah pooled over many seasons, as a pre-registered study.
4. **Test the schedule terms as their own study.** Back-to-back flags were the largest single gain
   on fit seasons (-0.0009) but not decisive on the holdout; production already has a fatigue
   term, so the test should be against that term, not against none.

## Related studies (run beside this one)
Sibling studies cover nearby questions and are not repeated here: kailot-harris/NBA_analytics#562
(the decline by component), kailot-harris/NBA_analytics#564 (by game state),
kailot-harris/NBA_analytics#565 (rest and travel; this study's variant f is only a league-level
check of the schedule terms, and recommendation 4 belongs there), kailot-harris/NBA_analytics#566
(player absences) and kailot-harris/NBA_analytics#563 (previous-season starting point; this
study's variant b is the simplest form of that idea).

## Limits
- The holdout was not blind for home advantage: #559's write-up and the brief printed its home win
  shares before this study ran. No score was seen before the rules were committed, but the choice
  to study this came from the drop.
- Study seasons have gaps (2012-13, 2014-15 to 2016-17, 2019-20); the Elo paths carry across them,
  and the trend comparison has 14 points. In leave-one-season-out tuning the term is held across
  the left-out season the same way.
- d_margin's step size was the top of its grid (0.01) in all 13 folds, so the grid may be too
  short for it; the grid was fixed in the rules and was not extended.
- The decisive date block never holds two games of one team; coarser blocks are shown as a check
  only.
- The study script reads the ledger only from `HA_LEDGER` (no default path), so it is not a
  fabrication-guard target; no allow-list entry was added. The guard passes on this branch
  (77 R files, 0 violations).
- Question 2's figure includes the mix of opponents and rest at home and on the road, not only
  home advantage; team strength cancels only on average.
- Question 4 ignores production's per-team sd terms and its schedule term stays as logged; it is
  in-sample on 389 games of one partial season.
- Two R jobs of other sessions started during this study's runs (each run under a minute); the
  machine rule asked for one job at a time.

## Not checked
- No hand-check of finals against the play text or an outside source; finals were checked only
  automatically against the box-score cache (2018-19 on). Seasons before 2018-19 rest on #556's
  game checks alone.
- Neutral-site games (international games, the NBA Cup final) are not identified; they count as
  home games and use the listed home arena's time zone.
- Whether Arizona's lack of daylight time or the 2005-07 Hornets' Oklahoma City games change the
  time-zone counts (both placed by `ARENA_DB` standard offsets).
- The previous-season shares for fit seasons are #559's table, not recomputed here.
- The team-table intervals assume games are independent within a team-season.
- Production's own 2.40-point home term in its margin model was not refitted.

## Reproduce
From the repo root, in a worktree beside `fourth-quarter-556`:
`HA_PHASE=rules Rscript tools/home_advantage_study.R`, then `HA_PHASE=fit`, then
`HA_PHASE=holdout` (refuses a second run; once the holdout is scored, `HA_PHASE=fit` writes its
frozen settings to `cache/ha/frozen_rerun.json` and stops if they differ from the committed file; `HA_DRY=1` rehearses it on two fit seasons). Then
`Rscript tools/home_advantage_added_checks.R`, `HA_LEDGER=web/public/data/forecast_ledger.json
Rscript tools/home_advantage_rederive.R` and `Rscript tests/test_home_advantage.R`. The holdout
phase also needs `HA_LEDGER`.
`HA_N_BOOT=50` for a smoke run.
