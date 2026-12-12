/**
 * Upstream data source shown in each page's "Updated … · Source: …" line
 * (front-office#267, D4). Each entry names where the page's payload really
 * comes from, per the R engine that builds it:
 *   - MLB Stats API: schedules, results, probable pitchers (mlb_ingest.R,
 *     mlb_schedule_provider.R, mlb_elo_engine.R)
 *   - FanGraphs: batter/pitcher leaderboards, clutch/WPA, fielding
 *     (mlb_stats_sync.R, mlb_player_dna_engine.R, mlb_clutch_leverage_engine.R,
 *     mlb_series_simulator.R)
 *   - Statcast (Baseball Savant): pitch and batted-ball tracking
 *     (mlb_ingest.R, mlb_bullpen_fatigue.R, statcast_spatial_analytics.json)
 *   - player_leaders.json lists its own `sources` (Stats API, FanGraphs, Savant).
 *   - coaching_staffs.json: MLB Stats API staff listings, results and box scores
 *     (build_coaching_dataset.R).
 * Payroll (cbt_payroll_sheet.json) records no source in the published payload,
 * so the cap page shows the date only rather than a guessed source.
 */
export const DATA_SOURCES = {
  standings: 'MLB Stats API, FanGraphs',
  matchups: 'MLB Stats API',
  players: 'MLB Stats API, FanGraphs, Statcast (Baseball Savant)',
  diagnostics: 'MLB Stats API game results',
  variants: 'MLB Stats API, FanGraphs',
  postseason: 'MLB Stats API, Statcast (Baseball Savant)',
  rotationBullpen: 'MLB Stats API box scores and play-by-play, FanGraphs',
  playoffs: 'MLB Stats API, FanGraphs',
  playerDna: 'FanGraphs',
  clutch: 'FanGraphs',
  spatial: 'Statcast (Baseball Savant)',
  retrospective: 'MLB Stats API game results',
  coaching: 'MLB Stats API',
} as const;
