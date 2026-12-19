# Home advantage by season and the size of the forecast's home term (kailot-harris/WNBA_analytics#398)

Skill: stat-study v1.2. Source commit: `6a1f372` (holdout results; data from the
repo's box score cache). Script: `tools/home_advantage_study.R`.
Rules: `docs/research/home_advantage_study_rules.md`, committed before any
score. Amendment 1 (the Cup final tie-break) came after a code rehearsal had
already printed fit-period scores; see "Disclosure" under Verification.
Supplement (figures added for the review of PR 400, holdout not re-run):
`docs/research/home_advantage_study_supplement.json` from
`tools/home_advantage_study_supplement.R`.
Research only: nothing here changes the pipeline or the site.

## Answer

The current home term, 2.40 points, cannot be told from right. It is not
shown to be the right size either: in the fit seasons any size from 1.35 to
2.95 points fits within 0.001 log-loss of the lowest, so keeping 2.40 is the
no-change default rather than a measured optimum. With 2.40, two equal teams
give the home side a 56.8% chance in production. On the 601
holdout games of 2025-2026, a refitted fixed size (2.15 points), a size reset
each season from the season before, and a running figure that moves with
each game day all gave log-loss within about 0.002 of the current figure,
and every interval of the difference crosses 0 under all three resampling
schemes. Home teams won about 55% of regular-season games in both
periods: 596 of 1092 (54.6%) in the fit seasons and 338 of 616 (54.9%) in
the holdout seasons. The home advantage in points, after allowing for team
strength, is about 1.8 points in 2019 and 2021-2024 and about 2.4 to 2.6 in
2025 and 2026; no trend or break can be seen (slope -0.12 points a season,
95% interval -0.40 to 0.20 by week blocks). Home advantage as a team trait:
**do not rank** (split-half r at most 0.18, with upper interval ends from
0.17 to 0.52, so a modest team trait is not ruled out).

The WNBA is in its offseason; there is no season in progress. The holdout is
the two most recent completed seasons, 2025 and 2026, chosen before any
score.

## Question

- Is the fixed home term in the WNBA game forecast still the right size, and
  has the home side's advantage changed over the seasons?
- Unit: the game (home side's view); for part 3 the team-season.
- Population: regular-season games 2019-2026 in the box score cache;
  postseason reported on its own.
- Seed 398 (the issue number).

## How production sets the home term today (part 1)

- The constant: `WNBA_HCA <- 2.40` in `config.R:252`, in points added to the
  home side's projected margin. Its comment records that 2.40 came from the
  NBA original and was re-derived for the in-game win probability
  (kailot-harris/front-office#401) from 2019 and 2021-2023.
- Where it enters, always as `margin + WNBA_HCA`, then
  `pnorm(margin / WNBA_MARGIN_SIGMA)` with `WNBA_MARGIN_SIGMA = 14`:
  - Published game cards for games the model never logged:
    `build_matchups_dataset.R:494`, `(home_net - away_net) + WNBA_HCA`
    (basis "team_rating_differential").
  - Season projection: `roster_bottom_up_engine.R`
    `project_all_wnba_teams()` (`roster_bottom_up_engine.R:732`) and the
    single-matchup helpers (`roster_bottom_up_engine.R:455`, `roster_bottom_up_engine.R:862`).
  - Forecast ledger backtests: `rolling_margin_model.R`
    `rolling_margin_game_predictions(hca = WNBA_HCA)`; the ledger's
    baseline uses a separate figure, last season's home-win log-odds
    (`build_forecast_ledger.R`).
  - Playoff simulator (`playoff_simulator.R:116`), Finals per-game forecasts,
    the in-game win probability start (`build_live_wp_curves.R:72`), and the
    published figure `home_court_advantage` (`export_web_json.R:547`), the
    finals block in `export_web_json.R:828`, and the explain-drawer factors
    in `forecast_factors.R` (the home term is one listed factor).
- Rest and travel: not in the published card formula. The forecast logged
  before games (the model removed in commit `1e551e6`) carried a separate
  fatigue term (`contrib_fatigue`), and the Finals forecasts show a
  rest-adjusted probability beside the home-term-only one. The home term
  itself never changes with rest or travel.
- Neutral sites: there is no neutral-site flag anywhere. Every game gives the
  full 2.40 to the side listed as home; `build_matchups_dataset.R:247-264`
  stops if a game has no home row, with a note to decide how to orient a
  neutral-site game.

## Data

- Source: `data/box_scores_cache.rds` (`CACHE_TEAM_BOX`), read only; the
  schedule cache and the prediction log from the same checkout's `cache/`;
  `web/public/data/forecast_ledger.json` from the repo. Nothing downloaded.
- Seasons: fit 2019, 2021, 2022, 2023, 2024; holdout 2025, 2026. 2020
  (Bradenton bubble, one site for every game) is left out of fitting and
  shown as a sensitivity run.
- Commissioner's Cup finals, left out of every fit and score (6 games, one a
  season 2021-2026, found from the data by the rule in the rules doc; the
  2026 pick matches the schedule notes):

  | Season | Game id | Date | Listed home | Listed away |
  |---|---|---|---|---|
  | 2021 | 401353913 | 2021-08-12 | SEA | CON |
  | 2022 | 401430112 | 2022-07-26 | CHI | LV |
  | 2023 | 401507376 | 2023-08-15 | LV | NY |
  | 2024 | 401677672 | 2024-06-25 | NY | MIN |
  | 2025 | 401736430 | 2025-07-01 | MIN | IND |
  | 2026 | 401857321 | 2026-06-30 | NY | LV |

  The cache has no venue, so whether each was played at the listed home
  side's arena is not known from the data.
- Relocated home games (a home game in another arena) cannot be found
  without a venue field; they stay in as home games.
- Regular-season games by season, after the Cup final: 204 (2019), 132
  (2020), 192, 216, 240, 240 (2021-2024), 286 (2025), 330 (2026). The
  league had 12 teams 2019-2024, 13 in 2025 (GS added) and 15 in 2026 (POR
  and TOR added); the expansion teams' first seasons are in the holdout. Games where
  a side had no earlier game that season have no pre-game rating: 6 a
  season 2019-2024, 7 in 2025 and 8 in 2026, dropped from the rated figures (198, 186, 210, 234, 234 rated in
  the fit seasons; 279 and 322 in the holdout).

## Method

- Base forecast: the repo's own pre-game model,
  `rolling_margin_game_predictions()` (each side's mean margin over its
  recent games that season; the ledger's backtest model). `config.R` sets
  `ROLLING_WINDOW_SIZE` to 12, but the function averages up to 13 earlier
  games (measured on a toy league in the supplement): reported for the owner,
  not changed here, called with the home
  term set to 0 to get the rating difference. Production's live inputs (RAPM,
  Elo, depth) were not stored per game and cannot be rebuilt for past
  seasons, so this is the model every candidate shares; only the home term
  changes.
- Adjusted home term: mean of (final home margin minus pre-game rating
  difference). Shown beside the raw home margin.
- Intervals: 95% percentile block bootstrap, 1000 resamples for descriptive
  figures and 2000 for forecast scores, each three ways: by game, by
  season-week (Monday start), and by home team-season. A date block alone
  would never hold two games of one team; the week and team-season blocks do.
  The block count is given with each interval.
- Candidates, fit-period scoring and holdout scoring exactly as in the rules
  doc. The running figure's step size, chosen on the fit seasons, was 0.002,
  the smallest on the grid, in every leave-one-season-out fold and on all
  fit seasons. With so small a step it hardly moves (2.04 entering 2025, 1.93
  at the end of 2026), so what was tested is close to a constant; a faster
  running figure was not shown to help, nor tested beyond the grid.
- Helpers: `R/home_advantage.R`, tested by `tests/test_home_advantage.R`.

## Verification

- Home wins counted twice, from the scores and from `team_winner`: 0
  disagreements (all seasons). No tied scores.
- Adjusted term computed as a mean and as an intercept-only regression: equal
  in every season (e.g. 2019: 4.4128 both ways).
- Cup final rule: the 2026 pick (401857321) matches the schedule cache's
  "WNBA Commissioner's Cup Championship" (automated check). The first rule
  failed that check, which is why Amendment 1 exists.
- Disclosure (added after review): before Amendment 1 was committed, a code
  rehearsal (`HA_DRY=1`) on 2019-2024 printed fit-period scores to the
  session: with 2019, 2021 and 2022 as fit seasons and 2023-2024 as a mock
  holdout, the refitted fixed size and its log-loss difference from 2.40
  with intervals ("cannot be told apart"), the chosen running step, and the
  flat log-loss region. In that rehearsal the old rule left the 2023 Cup
  final in. Amendment 1 only decides which one 2023 game and which one 2026
  game are the Cup final, by date and game id, and had to pass the 2026
  schedule check; it uses no score. It removes one game each from 2023 and
  2026. The rehearsal's scores were printed under a minute before the
  amendment commit, so this cannot be proven independent of them.
- Cup final detections, checked as far as the cache allows (supplement):
  each pick is the only league game that day, and both finalists have one
  game more than the usual count. Gaps to the previous and next league game
  are 32 and 3 days (2021) and 2 and 2 days (2022-2025). The game-id gap from
  the season median separates the pick clearly in 2021, 2022 and 2024
  (33252, 38354 and 57334 against at most 104 for any other meeting), but
  only narrowly in 2023 (125 against 87) and 2025 (175 against 134); 2026 is
  confirmed by the schedule notes. Venues are not in the cache.
- The holdout stage re-derives the fit stage and refuses to go on unless it
  matches the fit results file. Evidence that it ran once: the committed
  results carry `stage_log` (`holdout_started` and `holdout_scored`), and
  the session's command history shows one real holdout run, without error;
  nothing else records it. Since review, the guard also refuses when
  `holdout_started` is set (not only when a holdout block exists) and when
  the results file differs from the committed one (`git diff`). That new
  guard was not run, since running it would mean starting the holdout stage.
  The `git diff` check alone would pass an untracked results file, so the
  guard also requires the file to be tracked (`git ls-files --error-unmatch`).
- Unit tests: 20 checks, 0 failed, including a look-ahead check of
  `ha_rating_diff()` (later scores do not move earlier rating differences;
  it does not test the study script's own loop) and a leave-one-season-out test that
  changes the left-out season's results and checks that the running
  figure's step size, its entering figure and each forecast before a game's
  own day do not move.
- `tools/check_home_advantage_numbers.mjs` checks every number in this
  write-up and the PR body against the results and supplement JSON. Its real
  strength: it checks that the number, with its sign, exists somewhere in
  those files (or the rules doc), and that "k of n (x%)" shares add up. It
  does not bind a number to its key, so a swap between two existing figures,
  or a sign flip where the other sign also appears, would pass.
- Hand-check: none against an outside source. The Cup final detections were
  checked against the cache itself (above).
- Data files read (bytes and md5 recorded by the supplement run, so they
  do not prove what the fit and holdout runs read): the box score cache,
  the schedule cache and the prediction log.

## Data quality

- Per season: no missing scores, home/away flags, dates or winner flags; no
  duplicate (game, team) rows; every game has exactly one home and one away
  row (the script stops otherwise).
- Rows in: 4012 team-game rows (2019-2026, regular season and postseason).

## Findings

### Part 2: home results by season

Per-season intervals rest on 12 to 19 blocks, under 30, so they are
optimistic (too narrow); read them as rough.

| Season | Home wins | Share | 95% interval: week / home team-season (blocks) | Mean home margin | Adjusted home term, points | 95% interval: week / home team-season (blocks) |
|---|---|---|---|---|---|---|
| 2019 | 124 of 204 | 60.8% | 55.4% to 66.3% (16) / 48.0% to 72.1% (12) | 3.97 | 4.41 | 2.82 to 6.13 (15) / 2.60 to 6.29 (12) |
| 2021 | 103 of 192 | 53.6% | 48.2% to 59.5% (15) / 42.2% to 65.6% (12) | 0.45 | 0.77 | -0.54 to 2.29 (15) / -1.76 to 2.88 (12) |
| 2022 | 118 of 216 | 54.6% | 46.0% to 63.3% (15) / 43.0% to 64.3% (12) | 0.90 | 1.26 | -1.12 to 3.86 (15) / -0.19 to 2.91 (12) |
| 2023 | 125 of 240 | 52.1% | 45.9% to 57.3% (17) / 42.1% to 63.7% (12) | 1.61 | 2.43 | 0.46 to 4.45 (17) / 1.37 to 3.47 (12) |
| 2024 | 126 of 240 | 52.5% | 44.8% to 60.4% (16) / 42.1% to 63.7% (12) | 0.79 | 0.22 | -1.67 to 1.73 (16) / -1.53 to 1.76 (12) |
| 2025 | 160 of 286 | 55.9% | 50.2% to 61.9% (18) / 44.8% to 66.1% (13) | 2.63 | 2.38 | 1.00 to 3.73 (18) / 0.60 to 3.98 (13) |
| 2026 | 178 of 330 | 53.9% | 47.7% to 59.4% (19) / 46.1% to 62.7% (15) | 1.75 | 2.57 | 0.82 to 4.46 (19) / 1.44 to 3.63 (15) |
| 2020 (bubble, context) | 66 of 132 | 50.0% | | | 1.70 | |

Pooled fit seasons: 596 of 1092 home wins (54.6%; by game 51.6% to 57.6%,
1092 blocks; by week 51.4% to 57.5%, 79 blocks; by home team-season 49.4% to
59.5%, 60 blocks). Adjusted home term 1.79 points (by week 0.85 to 2.60, 78
blocks; by home team-season 0.93 to 2.62, 60 blocks). With 2020 added: 1.78
(by week 0.84 to 2.63, 85 blocks).

- Trend, 2019 and 2021-2026, 1663 rated games: -0.12 points a season, 95%
  interval -0.40 to 0.20 (115 week blocks) and -0.41 to 0.18 (88 home
  team-season blocks). Both cross 0: no trend seen.
- Break, holdout minus fit: adjusted term +0.69 points (by week -0.88 to
  2.18, 115 blocks; by home team-season -0.71 to 2.07, 88 blocks); home share
  +0.3 percentage points (by week -5.0% to 5.4%, 116 blocks; by home
  team-season -7.9% to 9.1%, 88 blocks). Cannot be told apart from no
  change. In the NBA companion study (kailot-harris/NBA_analytics#561) the
  home share fell between its fit and holdout seasons; here the change
  cannot be told apart from 0, in either direction.
- Exploratory, not a pre-set test: 2019 looks high (60.8% home wins, 4.41
  adjusted points); the later seasons sit near 52% to 56%.
- Conflict with `config.R` (named, not settled): the comment above
  `WNBA_HCA` reports the same kind of estimate, 2.38 points (SE 0.46) on 907
  games of 2019 and 2021-2023. Here the same seasons give 2.23 points (SE
  0.47) on 828 rated games (2.20 on 831 with the Cup finals). The two
  differ in game count and possibly in the rating used; the gap is well
  inside either standard error. Not reconciled game by game.

### Part 3: is home advantage a team trait?

Fit seasons, team figure = mean home residual minus mean away residual.
Intervals (supplement): 1000 resamples of team-seasons (60 blocks).

| Home and away games per half | Team-seasons | Split-half r | 95% interval | Spearman-Brown (labelled) |
|---|---|---|---|---|
| 3 | 60 | -0.10 | -0.36 to 0.17 | -0.23 |
| 4 | 60 | -0.01 | -0.28 to 0.25 | -0.01 |
| 5 | 60 | -0.04 | -0.32 to 0.27 | -0.09 |
| 6 | 60 | 0.12 | -0.15 to 0.39 | 0.22 |
| 7 | 60 | 0.11 | -0.16 to 0.37 | 0.20 |
| 8 | 48 | 0.18 | -0.19 to 0.52 | 0.30 |

At 9 per half only 24 team-seasons qualify (under 30): not reported. Every
point estimate is below the 0.5 bar, but the upper ends run from 0.17 to 0.52,
so a modest team trait is not ruled out. A franchise's full-season figure
against its next season's: r -0.05 over 36 pairs. Variance split, fit
seasons: 28.88 observed against 20.62 expected from chance alone, so about
29% of the variation between teams is not chance. Holdout: 28 team-seasons,
under 30, so no split-half point (too few to judge); variance split 17.25
observed against 19.16 from chance (0% beyond chance); next-season r -0.24
over 13 pairs.

Control caveat: each game's residual subtracts a rating built from the
team's own earlier margins, including its earlier home games. The skill
warns that a control containing the outcome biases split-half r negative,
so these r figures may understate a team trait. Not corrected here.

**Verdict: do not rank.** The data does not show a repeatable team trait;
it does not rule out a small one.

### Part 4: out of sample

Fit seasons, leave one season out (1062 games; the season-updated size has
no 2019 forecast, so it is compared on 864 games):

| Candidate | Log-loss | Difference vs current | 95% interval: game / week / home team-season | Verdict |
|---|---|---|---|---|
| Current, 2.40 | 0.6436 | | | |
| Fixed, refitted | 0.6448 | +0.0012 | -0.0002 to 0.0025 / -0.0001 to 0.0027 / -0.0003 to 0.0031 (1062 / 78 / 60) | cannot be told apart |
| Season-updated | 0.6411 (current 0.6396 on the same games) | +0.0016 | -0.0034 to 0.0063 / -0.0027 to 0.0062 / -0.0045 to 0.0083 (864 / 63 / 48) | cannot be told apart |
| Running | 0.6436 | +0.0000 | -0.0004 to 0.0005 / -0.0005 to 0.0005 / -0.0004 to 0.0004 (1062 / 78 / 60) | cannot be told apart |

Figures chosen on all fit seasons for the holdout: fixed 2.15 points (2.05
with 2020 added); running step 0.002 (the smallest on the grid, as in every
fold). The fit log-loss curve is flat: any
size from 1.35 to 2.95 is within 0.001 of the lowest, and 2.40 is inside it.

Holdout, 2025-2026, scored once (601 rated games). The home team-season
intervals rest on 28 blocks, under 30, so they are optimistic:

| Candidate | Log-loss | Brier | Difference vs current (log-loss) | 95% interval: game / week / home team-season | Verdict |
|---|---|---|---|---|---|
| Current, 2.40 | 0.6407 | 0.2185 | | | |
| Fixed, 2.15 | 0.6409 | 0.2186 | +0.0002 | -0.0010 to 0.0014 / -0.0009 to 0.0013 / -0.0009 to 0.0013 (601 / 37 / 28) | cannot be told apart |
| Season-updated (0.95 for 2025, 2.6 for 2026) | 0.6424 | 0.2191 | +0.0017 | -0.0030 to 0.0065 / -0.0028 to 0.0067 / -0.0033 to 0.0069 (601 / 37 / 28) | cannot be told apart |
| Running (2.04 entering 2025, 1.93 at the end) | 0.6415 | 0.2189 | +0.0008 | -0.0011 to 0.0029 / -0.0011 to 0.0027 / -0.0011 to 0.0027 (601 / 37 / 28) | cannot be told apart |

By season, log-loss of the current figure: 0.6655 on 279 games of 2025, 0.6192
on 322 games of 2026. Calibration of the current figure on the holdout, by
fifth of the forecast (games, home wins, observed, mean forecast): 121, 35,
28.9%, 21.9%; 120, 53, 44.2%, 41.1%; 120, 65, 54.2%, 55.5%; 120, 84, 70.0%,
70.0%; 120, 96, 80.0%, 86.4%. The ends are too confident (the rating
difference, not the home term), which no home-term size can fix.

### Part 5: production's own logged forecasts (in-sample)

The prediction log holds 51 rows; 44 are resolved, real (not synthetic) 2026
games; the forecast ledger also has 44 "genuine" rows (a count match, not
checked game by game) (of 390; 346 are
backtests). Logged log-loss 0.5983, Brier 0.2043 (27 home wins). 36 rows keep
the margin and its home term; their log-loss is 0.6166 as logged and 0.6160
with the home term swapped for 2.15. Labelled in-sample: these games are in
the holdout season and too few to judge. The logged home term takes two
figures, 0 and 2.4.

### Postseason

160 games 2019-2026, 104 home wins (65.0%; by game 57.5% to 71.9%, 160
blocks). That pool includes the 2020 bubble's 15 neutral-site games; without
2020 (an after-the-fact, exploratory cut): 96 of 145 (66.2%). By season: 12 of 16, 8 of 15 (2020, bubble), 10 of 17, 12 of 23, 13
of 20, 17 of 22, 15 of 24, 17 of 23. Too few to judge; home court in the
playoffs goes to the higher seed, so these games also mix in team strength,
and the interval treats games of one series as independent.

Per-game table: `docs/research/home_advantage_study_games.csv` (one row per
regular-season game 2019-2026; Cup finals and unrated games are kept and
flagged, with each candidate's forecast where scored).

## What could be shown

Nothing new. The recommendation is to keep 2.40. If the site ever shows the
home term, it could show "home teams won 338 of 616 regular-season games in
2025-2026 (54.9%)" as labelled context.

## Recommendations for the owner

1. Keep `WNBA_HCA` at 2.40 as the no-change default. Any size from 1.35 to
   2.95 fits the fit seasons equally (within 0.001 log-loss), and no tested
   alternative forecast better out of sample. Two equal teams get 56.8% for
   the home side in production.
2. Do not add a season-updated home term: it moved from 0.95 to 2.6 points
   between consecutive seasons and did not forecast better. The running term
   tested here chose the slowest step on the grid and behaved almost as a
   constant, so this study says nothing for or against a faster one.
3. Do not rank or show per-team home advantage: split-half r stays under
   0.5 and the next-season r is near 0, though the intervals do not rule out
   a small team trait.
4. Decide how neutral-site games should be oriented: today the Cup final and
   any relocated game give the listed home side the full 2.40, and the cache
   has no venue field to tell them apart.
5. Look at why some logged 2026 forecasts carry a home term of 0, and why
   only 36 of the 44 keep their margin (see Not checked).
6. Note: production's rolling window averages up to 13 earlier games while
   `config.R` says 12 (`rolling_margin_model.R`); worth a look, not changed
   here.

## Limits

- The base forecast is the rolling-margin model, not the live blend (net
  rating, RAPM, Elo, depth), which cannot be rebuilt for past games. A home
  term tuned inside the live blend could differ: the live ratings may
  absorb part of the home advantage differently.
- 192 to 330 games a season: per-season figures have intervals several
  points wide.
- 2019's large home advantage weighs on the fit-season figure.
- The cache records no venue, attendance or travel; nothing here says why
  home teams win more.
- The Cup final rule was amended once, after a rehearsal had shown
  fit-period scores (see Disclosure); its outside check rests on one season
  (2026).
- Expansion: GS (2025), POR and TOR (2026) play their first seasons in the
  holdout; no adjustment is made for new teams.
- The unit test for the rating difference copies production's window rule,
  so it checks the recovery, not the rule itself.

## Not checked

- No hand-check of any game against another source.
- Venues: whether each Cup final, and any relocated game, was played at the
  listed home side's arena.
- How many of the logged 2026 forecasts carry a home term of 0, and why; the
  results file keeps only the distinct figures.
- The live forecast blend's own lowest-log-loss home term.
- Whether ESPN's game-id numbering, which the Cup final tie-break uses, holds
  in seasons other than 2026.
- The front-office fabrication guard: CI's "Quick checks" passed on PR 400.
  Per the review, the guard never scans this script: it looks for direct
  file writers, and the script writes through `write_lines_atomic` and
  `write_csv_atomic`. The script was not changed to avoid or invite the scan,
  and no allowlist entry was added.

## Reproduce

From the repo root, with the box score cache present (or
`WNBA_HA_DATA_ROOT` pointing at a checkout that has it):

```
HA_STAGE=fit Rscript tools/home_advantage_study.R
HA_STAGE=holdout Rscript tools/home_advantage_study.R   # refuses: the holdout is already scored
Rscript tests/test_home_advantage.R
Rscript tools/home_advantage_study_supplement.R   # review figures; reads the committed CSV and JSON
node tools/check_home_advantage_numbers.mjs docs/research/home_advantage_study.md
```

Smoke run: `HA_N_BOOT_DESC` and `HA_N_BOOT_PRED` shrink the resamples;
`HA_DRY=1` with `HA_OUT_DIR` outside `docs/research` rehearses both stages on
2019-2024 only.
