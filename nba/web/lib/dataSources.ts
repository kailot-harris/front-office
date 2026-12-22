/**
 * Where each page's data actually comes from, for the "Updated … · Source: …"
 * line (components/DataFreshness.tsx, front-office#267).
 *
 * Every entry is taken from the R builder that writes the page's payload (and
 * the payload's own source fields where it has them). hoopR's load_nba_*
 * tables (schedule, box scores, play-by-play, shots) are ESPN data; RAPM uses
 * hoopR::load_nba_stats_possessions, which is NBA Stats data. Do not add a
 * source here that the pipeline does not read.
 */
export const DATA_SOURCES = {
  /** Season projections: schedule and team box scores (season_simulator.R, daily_ingest.R). */
  standings: 'ESPN via hoopR (SportsDataverse, CC BY 4.0)',
  /** matchups_slates.json schedule_source: hoopR::load_nba_schedule; box scores from hoopR. */
  matchups: 'ESPN via hoopR (SportsDataverse, CC BY 4.0)',
  /** player_leaders.json sources: hoopR box scores; RAPM from load_nba_stats_possessions. */
  players: 'ESPN box scores via hoopR (SportsDataverse, CC BY 4.0); RAPM from NBA Stats possessions',
  /** build_hot_players.R: hoopR player box scores. */
  hotPlayers: 'ESPN box scores via hoopR (SportsDataverse, CC BY 4.0)',
  /** build_change_board.R: the same hoopR player box scores as Hot Players. */
  changeBoard: 'ESPN box scores via hoopR (SportsDataverse, CC BY 4.0)',
  /** build_defense_dataset.R / build_player_dna_dataset.R: hoopR play-by-play and box scores, ridge RAPM. */
  defense: 'ESPN play-by-play via hoopR (SportsDataverse, CC BY 4.0); RAPM from NBA Stats possessions',
  playerDna: 'ESPN box scores and play-by-play via hoopR (SportsDataverse, CC BY 4.0); RAPM from NBA Stats possessions',
  /** build_clutch_dataset.R: hoopR play-by-play and player box scores. */
  clutch: 'ESPN play-by-play via hoopR (SportsDataverse, CC BY 4.0)',
  /** build_shot_chart_dataset.R: hoopR::load_nba_shots. */
  shots: 'ESPN shot locations via hoopR (SportsDataverse, CC BY 4.0)',
  /** build_rotation_*.R: stints rebuilt from hoopR play-by-play. */
  rotations: 'ESPN play-by-play via hoopR (SportsDataverse, CC BY 4.0)',
  /** build_momentum_dataset.R: hoopR team box, play-by-play and shots, plus the model's logged margins. */
  momentum: 'ESPN via hoopR (SportsDataverse, CC BY 4.0); the model’s logged pregame margins',
  /** playoff_simulator.R: simulations over the season model, fed by hoopR results. */
  playoffs: 'ESPN results via hoopR (SportsDataverse, CC BY 4.0); the model’s own simulations',
  /** export_postseason.R: hoopR schedule and results; series predictions from playoff_simulator.R. */
  postseason: 'ESPN schedule and results via hoopR (SportsDataverse, CC BY 4.0); the Playoff Simulator’s series model',
  /** prediction_accuracy_log.rds: logged pregame forecasts graded against hoopR results. */
  diagnostics: 'the model’s logged pregame forecasts, graded against ESPN results via hoopR (SportsDataverse, CC BY 4.0)',
  variants: 'the model’s logged pregame forecasts, graded against ESPN results via hoopR (SportsDataverse, CC BY 4.0)',
  /** build_cba_cap_dataset.R: Basketball-Reference contracts; cap lines from the NBA's release. */
  capSheet: 'Basketball-Reference (payrolls); NBA official release (cap, tax and apron lines)',
} as const;

export type DataSourceKey = keyof typeof DATA_SOURCES;

/**
 * A payload's generation timestamp: top-level `generated_at`, or `generatedAt`
 * for the builders that write camelCase (clutch, defense, play style). Returns
 * null for arrays and payloads with neither, so the page shows no line.
 */
export function payloadGeneratedAt(payload: unknown): string | null {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return null;
  const p = payload as { generated_at?: unknown; generatedAt?: unknown };
  if (typeof p.generated_at === 'string' && p.generated_at) return p.generated_at;
  if (typeof p.generatedAt === 'string' && p.generatedAt) return p.generatedAt;
  return null;
}
