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

/**
 * postseason_projected_field.json (NFL_analytics#507), written by run_export_projected_field() in
 * export_postseason.R (Stage 14.0f2). The field if the season ended with the standings at `as_of`.
 * Holds no scheduled game and no forecast; those stay in postseason.json.
 */
export type ProjectedFieldStatus = 'projected' | 'no_games' | 'bracket_set' | 'not_available';

export interface ProjectedClub {
  seed: number;
  team: string;
  name: string;
  role: 'division_winner' | 'wildcard';
  record: string;
  win_pct: number;
  /** The simulator's chance of making the playoffs, 0-1. */
  playoff_prob: number | null;
}

export interface LevelGroup {
  /** Null when the clubs share a win percentage but not a record (different ties). */
  record: string | null;
  in_field: string[];
  out: string[];
}

export interface ProjectedConference {
  conference: 'AFC' | 'NFC';
  seeds: ProjectedClub[];
  wild_card: { home_seed: number; away_seed: number }[];
  next_out: { team: string; name: string; playoff_prob: number }[];
  level_on_record: LevelGroup[];
}

export interface ProjectedField {
  schema_version: 1;
  sport: 'nfl';
  season: number;
  generated_at: string;
  as_of: string | null;
  status: ProjectedFieldStatus;
  /** Filled only when status is "projected". */
  conferences: ProjectedConference[];
  /** Filled only when status is "bracket_set": the clubs with no Wild Card game. */
  byes: { conference: 'AFC' | 'NFC'; seed: number; team: string; name: string; record: string | null }[];
}
