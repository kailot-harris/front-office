/**
 * player_leaders.json (NBA_analytics#254), written by build_player_leaders.R and
 * patched with new box scores by tools/refresh_live_results.R. Read at build time
 * by app/players/page.tsx and shown by components/LeagueLeadersPanel.tsx.
 */

export type LeaderPositionKey = 'all' | 'G' | 'F' | 'C';

export type LeaderGroupKey = 'scoring' | 'shooting' | 'playmaking' | 'rebounding' | 'defense' | 'impact';

/** per_game: average; pct: a 0-1 fraction shown as a percentage; rate: already 0-100; rapm: points per 100 possessions. */
export type LeaderFormat = 'per_game' | 'pct' | 'rate' | 'rapm';

export interface LeaderRow {
  /** Null on a card below the reliability bar (front-office#451): listed, not ranked. */
  rank: number | null;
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
}

/** Window options: the whole season, or a team-agnostic last 5 / 9 / 18 games. */
export type LeaderWindowKey = 'season' | 5 | 9 | 18;
export type LeaderConferenceKey = 'all' | 'East' | 'West';
export type LeaderPlayerGroupKey = 'all' | 'rookies';

/**
 * One row of a view, an array in this order (PL_VIEW_ROW_FIELDS in R/leaders_filters.R).
 * `p` indexes PlayerLeadersPayload.players.rows; rank is null on an unranked card.
 */
export const PL_VIEW_ROW_FIELDS = [
  'p', 'rank', 'value', 'sample', 'required',
  'percentile_position', 'z_position', 'percentile_league', 'z_league',
] as const;
export type LeaderViewRow = [
  p: number,
  rank: number | null,
  value: number,
  sample: number,
  required: number,
  percentile_position: number | null,
  z_position: number | null,
  percentile_league: number | null,
  z_league: number | null,
];

/** A conference x player-group x position slice of a card; `count` is the qualifier count. */
export interface LeaderView {
  count: number;
  rows: LeaderViewRow[];
}

/** View key: "<conference>.<group>.<position>", e.g. "East.rookies.G". */
export type LeaderViewKey = `${LeaderConferenceKey}.${LeaderPlayerGroupKey}.${LeaderPositionKey}`;

/** A stat's slice of one window. Hidden cards have no views (treat a missing view as zero rows). */
export interface LeaderWindowCard {
  key: string;
  reliability_status?: 'ranked' | 'early_read' | 'hidden' | 'pending_335' | null;
  reliability?: number | null;
  note?: string | null;
  views?: Partial<Record<LeaderViewKey, LeaderView>>;
  /**
   * The window's z scale (the game-window reliability study's `scales`). The panel shows
   * a window z, and the league z, only when this is present.
   */
  z_type?: 'plain' | 'log' | 'sqrt' | 'logit' | 'normal_score' | null;
}

export interface LeaderWindow {
  games: 5 | 9 | 18;
  /** Waiting windows (too few league games yet) carry no cards. */
  status: 'open' | 'waiting';
  league_games: number;
  opens_after_league_games: number;
  through_date: string | null;
  /** Keyed by stat key. */
  cards?: Record<string, LeaderWindowCard>;
}

export interface LeaderFilterOption<K extends string = string> {
  key: K;
  label: string;
}

/** Player table: rows are arrays in `fields` order (player_id, player, team, position, position_group, conference, rookie). */
export interface LeaderPlayerTable {
  fields: string[];
  rows: (string | boolean | null)[][];
}

export interface LeaderRecentGames {
  fields: string[];
  rows: (string | number | null)[][];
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
  /** Per-game cards use the NBA 70% rule (share of team games); others a scaled full-season bar. */
  minimum_rule?: 'share_of_team_games' | 'scaled_full_season';
  /** Share of team games required (70) when minimum_rule is share_of_team_games. */
  minimum_share_pct?: number | null;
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
  /**
   * RAPM cards only (front-office#451): the card's reliability status under the owner's
   * rule (ranked at split-half >= 0.7; early_read 0.5-0.7, rows unranked; hidden below
   * 0.5 or pending_335 with no study figure, no rows) and the note citing the study.
   */
  reliability_status?: 'ranked' | 'early_read' | 'hidden' | 'pending_335' | null;
  reliability_note?: string | null;
  leaders: Record<LeaderPositionKey, LeaderRow[]>;
  /** Schema 2: all 24 conference x group x position views of the season card. */
  views?: Partial<Record<LeaderViewKey, LeaderView>>;
}

export interface LeaderMinimum {
  key: string;
  label: string;
  unit: string;
  unit_label: string;
  minimum_full_season: number;
  constant: string;
  rule?: 'share_of_team_games' | 'scaled_full_season';
  minimum_minutes_full_season?: number | null;
  minimum_minutes_constant?: string | null;
}

/**
 * methods.windows: the Last 5 / 9 / 18 games rules, every figure from the R build's
 * constants and the game-window reliability file (no number typed in the web code).
 */
export interface LeaderWindowMethods {
  games: number[];
  min_minutes_per_game: number;
  active_days: number;
  opens_after_league_games: number;
  qualifying_text: string;
  opens_text: string;
  description: string;
  study: string;
  ranked_bar?: number;
  early_read_bar?: number;
  /** The game-window study's early-read reason, used when a window card has no note. */
  early_read_text?: string;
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
  games_share_pct?: number;
  minimums: LeaderMinimum[];
  nulls: string;
  /** Schema 2: the game windows' rules (absent in older files). */
  windows?: LeaderWindowMethods;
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
  // Schema 2 (leaders windows); all optional so a schema-1 file still type-checks.
  players?: LeaderPlayerTable;
  team_conferences?: Record<string, 'East' | 'West'>;
  filters?: {
    position: LeaderFilterOption<LeaderPositionKey>[];
    conference: LeaderFilterOption<LeaderConferenceKey>[];
    players: LeaderFilterOption<LeaderPlayerGroupKey>[];
  };
  default_window?: LeaderWindowKey;
  windows?: LeaderWindow[];
  recent_games?: LeaderRecentGames;
}
