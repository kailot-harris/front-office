# End-of-period 3-point attempts and heaves (kailot-harris/front-office#476)

Skill: stat-study v1.2. Source commit: `3ae529c15a9d22570c2a28b8e63fe151f89d47ba`. Script: `tools/end_of_period_three_study.R`.
Results: `docs/research/end_of_period_three_study_results.json`.
Event tables: `docs/research/end_of_period_three_attempts.csv` (`7,027` rows) and `docs/research/end_of_period_held_possessions.csv` (`4,033` rows).
Hand-check verdicts: `docs/research/end_of_period_three_handcheck.csv` (`70` items).
Research only: nothing here changes the pipeline or the site.

## Answer

NBA teams attempted Q1-Q3 rule-eligible heaves (`<= 3.0` s left, `36+` ft, backcourt origin) nearly twice as often after the 2025-26 heave rule as before it, rising from `612` in `1,231` games (`49.7` per 100 games, 95% game-block bootstrap interval `46.1 to 53.4`) in 2024-25 to `1,065` in `1,230` games (`86.6` per 100 games, `82.2 to 91.1`; ratio `1.74x`, `1.60 to 1.91`) in 2025-26 and `341` in `396` games (`86.1` per 100 games, `78.5 to 93.4`; ratio `1.73x`, `1.56 to 1.95`) in 2026-27 through 2026-12-16, while `1.0 to 5.0` s Q1-Q3 held-ball period endings fell from `687` (`55.8` per 100 games, `52.1 to 59.5`) to `443` (`36.0` per 100 games, `32.9 to 39.1`; ratio `0.65x`, `0.57 to 0.72`) and `190` (`48.0` per 100 games, `41.7 to 54.3`). In clean Q1-Q3 backcourt possessions starting with `1.0 to 3.0` s left, teams heaved from `36+` ft on `449` of `1,235` possessions (`36.4%`, `33.8 to 39.0`) before the rule vs `674` of `1,190` (`56.6%`, `53.6 to 59.6`) in 2025-26 and `193` of `389` (`49.6%`, `44.4 to 54.9`) in 2026-27.

Across all three seasons in Q1-Q3, about **1 in 32** attempts from `36+` ft went in (`64` of `2,049`, `3.12%`, `2.42 to 3.90`; **`0.094` points per attempt**, `0.073 to 0.117`), splitting sharply between `36-46` ft heaves (**1 in 13**: `42` of `558`, `7.53%`, `5.35 to 9.80`; **`0.226` PPA**, `0.160 to 0.294`) and `47+` ft backcourt shots (**1 in 68**: `22` of `1,491`, `1.48%`, `0.93 to 2.09`; **`0.044` PPA**, `0.028 to 0.063`), versus `0.494` PPA (`0.421 to 0.565`, `136` of `826`, `16.46%`) at `28-35` ft and `0.787` PPA (`0.745 to 0.832`, `859` of `3,273`, `26.25%`) within `27` ft.

Verdicts:
- **Player heave make rate: do not rank.** Individual players make `0 to 4` heaves in an entire season; there is no curve to draw. Report plain counts only.
- **Player Q1-Q3 heave volume per game (`36+` ft): early read after `24` to `32` games per half (`48` to `64` games played); hidden in 2026-27 today.** Pooled 2024-26 reaches plain split-half `r >= 0.5` at `24` games per half (`r = 0.515`, bootstrap crossing `16 to 36`; Spearman-Brown `0.680`) and 2025-26 alone reaches `0.5` at `32` games per half (`r = 0.546`; SB `0.707`), never crossing `0.7` in either season. At the 2026-12-16 cutoff, no 2026-27 player has played more than `29` games (`~14` per half), so player heave rates stay hidden today.
- **Player defensive-rebound holds and team heave/hold rates: do not rank (hidden).** Player defensive-rebound holds peak at `3 to 4` per season; once season totals are centered for the 2025-26 rule jump, team Q1-Q3 heaves per game (`max r = 0.388`), held balls per game (`max r = 0.298`), and heave share (`max r = 0.360`) all stay below `0.5`, and 2025-26 team heave counts (`dispersion = 1.28`, `p = 0.143`) resemble pure Poisson chance (`78.4%` chance variance).

## Question

How often do NBA teams attempt an end-of-period 3-point shot or heave when they could vs holding the ball, what is each distance band worth in points per attempt, who takes them vs declines them (and how reliable are those differences), and how did behaviour shift after the 2025-26 end-of-period heave rule took effect?

Units of analysis:
- One end-of-period 3-point attempt (`clock <= 5.0` s, wide frame) for make rates and points per attempt.
- One period ending (`11,571` regular-season periods across three seasons) and one qualifying backcourt opportunity for attempt-vs-hold shares.
- One player-season and one team-season for split-half reliability (`set.seed(476)`).

Population: NBA regular-season games in ESPN play-by-play across 2024-25 (completed, before the rule), 2025-26 (completed, first season under the rule), and 2026-27 through `2026-12-16` (in progress, held out of reliability fitting and reported separately). Playoff, Play-In, and All-Star exhibition games are excluded and counted below.

## Data

**Source and cache setup.** ESPN play-by-play loaded via `load_pbp_season_cached()` (`pbp_cache_utils.R`) using hoopR season end years:
- `2024-25` (`nba_pbp_2025.rds`, `170` columns): fetched once via `hoopR::load_nba_pbp(seasons = 2025)` into this worktree's `cache/` only (`624,997` rows).
- `2025-26` (`nba_pbp_2026.rds`, `68` columns) and `2026-27` (`nba_pbp_2027.rds`, `170` columns): copied read-only from the primary checkout into this worktree's `cache/` (`642,472` and `195,701` rows). The 2026-27 cutoff `EOP_CUTOFF = 2026-12-16` prevents refetches on reruns.

**Rows in, dropped, and kept:**

| Season | Rows in | Playoffs dropped | Play-In dropped | All-Star dropped | Duplicates dropped | Regular-season rows kept | Games kept | Date span |
|---|---|---|---|---|---|---|---|---|
| 2024-25 | 624,997 | 40,120 | 2,892 | 359 (3 games: `CAN`, `CHK`, `KEN`, `SHQ`) | 0 | 581,626 | 1,231 | 2024-10-22 to 2025-04-13 |
| 2025-26 | 642,472 | 41,682 | 2,967 | 544 (4 games: `STARS`, `STRIPES`, `WORLD`) | 2 | 597,277 | 1,230 | 2025-10-21 to 2026-04-12 |
| 2026-27 | 195,701 | 0 | 0 | 0 | 0 | 195,701 | 396 | 2026-10-20 to 2026-12-16 |

Notes on game counts: both completed seasons include the NBA Cup Championship game (`MIL` vs `OKC` in 2024-25 and `NYK` vs `SAS` in 2025-26, giving those pairs `83` games); `2025-26` has `1,230` instead of `1,231` games present in the ESPN cache (`CHI` and `LAC` appear in `81` games rather than `82`, with one regular-season meeting missing from the cache).

**Comparability across seasons (critical schema and timing differences):**
1. **New `"Heave Jump Shot"` label in 2025-26 and 2026-27 (misses only).** Zero rows carry `"Heave Jump Shot"` in 2024-25 (`0`), compared with `1,099` rows in 2025-26 and `357` in 2026-27 (`0` made in either season; made heaves remain typed `"Jump Shot"`, `"Jump Shot Bank"`, or `"Pullup Jump Shot"`). All `"Heave Jump Shot"` rows retain the individual shooter in `athlete_id_1` and `points_attempted = 3` in PBP (ESPN does not blank out the shooter to a team ID despite the NBA box-score rule), so player volume counts remain complete. However, `"Heave Jump Shot"` text omits shot distance (`-foot`) on unblocked shots and tags `11` attempts in 2025-26 and `2` in 2026-27 whose raw court coordinates sit inside `36` ft, including one `14-foot` blocked shot (`2026:401810549:2:328`). Band classification therefore relies on raw court coordinates rather than ESPN's type label.
2. **Column schema gap.** `nba_pbp_2026.rds` (`68` columns) omits `order_index` and `is_end_period_heave`, both present in 2024-25 and 2026-27 (`170` columns). All seasons share `game_play_number`, `sequence_number`, `points_attempted`, `clock_display_value`, `coordinate_x_raw`, and `coordinate_y_raw`, with **zero missing values** on any shooting play across all three seasons.
3. **2024-25 sub-second clock quantization.** For clock displays `<= 5.0` s in 2024-25, only tenths `.0`, `.1`, and `.2` appear (zero `.3` to `.9` timestamps), whereas 2025-26 and 2026-27 record every tenth `.0` to `.9`. Since `0.5 to 0.9` s period endings only register as non-zero in 2025-27 (`0` such held rows in 2024-25 vs `198` Q1-Q3 / `247` total in 2025-26 and `52` Q1-Q3 / `64` total in 2026-27), the primary `"could have attempted"` held-ball threshold is **`>= 1.0` s remaining** (with `>= 0.5` s and `>= 2.0` s reported as sensitivity).
4. **Shooter names on 2025-26 FGAs.** `athlete_id_1` is non-missing on all `220,290` FGAs in 2025-26, but `athlete_name_1` is `NA` on `28` FGAs (`8` 3PAs, e.g., Lachlan Olbrich `5107156`). No row was dropped or imputed; shooter names fall back deterministically to parsing `"<Name> makes/misses ..."` or `"blocks <Name>'s"` from the play text.

## Method

**Unclamped court coordinates and distance bands (`build_shot_chart_dataset.R` frame without 47-ft clamp).** Using raw hoopR coordinates:
- `x_ft = coordinate_x_raw - 25.0`, `y_ft = coordinate_y_raw + 4.0`, rim at `(0, 5.25)`, distance `dist_ft = sqrt(x_ft^2 + (y_ft - 5.25)^2)`, `dist_round = round(dist_ft)`.
- Bands: `normal_three` (`<= 27` ft), `deep_three` (`28 to 35` ft), `heave` (`36 to 46` ft), `backcourt` (`47+` ft). Combined `36+` ft matches the NBA center-circle-extended boundary (~`35.75` ft) and avoids clamping full-court shots.

**End-of-period wide frame and clock sensitivity.**
- Wide frame: every 3-point attempt (`shooting_play`, not Free Throw, `points_attempted == 3`) with `clock_s <= 5.0` s (`7,027` rows; an expanded `<= 5.5` s pool is also extracted for `+/- 0.5` s sensitivity around `3.0` s and `5.0` s: `2.5 / 3.0 / 3.5` and `4.5 / 5.0 / 5.5`).
- Q1-Q3 periods are analyzed separately from Q4 and overtime (`Q4/OT`). Within `Q4/OT`, attempts and held possessions are split by whether `abs(score_team_before - score_opp_before) <= 3` (one-possession game) vs `> 3` points.

**Backcourt-origin inference (`nba_heave_rule_eligible`).** Walking backward from the target event in play order within the same period (skipping substitutions, instant replays, coach/ref reviews, official timeouts, technicals, defensive goaltending notices, no-turnover notes, delays, and ejections):
- If a team timeout occurred in Q4 or OT at `clock_s <= 120` s between that preceding substantive event and the target event (`timeout_advanced = TRUE`), the ball could advance to the frontcourt (`backcourt_origin = FALSE`). No timeout-advance applies in Q1-Q3 or above `2:00` of Q4/OT.
- Otherwise, `backcourt_origin = TRUE` when the preceding substantive event starts possession on a change-of-end event — `opp_score` (opponent `scoring_play`), `def_rebound` (same-team `"Defensive Rebound"`), or `opp_turnover` (opponent `"Turnover"`, `"Traveling"`, `"Offensive Foul"`, or `"Offensive Charge"`) — AND elapsed game clock from that origin event is `<= 8.0` s (the NBA 8-second backcourt rule). Offensive rebounds, jump balls, and non-turnover fouls/violations start frontcourt or stoppage resets (`backcourt_origin = FALSE`).
- Under the 2025-26 NBA rule: `nba_heave_rule_eligible = (period <= 3) & (clock_s <= 3.0) & (dist_round >= 36) & backcourt_origin`.
- Also recorded (`and_one_ft`): `"Free Throw - 1 of 1"` or `"Free Throw - Flagrant 1 of 1"` by the same side within the next `6` period rows after a made 3PA (`0` on any `36+` ft heave across all `2,196` `36+` ft attempts; `18` across closer `<= 35` ft EOP 3PAs). Points per attempt here are field-goal PPA (`3 * made / attempts`, excluding rare closer-range bonus free throws for clean cross-band comparison).

**Period-ending held-ball possessions (`R/live_possession.R`).** Using `possession_states()`, each regular-season period (`4,988` in 2024-25, `4,982` in 2025-26, `1,601` in 2026-27) is classified by finding the last non-Free-Throw FGA at `<= 5.0` s in active period rows (`End Period` / `End Game` excluded) and reading the final non-substitution/review possession state `st_end`. A period ends in a **held ball** (`held_poss`, `4,033` exported at `time_left_s >= 0.5` s; `3,722` at primary `>= 1.0` s) when either: (a) a `<= 5.0` s FGA occurs and `st_end` ends with the other side (`after_opp_fg`), or (b) zero FGAs occur in `<= 5.0` s, `st_end` ends in `"home"` or `"away"`, and that team shoots no `<= 5.0` s free throw from that possession start onward (`no_fg_5s`), with `time_left_s >= 0.5` s on the clock at the start of that terminal possession. Late Q1-Q3 backcourt opportunities (`bc3` for `1.0 to 3.0` s, `bc5` for `1.0 to 5.0` s) combine these held possessions (`backcourt_origin == TRUE`) with `<= 5.0` s FGAs (`2PA`, closer `3PA <= 35` ft, `heave 36+` ft) whose origin event fell in `1.0 to 3.0` s (`1.0 to 5.0` s) with `backcourt_origin == TRUE`.

**Intervals and reliability (`leader_reliability_study.R` protocol).**
- Headline rates per 100 games, opportunity shares, period-vs-period ratios, and band PPA/FG% use **95% percentile game-block bootstrap intervals** (`1,000` resamples over whole games, `set.seed(476)`), preserving within-game clustering across Q1-Q3 and periods. Wilson 95% intervals are computed alongside in the JSON (`ppa_table`) as an unclustered proportion check.
- Split-half reliability splits each player-season and team-season's games odd/even in `(game_date, game_id)` order across grid `n = 8, 12, ..., 40` games per half (`>= 30` units per grid point), applying owner bars (2026-12-09) **`0.7` ranked / `0.5` early read / `< 0.5` hidden** to the **plain Pearson `r` at `n` per half** (`minimum = n`, with Spearman-Brown `2r/(1+r)` labelled beside it), 1,000 unit-block bootstrap resamples, and a rest-of-season correlation check (`first n games` vs `remaining >= n`). Variance decomposition splits total `2n`-game variance into `Var_between = Cov(A, B)` and `Var_within_noise = 0.25 * Var(A - B)` alongside a 30-team Poisson dispersion test.

## Verification

**Second derivations.**
1. *CSV read-back (`csv_readback`):* Reading `end_of_period_three_attempts.csv` and `end_of_period_held_possessions.csv` back from disk reproduces exact in-memory row counts (`7,027` attempts, `1,253` makes; `4,033` held possessions, `3,722` at `>= 1.0` s) and physical line counts (`7,028` and `4,034` lines, zero embedded newlines).
2. *Period conservation (`period_conservation`):* Partitioning every regular-season period into `{ended on last shot/FT, held >= 0.5 s, held < 0.5 s, ended loose/no possession}` balances exactly in every season:
   - `2024-25`: `2,285 + 1,728 + 967 + 8 = 4,988` (`conserved = TRUE`).
   - `2025-26`: `2,640 + 1,722 + 620 + 0 = 4,982` (`conserved = TRUE`).
   - `2026-27`: `853 + 583 + 162 + 3 = 1,601` (`conserved = TRUE`).
3. *Distance and `hoopR` flag re-check (`distance_and_hoopr_recheck`):* On all `5,430` attempts whose ESPN text states `-foot`, raw coordinate distance matches text distance cleanly (`median coord minus text`: `-0.24` ft in 2024-25, `-0.20` ft in 2025-26, `-0.25` ft in 2026-27; max `|diff|` `1.83 to 2.03` ft; `2,619 / 2,698 = 97.07%`, `1,974 / 2,040 = 96.76%`, and `669 / 692 = 96.68%` exact distance-band agreement). Where `hoopr_is_eop_heave` exists, our Q1-Q3 rule finds `612` vs `hoopR` `550` in 2024-25 (`543` overlap) and `341` vs `hoopR` `342` in 2026-27 (`335` overlap).

**Hand-check against play text (`70` items, `docs/research/end_of_period_three_handcheck.csv`).** All `15` made `36+` ft heaves in 2026-27 (`14` in Q1-Q3 + `1` in Q4), a deterministic seeded random sample of `40` attempts across the 4 distance bands and 3 seasons (`random_40_across_bands_seasons`), and `15` boundary near-misses (`near_miss_15`: `8` `"Heave Jump Shot"` misses with coordinates `< 36` ft + `7` attempts at `5.1 to 5.4` s) were checked against surrounding play text:

| Sample set | Checked | 3PA confirmed | Distance band judged / unclear | Distance errors | Backcourt origin judged / unclear | Backcourt errors |
|---|---|---|---|---|---|---|
| All 2026-27 made `36+` ft heaves | 15 | 15 (0 errors) | 15 / 0 | 0 (`0%`) | 15 / 0 | 0 (`0%`) |
| Seeded random sample across bands & seasons | 40 | 40 (0 errors) | 28 / 12 | 0 (`0%`) | 40 / 0 | 1 (`2.5%`) |
| Boundary near-misses (`<36` ft Heave or `5.0-5.5` s) | 15 | 14 (1 error) | 10 / 5 | 1 (`10.0%`) | 15 / 0 | 0 (`0%`) |

Exact error and unclear cases:
- **Backcourt false positive (`1 of 40 = 2.5%`):** `2027:401909903:1:167` — Orlando committed a bad-pass out-of-bounds turnover inside Orlando's own backcourt at `0:1.8`, which gave Boston a frontcourt inbound for a 30-ft three `1.6` s later; our rule only checks turnover distance from the shooting team's basket and tagged it backcourt. No rule tweak was applied after drawing the sample, so the `2.5%` rate is unadjusted.
- **ESPN miscoded `"Heave Jump Shot"` (`1 of 15` near-misses):** `2026:401810549:2:328` was a `14-foot` blocked jumper tagged `"Heave Jump Shot"` with `points_attempted = 3`; keeping coordinate distance placed it in `normal_three` rather than `heave`, though ESPN's `pa=3` keeps it in the wider 3PA pool.
- **Boundary rounding (`1 of 10` judged near-misses):** `2026:401810654:3:497` reads `"36-foot"` blocked heave in text while coordinates measure `34.8` ft (`dist_round = 35`, `deep_three`), consistent with the `~3%` boundary rounding rate measured above across all `-foot` rows.
- **Unclear distances (`12` of `40` random, `5` of `15` near-misses):** `16` `"Heave Jump Shot"` misses and `1` 2024-25 running pullup omit `-foot` in text, leaving exact text distance unstated (`unclear`), even though coordinates (`28.2 to 78.4` ft) sit cleanly inside their bands.

## Data quality

- **Missing fields on FGAs:** `0` missing `points_attempted`, `0` missing coordinates, `0` unparseable clocks, and `0` missing `athlete_id_1` in all three seasons (`219,694`, `220,290`, and `69,667` FGAs). `athlete_name_1` is missing on `28` FGAs (`8` 3PAs) in 2025-26 only, handled by play-text name fallback.
- **Clock alignment check:** `0` disagreements `> 0.11` s between parsed `clock_display_value` and `start_quarter_seconds_remaining` in any season.
- **Duplicates and play ordering:** `0` duplicate `(game_id, sequence_number)` rows in 2024-25 and 2026-27; `2` duplicates dropped in 2025-26. Applying `pbp_apply_play_order` flags `1` game with a running-score decrease in 2024-25 (`401704805`, `12` rows from a stale timeout score) and `1` game in 2025-26 (`401810087`, `24` rows out of order between `sequence_number` and `game_play_number`); neither affects shot rows kept.

## Findings

### Q1 & Q4: Attempt vs hold behaviour (2024-25 before vs 2025-26 and 2026-27 after)

**League Q1-Q3 volume per 100 games and period-ending holds (`95%` game-block bootstrap):**

| Metric (Q1-Q3, unless noted) | 2024-25 Before (`1,231` g) | 2025-26 After (`1,230` g) | 2026-27 In progress (`396` g) | Ratio 2025-26 / 2024-25 |
|---|---|---|---|---|
| All EOP 3PAs `<= 5.0` s | `2,435` (`197.8`, `192.0 to 203.5`) | `2,784` (`226.3`, `220.3 to 232.2`) | `929` (`234.6`, `225.0 to 245.5`) | `1.14x` |
| Normal `<= 27` ft 3PAs | `1,416` (`115.0`, `110.2 to 120.0`) | `1,386` (`112.7`, `107.7 to 117.8`) | `471` (`118.9`, `110.4 to 127.8`) | `0.98x` (`0.92 to 1.04`) |
| Deep `28-35` ft 3PAs | `390` (`31.7`, `28.4 to 34.4`) | `325` (`26.4`, `23.8 to 28.9`) | `111` (`28.0`, `22.7 to 33.1`) | `0.83x` |
| Heave `36-46` ft 3PAs | `250` (`20.3`, `18.2 to 22.9`) | `211` (`17.2`, `15.0 to 19.3`) | `97` (`24.5`, `20.4 to 28.8`) | `0.84x` |
| Backcourt `47+` ft 3PAs | `379` (`30.8`, `27.8 to 33.7`) | `862` (`70.1`, `66.0 to 74.2`) | `250` (`63.1`, `56.6 to 70.7`) | **`2.28x`** (`2.04 to 2.56`) |
| All `36+` ft 3PAs | `629` (`51.1`, `47.4 to 54.8`) | `1,073` (`87.2`, `82.4 to 91.7`) | `347` (`87.6`, `80.3 to 95.5`) | `1.71x` |
| **NBA rule-eligible heaves** (`<=3` s, `36+` ft, backcourt) | **`612`** (`49.7`, `46.1 to 53.4`) | **`1,065`** (`86.6`, `82.2 to 91.1`) | **`341`** (`86.1`, `78.5 to 93.4`) | **`1.74x`** (`1.60 to 1.91`) |
| Held balls (`>= 1.0` s total) | `821` (`66.7`, `63.0 to 70.7`) | `573` (`46.6`, `43.2 to 50.2`) | `246` (`62.1`, `55.3 to 69.5`) | `0.70x` |
| **Held balls (`1.0 to 5.0` s window)** | **`687`** (`55.8`, `52.1 to 59.5`) | **`443`** (`36.0`, `32.9 to 39.1`) | **`190`** (`48.0`, `41.7 to 54.3`) | **`0.65x`** (`0.57 to 0.72`) |
| Held balls (`>= 0.5` s; non-comparable clock in 2024-25) | `821` (`66.7`, `62.8 to 70.8`) | `771` (`62.7`, `58.7 to 66.7`) | `298` (`75.3`, `68.2 to 82.3`) | `0.94x` |
| Held balls (`>= 2.0` s) | `480` (`39.0`, `35.8 to 42.2`) | `335` (`27.2`, `24.3 to 30.1`) | `152` (`38.4`, `33.1 to 44.2`) | `0.70x` |
| Q4/OT `36+` ft (comparison control) | `48` (`3.9`, `2.8 to 4.9`) | `65` (`5.3`, `4.1 to 6.6`) | `34` (`8.6`, `6.1 to 11.4`) | `1.36x` (`0.97 to 2.00`) |

Nearly the entire post-rule increase came from `47+` ft backcourt heaves in Q1-Q3 (`2.28x`), while normal `<= 27` ft threes stayed unchanged (`0.98x`). In 2026-27 through `12-16`, Q1-Q3 rule-eligible heaves hold steady (`86.1` per 100 games; ratio `1.73x`, `1.56 to 1.95` vs 2024-25).

**Outcome shares on qualifying Q1-Q3 backcourt possessions (`1.0 to 3.0` s and `1.0 to 5.0` s):**

| Backcourt opportunity frame (Q1-Q3) | Season | Opportunities | Heave `36+` ft | Closer 3PA (`<= 35` ft) | 2-point attempt | Held ball |
|---|---|---|---|---|---|---|
| Strict `1.0 to 3.0` s backcourt | 2024-25 | 1,235 | `449` (`36.4%`, `33.8 to 39.0`) | `155` (`12.6%`) | `63` (`5.1%`) | `568` (`46.0%`, `43.2 to 48.7`) |
| Strict `1.0 to 3.0` s backcourt | 2025-26 | 1,190 | `674` (`56.6%`, `53.6 to 59.6`) | `94` (`7.9%`) | `55` (`4.6%`) | `367` (`30.8%`, `28.3 to 33.5`) |
| Strict `1.0 to 3.0` s backcourt | 2026-27 | 389 | `193` (`49.6%`, `44.4 to 54.9`) | `28` (`7.2%`) | `12` (`3.1%`) | `156` (`40.1%`, `35.6 to 44.9`) |
| Wide `1.0 to 5.0` s backcourt | 2024-25 | 1,801 | `542` (`30.1%`, `28.2 to 32.1`) | `374` (`20.8%`) | `201` (`11.2%`) | `684` (`38.0%`, `35.9 to 40.3`) |
| Wide `1.0 to 5.0` s backcourt | 2025-26 | 1,733 | `852` (`49.2%`, `46.8 to 51.6`) | `269` (`15.5%`) | `174` (`10.0%`) | `438` (`25.3%`, `23.3 to 27.6`) |
| Wide `1.0 to 5.0` s backcourt | 2026-27 | 592 | `268` (`45.3%`, `41.3 to 49.2`) | `97` (`16.4%`) | `37` (`6.3%`) | `190` (`32.1%`, `28.6 to 35.8`) |

Comparing all Q1-Q3 `36+` ft heaves against all Q1-Q3 `1.0 to 5.0` s held balls (`heaves / (heaves + held 1.0-5.0s)`), the heave share rose from `47.8%` (`629 / 1,316`, `45.5 to 50.7`) in 2024-25 to `70.8%` (`1,073 / 1,516`, `68.6 to 73.1`) in 2025-26 and `64.6%` (`347 / 537`, `60.3 to 68.3`) in 2026-27.

### Clock and distance cutoff sensitivity (`+/- 0.5` s)

| Season | Q1-Q3 `36+` `<=2.5`s | `<=3.0`s | `<=3.5`s | `<=4.5`s | `<=5.0`s | `<=5.5`s | All Q1-Q3 3PA `<=4.5` / `<=5.0` / `<=5.5` s | `36+` ft cutoff: round>=36 / >=35.75 / >=36.0 |
|---|---|---|---|---|---|---|---|---|
| 2024-25 | 628 | 628 | 629 | 629 | 629 | 629 | `2,403 / 2,435 / 2,502` | `628 / 623 / 616` |
| 2025-26 | 1,071 | 1,073 | 1,073 | 1,073 | 1,073 | 1,073 | `2,723 / 2,784 / 2,839` | `1,073 / 1,072 / 1,071` |
| 2026-27 | 346 | 346 | 346 | 347 | 347 | 347 | `909 / 929 / 951` | `346 / 346 / 343` |

Moving the `3.0` s cutoff by `+/- 0.5` s changes `36+` ft heave counts by at most `2` shots (`0.2%`) in any season; moving the `5.0` s wide cutoff by `+/- 0.5` s changes total EOP 3PA counts by roughly `2.0% to 2.8%`.

### Q2: Make rates and points per attempt by distance band, period, and margin

**Q1-Q3 end-of-period 3-point attempts (`<= 5.0` s, 95% game-block bootstrap):**

| Band (Q1-Q3) | All 3 seasons (`n`) | Made | Make % (`95%` boot; Wilson) | PPA (`95%` boot) | 2024-25 PPA (`n`) | 2025-26 PPA (`n`) | 2026-27 PPA (`n`) |
|---|---|---|---|---|---|---|---|
| Normal (`<= 27` ft) | 3,273 | 859 | `26.25%` (`24.8 to 27.7`; W `24.8 to 27.8`) | **`0.787`** (`0.745 to 0.832`) | `0.797` (`1,416`) | `0.792` (`1,386`) | `0.745` (`471`) |
| Deep (`28-35` ft) | 826 | 136 | `16.46%` (`14.1 to 18.8`; W `14.1 to 19.2`) | **`0.494`** (`0.421 to 0.565`) | `0.538` (`390`) | `0.415` (`325`) | `0.568` (`111`) |
| Heave (`36-46` ft) | 558 | 42 | `7.53%` (`5.4 to 9.8`; W `5.6 to 10.0`) | **`0.226`** (`0.160 to 0.294`) | `0.216` (`250`) | `0.199` (`211`) | `0.309` (`97`) |
| Backcourt (`47+` ft) | 1,491 | 22 | `1.48%` (`0.9 to 2.1`; W `1.0 to 2.2`) | **`0.044`** (`0.028 to 0.063`) | `0.047` (`379`) | `0.042` (`862`) | `0.048` (`250`) |
| All `36+` ft | 2,049 | 64 | `3.12%` (`2.4 to 3.9`; W `2.5 to 4.0`) | **`0.094`** (`0.073 to 0.117`) | `0.114` (`629`) | `0.073` (`1,073`) | `0.121` (`347`) |
| NBA rule-eligible | 2,018 | 59 | `2.92%` (`2.2 to 3.7`; W `2.3 to 3.8`) | **`0.088`** (`0.067 to 0.112`) | `0.103` (`612`) | `0.070` (`1,065`) | `0.114` (`341`) |
| All Q1-Q3 EOP 3PA | 6,148 | 1,059 | `17.23%` (`16.3 to 18.1`) | **`0.517`** (`0.489 to 0.543`) | `0.579` (`2,435`) | `0.471` (`2,784`) | `0.491` (`929`) |

Note why overall Q1-Q3 `36+` ft PPA dipped from `0.114` in 2024-25 to `0.073` in 2025-26 before returning to `0.121` in 2026-27: backcourt (`47+` ft) shots rose from `60.3%` (`379/629`) of `36+` ft attempts to `80.3%` (`862/1,073`), shifting weight toward the `0.044` PPA band, while within-band backcourt efficiency stayed flat (`0.047` -> `0.042` -> `0.048`). Across Q1-Q3, `13` normal `<= 27` ft 3PAs drew an and-one FT; `0` deep/heave/backcourt attempts did.

**Q4 and OT (reported separately and split by score margin at shot time, all 3 seasons pooled):**

| Q4/OT band (`<= 5.0` s) | All Q4/OT (`n`, made, FG%, PPA [`95%`]) | Within 1 possession (`<= 3` pts) | Margin `> 3` pts |
|---|---|---|---|
| Normal (`<= 27` ft) | `550`, `148` (`26.91%`, `0.807` [`0.707 to 0.930`]) | `212`, `46` (`21.70%`, `0.651` [`0.488 to 0.824`]) | `338`, `102` (`30.18%`, `0.905` [`0.770 to 1.067`]) |
| Deep (`28-35` ft) | `182`, `39` (`21.43%`, `0.643` [`0.462 to 0.824`]) | `58`, `8` (`13.79%`, `0.414` [`0.155 to 0.661`]) | `124`, `31` (`25.00%`, `0.750` [`0.537 to 0.976`]) |
| Heave (`36-46` ft) | `56`, `3` (`5.36%`, `0.161` [`0 to 0.321`]) | `21`, `1` (`4.76%`, `0.143` [`0 to 0.429`]) | `35`, `2` (`5.71%`, `0.171` [`0 to 0.429`]) |
| Backcourt (`47+` ft) | `91`, `4` (`4.40%`, `0.132` [`0.033 to 0.264`]) | `30`, `1` (`3.33%`, `0.100` [`0 to 0.300`]) | `61`, `3` (`4.92%`, `0.148` [`0 to 0.344`]) |
| All `36+` ft | `147`, `7` (`4.76%`, `0.143` [`0.061 to 0.245`]) | `51`, `2` (`3.92%`, `0.118` [`0 to 0.294`]) | `96`, `5` (`5.21%`, `0.156` [`0.031 to 0.312`]) |
| All Q4/OT EOP 3PA | `879`, `194` (`22.07%`, `0.662` [`0.583 to 0.738`]) | `321`, `56` (`17.45%`, `0.523` [`0.402 to 0.640`]) | `558`, `138` (`24.73%`, `0.742` [`0.640 to 0.859`]) |

Q4/OT held-ball possessions (`>= 1.0` s) reinforce why Q4/OT must stay separate:
- `2024-25` (`907`): `865` when `margin > 3` (`580` leading, `285` trailing concession) vs `42` within `3` pts (`25` leading, `6` tied, `11` trailing).
- `2025-26` (`902`): `851` when `margin > 3` (`516` leading, `335` trailing) vs `51` within `3` pts (`31` leading, `8` tied, `12` trailing).
- `2026-27` (`273`): `259` when `margin > 3` (`188` leading, `71` trailing) vs `14` within `3` pts (`2` leading, `9` tied, `3` trailing).

### Q3: Who takes vs declines, split-half reliability, and variance split

**Split-half reliability (Q1-Q3, plain Pearson `r` at `n` games per half; `1,000` bootstrap resamples):**

| Metric & population | Bar `0.5` crossed (`n` per half; GP) | Bar `0.7` crossed | Highest `r` [`95%`] (SB) | Between-unit vs within noise at max `n` | Verdict |
|---|---|---|---|---|---|
| Player heaves/g (pooled 2024-26) | `n = 24` (`48` GP; CI `16 to 36`, `r = 0.515`) | Not reached (`91.2%` never) | `0.602` [`0.50 to 0.69`] at `n = 36` (SB `0.751`) | `69.4%` between vs `30.6%` noise (`n=40`) | **Early read (`>= 24/half`)** |
| Player heaves/g (centered 2024-26) | `n = 28` (`56` GP; CI `20 to 36`, `r = 0.513`) | Not reached (`91.7%` never) | `0.582` [`0.45 to 0.69`] at `n = 32` (SB `0.736`) | `67.3%` between vs `32.7%` noise (`n=40`) | **Early read (`>= 28/half`)** |
| Player heaves/g (2024-25 only) | `n = 20` (`40` GP; CI `12 to 36`, `r = 0.513`) | Not reached (`65.5%` never) | `0.654` [`0.44 to 0.77`] at `n = 32` (SB `0.791`) | `77.6%` between vs `22.4%` noise (`n=36`) | **Early read (`>= 20/half`)** |
| Player heaves/g (2025-26 only) | `n = 32` (`64` GP; CI `8 to >40`, `12.5%` never) | Not reached (`98.1%` never) | `0.546` [`0.37 to 0.69`] at `n = 32` (SB `0.707`) | `70.2%` between vs `29.8%` noise (`n=36`) | **Early read (`>= 32/half`)** |
| Player all EOP 3PA/g (pooled 2024-26) | `n = 16` (`32` GP; CI `12 to 16`, `r = 0.585`) | Not reached (`73.2%` never) | `0.647` [`0.53 to 0.73`] at `n = 36` (SB `0.786`) | `73.8%` between vs `26.2%` noise (`n=40`) | **Early read (`>= 16/half`)** |
| Team heaves/g (naive pooled, biased) | `n = 28` (`r = 0.508` — driven by rule jump) | Not reached (`74.1%` never) | `0.652` [`0.52 to 0.77`] at `n = 40` (SB `0.789`) | `78.7%` (inflated by league shift) | Season-shift artifact |
| **Team heaves/g (centered 2024-26)** | Not reached (`78.7%` never) | Not reached (`99.6%` never) | `0.388` [`0.11 to 0.60`] at `n = 40` (SB `0.559`) | `54.6%` between vs `45.4%` noise | **Do not rank (hidden)** |
| **Team heaves/g (2025-26 only)** | Not reached (`85.3%` never) | Not reached (`99.5%` never) | `0.275` [`-0.03 to 0.56`] at `n = 36` (SB `0.432`) | `42.0%` between vs `58.0%` noise (`n=40`) | **Do not rank (hidden)** |
| Team held `>= 1.0` s/g (centered / 2025-26) | Not reached (`96.8%` / `95.2%` never) | Not reached (`100%` / `99.8%`) | `0.298` centered / `0.223` in 2025-26 | `34.0%` between vs `66.0%` noise (`2026`) | **Do not rank (hidden)** |
| Team heave share (centered 2024-26) | Not reached (`85.0%` never) | Not reached (`99.7%` never) | `0.360` [`0.09 to 0.59`] at `n = 40` (SB `0.530`) | `52.5%` between vs `47.5%` noise | **Do not rank (hidden)** |

Why more games in one 82-game season will not move team rankings into view:
- **Poisson dispersion across all `30` teams:** In 2025-26, Q1-Q3 heaves totaled `1,073` (`mean = 35.77` per team, observed variance `45.63`, Poisson expected chance variance `35.77`, `78.4%` chance share, `dispersion = 1.28`, `chi^2 = 37.15`, `df = 29`, **`p = 0.143`**). Even in 2024-25 (`629`, `mean = 20.97`, `dispersion = 2.48`, `p < 0.001`) and for Q1-Q3 `1.0 to 5.0` s held balls (`dispersion = 1.98` in 2024-25, `2.07` in 2025-26; `49% to 51%` chance variance), within-season noise exceeds `50%` and year-to-year team correlations from 2024-25 to 2025-26 stay low (`heaves/g r = 0.459`, `held/g r = 0.439`, `heave share r = 0.192`).

**Plain counts only (Q1-Q3 `36+` ft heaves — never ranked by make rate):**
- *Players with `>= 1` heave:* `250` in 2024-25 (`6` with `>= 10`), `323` in 2025-26 (`16` with `>= 10`), `164` in 2026-27 (`16` with `>= 5`).
- *Highest Q1-Q3 take counts (`heaves / games`):*
  - `2024-25`: Nikola Jokic (`24 / 70`), Mikal Bridges (`13 / 82`), Trae Young (`11 / 76`), Ja Morant (`11 / 50`), Anthony Edwards (`11 / 79`).
  - `2025-26`: Luka Doncic (`23 / 64`), Nickeil Alexander-Walker (`15 / 78`), Nikola Jokic (`12 / 65`), Jalen Brunson (`12 / 75`), Tre Jones (`12 / 64`), Ayo Dosunmu (`12 / 68`).
  - `2026-27` (to `12-16`): Luka Doncic (`11 / 22`), Tyrese Maxey (`9 / 26`), Mikal Bridges (`7 / 27`), Saddiq Bey (`7 / 28`), Darryn Peterson (`7 / 27`).
- *Made Q1-Q3 heaves (plain counts only):* `2024-25`: Stephen Curry (`4`), Nikola Jokic (`3`); `2025-26`: Jamal Murray (`3`), GG Jackson (`2`), Nikola Jokic (`2`); `2026-27`: Luka Doncic (`2`).
- *Defensive-rebound Q1-Q3 holds (`1.0 to 5.0` s, plain counts only):* max `4` in 2024-25 (Bam Adebayo, Bennedict Mathurin, Evan Mobley, Isaiah Stewart, Jalen Smith), max `4` in 2025-26 (Dylan Cardwell, Kyle Filipowski, LeBron James, Nikola Jokic), max `3` in 2026-27 (Neemias Queta, Nikola Jokic).
- *Team counts (full tables in JSON and CSVs):* in 2024-25 Q1-Q3 heaves ranged from `42` (`DEN`, `22` held) to `8` (`PHX`, `35` held); in 2025-26 from `52` (`LAL`, `13` held) to `26` (`CLE` `9` held, `TOR` `23` held); in 2026-27 through `12-16` from `22` (`UTA`, `5` held) to `4` (`BOS`, `7` held).

Both exported CSV event tables are linked alongside this report:
- `docs/research/end_of_period_three_attempts.csv` (`7,027` attempts with coordinates, distance bands, Q1-Q3 vs Q4/OT, margin flags, inferred origin, rule-eligibility flags, and sanitized play text).
- `docs/research/end_of_period_held_possessions.csv` (`4,033` held period endings with `0.5 / 1.0 / 2.0` s flags, origin context, score margins, and attributed holder when applicable).

## What could be shown

Recommendation for the owner (2026-27 current season only; nothing wired into the pipeline or site here):
- **Show (league context / methodology or research summary):** League-level Q1-Q3 vs Q4/OT make rates and PPA by distance band (`normal_three`, `deep_three`, `heave`, `backcourt`) and the plain-language headline (`about 1 in 32` overall from `36+` ft, `1 in 13` from `36 to 46` ft, `1 in 68` from `47+` ft), plus a plain chronological log of 2026-27 made heaves (`15` events to `2026-12-16`: shooter, team, date, quarter, distance).
- **Do NOT show right now:**
  1. Any player leaderboard for heave **make rate** (`0 to 4` makes per season).
  2. Any 2026-27 player leaderboard for heave **attempts per game** right now (`max GP = 29`, well short of the `48 to 64` GP needed for an early read at `24` or `32` games per half; could only enter as a greyed **early read** once players pass that GP threshold, if owner approves).
  3. Any team leaderboard for Q1-Q3 heave volume, held balls, or heave share (`r <= 0.39` within-season / centered; `2025-26` dispersion `p = 0.143` vs chance).

## Limits

- **Clock quantization in 2024-25:** Sub-second timestamps `.3 to .9` are absent in `<= 5.0` s 2024-25 play-by-play, forcing `>= 1.0` s as the primary held-ball cutoff and leaving `[0.5, 0.9]` s period endings unmeasured in 2024-25.
- **Play-text truncation on `"Heave Jump Shot"`:** Unblocked `"Heave Jump Shot"` strings omit `-foot`, making `12` of `40` random hand-check rows distance-unclear from text alone and leaving distance verification for misses dependent on ESPN raw court coordinates.
- **Unobserved frontcourt vs backcourt inbound spot:** Out-of-bounds turnovers (`1` of `40` error, `2.5%`) and non-scoring stoppages near halfcourt do not explicitly record the subsequent inbound spot (`frontcourt` vs `backcourt` timeout advances before `2:00` of Q4/OT vs inside `2:00`).
- **Missing regular-season game in 2025-26 cache:** `CHI` and `LAC` sit at `81` games in `nba_pbp_2026.rds` (`1` regular-season game absent).
- **Descriptive only:** Comparisons before (`2024-25`) and after (`2025-26` and `2026-27`) describe observed rates and counts under the rule change; they do not adjust for roster turnover, pace, or coaching shifts.
- **Conflicts with other repo studies (`stat-study` `conflicts.md`):**
  - *#1 Plain `r` at `n` per half vs Spearman-Brown at `2n`:* this study follows `stat-study` and `R/standard_scores.R` by applying `0.7 / 0.5` to plain `r` at `n` per half (if Spearman-Brown were used instead, player heaves/game would hit `0.5` earlier around `8 to 12` games per half and cross `0.7` around `32` games per half, while team metrics would still peak at `SB = 0.56` centered / `0.43` in 2025-26). Owner decision open.
  - *#2 Pooled completed seasons vs current completed season:* naive team pooling across `2024-25 + 2025-26` (`r = 0.652`) conflicts with within-season (`r = 0.275`) and centered (`r = 0.388`) curves when a rule shifts league means; this study flags and rejects the uncentered pooled team curve.
  - *#3 In-progress season (`2026-27`):* held out of reliability fitting and displayed separately.
  - *#7 Game-block bootstrap vs Wilson interval:* game-block bootstrap is primary (`ppa_table` shows Wilson side by side).

## Not checked

- Official NBA play-by-play / tracking feeds (`stats.nba.com`) for `2024-25` tenths `.3 to .9`, inbound spot locations, or the missing `CHI-LAC` regular-season game in `2025-26`.
- A fresh post-edit random hand-check sample for backcourt out-of-bounds turnovers (the `2.5%` error rate comes from the pre-final `40`-item sample).
- Postseason (`season_type = 3`) and Play-In (`season_type = 5`) end-of-period threes.
- Coaching timeouts or bonus free-throw points (`and_one_ft` occurred `0` times on `2,196` `36+` ft attempts, `18` times inside `35` ft and left out of FG PPA).
- Seasons prior to `2024-25`.

## Reproduce

Run from the repository root with `nba_pbp_2025.rds`, `nba_pbp_2026.rds`, and `nba_pbp_2027.rds` in `cache/`:

```sh
Rscript tools/end_of_period_three_study.R                 # full run, 1,000 resamples (~2.7 min)
EOP_N_BOOT=50 Rscript tools/end_of_period_three_study.R   # fast smoke run
```

Optional environment variables: `EOP_CUTOFF` (default `2026-12-16`), `EOP_CACHE_DIR` (default `cache`), `EOP_HANDCHECK_SHEET` (write the 70-item hand-check text sheet and exit). The script stops on missing PBP fields, duplicates `> 0.1%`, period-conservation failures, CSV read-back mismatches, or missing hand-check verdicts.
