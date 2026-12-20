# As-of backtest of the 2026 team-rating fill-in (front-office#321)

Skill: stat-study v1.2. Skill: walk-forward-backtest v1.0. Source commit: b6c8ab26cd8490f4802506d8ac4787c7e42f5564 (`origin/main` when the run was made; the study files are committed on top of it on `research/321-asof-rating-backtest`). Script: `tools/asof_rating_backtest_study.R`.
Research only: nothing here changes the pipeline, the forecast ledger or the site.

In one line: unit = game; population = the 310 played 2026 WNBA games (301 regular season, 9 postseason) whose published projection is `team_rating_differential`; question = how well would this team rating have scored if built each game day from only what was known before that day; named baselines = coin flip and the ledger's home-record baseline.

Review note (2026-12-19): the study's files predate stat-study v1.3 and stay on v1.2 under that skill's transition rule. Items v1.3 adds (a committed rules file before scoring, a render tool, a committed hand-check CSV, an independent `_review.md`, a block that holds several games of one team) are not retrofitted; see "Not checked".

Every number below is read from `docs/research/asof_rating_backtest_results.json` (one scored run, seed 321, 2000 resamples, 1.48 minutes) or from `docs/research/asof_rating_backtest_games.csv`. These are **backtest** numbers, not forecasts: none of them was written down before a game.

## Answer

On the Matchups page, 310 played 2026 games show a probability from one team-rating table saved after the season (about 2026-11-05). Rebuilt with only what was known the morning of each game day, the same model does clearly worse. Over the 293 regular-season games both can be scored on, its Brier score is 0.2289 (95% interval 0.2054 to 0.2527) against 0.2087 (0.1832 to 0.2358) for the published numbers. **That puts the gap, hindsight minus as-of, at -0.0202 Brier (-0.0314 to -0.0090) and -0.0475 log-loss (-0.0726 to -0.0204)**: about half of the published numbers' apparent gain over a coin flip (0.2500). This gap is not pure look-ahead: the as-of arm also lacks the day-by-day roster and injury list, which are not kept (see Limits), so it mixes look-ahead with those two missing inputs. Run as of each day, the rating is not clearly better than a coin flip (coin minus as-of +0.0211 Brier, -0.0027 to +0.0446). On log-loss it is worse than the ledger's home-record baseline (as-of 0.6596 against 0.6130, difference -0.0466, -0.0929 to -0.0008). Verdict: **do not rank / do not show as forecasts.** The published fill-in numbers should be labelled as an end-of-season reconstruction, and the owner decides what to call them (see "What the published numbers were" under Design).

## Question

- Fan's question: "If the Matchups page had used this team rating on the morning of each game, with only what was known then, how good would its picks have been?"
- Unit: game. Population: the 310 played 2026 games whose published `projection_basis` is `team_rating_differential` (`web/public/data/matchups_slates.json`, 301 regular season and 9 postseason). The 44 played games with a logged model prediction are not in the study.
- An answer is Brier and log-loss for each arm on identical games, with paired differences against the as-of arm and their intervals. "Too few to judge" is a possible answer for the postseason.
- Issue kailot-harris/front-office#321; seed 321.

## Design (walk-forward-backtest slots)

**1. Information cut-off.** Day `D` is the America/New_York date of the scheduled start (`game_date_time` in `data/box_scores_cache.rds`). The snapshot for `D` holds every row whose own start date is before `D` and nothing from `D`. In code, `asof_snapshot()` filters both box scores to `.day < D` and `asof_assert_before()` stops if any row is on or after `D` or undated. Tip-time check: for all 111 game days, the latest start in the snapshot plus a 4-hour game allowance is before the first start on `D`. The smallest margin left after the allowance is 10 hours. One game (401918311, GS v ATL) has `game_date` 2026-10-31 but an ET start of 2026-10-30 20:00. It uses its start day, 2026-10-30. No postponement could be identified from the data.

**2. Input inventory** (read from `build_matchups_dataset.R` -> `roster_bottom_up_engine.R::project_all_wnba_teams()` -> `get_player_bpm_ratings()` / `compute_team_live_rating()`):

| input | history kept? | covers through | how rebuilt as of D | leak left if not |
|---|---|---|---|---|
| `cache/player_box_scores_cache.rds` (BPM, avg minutes) | yes, dated rows 2019-2026 | 2026-08-30 | rows with start day < D, all seasons | none; stale after the gap (below) |
| `cache/active_rosters_cache.rds` (who is on each team) | no (one snapshot, 2026-11-06) | n/a | replaced: players who appeared (minutes > 0, not flagged DNP) for a team in 2026 before D, each on the team of their latest appearance | lost: players who were signed but had not yet played (the production roster gives them -2.0 BPM and 15 minutes) |
| `cache/injury_data_cache.rds` (minutes haircut for Out/Doubtful/Questionable) | no (one snapshot, 2026-11-06) | n/a | dropped (`injury_df = empty`) | lost: injured players keep their minutes, so a team missing a star is rated as if she played |
| `WNBA_HCA` 2.40 | constant | fitted 2019, 2021-2023 | used as is | none (no 2026 data) |
| `WNBA_MARGIN_SIGMA` 14.0 | constant | fitted 2019-2026 | refitted on 2019, 2021-2025 (slot 3) | the published value is a sensitivity run |
| `WNBA_ROTATION_SIZE` 8, BPM weights, clamps | constants | not fitted on 2026 | used as is | none |
| Elo, team RAPM, depth signal | computed but not part of `Net_Rating` | n/a | not needed (`True_NRtg` does not use them) | none |
| `data/box_scores_cache.rds` (prior games, cold start) | yes | 2026-10-30 | rows with start day < D | none |

The player box stops at 2026-08-30. The team box has 53 games that are missing from the player box, the first on 2026-09-17, and none before 2026-08-31 (the regular season paused between 2026-08-30 and 2026-09-17). A game counts as **stale** when any 2026 game before its day is missing from the player box. All 9 postseason fill-in games are stale; none of the regular-season fill-in games is. The last regular-season fill-in game was on 2026-08-30, because the 30 regular-season games from 2026-09-17 on all have logged predictions. So the brief's "games after 2026-08-31" turns out to mean only the 9 postseason games here.

**3. Constants and their vintage.** `WNBA_MARGIN_SIGMA` = 14.0 was fitted on 2019-2026, which includes the test season. Headline sigma: the sd of home margins over the 2019 and 2021-2025 regular seasons = **13.9704** (1,383 home games; per season 13.69, 14.04, 13.43, 14.07, 12.92, 15.13). Recomputing the published fit from the current cache (2019-2026, 2,006 games) gives 14.0848. Sigma 14.0 is the sensitivity run. It changes no headline Brier by more than 0.0002, because 13.97 and 14.0 are so close. `WNBA_HCA` 2.40 comes from 2019 and 2021-2023 and has no 2026 input. The home-record baseline's home advantage is the 2025 regular-season home win rate in log-odds (0.231).

**4. Cold start.** Chosen before scoring: drop a game if either team has no earlier 2026 game. Expansion teams (Portland, Toronto) have no earlier season, so a prior was not used for anyone. 8 of the 310 games are dropped, all on 2026-05-08 to 2026-05-10 (listed in the JSON, `audit.cold_start`). That leaves **302 games** (293 regular season, 9 postseason) for every arm. The rolling arm drops exactly the same games (`rolling_arm_drops_same_games: true`).

**5. Reproduction check.** The rebuilt rating, run through the unchanged engine functions with the full production inputs (player box, active rosters, injury cache), reproduces every team's published `Net_Rating`. Maximum absolute difference: **0.0000** across all 15 teams (tolerance 0.01). The roster and injury caches are dated 2026-11-06, a day after the standings file, but the result matches anyway. Connecticut and Toronto are both -11.16 because both hit the engine's -10.5 floor before centring. Beside it, the season-end figures without injuries:

| Team | Published | Production roster, no injuries | Appearance roster, no injuries (as of 2026-10-31) |
|---|---|---|---|
| Atlanta Dream | 8.06 | 7.69 | 7.40 |
| Chicago Sky | -4.48 | 0.59 | 0.30 |
| Connecticut Sun | -11.16 | -9.22 | -9.51 |
| Dallas Wings | 1.66 | 1.80 | 1.51 |
| Golden State Valkyries | 3.37 | 1.33 | 1.04 |
| Indiana Fever | 0.72 | 2.57 | 3.03 |
| Las Vegas Aces | 9.38 | 7.09 | 9.02 |
| Los Angeles Sparks | -2.91 | -4.22 | -4.54 |
| Minnesota Lynx | 10.74 | 9.83 | 10.94 |
| New York Liberty | 12.29 | 11.30 | 11.01 |
| Phoenix Mercury | -1.63 | -0.54 | -0.83 |
| Portland Fire | -6.27 | -8.00 | -8.29 |
| Seattle Storm | -4.36 | -4.65 | -4.94 |
| Toronto Tempo | -11.16 | -9.22 | -9.51 |
| Washington Mystics | -4.30 | -6.34 | -6.63 |

The injury list on 2026-11-06 moves Chicago by 5.07 points. The published numbers therefore carry an off-season injury list into every game from May on.

**6. Arms**, all on the same 302 games:
- **As-of**: the rebuilt rating, one snapshot per game day (111 days).
- **Hindsight**: the published `Net_Rating`, pinned at the start of the run (copied to a temp file and checked by md5 `fecfd74bf13eaefa1f9ca312babbc633`). Its values are also stored in the JSON (`settings.pinned_hindsight`).
- **Rolling margin (existing backtest)**: `rolling_margin_game_predictions()`, the ledger's `backtest` rows. It is scored as coded (`window_size = 12`, which averages 13 games; see slot 8) and as a true 12-game window (`window_size = 11`).
- **Baselines**: coin flip (0.5) and the ledger's home-record baseline (`baseline_home_record_probability()`, pre-game regular-season records shrunk by 5 wins and 5 losses, log5, shifted by the 2025 home advantage).

**7. Breakdown by time in season.** Bins by the smaller of the two teams' prior 2026 games: 1-5, 6-15, 16+. Also stale against not stale, and postseason on its own.

**8. No-look-ahead proof.**
- Assert: every day's `max_input_day` is before D (111 of 111). `asof_assert_before()` stops when handed a row dated D. The per-day log (`audit.snapshot_log`) records `max_input_day`, the last 2026 player-box day and the row counts.
- Poison test: on 10 seeded days (2026-05-21, 05-28, 06-27, 07-06, 07-10, 08-04, 08-07, 08-15, 08-23, 08-27), every player-box and team-box row dated on or after D was overwritten with nonsense (416 to 7,100 rows). All 10 snapshots stayed `identical()`.
- Truncation test: a run on data cut at 2026-07-15 matches the full run on all 64 game days up to the cut.
- Fixture test of reused code: `tests/unit/test_rolling_margin_window.R` (8 of 8 pass) and the same fixture inside the script. `rolling_margin_model.R` says it averages "its own prior `window_size` point margins". It takes `lagged[max(1, i - window_size):i]`, which is window_size + 1 values. In the fixture (margins 1..16), game 15's value at `window_size = 12` is 8.0, the mean of games 2-14 (13 games), not 8.5 (games 3-14). `window_size = 11` gives the true 12. The "strictly before" claim holds: game 1 is dropped and game 2 uses game 1 only.
- The same three proofs run on a synthetic fixture in `tests/unit/test_asof_rating_snapshot.R` (15 of 15 pass). That file also has a negative control showing that a snapshot dated after the poison does change.

**9. Load safety.** `roster_bottom_up_engine.R`, `rolling_margin_model.R`, `build_forecast_ledger.R` and `player_metrics.R` are never `source()`d. `asof_eval_defs()` parses each file and evaluates only the named `function` assignments, so the engine's `if (!interactive()) project_all_wnba_teams()` footer never runs. The engine's `GLOBAL_PLAYER_BOX` hook cannot work (`exists(..., inherits = FALSE)` looks only in the function's own frame). The as-of player box is supplied by shadowing `readRDS` in a child of the function's environment. A second path writes each day's box to a tempfile and points `CACHE_PLAYER_BOX` at it; on 30 seeded days it gives identical ratings. Every file under the primary checkout's `cache/`, `data/` and `web/public/data/` (1,342 files) was md5-hashed before and after the work, and all hashes match. The nine input files were also hashed inside the script and were unchanged during the run.

**10. What the published numbers were.** The 310 `team_rating_differential` probabilities on the Matchups page come from the standings cache written about 2026-11-05, after the regular season and the Finals. That cache rates each team with every player's whole-season box score, the November roster and the November injury list, and plugs in a margin sigma fitted on data that includes 2026. Nothing grades or ranks them: `build_matchups_dataset.R` grades only logged predictions. They do not enter the forecast ledger, whose `backtest` rows come from the rolling-margin model. They are still shown per game as the page's projection, with a predicted winner. Until the owner decides, the accurate name for them is "end-of-season rating reconstruction (uses information from after the game)". This study does not relabel or replace them.

## Data

- Player box: `cache/player_box_scores_cache.rds` (wehoop ESPN player box, 44,675 rows, 2019-2026; 7,262 rows in 2026, regular season only, 2026-05-08 to 2026-08-30). Team box: `data/box_scores_cache.rds` (708 rows, 354 games in 2026, 2026-05-08 to 2026-10-30). The published spine and probabilities come from `web/public/data/matchups_slates.json`, cross-checked against `cache/matchups_cache.rds`. Also read: the standings, roster, injury and prediction-log caches, and `web/public/data/forecast_ledger.json`. All were read in place, read-only, from the primary checkout (`WNBA_ASOF_INPUT_ROOT`). Their md5s and modification times are in `audit.input_md5_before` and `audit.input_mtime`.
- Seasons: 2026 is the test season and is scored once. Earlier seasons enter only as the engine's own player history (as in production) and the sigma refit. 2020 is left out of the sigma refit (bubble, no home court), as the brief specified; no run with it included was made.
- Rows in and out: 310 fill-in games; 8 dropped by the cold-start rule; 302 scored (293 regular season, 9 postseason). Nothing imputed.

## Method

- As-of model: the production formula `pnorm(((home_net - away_net) + WNBA_HCA) / sigma)`, with `home_net`/`away_net` from `asof_snapshot(D)`. The snapshot calls the production `get_player_bpm_ratings()` on player rows before D and `compute_team_live_rating()` on the appearance roster with no injuries, then centres `round(raw - mean(raw), 2)` over the teams rated that day. Centring cancels in the home-minus-away difference, apart from rounding.
- Scores: Brier (mean squared error of the home-win probability) and log-loss (probabilities clamped to [0.0001, 0.9999]) are the main scores. Calibration by fifths of the predicted probability. Accuracy (pick = side above 0.5) is secondary, undefined for the coin flip.
- Intervals: block bootstrap over game days (games on the same day share a snapshot), 2000 resamples, seed 321, percentile 95% intervals. Paired differences use the same resamples for both arms. `WNBA_ASOF_N_BOOT` sets the count for smoke runs.
- Reused functions: `get_player_bpm_ratings`, `compute_team_live_rating` (`roster_bottom_up_engine.R`); `rolling_margin_game_predictions` (`rolling_margin_model.R`); `baseline_home_record_probability`, `league_home_advantage_log_odds`, `pregame_records`, `fl_spine_from_matchups` (`build_forecast_ledger.R`); `normalize_team_abbreviation` (`player_metrics.R`).
- Score once: the reproduction check and the no-look-ahead proofs ran first in a mode that scores nothing (`WNBA_ASOF_SCORE=0`), then there was one scored run. No setting was changed after scoring.

## Verification

- Hindsight arm against the published page: the pinned ratings at sigma 14.0, rounded to 4 dp, equal the published `home_win_prob` for 310 of 310 games.
- Rolling arm against the ledger: as coded at sigma 14, clamped and rounded like the ledger, it equals the ledger's `backtest` `home_win_probability` for 346 of 346 rows.
- Home-record baseline against the ledger's `baseline_home_record`: 302 of 302 equal.
- Fill-in set: the published JSON, the RDS cache and an independent join (played games with no non-synthetic prediction-log row) all give the same 310 games.
- As-of ratings by a second code path (tempfile + `CACHE_PLAYER_BOX`, a plain loop): identical on 30 of 30 seeded days.
- Headline Brier and log-loss recomputed straight from the per-game columns (not the per-day sums the bootstrap uses): identical to 4 dp for all six arms (`results.second_derivation_regular`).
- Hand-check of play text: not applicable. No events are detected; the outcome is the final score. Scores were checked against `matchups_slates.json` (automated check, all 310 agree), not against an outside source.
- Tests: `tests/unit/test_asof_rating_snapshot.R` (15 pass), `tests/unit/test_rolling_margin_window.R` (8 pass). The repo's own runner `.github/scripts/run-tests.R` on 2026-12-12 at b6c8ab2 (22 of 25 files run, 402 assertions passed, 0 failed; 2026-12-19 after merging `main`, see the PR's Checks for the current count) and `tests/unit/test_forecast_ledger.R` (all pass) were also run. The two new test files were added to the runner's list on 2026-12-19.

## Data quality

- 2026 player box: 0 duplicate (game, player) rows; 1,271 rows with no minutes and 1,262 flagged did-not-play (excluded by the engine's `minutes > 8` filter and by the roster rule); 0 rows whose ET start date differs from `game_date`.
- 2026 team box: 0 duplicate (game, team) rows; 0 non-franchise rows; 0 missing scores; 1 game whose ET start day differs from `game_date` (401918311, above).
- 53 2026 games are in the team box but not the player box, all from 2026-09-17 on (30 regular season, 23 postseason). They make the 9 postseason fill-in games stale.
- Player box has no postseason rows for 2026 (it has them for 2019-2025).

## Findings

Regular season, 293 games on 102 days, headline sigma 13.9704. Brier and log-loss with 95% intervals; differences are the arm minus as-of (negative = the arm scores better).

| Arm | n | Brier | Log-loss | Accuracy | Brier diff vs as-of | Log-loss diff vs as-of |
|---|---|---|---|---|---|---|
| As-of | 293 | 0.2289 (0.2054-0.2527) | 0.6596 (0.6035-0.7175) | 187 of 293 (63.8%) | - | - |
| Hindsight (published) | 293 | 0.2087 (0.1832-0.2358) | 0.6121 (0.5503-0.6791) | 200 of 293 (68.3%) | -0.0202 (-0.0314, -0.0090) | -0.0475 (-0.0726, -0.0204) |
| Rolling, as coded (13 games) | 293 | 0.2174 (0.1950-0.2428) | 0.6373 (0.5783-0.7058) | 198 of 293 (67.6%) | -0.0115 (-0.0348, 0.0118) | -0.0223 (-0.0801, 0.0370) |
| Rolling, true 12 | 293 | 0.2203 (0.1972-0.2459) | 0.6442 (0.5855-0.7127) | 195 of 293 (66.6%) | -0.0086 (-0.0320, 0.0145) | -0.0154 (-0.0728, 0.0438) |
| Coin flip | 293 | 0.2500 | 0.6931 | - | +0.0211 (-0.0027, 0.0446) | +0.0335 (-0.0244, 0.0897) |
| Home-record baseline | 293 | 0.2122 (0.1960-0.2295) | 0.6130 (0.5780-0.6504) | 189 of 293 (64.5%) | -0.0167 (-0.0361, 0.0031) | -0.0466 (-0.0929, -0.0008) |

By games played (the smaller of the two teams' prior 2026 games), Brier (95% interval):

| Arm | 1-5 (41 games, 15 days) | 6-15 (75 games, 29 days) | 16+ (177 games, 63 days) |
|---|---|---|---|
| As-of | 0.2842 (0.2267-0.3415) | 0.1953 (0.1502-0.2484) | 0.2303 (0.2007-0.2603) |
| Hindsight | 0.2508 (0.1857-0.3155) | 0.1773 (0.1302-0.2350) | 0.2122 (0.1798-0.2458) |
| Rolling, as coded | 0.3114 (0.2212-0.3998) | 0.1835 (0.1454-0.2311) | 0.2100 (0.1838-0.2380) |
| Rolling, true 12 | 0.3114 (0.2212-0.3998) | 0.1878 (0.1490-0.2350) | 0.2129 (0.1861-0.2415) |
| Coin flip | 0.2500 | 0.2500 | 0.2500 |
| Home-record baseline | 0.2786 (0.2519-0.3039) | 0.1966 (0.1738-0.2216) | 0.2035 (0.1810-0.2297) |
| Gap (hindsight - as-of) | -0.0334 (-0.0745, 0.0100) | -0.0180 (-0.0419, 0.0062) | -0.0181 (-0.0303, -0.0052) |

Log-loss by bin (as-of / hindsight): 1-5 0.7785 (0.6437-0.9132) / 0.7149 (0.5574-0.8718); 6-15 0.5955 (0.4793-0.7373) / 0.5431 (0.4240-0.6883); 16+ 0.6592 (0.5906-0.7285) / 0.6175 (0.5371-0.7008). The gap in log-loss: 1-5 -0.0636 (-0.1555, 0.0419); 6-15 -0.0524 (-0.1017, -0.0009); 16+ -0.0417 (-0.0721, -0.0091). The gap is largest per game in the first five games, as expected, but the 41 games there are too few for its interval to exclude zero. In the first five games the as-of rating scores worse than a coin flip, 0.2842 against 0.2500. Two bin differences exclude zero: in the 6-15 bin the as-of rating beats a coin flip (coin minus as-of +0.0547 Brier, 0.0016 to 0.0998), and in the 16+ bin the home-record baseline beats the as-of rating (home record minus as-of -0.0268 Brier, -0.0525 to -0.0009). These are bin-level results among many compared, so read them as exploratory.

- **Stale vs not stale.** All 293 regular-season games are not stale (their figures equal the overall row). The 9 stale games are the postseason games.
- **Postseason** (9 games, 7 days, all stale, 7 home wins): as-of 0.2435 (0.1527-0.3583), hindsight 0.2443 (0.1590-0.3335), rolling as coded 0.3022, true 12 0.3183, home record 0.2434, coin 0.2500. Too few to judge.
- **All 302 games:** gap -0.0196 Brier (-0.0300, -0.0087), -0.0460 log-loss (-0.0716, -0.0195).
- **Sigma 14.0 sensitivity:** the regular-season as-of Brier is 0.2289 and hindsight 0.2086. The gap is -0.0202 (-0.0314, -0.0090) Brier and -0.0475 (-0.0726, -0.0205) log-loss. No conclusion changes.
- **Rolling window:** as coded (13 games) against a true 12: 0.2174 against 0.2203 Brier overall, identical in the 1-5 bin (the window is not yet full). The ledger's backtest arm is not hurt by the extra game, but it is not the 12-game model its configuration names.
- **Calibration by fifths (regular season; mean predicted -> observed home win rate, home wins of games in the fifth):** as-of 0.242 -> 0.356 (21 of 59), 0.425 -> 0.407 (24 of 59), 0.576 -> 0.576 (34 of 59), 0.706 -> 0.724 (42 of 58), 0.844 -> 0.690 (40 of 58): too extreme at both ends. Hindsight 0.187 -> 0.203 (12 of 59), 0.394 -> 0.458 (27 of 59), 0.577 -> 0.559 (33 of 59), 0.741 -> 0.724 (42 of 58), 0.883 -> 0.810 (47 of 58). Home record 0.332 -> 0.186 (11 of 59), 0.462 -> 0.610 (36 of 59), 0.559 -> 0.458 (27 of 59), 0.635 -> 0.638 (37 of 58), 0.757 -> 0.862 (50 of 58) (too cautious at the ends). No interval is computed for the calibration rows. Full tables: `results.calibration_fifths_regular`.
- Per-game table: `docs/research/asof_rating_backtest_games.csv` (310 rows, including the 8 cold-start drops, with every arm's probability at both sigmas, prior games, bin, stale flag and `max_input_day`).

## What could be shown

A recommendation for the owner, not a change:
1. Do not present the 310 `team_rating_differential` numbers as projections made before the games. Label them "end-of-season rating reconstruction (uses information from after the game)", or hide them for played games.
2. If a pre-game number is wanted for played games without a logged prediction, the ledger's existing backtest arm (rolling margin) or the home-record baseline scores at least as well as the as-of rating here on point estimates; the intervals of those differences include zero for the full regular season. The as-of rating itself is not clearly better than a coin flip.
3. Decide whether `ROLLING_WINDOW_SIZE = 12` should mean 12 games. The code averages 13, and the window sweep that chose 12 used the same code.
4. `WNBA_MARGIN_SIGMA` includes 2026 in its fit. It makes no practical difference here (13.97 against 14.0), but the config comment should say which seasons it used.

## Limits

- The as-of rebuild cannot recover the roster or injury list as they stood on each day: no history of either is kept. The appearance roster misses signed players who had not yet played, and dropping injuries leaves injured players in the rotation. Both make the as-of arm weaker than a true point-in-time run of the production model would have been. The gap measured here therefore mixes look-ahead with the loss of those two inputs.
- 293 regular-season games on 102 days. Intervals are wide: most arm-against-arm differences other than the hindsight-minus-as-of gap include zero.
- Postseason: 9 games, all with stale inputs (no 2026 player box after 2026-08-30).
- One season only; the test season is scored once.

## Not checked

- Hand-check: no `_handcheck.csv`. No events are detected, so there is nothing to classify by hand; final scores were compared only by an automated check against the published matchups file.
- Intervals use game-day blocks (102 regular-season days). A block that holds several games of one team (team-season or a team's run of weeks) was not run, so the intervals may be too narrow if a team's results are correlated across days.
- No rules file was committed before scoring, and no independent review file (`asof_rating_backtest_review.md`) exists. The "score once" claim rests on the write-up's own account.
- Final scores against a source outside this repo's caches (only an automated check against the published matchups file).
- Whether the roster and injury caches matched what they held on 2026-11-05, when the standings were written. The reproduction is exact, which suggests they did, but the earlier versions are not kept.
- The engine code in the primary checkout (commit d217b74) against the worktree's copy (b6c8ab2) was not diffed. The exact reproduction shows the two function definitions give the published numbers.
- A run with a prior for cold-start games, with 2020 included in the sigma refit, or with any other game-length allowance than 4 hours.
- Whether the 2026-10-30/31 date of game 401918311 reflects a postponement.

## Reproduce

From the repo root, with the primary checkout's caches:

```
WNBA_ASOF_INPUT_ROOT="<primary checkout>" Rscript --no-init-file tools/asof_rating_backtest_study.R
```

`WNBA_ASOF_N_BOOT=50` for a smoke run. `WNBA_ASOF_SCORE=0` runs the reproduction check and the no-look-ahead proofs without scoring (the audit is written to `WNBA_ASOF_CHECKS_DIR`, default `tempdir()`). `--no-init-file` skips the project `.Rprofile` (renv), whose library is empty in a fresh worktree. Tests: `Rscript --no-init-file tests/unit/test_asof_rating_snapshot.R` and `tests/unit/test_rolling_margin_window.R`.
