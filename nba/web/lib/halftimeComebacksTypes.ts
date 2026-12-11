/**
 * halftime_comebacks.json (front-office#380), written by
 * tools/build_halftime_comebacks.R from the halftime comeback study
 * (tools/halftime_comeback_study.R). Read by the Halftime comebacks section of
 * /methodology. Static in data_manifest.json.
 */

export type HalftimeTier = 'ranked' | 'early_read' | 'hidden';
export type HalftimeState = 'trailing' | 'leading' | 'any';
export type HalftimeMeasureKey = 'wins_over_expected' | 'sh_margin_over_expected';

export interface HalftimeDeficitRow {
  deficit: string;
  games: number;
  comeback_wins: number;
  win_rate: number;
  expected_win_rate: number;
  second_half_margin: number;
  expected_second_half_margin: number;
}

export interface HalftimeCalibration {
  trailing_win_rate: number;
  expected_trailing_win_rate: number;
  slope: number;
  intercept: number;
}

export interface HalftimeModel {
  fit_seasons: string[];
  inputs: string[];
  why_earlier_seasons: string;
  calibration: {
    past: HalftimeCalibration;
    current: HalftimeCalibration;
    first_look_expected_trailing_win_rate: number;
  };
}

export interface HalftimeReliabilityPoint {
  n: number;
  team_seasons: number;
  r: number;
  r_lo: number | null;
  r_hi: number | null;
}

export interface HalftimeSeasonToSeason {
  pairs: number;
  r: number;
  r_lo: number;
  r_hi: number;
}

export interface HalftimeMeasure {
  state: HalftimeState;
  measure: HalftimeMeasureKey;
  label: string;
  tier: HalftimeTier;
  games_for_early_read: number | null;
  games_for_ranked: number | null;
  best_r_within_season: number;
  within_season: HalftimeReliabilityPoint[];
  two_seasons_pooled: HalftimeReliabilityPoint[];
  season_to_season: HalftimeSeasonToSeason | null;
}

export interface HalftimeComebacksPayload {
  generated_at: string;
  study_generated_at: string;
  study_source_commit: string;
  issue: string;
  season: string;
  through_date: string;
  games: { current: number; tied_at_half_current: number; fit: number };
  model: HalftimeModel;
  deficit_table: { current: HalftimeDeficitRow[]; past_seasons: HalftimeDeficitRow[] };
  reliability: { rule: string; method: string; measures: HalftimeMeasure[] };
  finding: { headline: string; points: string[] };
  teams: unknown[];
}
