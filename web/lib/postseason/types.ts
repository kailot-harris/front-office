/**
 * postseason.json (front-office#287), written by export_postseason.R (Stage 14.0f).
 * The real NFL playoff bracket: only games the NFL has scheduled, never a projection.
 */
export type PostseasonStatus = 'not_set' | 'in_progress' | 'complete';
export type PostseasonGameState = 'scheduled' | 'in_progress' | 'final';
export type RoundCode = 'WC' | 'DIV' | 'CON' | 'SB';

export interface PostseasonTeam {
  team: string;
  name: string;
  /** Conference seed 1-7; null when the seeds could not be checked against the schedule. */
  seed: number | null;
  /** Regular-season record, "12-5" or "11-5-1". */
  record: string | null;
}

export interface PostseasonForecast {
  /** pregame = the genuine pre-kickoff ledger row (graded); current = latest projection, still moving. */
  kind: 'pregame' | 'current';
  home_win_probability: number;
  generated_at: string | null;
}

export interface PostseasonGame {
  game_id: string;
  conference: 'AFC' | 'NFC' | null;
  gameday: string;
  kickoff: string | null;
  neutral_site: boolean;
  state: PostseasonGameState;
  home: PostseasonTeam;
  away: PostseasonTeam;
  home_score: number | null;
  away_score: number | null;
  winner: string | null;
  forecast: PostseasonForecast | null;
  /** True/false once final and graded on a pre-game forecast; null otherwise. */
  forecast_correct: boolean | null;
}

export interface PostseasonRound {
  code: RoundCode;
  key: string;
  label: string;
  games: PostseasonGame[];
}

export interface PostseasonDataset {
  schema_version: 1;
  sport: 'nfl';
  season: number;
  generated_at: string;
  status: PostseasonStatus;
  regular_season_complete: boolean;
  seeds_verified: boolean;
  rounds: PostseasonRound[];
  summary: { games_scheduled: number; games_final: number; graded: number; correct: number };
}
