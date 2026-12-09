# NFL: percentile and z-score inventory

> **Draft — awaiting owner sign-off (#344)**
>
> Applies [the convention](../zscore-convention.md) to every stat shown on the
> NFL site, by hub and tab. Read from the aggregator mirror `nfl/` (mirrors
> NFL `main`) on 2026-12-09. Read only; nothing here changes code or data.

How to read the table: as in the [NBA inventory](nba.md#nba-percentile-and-z-score-inventory).
Tabs come from `nfl/web/lib/foSportConfig.ts:23-49`; files are under
`nfl/web/public/data/`; components under `nfl/web/components/`. Peer
`L+P` = league and position; `teams` = the 32 teams; `coaches` = the 32
head coaches. Season: 2026 (through week 13 in the files). Every minimum
is **pending #335**.

NFL positions: `QB`, `RB`, `WR`, `TE` are in the DNA and clutch files; the
leader rows carry a `position` string. Defensive groups (`DL`, `LB`, `DB`)
are **proposed** and need a published mapping (owner decision 6 in the
convention). Leader cards are grouped by `passing`, `rushing`, `receiving`,
`defense`, `impact`, not by position; the position peer group is taken
from each row's `position`.

**NFL has no player z-scores and no `is_outlier` today.** The only
z-scores are the momentum components.

## Summary

| Hub | Rows | Plain | Transformed | Leave alone | Cross-reference or kept | z today (rows) |
| --- | --- | --- | --- | --- | --- | --- |
| Today | 18 | 4 | 1 | 13 | 0 | 5 |
| Standings & Playoffs | 15 | 5 | 3 | 7 | 0 | 0 |
| Players | 40 | 15 | 17 | 8 | 0 | 0 |
| Roster & Payroll | 15 | 3 | 10 | 2 | 0 | 0 |
| Model | 3 | 0 | 0 | 3 | 0 | 0 |
| **Total** | **91** | **27** | **31** | **33** | **0** | **5** |

"Cross-reference or kept" rows repeat values ranked in another row (copies) or keep an existing flag unchanged. "z today" counts rows whose stat already has a z-score or `is_outlier` in the published file.

## Today

### Matchups (`app/matchups/page.tsx`, `MatchupsClient.tsx`, game detail)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-001 | Power ratings in the matchup card | `matchups_current_week.json` | `matchups[].home_power_rating`, `away_power_rating` | no | leave alone (LA-rating) | — | — | — |
| F-002 | Projected margin | `matchups_current_week.json` | `matchups[].projected_margin` | no | leave alone (LA-model) | — | — | — |
| F-003 | Win probability | `matchups_current_week.json` | `matchups[].home_win_prob`, `away_win_prob` | no | leave alone (LA-prob) | — | — | — |
| F-004 | Rest and travel | `matchups_current_week.json` | `matchups[].home_rest_days`, `away_rest_days`, `rest_diff`, `home_travel_miles`, `away_travel_miles` | no | leave alone (LA-context; schedule facts) | — | — | — |
| F-005 | Scores | `matchups_current_week.json` | `matchups[].home_score`, `away_score` | no | leave alone (LA-context) | — | — | — |
| F-006 | Game detail box scores and attribution | `games/<game_id>.json`, `week_attribution/<season>_<week>.json` | per-game player and team lines | no | leave alone (LA-context; single game) | — | — | — |

### Live wall (`app/live-wall/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-007 | Live win probability, model and accountability | `live_wp_model.json`, `live_params.json`, `live_accountability.json`, `live_qb_rosters.json` | `variants.*.coef.*`, `cv[].brier`, `parity_sample[].*`, `win_probability.margin_sigma`, `games[].home_win_prob`, `qb_change.*` | no | leave alone (LA-model) | — | — | — |
| F-008 | Live season lines (player season totals for the live panel) | `live_season_lines.json` | `players.games\|completions\|pass_attempts\|passing_yards\|passing_tds\|interceptions\|carries\|rushing_yards\|rushing_tds\|receptions\|targets\|receiving_yards\|receiving_tds[]` | no | leave alone (LA-context; the leader cards carry the percentile) | — | — | — |

### Momentum (`app/momentum/page.tsx`, `MomentumClient.tsx`)

File `momentum_board.json`; keys under `boards.<3|6|9>.rows[]`.

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-009 | Combined momentum score | `momentum_board.json` | `combined_score.value`, `rank`, `rank_history[].combined_score` | yes: weighted sum of component z | leave alone (LA-z) | — | — | — |
| F-010 | Score components and their raw values | `momentum_board.json` | `combined_score.components.form_z`, `trend_z`, `residual_z`, `elo_change_z`; `combined_score.raw.*`, `weights.*` | yes: these keys (`build_momentum_board.R:298-306`, min 10 teams `config.R:957`) | leave alone (LA-z); brought under the display spec only | — | — | — |
| F-011 | Form: EPA per play (window, season to date) | `momentum_board.json` | `form.epa_per_play`, `form.season_to_date` | yes: `form_z` | plain (new `percentile_league`; keep `form_z`) | teams | plays | pending #335 |
| F-012 | Opponent-adjusted margin | `momentum_board.json` | `form.opponent_adjusted_margin` | no | plain | teams | games in window | pending #335 |
| F-013 | EPA splits | `momentum_board.json` | `epa_splits.offense_adjusted`, `defense_adjusted`, `*_change`, `offense`, `defense`, `pass_offense`, `rush_offense`, `pass_defense`, `rush_defense` | no | plain | teams | plays | pending #335 |
| F-014 | Success rates | `momentum_board.json` | `epa_splits.success_offense`, `success_defense` | no | transformed (logit) | teams | plays | pending #335 |
| F-015 | Residual per game | `momentum_board.json` | `residual.per_game` | yes: `residual_z` | plain (new `percentile_league`; keep `residual_z`) | teams | games in window | pending #335 |
| F-016 | Elo, Elo change, schedule strength | `momentum_board.json` | `elo.current`, `change_in_window`, `change_since_last_week`, `rank`; `schedule_strength.*` | yes: `elo_change_z` | leave alone (LA-rating, LA-context) | — | — | — |
| F-017 | Flags | `momentum_board.json` | `flags[].value`, `n`, `statistic`, `detail.*` | `statistic` published; `significant` always false (`build_momentum_board.R:360`) | leave alone (LA-z) | — | — | — |
| F-018 | Record, ranks, sparkline | `momentum_board.json` | `record.*`, `rank`, `rank_change_week`, `form.rank`, `sparkline[].form_epa` | no | leave alone (LA-context) | — | — | — |

## Standings & Playoffs

### Standings (`app/page.tsx`, `StandingsClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-019 | Power rating | `standings_projections.json` | `teams[].power_rating` | no | leave alone (LA-rating) | — | — | — |
| F-020 | Net EPA per play (rolling) | `standings_projections.json` | `teams[].net_epa_roll` (also `off_epa_roll`, `def_epa_roll`) | no | plain | teams | plays | pending #335 |
| F-021 | Points for, against, differential | `standings_projections.json` | `teams[].points_for`, `points_against`, `point_diff` | no | plain for `point_diff`; points for and against plain (team totals near-symmetric; skewness check decides) | teams | games | pending #335 |
| F-022 | Projected wins and range | `standings_projections.json` | `teams[].projected_wins`, `wins_p10`, `wins_p25`, `wins_p75`, `wins_p90` | no | leave alone (LA-model) | — | — | — |
| F-023 | Playoff, division, bye, conference, Super Bowl chances | `standings_projections.json` | `teams[].playoff_prob`, `division_title_prob`, `first_round_bye_prob`, `conf_champ_prob`, `super_bowl_prob` | no | leave alone (LA-prob) | — | — | — |

### Teams (`app/teams/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-024 | EPA per play (offence, defence, net) | `team_epa_profiles.json` | `[].off_epa_per_play`, `def_epa_per_play`, `net_epa_per_play` | no | plain | teams | plays | pending #335 |
| F-025 | Success rate (offence, defence) | `team_epa_profiles.json` | `[].off_success_rate`, `def_success_rate` | no | transformed (logit) | teams | plays | pending #335 |
| F-026 | CPOE | `team_epa_profiles.json` | `[].off_cpoe` | no | plain | teams | dropbacks | pending #335 |
| F-027 | Early-down and money-down EPA | `team_epa_profiles.json` | `[].off_early_down_epa`, `off_money_down_epa`, `def_early_down_epa`, `def_money_down_epa` | no | plain | teams | plays on those downs | pending #335 |
| F-028 | Red-zone success | `team_epa_profiles.json` | `[].off_redzone_success`, `def_redzone_success` | no | transformed (logit) | teams | red-zone plays | pending #335 |
| F-029 | Explosive play rate | `team_epa_profiles.json` | `[].off_explosive_rate`, `def_explosive_rate` | no | transformed (logit) | teams | plays | pending #335 |
| F-030 | Sample | `team_epa_profiles.json` | `[].games_in_sample` (4 today: a rolling window) | no | leave alone (LA-context) | — | — | — |

### Playoff Simulator (`app/playoffs/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-031 | Seed chances by round | `playoff_picture.json` | `afc_seeds\|nfc_seeds[].wild_card_win_prob`, `divisional_win_prob`, `conf_champ_win_prob`, `super_bowl_win_prob`; `afc_bubble\|nfc_bubble[].playoff_prob` | no | leave alone (LA-prob) | — | — | — |
| F-032 | Seed power rating and win % | `playoff_picture.json` | `*_seeds[].power_rating`, `win_pct` | no | leave alone (LA-rating for `power_rating`; LA-context for `win_pct`, which repeats the standings record) | — | — | — |
| F-033 | Simulation settings | `playoff_picture.json` | `n_simulations`, `seed` | no | leave alone (LA-context) | — | — | — |

## Players

### Ratings (`app/players/page.tsx`, leader cards, QB table, clutch strip)

Leader cards, `player_leaders.json`, key `cards[key=<card>].leaders[].value`
(top 10; no position split in the file). Units are the cards' `unit`.

| ID | Stat (card key) | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-034 | Passing yards per game (`pass_ypg`) | `player_leaders.json` | `cards[pass_ypg].leaders[].value` | no | transformed (sqrt) | L+P (QB) | games | pending #335 |
| F-035 | Passing touchdowns (`pass_td`) | `player_leaders.json` | `cards[pass_td]…value` | no | transformed (sqrt) | L+P (QB) | season total (no minimum today; #335 to set one in dropbacks) | pending #335 |
| F-036 | EPA per dropback (`pass_epa`) | `player_leaders.json` | `cards[pass_epa]…value` | no | plain | L+P (QB) | dropbacks | pending #335 |
| F-037 | Completion % over expected (`pass_cpoe`) | `player_leaders.json` | `cards[pass_cpoe]…value` | no | plain | L+P (QB) | dropbacks | pending #335 |
| F-038 | Dropback success rate (`pass_succ`) | `player_leaders.json` | `cards[pass_succ]…value` | no | transformed (logit) | L+P (QB) | dropbacks | pending #335 |
| F-039 | Sack rate (`sack_rate`, lower is better) | `player_leaders.json` | `cards[sack_rate]…value` | no | transformed (logit) | L+P (QB) | dropbacks | pending #335 |
| F-040 | Interception rate (`int_rate`, lower is better) | `player_leaders.json` | `cards[int_rate]…value` | no | transformed (logit) | L+P (QB) | dropbacks | pending #335 |
| F-041 | Rushing yards per game (`rush_ypg`) | `player_leaders.json` | `cards[rush_ypg]…value` | no | transformed (sqrt; normal_score if any qualified value is negative) | L+P | games | pending #335 |
| F-042 | EPA per carry (`rush_epa`) | `player_leaders.json` | `cards[rush_epa]…value` | no | plain | L+P | designed carries | pending #335 |
| F-043 | Rushing success rate (`rush_succ`) | `player_leaders.json` | `cards[rush_succ]…value` | no | transformed (logit) | L+P | designed carries | pending #335 |
| F-044 | Yards after contact per carry (`rush_yac`) | `player_leaders.json` | `cards[rush_yac]…value` | no | plain | L+P | designed carries | pending #335 |
| F-045 | Receiving yards per game (`rec_ypg`) | `player_leaders.json` | `cards[rec_ypg]…value` | no | transformed (sqrt) | L+P | games | pending #335 |
| F-046 | Receptions (`receptions`) | `player_leaders.json` | `cards[receptions]…value` | no | transformed (sqrt) | L+P | season total (minimum to come from #335, in targets) | pending #335 |
| F-047 | EPA per target (`rec_epa`) | `player_leaders.json` | `cards[rec_epa]…value` | no | plain | L+P | targets | pending #335 |
| F-048 | Catch rate (`catch_rate`) | `player_leaders.json` | `cards[catch_rate]…value` | no | transformed (logit) | L+P | targets | pending #335 |
| F-049 | Sacks (`sacks`) | `player_leaders.json` | `cards[sacks]…value` | no | transformed (sqrt) | L+P (proposed DL/LB/DB) | season total (minimum in snaps, #335) | pending #335 |
| F-050 | Interceptions (`def_int`) | `player_leaders.json` | `cards[def_int]…value` | no | transformed (sqrt) | L+P (proposed DL/LB/DB) | season total | pending #335 |
| F-051 | Tackles for loss (`tfl`) | `player_leaders.json` | `cards[tfl]…value` | no | transformed (sqrt) | L+P (proposed DL/LB/DB) | season total | pending #335 |
| F-052 | Pressures (`pressures`) | `player_leaders.json` | `cards[pressures]…value` | no | transformed (sqrt) | L+P (proposed DL/LB/DB) | season total | pending #335 |
| F-053 | Total EPA (`total_epa`) | `player_leaders.json` | `cards[total_epa]…value` | no | plain (signed total) | L+P | season total (plays) | pending #335 |
| F-054 | Card context | `player_leaders.json` | `cards[].leaders[].rank\|sample\|required\|team_games_played`, `qualified_count`, `candidates`, `excluded_no_value`, `minimum_full_season`, `methods.*` | no | leave alone (LA-context) | — | — | — |

QB table, `player_qb_profiles.json`:

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-055 | Rolling EPA per play | `player_qb_profiles.json` | `[].off_epa_roll` | no | plain | L+P (QB) | dropbacks (`attempts_2026`) | pending #335 |
| F-056 | Rolling CPOE | `player_qb_profiles.json` | `[].off_cpoe_roll` | no | plain | L+P (QB) | dropbacks | pending #335 |
| F-057 | Attempts, experience, jersey | `player_qb_profiles.json` | `[].attempts_2026`, `attempts_career`, `years_exp`, `jersey_number` | no | leave alone (LA-context) | — | — | — |

### DNA (`app/player-dna/page.tsx`, `PlayerDnaClient.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-058 | Radar axes and skill vector (QB 5; WR/TE 5; RB 5) | `player_dna_profiles.json` | `profiles[].radarAxes[].value`, `skillVector.*`, `categoryScores.*` | no (ecdf percentile within position, 15-99: `build_player_dna_dataset.R:43-44`) | leave alone (LA-pctl) | — | — | — |
| F-059 | Overall rating | `player_dna_profiles.json` | `profiles[].overallRating` | no | leave alone (LA-pctl) | — | — | — |
| F-060 | Season stat summary | `player_dna_profiles.json` | `profiles[].statsSummary.passYards`, `passTds`, `interceptions`, `rushYards`, `rushTds`, `receptions`, `recYards`, `recTds` | no | leave alone (LA-context; the leader cards carry the percentile) | — | — | — |
| F-061 | EPA per play (summary) | `player_dna_profiles.json` | `profiles[].statsSummary.epaPerPlay` | no | plain | L+P | plays | pending #335 |
| F-062 | Similarity, map, games | `player_dna_profiles.json` | `profiles[].peerComps[].similarityPct`, `manifoldX`, `manifoldY`, `statsSummary.games` | no | leave alone (LA-context) | — | — | — |

### Clutch (`app/clutch/page.tsx`, `ClutchClient.tsx`)

QB only today (`position` = `QB` in every row).

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-063 | Clutch EPA per play and baseline | `clutch_leverage_metrics.json` | `[].clutchEpa`, `baselineEpa` | no | plain | L+P (QB) | clutch dropbacks (`clutchAttempts`; `minClutchAttempts` = 20 today) | pending #335 |
| F-064 | Clutch EPA change | `clutch_leverage_metrics.json` | `[].clutchEpaDelta` | no | plain | L+P (QB) | clutch dropbacks | pending #335 |
| F-065 | Clutch and baseline success rate | `clutch_leverage_metrics.json` | `[].clutchSuccessRate`, `baselineSuccessRate` | no | transformed (logit) | L+P (QB) | clutch dropbacks | pending #335 |
| F-066 | Clutch CPOE | `clutch_leverage_metrics.json` | `[].clutchCpoe` | no | plain | L+P (QB) | clutch dropbacks | pending #335 |
| F-067 | Turnover fragility | `clutch_leverage_metrics.json` | `[].turnoverFragility` | no | plain | L+P (QB) | clutch dropbacks | pending #335 |
| F-068 | Fourth-down conversion rate | `clutch_leverage_metrics.json` | `[].fourthDownConversionRate` | no | transformed (logit) | L+P (QB) | fourth-down attempts (not published) | pending #335 |
| F-069 | Clutch sample | `clutch_leverage_metrics.json` | `[].clutchAttempts`, `clutchPlays`, `baselinePlays`, `minClutchAttempts` | no | leave alone (LA-context) | — | — | — |

### Spatial Charts (`app/passing/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-070 | Completion % (overall, by zone) | `passing_index.json`, `passing/<player_id>.json` | `[].comp_pct`; `zones[].comp_pct` | no | transformed (logit) | L+P (QB) | pass attempts (zone attempts for zones) | pending #335 |
| F-071 | CPOE (overall, by zone) | `passing_index.json`, `passing/<player_id>.json` | `[].avg_cpoe`; `zones[].avg_cpoe` | no | plain | L+P (QB) | pass attempts | pending #335 |
| F-072 | EPA per pass | `passing_index.json`, `passing/<player_id>.json` | `[].avg_epa` | no | plain | L+P (QB) | pass attempts | pending #335 |
| F-073 | Counts and league zone averages | `passing_index.json`, `passing_metadata.json` | `[].total_passes`, `completions`, `jersey_number`; `league_averages[].*`, `total_passes_sampled` | no | leave alone (LA-context) | — | — | — |

## Roster & Payroll

### Payroll & Cap (`app/cap-sheet/page.tsx`)

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-074 | Team active contract APY | `salary_cap_profiles.json` | `teams[].total_active_apy` | no | transformed (log) | teams | none | — |
| F-075 | Team guaranteed money | `salary_cap_profiles.json` | `teams[].total_guaranteed` | no | transformed (log) | teams | none | — |
| F-076 | Positional spending (APY) | `salary_cap_profiles.json` | `teams[].positional_spending.<group>.apy` (9 groups) | no | transformed (log) | teams, per position group | none | — |
| F-077 | Positional spending (share of cap) | `salary_cap_profiles.json` | `teams[].positional_spending.<group>.pct` | no | transformed (logit) | teams, per position group | none | — |
| F-078 | Top paid players (APY, guaranteed) | `salary_cap_profiles.json` | `teams[].top_paid_players[].apy`, `guaranteed` | no | transformed (log) | L+P | none | — |
| F-079 | Top league contracts | `salary_cap_profiles.json` | `top_league_contracts[].value`, `apy`, `guaranteed` | no | transformed (log) | L+P | none | — |
| F-080 | APY as share of cap | `salary_cap_profiles.json` | `top_league_contracts[].apy_cap_pct` | no | transformed (logit) | L+P | none | — |
| F-081 | Counts, years, cap ceiling | `salary_cap_profiles.json` | `teams[].total_active_contracts`, `positional_spending.<group>.count`, `top_league_contracts[].years`, `year_signed`, `cap_ceiling` | no | leave alone (LA-context) | — | — | — |

### Coaching (`app/coaches/page.tsx`)

File `coaching_profiles.json`; every metric already carries `value`, `n`
and `min_n` (the file's own `min_sample_rules`).

| ID | Stat | File | Key | z today | Class | Peer | Sample unit | Min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F-082 | Fourth-down go rates (all; when recommended; when not) | `coaching_profiles.json` | `teams[].fourth_down_go_rate.value`, `nfl4th_go_when_recommended.value`, `nfl4th_go_when_not_recommended.value` | no | transformed (logit) | coaches | fourth-down decisions (`n`) | pending #335 (file has `min_n` today) |
| F-083 | Pass rate over expected | `coaching_profiles.json` | `teams[].pass_rate_over_expected.value` | no | plain | coaches | plays (`n`) | pending #335 |
| F-084 | Early-down pass rate, play-action rate | `coaching_profiles.json` | `teams[].early_down_pass_rate.value`, `play_action_rate.value` | no | transformed (logit) | coaches | plays (`n`) | pending #335 |
| F-085 | Seconds per play | `coaching_profiles.json` | `teams[].seconds_per_play.value` | no | plain | coaches | plays (`n`) | pending #335 |
| F-086 | EPA after own timeout | `coaching_profiles.json` | `teams[].epa_after_own_timeout.value` | no | plain | coaches | timeouts (`n`) | pending #335 |
| F-087 | Challenge success, timeout timing, unused timeouts | `coaching_profiles.json` | `teams[].challenge_success_rate.value`, `timeouts_q1_q3_share.value`, `unused_timeouts_close_losses.value` | no | transformed (logit) for the two rates; unused timeouts leave alone (count of 0-6) | coaches | challenges, timeouts (`n`) | pending #335 |
| F-088 | Tenure and history | `coaching_profiles.json` | `teams[].games_coached`, `tenure_seasons`, `career_games`, `super_bowl_wins`, `since_week`, `min_sample_rules[].*` | no | leave alone (LA-context) | — | — | — |

## Model

| ID | Tab · page | Stat | File | Key | z today | Class |
| --- | --- | --- | --- | --- | --- | --- |
| F-089 | Diagnostics (`app/diagnostics/page.tsx`) | Accuracy, Brier, log loss, calibration | `model_diagnostics.json` | `overall_accuracy[]`, `overall_brier[]`, `overall_logloss[]`, `brier_improvement[]`, `calibration_curve[].*`, `genuine_pregame.*`, `historical_backtest.*`, `production_backtest.*` | no | leave alone (LA-model) |
| F-090 | Variants (`app/variants/page.tsx`) | Ensemble weights and variant accuracy | `model_diagnostics.json`, `variant_comparison.json` | `ensemble_weights.*`, `populations[].variants[].*` | no | leave alone (LA-model) |
| F-091 | Gallery (`app/gallery/page.tsx`) | No stats | `visual_media_index.json` | — | no | leave alone (LA-context) |
