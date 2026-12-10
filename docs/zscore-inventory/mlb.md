# MLB: percentile and z-score inventory

> **Draft — awaiting owner sign-off (#344)**
>
> Applies [the convention](../zscore-convention.md) to every stat shown on the
> MLB site, by hub and tab. Read from the aggregator mirror `mlb/` (mirrors
> MLB `main`) on 2026-12-09. Read only; nothing here changes code or data.

How to read the table: as in the [NBA inventory](nba.md#nba-percentile-and-z-score-inventory).
Tabs come from `mlb/web/lib/foSportConfig.ts:22-46`; files are under
`mlb/web/public/data/`; components under `mlb/web/components/`. Peer
`L+P` = league and position, with batters in `IF`, `OF`, `C_DH` and
pitchers in `SP`, `RP` (the leader cards' groups; convention 3.4);
`teams` = the 30 teams. Season: 2026 (most recently completed). Every
minimum is **pending #335**.

The projection file uses generic columns whose meaning depends on
`player_type` (`mlb/tools/export_web_data.R:540-577`, `:650-687`):

| Column | Batters (`B`) | Pitchers (`SP`, `RP`) |
| --- | --- | --- |
| `stat1_*` | wOBA (pooled) | xFIP (pooled) |
| `stat2_*` | ISO | projected ERA |
| `stat3_val` | OBP | rGS (game score) |
| `count1_*` | projected HR | projected SO |
| `count2_val` | projected BB | projected BB |
| `count3_val` | projected SO | K/9 |

The new fields must be per meaning, so the inventory lists them per
player type.

## Summary

| Hub | Rows | Plain | Transformed | Leave alone | Cross-reference or kept | z today (rows) |
| --- | --- | --- | --- | --- | --- | --- |
| Today | 2 | 0 | 0 | 2 | 0 | 0 |
| Standings & Playoffs | 16 | 3 | 2 | 9 | 2 | 0 |
| Players | 55 | 15 | 23 | 15 | 2 | 9 |
| Roster & Payroll | 6 | 1 | 2 | 3 | 0 | 0 |
| Model | 4 | 0 | 0 | 4 | 0 | 0 |
| **Total** | **83** | **19** | **27** | **33** | **4** | **9** |

"Cross-reference or kept" rows repeat values ranked in another row (copies) or keep an existing flag unchanged. "z today" counts rows whose stat already has a z-score or `is_outlier` in the published file.

## Today

### Matchups (`app/matchups/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-001 | Win probability and scores | `matchups/week-<nn>.json` | `[].home_win_prob`, `away_win_prob`, `home_score`, `away_score` | no | leave alone (LA-prob, LA-context) | — | — | — |
| M-002 | Season grading | `matchups_index.json` | `overall_accuracy`, `correct_picks`, `graded_games`, `available_weeks[].*` | no | leave alone (LA-model) | — | — | — |

## Standings & Playoffs

### Standings and Teams (`app/page.tsx`, `app/teams/page.tsx`, `StandingsClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-003 | Projected wins, losses, win %, range | `projections_season_teams.json` | `[].proj_wins`, `proj_losses`, `win_pct`, `ensemble_mean_wins`, `ensemble_sd_wins`, `ensemble_p10`…`ensemble_p90` | no | leave alone (LA-model) | — | — | — |
| M-004 | Playoff, pennant and title chances | `projections_season_teams.json` | `[].ensemble_playoff_prob`, `win_pennant_prob`, `ensemble_title_prob` | no | leave alone (LA-prob) | — | — | — |
| M-005 | Elo rating | `projections_season_teams.json` | `[].elo_rating` | no | leave alone (LA-rating) | — | — | — |
| M-006 | Team rotation game score | `projections_season_teams.json` | `[].team_rgs` | no | plain | teams | starts | pending #335 |
| M-007 | Luck wins | `projections_season_teams.json` | `[].luck_wins` | no | plain | teams | games | pending #335 |
| M-008 | Team wOBA and xFIP (pooled) | `projections_season_teams.json` | `[].team_woba_pooled`, `team_xfip_pooled` | no | plain (note: `team_woba_pooled` varies only 0.317-0.319 today, so its z would mostly show shrinkage) | teams | PA, BF | pending #335 |

### Playoff Simulator (`app/playoffs/page.tsx`)

File `playoff_series_matchups.json`.

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-009 | Regular wins and base Elo | `playoff_series_matchups.json` | `teams.{team}.regularWins`, `baseElo` | no | leave alone (LA-model, LA-rating) | — | — | — |
| M-010 | Tactical ratings | `playoff_series_matchups.json` | `teams.{team}.tacticalRatings.rotationDepth`, `bullpenLeverage`, `powerIso`, `contactDiscipline`, `defenseFielding` | no | leave alone (LA-rating) | — | — | — |
| M-011 | Starter and reliever lines | `playoff_series_matchups.json` | `teams.{team}.starters[].rGS`, `projEra`, `xFip`, `kPct`, `bbPct`; `relievers[].projEra`, `xFip`, `kPct` | no | as M-027 to M-034 (copies; no separate fields) | — | — | — |
| M-012 | Lineup core lines | `playoff_series_matchups.json` | `teams.{team}.lineupCore[].wOBA`, `iso`, `obp`, `hr`, `kPct`, `bbPct` | no | as M-019 to M-026 (copies) | — | — | — |
| M-013 | Series chances and margins | `playoff_series_matchups.json` | `matchups.<A_vs_B>.series<3\|5\|7>.winProbA\|B`, `sweepProb`, `avgGames`, `gameDistributions[].probPct`, `baseEloDiff`, `tacticalMismatchAdjustment`, `tacticalEdges[].deltaElo`, `gameSchedule[].*` | no | leave alone (LA-prob, LA-model) | — | — | — |

### Postseason (`app/postseason/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-014 | Bracket round chances | `projections_postseason_ops.json` | `bracket[].pct_ds`, `pct_lcs`, `pct_pennant`, `pct_ws` (and counts `make_*`, `win_*`) | no | leave alone (LA-prob) | — | — | — |
| M-015 | Bracket wins and Elo | `projections_postseason_ops.json` | `bracket[].wins`, `elo_rating`, `seed` | no | leave alone (LA-model, LA-rating) | — | — | — |
| M-016 | Bullpen fatigue | `projections_postseason_ops.json` | `bullpen_status[].avg_bullpen_fatigue`, `max_reliever_fatigue` | no | transformed (normal_score; capped at 100) | teams | relief appearances | pending #335 |
| M-017 | Bullpen vulnerability | `projections_postseason_ops.json` | `bullpen_status[].bullpen_vulnerability` | no | transformed (normal_score) | teams | relief appearances | pending #335 |
| M-018 | Bullpen counts, World Series games | `projections_postseason_ops.json`, `world_series.json` | `bullpen_status[].active_relievers`, `relievers_fatigued`, `relievers_exhausted`, `b2b_relievers_count`; `games[].home_win_prob`, scores, `wins` | no | leave alone (LA-context, LA-prob) | — | — | — |

The Postseason tab also lists `proj_wins` and `elo_rating` per team
(see M-003, M-005).

## Players

### Ratings (`app/players/page.tsx`, `PlayersClient.tsx`, leader cards)

Projection table, `projections_season_players.json`, batters
(`player_type` = `B`):

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-019 | Projected wOBA (pooled; raw shown beside it) | `projections_season_players.json` | `[].stat1_pooled`, `stat1_raw` | yes: `primary_zscore` (all batters, plain; `export_web_data.R:569`) | plain | L+P | PA | pending #335 |
| M-020 | Projected ISO | `projections_season_players.json` | `[].stat2_pooled` | yes: `secondary_zscore` | plain (skewness check decides; ISO is right-skewed in many seasons) | L+P | PA | pending #335 |
| M-021 | Projected OBP | `projections_season_players.json` | `[].stat3_val` | no | plain | L+P | PA | pending #335 |
| M-022 | Projected home runs | `projections_season_players.json` | `[].count1_val` | yes: `counting_zscore` | transformed (sqrt) | L+P | PA | pending #335 |
| M-023 | Projected walks and strikeouts | `projections_season_players.json` | `[].count2_val`, `count3_val` | no | transformed (sqrt) | L+P | PA | pending #335 |
| M-024 | K% and BB% (pooled) | `projections_season_players.json` | `[].k_pct_pooled`, `bb_pct_pooled` | no | transformed (logit) | L+P | PA | pending #335 |
| M-025 | Composite projection score | `projections_season_players.json` | `[].composite_zscore` | yes: `composite_zscore` (0.5 / 0.3 / 0.2 weighted z) | leave alone (LA-z) | — | — | — |
| M-026 | Outlier flag | `projections_season_players.json` | `[].is_outlier` (`export_web_data.R:577`) | the flag | kept as is; new marker per convention 3.5 | — | — | — |

Projection table, pitchers (`SP`, `RP`):

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-027 | Projected xFIP (pooled; lower is better) | `projections_season_players.json` | `[].stat1_pooled`, `stat1_raw` | yes: `primary_zscore` (all pitchers, sign flipped; `export_web_data.R:679`) | plain | L+P | BF | pending #335 |
| M-028 | Projected ERA (lower is better) | `projections_season_players.json` | `[].stat2_pooled` | no | transformed (normal_score; ERA is right-skewed and bounded at 0) | L+P | BF | pending #335 |
| M-029 | Rotation game score (rGS) | `projections_season_players.json` | `[].stat3_val` | no | plain | L+P (SP only) | starts | pending #335 |
| M-030 | Projected strikeouts | `projections_season_players.json` | `[].count1_val` | yes: `counting_zscore` | transformed (sqrt) | L+P | BF | pending #335 |
| M-031 | Projected walks | `projections_season_players.json` | `[].count2_val` | no | transformed (sqrt) | L+P | BF | pending #335 |
| M-032 | K/9 | `projections_season_players.json` | `[].count3_val` | no | plain | L+P | innings (outs) | pending #335 |
| M-033 | K% and BB% (pooled) | `projections_season_players.json` | `[].k_pct_pooled`, `bb_pct_pooled` | yes: K% is `secondary_zscore` | transformed (logit) | L+P | BF | pending #335 |
| M-034 | Composite and outlier (pitchers) | `projections_season_players.json` | `[].composite_zscore`, `is_outlier` (`:687`) | yes | leave alone (LA-z); flag kept | — | — | — |

Both types:

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-035 | Projection ranges, shrinkage, park factor | `projections_season_players.json` | `[].stat1_p10`, `stat1_p90`, `count1_p10`, `count1_p50`, `count1_p90` (shown), `stat1_sd`, `stat1_shrinkage`, `park_factor` | no | leave alone (LA-model) | — | — | — |
| M-036 | Workload and age | `projections_season_players.json` | `[].observed_workload`, `proj_workload`, `age` | no | leave alone (LA-context) | — | — | — |

Leader cards, `player_leaders.json`, key
`cards[key=<card>].leaders.{all,IF,OF,C_DH,SP,RP}[].value`; units are the
cards' `unit`.

| ID | Stat (card key) | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-037 | Batting average (`avg`) | `player_leaders.json` | `cards[avg]…value` | no | transformed (logit) | L+P (IF/OF/C_DH) | PA | pending #335 |
| M-038 | On-base % (`obp`) | `player_leaders.json` | `cards[obp]…value` | no | transformed (logit) | L+P | PA | pending #335 |
| M-039 | Slugging % (`slg`) | `player_leaders.json` | `cards[slg]…value` | no | plain (not bounded at 1) | L+P | PA | pending #335 |
| M-040 | OPS (`ops`) | `player_leaders.json` | `cards[ops]…value` | no | plain | L+P | PA | pending #335 |
| M-041 | Home runs (`hr`) | `player_leaders.json` | `cards[hr]…value` | no | transformed (sqrt) | L+P | PA | pending #335 |
| M-042 | Stolen bases (`sb`) | `player_leaders.json` | `cards[sb]…value` | no | transformed (sqrt) | L+P | PA | pending #335 |
| M-043 | wOBA (`woba`) | `player_leaders.json` | `cards[woba]…value` | no | plain | L+P | PA | pending #335 |
| M-044 | Strikeout rate, batters (`k_pct`, lower is better) | `player_leaders.json` | `cards[k_pct]…value` | no | transformed (logit) | L+P | PA | pending #335 |
| M-045 | Walk rate, batters (`bb_pct`) | `player_leaders.json` | `cards[bb_pct]…value` | no | transformed (logit) | L+P | PA | pending #335 |
| M-046 | Barrel rate (`barrel_pct`) | `player_leaders.json` | `cards[barrel_pct]…value` | no | transformed (logit) | L+P | PA (batted balls tracked: `bbe_tracked`) | pending #335 |
| M-047 | ERA (`era`, lower is better) | `player_leaders.json` | `cards[era]…value` | no | transformed (normal_score) | L+P (SP/RP) | BF | pending #335 |
| M-048 | FIP (`fip`, lower is better) | `player_leaders.json` | `cards[fip]…value` | no | plain | L+P | BF | pending #335 |
| M-049 | WHIP (`whip`, lower is better) | `player_leaders.json` | `cards[whip]…value` | no | plain (skewness check decides) | L+P | BF | pending #335 |
| M-050 | Strikeout rate, pitchers (`p_k_pct`) | `player_leaders.json` | `cards[p_k_pct]…value` | no | transformed (logit) | L+P | BF | pending #335 |
| M-051 | Walk rate, pitchers (`p_bb_pct`, lower is better) | `player_leaders.json` | `cards[p_bb_pct]…value` | no | transformed (logit) | L+P | BF | pending #335 |
| M-052 | Innings pitched (`ip`) | `player_leaders.json` | `cards[ip]…value` | no | transformed (sqrt) | L+P | appearances | pending #335 |
| M-053 | Saves (`saves`) | `player_leaders.json` | `cards[saves]…value` | no | transformed (sqrt) | L+P (RP) | relief appearances | pending #335 |
| M-054 | Card context and season totals | `player_leaders.json` | `cards[].leaders.*[].rank\|sample\|required\|team_games_played`, `qualified_count.*`, `minimum_full_season`, `season_totals.*` (incl. `guts.*`) | no | leave alone (LA-context) | — | — | — |

### DNA (`app/player-dna/page.tsx`, `PlayerDnaClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-055 | Skill axes (batters 16, pitchers 14) | `player_dna_profiles.json` | `profiles[].skillVector.*` | no (mid-rank percentile within batters or pitchers, `mlb_player_dna_engine.R:36-37`, `:217-218`) | leave alone (LA-pctl) | — | — | — |
| M-056 | Category scores and overall rating | `player_dna_profiles.json` | `profiles[].categoryScores.*` (power, contact, discipline, batted_ball, athleticism; velocity_physics, arsenal_stuff, command_k, workload_leverage), `overallRating` | no | leave alone (LA-pctl) | — | — | — |
| M-057 | Headline stats | `player_dna_profiles.json` | `profiles[].headlineStats.stat1Val\|stat2Val\|stat3Val` (strings), `countVal` | no | as M-019 to M-033 (copies) | — | — | — |
| M-058 | Similarity, map, age | `player_dna_profiles.json` | `profiles[].peerComps[].similarityPct`, `manifoldX`, `manifoldY`, `age` | no | leave alone (LA-context) | — | — | — |

### Clutch (`app/clutch/page.tsx`, `ClutchClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-059 | Base and high-leverage metric, change | `clutch_leverage_metrics.json` | `profiles[].baseMetricVal`, `clutchMetricVal`, `deltaClutch` | no | plain | L+P | high-leverage PA / BF | pending #335 |
| M-060 | Clutch score | `clutch_leverage_metrics.json` | `profiles[].clutchScore` (outside provider's "Clutch", `mlb_clutch_leverage_engine.R:133`, `:227`) | no | leave alone (LA-outside) | — | — | — |
| M-061 | WPA total and high-leverage WPA | `clutch_leverage_metrics.json` | `profiles[].wpaTotal`, `highLiWpa` | no | leave alone (LA-outside; the #342 doc rules out `wpaTotal`) | — | — | — |
| M-062 | Average leverage index and leverage mix | `clutch_leverage_metrics.json` | `profiles[].avgLeverageIndex`, `leverageBreakdown.lowPct\|medPct\|highPct\|extremePct` | no | leave alone (LA-context; describes usage, shares of a whole) | — | — | — |
| M-063 | RISP split | `clutch_leverage_metrics.json` | `profiles[].rispSplit.avg`, `obp` (logit), `slg`, `wOBA`, `ops` (plain) | no | transformed (logit) for AVG and OBP; plain for SLG, wOBA, OPS | L+P (batters) | RISP PA (`rispSplit.pa`) | pending #335 |
| M-064 | Fireman strand rate | `clutch_leverage_metrics.json` | `profiles[].firemanStats.strandRatePct` | no | transformed (logit); rank only rows computed from inherited runners (the fallback at `mlb_clutch_leverage_engine.R:278` is a formula) | L+P (RP) | inherited runners (`inheritedRunners`) | pending #335 |
| M-065 | Fireman index, shutdowns, meltdowns | `clutch_leverage_metrics.json` | `profiles[].firemanStats.firemanIndex`, `shutdowns`, `meltdowns`, `inheritedScored` | no | **leave alone pending a source check**: in the mirror, shutdowns and meltdowns are always computed from workload and `composite_zscore` (`mlb_clutch_leverage_engine.R:285-286`) and the index is built from them (`:287`), so ranking them would rank a formula, not an observed stat | — | — | — |
| M-066 | Sample | `clutch_leverage_metrics.json` | `profiles[].rispSplit.pa`, `firemanStats.inheritedRunners`, `totalProfiles` | no | leave alone (LA-context) | — | — | — |

### Spatial Charts (`app/spatial/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-067 | Batter exit velocity and distance | `spatial/B_<id>.json` | `batter_summary.avg_ev`, `max_ev`, `avg_dist`, `max_dist`, `avg_la` | no | plain | L+P (batters) | batted balls (`total_balls`) | pending #335 |
| M-068 | Batter hard-hit and direction shares | `spatial/B_<id>.json` | `batter_summary.hard_hit_pct`, `pull_pct`, `center_pct`, `oppo_pct` | no | transformed (logit) for hard-hit; direction shares leave alone (LA-context, shares of a whole) | L+P (batters) | batted balls | pending #335 |
| M-069 | Pitcher velocity | `spatial/P_<id>.json` | `pitcher_summary.avg_velo`, `max_velo`, `arsenal[].avg_velo` | no | plain (per pitch type for the arsenal) | L+P (SP/RP; arsenal: pitchers throwing that pitch type) | pitches | pending #335 |
| M-070 | Pitcher strike, zone, whiff, called-strike % | `spatial/P_<id>.json` | `pitcher_summary.strike_pct`, `zone_pct`, `whiff_pct`, `called_strike_pct`, `arsenal[].whiff_pct` | no | transformed (logit) | L+P (SP/RP) | pitches (swings for whiff) | pending #335 |
| M-071 | Pitch movement | `spatial/P_<id>.json` | `pitcher_summary.arsenal[].avg_hb`, `avg_ivb` | no | plain (per pitch type) | pitchers throwing that pitch type | pitches | pending #335 |
| M-072 | League sample panels (spray, zone grid, movement, directional BABIP) | `statcast_spatial_analytics.json` | `tier1_spray.*`, `tier2_zone.zone_grid[].*`, `framing_summary.*`, `tier3_movement.league_pitch_types[].*`, `pitcher_arsenals[].*`, `tier4_defense.*` | no | leave alone (LA-context; a 7,836-pitch league sample, not per-player season stats) | — | — | — |
| M-073 | Per-ball and per-pitch points, counts | `spatial/*.json` | `batted_balls[].*`, `pitches[].*`, `sample_size`, `total_pitches`, `arsenal[].count`, `arsenal[].pct` | no | leave alone (LA-context) | — | — | — |

## Roster & Payroll

### Payroll & Cap (`app/cap-sheet/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-074 | Player salary | `cbt_payroll_sheet.json` | `teams[].contracts[].salary2026`, `salary2027`, `salary2028` | no | transformed (log) | L+P | none | — |
| M-075 | Team payroll and commitment | `cbt_payroll_sheet.json` | `teams[].payroll2026`, `payroll2027`, `payroll2028`, `totalCommitment` | no | transformed (log) | teams | none | — |
| M-076 | Projected WAR and surplus value of a contract | `cbt_payroll_sheet.json` | `teams[].contracts[].projectedWar`, `surplusValue` | no | plain (surplus is signed); `projectedWar` plain | L+P | none | — |
| M-077 | Tax bill, room under thresholds, constants | `cbt_payroll_sheet.json` | `teams[].cbtTaxBill`, `cbtSpace2026`, `*Threshold`, `totalLeaguePayroll`, `totalLuxuryTaxCollected` | no | leave alone (LA-context) | — | — | — |

### Offseason (`app/offseason/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M-078 | Edition counts | `offseason_monitor.json` | `editions[].totalConfirmedCount`, `currentStateSummary.*`, `weekNumber` | no | leave alone (LA-context) | — | — | — |
| M-079 | Archive editions | `archive/offseason_<season>_editions.json` | edition counts | no | leave alone (LA-context; earlier seasons) | — | — | — |

## Model

| ID | Tab · page | Stat | File | Key | z today | Class |
| --- | --- | --- | --- | --- | --- | --- |
| M-080 | Diagnostics (`app/diagnostics/page.tsx`) | Accuracy, Brier, calibration, weights | `projections_diagnostics.json`, `variant_comparison.json`, `projections_models_metadata.json` | all numeric keys | no | leave alone (LA-model) |
| M-081 | Variants (`app/variants/page.tsx`) | Variant wins and chances | `projections_season_teams.json`, `variant_comparison.json` | `variant_*_mean_wins`, `variant_*_playoff_prob`, `variant_*_title_prob` | no | leave alone (LA-model) |
| M-082 | Retrospective (`app/retrospective/page.tsx`) | Projection vs result: run differential, Pythagorean win %, luck, net talent | `projections_season_teams.json`, `projections_postseason_ops.json`, `cbt_payroll_sheet.json` | `run_differential`, `pythag_win_pct`, `luck_wins`, `net_talent_score`, `elo_rating`, `team_rgs`, `team_xfip_pooled` | no | leave alone (LA-model; a review page, the same team stats are ranked on Standings) |
| M-083 | Gallery (`app/gallery/page.tsx`) | No stats | `visual_media_index.json` | `size_bytes`, `duration_ms`, `phase` | no | leave alone (LA-context) |
