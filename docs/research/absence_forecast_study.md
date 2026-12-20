# When key players are missing: how wrong is a results-based rating, and does knowing who sat help? (NBA_analytics#569)

Skill: stat-study v1.2. Source commit: `e36d687e` (holdout outputs; rules `433a7833`, frozen model `f5500182`, holdout `e36d687e`).
Scripts: `tools/absence_forecast_study.R` (phases rules, fit, holdout), `tools/absence_forecast_rederive.R`.
Helpers: `R/absence_forecast.R` (tests: `tests/test_absence_forecast.R`). Rules fixed before any score:
`docs/research/absence_forecast_rules.md`.
Research only: nothing here changes the pipeline or the site. Everything is a **backtest**; nothing here is a ledger forecast.

Branch note: built on kailot-harris/NBA_analytics#560 (`research/q13-forecast-559`, head `edb38ab3` at the run), which
was squash-merged to `main` on 2026-12-19 (57c49838) and merged into this branch; it reuses `R/q13_forecast.R` and #559's saved forecasts. No file of that PR is changed. On 2026-12-19
#560's head `50b0eda2` was merged in; its `R/q13_forecast.R` changes only by naming the garbage-time rule
`QF_GARBAGE_RULE <- c(25, 20, 15)` as the default of `qf_team_games()` (blob `80ecfd06` as run, `cf806db3` now).

**The holdout seasons had been seen before.** 2024-25 and 2025-26 were #559/#560's holdout, scored with the same
reference forecasts earlier on 2026-12-18 (this study checks its `ref` equals those saved forecasts), and #547 had
scored the morning injury report on the same seasons (-0.0018). Both were known before this study's rules were
committed. The absence term itself had not been scored on them, but the holdout is not a fully unseen test.

**The script at the head is not byte-for-byte the one that ran** (`433a7833`, unchanged through the holdout commit
`e36d687e`). Since then: the ledger default was removed (`b2ef2b73`) and restored as it was (2026-12-19); a
file-exists `stop()` for the ledger was added; a comment was rewritten; `GARBAGE_MAIN <- c(25, 20, 15)` became
`GARBAGE_MAIN <- QF_GARBAGE_RULE` (identical values, checked in `absence_forecast_added_checks.json`). No analysis line
changed. The results JSONs record no source commit; the commit order is in the Verification section.

## Answer

**Quite wrong when one side is short-handed, and yes, knowing who sat helps.** When the home side is missing at least a fifth more
of its usual minutes than the away side, #559's results-based rating (`a_shrunk`) gave the home team about 52% and
home teams won about 40%: 418 of 1,042 such games in the 13 fit seasons (error -0.123, 95% interval -0.150 to
-0.095, week-block bootstrap), and 77 of 213 (36%) in the 2024-25 and 2025-26 holdout (error -0.161, -0.226 to -0.096).
The mirror case runs the other way and is somewhat smaller: +0.093 in the fit seasons and +0.108 in the holdout when
the away side is missing a fifth more. Adding one number, the **missing-share difference** (the
summed minutes share of regulars who did not play, away minus home), cut the holdout Brier score from 0.2094 to
0.2050: **-0.0045 (95% -0.0065 to -0.0023)** on 2,458 games, and -0.0026 (-0.0034 to -0.0018) leave-one-season-out
on 15,472 fit-season games. Verdict for that variant: **better**. Weighting absences by a plus-minus player rating
(the "player-rating version"; `value` in the code and JSON) added little more (-0.0004 against the minutes-only
version in the holdout, no different in the fit seasons): **no different (checks disagree)**. This is an **upper bound** on what a pre-game model could know, because it
uses who actually appeared. On the 389 games of 2026-27 with a production forecast in the ledger the samples are
**too few to judge** whether production does better when players are out: production's Brier minus the
reference's was -0.0049 (-0.0234 to +0.0128) in the 158 games with a large absence gap and +0.0025 (-0.0203 to
+0.0289) in the 231 others (9 week blocks only, so these intervals are optimistic, i.e. too narrow).

In plain words: about 1 game in 7 (2,188 of 15,472 fit-season games; 1 in 6 in the holdout, 419 of 2,458) has one
side missing a fifth or more of its usual minutes beyond the other's, and in those games a rating built from results
is off by 9 to 16 points of win probability. Most of that is removed by knowing who is out after the fact, which
needs no player ratings; this is an upper bound, because a pre-game forecast does not fully know who will sit
(section 5). Some error remains: see the `miss` column in section 1.

## Question

- **Question:** How wrong is a results-based team rating when key players are missing, and does knowing who is
  out improve the forecast?
- **Unit:** the game (home side's view). **Population:** NBA regular-season games of #559's 13 fit seasons
  (2006-07 to 2011-12, 2013-14, 2017-18, 2018-19, 2020-21 to 2023-24; 15,472 games), the holdout 2024-25 and
  2025-26 (2,458), and 2026-27 to 2026-12-17 (399, shown, never fitted). Postseason apart.
- **What counts as an answer:** per variant, better / worse / no different on regular-season Brier, with a
  week-block interval, read on the holdout and on leave-one-season-out (rules file).
- **Seed:** 569 (this issue).

## Data

- **Play-by-play** for every season: the #556 download (`../fourth-quarter-556/cache/q4/pbp_<season>.rds`,
  read-only) for fit seasons and 2024-25; the project cache (`cache/nba_pbp_2026.rds`, `cache/nba_pbp_2027.rds`)
  for 2025-26 and 2026-27. md5 of each file in the results JSONs. 2026-27 was cached once on 2026-12-18 (last
  game date 2026-12-17) so every phase used the same games. Nothing was downloaded.
- **Games:** #559's `qf_team_games()` and its game checks, unchanged. The script compares the reference forecasts
  and the game counts with #559's saved ones (16,550 fit-season games and 2,627 holdout games, forecasts' largest
  difference 0); it does not compare the team-game rows column by column.
- **Player box scores** (`cache/player_box_scores_cache.rds`, 2023-24 to 2025-26; `cache/nba_player_box_2027.rds`)
  used only as checks and for the second derivation; they do not exist for earlier seasons.
- **Injury history** `data/history/injury_history.csv`: 701 rows, report dates 2026-12-14 to 2026-12-18, statuses
  Out (583) and Questionable (118), each with a `saved_at` time. Used for the stricter version only.
- **Forecast ledger** `web/public/data/forecast_ledger.json` (primary checkout, read-only; generated
  2026-12-18T14:10:26Z): 389 `genuine` rows with a result, all matched to a play-by-play game, results agree 389 of 389.
- Earlier research read first: NBA_analytics#547 (`injury_forecast_signal_study.md`) found the morning official
  injury report improves a point-in-time rating's Brier by -0.0018 (2024-26) and -0.0037 (2026-27 holdout). That
  study needed the report; this one measures absence from appearances, which exist for every season.

## Method

- **Who played, and for how long** (`ab_player_games()`): a player appeared if his id is on any play. Seconds on
  the floor come from substitutions plus period-start lineups (on at the start of a period if his first row in it
  is not him entering). On-floor plus-minus is the change in his team's margin while he is on.
- **Weights from earlier games only** (`ab_absence()`): weight = his seconds over the team's player-seconds in
  the team's games of the same season on a strictly earlier date. **Regular:** weight at least 0.05 (about 12
  minutes a game) once the team has 3 earlier games. **Absent:** a regular who did not appear, unless his last
  appearance before the date was for another team (left the roster; counted apart). **Missing share:** summed
  weight of absent regulars. **Difference:** away minus home.
- **Player rating (variant 2, the "player-rating version"; model `value` in the code):** on-floor plus-minus per 48 minutes over earlier games, shrunk by adding 500
  minutes of zero, minus the team's own net per 48; summed over absent regulars, times weight. Chosen because it
  needs only scores and who was on the floor (every season, no fitted constants, earlier games only). It is noisy
  and shares credit among teammates.
- **Models** (logistic regression on regular-season games): `ref` = #559's `a_shrunk` difference alone;
  `miss` = ref + missing-share difference; `value` (player-rating version) = miss + rating-weighted difference; `miss_leak` (fit seasons
  only, no verdict) = `miss` with weights from the whole season including the game.
  Frozen coefficients (all fit seasons): ref intercept 0.381, slope 0.148 per net point per 100 possessions;
  miss adds **1.78 per unit of missing-share difference**, so a 0.20 gap moves the log-odds by 0.36, about
  8 to 9 points of probability near even, the same as about 2.5 points of net rating per 100 possessions.
- **Design** (#559's): leave-one-season-out on fit seasons (k and coefficients from the other 12); frozen model
  committed (`f5500182`) before the holdout was loaded; holdout scored once; 2026-27 shown only.
- **Interval rounding:** the fit-stage JSON stores intervals at 4 decimals; it was left as written because the file
  is frozen and no verdict is near the edge: the closest, player-rating version against the absence term (-0.0002 to
  0.0001), straddles zero whatever the hidden digits, so rounding cannot flip a verdict.
- **Intervals:** 95% percentile, 2,000 resamples, seed 569, by **week block** (Monday-start weeks resampled whole,
  because absences persist across nearby games) and by game. Verdicts use the week-block interval. Block counts:
317 weeks in the fit seasons, 50 in the holdout, 19 in the holdout postseason, 9 in 2026-27 (8 for some splits).
With under about 20 blocks a percentile bootstrap is optimistic (intervals too narrow); those places say so.
- **Bins** of the missing-share difference d (away minus home) fixed in the rules, closed on the left:
  d < -0.20, -0.20 <= d < -0.10, -0.10 <= d < -0.03, -0.03 <= d < 0.03, 0.03 <= d < 0.10, 0.10 <= d < 0.20,
  d >= 0.20. The labels in the tables and JSONs ("home missing >=0.20 more" for d < -0.20, and so on) are loose at the
  edges; `R/absence_forecast.R` now carries exact labels and the old-to-new list. No game sits exactly on an edge,
  so no count depends on it. Under 30 games: "too few to judge".

## Verification

- **Reference reproduces #559:** `a_shrunk` probabilities equal #559's saved fit-season and holdout forecasts
  (16,550 and 2,627 games; largest difference 0); k = 9.842 in both.
- **Second derivation of the headline** (`tools/absence_forecast_rederive.R`, `absence_forecast_rederive.json`):
  (a) from the saved per-game CSV: holdout Brier ref 0.20945, miss 0.20496, difference -0.00448 (matches);
  (b) a different source and code path: the missing share rebuilt from the **player box score** (box minutes,
  appearance = minutes above 0) by a plain filter-and-sum per team-game, then the frozen `miss` model applied:
  Brier 0.20491, **difference -0.00454** against -0.00448 by play-by-play, on all 2,458 holdout games; the two
  missing-share differences correlate 0.998. (c) Absent-regular lists, box vs play-by-play, holdout: 8,158 in
  both, 10 only in the play-by-play list (none of the 10 has box minutes), 42 only in the box list (25 of them
  appear on a play with 0 box minutes; the other 17 were not traced). As a false-negative rate
  against the box: 42 of 8,200 (0.5%); as a false-positive rate: 0 of 8,168 with box minutes.
- **Minutes against the box score** (automated check, 2023-24): play-by-play minutes vs box minutes on 27,855
  player-games that played: correlation 0.9995, 99.9% within one minute, median difference 0.25 minutes; every
  box player with minutes appears in the play-by-play; 142 box rows with no minutes do appear in the play-by-play
  (they count as appeared, so a few true absences are missed there).
- **Automated check against the box score** (`docs/research/absence_forecast_handcheck_list.csv`, written by the
  rules phase): for the 30 seeded games from 2023-24 and 30 from 2026-27, each listed absent regular joined to that
  game's box row. 2023-24: 79 listed, all missing from the box (60) or marked did-not-play (19); 2026-27: 64, all
  missing from the box (53) or did-not-play (11). 0 of 79 and 0 of 64 had box minutes. This is a join, not a reading.
- **Blind reading of the play text** (added after review; packs from `tools/absence_forecast_handcheck_prep.R` in
  `$ABS_PACK_DIR`, default `cache/absence/handcheck_packs`; the packs hold ESPN play text and are **held locally, not
  published** (owner, 2026-12-20): see `docs/research/absence_handcheck/packs_README.md` and the sha256 manifest
  `packs_manifest.csv`, 180 files; records (play text replaced by a reference to the pack row, full records held
  locally with `readers_full_manifest.csv`; 4 references left empty where no single row matched) `reader_2024.csv` and `reader_2027.csv`). Readers: two Claude
  subagents (general-purpose, Claude Opus 5.5), one per season group, run on 2026-12-18 by this session. They saw
  only each game's play text, box score and a roster of earlier-game minutes shares built **from the box score**,
  not the study's list or code. Each applied the regular rule (share >= 0.05, >= 3 earlier games, last team = this
  team) and recorded, per regular, whether he is named in any play, with an example play, and his box status.
  How they read: both said they searched names with grep/awk rather than reading every line, then checked the
  leftovers by eye (8 surname clashes, e.g. Jalen Williams vs Jaylin Williams, all settled by full name). So
  this is a blind, independent second reading of the text, partly mechanical; nobody read all 60 games line by line.
  Results, against the study's list:
  2026-27: 500 regulars, 64 absent by the readers, 64 by the study, **64 in both**, 0 unclear.
  2023-24: 476 regulars, 79 and 79, **78 in both**, 0 unclear. The two differences are the regular threshold, not
  appearance: Yuta Watanabe (PHX, 401585033) has play-by-play weight 0.050 (a regular for the study) and box share
  0.0499 (not one for the reader); Marcus Smart (MEM, 401585005) has box share 0.0522 but a play-by-play weight
  under 0.05. Neither appears in that game's plays. **False positives: 0 of 143 listed absences read** (none named
  in a play); **false negatives among the readers' regulars: 0 of 976** apart from the one threshold case.
  Two pack notes from the readers: game 401909091 (2026-27) has no earlier games for either team, so no regulars;
  absent regulars more often have no box row than a did-not-play row: 113 and 30 in the study's list (2023-24 60
  and 19, 2026-27 53 and 11), 114 and 29 in the readers' records. The two differ only by the two threshold players
  above (Watanabe, did-not-play, only in the study's list; Smart, no box row, only in the readers'). An earlier
  version of this line said 111 and 32: it summed the readers' own summaries, one of which (2026-27: 50 and 14)
  does not match its committed record (53 and 11).
  Regular counts: 2026-27 500 in both. 2023-24 489 in the study's list against 476 for the readers, a difference in
  11 of 60 team-games (up to 3 in one). In 9 the study has more and in 2 (DEN 2023-11-29, MEM 2023-12-21) the
  readers have one more. Not traced one by one. "Regulars who had since left the team" could explain only the 9 where
  the study has more, not the 2 where the readers have more; the other possible source, the different share
  (play-by-play seconds against box minutes) at the 0.05 threshold, can go either way. The absent lists agree all the
  same (above).
- **Look-ahead tests:** 300 seeded team-games recomputed by filter-and-sum (largest difference 2.8e-17);
  seconds and plus-minus scrambled on or after each fit season's median date: 16,362 of 16,362 earlier
  team-games unchanged, 12,171 of 16,738 later ones changed. The leaking control `miss_leak` scored 0.0006
  better than `miss` (-0.0011 to -0.0002), which is what a leak of the weights looks like: small.
- **Tests:** `Rscript tests/test_absence_forecast.R`: 22 checks, 0 failures (hand-made game: seconds,
  plus-minus, lineups; earlier-games weights; left-roster rule; look-ahead; leak; bins; bootstrap).

## Data quality

- Games failing #559's checks are dropped as in #559 (play-order warnings printed by the loader are for those
  games or are #559's known ones).
- Period-start lineups with exactly five players: 98.1% to 99.8% of team-periods per season, except 2013-14
  (9,736 of 10,510, 92.6%: 760 team-periods with more than five, a release with extra rows); 2026-27 3,189 of 3,226.
  Six or more at the start inflates a player's seconds a little; weights are shares, so the effect is small.
- Player ids with no team in a game (dropped): 2006-07 9, 2007-08 4, 2010-11 1, 2013-14 25, 2021-22 2,
  2024-25 1, 2025-26 1, 2026-27 1; 0 elsewhere. No player rows on a team outside the game; no missing clocks.
- How often regulars sit (regular season): fit seasons, 21,233 of 30,944 team-games (69%) had an absent regular;
  median missing share when any 0.131 (quartiles 0.084 to 0.203); 6,544 of 15,472 games (42%) had a gap of 0.10 or
  more. Holdout 3,873 of 4,916 (79%), 1,152 of 2,458 games with a large gap. 2026-27 486 of 798 (61%), 160 of 399.
  Seasons from 2020-21 on have more absences: 73% (2023-24, 1,791 of 2,450 team-games) to 80% (2021-22, 1,973 of
  2,454), against 58% (2007-08, 1,399 of 2,426) to 70% (2018-19, 1,710 of 2,454) before
  (`absence_forecast_review_checks.json`).
- In `absence_forecast_holdout_results.json`, `audit.data_checks` is keyed "2025", "2026" and "3": the 2026-27
  entry lost its name when two lists were joined (`c(S, Sc)`). The third entry is 2026-27 (399 games, last date
  2026-12-17). The file is left as written because the holdout is not re-run.
- Naming: the second variant is called `value` in the code and JSON, from "player value"; the write-up calls it the
  player-rating version because "value" is on the skill's list of words to avoid. The code names were frozen with
  the holdout and are not renamed.
- The holdout phase printed "50 or more warnings" from R that were not captured; the holdout cannot be re-run
  (scored once), so they are listed under Not checked.

## Findings

### 1. How wrong the reference is, by absence gap (actual home win minus forecast; week-block and game-bootstrap 95%)

Fit seasons, leave-one-season-out, regular season (15,472 games):

| Missing-share difference | Games | Reference forecast | Home won | Error (ref) | 95% week | 95% game | Error with `miss` | 95% week | 95% game |
|---|---:|---:|---:|---:|---|---|---:|---|---|
| home missing >= 0.20 more | 1,042 | 0.524 | 418 (40.1%) | -0.123 | -0.150 to -0.095 | -0.151 to -0.093 | -0.019 | -0.045 to +0.009 | -0.047 to +0.011 |
| home 0.10-0.20 more | 2,147 | 0.552 | 1,061 (49.4%) | -0.058 | -0.079 to -0.038 | -0.078 to -0.039 | -0.004 | -0.025 to +0.017 | -0.024 to +0.015 |
| home 0.03-0.10 more | 2,469 | 0.563 | 1,368 (55.4%) | -0.009 | -0.027 to +0.009 | -0.027 to +0.011 | +0.016 | -0.002 to +0.034 | -0.002 to +0.036 |
| within 0.03 | 3,844 | 0.579 | 2,251 (58.6%) | +0.007 | -0.008 to +0.021 | -0.008 to +0.021 | +0.006 | -0.008 to +0.021 | -0.009 to +0.021 |
| away 0.03-0.10 more | 2,615 | 0.600 | 1,644 (62.9%) | +0.029 | +0.011 to +0.046 | +0.012 to +0.046 | +0.004 | -0.014 to +0.022 | -0.013 to +0.022 |
| away 0.10-0.20 more | 2,209 | 0.608 | 1,408 (63.7%) | +0.030 | +0.011 to +0.049 | +0.011 to +0.049 | -0.022 | -0.041 to -0.003 | -0.041 to -0.003 |
| away missing >= 0.20 more | 1,146 | 0.639 | 839 (73.2%) | +0.093 | +0.068 to +0.117 | +0.068 to +0.118 | -0.000 | -0.024 to +0.023 | -0.025 to +0.025 |

Holdout 2024-25 and 2025-26, regular season (2,458 games):

| Missing-share difference | Games | Reference forecast | Home won | Error (ref) | 95% week | 95% game | Error with `miss` | 95% week | 95% game |
|---|---:|---:|---:|---:|---|---|---:|---|---|
| home missing >= 0.20 more | 213 | 0.523 | 77 (36.2%) | -0.161 | -0.226 to -0.096 | -0.221 to -0.104 | -0.062 | -0.126 to +0.002 | -0.121 to -0.004 |
| home 0.10-0.20 more | 357 | 0.546 | 158 (44.3%) | -0.103 | -0.151 to -0.055 | -0.149 to -0.058 | -0.051 | -0.098 to -0.003 | -0.097 to -0.005 |
| home 0.03-0.10 more | 399 | 0.553 | 214 (53.6%) | -0.017 | -0.071 to +0.035 | -0.063 to +0.029 | +0.007 | -0.047 to +0.058 | -0.039 to +0.052 |
| within 0.03 | 523 | 0.592 | 287 (54.9%) | -0.043 | -0.076 to -0.012 | -0.085 to -0.004 | -0.043 | -0.076 to -0.012 | -0.085 to -0.004 |
| away 0.03-0.10 more | 384 | 0.593 | 215 (56.0%) | -0.033 | -0.087 to +0.022 | -0.076 to +0.011 | -0.057 | -0.111 to -0.001 | -0.100 to -0.013 |
| away 0.10-0.20 more | 376 | 0.602 | 242 (64.4%) | +0.042 | -0.003 to +0.083 | -0.002 to +0.085 | -0.009 | -0.053 to +0.032 | -0.053 to +0.034 |
| away missing >= 0.20 more | 206 | 0.655 | 157 (76.2%) | +0.108 | +0.050 to +0.163 | +0.050 to +0.159 | +0.014 | -0.041 to +0.068 | -0.043 to +0.066 |

The holdout's "within 0.03" row (-0.043) is the home advantage running lower than in the fit seasons (home teams
won 54.9% there), the #559 follow-up; the error is the same with and without the absence term (-0.043 both). Calibration by fifth of the difference
(JSON `calibration_by_gap_fifth`): the reference's lowest fifth is off by -0.133 in the holdout and -0.078 in the
fit seasons, its highest by +0.062 and +0.054; with `miss` these are -0.058 / -0.006 and -0.009 / -0.014.

`miss` does not remove all the error. In the holdout its intervals still exclude 0 in the lowest fifth (-0.058),
in "home 0.10-0.20 more" (-0.051, -0.098 to -0.003) and in "away 0.03-0.10 more" (-0.057, -0.111 to -0.001),
where it is further off than the reference (-0.033). In the fit seasons "away 0.10-0.20 more" stays off
(-0.022, -0.041 to -0.003). These rest on 50 holdout and 317 fit-season week blocks.

### 2. Does knowing who is out improve the forecast? (Brier, regular season, paired, week-block 95%)

| Comparison | Fit, leave-one-season-out (15,472) | Holdout (2,458) | Verdict |
|---|---|---|---|
| `miss` minus `ref` | -0.0026 (-0.0034 to -0.0018) | -0.0045 (-0.0065 to -0.0023) | **better** |
| `value` (player-rating) minus `ref` | -0.0027 (-0.0035 to -0.0019) | -0.0049 (-0.0070 to -0.0027) | **better** |
| `value` (player-rating) minus `miss` | -0.0001 (-0.0002 to +0.0001) | -0.0004 (-0.0008 to -0.0001) | no different (checks disagree) |

Game-bootstrap intervals for the same rows (fit; holdout): `miss` minus `ref` -0.0034 to -0.0019; -0.0065 to
-0.0025. Player-rating minus `ref` -0.0035 to -0.0019; -0.0069 to -0.0029. Player-rating minus `miss` -0.0002 to
+0.0001; -0.0008 to -0.0001. The verdicts do not change.

Brier: fit ref 0.2154, miss 0.2128, player-rating 0.2127; holdout ref 0.2094, miss 0.2050, player-rating 0.2045. Log-loss holdout
`miss` minus `ref` -0.0105 (-0.0155 to -0.0053). Accuracy holdout 67.0% (1,647 of 2,458, ref) to 68.5% (1,683, `miss`). Each holdout season alone:
2024-25 -0.0047 (-0.0077 to -0.0019), 2025-26 -0.0043 (-0.0073 to -0.0010). Games with a large gap
(|difference| >= 0.10): holdout -0.0099 (-0.0139 to -0.0055) on 1,152 games; fit -0.0058 (-0.0075 to -0.0040)
on 6,544. Postseason (shown, no verdict): fit +0.0003 (-0.0019 to +0.0024) on 1,078 games; holdout -0.0033
(-0.0099 to +0.0019) on 169.

For scale: #547 found -0.0018 (2024-26) and -0.0037 (2026-27) for the morning injury report on a similar
results-based rating. On the same 2024-26 seasons the after-the-fact absence term here is about two and a half times
larger (-0.0045), as an upper bound should be; the two studies use different ratings and games, so this is a rough
comparison. Our own 2026-27 figure is -0.0004 (-0.0046 to +0.0033, 9 week blocks), section 3.

### 3. 2026-27 so far (399 games to 2026-12-17; shown, never fitted)

`miss` minus `ref`: -0.0004 (-0.0046 to +0.0033); in the 160 large-gap games -0.0011 (-0.0127 to +0.0074).
No different so far. These intervals rest on 9 week blocks and are optimistic. The reference's errors by gap
have intervals including 0, except the "within 0.03" bin: 127 games, error -0.101 (week block -0.152 to -0.061,
9 blocks; game bootstrap -0.186 to -0.022), home teams winning 60 of 127 (47%) where the reference gave 57%. That
looks like the home-advantage miss of section 1, larger this season; the absence term was not tested on it. The two extreme bins hold 26
and 24 games (too few to judge). 2026-27 has fewer absences so far (61% of team-games against 79%
in the holdout), and the reference itself is weaker this season (Brier 0.230 against 0.209).

### 4. Production against the reference, split by absence gap (389 ledger `genuine` games of 2026-27)

| Part | Games | Production Brier | `ref` Brier | `miss` Brier | Production minus `ref` (week 95%) | `miss` minus `ref` |
|---|---:|---:|---:|---:|---|---|
| all | 389 | 0.2293 | 0.2298 | 0.2294 | -0.0005 (-0.0191 to +0.0193) | -0.0003 (-0.0046 to +0.0034) |
| small gap (< 0.10) | 231 | 0.2328 | 0.2303 | 0.2305 | +0.0025 (-0.0203 to +0.0289) | +0.0001 (-0.0020 to +0.0028) |
| large gap (>= 0.10) | 158 | 0.2241 | 0.2290 | 0.2279 | -0.0049 (-0.0234 to +0.0128) | -0.0011 (-0.0127 to +0.0074) |
| home missing more | 81 | 0.2045 | 0.2194 | 0.2100 | -0.0148 (-0.0370 to +0.0091) | -0.0094 (-0.0243 to +0.0025) |
| away missing more | 77 | 0.2447 | 0.2391 | 0.2469 | +0.0056 (-0.0196 to +0.0266) | +0.0077 (-0.0067 to +0.0230) |

**Too few to judge.** Every interval's half-width is four to five and a half times the effect the holdout measured, and rests on
9 week blocks (8 in "away missing more"), so even these are optimistic; no direction is read from the point
estimates. Game-bootstrap intervals for production minus `ref`: all -0.016 to +0.014, small gap -0.019 to +0.023,
large gap -0.026 to +0.015, home missing more -0.039 to +0.011, away missing more -0.026 to +0.038. Production's
ledger forecasts are logged once a week, on Tuesdays (`config.R`, the comment above the game-day logging
switch, NBA_analytics#515), so they often predate the absences this measure sees.

### 5. Stricter version: what the morning report knew

On the 4 game dates the injury history covers (29 games, 2026-12-14 to 2026-12-17), 84 regulars did not play; 53 of
them (63%) were listed `Out` in a report saved before that game's tip-off. By weight, 4.51 of 7.16 summed missing share (63%) was
announced. So roughly six in ten of the absences this study uses were known by morning; the rest were late
scratches, Questionable players who sat, or players not on the report. Too few games to score a forecast on.

Added check after review (`tools/absence_forecast_review_checks.R`, `absence_forecast_review_checks.json`; nothing
re-scored): the box score's `game_date_time` is stored as date-times in New York time (class POSIXct, time zone
America/New_York; e.g. 2026-12-17 19:00 EST), not as text with a trailing Z, so the tip-off times used were right.
Re-parsing them explicitly gives the same 29 tip-offs (shift 0 hours) and the same 53 of 84; 53 were also listed
`Out` in any report saved that date, so the timing rule changed nothing here.

Files: per-game holdout forecasts `docs/research/absence_forecast_holdout_games.csv`; 2026-27 with the ledger
forecast `docs/research/absence_forecast_2026_27_games.csv`; automated-check list
`docs/research/absence_forecast_handcheck_list.csv`; full results `absence_forecast_study_results.json`
(fit), `absence_forecast_holdout_results.json`.

### 6. Added checks after review (run once 2026-12-19 11:13; rules committed before the run)

Rules: `docs/research/absence_forecast_added_checks_rules.md` (commit 0309c903, before any run). Script
`tools/absence_forecast_added_checks.R`, output `docs/research/absence_forecast_added_checks.json`. Nothing
was re-scored: the saved forecasts of the fit and holdout runs were read back. These checks cannot change
a verdict; they report only whether they agree with it.

**Team-season block.** Each team-season is drawn with replacement (2,000 times, seed 569); a game counts
home-draws times away-draws, so both teams of a game are resampled. Brier difference, 95% interval:

| Set | Comparison | Games (team-seasons) | Difference | Team-season 95% | Frozen verdict | Agrees |
|---|---|---|---|---|---|---|
| fit (left-out seasons) | absence term vs reference | 15,472 (390) | -0.0026 | -0.0040 to -0.0012 | better | yes |
| fit | player-rating version vs reference | 15,472 (390) | -0.0027 | -0.0041 to -0.0013 | better | yes |
| fit | player-rating version vs absence term | 15,472 (390) | -0.00006 | -0.00028 to 0.00015 | no different | yes |
| holdout | absence term vs reference | 2,458 (60) | -0.0045 | -0.0078 to -0.0013 | better | yes |
| holdout | player-rating version vs reference | 2,458 (60) | -0.0049 | -0.0081 to -0.0018 | better | yes |
| holdout | player-rating version vs absence term | 2,458 (60) | -0.0004 | -0.0011 to 0.0002 | no different | yes |

All six agree with the frozen verdicts.

**Per season** (absence term minus reference, Brier; week-block 95%; share of team-games with an absent regular):

| Season | Games | Week blocks | Difference | 95% | Team-games with an absent regular |
|---|---|---|---|---|---|
| 2006-07 | 1,207 | 25 | -0.0036 | -0.0063 to -0.0010 | 66.7% |
| 2007-08 | 1,213 | 25 | -0.0017 | -0.0033 to -0.00002 | 57.7% |
| 2008-09 | 1,228 | 25 | 0.0002 | -0.0024 to 0.0025 | 67.4% |
| 2009-10 | 1,224 | 25 | -0.0007 | -0.0026 to 0.0015 | 58.5% |
| 2010-11 | 1,218 | 25 | -0.0017 | -0.0037 to 0.0003 | 62.9% |
| 2011-12 | 986 | 19 | -0.0020 | -0.0052 to 0.0009 | 68.6% |
| 2013-14 | 1,202 | 25 | -0.0029 | -0.0060 to -0.0004 | 63.1% |
| 2017-18 | 1,211 | 26 | -0.0037 | -0.0066 to -0.0007 | 69.5% |
| 2018-19 | 1,227 | 26 | -0.0016 | -0.0043 to 0.0008 | 69.7% |
| 2020-21 | 1,080 | 21 | -0.0051 | -0.0077 to -0.0025 | 78.2% |
| 2021-22 | 1,227 | 25 | -0.0058 | -0.0087 to -0.0028 | 80.4% |
| 2022-23 | 1,224 | 25 | -0.0023 | -0.0062 to 0.0012 | 77.2% |
| 2023-24 | 1,225 | 25 | -0.0029 | -0.0060 to 0.0002 | 73.1% |
| 2024-25 (holdout) | 1,229 | 25 | -0.0047 | -0.0077 to -0.0019 | 77.8% |
| 2025-26 (holdout) | 1,229 | 25 | -0.0043 | -0.0073 to -0.0010 | 79.8% |

Week blocks come from the same output; 2011-12 has 19 (under 20, the lockout season) and 2020-21 has 21, so
their intervals rest on fewer blocks. The difference is below zero in 14 of 15 seasons and its interval excludes zero in 8. It is larger in
seasons where more team-games had an absent regular; this is a description, not a tested trend.

**Strict recount** from the study's own injury file (md5 `c031bac2…`): 84 absent regulars, 53 listed out
before tip-off, 53 saved in the holdout objects, 0 rows differing. **Garbage-time rule:** #560's
`QF_GARBAGE_RULE` is `identical()` to `c(25, 20, 15)`, so the named constant gives the same input; the full
study was not re-run to show byte-identical output. **Input md5s:** `nba_player_box_2027.rds` `6c129310…`,
`player_box_scores_cache.rds` `783764ae…`.

## What could be shown

Nothing on the site from this study. For the owner (recommendations, not changes):

1. **This is where a forecast can gain, and it needs no player ratings.** A single term, the minutes share of
   regulars who did not play, removed most of the results-based rating's error in short-handed games
   (holdout Brier -0.0045 overall, -0.0099 in large-gap games). That is an upper bound, measured after the game
   with who actually appeared. Whether a pre-game version gains is untested (recommendation 3), only about six in
   ten of the absent share was known by morning (section 5), and in 2026-27 even the after-the-fact term shows no
   gain so far (-0.0004, -0.0046 to +0.0033). So: this is where a forecast could gain; this study does not show
   that production should carry the term.
2. **Whether production earns its keep here is not yet answerable.** On 389 ledger games production is level
   with a results-based rating overall and in each absence split (intervals about +/-0.02). A fair test needs
   game-day logged forecasts (#515's daily logger is switched off) and more games; re-run this comparison at the
   end of the season, or after daily logging has run for a few months.
3. **Test the cheap version first.** A forecast of `a_shrunk` plus the missing-share term, with absence taken from
   the morning injury report instead of the box score, is the realistic pre-game version. The report covers
   part of the missing share (section 5), so expect less than the upper bound here. Note the 2026-27 numbers
   disagree so far: #547 found -0.0037 for the morning report, while this study's after-the-fact term gave
   -0.0004 (-0.0046 to +0.0033) on 399 games; both rest on few weeks. This would be a new study with its own rules.
4. **Skip the player-rating version (a judgment call).** It added 0.0004 in the holdout (-0.0008 to -0.0001) and
   nothing in the fit seasons; the two checks disagree, and the gain is a tenth of the minutes-only term's.
5. **The home advantage is a separate, larger miss in recent seasons** (the "within 0.03" row): the #559 follow-up
   stands.

## Limits

- Upper bound: absence is read from who appeared, which a pre-game model does not fully know (section 5: about
  six in ten known by morning on the 4 game dates covered).
- "Did not appear" includes coach's decisions and garbage-time non-entries as well as injuries; the measure does
  not know why a player sat.
- Weights are a share of minutes over the season so far: a regular out for weeks keeps weight from his early
  games while the results-based rating already reflects his absence in later games. A trade is handled only by the
  last-team rule.
- Players on the floor for a whole period without a play are missed (lineup counts above).
- The player rating is raw on-floor plus-minus, shrunk; it does not adjust for teammates or opponents.
- 2026-27 and the ledger comparison are small; production's forecasts are weekly, not game-day.

## Not checked

- No line-by-line reading of all play text: the blind readers searched names mechanically and read only the
  doubtful cases. Outside the 60 seeded games, false negatives rest on the automated box comparison (142 of 27,855
  box rows in 2023-24) and the second derivation's list comparison (42 of 8,200), whose 17 untraced cases were not
  looked at.
- The rules file (`absence_forecast_rules.md`, frozen before scoring) calls the box join a hand-check; it is left
  as written and relabelled here.
- The "50 or more warnings" printed by the holdout run were not read; the holdout cannot be re-run.
- Absence detection has a second source (the player box score) only for 2023-24 among the 13 fit seasons
  (plus the holdout and 2026-27); the other 12 fit seasons rest on play-by-play alone. 2013-14 has 760
  team-periods starting with more than five players, not traced to its cause.
- The `#515` backfill injury reports for earlier 2026-27 dates (no save time in the file) were not used.
- Seasons not studied: 2001-02 to 2005-06, 2012-13 and 2014-15 to 2016-17 are in the #556 download but were dropped
  by #556's usability rule (more than 2% of regular-season games failing its score checks; e.g. 2012-13 435 of 1,227,
  2015-16 658 of 1,228, `fourth_quarter_rules.json`). The reference rating needs the scores; the absence measure alone
  would not. 2019-20 is out by rule (bubble).
- The scramble look-ahead test changes rows on or after each season's median date, so it catches weights that use
  later dates but not the current game; the current game is covered by the 300-team-game slow recompute (strictly
  earlier games) and the unit test, not by the scramble.
- No sensitivity run on the regular threshold (0.05), the 3-game minimum or the player-rating shrinkage; they were fixed
  in the rules and not varied.

## Reproduce

From the repo root, in order (the holdout phase refuses a second run):

```bash
ABS_PHASE=rules   Rscript tools/absence_forecast_study.R
ABS_PHASE=fit     Rscript tools/absence_forecast_study.R
ABS_PHASE=holdout ABS_LEDGER=<path to forecast_ledger.json> Rscript tools/absence_forecast_study.R
Rscript tools/absence_forecast_rederive.R
Rscript tools/absence_forecast_review_checks.R
Rscript tools/absence_forecast_handcheck_prep.R
Rscript tools/absence_forecast_added_checks.R   # refuses if its JSON exists
Rscript tests/test_absence_forecast.R
```
`ABS_N_BOOT=100` for a smoke run. `ABS_LEDGER` defaults to `../../web/public/data/forecast_ledger.json`, the primary checkout's published
ledger, read-only (default restored at `tools/absence_forecast_study.R:46` exactly as at the 2026-12-18 run). Other inputs default to the #556 worktree's play-by-play, the primary checkout's
`cache/` (read-only), and the #559 worktree's saved forecasts; env vars in the script header.
