# Home advantage study: rules fixed before any score (MLB-Analytics#307)

Skill: stat-study v1.2. Seed 307. Research only: nothing here changes the
pipeline, the forecast or the site.

These rules were committed before the study script existed. The fit stage may
read fit seasons only. The holdout seasons are read once, in the holdout stage,
after the fit results are committed.

## Disclosure: what was seen before these rules

- The production code and config (`config.R`, `mlb_elo_engine.R`).
- SB-8d (MLB-Analytics#228). Its committed per-season estimates of the
  home edge (in Elo points, adjusted for team strength, rest, travel and
  pitchers) cover every season 2012-2026, including the holdout seasons
  below. No raw home win share and no score of any candidate here was seen.
  The holdout is fixed by rule (most recent completed seasons), not by those
  figures.
- Game counts per season listed by the API at fetch time (about 2,490-2,550
  rows a season, all game types).

## Question, unit, population

- **Question:** does the home side in MLB still win as often as the forecast's
  fixed home term assumes, and has that changed over the seasons?
- **Unit:** the game (regular season). For reliability, the team-season.
- **Population:** MLB regular-season games 2012-2026 with a final result.
  Postseason is counted and reported apart, as "too few to judge".

## Seasons

- MLB is in its offseason (2026-12-18). Every season to 2026 is complete.
- **Fit seasons:** 2012-2019 and 2021-2023.
- **Holdout seasons:** 2024, 2025, 2026, the three most recent completed seasons.
- **2020:** dropped from fitting (60-game season, no fans, regional schedule).
  It is shown with a with-and-without sensitivity run on the descriptive
  figures, and is never used to tune or score part 4.

## Data

- **Source:** MLB Stats API schedule endpoint, final scores and venue. One request
  per season for 2012-2023 and 2025 (`tools/home_advantage_fetch_schedules.R`).
  2024 and 2026 come from the repo's cached `cache/ingest/mlb_schedule_<S>.rds`.
- **Kept:** game type R; status Final, Completed Early or Game Over; both scores
  present; one row per `game_pk` (the final one). Ties (`isTie`) are dropped
  and named.
- **Neutral-site and away-from-park games:** for each home team-season, the main
  venue is the venue holding most of its home games. A game at any other venue is
  "away from main park". These games are excluded from the main figures, then
  counted and named by venue and date; a sensitivity run includes them. This
  covers special-event games (London, Mexico City, Seoul, Tokyo and others),
  makeup games played in the visitor's park, and split-venue seasons.
- **Relocated team-seasons:** a team-season whose main venue is not the team's
  most-used venue across 2012-2026. They are named and kept in the main figures;
  a sensitivity run drops them.
- **Doubleheaders:** both games are kept and counted per season. Scheduled
  7-inning games (2020-2021 doubleheaders) are counted; a sensitivity run drops
  them.
- **Series:** (season, home team, home team's series number from the API). As a
  second derivation, a contiguity rule also builds series: the same opponent on
  consecutive home dates with gaps of at most 3 days. Agreement between the two
  is reported.

## Part 1: production's home term

Report the file, function, constant and units. Report the road travel term
and its value. Report the equal-strength home win probability these imply:
p0 = 1 / (1 + 10^(-(20 + 0.31 x 500^(1/3)) / 400)). Report what else carries
part of the home figure: pitchers (separate term) and park factors (read by
the engine, absent in research reruns).

## Part 2: home win share and margin by season

- **Main measure:** home win share = home wins / games, with the count beside it.
- **Intervals:** 95% percentile, 1000 resamples, seed 307, from three bootstraps
  reported side by side: by game, by series block, by home team-season block.
- **Margin:** the home side does not bat in the bottom of the ninth when it leads,
  so home margins in home wins are cut short.
  - Win share is the headline.
  - Margin is reported as the mean final run difference (home minus road),
    labelled as cut short.
  - Where the linescore is known (fetched seasons), the run difference after
    eight innings is also reported, as is the share of home wins with no
    bottom ninth.
- **Trend:** the least-squares slope of home win (0/1) on season, in percentage
  points per season, with series-block and home team-season-block intervals.
  It is computed on fit seasons in the fit stage and on all seasons except 2020
  in the holdout stage. A slope interval that includes 0 is reported as "no
  trend that can be told from chance".
- **Breaks:** two contrasts fixed here, each a difference in home win share with
  intervals.
  - 2012-2019 against 2021-2026, around the extra-innings runner rule from 2020.
  - 2021-2022 against 2023-2026, around the pitch clock from 2023.
  - Rule changes are reported beside any difference, never as its reason.
- **Season-to-season variation:** a chi-square test that all seasons except 2020
  share one home win share. The test assumes independent games, which series
  structure breaks; this is stated next to the result. The between-season
  variance beyond chance is also reported.
- **Fit vs holdout:** pooled share in fit seasons against holdout seasons, with
  intervals (the NBA companion's headline comparison).

## Part 3: is home advantage a team trait?

- **Measure per team-season:** H = home win share minus road win share, same
  team and season. The difference removes the team's strength without any
  model, so no outcome-based control enters.
- **Split-half:**
  - Home games are numbered in date order, and road games separately.
  - Half A takes the odd home and odd road games; half B takes the even ones.
  - The grid is n = 10, 15, 20, 25, 30, 35, 40 home games and n road games per
    half. A team-season enters a grid point if both halves reach n home and n
    road games.
  - The statistic is Pearson r across team-seasons, with at least 30
    team-seasons per point.
  - Intervals come from 1000 resamples by team-season. Spearman-Brown is
    reported, labelled.
- **Bars:** rank at r >= 0.7, early read 0.5-0.7, otherwise do not rank, all on the
  plain r at n per half.
- **Variance split:** the variance of H across team-seasons against the variance
  expected from chance alone (binomial on home and road games).
- **Second derivation:** the first n home and road games against the rest of the
  season.
- **Persistence:** r of the same franchise's H in season s and s+1.
- **Stages:** fit seasons in the fit stage; all seasons except 2020 in the holdout
  stage as an extension.

## Part 4: out of sample

- SB-8d (#228) already compared, walk-forward on 2018, 2019 and 2021-2026, with
  the full Elo chain: a fixed 20 against 14.9, a season prior and an in-season
  update. Those results are reported as that work's, with how they were made,
  and are not re-run here. They are not re-verified unless the full refetch is
  approved later.
- This study adds only a check that needs final scores alone: the
  equal-strength home share each candidate implies, scored as a constant
  forecast of home win on the holdout games. This tests the overall size of
  the home figure (calibration-in-the-large), not the full forecast.
- **Candidates:**
  - **C0 production:** p0 from part 1. This is the named baseline.
  - **C1 fixed, refitted:** the pooled home win share of the fit seasons.
  - **C2 season-updated:** the previous completed season's share (2023 for 2024,
    2024 for 2025, 2025 for 2026).
  - **C3 running:**
    - An exponentially weighted home share with half-life h games. It starts
      at C1 on the first holdout date and carries across seasons.
    - It updates only after each date's games, so games on the same date never
      inform each other.
    - h is chosen from {250, 500, 1000, 2500, 5000, 10000, Inf} by walk-forward
      Brier on fit seasons 2014-2019 and 2021-2023. Each tuning season starts
      from the pooled share of the earlier fit seasons. Ties go to the larger h.
    - The tuning never reads a holdout game. A unit test flips holdout
      outcomes and checks that h and every pre-game figure before the flipped
      date are unchanged.
- **Scores:** Brier (main) and log-loss on holdout regular-season games, excluding
  away-from-main-park games. Differences are against C0.
  - Intervals: paired bootstrap by game, by series and by home team-season, 2000
    resamples each.
  - A candidate is "closer than production" only if all three intervals lie
    below 0, and "further than production" only if all three lie above 0.
    Otherwise it "cannot be told apart".
  - Scored once. If a run fails after scores are computed, that is said in the
    write-up.
- **Not tuned on the holdout:** nothing in C0-C3 reads a holdout outcome before the
  game it forecasts.

## Part 5: production's logged forecasts

`web/public/data/forecast_ledger.json` holds 2026 rows only, all
`kind = "backtest"`; none were logged before the game. If it is used, it is
labelled a backtest, in-sample for the engine settings shipped after SB-8c,
and scored only as a description: mean forecast against observed home share.
The script reads it the plain way.

## Outputs

- `tools/home_advantage_study.R` (stage `HA307_STAGE=fit` or `holdout`;
  `HA307_N_BOOT` shrinks resamples for a smoke run).
- `docs/research/home_advantage_study_results.json`.
- `docs/research/home_advantage_study_games.csv`.
- `docs/research/home_advantage_study.md`, rendered from the JSON by
  `tools/home_advantage_render.R`, with a check mode that fails on any mismatch.
  The PR body comes from the same renderer.
- Unit tests in `tests/testthat/test-home-advantage-study.R`.
