/**
 * Shape of public/data/hot_players.json (written by build_hot_players.R, contract-tested in
 * tests/contracts/hot_players.contract.test.ts). Each player's average over his last 5, 9 or
 * 18 games as a z-score against the league, with his usual level on the same scale.
 */
export type HotStatStatus = 'ranked' | 'early_read' | 'hidden';
export type HotStatKey = 'pra' | 'pts' | 'reb' | 'ast' | 'fg3m' | 'stl' | 'blk';

/** Order of the numbers in HotPlayer.stats (the file repeats it as stat_fields). */
export const HOT_STAT_FIELDS = ['avg', 'usual_avg', 'z', 'usual_z', 'diff', 'percentile', 'rank'] as const;
export type HotStatField = (typeof HOT_STAT_FIELDS)[number];

export interface HotPlayer {
  player_id: string;
  player: string;
  team: string;
  position: 'G' | 'F' | 'C' | null;
  conference: 'East' | 'West';
  /** null: not known (never a guess). */
  rookie: boolean | null;
  minutes: number;
  last_game: string;
  earlier_games: number;
  /** A stat hidden in this window is absent; see HOT_STAT_FIELDS for the order. */
  stats: Partial<Record<HotStatKey, (number | null)[]>>;
}

export interface HotPlayersPayload {
  schema_version: number;
  generated_at: string;
  season: string;
  /** null when the season has no games yet. */
  through_date: string | null;
  default_window: number;
  default_stat: HotStatKey;
  /** Regular-season games played league-wide; the board is empty below rules.min_league_games. */
  league_games: number;
  rules: { min_minutes: number; active_days: number; usual_min_games: number; min_league_games: number };
  stats: { key: HotStatKey; label: string; scale: 'plain' | 'sqrt' }[];
  stat_fields: string[];
  windows: {
    games: number;
    player_count: number;
    /** diff_status: the difference column's own reliability tier (amendment 2); hidden unless status is ranked. */
    stats: { key: HotStatKey; status: HotStatStatus; reliability: number; diff_status: HotStatStatus; diff_reliability: number | null }[];
  }[];
  boards: { games: number; players: HotPlayer[] }[];
}

export function hotStat(p: HotPlayer, stat: HotStatKey, field: HotStatField): number | null {
  return p.stats[stat]?.[HOT_STAT_FIELDS.indexOf(field)] ?? null;
}
