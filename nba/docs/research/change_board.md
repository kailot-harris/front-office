# Change board: past-seasons check (NBA_analytics#613)

Skill: stat-study v1.3. Source commit: `afbad4f1b346803a44b2d1a2f1cfad2d37dde068`. Rules commit: `2ee904d19916a8ce34b7880ff459573f4e4f0e50` (the first run's rules). Script: `tools/change_board_study.R`. Run: 2026-12-21.
Fixed-minutes check: rules Amendment 1 `ab336568da6d45229fa6531138f1257eb42cbb77`, source commit `2c7b6eb5e95d07c4fb53674b0eb18942193dff3a`, script `tools/change_board_minutes_check.R`.
Base: `main` (branch `feat/change-board`; not stacked on an unmerged PR).
Rules: `docs/research/change_board_rules.md` and `change_board_rules.json`. One amendment: Amendment 1, the fixed-minutes check (section below), set after the first run.
Research only: nothing here changes the pipeline or the site. The owner decides what happens next.

## Answer

When nothing has changed, the board almost never lists anyone. On seasons whose games were shuffled (which removes any real change), the busiest view lists 0.19 players a night on average (stl 9 games), against a bar of 1; over all views, 138 of 1400 view-nights listed anyone, and the highest upper end of any view's 95% interval is 0.31 (optimistic interval: 9 season blocks). These means count as zero the 266 of 1400 shuffled view-nights on which nobody was eligible yet (early season); over nights with at least one player tested, the largest view mean is 0.25 (stl 18 games; added after the run, exploratory). Primary: pass: 1 or fewer listed a night in every view. Study verdict: show (launch when the owner agrees). In the fixed-minutes check (rules Amendment 1, run after the first run), where each player keeps his real minutes but his per-minute level is held constant, the busiest view lists 0.20 players a night (reb 18 games; highest upper interval end 0.47), so pass: 1 or fewer listed a night in every view: a role change alone rarely gets a player listed in absolute terms (at most 0.20 a night, and in 10 of 12 views no more than 0.04 a night above the shuffled-season mean for the same view), but in 8 of 12 views such listings would be more than one in ten of what the board lists on real games, including 3 of the 18-game views (reb, fg3m, blk).

The design's anti-goal is a board with more than about one in ten listed players there by chance. As a rough guide (shuffled-season mean divided by real-game mean on the same 53 nights; added after the run, exploratory, not a measured false share), 10 of 14 views are above one in ten: every view over 9 games (from 0.14, blk 9, to 0.62, fg3m 9), and threes, steals and blocks over 18 games (0.15, 1.50, 0.19). The pre-set verdict depends only on the no-change bar, so it does not move; the owner weighs this, and the page's planned "about one in ten may still be luck" sentence, separately.

On the real games the board lists a few players: per view and night the median is zero in most months and the mean ranges from 0.11 (steals, 18 games) to 2.21 (assists, 18 games); 580 listed rows in all.

Dating: of 1633 planted changes of the typical listed size, 124 were listed in the planted direction. For those, the estimated start was off by a median of 1 game (95% interval 1 to 2, optimistic interval: 9 season blocks), ninetieth percentile 8.7 games (6.0 to 14.8). Display rule: **date**. Three things sit beside that rule. The range the board would show beside the date held the true start in only 60 of 124 listed planted changes, so the owner decides whether to show, widen or drop the range. The error differs by view: steals over 18 games median 11 games (4 listed), blocks over 18 games median 11 (2 listed), blocks over 9 games none listed (0 of 130), and threes over 9 and 18 games and assists over 9 games at the cut (medians 3, 3, 3). And most planted changes of the typical listed size are not listed at all, so the dating figure describes only the changes the board does list.

## Question

- **Question:** when no player has really changed, how many players does the Change board list on a night? And when a player has changed, how far off is its estimate of when the change began?
- **Unit:** one view (a stat and a window of 9 or 18 games) on one night. The seven stats are points + rebounds + assists (`pra`), points, rebounds, assists, threes made, steals and blocks.
- **Population:** NBA regular season, ESPN seasons 2017 to 2026 without 2019-20 (shutdown and bubble): nine completed seasons. The 2026-27 rows were loaded and dropped before cleaning; nothing of it was computed or printed.
- **Primary:** mean players listed (Improved plus Slumped) per view per night on shuffled seasons; pass if it is 1 or less in every view.
- **Secondary:** listed counts on the real games, by view and by month; dating error on planted changes (median and ninetieth percentile), which sets the display rule (median of three games or fewer: show the date; four to seven: the week; more: the month).
- **Smallest difference that matters:** 1 listed player per view per night (the design's no-change bar and its three-game-run threshold).
- **Blocks:** season (nine blocks, so every season-block interval is "optimistic") and season-month.
- **Checks:** three-game runs shuffled instead of single games; each season left out in turn; the planted reconstruction against the board's own function.
- **Rehearsal:** made-up seasons (with `CB_SYNTHETIC` set), never real games.
- **Scores already known:** none.

## Data

Player box scores (ESPN via hoopR), read-only from the player-trends study cache (`HP_BOX_DIR`); loader `readRDS()` then `hp_clean_box()` (`R/hot_players.R`), which keeps regular-season games between the thirty teams with minutes played, drops exact duplicate rows and stops on missing values or a player twice in one game. Nothing was fetched. `player_box_2020.rds` was not read; the rows of 2026-27 were dropped from the combined file before cleaning. The script stops if a file is missing or its md5 differs:

| File | Bytes | md5 |
|---|---|---|
| `player_box_2017.rds` | 837877 | `12d0d87e164a0897e13a2dced393c4a3` |
| `player_box_2018.rds` | 839113 | `8565404249665dc7386951e9c29e7e22` |
| `player_box_2019.rds` | 843840 | `8561fc3222f3c8e7935d257bd2727dbe` |
| `player_box_2021.rds` | 806635 | `2776f2fa0a9f681c6dce8bb423188de7` |
| `player_box_2022.rds` | 887048 | `7197f956ef5b56d01d8edc488e30c447` |
| `player_box_2023.rds` | 884216 | `2e6a05d81acdc882a96ac8c3e68b446b` |
| `player_box_2024_2026.rds` | 2875747 | `783764ae5cdce1dafa2149a3b2249409` |

## Method

- **The board, unchanged:** `cb_test_view()` from `R/change_board.R` at the source commit. For each eligible player (at least 9 or 18 games plus ten earlier games, fifteen or more minutes a game in both stretches, a game in the last fourteen days), recent = the last n games and earlier = all games before them; change = recent per-minute rate minus earlier rate, shown per thirty-six minutes. Shuffle p from `cb_shuffle_p()` (two thousand shuffles of which games count as recent, then two hundred thousand when p is under one in a hundred). Listed = Benjamini-Hochberg false-alarm limit 0.10 over the players of one view. Start date from `cb_start()` (1000 resamples).
- **Nights:** the first night is the first date on which the season reaches the board's minimum number of league games (`HP_MIN_LEAGUE_GAMES`); then every 14 days to the season's last regular-season date for the shuffled runs (100 nights), and every 28 days for the real order and the planted changes (53 nights). The design said every seven days; the rules commit thinned the nights before any run, after timing one night on made-up data.
- **Shuffled seasons (primary):** within each player-season, the stat lines (minutes and all seven stats together) are shuffled across the player's own dates once. The schedule, teams and minutes totals stay; any real change in level is gone.
- **Three-game runs (check):** the same, but the season's games are cut into runs of three in date order and the runs are shuffled, keeping short streaks of minutes and role together. The nightly test is unchanged.
- **Planted changes:** on the shuffled seasons, on 44 nights, 3 eligible players per view had the stat in their games from a random true start (three to forty games back, as `cb_start()` searches) multiplied so the change equals the median listed change per thirty-six minutes on the real games for that view, up or down at random. Dating error = |estimated games since - true games since|.
- **Intervals:** block bootstrap over nights, 1000 resamples, blocks = season (9) and season-month (50 for the shuffled runs). Seed 613 (the issue number).
- **Runtime:** 67 minutes with 4 R processes, of which the planted changes took 6.1.
- Settings tried: one. Nothing was tuned.

## Verification

- **Second derivation** (`tools/change_board_rederive.R`, night fixed in the script before any result was seen, but the script was committed after the results, so the history cannot show it: season 2022-23, night 2023-01-02). The study path: the study (`cb_test_view()`, which calls `cb_eligible()`, `cb_rates()`, `cb_shuffle_p()`, `stats::p.adjust()`). The second path: its own eligibility, rates, shuffle p (`sample.int` draws) and Benjamini-Hochberg; no `cb_*` call. Shared: the loader (`readRDS()`, `hp_clean_box()`) and the constants `HP_MIN_LEAGUE_GAMES`, `HP_MIN_MPG`, `HP_ACTIVE_DAYS`, `HP_USUAL_GAMES`. Result: the same players tested in every view (yes); all 3 rows the study listed are listed by the second path too, and it lists 6 in all. The extra rows sit at the false-alarm boundary: their shuffle p differ between the two paths by Monte Carlo noise (study p for them, from the run's cache, just above the cut). Change per thirty-six minutes agrees to rounding. The headline figures recomputed from the committed CSVs with separate code match the JSON (largest difference in the primary means 0.000, in the three-game-run differences 0.000; dating median 1 and ninetieth percentile 8.7 from 124 cases).

| Stat | Window | Tested (study) | Tested (second path) | Listed (study) | Listed (second path) | Listed by both |
|---|---|---|---|---|---|---|
| pra | 9 | 244 | 244 | 0 | 1 | 0 |
| pra | 18 | 198 | 198 | 0 | 0 | 0 |
| pts | 9 | 244 | 244 | 1 | 1 | 1 |
| pts | 18 | 198 | 198 | 0 | 0 | 0 |
| reb | 9 | 244 | 244 | 0 | 0 | 0 |
| reb | 18 | 198 | 198 | 0 | 0 | 0 |
| ast | 9 | 244 | 244 | 0 | 2 | 0 |
| ast | 18 | 198 | 198 | 1 | 1 | 1 |
| fg3m | 9 | 244 | 244 | 0 | 0 | 0 |
| fg3m | 18 | 198 | 198 | 0 | 0 | 0 |
| stl | 9 | 244 | 244 | 0 | 0 | 0 |
| stl | 18 | 198 | 198 | 0 | 0 | 0 |
| blk | 9 | 244 | 244 | 1 | 1 | 1 |
| blk | 18 | 198 | 198 | 0 | 0 | 0 |

- **Planted reconstruction:** on one planted view (pra, 9 games, 2016-12-12, 218 players, 3 planted), `cb_test_view()` run on the planted data gives the same p-values and listed set as the reconstruction: yes. Shown failing once (one p doubled): caught yes.
- **Hand-check** (`change_board_handcheck.csv`): 30 listed real-order rows drawn with seed 613 from the committed event list; read 30 of 30 drawn, from the raw box rows printed by `tools/change_board_handcheck.R` (reader: the implementing agent session, not the owner). 29 of 30 correct; 1 false positive: a player listed for a fall in threes made per minute who made one three all season; the small p comes from his minutes per game rising, not from threes (see Limits). Every recent window held exactly the player's last n played regular-season games; did-not-play rows and All-Star and Rising Stars games were left out. False negatives were not checked.
- **Render check:** `Rscript tools/change_board_render.R --check` re-renders this file and the PR body from the committed JSON and CSVs; `--selftest` shows it failing on a changed figure, a typed number, a missing key and a bad literal class.
- **Independent review:** the review and its re-review are in `change_board_review.md` (verdict: the write-up stands), both before the fixed-minutes check was added; the fixed-minutes check has its own section there, "Review of the fixed-minutes check".
- **Fixed-minutes check, second derivation:** `tools/change_board_minutes_rederive.R` recomputes the per-view means, the verdict, the total listed, each season left out, the paired ratios and the listed-row counts from the committed CSVs with separate code, and they match `change_board_minutes_results.json`. Shown failing once (one listed added to one night): `--selftest` reports the check failed. It re-aggregates the CSVs only; it does not recompute any night's list on a second path. The reviewer's independent reimplementation (own redistribution, eligibility, shuffles and Benjamini-Hochberg; `change_board_review.md`, "Review of the fixed-minutes check") covers one view-night: 2018-02-13, reb 18 games.
- **Fabrication guard:** not scanned. The aggregator's `check_fabrication_idioms.mjs` selects R files that write published web data, pipeline stages and `build_*`/`export_*` files; run on a copy of the study files it selected none ("No target R files found"). Nothing here writes to `web/public/data`.
- **Look-ahead test:** not applicable; nothing is tuned or predicted.

## Data quality

Per season, from `hp_clean_box()`:

| Season | Raw rows | Regular-season rows | Played rows | Exact copies dropped | Rows kept | Players | Games | First date | Last date | Player twice on a date | Most minutes | Negative stats | Points below three times threes | Rows without a name |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2017 | 33631 | 31584 | 26027 | 0 | 26027 | 486 | 1229 | 2016-10-25 | 2017-04-12 | 0 | 52 | 0 | 0 | 0 |
| 2018 | 33119 | 31009 | 25981 | 0 | 25981 | 540 | 1229 | 2017-10-17 | 2018-04-11 | 0 | 52 | 0 | 0 | 0 |
| 2019 | 32985 | 30865 | 26016 | 28 | 25988 | 530 | 1229 | 2018-10-16 | 2019-04-10 | 0 | 56 | 0 | 0 | 0 |
| 2021 | 31593 | 28906 | 22969 | 0 | 22969 | 540 | 1080 | 2020-12-22 | 2021-05-16 | 0 | 51 | 0 | 0 | 0 |
| 2022 | 33880 | 31353 | 25955 | 0 | 25955 | 605 | 1230 | 2021-10-19 | 2022-04-10 | 0 | 57 | 0 | 0 | 0 |
| 2023 | 34057 | 31575 | 25818 | 0 | 25818 | 539 | 1230 | 2022-10-18 | 2023-04-09 | 0 | 55 | 0 | 0 | 0 |
| 2024 | 35028 | 32552 | 26309 | 0 | 26309 | 571 | 1231 | 2023-10-24 | 2024-04-14 | 0 | 54 | 0 | 0 | 0 |
| 2025 | 35250 | 32662 | 26231 | 0 | 26231 | 569 | 1231 | 2024-10-22 | 2025-04-13 | 0 | 53 | 0 | 0 | 0 |
| 2026 | 34883 | 32294 | 26565 | 0 | 26565 | 582 | 1231 | 2025-10-21 | 2026-04-12 | 0 | 52 | 0 | 0 | 0 |

No missing values in the fields used (the loader stops on any), no player twice in one game, no negative stats, no row with fewer points than three times its threes. One season had exact duplicate rows (dropped). The 2021 season (2020-21) has fewer games by schedule. Rows without a name are kept (the id is what counts).

## Findings

### Primary: shuffled seasons (no change)

| Stat | Window | Nights | Mean listed a night | 95% interval, season blocks | 95% interval, season-month blocks | Nights with anyone | Most in a night | Players tested a night (mean) |
|---|---|---|---|---|---|---|---|---|
| pra | 9 | 100 | 0.15 | 0.06 to 0.26 | 0.05 to 0.27 | 11 of 100 | 3 | 216 |
| pra | 18 | 100 | 0.12 | 0.04 to 0.19 | 0.04 to 0.22 | 10 of 100 | 3 | 175 |
| pts | 9 | 100 | 0.09 | 0.02 to 0.17 | 0.04 to 0.15 | 8 of 100 | 2 | 216 |
| pts | 18 | 100 | 0.07 | 0.01 to 0.15 | 0.02 to 0.14 | 6 of 100 | 2 | 175 |
| reb | 9 | 100 | 0.14 | 0.05 to 0.24 | 0.06 to 0.23 | 11 of 100 | 4 | 216 |
| reb | 18 | 100 | 0.08 | 0.03 to 0.14 | 0.03 to 0.14 | 7 of 100 | 2 | 175 |
| ast | 9 | 100 | 0.16 | 0.08 to 0.26 | 0.07 to 0.27 | 13 of 100 | 4 | 216 |
| ast | 18 | 100 | 0.17 | 0.07 to 0.31 | 0.08 to 0.28 | 14 of 100 | 3 | 175 |
| fg3m | 9 | 100 | 0.15 | 0.09 to 0.21 | 0.07 to 0.24 | 11 of 100 | 2 | 216 |
| fg3m | 18 | 100 | 0.08 | 0.02 to 0.16 | 0.01 to 0.16 | 6 of 100 | 2 | 175 |
| stl | 9 | 100 | 0.19 | 0.10 to 0.29 | 0.11 to 0.28 | 16 of 100 | 2 | 216 |
| stl | 18 | 100 | 0.18 | 0.08 to 0.28 | 0.07 to 0.31 | 11 of 100 | 3 | 175 |
| blk | 9 | 100 | 0.10 | 0.03 to 0.19 | 0.02 to 0.21 | 7 of 100 | 3 | 216 |
| blk | 18 | 100 | 0.07 | 0.03 to 0.12 | 0.03 to 0.12 | 7 of 100 | 1 | 175 |

pass: 1 or fewer listed a night in every view. No view comes near the bar: the largest mean is 0.19 and the largest upper interval end 0.31.

### Check: three-game runs

| Stat | Window | Mean listed, three-game runs | Three-game runs minus single games | 95% interval, season blocks | 95% interval, season-month blocks |
|---|---|---|---|---|---|
| pra | 9 | 0.11 | -0.04 | -0.17 to 0.07 | -0.17 to 0.07 |
| pra | 18 | 0.22 | +0.10 | -0.02 to 0.22 | -0.06 to 0.26 |
| pts | 9 | 0.17 | +0.08 | -0.06 to 0.22 | -0.03 to 0.20 |
| pts | 18 | 0.22 | +0.15 | 0.06 to 0.23 | 0.04 to 0.27 |
| reb | 9 | 0.11 | -0.03 | -0.13 to 0.07 | -0.14 to 0.09 |
| reb | 18 | 0.16 | +0.08 | 0.01 to 0.15 | -0.01 to 0.18 |
| ast | 9 | 0.22 | +0.06 | -0.13 to 0.25 | -0.11 to 0.22 |
| ast | 18 | 0.13 | -0.04 | -0.24 to 0.13 | -0.18 to 0.11 |
| fg3m | 9 | 0.12 | -0.03 | -0.13 to 0.06 | -0.15 to 0.07 |
| fg3m | 18 | 0.35 | +0.27 | 0.15 to 0.41 | 0.08 to 0.48 |
| stl | 9 | 0.14 | -0.05 | -0.17 to 0.05 | -0.15 to 0.05 |
| stl | 18 | 0.13 | -0.05 | -0.18 to 0.06 | -0.22 to 0.11 |
| blk | 9 | 0.10 | +0.00 | -0.09 to 0.09 | -0.11 to 0.10 |
| blk | 18 | 0.15 | +0.08 | -0.03 to 0.23 | -0.01 to 0.20 |

the two no-change runs differ by 1 or less a night in every view (largest difference 0.27). In a few views the interval lies above zero: keeping short streaks together lets slightly more players through, as expected when games next to each other are alike, but every three-game-run mean stays under the bar.

### Check: each season left out

| Season left out | Highest view mean | In view | Views above the bar |
|---|---|---|---|
| 2017 | 0.21 | stl 9 | 0 |
| 2018 | 0.19 | stl 9 | 0 |
| 2019 | 0.19 | stl 18 | 0 |
| 2021 | 0.21 | stl 9 | 0 |
| 2022 | 0.18 | ast 18 | 0 |
| 2023 | 0.20 | stl 18 | 0 |
| 2024 | 0.19 | ast 18 | 0 |
| 2025 | 0.20 | stl 9 | 0 |
| 2026 | 0.20 | stl 18 | 0 |

every view stays at or under 1 with any one season left out.

### Secondary: the real games

| Stat | Window | Nights | Mean listed a night | 95% interval, season blocks | Median | Range | Nights with anyone | Median listed change per thirty-six minutes (the planted size) | No-change mean / real mean, same nights (added after the run, exploratory) |
|---|---|---|---|---|---|---|---|---|---|
| pra | 9 | 53 | 0.85 | 0.50 to 1.17 | 0 | 0 to 7 | 20 of 53 | 10.08 | 0.20 |
| pra | 18 | 53 | 1.98 | 1.09 to 2.85 | 0 | 0 to 15 | 25 of 53 | 8.16 | 0.05 |
| pts | 9 | 53 | 0.51 | 0.24 to 0.79 | 0 | 0 to 6 | 13 of 53 | 8.65 | 0.19 |
| pts | 18 | 53 | 1.43 | 1.02 to 1.85 | 0 | 0 to 12 | 20 of 53 | 6.59 | 0.04 |
| reb | 9 | 53 | 0.40 | 0.30 to 0.50 | 0 | 0 to 3 | 17 of 53 | 4.03 | 0.43 |
| reb | 18 | 53 | 0.79 | 0.34 to 1.25 | 0 | 0 to 7 | 15 of 53 | 3.02 | 0.02 |
| ast | 9 | 53 | 1.08 | 0.71 to 1.43 | 0 | 0 to 10 | 16 of 53 | 2.84 | 0.25 |
| ast | 18 | 53 | 2.21 | 1.50 to 3.17 | 1 | 0 to 23 | 27 of 53 | 2.37 | 0.06 |
| fg3m | 9 | 53 | 0.30 | 0.17 to 0.45 | 0 | 0 to 4 | 12 of 53 | 1.90 | 0.62 |
| fg3m | 18 | 53 | 0.49 | 0.23 to 0.76 | 0 | 0 to 6 | 14 of 53 | 1.53 | 0.15 |
| stl | 9 | 53 | 0.23 | 0.07 to 0.41 | 0 | 0 to 3 | 9 of 53 | 1.78 | 0.58 |
| stl | 18 | 53 | 0.11 | 0.04 to 0.19 | 0 | 0 to 2 | 5 of 53 | 1.35 | 1.50 |
| blk | 9 | 53 | 0.26 | 0.15 to 0.39 | 0 | 0 to 4 | 10 of 53 | 1.26 | 0.14 |
| blk | 18 | 53 | 0.30 | 0.17 to 0.44 | 0 | 0 to 3 | 11 of 53 | 0.80 | 0.19 |

By month, all views pooled (month number; the 2020-21 season ran into May):

| Month | Nights | View-nights | Median listed per view-night | Range | Mean |
|---|---|---|---|---|---|
| 01 | 13 | 182 | 0 | 0 to 6 | 0.62 |
| 02 | 9 | 126 | 0 | 0 to 9 | 0.86 |
| 03 | 11 | 154 | 0 | 0 to 23 | 1.82 |
| 04 | 3 | 42 | 1 | 0 to 8 | 1.26 |
| 05 | 1 | 14 | 0 | 0 to 5 | 1.29 |
| 11 | 8 | 112 | 0 | 0 to 0 | 0.00 |
| 12 | 8 | 112 | 0 | 0 to 2 | 0.07 |

lists players on real games. Counts grow through the season as windows fill with games: in November nothing is listed on any night, and in December almost nothing. The last column (added after the run, exploratory) divides the shuffled-season mean by the real-game mean on the same 53 nights. It is a rough guide to how much of a list could be there by chance, not a measured false share. It is above one for steals over 18 games (1.50) and 0.58 for steals over 9; it is smallest for points + rebounds + assists, points, rebounds and assists over the longer window. The design's anti-goal is a board with more than about one in ten listed players there by chance; by this guide 10 of 14 views are above that (see the Answer).

### Secondary: dating planted changes

| Stat | Window | Planted size per thirty-six minutes | Planted | Listed in the planted direction | Median error (games) | Ninetieth percentile (games) |
|---|---|---|---|---|---|---|
| pra | 9 | 10.08 | 132 | 13 | 1.0 | 3.0 |
| pra | 18 | 8.16 | 105 | 18 | 1.0 | 7.3 |
| pts | 9 | 8.65 | 132 | 11 | 1.0 | 3.0 |
| pts | 18 | 6.59 | 105 | 7 | 1.0 | 5.4 |
| reb | 9 | 4.03 | 132 | 13 | 0.0 | 5.4 |
| reb | 18 | 3.02 | 105 | 14 | 1.0 | 8.8 |
| ast | 9 | 2.84 | 132 | 7 | 3.0 | 7.8 |
| ast | 18 | 2.37 | 105 | 14 | 1.0 | 5.0 |
| fg3m | 9 | 1.90 | 116 | 8 | 3.0 | 12.4 |
| fg3m | 18 | 1.53 | 99 | 7 | 3.0 | 10.2 |
| stl | 9 | 1.78 | 131 | 6 | 1.5 | 7.0 |
| stl | 18 | 1.35 | 105 | 4 | 11.0 | 18.7 |
| blk | 9 | 1.26 | 130 | 0 | none listed | none listed |
| blk | 18 | 0.80 | 104 | 2 | 11.0 | 19.0 |

Pooled: 124 of 1633 planted changes listed in the planted direction (0 in the other direction, 1509 not listed; 26 draws skipped for a zero rate before the start, 280 downward plants turned upward where the rate would have gone below zero). Median error 1 game (season blocks 1 to 2; season-month blocks 1 to 2, 33 blocks); ninetieth percentile 8.7 games (season blocks 6.0 to 14.8; season-month blocks 5.0 to 13.9). Exact in 35, within three games in 91, within seven in 110. Display rule: **date**; the whole interval of the median is inside "three games or fewer". The true start fell inside the shown range in 60 of 124 (exploratory), so the range is narrower than a reader might assume.

### Exploratory

- Real-order listed rows with a zero rate on one side: 16 of 580 (11 blocks, 5 threes). Counted after the hand-check found one; not pre-set.
- Real-order listed rows dated by `cb_start()`: 580, median 17 games since the estimated start. The event list with dates is `change_board_dating_real.csv`.

Event lists: `change_board_nightly_counts.csv` (every view and night of all three runs), `change_board_listed_real.csv` (every listed real-order row), `change_board_dating_real.csv`, `change_board_planted.csv`.

## Fixed-minutes check

Rules Amendment 1, approved by the owner after the first run. It was written and committed before the check computed anything on real data, but after the whole first run, the addendum and the review had been seen. Commit time: 00:36:02 (the amendment's own text gives a later time, written before the commit; the rules are not edited after the fact). Script: `tools/change_board_minutes_check.R`. Source commit: `2c7b6eb5e95d07c4fb53674b0eb18942193dff3a`. Run: 2026-12-22, 19.5 minutes on 4 R processes.

- **Question:** when a player's per-minute level never changes but his minutes do (his real role), how often does the board list him?
- **Data:** each player keeps his real games, dates and minutes in real order. For each stat, his season total is shared out over his games in proportion to his minutes, as one multinomial draw per player-season per stat (seed from 613, per season, as set in the amendment). His per-minute level is then the same in every game in expectation, so anything listed is a role change or chance.
- **Views and nights:** the six kept stats (steals dropped by the owner) over 9 and 18 games, on the shuffled-season primary's nights (1200 view-nights; 228 of them tested nobody and count as zero). Board: `cb_test_view()` unchanged.
- **Pre-set bar:** mean listed per view per night of 1 or less in every view, with intervals from season and season-month blocks and each season left out in turn.

**Result: pass: 1 or fewer listed a night in every view.** The busiest view is reb 18 games at 0.20 a night; the highest upper end of any view's 95% interval is 0.47 (optimistic interval: 9 season blocks). Over all views, 119 of 1200 view-nights listed anyone, 142 listed rows in all. Each season left out: the highest view mean is 0.23, and no view goes above the bar. The busiest view's mean rests on one night of one redistribution draw: 2018-02-13 listed 10, against 10 over the other 99 nights; without that night the mean is 0.10. The intervals resample nights, not draws, so they do not carry draw-to-draw variation. The pass does not depend on that night. Meaning: a role change alone rarely gets a player listed in absolute terms (at most 0.20 a night, and in 10 of 12 views no more than 0.04 a night above the shuffled-season mean for the same view), but in 8 of 12 views such listings would be more than one in ten of what the board lists on real games, including 3 of the 18-game views (reb, fg3m, blk) (secondary (a) below; the shuffled-season comparison was added in the fix round, exploratory).

| Stat | Window | Nights | Mean listed a night | 95% interval, season blocks | Season-month blocks | Nights with anyone | Most on one night | Fixed-minutes mean / real mean, same nights |
|---|---|---|---|---|---|---|---|---|
| pra | 9 | 100 | 0.12 | 0.07 to 0.18 | 0.05 to 0.19 | 11 | 2 | 0.13 |
| pra | 18 | 100 | 0.06 | 0.02 to 0.11 | 0.01 to 0.12 | 6 | 1 | 0.02 |
| pts | 9 | 100 | 0.08 | 0.04 to 0.13 | 0.03 to 0.13 | 8 | 1 | 0.15 |
| pts | 18 | 100 | 0.11 | 0.05 to 0.16 | 0.05 to 0.18 | 10 | 2 | 0.09 |
| reb | 9 | 100 | 0.13 | 0.07 to 0.20 | 0.06 to 0.20 | 11 | 2 | 0.29 |
| reb | 18 | 100 | 0.20 | 0.04 to 0.47 | 0.04 to 0.45 | 10 | 10 | 0.21 |
| ast | 9 | 100 | 0.10 | 0.05 to 0.15 | 0.04 to 0.18 | 8 | 2 | 0.09 |
| ast | 18 | 100 | 0.13 | 0.07 to 0.19 | 0.05 to 0.22 | 10 | 2 | 0.08 |
| fg3m | 9 | 100 | 0.13 | 0.06 to 0.18 | 0.06 to 0.21 | 11 | 2 | 0.31 |
| fg3m | 18 | 100 | 0.17 | 0.09 to 0.25 | 0.09 to 0.25 | 16 | 2 | 0.35 |
| blk | 9 | 100 | 0.09 | 0.05 to 0.13 | 0.04 to 0.15 | 9 | 1 | 0.36 |
| blk | 18 | 100 | 0.10 | 0.03 to 0.20 | 0.04 to 0.16 | 9 | 2 | 0.19 |

- **Secondary (a), the "about one in ten" guide:** the fixed-minutes mean on the 53 real-game nights divided by the real-games mean there. 8 of 12 views are above one in ten (from 0.02 to 0.36; highest for blocks over the shorter window and threes over both). Like the shuffled-season ratio, this is a rough guide, not a measured share of the real listings.
- **Secondary (b), the listed rows:** of the 142 rows listed here, 10 have a change in minutes per game of 8 or more and 15 have a zero rate on one side. Event lists: `change_board_minutes_nightly_counts.csv`, `change_board_minutes_listed.csv`.

## What could be shown

A recommendation for the owner, not a change: the no-change bar is met in every view, so the board can go ahead to the page task if the owner agrees. Dates could be shown as dates ("since about" a date) with the range. Things for the owner to weigh first: by the rough guide above, every view over the shorter window and three over the longer one may carry more than one chance listing in ten (steals over the longer window lists more on shuffled seasons than on real games); the range beside the date held the true start in about half of the planted cases; and a role change can be listed (below). Current season only.

## Limits

- **Role changes.** The shuffle test asks whether a player's games (stat and minutes together) are interchangeable. A shift in minutes per game alone breaks that, whatever the per-minute level does; with a rare stat a handful of events can then give a very small p (the hand-check's false positive: one three-pointer all season). Measured scope (added after the run, exploratory): 43 of 580 listed real-order rows have a change in minutes per game of 8 or more, and 16 have a zero rate on one side. Both no-change runs move minutes together with the stats, so neither tests the design's anti-goal "a role change presented as better play". The fixed-minutes check (section above, rules Amendment 1) now tests this: with real minutes kept and a constant per-minute level, no view goes above the bar. Such listings are rare in absolute terms (at most 0.20 a night, and in 10 of 12 views no more than 0.04 a night above the shuffled-season mean for the same view), but in 8 of 12 views such listings would be more than one in ten of what the board lists on real games, including 3 of the 18-game views (reb, fg3m, blk).
- Most planted changes of the typical listed size are not listed, whether the true start is inside the window (61 of 719) or before it (63 of 914; added after the run, exploratory). The dating error describes the listed ones only. The planted size is the median of listed real changes, which are selected for being large, so it may run high.
- Near the false-alarm cut, whether a player is listed depends on the shuffle draws (the second derivation found three such rows on one night). Production seeds by date, so a rebuild is stable.
- Nights were thinned (every 14 and 28 days, not seven); the means are over fewer nights than the design named.
- Nine season blocks: season-block intervals are optimistic.
- The data do not record injuries, rest or role decisions; the board cannot say why a level moved.

## Not checked

- False negatives (real changes the board missed) on the real games: no near-miss set was read.
- The hand-check reader is an agent session, not the owner; totals were summed by the listing script.
- The production seed and the page; the dating range's coverage was not a pre-set check.
- The fixed-minutes check's listed rows were not hand-checked. It holds each player's per-minute level constant across the whole season, so it does not test a role change that comes with a real change in level.
- The fabrication guard did not scan the study files (outside its selection).
- The fixed-minutes check was reviewed in `change_board_review.md`, section "Review of the fixed-minutes check"; only one of its view-nights was recomputed on an independent path.

## Reproduce

`HP_BOX_DIR=<folder of player_box_*.rds> Rscript tools/change_board_study.R` from the repo root (about 67 minutes; per-season intermediate files go to `cache/change_board_study/<commit>/`). Smoke run on made-up seasons: set `CB_SYNTHETIC` (to one) and `CB_N_BOOT` (a small count), then `Rscript tools/change_board_study.R`. Then `tools/change_board_rederive.R`, `tools/change_board_handcheck.R`, and `tools/change_board_render.R --check`. Fixed-minutes check: `HP_BOX_DIR=<folder> Rscript tools/change_board_minutes_check.R` (about 20 minutes), then `Rscript tools/change_board_minutes_rederive.R`.
