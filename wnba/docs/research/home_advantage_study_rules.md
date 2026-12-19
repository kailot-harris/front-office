# Home advantage study: rules fixed before any score (WNBA_analytics#398)

Skill: stat-study v1.2. Written and committed before the script computes any
home win share, margin or forecast score. Only data shape was looked at
first: columns, rows per season and season type, and games per team per
season (to find the Commissioner's Cup finals, below). No outcome was read.

Research only: nothing here changes the pipeline or the site.

## Question

Is the fixed home term in the WNBA game forecast still the right size, and
has the home side's advantage changed over the seasons?

- Unit: the game (one row per game, home side's view). For part 3 the unit
  is the team-season.
- Population: WNBA regular-season games 2019 to 2026 in
  `data/box_scores_cache.rds` (the repo's `CACHE_TEAM_BOX`), `season_type == 2`.
  Postseason (`season_type == 3`) is reported on its own, not fitted.
- Seed: `set.seed(398)`.
- A valid answer is "the current figure cannot be told from right".

## Seasons

- The WNBA is in its offseason (today 2026-12-18; the cache's last game is
  2026-10-31). No season is in progress, so nothing is "current season".
- Fit seasons: 2019, 2021, 2022, 2023, 2024.
- Holdout seasons: 2025 and 2026, the two most recent completed seasons,
  chosen here before any score. The holdout is scored once.
- 2020 (Bradenton bubble, every game at one site, so no home court) is left
  out of fitting. Sensitivity run: the fit-period figures and the fixed size
  are recomputed with 2020 included, and both are shown.

## Games left out, named

- Commissioner's Cup finals. They sit in the regular-season rows but do not
  count in the standings, and the cache has no venue field to say whether
  they were played at a home arena. They are found from the data: the two
  teams with one game more than everyone else in a season, and among their
  meetings that season, the one played on a date with no other league game.
  The 2026 pick is checked against the schedule cache's `notes_headline`
  ("WNBA Commissioner's Cup Championship"). All of them (one per season
  2021-2026 if the rule finds one) are left out of every fit and score,
  counted and named in the results.
- 2020: all games are at a neutral site (see above).
- Relocated home games (a team playing a home game in another arena): the
  cache has no venue field, so they cannot be found. Listed under "Not
  checked"; they stay in as home games.
- Games a side enters with no earlier game that season have no pre-game
  rating and are dropped from the adjusted figures and the forecast scores
  (as production's `rolling_margin_game_predictions()` does). Counted.

## Base forecast

Production's forecast inputs (RAPM, Elo, depth) were not stored per game and
cannot be rebuilt for past seasons. The study therefore uses the repo's own
reconstructable pre-game model, `rolling_margin_model.R`
`rolling_margin_game_predictions()` (the forecast ledger's backtest model):
rating difference = home side's mean margin over its last
`ROLLING_WINDOW_SIZE` games that season minus the away side's, before the
game; probability = `pnorm((difference + h) / WNBA_MARGIN_SIGMA)`. Only the
home term `h` changes between candidates. Called with `hca = 0` to get the
difference, never restated.

## Part 2: home results by season

- Per season: home wins "k of n (share)", mean home margin, and the adjusted
  home term = mean of (final home margin minus pre-game rating difference),
  side by side with the raw margin.
- 95% intervals: 1000 bootstrap resamples, three ways: by game, by
  season-week block (Monday-Sunday weeks within a season), and by home
  team-season block. The number of blocks is reported with every interval.
- Trend: least-squares slope of the per-game adjusted term on the season
  year, 2019 and 2021-2026. A trend is "seen" only if the slope's 95%
  interval excludes 0 under both the week and the team-season blocks.
- Break: holdout seasons minus fit seasons, for home share and for the
  adjusted term, same three intervals; same "excludes 0 under both block
  schemes" rule.

## Part 3: is home advantage a team trait?

- Per team-season, residual = team's margin minus (team rating minus
  opponent rating), pre-game. Team home figure = mean home residual minus
  mean away residual.
- Split-half per the skill: home games and away games each split odd/even
  in date order; first n home and n away games of each half; Pearson r
  across team-seasons at n = 3 to 9 per half (at least 30 team-seasons per
  point, else not reported). Fit seasons only here; holdout repeated in the
  holdout commit.
- Bars: rank at r >= 0.7, early read 0.5 to 0.7, below 0.5 not shown. The
  Spearman-Brown value is reported too, labelled.
- Also: correlation of a franchise's full-season home figure with its next
  season's (consecutive fit seasons only), and a variance split (variation of
  team figures against what chance alone gives).

## Part 4: out-of-sample comparison

Candidates (all in points, added to the rating difference):

- A. Current: `WNBA_HCA` from `config.R` (read, not typed).
- B. Fixed, refitted: the `h` on a grid 0.00 to 6.00 by 0.05 with the lowest
  pooled log-loss over the fitting seasons.
- C. Season-updated: `h` for a season = the grid value with the lowest
  log-loss on the previous non-bubble completed season alone (2021 uses
  2019; 2026 uses 2025, a walk-forward use of an earlier season).
- D. Running home figure (Elo-style): starts at `WNBA_HCA` before the first
  2019 game; after each game day, `h <- h + k * (mean over that day's games
  of (home margin - rating difference) - h)`. Games on a day are forecast
  with the value from before that day. Carried across seasons, skipping
  2020. `k` on the grid {0.002, 0.005, 0.01, 0.02, 0.05}, picked by lowest
  pooled log-loss over the fitting seasons.

Fit-period scores are leave-one-season-out over the five fit seasons:
- B: `h` fitted on the other four seasons.
- C: as defined (uses only the previous season).
- D: `k` picked on the other four seasons; the value entering the left-out
  season comes from a path run over earlier fit seasons only, never
  updated by any game of the left-out season before that game's day. A
  unit test changes the left-out season's results and checks that the
  chosen `k`, the entering value, and each game's forecast from games
  before it are unchanged.

Holdout (2025-2026), scored once: B with `h` fitted on all five fit seasons;
C as defined; D with `k` picked on all five fit seasons, its path continuing
from the end of 2024 through the holdout game days.

Scores: log-loss (main) and Brier, plus calibration (observed home-win share
against mean forecast by fifth of the forecast). Paired difference per game,
candidate minus A, 95% interval from 2000 resamples by game, by season-week
and by home team-season, with block counts.

Verdict per candidate: "forecasts better than the current figure" only if
the log-loss difference's interval is below 0 under all three schemes;
"forecasts worse" if above 0 under all three; otherwise "cannot be told
apart". No tuning after the holdout is seen. If a run crashes after holdout
scores were computed, that is reported.

## Part 5: production's logged forecasts

If `cache/prediction_accuracy_log.rds` and the published
`web/public/data/forecast_ledger.json` hold forecasts written before the
game, they are scored as logged (log-loss, Brier, counts), and, where the
log keeps the margin and its home term, rescored with the home term swapped
for B's value. Labelled in-sample: these games overlap the holdout and the
fitted value, so they are not an independent test.

## Postseason

Home wins k of n per season, and pooled, with a game bootstrap interval;
expected to be "too few to judge".

## Checks

- Second derivation: home wins from `team_winner` and from the scores;
  adjusted term as a mean and as an intercept-only regression.
- Cup final rule checked against 2026 schedule notes (automated check).
- The script `stop()`s on duplicate home rows, missing scores, or a game
  without exactly one home and one away row.
- Every figure in the write-up and PR body is generated from the results
  JSON; a script fails if any number there does not match.

## Amendment 1 (before any score, 2026-12-18)

The Cup final rule above failed its own 2026 check on the first fit-stage
run, which stopped before computing anything. What was looked at: for each
season, the dates, game_ids and teams of the meetings between the two teams
with one extra game, and how many league games were played on each of those
dates. No score, margin or result was read.

The problem: in 2023 and 2026 the two finalists also met in an ordinary game
on a day with no other league game, so "the meeting on a lone day" picked
two games. The rule now adds a tie-break: among lone-day meetings, the one
whose game_id is furthest from the season's median game_id (ESPN numbers
the final outside the regular-season block, as the 2026 schedule notes
confirm for 401857321). The 2026 check against `notes_headline` still has to
pass. If a season is still ambiguous, its final is not removed and the
season is named in the results.

## Disclosure note (added 2026-12-18, after the review of PR 400; no rule changed)

"Before any score" in the Amendment 1 heading is not accurate. Before it was
committed, a code rehearsal (`HA_DRY=1`, seasons 2019-2024 only) had printed
fit-period scores in the session: with 2019, 2021 and 2022 as fit seasons and
2023-2024 as a mock holdout, the refitted fixed size, its log-loss difference
from 2.40 with intervals, the chosen running step and the flat log-loss
region. Amendment 1 changes only which 2023 and 2026 games are taken as the
Cup final (by date and game id, checked against the 2026 schedule notes) and
reads no score, but it was written after those scores had been seen. The
write-up's Verification section says this in full.
