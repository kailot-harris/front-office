# WNBA: percentile and z-score inventory

> **Draft — awaiting owner sign-off (#344)**
>
> Applies [the convention](../zscore-convention.md) to every stat shown on the
> WNBA site, by hub and tab. Read from the aggregator mirror `wnba/` (mirrors
> WNBA `main`) on 2026-12-09. Read only; nothing here changes code or data.

How to read the table: as in the [NBA inventory](nba.md#nba-percentile-and-z-score-inventory).
Tabs come from `wnba/web/lib/foSportConfig.ts:24-51`; files are under
`wnba/web/public/data/`; components under `wnba/web/components/`. Peer
`L+P` = league and position (G, F, C); `teams` = the 15 teams; `coaches`
= the 15 head coaches. Season: 2026 (most recently completed). Every
minimum is **pending #335**.

The WNBA files have the same shapes as NBA for projections, leader cards,
DNA, defense, cap and coaching. WNBA has no Momentum, Live wall or
Rotations tab and its clutch file is much thinner.

## Summary

| Hub | Rows | Plain | Transformed | Leave alone | Cross-reference or kept | z today (rows) |
| --- | --- | --- | --- | --- | --- | --- |
| Today | 4 | 0 | 0 | 4 | 0 | 0 |
| Standings & Playoffs | 12 | 1 | 0 | 10 | 1 | 0 |
| Players | 44 | 8 | 25 | 9 | 2 | 5 |
| Roster & Payroll | 10 | 2 | 2 | 5 | 1 | 0 |
| Model | 4 | 0 | 0 | 4 | 0 | 0 |
| **Total** | **74** | **11** | **27** | **32** | **4** | **5** |

"Cross-reference or kept" rows repeat values ranked in another row (copies) or keep an existing flag unchanged. "z today" counts rows whose stat already has a z-score or `is_outlier` in the published file.

## Today

### Matchups (`app/matchups/page.tsx`, `MatchupsClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-001 | Projected margin | `matchups_slates.json` | `matchups[].projected_margin` | no | leave alone (LA-model) | — | — | — |
| W-002 | Home win probability | `matchups_slates.json` | `matchups[].home_win_prob` | no | leave alone (LA-prob) | — | — | — |
| W-003 | Scores and actual margin | `matchups_slates.json` | `matchups[].home_score`, `away_score`, `actual_margin` | no | leave alone (LA-context) | — | — | — |
| W-004 | Weekly grading counts and accuracy | `matchups_slates.json` | `summary.*`, `weeks[].total_games\|completed_games\|graded_games\|correct_games\|accuracy_pct`, `provenance.basis_counts.*` | no | leave alone (LA-model) | — | — | — |

## Standings & Playoffs

### Standings (`app/page.tsx`, `StandingsClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-005 | Projected wins, losses, win % | `projections_season_teams.json` | `[].proj_wins`, `proj_losses`, `win_pct`, `ensemble_mean_wins` | no | leave alone (LA-model) | — | — | — |
| W-006 | Projected win range | `projections_season_teams.json` | `[].ensemble_p10`…`ensemble_p90`, `ensemble_sd_wins` | no | leave alone (LA-model) | — | — | — |
| W-007 | Playoff and title chances | `projections_season_teams.json` | `[].ensemble_playoff_prob`, `ensemble_title_prob` | no | leave alone (LA-prob) | — | — | — |
| W-008 | Model settings shown in the header | `projections_models_metadata.json` | `n_simulations`, `margin_sigma`, `home_court_advantage`, `models.*.weight` | no | leave alone (LA-model) | — | — | — |

### Playoff Simulator (`app/playoffs/page.tsx`, `PlayoffSeriesClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-009 | Regular-season wins | `playoff_series_matchups.json` | `teams.{team}.regularWins` | no | leave alone (LA-model) | — | — | — |
| W-010 | Playoff-adjusted net rating | `playoff_series_matchups.json` | `teams.{team}.playoffNetRtg` | no | plain | teams | possessions | pending #335 |
| W-011 | Top-3 talent bump, tactical ratings | `playoff_series_matchups.json` | `teams.{team}.top3TalentBump`; `tacticalRatings.perimeterCreation`, `dropVulnerability`, `interiorDominance`, `clutchExecution` | no (bump derived from `pra_zscore`, `export_web_json.R:722`) | leave alone (LA-model, LA-rating) | — | — | — |
| W-012 | Rotation player lines | `playoff_series_matchups.json` | `teams.{team}.rotation[].pts`, `reb`, `ast`, `regularMpg`, `playoffMpg` | no | as W-020 to W-024 (copies) | — | — | — |
| W-013 | Series chances and margins | `playoff_series_matchups.json` | `sampleMatchups[].winProbA\|B`, `sweepProb`, `avgGames`, `gameDistributions[].probPct`, `ratingDiffRaw`, `tacticalMismatchAdjustment`, `netRatingMargin`, `tacticalEdges[].deltaMargin` | no | leave alone (LA-prob, LA-model) | — | — | — |
| W-014 | Past brackets (2022-2025 scores) | `playoff_series_matchups.json` | `historicalBrackets.<year>[].games[].scoreA\|scoreB`, `gamesPlayed`, `seriesLength` | no | leave alone (LA-context; earlier seasons, never in a peer group) | — | — | — |

### Postseason (`app/bracket-2026/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-015 | Series forecasts and results | `playoff_bracket_2026.json` | `series[].prediction.forecast.pHighSeedWin`, `pLowSeedWin`, `expectedGames`, `lengthDistribution[].probability`, `netHighAdj`, `netLowAdj`; `series[].games[].scoreA\|scoreB`, `winsA`, `winsB` | no | leave alone (LA-prob, LA-model, LA-context) | — | — | — |
| W-016 | Finals game predictions and backtest | `finals_game_predictions_2026.json`, `finals_series_backtest_2026.json` | all numeric keys | no | leave alone (LA-model) | — | — | — |

## Players

### Ratings (`app/players/page.tsx`, `PlayersClient.tsx`, leader cards)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-017 | Projected points (per game, total) | `projections_season_players.json` | `[].proj_pts`, `proj_pts_total` | yes: `pts_zscore` (league pool, plain; `export_web_json.R:499`) | transformed (sqrt) | L+P | games | pending #335 |
| W-018 | Projected rebounds | `projections_season_players.json` | `[].proj_reb`, `proj_reb_total` | yes: `reb_zscore` | transformed (sqrt) | L+P | games | pending #335 |
| W-019 | Projected assists | `projections_season_players.json` | `[].proj_ast`, `proj_ast_total` | yes: `ast_zscore` | transformed (sqrt) | L+P | games | pending #335 |
| W-020 | Projected PRA | not published; propose `proj_pra` | — | yes: `pra_zscore` (shown) | transformed (sqrt) | L+P | games | pending #335 |
| W-021 | Projected minutes and games | `projections_season_players.json` | `[].proj_mpg`, `proj_games`, `proj_min_total` | no | leave alone (LA-context) | — | — | — |
| W-022 | Projection ranges | `projections_season_players.json` | `[].pts_p10`, `pts_p90`, `pts_sd` (shown); other `*_p*` | no | leave alone (LA-model) | — | — | — |
| W-023 | Outlier flag | `projections_season_players.json` | `[].is_outlier` (`export_web_json.R:503`) | the flag | kept as is; new marker per convention 3.5 | — | — | — |

Leader cards, `player_leaders.json`, key
`cards[key=<card>].leaders.{all,G,F,C}[].value`; same 21 cards as NBA,
units from each card's `unit`.

| ID | Stat (card key) | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-024 | Points per game (`pts`) | `player_leaders.json` | `cards[pts]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-025 | 3-pointers made per game (`fg3m`) | `player_leaders.json` | `cards[fg3m]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-026 | Usage rate (`usg_pct`) | `player_leaders.json` | `cards[usg_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| W-027 | Field goal % (`fg_pct`) | `player_leaders.json` | `cards[fg_pct]…value` | no | transformed (logit) | L+P | FGA | pending #335 |
| W-028 | 3-point % (`fg3_pct`) | `player_leaders.json` | `cards[fg3_pct]…value` | no | transformed (logit) | L+P | 3PA | pending #335 |
| W-029 | Free throw % (`ft_pct`) | `player_leaders.json` | `cards[ft_pct]…value` | no | transformed (logit) | L+P | FTA | pending #335 |
| W-030 | Effective FG % (`efg_pct`) | `player_leaders.json` | `cards[efg_pct]…value` | no | plain | L+P | minutes | pending #335 |
| W-031 | True shooting % (`ts_pct`) | `player_leaders.json` | `cards[ts_pct]…value` | no | plain | L+P | minutes | pending #335 |
| W-032 | Assists per game (`ast`) | `player_leaders.json` | `cards[ast]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-033 | Assist rate (`ast_pct`) | `player_leaders.json` | `cards[ast_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| W-034 | Turnovers per game (`tov`) | `player_leaders.json` | `cards[tov]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-035 | Turnover rate (`tov_pct`) | `player_leaders.json` | `cards[tov_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| W-036 | Rebounds per game (`reb`) | `player_leaders.json` | `cards[reb]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-037 | Offensive rebounds per game (`oreb`) | `player_leaders.json` | `cards[oreb]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-038 | Offensive rebound rate (`orb_pct`) | `player_leaders.json` | `cards[orb_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| W-039 | Defensive rebound rate (`drb_pct`) | `player_leaders.json` | `cards[drb_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| W-040 | Steals per game (`stl`) | `player_leaders.json` | `cards[stl]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-041 | Blocks per game (`blk`) | `player_leaders.json` | `cards[blk]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| W-042 | Offensive RAPM (`orapm`) | `player_leaders.json` | `cards[orapm]…value` | no | plain | L+P | possessions per side | pending #335 |
| W-043 | Defensive RAPM (`drapm`) | `player_leaders.json` | `cards[drapm]…value` | no | plain | L+P | possessions per side | pending #335 |
| W-044 | Total RAPM (`total_rapm`) | `player_leaders.json` | `cards[total_rapm]…value` | no | plain | L+P | possessions per side | pending #335 |
| W-045 | Card context and season totals | `player_leaders.json` | `cards[].leaders.*[].rank\|sample\|required\|team_games_played`, `qualified_count.*`, `minimum_*`, `season_totals.*` | no | leave alone (LA-context) | — | — | — |

### DNA (`app/player-dna/page.tsx`, `PlayerDnaClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-046 | Skill axes (12) | `player_dna_profiles.json` | `[].skillVector.rim_fg`, `paint_power`, `cns_3p`, `pullup_3p`, `ft_pct`, `ast_pct`, `tov_control`, `rim_protection`, `perimeter_havoc`, `d_rapm`, `oreb`, `dreb` | no (ecdf percentiles, `build_player_dna_dataset.R:281-288`) | leave alone (LA-pctl) | — | — | — |
| W-047 | Category scores and overall rating | `player_dna_profiles.json` | `[].categoryScores.*`, `overallRating` | no | leave alone (LA-pctl) | — | — | — |
| W-048 | Projection tiles | `player_dna_profiles.json` | `[].projPts`, `projReb`, `projAst`, `projMpg` | (copies) | as W-017 to W-021 | — | — | — |
| W-049 | Similarity and map | `player_dna_profiles.json` | `[].similarPlayers[].similarityPct`, `manifoldX`, `manifoldY` | no | leave alone (LA-context) | — | — | — |

### Clutch (`app/clutch/page.tsx`, `ClutchClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-050 | Clutch FG % | `clutch_leverage_metrics.json` | `[].clutchFgPct` | no | transformed (logit) | L+P | clutch FGA (`clutchFga`) | pending #335 |
| W-051 | Clutch points per possession | `clutch_leverage_metrics.json` | `[].clutchPpp` | no | plain | L+P | clutch scoring plays | pending #335 |
| W-052 | Clutch points | `clutch_leverage_metrics.json` | `[].clutchPoints` | no | transformed (sqrt) | L+P | clutch FGA | pending #335 |
| W-053 | Clutch sample | `clutch_leverage_metrics.json` | `[].clutchFga`, `clutchScoringPlays` | no | leave alone (LA-context) | — | — | — |

The WNBA clutch file has no position field; the position comes from
`projections_season_players.json` by `player_id` (to be checked in the
WNBA phase).

### Defense (`app/defense/page.tsx`, `DefenseClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-054 | Defensive RAPM | `defensive_metrics.json` | `[].dRapm` | no | plain | L+P | possessions per side | pending #335 |
| W-055 | Rim FG% allowed vs expected | `defensive_metrics.json` | `[].rimDfgDelta` | no | plain | L+P | rim shots defended (`rimDefenseSample`) | pending #335 |
| W-056 | Rim deterrence index | `defensive_metrics.json` | `[].rimDeterrenceIndex` (0 to 1,196, long tail) | no | transformed (normal_score) | L+P | rim shots defended (`rimDefenseSample`) | pending #335 |
| W-057 | Versatility score | `defensive_metrics.json` | `[].versatilityScore` | no | transformed (normal_score) | L+P | matchup possessions (`matchupSample`) | pending #335 |
| W-058 | Matchup distribution and samples | `defensive_metrics.json` | `[].matchupDist.*`, `rimDefenseSample`, `matchupSample`, `projMpg` | no | leave alone (LA-context) | — | — | — |

### Spatial Charts (`app/shots/page.tsx`, `ShotsExplorerClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-059 | Player zone FG% (in the browser from shots) vs league | `shots/<player_id>.json`, `shots_metadata.json` | `shots[]`, `league_averages[].lg_fg_pct` | no | transformed (logit); needs a published per-player zone table | L+P | zone FGA | pending #335 |
| W-060 | Shot counts | `shots_index.json`, `shots_metadata.json` | `[].total_shots`, `total_shots_sampled`, `league_averages[].total_fga\|total_fgm` | no | leave alone (LA-context) | — | — | — |

## Roster & Payroll

### Payroll & Cap (`app/cap-sheet/page.tsx`, `CapSheetClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-061 | Cap constants and roster counts | `cba_cap_sheet.json` | `hardSalaryCap`, `capFloor`, `supermaxSalary`, `vetMaxSalary`, `vetMinSalary`, `rookieMinSalary`, `teams[].rosterCount` | no | leave alone (LA-context) | — | — | — |
| W-062 | Player salaries | `cba_cap_sheet.json` has no contract rows today (`teams[]` keys: `teamAbbr`, `teamName`, `conference`, `hardSalaryCap`, `capFloor`, `rosterCount`, `corePlayer`) | — | no | transformed (log) **if** salaries are published later; nothing to rank today | L+P | none | — |

### Coaching (`app/coaches/page.tsx`, `CoachesClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-063 | Coach impact rating | `coaching_metrics.json` | `[].metrics.coachImpactRating` | no | leave alone (LA-rating) | — | — | — |
| W-064 | Coaching wins added | `coaching_metrics.json` | `[].metrics.coachingWinsAdded` | no | plain | coaches | games | pending #335 |
| W-065 | Talent-expected and projected wins | `coaching_metrics.json` | `[].metrics.talentExpectedWins`, `actualProjectedWins` | no | leave alone (LA-model) | — | — | — |
| W-066 | After-timeout points per possession | `coaching_metrics.json` | `[].metrics.atoOffensivePpp`, `atoDefensivePppAllowed` | no | plain | coaches | ATO possessions | pending #335 |
| W-067 | Challenge success rate | `coaching_metrics.json` | `[].metrics.challengeSuccessRate` | no | transformed (logit) | coaches | challenges (`challengeAttempts`) | pending #335 |
| W-068 | Radar percentiles and tenure | `coaching_metrics.json` | `[].radarPercentiles.*`; `headCoach.tenureStart`, `tenureYears`, `registrySeason` | no | leave alone (LA-pctl, LA-context) | — | — | — |

### Offseason (`app/offseason/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| W-069 | Media coverage pulse | `offseason_monitor.json` | `editions[].mediaSentimentPulse.*` (article counts, mean sentiment, word counts) | no | leave alone (LA-context; not a player or team stat) | — | — | — |
| W-070 | Projection lines on the page | `projections_season_players.json` | `proj_*`, `pts_p10\|p90`, `pra_zscore` | (see W-017 to W-022) | as W-017 to W-022 | — | — | — |

## Model

| ID | Tab · page | Stat | File | Key | z today | Class |
| --- | --- | --- | --- | --- | --- | --- |
| W-071 | Diagnostics (`app/diagnostics/page.tsx`) | Accuracy, Brier, log loss, calibration, drift, residuals | `projections_diagnostics.json`, `projections_models_metadata.json` | `overallAccuracy`, `brierScore`, `logLoss`, `homeWinRate`, `calibration[].*`, `accuracyDrift[].*`, `residualDistribution[].*` | no | leave alone (LA-model) |
| W-072 | Variants (`app/variants/page.tsx`) | Variant wins, weights, accuracy | `variant_comparison.json`, `projections_season_teams.json`, `projections_models_metadata.json` | `variant_*_mean_wins`, `models.*.weight`, `populations[].variants[].*` | no | leave alone (LA-model) |
| W-073 | Retrospective (`app/retrospective/page.tsx`) | Projected wins vs bracket outcome | `projections_season_teams.json`, `playoff_bracket_2026.json` | `[].proj_wins`, `series[].*` | no | leave alone (LA-model) |
| W-074 | Gallery (`app/gallery/page.tsx`) | No stats | `visual_media_index.json` | `size_bytes`, `duration_ms` | no | leave alone (LA-context) |
