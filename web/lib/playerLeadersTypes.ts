/**
 * player_leaders.json (MLB-Analytics#163), written by build_player_leaders.R and
 * patched with newly finished regular-season games by tools/refresh_live_results.R.
 * Read at build time by app/players/page.tsx and rendered by LeagueLeadersPanel.tsx.
 */

import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

export type LeaderPositionKey = 'all' | 'IF' | 'OF' | 'C_DH' | 'SP' | 'RP';

export type LeaderGroupKey = 'batting' | 'pitching';

/**
 * avg: 3-decimal batting/slugging/wOBA/OPS (.312 or 1.045);
 * era: 2-decimal pitching rate (2.45);
 * ip: baseball innings pitched (198.2);
 * pct: 0-1 fraction shown as percentage (24.5%);
 * int: counting integer (42).
 */
export type LeaderFormat = 'avg' | 'era' | 'ip' | 'pct' | 'int';

export interface LeaderRow {
  rank: number;
  player_id: string;
  player: string;
  team: string;
  position?: string | null;
  position_group?: 'IF' | 'OF' | 'C_DH' | 'SP' | 'RP' | null;
  value: number;
  /** Player's sample in the card's unit (PA, BF, appearances, or relief appearances). */
  sample: number;
  /** Scaled minimum the player had to reach. */
  required: number;
  team_games_played: number;
  /** The card key (ZS-1 front-office#385): names the stat the four fields below belong to. */
  key?: string;
  /**
   * Percentile and z-score among every player at the stat's ranked sample minimum
   * (league) and within the leader-card position group. Null unless the stat is
   * ranked and the player reached that minimum (and the group has 10 or more).
   */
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

/** Every qualified player of a ranked card, in rank order (MLB-Analytics#329). */
export interface LeaderView {
  /** Equals the card's qualified_count.all. */
  count: number;
  rows: LeaderViewRow[];
}

/** The players the rows point at, sorted by id; one who bats and pitches has a row per role. */
export interface LeaderPlayerTable {
  fields: ['player_id', 'player', 'team', 'position', 'position_group'];
  rows: [string, string, string, string | null, string | null][];
}

export interface LeaderCard {
  key: string;
  label: string;
  group: LeaderGroupKey;
  kind: 'rate' | 'counting' | 'statcast';
  format: LeaderFormat;
  lower_is_better: boolean;
  unit: 'pa' | 'bf' | 'app' | 'relief_app';
  unit_label: string;
  minimum_full_season: number;
  minimum_constant: string;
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
  group: LeaderGroupKey;
  unit: string;
  unit_label: string;
  minimum_full_season: number;
  constant: string;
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
    guts: Record<string, number>;
    team_games: Record<string, (string | number)[]>;
    batters: Record<string, (string | number | null)[]>;
    pitchers: Record<string, (string | number | null)[]>;
  };
  players?: LeaderPlayerTable;
  /** ZS-1 block for the leader rows' percentile and z fields (front-office#385). */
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
