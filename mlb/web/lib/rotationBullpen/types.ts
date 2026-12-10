/**
 * rotation_bullpen.json (front-office#290), written by mlb_rotation_bullpen.R: how each club used
 * its rotation, bullpen and lineup over one completed regular season.
 */

export type EntryInningBucket = '1-5' | '6' | '7' | '8' | '9+';
export type ScoreState = 'lead_4plus' | 'lead_1_3' | 'tied' | 'trail_1_3' | 'trail_4plus';
export type BullpenRole = 'closer' | 'setup' | 'middle';

export interface RotationTurnSlot {
  slot: number;
  pitcher_id: string;
  pitcher: string;
  /** Date of his last start (YYYY-MM-DD). */
  date: string;
}

export interface RotationStarter {
  pitcher_id: string;
  pitcher: string;
  starts: number;
  ip_per_start: number | null;
  /** Median days of rest between his starts for this club, gaps over long_break_days left out. */
  median_rest_days: number | null;
  rest_4_or_less: number;
  rest_5: number;
  rest_6_plus: number;
  /** Gaps longer than rules.long_break_days (injured list, demotion). */
  long_breaks: number;
  first_start: string;
  last_start: string;
}

export interface RotationBlock {
  turn: RotationTurnSlot[];
  starters: RotationStarter[];
  /** Starts made by pitchers below rules.rotation_min_starts. */
  other_starts: number;
}

export interface Reliever {
  pitcher_id: string;
  pitcher: string;
  role: BullpenRole;
  appearances: number;
  saves: number;
  holds: number;
  blown_saves: number;
  games_finished: number;
  outs_per_appearance: number | null;
  /** FanGraphs gmLI (average leverage index when he entered); null when FanGraphs has no row. */
  gm_li: number | null;
  entry_inning: Record<EntryInningBucket, number>;
  entry_score: Record<ScoreState, number>;
}

export interface LineupPlayer {
  player_id: string;
  player: string;
  starts: number;
}

export interface PositionPlayer extends LineupPlayer {
  vs_rhp: number;
  vs_lhp: number;
}

export interface BattingSlot {
  slot: number;
  players: LineupPlayer[];
}

export interface PositionStarts {
  position: string;
  players: PositionPlayer[];
  /** The most used starter against right-handers differs from the one against left-handers. */
  platoon: boolean;
}

export interface LineupBlock {
  games: number;
  games_vs_rhp: number;
  games_vs_lhp: number;
  distinct_lineups: number;
  batting_order_vs_rhp: BattingSlot[];
  batting_order_vs_lhp: BattingSlot[];
  positions: PositionStarts[];
}

export interface RotationBullpenTeam {
  team: string;
  team_name: string;
  games: number;
  rotation: RotationBlock;
  bullpen: Reliever[];
  lineups: LineupBlock;
}

export interface RotationBullpenRules {
  rotation_min_starts: number;
  long_break_days: number;
  bullpen_min_appearances: number;
  closer_min_saves: number;
  setup_min_holds: number;
  setup_max: number;
  lineup_top_n: number;
}

export interface RotationBullpenDataset {
  schema_version: 1;
  generated_at: string;
  season: number;
  season_label: string;
  through_date: string | null;
  games: number;
  games_expected: number;
  games_missing: string[];
  rules: RotationBullpenRules;
  sources: { games: string; leverage: string };
  teams: RotationBullpenTeam[];
}
