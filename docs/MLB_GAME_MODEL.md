# MLB game model (pre-game home win probability)

The game model is the starting-pitcher Elo engine in `mlb_elo_engine.R`
(`run_elo_engine()` -> `run_elo_chain()` -> `simulate_elo_walkforward()`).
Every setting is read from `config.R`; none is written into the engine.

## Settings (MLB-Analytics#231, shipped 2026-12-09)

| Setting | config.R | Value | Before #231 |
|---|---|---|---|
| K-factor | `MLB_ELO_K_FACTOR` | 4 | 4 (was hard-coded) |
| Home field (Elo points) | `MLB_ELO_HOME_FIELD_ADVANTAGE` | **20** | 14.9 |
| Road travel term | `MLB_ELO_TRAVEL_PENALTY_COEFFICIENT` | -0.31 x 500^(1/3) | same |
| Rest (points per day, max 3) | `MLB_ELO_REST_POINT_VALUE` | 2.3 | same |
| Starter blend | `MLB_ELO_STARTING_PITCHER_BLEND_COEF` | **3.5** | 4.7 |
| Pitcher rolling Game Score weight | `MLB_ELO_PITCHER_RGS_WEIGHT` | 0.10 | 0.10 (was hard-coded) |
| Team rolling Game Score weight | `MLB_ELO_TEAM_RGS_WEIGHT` | **0.025** | 0.05 (was hard-coded) |
| Carry-over kept (Test A) | `MLB_ELO_CARRYOVER_KEPT` | **0.5** | 0 (every team restarted at 1500) |
| Pitcher prior strength R | `MLB_ELO_PITCHER_PRIOR_R` | **10** | none (FanGraphs WAR seed) |
| Pitcher prior season weights | `MLB_ELO_PITCHER_PRIOR_WEIGHTS` | 5 / 4 / 3 | none |
| Seasons replayed before the target | `MLB_ELO_HISTORY_SEASONS` | 4 | 0 |

## How a game's probability is built

1. **Season start (Test A carry-over).** A team starts season S at
   `1500 + 0.5 x (its final rating in S-1 - the S-1 league mean)`.
   `run_elo_engine()` replays the seasons before the target to get those
   final ratings: up to `MLB_ELO_HISTORY_SEASONS` of them, stopping at the
   first season it cannot load. The oldest season replayed starts every team
   at 1500.
2. **Pitcher prior (SB-8c).** A starter's opening rolling Game Score is the
   5/4/3-weighted mean of his Game Scores in seasons S-1, S-2 and S-3,
   regressed toward the weighted league mean of those starts with
   `R x 5 = 50` weighted starts of league average. A starter with no earlier
   start has no prior and uses his team's rolling Game Score until his first
   start, as before. This replaces the old seed of 50 + 1.5 x prior-season
   FanGraphs WAR.
3. **Pre-game rating difference.**
   `(home Elo + 20 + home rest + 3.5 x (home starter rGS - home team rGS))
   - (away Elo - 0.31 x 500^(1/3) + away rest + 3.5 x (away starter rGS - away team rGS))`.
   Starters flagged as openers use the team value. Probability is
   `1 / (1 + 10^(-diff / 400))`.
4. **Update after the game.** Ratings move by `K x margin multiplier x
   (result - probability)`; the starter's rolling Game Score moves 10% of the
   way to his Game Score in that start and the team's 2.5%.

Only games before a game feed its probability. The postseason simulator
(`mlb_postseason_simulator.R`) and the playoff series simulator
(`mlb_series_simulator.R`, and its in-browser copy in
`web/components/PlayoffSeriesClient.tsx`) use the same home field, 20. The
series simulator also uses the same starter blend, 3.5. Until 2026-12-09 it
used its own playoff home field of 24 and a blend of 4.7.

## Evidence

Walk-forward research, archived in `docs/research/` and `tools/model_upgrade/`
(`docs/research/model_upgrade_sb8c.md`, `docs/research/model_upgrade_sb8e.md`;
SB-8b, SB-8c MLB-Analytics#226, SB-8e #229). Test seasons 2018, 2019 and
2021-2026 (19,435 regular-season games); settings were chosen on earlier
seasons only. Regular-season Brier change, x1e-4, 95% interval:

| Comparison | Brier change |
|---|---|
| Shipped settings vs the previous production model | **-20.5 [-26.0, -15.0]** |
| Shipped settings vs Test A alone | -4.2 [-7.1, -1.5] |
| Test A vs the previous production model | -16.2 [-20.8, -11.7] |

Most of the gain is in March-May, when carry-over replaces the 1500 restart.
SB-8e found that a decaying K and per-park home field do not help; neither
ships.

**Watch:** on the 318 postseason test games every candidate, including Test
A, scores slightly worse than the old model (shipped settings +15.6
[+0.1, +31.9] x1e-4). Track the postseason split after this change.

## Checks

`tests/testthat/test-elo-ship-231.R` checks that the settings load from
`config.R` and that, on a fixed four-season fixture, the production chain
gives the research engine's probabilities (`tools/model_upgrade/fast_engine.R`
`fe_chain()` with `tools/model_upgrade/sb8c_models.R` `pm_pitcher_prior()`)
to within 1e-9. The two research files are copied unchanged from
`mlb-model-upgrade` at fe0f4a2.

## Not changed by #231

- The season-projection Elo variant in `tools/export_web_data.R` still uses a
  fixed 4.7 x (team rGS - league mean rGS) term; it is not the game model.
- `docs/MLB_CONSTANTS_STUDY.md` records the 2026-12-04 single-season study
  of the old settings and says so at the top. `tools/study_mlb_constants.R`
  grades whatever config.R holds, one season at a time, without the carry-over
  or the Game Score seed.
