# SB-8e: decaying K and home advantage by ballpark (MLB-Analytics#229)

> **Data credit.** The information used here was obtained free of charge from
> and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at
> "www.retrosheet.org".
>
> Player identifiers and birth dates come from the Chadwick Bureau register
> (https://github.com/chadwickbureau/register), published under the Open Data
> Commons Attribution License.

Research only. Nothing here changes the production model, its defaults, the
matchup files or the forecast ledger. No data source was added. The only new
input is the hand-written park-change list below, and every entry cites a
public source. Code:

- `tools/model_upgrade/sb8e_models.R`: park keys (Retrosheet site, API venue
  map), the sourced park-change list, season weights with half-life and
  breaks, shrunk park deviations, and the regression-scaled K multiplier.
- `tools/model_upgrade/fast_engine.R`: new options, all off by default
  (`k_a = 0`, `k_tau`, `k_scale`, `hfa_off`, `park`, `park_n0 = Inf`). With
  the defaults the engine still matches production (max abs difference
  5e-05, the same check as SB-8c/8d). The SB-8c step 2 baseline is
  reproduced exactly (max difference 0).
- `tools/model_upgrade/evaluate_sb8e.R`: the evaluation. It writes
  `docs/research/model_upgrade_sb8e_results.json` (every figure below) and
  `cache/model_upgrade/sb8e_games.rds` (per-game predictions, git-ignored).
- `tools/model_upgrade/tables_sb8e.R`: renders the tables in this file from
  the JSON.
- `tests/testthat/test-model-upgrade-sb8e.R`: look-ahead tests.

## Answer in brief

Neither idea helps. Each fold's walk-forward fit turned both changes off, or
nearly off, so every candidate scores almost the same as the baseline.

| Candidate | Pooled regular vs baseline (x1e-4 Brier) | Worst season vs baseline | Ship rule | Verdict |
|---|---|---|---|---|
| 1 decaying K | +0.0 [+0.0, +0.0] (identical: a = 0 in every fold) | none | fail | Do not ship |
| 1v decaying K, scaled by regression | +0.0 [+0.0, +0.0] (identical) | none | fail | Do not ship |
| 2a park, pooled | +0.0 [-0.2, +0.2] | 2026 +0.6 | fail | Do not ship |
| 2b park, half-life | -0.0 [-0.3, +0.2] | 2026 +0.7 | fail | Do not ship |
| 2c park, half-life + breaks | +0.0 [-0.2, +0.2] | 2026 +0.7 | fail | Do not ship |
| 2d 2c + in-season update | same as 2c (the update was never chosen) | 2026 +0.7 | fail | Do not ship |
| Combination 1 + 2 | same as 2c | 2026 +0.7 | fail | Do not ship |
| (1 forced on, supplementary) | +0.2 [-0.2, +0.6] | 2021 +0.6 | fail | - |
| (2c forced on, supplementary) | +0.1 [-0.3, +0.4] | 2018 +0.8 | fail | - |

- **Decaying K.** Every fold chose a = 0 and kept its own K. When a > 0 was
  forced on, the best setting (a = 0.5, tau = 5 or 10) was worse on training
  data in every fold and +0.2 x1e-4 worse on the test seasons. The
  in-season K that SB-8c already fits, together with the Test A carry-over,
  leaves nothing for an early-season boost to add.
- **Home advantage by ballpark.** No fold chose a park term before 2024. From
  2024 on, the chosen settings were very weak (n0 = 1296-2592 games, gains of
  0.02-0.11 x1e-4 on training data), and the test seasons did not improve.
  The parks do not differ from one another beyond noise:
  - the between-park heterogeneity test has p between 0.39 and 0.84 in every
    fold, with an estimated between-park SD of 0 in seven of the eight folds;
  - an odd/even-season split-half correlation of r = 0.27 [-0.10, 0.57]
    (p = 0.15);
  - no single park is significant after a Holm correction.
  
  Test 3 (diagnostics for why parks differ) was therefore not run.
- **Recommendation.** Do not ship any SB-8e change. The standing
  recommendation from SB-8c/8d is unchanged: ship Test A plus the SB-8c step 2
  settings. Against Test A, that baseline is -4.2 [-7.1, -1.5] x1e-4 and
  passes. Against production, it is -20.5 [-26.0, -15.0] x1e-4 and passes.

## Setup

- **Baseline.** Test A (carry-over 0.5) plus the SB-8c step 2 settings,
  fitted walk-forward per fold exactly as in SB-8c (K, league home advantage,
  rest, pitcher blend, pitcher and team weights, kept share, pitcher prior R;
  see `fold_configs` in the JSON). Every candidate is the baseline plus one
  change. Each candidate is also scored against Test A and against
  production.
- **Walk-forward.** For each test season T (2018, 2019, 2021-2026), every
  choice is fitted by regular-season Brier on seasons 2015 to T-1. Park
  history starts in 2012. 2020 never trains, never scores and never feeds a
  park deviation.
- **Scoring:**
  - Brier and log loss, for the regular season, March-May, June on and the
    postseason (reported separately);
  - 95% paired bootstrap intervals, pooled and per season (2,000
    resamples);
  - calibration intercept and slope with 95% intervals (500 resamples), plus
    REL, RES and ECE.
- **Ship rule (as SB-8c/8d).** The pooled regular-season 95% interval vs the
  baseline lies entirely below 0, and no test season is worse than the
  baseline by more than 1e-4.

## Methods and fitted values

### Test 1: decaying K

K_n = K_base * (1 + a * exp(-n / tau)), where n is the number of games the
team has played this season **before** this game. Each side of a game uses its
own K, so the update is not zero-sum when the two teams have played different
numbers of games. The postseason uses K_base.

- Grid: K_base in {2.5, 3, 4, 5}, a in {0, 0.5, 1, 2, 3}, tau in {5, 10, 20, 40}.
  a = 0 is the baseline. The fold's own K with a = 0 is tried first, so a tie
  keeps it.
- Variant 1v: a is multiplied per team by how far that team's opening rating
  was regressed toward the mean (last season's final rating times
  (1 - kept); the multiplier is scaled to mean 1 across teams).

**Test 1 fitted per fold** (K_base, a, tau; training Brier gain vs the fold baseline x1e-4)

| Fold | 1: K_base | 1: a | 1: tau | 1: gain | 1v: K_base | 1v: a | 1v: tau | 1v: gain |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2018 | 3 | 0 | - | +0.00 | 3 | 0 | - | +0.00 |
| 2019 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |
| 2021 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |
| 2022 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |
| 2023 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |
| 2024 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |
| 2025 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |
| 2026 | 4 | 0 | - | +0.00 | 4 | 0 | - | +0.00 |

**Best setting with the change switched on, per fold** (supplementary rows; training gain x1e-4, negative = worse than off)

| Fold | 1: K_base | 1: a | 1: tau | 1: gain | 2c park | 2c: gain |
| --- | --- | --- | --- | --- | --- | --- |
| 2018 | 3 | 0.5 | 5 | -0.01 | off | -0.03 |
| 2019 | 4 | 0.5 | 10 | -0.03 | n0 2592, half-life 2, discount 1 | -0.14 |
| 2021 | 4 | 0.5 | 5 | -0.13 | off | -0.04 |
| 2022 | 4 | 0.5 | 5 | -0.21 | off | -0.06 |
| 2023 | 4 | 0.5 | 5 | -0.17 | n0 2592, half-life 4, discount 0 | -0.00 |
| 2024 | 4 | 0.5 | 5 | -0.18 | n0 2592, half-life 2, discount 0 | +0.02 |
| 2025 | 4 | 0.5 | 5 | -0.15 | n0 1296, half-life 2, discount 0 | +0.06 |
| 2026 | 4 | 0.5 | 5 | -0.18 | n0 1296, half-life 4, discount 1 | +0.11 |

### Test 2: home advantage by ballpark

Home advantage for a game = the fold's league value (20 Elo in most folds; 25
in 2018) + a park deviation.

- **Park deviation.** It is estimated from the baseline chain's residuals in
  earlier seasons:

  dev = (400 / ln 10) * sum(w * R) / (sum(w * W) + 0.25 * n0)

  - R = sum over a park's home games of (home won - p);
  - W = sum of p(1 - p);
  - w is the season weight;
  - n0 is the shrinkage strength in games: larger n0 pulls the deviation
    toward 0, and n0 = Inf is off.

  The 95% interval is dev +/- 1.96 * (400 / ln 10) / sqrt(sum(w * W) +
  0.25 * n0). A park needs at least 81 games of history before it leaves the
  league value. Neutral-site, one-off and temporary parks (London, Tokyo,
  Seoul, Mexico City, Rickwood, Bristol, Field of Dreams, Williamsport,
  Dunedin, Buffalo) stay at the league value for that reason. Sutter Health
  Park and Steinbrenner Field reached 81 games after 2025, so they get a
  heavily shrunk value in 2026.
- **2a** pools all earlier seasons equally. n0 is chosen from
  {Inf, 2592, 1296, 648, 324, 162, 81}.
- **2b** weights season s by 0.5^((T - 1 - s) / half-life). The half-life is
  chosen from {2, 4, 8, 16, none}.
- **2c** adds breaks. A break is a new park key, or a sourced fence or wall
  change in the list below. Seasons before a break are multiplied by a
  discount from {1, 0.5, 0.25, 0}, where 0 is a full reset. A break counts
  only from the season it took effect.
- **2d** adds an in-season per-park update on top of 2c. It uses residuals
  from earlier dates only, with a strong prior (n0 in {Inf, 2000, 1000, 500,
  250}), and must beat 2c on training data by 2e-5 Brier. It never did.
- **Combination.** The better of 1 and 1v plus the best of 2a-2d, both by
  training Brier.

**Test 2 fitted per fold** (training Brier gain vs the fold baseline x1e-4)

| Fold | 2a | gain | 2b | gain | 2c | gain | 2d in-season n0 | gain |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2018 | off | +0.00 | off | +0.00 | off | +0.00 | off | +0.00 |
| 2019 | off | +0.00 | off | +0.00 | off | +0.00 | off | +0.00 |
| 2021 | off | +0.00 | off | +0.00 | off | +0.00 | off | +0.00 |
| 2022 | off | +0.00 | off | +0.00 | off | +0.00 | off | +0.00 |
| 2023 | off | +0.00 | off | +0.00 | off | +0.00 | off | +0.00 |
| 2024 | off | +0.00 | n0 2592, half-life 2, discount 1 | +0.00 | n0 2592, half-life 2, discount 0 | +0.02 | off | +0.02 |
| 2025 | off | +0.00 | n0 1296, half-life 4, discount 1 | +0.06 | n0 1296, half-life 2, discount 0 | +0.06 | off | +0.06 |
| 2026 | off | +0.06 | n0 1296, half-life 4, discount 1 | +0.11 | n0 1296, half-life 4, discount 1 | +0.11 | off | +0.11 |

**2a training gain by shrinkage n0** (x1e-4 Brier vs off; no decay, no breaks)

| Fold | n0 2592 | n0 1296 | n0 648 | n0 324 | n0 162 | n0 81 |
| --- | --- | --- | --- | --- | --- | --- |
| 2018 | -0.03 | -0.15 | -0.48 | -1.16 | -2.15 | -3.18 |
| 2019 | -0.17 | -0.37 | -0.76 | -1.41 | -2.24 | -3.04 |
| 2021 | -0.04 | -0.14 | -0.38 | -0.83 | -1.45 | -2.04 |
| 2022 | -0.07 | -0.19 | -0.46 | -0.91 | -1.49 | -2.04 |
| 2023 | -0.05 | -0.16 | -0.40 | -0.82 | -1.35 | -1.85 |
| 2024 | -0.05 | -0.17 | -0.41 | -0.83 | -1.35 | -1.84 |
| 2025 | +0.00 | -0.07 | -0.28 | -0.64 | -1.11 | -1.54 |
| 2026 | +0.06 | +0.02 | -0.14 | -0.46 | -0.87 | -1.26 |

The n0 curve shows how weak the signal is. In every fold before 2025, any
park term at all made training Brier worse. The more weight it was given
(smaller n0), the worse it got. Only the 2025 and 2026 folds show a gain
under 0.1 x1e-4, at the weakest setting.

**Combination per fold**

| Fold | Test 1 from | K_base | a | tau | Park | In-season n0 | gain |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2018 | t1 | 3 | 0 | - | off | off | +0.00 |
| 2019 | t1 | 4 | 0 | - | off | off | +0.00 |
| 2021 | t1 | 4 | 0 | - | off | off | +0.00 |
| 2022 | t1 | 4 | 0 | - | off | off | +0.00 |
| 2023 | t1 | 4 | 0 | - | off | off | +0.00 |
| 2024 | t1 | 4 | 0 | - | n0 2592, half-life 2, discount 0 | off | +0.02 |
| 2025 | t1 | 4 | 0 | - | n0 1296, half-life 2, discount 0 | off | +0.06 |
| 2026 | t1 | 4 | 0 | - | n0 1296, half-life 4, discount 1 | off | +0.11 |

### Park keys and the API venue mapping

- **2012-2021:** the key is the Retrosheet site ID of the game.
- **2022 on:** the schedule API gives a `venue_id`. Each venue is mapped to
  a Retrosheet site by joining the 2022-2025 games both sources cover on
  date, home team and away team. In those seasons, 40 API venues map 1:1 to
  sites, and only one game did not match.
- **New venue:** the one venue first seen in 2026 (venue 5355, six Athletics
  home games) gets its own key `API_5355`. It stays at the league value
  because it has no history.
- **Names:** park names are Retrosheet's (for example Miller Park and Safeco
  Field for what are now American Family Field and T-Mobile Park). The key,
  not the name, carries the history. A rename is not a break.

**Park keys** (Retrosheet site; API venues mapped by joining 2022-2025 games on date, home and away team)

| Key | Park | Seasons | Regular-season games | API venue id(s) |
| --- | --- | --- | --- | --- |
| ANA01 | Angel Stadium of Anaheim | 2012-2026 | 1164 | 1 |
| API_5355 | API_5355 | 2026-2026 | 6 | - |
| ARL02 | Rangers Ballpark in Arlington | 2012-2019 | 648 | - |
| ARL03 | Globe Life Field in Arlington | 2020-2026 | 516 | 5325 |
| ATL02 | Turner Field | 2012-2016 | 404 | - |
| ATL03 | Truist Park | 2017-2026 | 758 | 4705 |
| BAL12 | Oriole Park at Camden Yards | 2012-2026 | 1163 | 2 |
| BIR01 | Rickwood Field | 2024-2024 | 1 | 3949 |
| BOS07 | Fenway Park | 2012-2026 | 1162 | 3 |
| BST01 | Bristol Motor Speedway | 2025-2025 | 1 | 6130 |
| BUF05 | Sahlen Field | 2020-2021 | 49 | - |
| CHI11 | Wrigley Field | 2012-2026 | 1165 | 17 |
| CHI12 | Guaranteed Rate Field;U.S. Cellular Field | 2012-2026 | 1162 | 4 |
| CIN09 | Great American Ballpark | 2012-2026 | 1158 | 2602 |
| CLE08 | Progressive Field | 2012-2026 | 1161 | 5 |
| DEN02 | Coors Field | 2012-2026 | 1162 | 19 |
| DET05 | Comerica Park | 2012-2026 | 1160 | 2394 |
| DUN01 | TD Ballpark | 2021-2021 | 21 | - |
| DYE01 | Field of Dreams | 2021-2026 | 3 | 5445 |
| FTB01 | Fort Bragg Field | 2016-2016 | 1 | - |
| HOU03 | Minute Maid Park | 2012-2026 | 1159 | 2392 |
| KAN06 | Kauffman Stadium | 2012-2026 | 1163 | 7 |
| LON01 | London Stadium | 2019-2024 | 6 | 5381 |
| LOS03 | Dodger Stadium | 2012-2026 | 1163 | 22 |
| MEX02 | Estadio Alfredo Harp Helu | 2023-2026 | 6 | 5340 |
| MIA02 | Marlins Park | 2012-2026 | 1156 | 4169 |
| MIL06 | Miller Park | 2012-2026 | 1165 | 32 |
| MIN04 | Target Field | 2012-2026 | 1162 | 3312 |
| MNT01 | Estadio Monterrey | 2018-2019 | 7 | - |
| NYC20 | Citi Field | 2012-2026 | 1164 | 3289 |
| NYC21 | Yankee Stadium II | 2012-2026 | 1164 | 3313 |
| OAK01 | Oakland-Alameda County Coliseum | 2012-2024 | 999 | 10 |
| OMA01 | TD Ameritrade Park | 2019-2019 | 1 | - |
| PHI13 | Citizens Bank Park | 2012-2026 | 1164 | 2681 |
| PHO01 | Chase Field | 2012-2026 | 1160 | 15 |
| PIT08 | PNC Park | 2012-2026 | 1163 | 31 |
| SAC01 | Sutter Health Park | 2025-2026 | 156 | 2529 |
| SAN02 | Petco Park | 2012-2026 | 1160 | 2680 |
| SEA03 | Safeco Field | 2012-2026 | 1158 | 680 |
| SEO01 | Gocheok Sky Dome | 2024-2024 | 2 | 5150 |
| SFO03 | Oracle Park | 2012-2026 | 1168 | 2395 |
| SJU01 | Estadio Hiram Bithorn | 2018-2018 | 2 | - |
| STL10 | Busch Stadium III | 2012-2026 | 1158 | 2889 |
| STP01 | Tropicana Field | 2012-2026 | 1086 | 12 |
| SYD01 | Sydney Cricket Ground | 2014-2014 | 2 | - |
| TAM02 | George M. Steinbrenner Field | 2025-2025 | 81 | 2523 |
| TOK01 | Tokyo Dome | 2012-2025 | 6 | 2397 |
| TOR02 | Rogers Centre | 2012-2026 | 1089 | 14 |
| WAS11 | Nationals Park | 2012-2026 | 1166 | 3309 |
| WIL02 | BB&T Ballpark at Bowman Field | 2017-2026 | 9 | 2735 |

### Park-change list (the only new input)

A new park key is always a break (for example Globe Life Field in 2020, Truist
Park in 2017, and Sutter Health Park and Steinbrenner Field in 2025). The list
below adds sourced fence and wall changes inside a park key. Two candidates were
left out:

- **Petco Park 2015:** a smaller right-center change, with no clean primary
  source found.
- **Citi Field 2012:** the change happened before the data starts, so it
  cannot act as a break.

**Park-change list** (breaks; each with a public source)

| Key | From season | Change | Source |
| --- | --- | --- | --- |
| SAN02 | 2013 | Right and right-center wall in about 11 ft and lowered; left-center 402 to 390 ft | https://mlb.com/news/padres-announce-changes-to-petco-park-dimensions-for-2013/c-39981076 |
| SEA03 | 2013 | Fences in 4 to 17 ft, left-center alley 390 to 378 ft, center 405 to 401 ft | https://www.mlb.com/news/new-dimensions-make-safeco-more-hitter-friendly/c-39364000 |
| NYC20 | 2015 | Right and right-center fences moved in (second change since 2009) | https://www.mlb.com/news/mets-move-in-portions-of-fence-in-right-and-right-centerfield-areas/c-101806554 |
| MIA02 | 2016 | Center 418 to 407 ft, walls lowered | https://ballparkdigest.com/2015/12/11/marlins-to-move-in-fences-for-2016/ |
| HOU03 | 2017 | Tal's Hill removed, center field 436 to 409 ft | https://www.mlb.com/news/astros-removing-tals-hill-at-minute-maid-park/c-205642648 |
| MIA02 | 2020 | Center 407 to 400 ft, right-center 399 to 387 ft, synthetic turf | https://www.mlb.com/news/marlins-unveil-major-changes-for-ballpark |
| SFO03 | 2020 | Bullpens moved beyond the wall; Triples Alley 421 to 415 ft, center 399 to 391 ft | https://ballparkdigest.com/2019/12/13/giants-unveil-2020-oracle-park-dimensions/ |
| BAL12 | 2022 | Left-field wall back about 26.5 ft and raised to 13 ft | https://www.mlb.com/news/orioles-push-back-camden-yards-left-field-fence |
| TOR02 | 2023 | Outfield walls moved in and raised, asymmetric alleys | https://www.mlb.com/news/rogers-centre-s-new-outfield-dimensions-announced |
| DET05 | 2023 | Center 422 to 412 ft, walls lowered | https://www.mlb.com/tigers/news/tigers-changing-outfield-dimensions-at-comerica-park |
| BAL12 | 2025 | Left-field wall brought partly back in and lowered | https://mlb.com/news/orioles-camden-yards-left-field-wall-modifications |
| KAN06 | 2026 | Fences in about 9 to 10 ft in the corners and gaps, walls lowered | https://www.mlb.com/press-release/royals-announce-new-dimensions-for-kauffman-stadium |

## Results

### Brier and log loss

**Pooled regular** (n = 19435 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs baseline | vs Test A | vs production |
| --- | --- | --- | --- | --- | --- |
| Production | 0.24324 | 0.67939 | +20.5 [+15.0, +26.0] | +16.2 [+11.7, +20.7] | - |
| Test A | 0.24161 | 0.67607 | +4.2 [+1.5, +7.1] | - | -16.2 [-20.7, -11.7] |
| Baseline (Test A + step 2) | 0.24119 | 0.67521 | - | -4.2 [-7.1, -1.5] | -20.5 [-26.0, -15.0] |
| 1 decaying K | 0.24119 | 0.67521 | +0.0 [+0.0, +0.0] | -4.2 [-7.1, -1.5] | -20.5 [-26.0, -15.0] |
| 1v decaying K, scaled by regression | 0.24119 | 0.67521 | +0.0 [+0.0, +0.0] | -4.2 [-7.1, -1.5] | -20.5 [-26.0, -15.0] |
| 2a park, pooled | 0.24119 | 0.67521 | +0.0 [-0.2, +0.2] | -4.2 [-7.0, -1.5] | -20.5 [-26.0, -14.9] |
| 2b park, half-life | 0.24118 | 0.67520 | -0.0 [-0.3, +0.2] | -4.3 [-7.2, -1.5] | -20.5 [-26.0, -15.0] |
| 2c park, half-life + breaks | 0.24119 | 0.67521 | +0.0 [-0.2, +0.2] | -4.2 [-7.1, -1.4] | -20.5 [-26.0, -15.0] |
| 2d 2c + in-season | 0.24119 | 0.67521 | +0.0 [-0.2, +0.2] | -4.2 [-7.1, -1.4] | -20.5 [-26.0, -15.0] |
| Combination 1 + 2 | 0.24119 | 0.67521 | +0.0 [-0.2, +0.2] | -4.2 [-7.1, -1.4] | -20.5 [-26.0, -15.0] |
| (1 forced on) | 0.24121 | 0.67525 | +0.2 [-0.2, +0.6] | -4.0 [-6.9, -1.3] | -20.3 [-26.0, -14.8] |
| (2c forced on) | 0.24120 | 0.67522 | +0.1 [-0.3, +0.4] | -4.2 [-7.1, -1.3] | -20.4 [-26.0, -14.9] |

**Pooled mar_may** (n = 6680 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs baseline | vs Test A | vs production |
| --- | --- | --- | --- | --- | --- |
| Production | 0.24698 | 0.68705 | +40.4 [+27.4, +53.2] | +34.9 [+24.2, +44.9] | - |
| Test A | 0.24350 | 0.67997 | +5.5 [-0.1, +11.2] | - | -34.9 [-44.9, -24.2] |
| Baseline (Test A + step 2) | 0.24294 | 0.67884 | - | -5.5 [-11.2, +0.1] | -40.4 [-53.2, -27.4] |
| 1 decaying K | 0.24294 | 0.67884 | +0.0 [+0.0, +0.0] | -5.5 [-11.2, +0.1] | -40.4 [-53.2, -27.4] |
| 1v decaying K, scaled by regression | 0.24294 | 0.67884 | +0.0 [+0.0, +0.0] | -5.5 [-11.2, +0.1] | -40.4 [-53.2, -27.4] |
| 2a park, pooled | 0.24294 | 0.67884 | +0.0 [-0.4, +0.4] | -5.5 [-11.1, +0.2] | -40.4 [-53.3, -27.5] |
| 2b park, half-life | 0.24294 | 0.67883 | -0.1 [-0.5, +0.4] | -5.6 [-11.2, +0.1] | -40.4 [-53.4, -27.4] |
| 2c park, half-life + breaks | 0.24294 | 0.67883 | -0.0 [-0.5, +0.4] | -5.5 [-11.1, +0.2] | -40.4 [-53.4, -27.4] |
| 2d 2c + in-season | 0.24294 | 0.67883 | -0.0 [-0.5, +0.4] | -5.5 [-11.1, +0.2] | -40.4 [-53.4, -27.4] |
| Combination 1 + 2 | 0.24294 | 0.67883 | -0.0 [-0.5, +0.4] | -5.5 [-11.1, +0.2] | -40.4 [-53.4, -27.4] |
| (1 forced on) | 0.24299 | 0.67894 | +0.5 [-0.5, +1.4] | -5.0 [-10.8, +0.6] | -39.9 [-53.0, -26.8] |
| (2c forced on) | 0.24294 | 0.67883 | -0.0 [-0.7, +0.6] | -5.6 [-11.3, +0.2] | -40.4 [-53.2, -27.2] |

**Pooled jun_on** (n = 12755 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs baseline | vs Test A | vs production |
| --- | --- | --- | --- | --- | --- |
| Production | 0.24127 | 0.67538 | +10.0 [+5.0, +15.1] | +6.5 [+2.5, +10.4] | - |
| Test A | 0.24062 | 0.67403 | +3.5 [+0.3, +6.8] | - | -6.5 [-10.4, -2.5] |
| Baseline (Test A + step 2) | 0.24027 | 0.67331 | - | -3.5 [-6.8, -0.3] | -10.0 [-15.1, -5.0] |
| 1 decaying K | 0.24027 | 0.67331 | +0.0 [+0.0, +0.0] | -3.5 [-6.8, -0.3] | -10.0 [-15.1, -5.0] |
| 1v decaying K, scaled by regression | 0.24027 | 0.67331 | +0.0 [+0.0, +0.0] | -3.5 [-6.8, -0.3] | -10.0 [-15.1, -5.0] |
| 2a park, pooled | 0.24027 | 0.67331 | -0.0 [-0.3, +0.2] | -3.5 [-6.9, -0.3] | -10.0 [-15.1, -5.0] |
| 2b park, half-life | 0.24027 | 0.67330 | -0.0 [-0.3, +0.3] | -3.6 [-6.9, -0.4] | -10.1 [-15.1, -5.1] |
| 2c park, half-life + breaks | 0.24027 | 0.67331 | +0.0 [-0.3, +0.3] | -3.5 [-6.8, -0.3] | -10.0 [-15.1, -5.0] |
| 2d 2c + in-season | 0.24027 | 0.67331 | +0.0 [-0.3, +0.3] | -3.5 [-6.8, -0.3] | -10.0 [-15.1, -5.0] |
| Combination 1 + 2 | 0.24027 | 0.67331 | +0.0 [-0.3, +0.3] | -3.5 [-6.8, -0.3] | -10.0 [-15.1, -5.0] |
| (1 forced on) | 0.24027 | 0.67332 | +0.0 [-0.3, +0.4] | -3.5 [-6.9, -0.3] | -10.0 [-15.2, -5.0] |
| (2c forced on) | 0.24028 | 0.67333 | +0.1 [-0.3, +0.5] | -3.4 [-6.7, -0.2] | -9.9 [-15.0, -4.9] |

### Per season

**Per season, regular, difference vs baseline** (x1e-4 Brier, 95% interval)

| Season | 1 decaying K | 1v decaying K, scaled by regression | 2a park, pooled |
| --- | --- | --- | --- |
| 2018 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2019 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2021 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2022 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2023 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2024 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2025 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | -0.6 [-1.7, +0.6] |
| 2026 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.6 [-0.7, +1.8] |
| pooled | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [-0.2, +0.2] |

**Per season, regular, difference vs baseline** (x1e-4 Brier, 95% interval)

| Season | 2b park, half-life | 2c park, half-life + breaks | 2d 2c + in-season | Combination 1 + 2 |
| --- | --- | --- | --- | --- |
| 2018 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2019 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2021 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2022 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2023 | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] |
| 2024 | -0.4 [-1.0, +0.2] | -0.3 [-0.9, +0.3] | -0.3 [-0.9, +0.3] | -0.3 [-0.9, +0.3] |
| 2025 | -0.6 [-1.9, +0.7] | -0.3 [-1.4, +0.8] | -0.3 [-1.4, +0.8] | -0.3 [-1.4, +0.8] |
| 2026 | +0.7 [-0.7, +2.1] | +0.7 [-0.7, +2.1] | +0.7 [-0.7, +2.1] | +0.7 [-0.7, +2.1] |
| pooled | -0.0 [-0.3, +0.2] | +0.0 [-0.2, +0.2] | +0.0 [-0.2, +0.2] | +0.0 [-0.2, +0.2] |

**Per season, regular, difference vs baseline** (x1e-4 Brier, 95% interval)

| Season | (1 forced on) | (2c forced on) |
| --- | --- | --- |
| 2018 | -0.5 [-1.5, +0.5] | +0.8 [-0.2, +1.8] |
| 2019 | +0.4 [-1.1, +1.9] | -0.1 [-0.7, +0.4] |
| 2021 | +0.6 [-0.4, +1.7] | +0.2 [-0.8, +1.2] |
| 2022 | -0.1 [-1.0, +0.7] | -0.2 [-1.2, +0.8] |
| 2023 | +0.3 [-0.8, +1.5] | -0.1 [-0.8, +0.6] |
| 2024 | -0.1 [-1.5, +1.4] | -0.3 [-0.9, +0.3] |
| 2025 | +0.5 [-0.7, +1.6] | -0.3 [-1.4, +0.8] |
| 2026 | +0.5 [-0.5, +1.5] | +0.7 [-0.7, +2.1] |
| pooled | +0.2 [-0.2, +0.6] | +0.1 [-0.3, +0.4] |

### Calibration

**Calibration, pooled regular** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs baseline | RES vs baseline |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | +0.020 [-0.009, +0.046] | 1.06 [0.97, 1.16] | 1.9 | 56.5 | 0.0120 | +0.5 | -21.6 |
| Test A | +0.029 [-0.001, +0.057] | 0.98 [0.90, 1.05] | 2.5 | 74.6 | 0.0137 | +1.2 | -3.5 |
| Baseline (Test A + step 2) | -0.009 [-0.040, +0.021] | 1.02 [0.94, 1.10] | 1.4 | 78.1 | 0.0094 | +0.0 | +0.0 |
| 1 decaying K | -0.009 [-0.039, +0.017] | 1.02 [0.94, 1.10] | 1.4 | 78.1 | 0.0094 | +0.0 | +0.0 |
| 1v decaying K, scaled by regression | -0.009 [-0.039, +0.020] | 1.02 [0.94, 1.11] | 1.4 | 78.1 | 0.0094 | +0.0 | +0.0 |
| 2a park, pooled | -0.010 [-0.039, +0.020] | 1.02 [0.93, 1.10] | 1.4 | 77.9 | 0.0092 | +0.0 | -0.2 |
| 2b park, half-life | -0.009 [-0.039, +0.020] | 1.02 [0.94, 1.11] | 1.1 | 77.8 | 0.0088 | -0.2 | -0.3 |
| 2c park, half-life + breaks | -0.009 [-0.040, +0.021] | 1.02 [0.94, 1.10] | 1.2 | 78.1 | 0.0093 | -0.1 | +0.0 |
| 2d 2c + in-season | -0.009 [-0.041, +0.018] | 1.02 [0.93, 1.10] | 1.2 | 78.1 | 0.0093 | -0.1 | +0.0 |
| Combination 1 + 2 | -0.009 [-0.040, +0.022] | 1.02 [0.93, 1.10] | 1.2 | 78.1 | 0.0093 | -0.1 | +0.0 |
| (1 forced on) | -0.007 [-0.042, +0.022] | 1.01 [0.92, 1.08] | 0.8 | 77.1 | 0.0076 | -0.6 | -1.0 |
| (2c forced on) | -0.010 [-0.040, +0.019] | 1.02 [0.94, 1.11] | 0.8 | 77.0 | 0.0079 | -0.6 | -1.0 |

**Calibration, pooled mar_may** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs baseline | RES vs baseline |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | -0.003 [-0.067, +0.048] | 1.18 [0.90, 1.49] | 2.6 | 22.3 | 0.0136 | -0.7 | -40.7 |
| Test A | +0.001 [-0.048, +0.050] | 1.13 [0.96, 1.31] | 2.5 | 57.4 | 0.0133 | -0.9 | -5.6 |
| Baseline (Test A + step 2) | -0.029 [-0.080, +0.019] | 1.09 [0.92, 1.27] | 3.3 | 63.0 | 0.0139 | +0.0 | +0.0 |
| 1 decaying K | -0.029 [-0.079, +0.025] | 1.09 [0.90, 1.26] | 3.3 | 63.0 | 0.0139 | +0.0 | +0.0 |
| 1v decaying K, scaled by regression | -0.029 [-0.079, +0.025] | 1.09 [0.91, 1.25] | 3.3 | 63.0 | 0.0139 | +0.0 | +0.0 |
| 2a park, pooled | -0.030 [-0.088, +0.022] | 1.08 [0.94, 1.26] | 3.0 | 63.1 | 0.0123 | -0.3 | +0.1 |
| 2b park, half-life | -0.029 [-0.081, +0.022] | 1.08 [0.92, 1.25] | 3.3 | 64.7 | 0.0136 | -0.0 | +1.7 |
| 2c park, half-life + breaks | -0.029 [-0.080, +0.028] | 1.08 [0.92, 1.24] | 3.3 | 64.2 | 0.0142 | +0.0 | +1.2 |
| 2d 2c + in-season | -0.029 [-0.081, +0.028] | 1.08 [0.89, 1.25] | 3.3 | 64.2 | 0.0142 | +0.0 | +1.2 |
| Combination 1 + 2 | -0.029 [-0.081, +0.020] | 1.08 [0.92, 1.25] | 3.3 | 64.2 | 0.0142 | +0.0 | +1.2 |
| (1 forced on) | -0.026 [-0.077, +0.031] | 1.06 [0.89, 1.23] | 2.3 | 61.9 | 0.0128 | -1.0 | -1.1 |
| (2c forced on) | -0.029 [-0.076, +0.021] | 1.08 [0.91, 1.24] | 4.0 | 66.5 | 0.0151 | +0.7 | +3.5 |

**Calibration, pooled jun_on** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs baseline | RES vs baseline |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | +0.027 [-0.008, +0.065] | 1.04 [0.94, 1.15] | 2.2 | 76.5 | 0.0122 | +1.2 | -9.8 |
| Test A | +0.039 [+0.005, +0.077] | 0.94 [0.85, 1.03] | 2.9 | 82.4 | 0.0154 | +1.9 | -3.9 |
| Baseline (Test A + step 2) | -0.000 [-0.044, +0.038] | 1.00 [0.91, 1.09] | 1.1 | 86.3 | 0.0090 | +0.0 | +0.0 |
| 1 decaying K | -0.000 [-0.036, +0.039] | 1.00 [0.90, 1.09] | 1.1 | 86.3 | 0.0090 | +0.0 | +0.0 |
| 1v decaying K, scaled by regression | -0.000 [-0.039, +0.033] | 1.00 [0.91, 1.09] | 1.1 | 86.3 | 0.0090 | +0.0 | +0.0 |
| 2a park, pooled | -0.001 [-0.035, +0.037] | 1.00 [0.90, 1.09] | 1.3 | 86.8 | 0.0091 | +0.2 | +0.5 |
| 2b park, half-life | -0.000 [-0.040, +0.040] | 1.00 [0.90, 1.10] | 1.3 | 86.2 | 0.0094 | +0.2 | -0.1 |
| 2c park, half-life + breaks | -0.000 [-0.039, +0.039] | 1.00 [0.91, 1.09] | 1.2 | 86.4 | 0.0090 | +0.2 | +0.1 |
| 2d 2c + in-season | -0.000 [-0.040, +0.034] | 1.00 [0.91, 1.10] | 1.2 | 86.4 | 0.0090 | +0.2 | +0.1 |
| Combination 1 + 2 | -0.000 [-0.037, +0.035] | 1.00 [0.91, 1.09] | 1.2 | 86.4 | 0.0090 | +0.2 | +0.1 |
| (1 forced on) | +0.001 [-0.038, +0.040] | 0.99 [0.89, 1.08] | 1.4 | 86.6 | 0.0103 | +0.4 | +0.3 |
| (2c forced on) | -0.001 [-0.034, +0.036] | 1.00 [0.91, 1.09] | 1.1 | 85.7 | 0.0085 | +0.0 | -0.6 |

**Calibration per season, regular season** (intercept / slope)

| Season | Test A | Baseline (Test A + step 2) | 1 decaying K | 1v decaying K, scaled by regression | 2a park, pooled | 2b park, half-life | 2c park, half-life + breaks | 2d 2c + in-season | Combination 1 + 2 | (1 forced on) | (2c forced on) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2018 | +0.005 / 1.11 | -0.086 / 1.27 | -0.086 / 1.27 | -0.086 / 1.27 | -0.086 / 1.27 | -0.086 / 1.27 | -0.086 / 1.27 | -0.086 / 1.27 | -0.086 / 1.27 | -0.083 / 1.25 | -0.082 / 1.26 |
| 2019 | +0.019 / 1.06 | -0.010 / 1.04 | -0.010 / 1.04 | -0.010 / 1.04 | -0.010 / 1.04 | -0.010 / 1.04 | -0.010 / 1.04 | -0.010 / 1.04 | -0.010 / 1.04 | -0.008 / 1.03 | -0.010 / 1.04 |
| 2021 | +0.062 / 1.01 | +0.021 / 1.09 | +0.021 / 1.09 | +0.021 / 1.09 | +0.021 / 1.09 | +0.021 / 1.09 | +0.021 / 1.09 | +0.021 / 1.09 | +0.021 / 1.09 | +0.023 / 1.08 | +0.020 / 1.09 |
| 2022 | +0.037 / 1.00 | +0.003 / 1.04 | +0.003 / 1.04 | +0.003 / 1.04 | +0.003 / 1.04 | +0.003 / 1.04 | +0.003 / 1.04 | +0.003 / 1.04 | +0.003 / 1.04 | +0.004 / 1.03 | -0.000 / 1.04 |
| 2023 | +0.006 / 0.84 | -0.023 / 0.87 | -0.023 / 0.87 | -0.023 / 0.87 | -0.023 / 0.87 | -0.023 / 0.87 | -0.023 / 0.87 | -0.023 / 0.87 | -0.023 / 0.87 | -0.022 / 0.86 | -0.025 / 0.87 |
| 2024 | -0.006 / 0.95 | -0.035 / 0.96 | -0.035 / 0.96 | -0.035 / 0.96 | -0.035 / 0.96 | -0.034 / 0.96 | -0.035 / 0.96 | -0.035 / 0.96 | -0.035 / 0.96 | -0.032 / 0.94 | -0.035 / 0.96 |
| 2025 | +0.092 / 0.84 | +0.056 / 0.92 | +0.056 / 0.92 | +0.056 / 0.92 | +0.055 / 0.92 | +0.057 / 0.92 | +0.057 / 0.92 | +0.057 / 0.92 | +0.057 / 0.92 | +0.057 / 0.91 | +0.057 / 0.92 |
| 2026 | +0.019 / 0.97 | -0.013 / 1.00 | -0.013 / 1.00 | -0.013 / 1.00 | -0.014 / 0.99 | -0.013 / 0.99 | -0.013 / 0.99 | -0.013 / 0.99 | -0.013 / 0.99 | -0.011 / 0.99 | -0.013 / 0.99 |

### Postseason (reported separately; too few games to judge)

**Pooled postseason** (n = 318 games; differences x1e-4 Brier, 95% paired bootstrap interval)

| Model | Brier | Log loss | vs baseline | vs Test A | vs production |
| --- | --- | --- | --- | --- | --- |
| Production | 0.24824 | 0.68967 | -15.6 [-32.9, -1.0] | -11.9 [-27.1, +2.3] | - |
| Test A | 0.24943 | 0.69215 | -3.6 [-14.4, +6.8] | - | +11.9 [-2.3, +27.1] |
| Baseline (Test A + step 2) | 0.24979 | 0.69286 | - | +3.6 [-6.8, +14.4] | +15.6 [+1.0, +32.9] |
| 1 decaying K | 0.24979 | 0.69286 | +0.0 [+0.0, +0.0] | +3.6 [-6.8, +14.4] | +15.6 [+1.0, +32.9] |
| 1v decaying K, scaled by regression | 0.24979 | 0.69286 | +0.0 [+0.0, +0.0] | +3.6 [-6.8, +14.4] | +15.6 [+1.0, +32.9] |
| 2a park, pooled | 0.24973 | 0.69274 | -0.6 [-2.9, +1.6] | +3.0 [-7.9, +14.5] | +15.0 [-0.3, +33.0] |
| 2b park, half-life | 0.24970 | 0.69267 | -0.9 [-3.1, +1.2] | +2.7 [-8.4, +14.0] | +14.6 [-0.6, +32.5] |
| 2c park, half-life + breaks | 0.24971 | 0.69269 | -0.8 [-2.7, +1.0] | +2.8 [-8.3, +14.1] | +14.8 [-0.1, +32.5] |
| 2d 2c + in-season | 0.24971 | 0.69269 | -0.8 [-2.7, +1.0] | +2.8 [-8.3, +14.1] | +14.8 [-0.1, +32.5] |
| Combination 1 + 2 | 0.24971 | 0.69269 | -0.8 [-2.7, +1.0] | +2.8 [-8.3, +14.1] | +14.8 [-0.1, +32.5] |
| (1 forced on) | 0.24977 | 0.69281 | -0.2 [-1.9, +1.6] | +3.4 [-7.1, +14.1] | +15.3 [+0.1, +33.0] |
| (2c forced on) | 0.24959 | 0.69244 | -2.0 [-4.6, +0.5] | +1.6 [-10.1, +13.4] | +13.5 [-1.9, +32.0] |

**Calibration, pooled postseason** (intercept and slope from logit(y) ~ logit(p); 95% bootstrap intervals; REL and RES x1e-4)

| Model | Intercept | Slope | REL | RES | ECE | REL vs baseline | RES vs baseline |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Production | -0.017 [-0.293, +0.230] | 0.84 [-0.39, 2.19] | 92.1 | 118.2 | 0.0879 | -37.8 | -25.7 |
| Test A | +0.014 [-0.229, +0.297] | 0.54 [-0.44, 1.57] | 85.0 | 106.2 | 0.0796 | -44.8 | -37.8 |
| Baseline (Test A + step 2) | +0.001 [-0.268, +0.253] | 0.51 [-0.52, 1.70] | 129.8 | 143.9 | 0.0906 | +0.0 | +0.0 |
| 1 decaying K | +0.001 [-0.310, +0.248] | 0.51 [-0.44, 1.76] | 129.8 | 143.9 | 0.0906 | +0.0 | +0.0 |
| 1v decaying K, scaled by regression | +0.001 [-0.285, +0.252] | 0.51 [-0.48, 1.61] | 129.8 | 143.9 | 0.0906 | +0.0 | +0.0 |
| 2a park, pooled | -0.003 [-0.271, +0.275] | 0.53 [-0.42, 1.68] | 150.0 | 169.0 | 0.0996 | +20.1 | +25.0 |
| 2b park, half-life | -0.004 [-0.277, +0.291] | 0.54 [-0.56, 1.79] | 155.1 | 174.6 | 0.1027 | +25.2 | +30.6 |
| 2c park, half-life + breaks | -0.003 [-0.251, +0.259] | 0.53 [-0.51, 1.72] | 150.5 | 170.8 | 0.0997 | +20.7 | +26.8 |
| 2d 2c + in-season | -0.003 [-0.279, +0.253] | 0.53 [-0.43, 1.62] | 150.5 | 170.8 | 0.0997 | +20.7 | +26.8 |
| Combination 1 + 2 | -0.003 [-0.296, +0.272] | 0.53 [-0.47, 1.74] | 150.5 | 170.8 | 0.0997 | +20.7 | +26.8 |
| (1 forced on) | +0.000 [-0.276, +0.241] | 0.52 [-0.35, 1.58] | 123.0 | 142.6 | 0.0863 | -6.9 | -1.4 |
| (2c forced on) | -0.008 [-0.289, +0.249] | 0.56 [-0.38, 1.63] | 115.2 | 134.0 | 0.0850 | -14.6 | -9.9 |

### Ship rule

**Ship rule** (pooled regular-season 95% interval entirely below 0 AND no test season worse by more than 1e-4)

| Candidate | Pooled vs baseline | Worst season | Seasons worse by > 1e-4 | Passes vs baseline | Pooled vs Test A | Passes vs Test A | Pooled vs production | Passes vs production |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Baseline (Test A + step 2) | - | - | - | - | -4.2 [-7.1, -1.5] | yes | -20.5 [-26.0, -15.0] | yes |
| 1 decaying K | +0.0 [+0.0, +0.0] | 2018 +0.0 | none | no | -4.2 [-7.1, -1.5] | yes | -20.5 [-26.0, -15.0] | yes |
| 1v decaying K, scaled by regression | +0.0 [+0.0, +0.0] | 2018 +0.0 | none | no | -4.2 [-7.1, -1.5] | yes | -20.5 [-26.0, -15.0] | yes |
| 2a park, pooled | +0.0 [-0.2, +0.2] | 2026 +0.6 | none | no | -4.2 [-7.0, -1.5] | yes | -20.5 [-26.0, -14.9] | yes |
| 2b park, half-life | -0.0 [-0.3, +0.2] | 2026 +0.7 | none | no | -4.3 [-7.2, -1.5] | yes | -20.5 [-26.0, -15.0] | yes |
| 2c park, half-life + breaks | +0.0 [-0.2, +0.2] | 2026 +0.7 | none | no | -4.2 [-7.1, -1.4] | yes | -20.5 [-26.0, -15.0] | yes |
| 2d 2c + in-season | +0.0 [-0.2, +0.2] | 2026 +0.7 | none | no | -4.2 [-7.1, -1.4] | yes | -20.5 [-26.0, -15.0] | yes |
| Combination 1 + 2 | +0.0 [-0.2, +0.2] | 2026 +0.7 | none | no | -4.2 [-7.1, -1.4] | yes | -20.5 [-26.0, -15.0] | yes |
| (1 forced on) | +0.2 [-0.2, +0.6] | 2021 +0.6 | none | no | -4.0 [-6.9, -1.3] | yes | -20.3 [-26.0, -14.8] | yes |
| (2c forced on) | +0.1 [-0.3, +0.4] | 2018 +0.8 | none | no | -4.2 [-7.1, -1.3] | no | -20.4 [-26.0, -14.9] | yes |

Why "(2c forced on)" fails against Test A even though its pooled interval
lies below 0: in 2018 it is 1.6e-4 worse than Test A, beyond the 1e-4
tolerance.

## Do ballparks differ in home advantage?

**Park deviations used for 2026** (settings: n0 1296, half-life 4, discount 1; Elo points, 95% interval; raw = unshrunk; Holm-adjusted p for raw != 0)

| Key | Park | Games | Shrunk dev | 95% interval | Raw | Raw 95% interval | p (raw) | Holm p |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| PHI13 | Citizens Bank Park | 1051 | +8.5 | [-7.9, +25.0] | +35.2 | [+1.8, +68.7] | 0.0389 | 1.000 |
| LOS03 | Dodger Stadium | 1052 | +6.4 | [-10.2, +22.9] | +27.2 | [-7.1, +61.4] | 0.1198 | 1.000 |
| DEN02 | Coors Field | 1051 | +3.9 | [-12.5, +20.4] | +16.4 | [-17.2, +50.0] | 0.3395 | 1.000 |
| NYC20 | Citi Field | 1054 | +3.3 | [-13.1, +19.8] | +13.7 | [-19.7, +47.0] | 0.4226 | 1.000 |
| TOR02 | Rogers Centre | 1008 | +2.8 | [-13.7, +19.4] | +12.1 | [-22.1, +46.4] | 0.4864 | 1.000 |
| NYC21 | Yankee Stadium II | 1053 | +2.9 | [-13.6, +19.4] | +12.0 | [-21.6, +45.7] | 0.4825 | 1.000 |
| STP01 | Tropicana Field | 975 | +2.4 | [-14.4, +19.3] | +11.9 | [-25.3, +49.0] | 0.5308 | 1.000 |
| MIL06 | Miller Park | 1056 | +2.8 | [-13.7, +19.3] | +11.5 | [-21.9, +45.0] | 0.4996 | 1.000 |
| ARL03 | Globe Life Field in Arlington | 405 | +2.0 | [-15.1, +19.1] | +11.2 | [-28.9, +51.3] | 0.5843 | 1.000 |
| PIT08 | PNC Park | 1050 | +2.5 | [-13.9, +19.0] | +10.3 | [-22.9, +43.6] | 0.5421 | 1.000 |
| SEA03 | Safeco Field | 1053 | +2.5 | [-14.0, +18.9] | +10.2 | [-23.1, +43.6] | 0.5467 | 1.000 |
| CLE08 | Progressive Field | 1050 | +2.1 | [-14.3, +18.6] | +8.8 | [-24.6, +42.3] | 0.6049 | 1.000 |
| CHI11 | Wrigley Field | 1051 | +1.8 | [-14.7, +18.2] | +7.2 | [-26.2, +40.7] | 0.6715 | 1.000 |
| SAN02 | Petco Park | 1047 | +1.3 | [-15.1, +17.8] | +5.5 | [-28.0, +39.0] | 0.7486 | 1.000 |
| STL10 | Busch Stadium III | 1050 | +1.3 | [-15.1, +17.8] | +5.4 | [-28.0, +38.8] | 0.7499 | 1.000 |
| ATL02 | Turner Field | 404 | +0.2 | [-18.3, +18.7] | +3.6 | [-84.6, +91.8] | 0.9359 | 1.000 |
| ARL02 | Rangers Ballpark in Arlington | 648 | -0.0 | [-18.0, +18.0] | -0.3 | [-59.6, +59.1] | 0.9931 | 1.000 |
| KAN06 | Kauffman Stadium | 1052 | -0.2 | [-16.6, +16.3] | -0.6 | [-33.9, +32.6] | 0.9701 | 1.000 |
| SFO03 | Oracle Park | 1054 | -0.5 | [-16.9, +16.0] | -2.0 | [-35.4, +31.4] | 0.9063 | 1.000 |
| HOU03 | Minute Maid Park | 1050 | -1.5 | [-18.0, +15.0] | -6.2 | [-40.1, +27.6] | 0.7176 | 1.000 |
| BOS07 | Fenway Park | 1051 | -1.6 | [-18.1, +14.9] | -6.6 | [-40.0, +26.8] | 0.6986 | 1.000 |
| BAL12 | Oriole Park at Camden Yards | 1049 | -2.0 | [-18.5, +14.4] | -8.4 | [-41.9, +25.1] | 0.6221 | 1.000 |
| PHO01 | Chase Field | 1051 | -2.2 | [-18.7, +14.2] | -9.1 | [-42.4, +24.2] | 0.5914 | 1.000 |
| MIA02 | Marlins Park | 1049 | -2.2 | [-18.7, +14.2] | -9.1 | [-42.3, +24.1] | 0.5906 | 1.000 |
| CIN09 | Great American Ballpark | 1048 | -2.3 | [-18.7, +14.2] | -9.2 | [-42.5, +24.0] | 0.5862 | 1.000 |
| OAK01 | Oakland-Alameda County Coliseum | 967 | -2.0 | [-18.9, +14.9] | -9.7 | [-46.9, +27.6] | 0.6103 | 1.000 |
| DET05 | Comerica Park | 1052 | -2.5 | [-18.9, +14.0] | -10.1 | [-43.4, +23.2] | 0.5522 | 1.000 |
| ATL03 | Truist Park | 647 | -2.2 | [-18.9, +14.6] | -10.1 | [-46.5, +26.3] | 0.5859 | 1.000 |
| MIN04 | Target Field | 1051 | -2.9 | [-19.4, +13.5] | -12.1 | [-45.4, +21.2] | 0.4768 | 1.000 |
| ANA01 | Angel Stadium of Anaheim | 1052 | -3.1 | [-19.6, +13.3] | -12.8 | [-46.0, +20.4] | 0.4493 | 1.000 |
| SAC01 | Sutter Health Park | 81 | -1.0 | [-19.4, +17.3] | -17.6 | [-93.9, +58.6] | 0.6505 | 1.000 |
| WAS11 | Nationals Park | 1052 | -6.4 | [-22.9, +10.0] | -26.4 | [-59.7, +7.0] | 0.1214 | 1.000 |
| TAM02 | George M. Steinbrenner Field | 81 | -1.5 | [-19.9, +16.8] | -26.8 | [-103.4, +49.7] | 0.4923 | 1.000 |
| CHI12 | Guaranteed Rate Field;U.S. Cellular Field | 1051 | -6.7 | [-23.2, +9.8] | -27.6 | [-61.1, +5.8] | 0.1053 | 1.000 |

- **Latest fold.** The deviations used for 2026 are all within -6.7 to +8.5
  Elo, against a league value of 20, and every 95% interval includes 0.
  Unshrunk, only Citizens Bank Park has a nominal p < 0.05 (raw +35 Elo,
  p = 0.039). After a Holm correction across the 34 parks shown, no park
  differs from the league value.

**Do parks differ beyond noise?** (DerSimonian-Laird across parks with >= 243 games before each fold)

| Fold | Parks | Q | df | p | Between-park SD (Elo) | Median park SE (Elo) |
| --- | --- | --- | --- | --- | --- | --- |
| 2018 | 30 | 30.4 | 29 | 0.392 | 3.6 | 15.9 |
| 2019 | 30 | 21.9 | 29 | 0.823 | 0.0 | 14.8 |
| 2021 | 31 | 23.7 | 30 | 0.786 | 0.0 | 13.8 |
| 2022 | 31 | 22.7 | 30 | 0.828 | 0.0 | 13.0 |
| 2023 | 31 | 23.9 | 30 | 0.776 | 0.0 | 12.4 |
| 2024 | 32 | 23.4 | 31 | 0.836 | 0.0 | 11.8 |
| 2025 | 32 | 26.2 | 31 | 0.712 | 0.0 | 11.3 |
| 2026 | 32 | 29.1 | 31 | 0.563 | 0.0 | 10.9 |

- **Heterogeneity.** If parks truly differed, Cochran's Q would exceed its
  degrees of freedom. Here Q sits close to df or below it in every fold, and
  the DerSimonian-Laird between-park SD is 0 in seven of the eight folds.
  The 2018 fold is the exception, at 3.6 Elo, which is not significant.

Split half (odd vs even seasons, 30 parks): r = 0.27 [-0.10, 0.57], p = 0.154; share of the variation that is signal: odd 0.00, even 0.00; SD of raw 13.3 vs RMS SE 15.2 Elo.

- **Split half.** A real park effect would show up in both the odd and the
  even seasons. The correlation is weak and not significant, and the
  estimated share of the variation that is signal is 0 in both halves.

**Fold-to-fold stability of the 2c deviations**

| Folds | Parks | Correlation | Mean abs change (Elo) |
| --- | --- | --- | --- |
| 2018-2019 | 31 | 0.43 | 1.8 |
| 2019-2021 | 31 | 0.69 | 1.5 |
| 2021-2022 | 30 | 0.90 | 0.8 |
| 2022-2023 | 29 | 0.69 | 1.5 |
| 2023-2024 | 29 | 0.71 | 0.9 |
| 2024-2025 | 31 | 0.86 | 1.3 |
| 2025-2026 | 31 | 0.84 | 1.5 |

- **Fold-to-fold stability.** The 2c deviations correlate well from one
  fold to the next. That is expected, because consecutive folds share
  almost all their history. It does not show that a real effect exists, as
  the heterogeneity and split-half checks show.

### Test 3

Test 3 was not run: the park differences did not pass the noise checks.

The brief makes test 3 conditional on real park differences, and none were
found.

## Look-ahead tests

`tests/testthat/test-model-upgrade-sb8e.R` has 9 tests with 28
expectations, and all pass. The tests build small synthetic seasons, change
results that a forecast must not see, and check that the forecast is
unchanged:

- every SB-8e engine option is off by default, and the engine still matches
  production;
- **decaying K:** a team's K uses only its count of games before this game.
  Changing later results leaves earlier forecasts identical, and the first
  game moves the rating by K_base * (1 + a) times the usual step;
- **park deviations** for season T ignore seasons T and later, and 2020;
- **a break** applies only from the season it took effect. For folds
  before that season, the weights and deviations match the no-break ones
  exactly. From that season on, the seasons before the break get the
  discount;
- neutral or new parks without 81 games of history keep the league value;
- **2d in-season update:** it uses only games from earlier dates. A game on
  the same date never feeds another game's offset, and each per-game offset
  is fixed before the game;
- API venues map to Retrosheet sites by date and teams, and unseen venues
  get their own key;
- the regression-scaled K multiplier has mean 1 and uses only last season;
- every park-change entry has a public source.

The related suites were re-run one at a time, and all pass: sb8d (27), sb8c
(53), carryover (14), features (10) and forecast-ledger (78).

## Caveats

- **Park residuals.** The park deviations come from the base chain's
  residuals. They are not re-estimated after the park term changes the
  ratings. With deviations this small (a few Elo once shrunk), the feedback
  is negligible.
- **Zero-sum.** The decaying K is not zero-sum early in a season. It was
  never chosen, so this has no effect on the recommendation.
- **Change list.** It covers fence and wall changes with a clean public
  source. Smaller changes (seating, scoreboards, turf) are not in it. Given
  that no park differs beyond noise even with breaks off, a longer list
  would not change the answer.
- **2026 venue 5355.** Six games at this venue stay at the league value.
- **Postseason.** It has 318 games, and the intervals are too wide to
  judge. The park terms look slightly better there (2c -0.8 [-2.7, +1.0]
  x1e-4), but that is not evidence.

## Production upkeep

None new. Nothing from SB-8e is kept. The upkeep for the standing
recommendation (Test A plus the SB-8c step 2 settings) is unchanged from the
SB-8d write-up.

- **If a park term is ever revisited**, it would need:
  - the park-key map refreshed whenever the API adds a venue;
  - the change list kept by hand with a source per entry;
  - an offseason refit of n0, half-life and discount.
- **If a decaying K is ever revisited**, it would need a games-played
  counter per team at forecast time.
