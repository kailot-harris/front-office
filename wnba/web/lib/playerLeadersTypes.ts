/**
 * player_leaders.json (WNBA_analytics#268), written by build_player_leaders.R and
 * patched with new box scores by tools/refresh_live_results.R. Read at build time
 * by app/players/page.tsx and shown by components/LeagueLeadersPanel.tsx.
 */

import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

export type LeaderPositionKey = 'all' | 'G' | 'F' | 'C';

export type LeaderGroupKey = 'scoring' | 'shooting' | 'playmaking' | 'rebounding' | 'defense' | 'impact';

/** per_game: average; pct: a 0-1 fraction shown as a percentage; rate: already 0-100; rapm: points per 100 possessions. */
export type LeaderFormat = 'per_game' | 'pct' | 'rate' | 'rapm';

export interface LeaderRow {
  rank: number;
  player_id: string;
  player: string;
  team: string;
  position?: string | null;
  position_group?: 'G' | 'F' | 'C' | null;
  value: number;
  /** The player's sample in the card's unit (games, attempts, minutes or possessions per side). */
  sample: number;
  /** The scaled minimum the player had to reach. */
  required: number;
  team_games_played: number;
  // ZS-1 standard scores (front-office#384): the card key, and the percentile
  // (1 dp) and z (2 dp) within the league and the row's G/F/C group. null unless
  // the stat is ranked and the player reaches its minimum (standard_scores block).
  key?: string;
  percentile_league?: number | null;
  z_league?: number | null;
  percentile_position?: number | null;
  z_position?: number | null;
}

/**
 * Order of one row of a card's `views` (PL_VIEW_ROW_FIELDS in build_player_leaders.R,
 * the same nine as NBA's). `p` counts from 0 in the payload's `players.rows`.
 */
export const LEADER_VIEW_ROW_FIELDS = [
  'p',
  'rank',
  'value',
  'sample',
  'required',
  'percentile_position',
  'z_position',
  'percentile_league',
  'z_league',
] as const;

export type LeaderViewRow = [
  p: number,
  rank: number,
  value: number,
  sample: number,
  required: number,
  percentile_position: number | null,
  z_position: number | null,
  percentile_league: number | null,
  z_league: number | null,
];

/** Every qualified player of a ranked card, in rank order (WNBA_analytics#426). */
export interface LeaderView {
  /** Equals the card's qualified_count.all. */
  count: number;
  rows: LeaderViewRow[];
}

/** The players the rows point at, sorted by id. */
export interface LeaderPlayerTable {
  fields: ['player_id', 'player', 'team', 'position', 'position_group'];
  rows: [string, string, string, string | null, string | null][];
}

export interface LeaderCard {
  key: string;
  label: string;
  group: LeaderGroupKey;
  kind: 'per_game' | 'shooting' | 'rate' | 'rapm';
  format: LeaderFormat;
  lower_is_better: boolean;
  unit: string;
  unit_label: string;
  minimum_full_season: number;
  minimum_constant: string;
  /** A second bar in minutes (turnovers per game only). */
  minimum_minutes_full_season?: number | null;
  minimum_minutes_constant?: string | null;
  through_date: string | null;
  through_date_null_reason?: string | null;
  noise_note: boolean;
  noise_note_text?: string | null;
  status: 'ok' | 'not_enough_games';
  status_text?: string | null;
  null_reason?: string | null;
  candidates: number;
  qualified_count: Record<LeaderPositionKey, number>;
  leaders: Record<LeaderPositionKey, LeaderRow[]>;
  /** Ranked cards only. */
  views?: { 'all.all.all': LeaderView };
}

export interface LeaderMinimum {
  key: string;
  label: string;
  unit: string;
  unit_label: string;
  minimum_full_season: number;
  constant: string;
  minimum_minutes_full_season?: number | null;
  minimum_minutes_constant?: string | null;
}

export interface LeaderMethods {
  scaling_rule: string;
  scaling_text: string;
  traded_players: string;
  position_note: string;
  ranking: string;
  noise_note: string;
  rate_formulas: Record<string, string>;
  refresh: string;
  sample: string;
  study_source_commit: string;
  base_games: number;
  minimums: LeaderMinimum[];
  nulls: string;
  qualified_rows?: string;
}

export interface PlayerLeadersPayload {
  schema_version: number;
  generated_at: string;
  season: string;
  through_date: string | null;
  position_filters: { key: LeaderPositionKey; label: string }[];
  groups: { key: LeaderGroupKey; label: string }[];
  cards: LeaderCard[];
  methods: LeaderMethods;
  sources: Record<string, string>;
  season_totals: {
    description: string;
    game_ids: string[];
    team_games: Record<string, (string | number)[]>;
    players: Record<string, (string | number | null)[]>;
  };
  players?: LeaderPlayerTable;
  /** ZS-1 metadata block (front-office#384): per-stat z type, peer groups, minimum and status. */
  standard_scores?: StandardScoresBlock;
}

/**
 * The payload without the player table and the rows behind it, for a page that
 * shows only the top 10: client component props are written into the page's HTML.
 */
export function topTenOnly(payload: PlayerLeadersPayload): PlayerLeadersPayload {
  const { players, ...rest } = payload;
  void players;
  return {
    ...rest,
    cards: payload.cards.map(({ views, ...card }) => {
      void views;
      return card;
    }),
  };
}
