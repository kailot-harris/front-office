# NFL home advantage by season and the size of the forecast's home term: rules fixed before any forecast is scored (NFL_analytics#439)

Skill: stat-study v1.2. Research only: nothing here changes the pipeline or the site.
Script: `tools/home_advantage_study.R` (helpers in `tools/home_advantage_helpers.R`). The rules
phase (`HA_PHASE=rules`) reads the schedules cache, counts games and checks the data; it fits
nothing and scores no forecast. Its output is `docs/research/home_advantage_rules.json`. The
commit that adds this note is the point after which no rule changes. Seed: 439.

**The holdout is not blind for the league-wide home margin.** `config.R`'s own comment on
`NFL_HCA` prints the mean home margin for 2016-2025 (1.93 points) and 2021-2025 (2.25), and the
companion NBA study (NBA_analytics#571) reported a gradual fall there. No forecast of this study
has been scored on the holdout seasons before this commit, but the reader should know those
league means were seen first. The current constant was itself derived from the holdout seasons,
so on the holdout it is in-sample: that favours the reference, not the challengers.

## Production today (part 1, read from code on this branch)
- `config.R`: `NFL_HCA <- 1.93` points, the mean home margin over 2016-2025 (derived by
  `tools/derive_nfl_constants.R`).
- The game forecast is built in `team_ratings_engine.R` (`run_team_ratings()`) and combined by
  `compute_game_forecast()` in `tools/forecast_engine.R`: `0.5 x ridge_margin + 0.5 x
  elo_margin`, then `pnorm(margin / NFL_MARGIN_SIGMA)` with `NFL_MARGIN_SIGMA = 12.60`.
  - The ridge half (`fit_ridge_massey()`, `tools/ridge_massey_model.R`) carries no explicit home
    term: glmnet's intercept learns one from all earlier seasons' games, refit each run.
    `NFL_HCA` enters the ridge half only in the fallback when the ridge fit fails
    (`ridge_margin <- (home_rating - away_rating) + NFL_HCA`).
  - The Elo half adds `ELO_HCA_POINTS = 48` Elo points (`tools/elo_model.R`), divided by
    `ELO_POINTS_PER_MARGIN_PT = 25`: 1.92 points, a FiveThirtyEight reference value, not
    re-derived here.
  - `NFL_HCA` is used directly by `playoff_odds_engine.R` (`pnorm((rating_diff + NFL_HCA) /
    NFL_MARGIN_SIGMA)`), by `playoff_simulator.R` (no home term in the Super Bowl), by
    `get_ridge_coefficient_list()` in `prediction_accuracy_logger.R` (fallback intercept) and is
    published by `export_live_params.R` and `export_web_datasets.R`.
- Neutral sites: none of these paths reads `location`. A neutral-site or international game gets
  the full home term for the team listed as home. The prediction log records a `neutral` flag
  but nothing uses it in the forecast.
- Rest and travel: not in the forecast. `compute_game_forecast()` takes no fatigue term
  (`tests/test_forecast_engine.R` checks fatigue has no effect); `run_elo_walkforward()`
  computes a fatigue-adjusted probability that the live forecast does not use.

## Data
- Source: the pipeline's schedules cache (`CACHE_SCHEDULES`, `nflreadr::load_schedules()`),
  read in place, read-only; nothing is downloaded. Seasons 2002 (`MODERN_ERA_START_SEASON`) to
  2026. 2026 is in progress: shown, never fitted.
- Fit seasons: 2002-2015. Holdout, scored once: 2016-2025 (2020 inside it).
  Shown once, never fitted: 2026 to date.
- Margin = home score minus away score, overtime included. Ties count as half a home win in win
  shares and as an outcome of 0.5 in scores; their count is reported.
- Neutral games, two kinds, every one listed by name in the results:
  1. `location == "Neutral"` in the cache (international games, Super Bowls, relocations).
  2. Listed as a home game but played at a stadium (`stadium_id`) other than the home team's
     most-used stadium that season ("played elsewhere", e.g. a Toronto game).
  Both kinds are left out of every home-advantage estimate and from the main forecast scores.
  Sensitivity: kind 2 counted as home games, as listed. Neutral games are also scored on their
  own (part 4c).
- 2020 (empty or limited stadiums): every part is reported with and without 2020; trend and
  reliability use the without-2020 set as the main result.
- Regular season is the main population; postseason (non-neutral) is reported apart.

## Part 2: home win share and margin by season
Per season: games, home wins, ties, win share, mean home margin, and the mean **adjusted**
margin (home margin minus the Elo expectation below, i.e. what is left for a home term), each
with a 95% percentile interval, 1,000 resamples, three ways: game bootstrap; week block (all
games of a season-week together); home team-season block. The number of blocks is stated.
Trend or step on the season means (weighted by games), 2002-2025 without 2020: constant,
straight line and one step (best break, at least three seasons each side, chosen again inside
each fold) compared by leave-one-season-out squared error; the line's slope with a season-block
interval (seasons resampled). Repeated with 2020. Fit-period mean vs holdout-period mean, with
week-block and team-season-block intervals of the difference.

## Part 3: is home advantage a team trait?
Team-season figure: mean home margin minus mean road margin (raw), and the same on adjusted
margins; non-neutral regular-season games, 2002-2025 without 2020.
- Within season: home and road games each numbered in date order, odd to half A and even to
  half B; n = 1 to 4 per half of each kind; Pearson r across team-seasons with all games present
  (at least 30). Bars: rank at r >= 0.7, early read 0.5 to 0.7, hidden below 0.5, on the plain
  r; Spearman-Brown shown, labelled.
- Across seasons: team figure minus that season's league mean, season s against s+1, same team
  code both seasons; a relocated club (new code) drops out.
- Variance split: real share = (observed variance - chance variance) / observed, chance from
  each team-season's home and road margin variances over their game counts; team-season
  bootstrap interval.
- No per-team home term is scored in part 4. If part 3 meets the early-read bar, a per-team
  variant is recommended as a follow-up study, not added here.

## Part 4: does another home term forecast better?
Strength comes from production's own Elo: `run_elo_walkforward()` over all completed games from
2002 (regular season and postseason, as production does), `ELO_K_FACTOR = 28`, unchanged. Its
pre-game ratings give `d = (home_elo_pre - away_elo_pre) / 25` (no home term). The rating path
is the same in every variant; only the home term `h` differs. Forecast for every variant:
`p = pnorm((d + h) / NFL_MARGIN_SIGMA)`. Residual for estimating `h`: `margin - d`, non-neutral
regular-season games only.

Variants:
- **ref**: `h = NFL_HCA` (1.93).
- **zero**: `h = 0` (floor, a check that the home term matters at all).
- **fixed**: `h` = mean residual over the fit seasons before the scored season (fit phase); frozen
  at the 2002-2015 mean for the holdout and 2026.
- **season_prev**: `h` for season s = mean residual over seasons s-W to s-1. W from {1, 2, 3, 5, 8}.
- **dynamic**: Elo-style league term. Starts at the 2002 mean residual on the first game day of
  2003; games are forecast date by date with the term after the previous date; after each
  update game, `h <- h + lambda x (residual - h)`. lambda from {0.0005, 0.001, 0.002, 0.005,
  0.01, 0.02}. Carries across seasons.

Fit phase (walk-forward, never leave-one-season-out, so no tuned figure is ever touched by a
game it is scored on): each fit season 2005-2015 is scored with W and lambda chosen by regular
season Brier on scored fit seasons strictly before it (from 2003; 2002 is the Elo burn-in and is
never scored). Then W and lambda are chosen on 2003-2015, written to
`docs/research/home_advantage_frozen.json` with the fixed term, and committed before the holdout
is loaded for scoring. The season_prev and dynamic terms keep moving through the holdout using
results of earlier games only (that is the forecast they describe); W and lambda do not change.

Look-ahead test (unit test and in the script): replacing every result on or after a cut date
changes no forecast before that date in any variant, and leaves the W and lambda chosen for a
season unchanged when the results of that season and later are replaced.

Scores: Brier (main) and log-loss (clamped at 1e-6), calibration by fifth of `p`. Sets:
(a) non-neutral regular season (main); (b) non-neutral postseason; (c) neutral games, where each
variant is scored with its `h` (what production does) and with `h = 0`; (d) main set without
2020. Fewer than 30 games: "too few to judge".

Intervals: 2,000 resamples, seed 439, paired (variant minus ref on the same resamples), three
ways: game, week block, home team-season block, with block counts. Verdict per variant on the
holdout main set: **better** if both block intervals lie wholly below 0, **worse** if both lie
wholly above, otherwise **cannot be told apart**. The fit-season verdict is shown beside it; if
they disagree, both are reported and the holdout one stands.

The holdout is scored once. Its per-game forecasts are written to
`docs/research/home_advantage_study_games.csv` as soon as they are computed; the script refuses
to forecast again if that file exists and re-reads it instead. A crash after that point is
reported in the write-up.

## Part 5: production's logged forecasts
`web/public/data/forecast_ledger.json`, rows with `kind == "genuine"` and a result (2026 only).
Each logged probability is moved on the probit scale, `pnorm(qnorm(p) + delta / 12.60)`, for
delta from -3 to +3 points in steps of 0.1; Brier curve, the delta with the lowest Brier, and
the Brier difference at that delta against delta = 0 with game and week-block intervals.
**In-sample and one partial season**: reported, not used for any recommendation beyond what its
interval allows. Neutral games in those rows are counted and also reported apart. The study
script reads this published file the plain way (`jsonlite::fromJSON`), so the aggregator's
fabrication guard may flag it; that is reported, not dodged.

## Checks
- Data: per season, games, duplicates, missing scores, missing `location`/`stadium_id`, ties,
  game types; every neutral and played-elsewhere game listed.
- Hand-check: the neutral and played-elsewhere lists (well under 100) are read in full by the
  study author against the stadium name in the same table; this is labelled a reading of the
  source table, not of an outside source.
- Second derivation: per-season home margins recomputed by a plain loop from the raw cache; the
  ref and best-variant holdout Brier recomputed by a separate plain loop.
- Every figure in the write-up and PR body is rendered from the committed results JSON by
  `tools/home_advantage_render.R`; its `--check` mode fails if the committed write-up differs.
