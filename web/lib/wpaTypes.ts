/**
 * Season Win Probability Added (front-office#400, WP-2).
 *
 * player_wpa.json follows the WP-0 contract (front-office#342) and is written by
 * build_wpa_dataset.R (Stage 14.4h). NFL publishes no shared on-field part
 * (parts_available.defense_shared is false), so every *_defense_shared value is null.
 *
 * Display rule (owner, 2026-12-09; the same rule as NBA's front-office#343): rank
 * players only when split-half agreement reaches WPA_DISPLAY_BARS.ranked, show an
 * early read from WPA_DISPLAY_BARS.early_read, and hide them below that. The sample
 * minimum comes from the published file, never typed here.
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

export interface WpaTeamRow {
  team: string;
  games: number;
  wp_change: number;
  unattributed: number;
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
  teams: WpaTeamRow[];
  players: WpaPlayerRow[];
}

/**
 * The owner's split-half bars. They mirror config.R's WPA_RELIABILITY_RANKED and
 * WPA_RELIABILITY_EARLY_READ; tests/components/WpaSeasonSection.test.tsx fails if
 * the two drift apart.
 */
export const WPA_DISPLAY_BARS = { ranked: 0.7, early_read: 0.5 } as const;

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

/** Ranked rows: only when the file publishes a sample minimum, in descending total. */
export function rankedWpaRows(data: PlayerWpaFile, team = 'All'): WpaPlayerRow[] {
  const min = data.reliability.sample_minimum;
  if (min === null) return [];
  return data.players
    .filter((p) => (team === 'All' || p.team === team) && (p.sample_count ?? 0) >= min)
    .sort((a, b) => b.wpa_total - a.wpa_total);
}

/** Team rows, highest season change first, with the part credited to named players. */
export function wpaTeamRows(data: PlayerWpaFile): (WpaTeamRow & { credited: number })[] {
  return data.teams
    .map((t) => ({ ...t, credited: t.wp_change - t.unattributed }))
    .sort((a, b) => b.wp_change - a.wp_change || a.team.localeCompare(b.team));
}

/** Labels used on every WPA view. */
export const WPA_PART_LABELS = {
  offense: 'Offense',
  defense_events: 'Defense (named events)',
  neutral: 'Neutral total',
  gap: 'Actual minus neutral',
} as const;
