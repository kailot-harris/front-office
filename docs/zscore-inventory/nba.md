# NBA: percentile and z-score inventory

> **Draft — awaiting owner sign-off (#344)**
>
> Applies [the convention](../zscore-convention.md) to every stat shown on the
> NBA site, by hub and tab. Read from the aggregator mirror `nba/` (mirrors
> NBA `main`) on 2026-12-09. Read only; nothing here changes code or data.

How to read the table:

- **Tabs** come from `nba/web/lib/foSportConfig.ts:22-52`. **Page** is the
  route's `app/<route>/page.tsx` and its main client component under
  `nba/web/components/`.
- **File** is under `nba/web/public/data/`. **Key** is the path inside the
  file (`[]` = each row). A row may group keys that share class, peer group
  and sample unit.
- **z today:** `no`, or `yes` with the existing key.
- **Class:** `plain`, `transformed (<z_type>)`, or `leave alone (<code>)`
  (codes in convention section 3.2).
- **Peer:** `L` = league, `L+P` = league and position (G, F, C), `teams` =
  the 30 teams, `coaches` = the 30 head coaches. All peer groups are the
  2026-27 season only.
- **Min:** every minimum is **pending #335**; the column only repeats this
  for ranked rows.
- The player detail panel (`components/playerDetail/PlayerPanel.tsx`) opens
  from many pages and reuses the rows of the Players hub; it is not listed
  again.

## Summary

| Hub | Rows | Plain | Transformed | Leave alone | Cross-reference or kept | z today (rows) |
| --- | --- | --- | --- | --- | --- | --- |
| Today | 20 | 5 | 1 | 14 | 0 | 7 |
| Standings & Playoffs | 12 | 1 | 0 | 9 | 2 | 1 |
| Players | 56 | 12 | 28 | 14 | 2 | 5 |
| Roster & Payroll | 15 | 2 | 3 | 10 | 0 | 0 |
| Model | 3 | 0 | 0 | 3 | 0 | 0 |
| **Total** | **106** | **20** | **32** | **50** | **4** | **13** |

"Cross-reference or kept" rows repeat values ranked in another row (copies) or keep an existing flag unchanged. "z today" counts rows whose stat already has a z-score or `is_outlier` in the published file.

## Today

### Matchups (`app/matchups/page.tsx`, `MatchupsClient.tsx`, `gameDetail/GameDetailSections.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-001 | Predicted margin | `matchups_slates.json` | `matchups[].predicted_margin` | no | leave alone (LA-model) | — | — | — |
| N-002 | Win probability (home, away) | `matchups_slates.json` | `matchups[].predicted_home_win_prob`, `predicted_away_win_prob` | no | leave alone (LA-prob) | — | — | — |
| N-003 | Final scores | `matchups_slates.json` | `matchups[].home_score`, `away_score` | no | leave alone (LA-context) | — | — | — |
| N-004 | Slate counts (projected, graded games) | `matchups_slates.json` | `slates[].logged_projection_total`, `ratings_projection_total`, `ensemble_projection_total`, `graded_total`, `total_games`, `completed_games`, `pending_games` | no | leave alone (LA-context) | — | — | — |
| N-005 | Game explainability factors | `explainability/<game_id>.json` | `data.xgboost_shap.factors[].feature_value`, `shap_prob_approx`, `shap_log_odds` | yes: `factors[].z_score` (model feature standardisation; published, not displayed) | leave alone (LA-model) | — | — | — |
| N-006 | Live player impact used by the live companion | `live_params.json` | `player_values.by_athlete_id.{id}.impact_pts`, `mpg` | no | leave alone (LA-model) | — | — | — |

### Live wall (`app/live-wall/page.tsx`, `live/LiveWall.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-007 | Live win probability and live box lines | computed in the browser from the live feed and `live_params.json` (`win_probability.*`, `elo.*`) | — | no | leave alone (LA-model; in-game, not a season stat) | — | — | — |

### Momentum (`app/momentum/page.tsx`, `MomentumClient.tsx`)

File `momentum_board.json`; every key is under `boards.<5|10|18>.rows[]` (one
board per window).

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-008 | Combined momentum score | `momentum_board.json` | `combined_score.value`, `rank`, `rank_history[].combined_score` | yes: weighted sum of the component z-scores | leave alone (LA-z) | — | — | — |
| N-009 | Score components | `momentum_board.json` | `combined_score.components.form_z`, `trend_z`, `residual_z`, `elo_z` | yes: these keys (`build_momentum_dataset.R:557-575`) | leave alone (LA-z); brought under the display spec only | — | — | — |
| N-010 | Offensive, defensive, net rating (window, season, change) | `momentum_board.json` | `ratings.ortg\|drtg\|net.value`, `.season`, `.change` | no | plain | teams | possessions (window games) | pending #335 |
| N-011 | Model residual | `momentum_board.json` | `model_residual.value` | yes: `residual_z` | plain (new `percentile_league`; keep `residual_z`) | teams | games in window | pending #335 |
| N-012 | Opponent-adjusted form | `momentum_board.json` | `opponent_adjusted_form.value` | yes: `form_z` | plain (new `percentile_league`; keep `form_z`) | teams | games in window | pending #335 |
| N-013 | Four-factor drivers | `momentum_board.json` | `drivers.efg_offense`, `efg_defense`, `tov_offense`, `tov_defense`, `oreb_offense`, `oreb_defense`, `ft_rate_offense`, `ft_rate_defense`, `unexplained` | no | plain (signed contributions) | teams | possessions | pending #335 |
| N-014 | Shot profile shares | `momentum_board.json` | `drivers.shot_profile.rim_attempt_share`, `mid_attempt_share`, `three_attempt_share` | no | transformed (logit) | teams | FGA | pending #335 |
| N-015 | Elo and Elo change | `momentum_board.json` | `elo.current`, `elo.rank`, `elo.change_7d`, `elo.change_14d`, `elo.rank_change_7d` | yes: `elo_z` (window change) | leave alone (LA-rating) | — | — | — |
| N-016 | Schedule strength | `momentum_board.json` | `schedule_strength.faced_window`, `faced_season`, `next_week.opponent_win_pct`, `next_week.opponents[].opponent_win_pct` | no | leave alone (LA-context) | — | — | — |
| N-017 | Clutch net rating (window, season) | `momentum_board.json` | `clutch.window\|season.net_rating` (with `possessions`, `games`, `wins`, `losses`) | no | plain | teams | clutch possessions | pending #335 (expected to fail 0.7 at window sizes) |
| N-018 | Momentum flags | `momentum_board.json` | `flags[].value`, `statistic`, `n`, `detail.*` | yes: `statistic` is a test z, significant at 1.96 (`build_momentum_dataset.R:89`, `:146-149`) | leave alone (LA-z) | — | — | — |
| N-019 | Net rating sparkline | `momentum_board.json` | `sparkline[].net_rating` | no | leave alone (LA-context; per-game trace) | — | — | — |
| N-020 | Record, games, ranks | `momentum_board.json` | `record.*`, `games_played`, `games_in_window`, `rank`, `rank_change_7d`, `*.rank` | no | leave alone (LA-context) | — | — | — |

## Standings & Playoffs

### Standings (`app/page.tsx`, `StandingsClient.tsx`; team pages `app/teams/[team]/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-021 | Projected wins, losses, win % | `projections_season_teams.json` | `[].proj_wins`, `proj_losses`, `win_pct`, `ensemble_mean_wins` | no | leave alone (LA-model; the table order is the rank) | — | — | — |
| N-022 | Projected win range | `projections_season_teams.json` | `[].ensemble_p10`…`ensemble_p90`, `ensemble_sd_wins` | no | leave alone (LA-model) | — | — | — |
| N-023 | Playoff and title chances | `projections_season_teams.json` | `[].ensemble_playoff_prob`, `ensemble_title_prob` | no | leave alone (LA-prob) | — | — | — |
| N-024 | Actual record | derived from `matchups_slates.json` scores (`getActualTeamRecords`) | — | no | leave alone (LA-context) | — | — | — |
| N-025 | Team page roster lines | `projections_season_players.json` | `proj_pts`, `proj_reb`, `proj_ast`, `proj_mpg`, `proj_games` | (see N-033 to N-037) | as N-033 to N-037 | — | — | — |

### Playoff Simulator (`app/playoffs/page.tsx`, `PlayoffSeriesClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-026 | Regular-season wins (projected) | `playoff_series_matchups.json` | `teams.{team}.regularWins` | no | leave alone (LA-model) | — | — | — |
| N-027 | Net rating (regular, playoff-adjusted) | `playoff_series_matchups.json` | `teams.{team}.regularNetRtg`, `playoffNetRtg` | no | plain | teams | possessions | pending #335 |
| N-028 | Top-3 talent bump | `playoff_series_matchups.json` | `teams.{team}.top3TalentBump` | derived from `pra_zscore` (`playoff_simulator.R:250`) | leave alone (LA-model) | — | — | — |
| N-029 | Tactical ratings | `playoff_series_matchups.json` | `teams.{team}.tacticalRatings.perimeterCreation`, `dropVulnerability`, `interiorDominance`, `switchability`, `clutchExecution` | no | leave alone (LA-rating, 0-100 constructed) | — | — | — |
| N-030 | Rotation player lines | `playoff_series_matchups.json` | `teams.{team}.rotation[].pts`, `reb`, `ast`, `playoffMpg` | no | as N-033 to N-037 (copies; no separate fields) | — | — | — |
| N-031 | Rotation PRA z | `playoff_series_matchups.json` | `teams.{team}.rotation[].praZscore` | yes: `praZscore` (copy of `pra_zscore`) | leave alone (LA-z) | — | — | — |
| N-032 | Series outcome chances and margins | `playoff_series_matchups.json` | `sampleMatchups[].winProbA\|B`, `sweepProb`, `avgGames`, `gameDistributions[].probPct`, `ratingDiffRaw`, `tacticalMismatchAdjustment`, `netRatingMargin`, `tacticalEdges[].deltaMargin` | no | leave alone (LA-prob, LA-model) | — | — | — |

## Players

### Ratings (`app/players/page.tsx`, `PlayersClient.tsx`, `LeagueLeadersPanel.tsx`)

Projection table, file `projections_season_players.json`:

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-033 | Projected points (per game, total) | `projections_season_players.json` | `[].proj_pts`, `proj_pts_total` | yes: `pts_zscore` (league pool, plain) | transformed (sqrt) | L+P | games | pending #335 |
| N-034 | Projected rebounds | `projections_season_players.json` | `[].proj_reb`, `proj_reb_total` | yes: `reb_zscore` | transformed (sqrt) | L+P | games | pending #335 |
| N-035 | Projected assists | `projections_season_players.json` | `[].proj_ast`, `proj_ast_total` | yes: `ast_zscore` | transformed (sqrt) | L+P | games | pending #335 |
| N-036 | Projected PRA | not published (computed in `season_simulator.R:1108`); propose `proj_pra` | — | yes: `pra_zscore` (shown in the table) | transformed (sqrt) | L+P | games | pending #335 |
| N-037 | Projected minutes and games | `projections_season_players.json` | `[].proj_mpg`, `proj_games`, `proj_min_total` | no | leave alone (LA-context; playing time is the sample) | — | — | — |
| N-038 | Projection ranges | `projections_season_players.json` | `[].pts_p10`, `pts_p90` (shown); `*_p25…p75`, `*_sd`, `games_p*` (published) | no | leave alone (LA-model) | — | — | — |
| N-039 | Outlier flag | `projections_season_players.json` | `[].is_outlier` | the flag (`season_simulator.R:1118`) | kept as is; new marker per convention 3.5 | — | — | — |

Leader cards, file `player_leaders.json`, key
`cards[key=<card>].leaders.{all,G,F,C}[].value` (top 10 per group; the full
pool's percentile goes in the player-level file). Units are the cards'
`unit`.

| ID | Stat (card key) | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-040 | Points per game (`pts`) | `player_leaders.json` | `cards[pts].leaders.*[].value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-041 | 3-pointers made per game (`fg3m`) | `player_leaders.json` | `cards[fg3m]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-042 | Usage rate (`usg_pct`) | `player_leaders.json` | `cards[usg_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| N-043 | Field goal % (`fg_pct`) | `player_leaders.json` | `cards[fg_pct]…value` | no | transformed (logit) | L+P | FGA | pending #335 |
| N-044 | 3-point % (`fg3_pct`) | `player_leaders.json` | `cards[fg3_pct]…value` | no | transformed (logit) | L+P | 3PA | pending #335 |
| N-045 | Free throw % (`ft_pct`) | `player_leaders.json` | `cards[ft_pct]…value` | no | transformed (logit) | L+P | FTA | pending #335 |
| N-046 | Effective FG % (`efg_pct`) | `player_leaders.json` | `cards[efg_pct]…value` | no | plain (can exceed 1; near-symmetric in qualified pool; skewness check decides) | L+P | minutes | pending #335 |
| N-047 | True shooting % (`ts_pct`) | `player_leaders.json` | `cards[ts_pct]…value` | no | plain (as N-046) | L+P | minutes | pending #335 |
| N-048 | Assists per game (`ast`) | `player_leaders.json` | `cards[ast]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-049 | Assist rate (`ast_pct`) | `player_leaders.json` | `cards[ast_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| N-050 | Turnovers per game (`tov`, lower is better) | `player_leaders.json` | `cards[tov]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-051 | Turnover rate (`tov_pct`, lower is better) | `player_leaders.json` | `cards[tov_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| N-052 | Rebounds per game (`reb`) | `player_leaders.json` | `cards[reb]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-053 | Offensive rebounds per game (`oreb`) | `player_leaders.json` | `cards[oreb]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-054 | Offensive rebound rate (`orb_pct`) | `player_leaders.json` | `cards[orb_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| N-055 | Defensive rebound rate (`drb_pct`) | `player_leaders.json` | `cards[drb_pct]…value` | no | transformed (logit) | L+P | minutes | pending #335 |
| N-056 | Steals per game (`stl`) | `player_leaders.json` | `cards[stl]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-057 | Blocks per game (`blk`) | `player_leaders.json` | `cards[blk]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| N-058 | Offensive RAPM (`orapm`) | `player_leaders.json` | `cards[orapm]…value` | no | plain | L+P | possessions per side | pending #335 |
| N-059 | Defensive RAPM (`drapm`) | `player_leaders.json` | `cards[drapm]…value` | no | plain | L+P | possessions per side | pending #335 |
| N-060 | Total RAPM (`total_rapm`) | `player_leaders.json` | `cards[total_rapm]…value` | no | plain | L+P | possessions per side | pending #335 |
| N-061 | Card context | `player_leaders.json` | `cards[].leaders.*[].rank`, `sample`, `required`, `team_games_played`; `cards[].qualified_count.*`, `minimum_*`, `methods.*` | no | leave alone (LA-context) | — | — | — |
| N-062 | Season totals (player panel lines) | `player_leaders.json` | `season_totals.players.games\|min\|fgm\|fga\|fg3m\|fg3a\|ftm\|fta\|oreb\|dreb\|reb\|ast\|stl\|blk\|tov\|pts[]` | no | leave alone (LA-context; the per-game and rate cards carry the percentile) | — | — | — |

### DNA (`app/player-dna/page.tsx`, `PlayerDnaClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-063 | Skill axes (15) | `player_dna_profiles.json` | `profiles[].skillVector.rim_fg`, `dunks`, `paint_touches`, `cns_3p`, `pullup_3p`, `ft_pct`, `ast_pct`, `tov_control`, `drive_ast`, `switchability`, `rim_protection`, `perimeter_havoc`, `d_rapm`, `oreb`, `dreb` | no (already league ecdf percentiles, 15-98: `build_player_dna_dataset.R:42`) | leave alone (LA-pctl) | — | — | — |
| N-064 | Category scores (5) | `player_dna_profiles.json` | `profiles[].categoryScores.finishing`, `shooting`, `playmaking`, `defense`, `rebounding` | no | leave alone (LA-pctl) | — | — | — |
| N-065 | Overall rating | `player_dna_profiles.json` | `profiles[].overallRating` | no | leave alone (LA-pctl; mean of percentiles) | — | — | — |
| N-066 | Projection tiles | `player_dna_profiles.json` | `profiles[].projPts`, `projReb`, `projAst`, `projMpg` | (copies of N-033 to N-037) | as N-033 to N-037 | — | — | — |
| N-067 | Similarity and map | `player_dna_profiles.json` | `profiles[].peerComps[].similarityPct`, `manifoldX`, `manifoldY` | no | leave alone (LA-context) | — | — | — |

### Clutch (`app/clutch/page.tsx`, `ClutchClient.tsx`, `ClutchShotBreakdownCard.tsx`, `ClutchDefensePanel.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-068 | Clutch true shooting % | `clutch_leverage_metrics.json` | `profiles[].clutchTsPct` | no | transformed (logit) | L+P | clutch FGA | pending #335 |
| N-069 | TS change vs baseline | `clutch_leverage_metrics.json` | `profiles[].tsDelta` | no | plain | L+P | clutch FGA | pending #335 |
| N-070 | Clutch usage | `clutch_leverage_metrics.json` | `profiles[].clutchUsgPct` | no | transformed (logit) | L+P | clutch minutes | pending #335 |
| N-071 | USCI score | `clutch_leverage_metrics.json` | `profiles[].usciScore` (0-150 index, `build_clutch_dataset.R:470`) | no | transformed (normal_score) | L+P | clutch FGA | pending #335 |
| N-072 | Unassisted FGM % | `clutch_leverage_metrics.json` | `profiles[].unassistedFgmPct` | no | transformed (logit) | L+P | clutch FGM | pending #335 |
| N-073 | Clutch points per possession | `clutch_leverage_metrics.json` | `profiles[].clutchPpp` | no | plain | L+P | clutch possessions | pending #335 |
| N-074 | Turnover fragility | `clutch_leverage_metrics.json` | `profiles[].tovFragility` | no | plain | L+P | clutch possessions | pending #335 |
| N-075 | Clutch defensive WPA (hybrid, events, on court) | `clutch_leverage_metrics.json` | `profiles[].cDwpa`, `cDwpaHybrid.est`, `cDwpaEvent.est`, `cDwpaOnCourt.est` (with `se`, `ciLow`, `ciHigh`) | no | plain | L+P | clutch defensive possessions (`minDefGames` today) | pending #335 |
| N-076 | Clutch zone shooting | `clutch_leverage_metrics.json` | `profiles[].shotBreakdown.rim\|mid\|three.pct` (with `fga`, `fgm`) | no | transformed (logit) | L+P | zone FGA | pending #335 |
| N-077 | Clutch sample and rank | `clutch_leverage_metrics.json` | `profiles[].clutchGames`, `clutchMpg`, `clutchFga`, `clutchRank`, `shotBreakdown.totalClutchFga`, `minDefGames`, `medianTeamGames` | no | leave alone (LA-context) | — | — | — |

### Defense (`app/defense/page.tsx`, `DefenseClient.tsx`, `MatchupHeatmap.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-078 | Defensive RAPM | `defensive_metrics.json` | `profiles[].dRapm` | no | plain | L+P | possessions per side | pending #335 |
| N-079 | Rim FG% allowed vs expected | `defensive_metrics.json` | `profiles[].rimDfgDelta` | no | plain | L+P | rim shots defended (not published for NBA; WNBA has `rimDefenseSample`) | pending #335 |
| N-080 | Rim deterrence index | `defensive_metrics.json` | `profiles[].rimDeterrenceIndex` | no | transformed (normal_score) | L+P | rim shots defended | pending #335 |
| N-081 | Point-of-attack navigation | `defensive_metrics.json` | `profiles[].poaNavigation` (`45 + factor * 52`, `build_defense_dataset.R:296`) | no | plain | L+P | matchup possessions | pending #335 |
| N-082 | Versatility score | `defensive_metrics.json` | `profiles[].versatilityScore` (entropy, `build_defense_dataset.R:283`) | no | transformed (normal_score) | L+P | matchup possessions | pending #335 |
| N-083 | Matchup distribution | `defensive_metrics.json` | `profiles[].matchupDist.pgPct`, `sgPct`, `sfPct`, `pfPct`, `cPct` | no | leave alone (LA-context; shares of a whole) | — | — | — |

### Rotations (`app/rotations/page.tsx`, `app/rotations/[team]/page.tsx`, `components/rotations/*`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-084 | Pair on-court effects (11 stats: net, off, def rating, assist rate, TS%, shot mix, turnover rate, oreb rate, dreb rate, usage, opponent eFG%) | `rotations/<team>_cards.json`, `rotations/<team>_estimates.json`, `rotations/league_estimates.json` | `cards[].adjusted`, `raw`, `interval_low`, `interval_high`; `options[].estimates[].*`; `options[].stats.<stat>.rows[].*` | no (own false-discovery test: `passed_fdr`, `p_adjusted`) | leave alone (LA-estimate) | — | minutes (per-stat `floors`) | — |
| N-085 | Pair sample and test values | same files | `minutes`, `possessions`, `se`, `p_value`, `p_adjusted`, `near_qualifying[].*`, `total_clear` | no | leave alone (LA-context) | — | — | — |
| N-086 | Rotation map | `rotations/<team>_map.json` | `players[].share[]`, `ot_share`, `games[].margin[]`, `games[].players[].on_court[]` | no | leave alone (LA-context) | — | — | — |

### Spatial Charts (`app/shots/page.tsx`, `ShotsExplorerClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-087 | Player zone FG% (computed in the browser from shots) and league zone average | `shots/<player_id>.json`, `shots_metadata.json` | `shots[].x`, `y`, `dist`, `val`; `league_averages[].lg_fg_pct` | no | transformed (logit); needs a published per-player zone table first | L+P | zone FGA | pending #335 |
| N-088 | Shot counts | `shots_index.json`, `shots_metadata.json` | `[].total_shots`, `total_shots_sampled`, `league_averages[].total_fga`, `total_fgm` | no | leave alone (LA-context) | — | — | — |

## Roster & Payroll

### Payroll & Cap (`app/cap-sheet/page.tsx`, `CapSheetClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-089 | Player salary | `cba_cap_sheet.json` | `teams[].contracts[].salary2026`, `salary2027`, `salary2028` | no | transformed (log) | L+P (players with salary > 0 that season) | none (every contract counts) | — |
| N-090 | Team payroll and commitment | `cba_cap_sheet.json` | `teams[].totalPayroll2026`, `totalPayroll2027`, `totalPayroll2028`, `totalFinancialCommitment` | no | transformed (log) | teams | none | — |
| N-091 | Tax bill | `cba_cap_sheet.json` | `teams[].luxuryTaxBill` | no | leave alone (LA-context; mostly zero, set by a CBA line) | — | — | — |
| N-092 | Room under each CBA line | `cba_cap_sheet.json` | `teams[].capSpace2026`, `taxSpace2026`, `firstApronSpace2026`, `secondApronSpace2026`, `projectedCapSpace2027`, `projectedCapSpace2028`, `handcuffs.tradeSalaryMatchingPct` | no | leave alone (LA-context) | — | — | — |
| N-093 | Dead cap | `cba_cap_sheet.json` | `teams[].deadCap[].salary2026\|2027\|2028` | no | leave alone (LA-context) | — | — | — |
| N-094 | League constants and counts | `cba_cap_sheet.json` | `salaryCap`, `luxuryTaxThreshold`, `firstApron`, `secondApron`, `averagePayroll`, `totalLeagueTaxRevenue`, `*TeamCount` (and team copies) | no | leave alone (LA-context) | — | — | — |

### Coaching (`app/coaches/page.tsx`, `CoachesClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-095 | Coach impact rating | `coaching_metrics.json` | `[].metrics.coachImpactRating` | no | leave alone (LA-rating) | — | — | — |
| N-096 | Coaching wins added | `coaching_metrics.json` | `[].metrics.coachingWinsAdded` | no | plain | coaches | games | pending #335 |
| N-097 | Talent-expected and projected wins | `coaching_metrics.json` | `[].metrics.talentExpectedWins`, `actualProjectedWins` | no | leave alone (LA-model) | — | — | — |
| N-098 | After-timeout points per possession (offence, defence) | `coaching_metrics.json` | `[].metrics.atoOffensivePpp`, `atoDefensivePppAllowed` | no | plain | coaches | ATO possessions (`atoOffPossessions`, `atoDefPossessions`) | pending #335 |
| N-099 | Challenge success rate | `coaching_metrics.json` | `[].metrics.challengeSuccessRate` | no | transformed (logit) | coaches | challenges (`challengeAttempts`) | pending #335 |
| N-100 | Radar percentiles | `coaching_metrics.json` | `[].radarPercentiles.atoMastery`, `tacticalInnovation`, `rotationEfficiency`, `inGameWpa`, `playerDevelopment` | no (already `percent_rank` 1-99, `build_coaching_dataset.R:290`) | leave alone (LA-pctl) | — | — | — |

### Offseason (`app/offseason/page.tsx`, `OffseasonClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| N-101 | Moved-player lines | `offseason_transactions.json` | `[].player_bpm`, `player_pts`, `player_reb`, `player_ast`, `projected_minutes`, `age` | no | leave alone (LA-context; offseason lines, peer group would be moved players only) | — | — | — |
| N-102 | Move effects | `offseason_transactions.json`, `offseason_teams.json` | `[].delta_net_rating`, `delta_projected_wins`, `fit_score`; `[].baseline_wins`, `projected_wins_with_moves`, `net_wins_change`, `net_bpm_added`, `roster_continuity_pct`, `additions\|departures[].bpm` | no | leave alone (LA-model) | — | — | — |
| N-103 | Draft board | `offseason_draft.json` | `[].projected_bpm_prior`, `projected_mpg`, `pick`, `round` | no | leave alone (LA-model) | — | — | — |

The offseason page also shows `proj_mpg`, `proj_pts`, `pra_zscore` from
`projections_season_players.json`: see N-033 to N-037.

## Model

| ID | Tab · page | Stat | File | Key | z today | Class |
| --- | --- | --- | --- | --- | --- | --- |
| N-104 | Diagnostics (`app/diagnostics/page.tsx`, `DiagnosticsClient.tsx`) | Accuracy, Brier, log loss, calibration, residuals, classification table | `projections_diagnostics.json`, `variant_comparison.json` | `overallAccuracy`, `brierScore`, `logLoss`, `calibration[].*`, `residualDistribution[].*`, `classification.*`, `accuracyDrift[].*` | no | leave alone (LA-model) |
| N-105 | Variants (`app/variants/page.tsx`, `VariantsClient.tsx`) | Variant wins and chances, ensemble weights, variant accuracy | `projections_season_teams.json`, `projections_models_metadata.json`, `variant_comparison.json` | `variant_*_mean_wins`, `variant_*_playoff_prob`, `variant_*_title_prob`, `models.ensemble.weights.*`, `populations[].variants[].*` | no | leave alone (LA-model) |
| N-106 | Gallery (`app/gallery/page.tsx`) | No stats (media file size and length) | `visual_media_index.json` | `size_bytes`, `duration_ms` | no | leave alone (LA-context) |
