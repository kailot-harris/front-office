/**
 * postseason.json (front-office#288), written by export_postseason.R (pipeline stage 8.53).
 * The real NBA play-in and playoff bracket: only games the NBA has scheduled, never a projection.
 */
export type PostseasonStatus = 'not_set' | 'in_progress' | 'complete';
export type PostseasonGameState = 'scheduled' | 'in_progress' | 'final';
export type SeriesState = 'scheduled' | 'in_progress' | 'complete';
export type RoundCode = 'R1' | 'R2' | 'CF' | 'FIN';
export type Conference = 'East' | 'West';

export interface PostseasonTeam {
  team: string;
  name: string;
  conference: Conference | null;
  /** Regular-season record, "52-30". */
  record: string | null;
}

export interface PlayInForecast {
  /** The forecast ledger's genuine pre-game row (made before tip-off). */
  home_win_probability: number;
  generated_at: string;
}

export interface PlayInGame {
  game_id: string;
  conference: Conference | null;
  game_date: string;
  tipoff: string | null;
  state: PostseasonGameState;
  home: PostseasonTeam;
  away: PostseasonTeam;
  home_score: number | null;
  away_score: number | null;
  winner: string | null;
  forecast: PlayInForecast | null;
  forecast_correct: boolean | null;
}

export interface SeriesGame {
  game_id: string;
  game_number: number;
  game_date: string;
  tipoff: string | null;
  state: PostseasonGameState;
  home_team: string;
  away_team: string;
  home_score: number | null;
  away_score: number | null;
  winner: string | null;
}

export interface SeriesPrediction {
  /** Probability that team_a (home court: hosts Game 1) wins the series, recorded before Game 1. */
  team_a_win_probability: number;
  expected_games: number | null;
  generated_at: string;
}

export interface PostseasonSeries {
  series_id: string;
  conference: Conference | null;
  state: SeriesState;
  team_a: PostseasonTeam;
  team_b: PostseasonTeam;
  wins_a: number;
  wins_b: number;
  winner: string | null;
  first_game_tipoff: string | null;
  games: SeriesGame[];
  prediction: SeriesPrediction | null;
  /** True/false once the series is over and it had a prediction before Game 1; null otherwise. */
  prediction_correct: boolean | null;
}

export interface PostseasonRound {
  code: RoundCode;
  key: string;
  label: string;
  series: PostseasonSeries[];
}

export interface PredictionLogRow {
  series_id: string;
  team_a: string;
  team_b: string;
  team_a_win_probability: number;
  expected_games: number | null;
  generated_at: string;
  first_game_tipoff: string | null;
  model: string;
  model_inputs_generated_at: string | null;
}

export interface PostseasonDataset {
  schema_version: 1;
  sport: 'nba';
  season: number;
  season_label: string;
  generated_at: string;
  status: PostseasonStatus;
  regular_season_complete: boolean;
  play_in: { games: PlayInGame[] };
  rounds: PostseasonRound[];
  summary: {
    play_in_games: number;
    play_in_final: number;
    play_in_graded: number;
    play_in_correct: number;
    series_total: number;
    series_complete: number;
    series_graded: number;
    series_correct: number;
  };
  /** Append-only: every series prediction ever recorded this season, never recomputed. */
  prediction_log: PredictionLogRow[];
}
