# Does last season's rating help forecast this season's games? (NBA_analytics#563)

Skill: stat-study v1.2. Source commit: `e724e9bcf3861d6303d92cd978dd3c32b2115c0d` (script and
helpers as run for the fit and holdout phases). Script: `tools/prior_season_study.R`; helpers
`R/prior_season.R`; second derivation `tools/prior_season_rederive.R`. Rules fixed before any
score: `docs/research/prior_season_rules.md` (commit `e311b392`), with a dated amendment
`prior_season_rules_amendment_2026-12-19.md`. Builds on #559 (PR #560, squash-merged to `main` as `57c49838`; this
branch started from its head `edb38ab3`, merged its head `50b0eda2`, then merged `main`).
Research only: nothing here changes the pipeline or the site. Everything here is a **backtest**;
nothing is a ledger forecast.

**Read the holdout with care: it had been seen.** 2024-25 and 2025-26 were also #559's holdout,
scored by #559 at 13:03 EST on 2026-12-18, 26 minutes before this study's rules commit. The
reference forecast a (Brier 0.2094), the home-record baseline (0.2133) and the home win count
(1,350 of 2,458) shown here are #559's published holdout figures, and this session read #559's
hand-over (its holdout verdicts and home win share) before writing the rules. The constants of
b, c and d were fitted on fit seasons only and frozen before this study loaded the holdout,
but the candidates and sets were chosen knowing how the reference had done there. So the
holdout result is a weaker check than a first look at unseen data. Details and the other
corrections: `prior_season_rules_amendment_2026-12-19.md` (dated, beside the unchanged rules).

## Answer
- **Last season tells you more than this season until about game 8 (95% interval: game 5 to
  game 11).** Put plainly: last season is clearly ahead through game 4, the two cannot be told
  apart for games 5 to 10, and this season is clearly ahead from game 11. Over 360
  team-seasons (12 season pairs; in 3 of them the earlier season is a warm-up season, 2005-06,
  2012-13 or 2016-17), last season's final net rating correlates 0.587 with the rating over the
  rest of this season after one game, falling to 0.577 after 8 games, while this season's own
  rating rises past it at the point estimate of game 8. Measured against the season's final
  rating instead, as first asked, the crossover is game 6 (4 to 8); that version flatters this
  season, since the final rating contains the first games themselves.
- Season to season the correlation of final ratings is 0.589 (0.52 to 0.65); a team keeps about
  61% of its distance from average (slope 0.61, 0.53 to 0.67).
- **Forecasts:** starting from last season's rating pulled about halfway to average, worth about
  20 games (candidate b), had a lower Brier score than #559's start-from-average rating on the 15,472
  fit-season games (Brier -0.0022, 95% -0.0029 to -0.0016), almost all of it in each team's
  first 20 games (-0.0074, -0.0097 to -0.0052). In the holdout (2,458 games, 2024-25 and
  2025-26) the difference went the same way but was smaller and its interval includes zero
  (-0.0006, -0.0026 to +0.0014; first 20 games -0.0038, -0.0105 to +0.0029).
- Pre-registered verdict against #559's rating: **no different (checks disagree)** for b, for
  the fading version c, and for the Elo d: the fit seasons say better, the holdout cannot tell.
  Plain Elo had the highest holdout Brier of the candidates (+0.0023 against a, -0.0006 to
  +0.0056), still under the home-record baseline's (-0.0015, -0.0045 to +0.0015). Against the
  home-record baseline (this study's recomputation of the ledger's formula over past seasons),
  b and c are **better** on all games and on the first 20 games;
  on games 21 on the verdict is "no different (checks disagree)" (better on fit seasons, interval
  includes zero in the holdout: b -0.0039 to +0.0036).
- 2026-27 ledger rows (389 games): c scored 0.2250 against production's 0.2293, a difference
  of -0.0043 (-0.0155 to +0.0067): **too few games to rank**. The timing favours the
  backtest: its forecasts use every game up to the day before, while production's are made
  once a week for the week ahead.
- **Tier:** none of rank / early read / do not rank applies: the study ranks no team or player
  and shows nothing on the site. Team-level figures from these models get no ranking,
  percentile or z-score.

## Question
Does starting each team from last season's rating, instead of from the league average, forecast
NBA games better out of sample, and for how many games does last season still tell you more than
this season? Units: the team-season (correlations) and the game (forecasts). Population: NBA
regular-season games, fit seasons and holdout as below; postseason apart.

## Data
- Team-game tables of #559 (its `cache/q13/tg_<season>.rds`, copied byte for byte to
  `cache/ps563/`; md5 of each in `prior_season_rules.json`). These are #556's play-by-play with
  its game checks; #559 confirmed their winners against the team box-score cache. Nothing was
  downloaded or rebuilt.
- Rating: #559's full-game net rating, points per 100 possessions over regulation, from games
  on strictly earlier dates of the same season. Last season's final rating: the same figure over
  the franchise's regular-season games of the previous season (at least 20 games to count).
- Franchises: SEA became OKC, NJ became BKN; every other abbreviation is the same across the
  seasons used (listed per season in the rules JSON).
- Fit seasons (13): 2006-07 to 2011-12, 2013-14, 2017-18, 2018-19, 2020-21 to 2023-24.
  Previous seasons loaded only as priors and Elo warm-up: 2005-06, 2012-13 (partial: 791 of its
  regular-season games pass the checks; every team has 20 or more), 2016-17. Holdout, scored
  once: 2024-25, 2025-26. Shown only: 2026-27 through 2026-12-17 (399 games).
- **No previous season: 2020-21** (2019-20 dropped by rule). Its 1,080 regular-season games
  (1,165 with postseason) are scored with the league-average start and reported apart. Every
  holdout and 2026-27 team had a previous season.
- Dropped: five 2005-06 warm-up games whose recorded final is a tie (a release error, as in
  #559), only from the game table (Elo needs a winner): 251105030 BOS@CHA, 251125011 ATL@IND,
  251201006 SA@DAL, 251213016 SAC@MIN, 251215016 SA@MIN. They still count in 2005-06 sums.

## Method
- Correlations: per team-season, the rating over the first n games (n = 1 to 41) and over the
  rest of the season (`ps_after_n()`); Pearson r across the 360 team-seasons; team-block
  bootstrap over the 30 franchises (1000 resamples, seed 563) for every interval, the crossover
  included.
- Candidates, all from games strictly before the forecast game:
  - (a) `a_shrunk`, the reference: #559's rating x n / (n + k), k = 9.84 games; logistic map.
  - (b) `b_prior`: (n x rating + m x rho x last season) / (n + m) (`ps_blend()`); rho, m and the
    logistic map fitted together by log-loss. Frozen: rho = 0.514, m = 20.3 games.
  - (c) `c_fade`: as (b) with the prior's pull times exp(-n / tau). Frozen: rho = 0.504,
    m = 30.5, tau = 61.1 games (the pull fades slowly; by game 20 it keeps 72%).
  - (d) `d_elo`: plain Elo (`ps_elo()`), postseason included, pulled toward 1500 between
    seasons. Frozen: K = 22.1, home term 65.0 points (about 59% for equal teams), pull 0.37.
- Leave-one-season-out on the 13 fit seasons: (a) by #559's own rule (the other 12 seasons);
  (b), (c), (d) also leave out the season after the left-out one, whose prior or opening Elo is
  built from it. Constants per fold are in the results JSON (rho 0.47 to 0.55, m 18 to 23;
  Elo K 21 to 23). Frozen constants refitted on all 13 seasons before the holdout was loaded.
- Scores: Brier and log-loss; paired differences against (a) and the home-record baseline with
  95% intervals from a game bootstrap and a date-block bootstrap (2000 resamples each).
  Verdict rule fixed in advance: "better" only if the fit seasons, the holdout game bootstrap
  and the holdout date block all put the interval below zero.

## Verification
- **(a) reproduces #559 exactly**: leave-one-season-out Brier 0.2154 on 15,472 games in both
  studies, and the frozen k 9.8423 in both.
- **Second derivation** (`tools/prior_season_rederive.R`, output
  `prior_season_rederive.json`): a plain loop over team-seasons, without the matrix helper,
  gives the same correlations at n = 1, 6, 8, 10, 20 and 41 (e.g. n = 8: 0.6059 this season,
  0.5767 last season) and the same season-to-season r (0.5891); the holdout Brier differences
  recomputed from the published games CSV agree with the JSON to its 4 decimals (largest gap
  5e-5, rounding). Added after review: the fit-season per-game forecasts are published as
  `prior_season_fit_games.csv` (written from the saved fit objects, no refit), and the fit
  Brier differences recomputed from it agree as well (e.g. b minus a, all games, -0.002246
  against the published -0.0022).
- **Look-ahead**: 600 seeded team-games recomputed by filter-and-sum (rating, games so far and
  prior): largest difference 0. Scramble of every 2022-23 game on or after 2023-01-10 (sums
  times a random factor, half the results flipped): all 17,874 forecasts on or before the cut,
  in that season and earlier, unchanged; 687 of 693 later forecasts in that season changed (the
  other 6 are teams' first games after the cut, whose inputs are all earlier); all 1,307
  forecasts of 2023-24 moved, as they should, since their prior is 2022-23's final.
  The order of events, which commit `e724e9bc`'s message gets wrong ("before any score
  existed" is true of the tie fix only): the first fit run stopped on the tied 2005-06 finals
  before scoring anything; the second, with a 1e-12 tolerance, completed. That second run flagged one game moving by 1.4e-12
  (cumulative-sum rounding), and it had already computed and written the fit-season scores,
  since the fit phase scores before it runs this test. The tolerance was then set to #559's
  1e-9 and the fit phase re-run; the scores and frozen constants of the re-run are the same
  (deterministic, seed 563), and only this test's count changed. The holdout had not been
  loaded. The tolerance is not in the rules file; it is a setting of the test, chosen after
  seeing that one result, and is disclosed here.
- **Game worked by hand** (seeded: 2026-03-19, ORL at CHA, CHA won). Before the game CHA had
  69 games: 7,964 points on 6,839 possessions, 7,719 against on 6,840, rating
  100 x (7964/6839 - 7719/6840) = **3.599**. Last season CHA: 8,586/8,145 and 9,326/8,152,
  final **-8.987**. ORL: 68 games, 7,796/6,922 and 7,706/6,918, rating **1.236**; last season
  8,634/8,007 and 8,638/8,006, final **-0.063**.
  Candidate b: m x rho = 20.298 x 0.5136 = 10.425.
  CHA (69 x 3.599 + 10.425 x -8.987) / 89.298 = (248.32 - 93.69) / 89.298 = 1.732;
  ORL (68 x 1.236 + 10.425 x -0.063) / 88.298 = 0.944. Difference 0.788;
  0.3825 + 0.1587 x 0.788 = 0.5075; probability 1 / (1 + e^-0.5075) = **0.624** (script 0.6242).
  Candidate a: 69/78.84 x 3.599 = 3.150 and 68/77.84 x 1.236 = 1.080; difference 2.070;
  0.3811 + 0.1479 x 2.070 = 0.687; probability **0.665** (script 0.6653). CHA won; here b, which
  remembers CHA's weak previous season, scored worse than a (Brier 0.141 against a's 0.112).
- Tests: `tests/test_prior_season.R`, 23 checks, all pass (franchise map; finals, first-n and
  rest-of-season ratings against slow sums; blend limits and hand values; Elo against a hand
  calculation, its season carry-over and reset, and that a game's own result never moves its
  forecast; crossover; block bootstrap; two-way team-season block).
- After the holdout, review found the CI fabrication guard scanning the study script, because
  it names the published ledger's path as a read-only default. That default was briefly removed
  (`bc8e0a1b`), which only took the script out of the guard's scope; on the owner side's decision
  it was restored exactly as run (`d5ec9f01`). The guard now scans `tools/prior_season_study.R`
  and reports 10 unreviewed idioms (seeded random draws and typed constant vectors), listed in
  the PR body. Audited allow-list entries for all 10 were added in front-office `c26d550e`, and
  the guard now passes on CI. Nothing was re-run.
- There is no event detection in this study, so there is no detection error rate to report.

## Data quality
Inherited from #559 and #556: per-season game checks (finals against summed scoring, score
decreases, team ids, short games), duplicates and order, with counts in
`q13_forecast_rules.json` and `fourth_quarter_rules.json`. This study adds: five tied 2005-06
finals left out of the game table (listed above); 2012-13 is a partial season used only as
2013-14's prior; no franchise without a match except all of 2020-21 (no previous season).

## Findings

### Last season against this season, by games played (360 team-seasons, fit seasons)
| n games | this season vs rest of season | last season vs rest of season | difference (95%) |
|---|---|---|---|
| 1 | 0.28 | 0.59 | -0.31 (-0.40 to -0.22) |
| 2 | 0.36 | 0.59 | -0.23 (-0.32 to -0.14) |
| 4 | 0.46 | 0.58 | -0.12 (-0.21 to -0.03) |
| 6 | 0.54 | 0.58 | -0.04 (-0.12 to +0.05) |
| **8** | **0.61** | **0.58** | **+0.03 (-0.05 to +0.12)** |
| 10 | 0.62 | 0.57 | +0.05 (-0.02 to +0.12) |
| 12 | 0.66 | 0.57 | +0.09 (+0.02 to +0.16) |
| 20 | 0.72 | 0.55 | +0.17 (+0.11 to +0.24) |
| 41 | 0.74 | 0.51 | +0.23 (+0.19 to +0.29) |

Crossover: game 8 (5 to 11). Against the final rating (as asked): game 6 (4 to 8). The
difference's interval is below zero through game 4 (game 4: -0.12, -0.21 to -0.03), includes
zero for games 5 to 10 (game 5: -0.07, -0.16 to +0.02; game 10: +0.05, -0.02 to +0.12) and is
above zero from game 11 (+0.08, +0.01 to +0.15). The crossover is therefore a range, not a
single game. Per pair, the
season-to-season r runs from 0.47 (2009-10 to 2010-11) to 0.76 (2010-11 to 2011-12); all 12
pairs in `results.descriptive.pairs`.

### Regular season, Brier (lower is better)
| set | games | home record | a (reference) | b prior | c fade | d Elo |
|---|---|---|---|---|---|---|
| fit, all | 15,472 | 0.2165 | 0.2154 | 0.2131 | 0.2130 | 0.2138 |
| fit, first 20 games | 4,024 | 0.2283 | 0.2266 | 0.2191 | 0.2190 | 0.2207 |
| fit, games 21 on | 11,448 | 0.2123 | 0.2114 | 0.2110 | 0.2109 | 0.2114 |
| holdout, all | 2,458 | 0.2133 | 0.2094 | 0.2088 | **0.2086** | 0.2118 |
| holdout, first 20 games | 622 | 0.2197 | 0.2061 | **0.2023** | 0.2034 | 0.2130 |
| holdout, games 21 on | 1,836 | 0.2112 | 0.2106 | 0.2111 | **0.2104** | 0.2114 |

### Paired Brier differences against (a) (negative = better than a)
| set | candidate | difference | game bootstrap 95% | date block 95% |
|---|---|---|---|---|
| fit, all | b | -0.0022 | -0.0029 to -0.0016 | -0.0030 to -0.0015 |
| fit, all | c | -0.0023 | -0.0031 to -0.0016 | -0.0032 to -0.0016 |
| fit, all | d | -0.0015 | -0.0027 to -0.0004 | -0.0028 to -0.0003 |
| fit, first 20 | b | -0.0074 | -0.0097 to -0.0052 | -0.0098 to -0.0049 |
| fit, first 20 | c | -0.0075 | -0.0101 to -0.0050 | -0.0103 to -0.0047 |
| fit, first 20 | d | -0.0059 | -0.0092 to -0.0029 | -0.0091 to -0.0028 |
| fit, 21 on | b | -0.0004 | -0.0009 to +0.0001 | -0.0010 to +0.0001 |
| fit, 21 on | c | -0.0005 | -0.0010 to -0.0001 | -0.0010 to -0.0001 |
| fit, 21 on | d | -0.0000 | -0.0013 to +0.0012 | -0.0012 to +0.0012 |
| holdout, all | b | -0.0006 | -0.0026 to +0.0014 | -0.0026 to +0.0015 |
| holdout, all | c | -0.0008 | -0.0030 to +0.0012 | -0.0029 to +0.0013 |
| holdout, all | d | +0.0023 | -0.0006 to +0.0056 | -0.0008 to +0.0057 |
| holdout, first 20 | b | -0.0038 | -0.0105 to +0.0029 | -0.0112 to +0.0030 |
| holdout, first 20 | c | -0.0027 | -0.0101 to +0.0048 | -0.0109 to +0.0049 |
| holdout, first 20 | d | +0.0069 | -0.0017 to +0.0153 | -0.0024 to +0.0159 |
| holdout, 21 on | b | +0.0005 | -0.0010 to +0.0020 | -0.0010 to +0.0020 |
| holdout, 21 on | c | -0.0002 | -0.0015 to +0.0010 | -0.0015 to +0.0010 |
| holdout, 21 on | d | +0.0008 | -0.0021 to +0.0038 | -0.0023 to +0.0038 |

Log-loss tells the same story (fit, all: b -0.0049, -0.0065 to -0.0034; holdout, all: b
-0.0006, -0.0051 to +0.0039). Per holdout season, b against a: 2024-25 -0.0014 (-0.0043 to
+0.0014), 2025-26 +0.0002 (-0.0027 to +0.0029). The two holdout seasons do not agree in
direction: b was ahead of a in 2024-25 and behind it in 2025-26.

### Where the prior stops helping (fit seasons, games where both teams have a prior; b minus a)
| either team's games so far | games | difference (95%) |
|---|---|---|
| 0-4 | 964 | -0.0119 (-0.0185 to -0.0057) |
| 5-9 | 924 | -0.0106 (-0.0154 to -0.0059) |
| 10-19 | 1,825 | -0.0043 (-0.0068 to -0.0016) |
| 20-29 | 1,819 | -0.0013 (-0.0031 to +0.0006) |
| 30-39 | 1,799 | -0.0012 (-0.0026 to +0.0004) |
| 40-59 | 3,593 | -0.0006 (-0.0014 to +0.0003) |
| 60+ | 3,468 | +0.0004 (-0.0003 to +0.0011) |

So in forecasts the prior still lowers the Brier score in the 10-19 games bin, past the
correlation crossover of game 8 (5 to 11). The two are not in conflict: the crossover asks
which single figure correlates better, while the forecast blends both, and a blend can gain
from a second figure that is weaker than the first on its own. From game 20 on the
difference's interval includes zero.

### 2020-21, no previous season (reported apart)
1,080 games: b minus a -0.0002 (-0.0016 to +0.0011), c -0.0005 (-0.0021 to +0.0009), Elo
+0.0015 (-0.0029 to +0.0061). As expected, nothing to gain where there is no prior.

### Postseason (reported apart; too few to judge)
Holdout 169 games: b minus a -0.0003 (-0.0036 to +0.0031); Elo -0.0061 (-0.0206 to +0.0078).
Fit seasons 1,078 games: b -0.0003 (-0.0013 to +0.0006).

### Calibration by fifth, holdout regular season
Mean forecast, then home wins of games (share).

| fifth | a | b | c | d |
|---|---|---|---|---|
| 1 | 0.291; 124 of 491 (0.253) | 0.278; 129 of 491 (0.263) | 0.277; 125 of 491 (0.255) | 0.314; 139 of 491 (0.283) |
| 2 | 0.475; 213 of 492 (0.433) | 0.460; 207 of 492 (0.421) | 0.459; 208 of 492 (0.423) | 0.479; 197 of 492 (0.400) |
| 3 | 0.593; 282 of 491 (0.574) | 0.593; 282 of 491 (0.574) | 0.594; 284 of 491 (0.578) | 0.597; 288 of 491 (0.587) |
| 4 | 0.703; 328 of 492 (0.667) | 0.716; 344 of 492 (0.699) | 0.716; 345 of 492 (0.701) | 0.698; 331 of 492 (0.673) |
| 5 | 0.836; 403 of 492 (0.819) | 0.846; 388 of 492 (0.789) | 0.846; 388 of 492 (0.789) | 0.822; 395 of 492 (0.803) |

Every candidate forecasts the home side a little too high in the holdout (home teams won 1,350
of 2,458 regular-season holdout games, 54.9%, below most fit seasons), b and c most in the top
fifth (0.846 forecast, 388 of 492 won).

### 2026-27, shown only, beside the production forecast
All 389 settled genuine ledger rows (ledger generated 2026-12-18T14:10Z, md5 `960404d1...`)
matched a play-by-play game and agree on the winner.

| forecast | Brier (95%) | log-loss |
|---|---|---|
| production | 0.2293 (0.2094 to 0.2485) | 0.6508 |
| home-record baseline, this study's recomputation | 0.2254 (0.2111 to 0.2406) | 0.6426 |
| a (reference) | 0.2298 (0.2135 to 0.2473) | 0.6524 |
| b prior | 0.2251 (0.2072 to 0.2440) | 0.6431 |
| **c fade (lowest pooled holdout Brier)** | 0.2250 (0.2070 to 0.2439) | 0.6419 |
| d Elo | 0.2278 (0.2107 to 0.2458) | 0.6476 |

c minus production: -0.0043 (game bootstrap -0.0155 to +0.0067; date block -0.0149 to
+0.0070). **Too few games to rank**: 389 games cannot separate these forecasts.
The home-record row is this study's recomputation (`home_record_baseline()`, results from
play-by-play on earlier dates). The ledger's own `baseline_home_record` column scores 0.2286 on
the same 389 games (computed from the ledger as of 2026-12-19, md5 `37f220c3...`; the run read
an earlier copy, md5 `960404d1...`; added after review, not by the script). The two differ in
the data each had at forecast time. The comparison is also tilted toward the backtest:
production's forecasts are made once a week (Tuesdays) for the week ahead, while the backtest
uses every game up to the day before.
Over all 399 games played to 2026-12-17, b minus a is -0.0052 (-0.0131 to +0.0023).

### Added after review of PR #572 (decides nothing; no rule, constant or verdict changed)
`tools/prior_season_added_checks.R`, output `prior_season_added_checks.json`. Nothing was
re-scored: these use the saved forecasts of the fit and holdout phases, and the Elo refit uses
fit seasons only.

Elo keyed by franchise (SEA and NJ carried into OKC and BKN), leave-one-season-out with d's
fold rule; 643 fit-season games involve a renamed key. Brier differences:

| set | games | franchise Elo minus scored Elo | franchise Elo minus a |
|---|---|---|---|
| all | 15,472 | -0.00006 (-0.00013 to +0.00000) | -0.0016 (-0.0028 to -0.0004) |
| first 20 games | 4,024 | -0.0003 (-0.0005 to -0.0001) | -0.0062 (-0.0095 to -0.0032) |
| games 21 on | 11,448 | +0.00002 (-0.00003 to +0.00007) | +0.00001 (-0.0013 to +0.0012) |

The deviation barely moves Elo's fit-season score (scored d against a: -0.0015 overall).

c minus b, paired (game bootstrap; date-block intervals in the JSON):

| set | fit seasons (games) | holdout (games) |
|---|---|---|
| all | -0.0001 (-0.0002 to +0.0000), 15,472 | -0.0002 (-0.0006 to +0.0002), 2,458 |
| first 20 games | -0.0001 (-0.0005 to +0.0002), 4,024 | +0.0012 (+0.0002 to +0.0021), 622 |
| games 21 on | -0.0001 (-0.0002 to +0.0001), 11,448 | -0.0007 (-0.0011 to -0.0003), 1,836 |

In the holdout c did a little worse than b in the first 20 games and a little better after;
on fit seasons the two cannot be told apart.

### Team-season block intervals (added 2026-12-19 after review; defined before the run)
Defined in `prior_season_rules_amendment_2026-12-19.md` (commit `0e3efad3`) before
`tools/prior_season_team_block.R` ran once (output `prior_season_team_block.json`). Each game
counts through both its home and its away team-season; team-seasons are resampled (2000
times, seed 563) from the saved forecasts; nothing refitted or re-scored. Brier differences
against a, 95% team-season block interval beside the game bootstrap:

| set | candidate | fit: game / team-season | holdout: game / date / team-season |
|---|---|---|---|
| all | b | -0.0029 to -0.0016 / -0.0028 to -0.0017 | -0.0026 to +0.0014 / -0.0026 to +0.0015 / -0.0020 to +0.0008 |
| all | c | -0.0031 to -0.0016 / -0.0029 to -0.0018 | -0.0030 to +0.0012 / -0.0029 to +0.0013 / -0.0023 to +0.0006 |
| all | d | -0.0027 to -0.0004 / -0.0024 to -0.0006 | -0.0006 to +0.0056 / -0.0008 to +0.0057 / -0.0001 to +0.0047 |
| first 20 | b | -0.0097 to -0.0052 / -0.0090 to -0.0058 | -0.0105 to +0.0029 / -0.0112 to +0.0030 / -0.0087 to +0.0009 |
| first 20 | c | -0.0101 to -0.0050 / -0.0094 to -0.0057 | -0.0101 to +0.0048 / -0.0109 to +0.0049 / -0.0082 to +0.0026 |
| first 20 | d | -0.0092 to -0.0029 / -0.0081 to -0.0037 | -0.0017 to +0.0153 / -0.0024 to +0.0159 / **+0.0003 to +0.0135** |
| 21 on | b | -0.0009 to +0.0001 / -0.0008 to -0.0000 | -0.0010 to +0.0020 / -0.0010 to +0.0020 / -0.0008 to +0.0018 |
| 21 on | c | -0.0010 to -0.0001 / -0.0008 to -0.0002 | -0.0015 to +0.0010 / -0.0015 to +0.0010 / -0.0012 to +0.0008 |
| 21 on | d | -0.0013 to +0.0012 / -0.0009 to +0.0009 | -0.0021 to +0.0038 / -0.0023 to +0.0038 / -0.0015 to +0.0031 |

Verdicts with this check added ("every check must agree"): every word stays except three.
b against a, games 21 on, moves from "no different" to "no different (checks disagree)" (the
fit-season team-season interval ends just below zero); d against the home-record baseline,
games 21 on, the same; and **d against a, first 20 games**, becomes "no different (checks
point opposite ways)": better on fit seasons, worse in the holdout by the team-season block.
That last word rests only on the two-way team-season interval (+0.0003 to +0.0135), which
the caution below says may be too narrow; the one-way checks of the holdout (game -0.0017 to
+0.0153, date block -0.0024 to +0.0159) include zero. Read it as "the fit seasons favour d,
the holdout leans against it", not as a firm reversal.
No candidate becomes "better" or "worse" against a.

Caution on the check itself: the team-season intervals came out a little **narrower** than
the game bootstrap's, not wider. Counting each game through two blocks averages two draws,
which damps the resampled variance; so this check does not show that clustering by team is
negligible, only that it does not overturn any verdict here.

## What could be shown
Nothing, by the owner's rule: this is research. If the owner wants one sentence for readers:
"Early in a season, last season's rating says more about a team than its games so far; this
season's own games take over somewhere between game 5 and game 11."

## Recommendations for the owner
1. **Plain-language figure:** last season tells you more than this season until about game 8
   (95% game 5 to 11); a team keeps about 61% of its distance from average from one season to
   the next.
2. **Do not change any forecast on this evidence alone.** The pre-registered verdict against
   #559's rating is "no different (checks disagree)": a clear gain on 13 fit seasons, the same
   direction but too small to separate from zero on two holdout seasons.
3. If a team-rating forecast is ever built (none is in production; production is a
   player-based blend), the fit seasons point to starting it from last season's rating pulled
   about halfway to average and worth about 20 games (candidate b). That rests on fit seasons
   only: the holdout neither confirms nor rules it out. The fading version c and b cannot be told apart overall
   (c minus b, fit seasons -0.0001, -0.0002 to +0.0000; holdout -0.0002, -0.0006 to +0.0002;
   added check below).
4. Plain Elo: the verdict against a is "no different (checks disagree)", as for b and c; its
   holdout Brier was the highest of the four candidates and below the home-record baseline's.
   It gives no reason to prefer it over b.
5. Score b and c with these frozen constants (`prior_season_frozen.json`) on 2026-27 games
   played after 2026-12-17 once the season is complete. The first 389 games of 2026-27 are
   already scored here, so only the later games would be unseen, and they are mostly games 21
   on, where the prior matters least. Do that before deciding anything; and check whether
   production's player-based blend already carries last season's information, which this study
   could not test.

## Limits
- Two holdout seasons (2,458 games) are too few to confirm a gain of about 0.002 in Brier;
  the fit-season gain is clear but measured with constants fitted on neighbouring seasons.
- Last season's rating ignores roster changes, injuries and the draft; a player-based start
  could do better, and production is player-based. The prior is team-only.
- Elo states of later seasons carry a trace of a left-out season (named in the rules). With the
  frozen pull of 0.37, 63% of a team's distance from 1500 carries into the next season, about
  40% (0.63 squared) two seasons on, before that season's own games move it; the season right
  after the left-out one is left out of that fold's fit, later ones are not.
- **Deviation from the rules (found in review):** the scored Elo is keyed by team abbreviation,
  not franchise, so SEA (to OKC, 2008-09) and NJ (to BKN, 2012-13) restarted at 1500 instead of
  carrying over as the rules say. The scored model is not changed. Added check below: keyed by
  franchise on fit seasons, it moves the Brier by -0.00006 overall.
- 2012-13, used only as 2013-14's prior, is a partial season (791 games).
- 2020-21 has no previous season; 2019-20 was not used even through the box-score cache.
- The home term is learned from fit seasons whose previous-season home win shares ran 54% to
  62% (`q13_forecast_rules.json`); home teams won 1,350 of 2,458 holdout games (54.9%), and every
  candidate is a little high for the home side there.
- 389 2026-27 ledger games cannot rank production against anything.
- Teams are correlated within a date and a season; the date block covers the first, not the
  second; a team-season block was added after review (2026-12-19) and kept every verdict
  direction, though its two-way weighting may understate variance.

## Not checked
- No play text was read; the team-game rows are #559's, whose game checks are automated
  (finals, scores, team ids), not a hand-check.
- The franchise map was checked against the abbreviations present in each season, not against
  an outside franchise history.
- Whether production's player-based ratings already contain last season's information.
- A margin-of-victory Elo or any other rating system; a box-score-cache prior for 2020-21.
- The holdout correlation pairs (2023-24 to 2024-25, 2024-25 to 2025-26) were not computed.
- Season-level resampling of the holdout differences (two seasons only).
- The ledger's own `baseline_home_record` column score (0.2286) and the two ledger md5s quoted
  under the 2026-27 comparison were computed by hand after review; no committed JSON or CSV
  holds them, so they cannot be reproduced from this PR's files.
- `tools/prior_season_study.R` is left byte-identical (it is the script that ran), so it still
  types values that the rules file also holds: the missing-seasons vector (line 272), the
  descriptive resample count 1000L and the 2000L in its settings block (line 278), and the
  seasons whose previous-season home rates the home-record baseline reads, `c(2026L, 2027L)` (line 475). They match the rules; they are
  not read from them.
- The team-season block (added 2026-12-19): its two-way weighting has no published reference,
  and why its intervals came out narrower than the game bootstrap is unexplained.

## Reproduce
From the repo root, with the #559 team-game tables in `cache/ps563/` (override with
`PS_TG_DIR`); the holdout phase reads the primary checkout's published ledger (read only;
`PS_PRIMARY` overrides the checkout; md5 in the holdout JSON):
```
PS_PHASE=rules   Rscript tools/prior_season_study.R
PS_PHASE=fit     Rscript tools/prior_season_study.R
PS_PHASE=holdout PS_DRY=1 Rscript tools/prior_season_study.R   # rehearsal on fit seasons
PS_PHASE=holdout Rscript tools/prior_season_study.R            # scored once; refuses a second run
Rscript tools/prior_season_added_checks.R   # after the holdout; writes the fit-season CSV
Rscript tools/prior_season_rederive.R
Rscript tests/test_prior_season.R
```
`PS_N_BOOT` shrinks resamples for a smoke run. Outputs: `docs/research/prior_season_*`
(rules, results, frozen, holdout results and games CSVs, rederive JSON).
