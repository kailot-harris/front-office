/**
 * WNBA season Win Probability Added (front-office#402, WP-4; same shape as NBA, front-office#343).
 *
 * player_wpa.json follows the WP-0 contract (front-office#342,
 * docs/win-probability-added.md); wpa_methodology.json carries this site's
 * split-half reliability curves and the minimums they give (build_wpa_dataset.R).
 *
 * Display rule (owner, 2026-12-09): ranked at split-half agreement 0.7 or higher,
 * shown greyed and unranked as an "early read" from 0.5 to 0.7 with its sample
 * count, hidden below 0.5. Minimums come from the curve, never typed here.
 */

export interface WpaTopGame {
  game_id: string;
  game_date: string;
  wpa_total: number;
}

export interface WpaPlayerRow {
  player_id: string;
  player_name: string;
  team: string;
  position: string;
  games: number;
  wpa_offense: number | null;
  wpa_defense_events: number | null;
  wpa_defense_shared: number | null;
  wpa_total: number;
  wpa_neutral_offense: number | null;
  wpa_neutral_defense_events: number | null;
  wpa_neutral_defense_shared: number | null;
  wpa_neutral_total: number;
  wpa_per_game: number;
  season_share: number;
  sample_count: number | null;
  wpa_total_percentile_league: number | null;
  wpa_total_z_league: number | null;
  wpa_total_percentile_position: number | null;
  wpa_total_z_position: number | null;
  top_games: WpaTopGame[];
}

export interface PlayerWpaFile {
  schema_version: 1;
  sport: string;
  season: string;
  generated_at: string;
  through_date: string;
  season_games: number;
  parts_available: { offense: boolean; defense_events: boolean; defense_shared: boolean };
  reliability: { split_half_agreement: number | null; sample_unit: string; sample_minimum: number | null };
  teams: { team: string; games: number; wp_change: number; unattributed: number }[];
  players: WpaPlayerRow[];
}

export interface WpaCurvePoint {
  n: number;
  r: number | null;
  r_sb: number | null;
  n_players: number;
}

export interface WpaMethodology {
  season: string;
  generated_at: string;
  through_date: string;
  status: string;
  games: number;
  players: number;
  sample_unit: string;
  reliability_method: string;
  bars: { ranked: number; early_read: number };
  minimums: { ranked: number | null; early_read: number | null };
  minimums_note: string;
  curves: Record<string, WpaCurvePoint[]>;
  importance: { reference: number; seconds_per_play: number; neutral_importance_floor: number };
  event_weight: number;
  proposed: { key: string; text: string }[];
}

export type WpaTier = 'ranked' | 'early_read' | 'hidden';

/** The owner's display tier for a sample, from the published minimums. */
export function wpaTier(sampleCount: number | null, minimums: WpaMethodology['minimums']): WpaTier {
  const n = sampleCount ?? 0;
  if (minimums.ranked !== null && n >= minimums.ranked) return 'ranked';
  if (minimums.early_read !== null && n >= minimums.early_read) return 'early_read';
  return 'hidden';
}

/** Signed wins with two decimals: +1.23, -0.40. */
export function formatWins(v: number | null | undefined): string {
  if (v === null || v === undefined || !Number.isFinite(v)) return 'N/A';
  const s = v.toFixed(2);
  return v > 0 ? `+${s}` : s === '-0.00' ? '0.00' : s;
}

/** Actual minus neutral: positive when the player's credit came more from high-importance moments. */
export function wpaGap(row: Pick<WpaPlayerRow, 'wpa_total' | 'wpa_neutral_total'>): number {
  return row.wpa_total - row.wpa_neutral_total;
}

/** Game detail link (Matchups page, game panel on its Game flow tab). */
export const wpaGameHref = (gameId: string) => `/matchups?game=${encodeURIComponent(gameId)}&section=flow`;

/** Labels used on every WPA view (the shared part is never shown as an individual number). */
export const WPA_PART_LABELS = {
  offense: 'Offense',
  defense_events: 'Defense (named events)',
  defense_shared: 'Defense (on-floor, shared)',
  neutral: 'Neutral total',
  gap: 'Actual minus neutral',
} as const;
