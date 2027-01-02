/**
 * leader_methodology.json (NBA_analytics#258), built by
 * tools/build_leader_methodology.R from docs/research/leader_reliability_study_results.json
 * (#256) and the owner minimums in config.R (#254). Read by /players/leaders/methodology.
 */

export type LeaderStudyGroup = 'counting' | 'shooting' | 'rates' | 'rapm';
export type LeaderMinimumBucket = 'early' | 'middle' | 'late' | 'attempts' | 'possessions';

export interface LeaderStudySettings {
  seasons: number[];
  rapm_seasons: number[];
  seed: number;
  n_boot: number;
  grid_games: number[];
  grid_attempts: number[];
  grid_minutes: number[];
  rapm_bin_edges_per_side_per_half: number[];
  rapm_thresholds_per_side_per_half: number[];
  reference_bars: number[];
  min_players_per_point: number;
  rapm_lambda: number;
  rapm_rule_poss_per_side: number;
}

export interface LeaderDataAuditRow {
  season: number;
  player_box_source: string;
  regular_season_rows: number;
  did_not_play_rows: number;
  played_but_minutes_missing_rows: number;
  player_games_used: number;
  games: number;
  players: number;
  player_games_missing_any_box_stat: number;
  player_games_missing_team_context: number;
}

export interface LeaderSplitHalfPoint {
  n: number;
  n_players: number;
  n_missing: number;
  mean_realised_units: number | null;
  r: number | null;
  r_lo: number | null;
  r_hi: number | null;
  sb_sample: number;
  r_sb: number | null;
  r_sb_lo: number | null;
  r_sb_hi: number | null;
}

export interface LeaderRestOfSeasonPoint {
  n: number;
  n_players: number;
  n_missing: number;
  mean_realised_units: number | null;
  r: number | null;
  r_lo: number | null;
  r_hi: number | null;
}

export interface LeaderCrossing {
  bar: number;
  point: number | null;
  lo: number | null;
  hi: number | null;
  share_not_reached: number;
}

export interface LeaderStatStudy {
  label: string;
  group: 'counting' | 'shooting' | 'rates';
  unit: string;
  unit_label: string;
  split_half: LeaderSplitHalfPoint[];
  rest_of_season: LeaderRestOfSeasonPoint[];
  crossings: {
    split_half: LeaderCrossing[];
    spearman_brown: LeaderCrossing[];
    rest_of_season: LeaderCrossing[];
  };
}

export interface LeaderRapmPoint {
  measure: 'orapm' | 'drapm' | 'total_rapm';
  kind: 'bin' | 'threshold';
  lo: number;
  hi: number | null;
  n_players: number;
  r: number;
  r_lo: number;
  r_hi: number;
  r_sb: number;
  r_sb_lo: number;
  r_sb_hi: number;
}

export interface LeaderRapmStudy {
  available: boolean;
  seasons_fit: number[];
  seasons_failed: number[];
  audit: unknown[];
  player_seasons: number;
  bins: LeaderRapmPoint[];
  thresholds: LeaderRapmPoint[];
  at_current_rule: LeaderRapmPoint[];
  crossings: Record<
    'orapm' | 'drapm' | 'total_rapm',
    {
      split_half: LeaderCrossing[];
      spearman_brown: LeaderCrossing[];
    }
  >;
}

export interface LeaderMinimumReliability {
  split_half_n: number;
  split_half_r: number;
  split_half_lo: number;
  split_half_hi: number;
  split_half_n_players: number;
  spearman_brown_n: number | null;
  spearman_brown_r: number | null;
  spearman_brown_lo: number | null;
  spearman_brown_hi: number | null;
  spearman_brown_n_players: number | null;
  spearman_brown_null_reason: string | null;
  rest_of_season_r: number | null;
  rest_of_season_lo: number | null;
  rest_of_season_hi: number | null;
  rest_of_season_n_players: number | null;
  rest_of_season_null_reason: string | null;
}

export interface LeaderMethodologyMinimum {
  key: string;
  label: string;
  group: LeaderStudyGroup;
  bucket: LeaderMinimumBucket;
  unit: string;
  unit_label: string;
  constant: string;
  minimum_full_season: number;
  minimum_minutes_constant: string | null;
  minimum_minutes_full_season: number | null;
  noise_note: boolean;
  reliability: LeaderMinimumReliability;
}

export interface LeaderScalingExampleItem {
  key: string;
  label: string;
  unit_label: string;
  minimum_full_season: number;
  required: number;
}

export interface LeaderScalingExample {
  formula: string;
  team_games_played: number;
  base_games: number;
  examples: LeaderScalingExampleItem[];
}

export interface LeaderMethodologyPayload {
  schema_version: number;
  source_commit: string;
  source_sha256: string;
  study_run_date: string | null;
  published_at: string;
  issue: string;
  note: string;
  base_games: number;
  settings: LeaderStudySettings;
  data_audit: LeaderDataAuditRow[];
  player_seasons: number;
  runtime_minutes: number;
  scaling_example: LeaderScalingExample;
  minimums: LeaderMethodologyMinimum[];
  stats: Record<string, LeaderStatStudy>;
  rapm: LeaderRapmStudy;
  /** Defensive measures (front-office#335 RS-1); absent until that study is built in. */
  defensive?: DefensiveReliabilityStudy;
  /** Clutch and matchup measures (front-office#383); absent until that study is built in. */
  clutch?: ClutchReliabilityStudy;
}

/** One curve of the clutch and matchup study, as tools/clutch_reliability_study.R wrote it. */
export interface ClutchReliabilityStat {
  label: string;
  group: 'Clutch' | 'Defense';
  unit: string;
  unit_label: string;
  verdict: string;
  ranked_minimum: number | null;
  early_read_minimum: number | null;
  max_r: number | null;
  max_r_n: number | null;
  last_n: number | null;
  last_n_players: number | null;
  crossings: { split_half: LeaderCrossing[]; rest_of_season: LeaderCrossing[] };
}

/** One entry of docs/research/clutch_reliability_owner_decisions.json. */
export interface ClutchOwnerDecision {
  key: string;
  figure: string;
  date: string;
  study_status: 'ranked' | 'early_read';
  study_minimum: number;
  status: 'ranked' | 'early_read' | 'hidden';
  minimum: number | null;
  reason: string;
}

/** Built from docs/research/clutch_reliability_study_results.json by tools/build_leader_methodology.R. */
export interface ClutchReliabilityStudy {
  issue: string;
  run: string;
  run_date: string;
  n_boot: number;
  source_path: string;
  source_sha256: string;
  settings: { seasons: number[]; seed: number; min_players_per_point: number };
  halving_method: string;
  stats: Record<string, ClutchReliabilityStat>;
  /** What the site shows where the owner chose a stricter setting; `stats` keep the study's own verdicts. */
  owner_decisions: ClutchOwnerDecision[];
}

// ---------------------------------------------------------------------------
// Defensive measures (front-office#335 RS-1), built from
// docs/research/defensive_reliability_study_results.json by
// tools/build_leader_methodology.R. Same curve shape as LeaderStatStudy.
// Minimums here are RECOMMENDED, pending owner confirmation; no page uses them.
// ---------------------------------------------------------------------------

export type DefensiveGroup = 'deterrence_player' | 'contest_player' | 'deterrence_team' | 'contest_team' | 'rim_proxy';

export interface DefensiveStatStudy {
  label: string;
  group: DefensiveGroup;
  unit: string;
  unit_label: string;
  level: 'player' | 'team';
  family: 'deterrence' | 'contest' | 'rim_proxy';
  zone: string;
  status: 'measured';
  split_half: LeaderSplitHalfPoint[];
  rest_of_season: LeaderRestOfSeasonPoint[];
  crossings: {
    split_half: LeaderCrossing[];
    spearman_brown: LeaderCrossing[];
    rest_of_season: LeaderCrossing[];
  };
  recommended_minimum_early_read: number | null;
  recommended_minimum_ranked: number | null;
  recommended_minimum_status: string;
}

export interface DefensivePendingMeasure {
  key: string;
  label: string;
  family: string;
  level: string;
  zone: string | null;
  depends_on: string;
  status: 'pending';
}

export interface DefensiveNeverCrosses {
  key: string;
  label: string;
  bar: number;
  max_split_half_r: number | null;
  at_n: number | null;
  largest_n_reported: number | null;
  r_at_largest_n: number | null;
}

export interface DefensivePriorTestPoint {
  n: number;
  n_players: number;
  r_raw: number | null;
  r_raw_lo: number | null;
  r_raw_hi: number | null;
  r_with_start: number | null;
  r_with_start_lo: number | null;
  r_with_start_hi: number | null;
}

export interface DefensivePriorTest {
  key: string;
  label: string;
  shrinkage_k: number;
  prior_source: string;
  compared_with: string;
  curve: DefensivePriorTestPoint[];
  crossings_raw: LeaderCrossing[];
  crossings_with_start: LeaderCrossing[];
  reaches_0_5_with_start: boolean;
  reaches_0_7_with_start: boolean;
}

export interface DefensiveRecommendedTier {
  tier: 'early_read' | 'ranked';
  bar: number;
  recommended_minimum: number | null;
  interval_lo: number | null;
  interval_hi: number | null;
  share_of_resamples_not_reached: number | null;
  basis: string;
  status: string;
  note: string | null;
}

export interface DefensiveRecommendedMinimum {
  key: string;
  label: string;
  unit: string;
  unit_label: string;
  early_read: DefensiveRecommendedTier;
  ranked: DefensiveRecommendedTier;
}

export interface DefensiveReliabilityStudy {
  issue: string;
  extends: string;
  note: string;
  run: 'full' | 'reduced';
  run_date: string | null;
  n_boot: number;
  source_path: string;
  source_sha256: string;
  settings: {
    seasons: number[];
    seed: number;
    n_boot: number;
    grid_attempts_253: number[];
    grid_shots: number[];
    grid_minutes: number[];
    reference_bars: number[];
    min_players_per_point: number;
    zones: string[];
  };
  halving_method: string;
  zone_definitions: Record<string, string>;
  earlier_seasons_note: string;
  player_seasons: number;
  team_seasons: number;
  rim_player_seasons: number;
  data_audit: Record<string, unknown>[];
  rim_proxy_audit: Record<string, unknown>[];
  stats: Record<string, DefensiveStatStudy>;
  pending: DefensivePendingMeasure[];
  never_crosses: DefensiveNeverCrosses[];
  prior_test: DefensivePriorTest[];
  recommended_minimums: DefensiveRecommendedMinimum[];
  owner_decisions_needed: string[];
  runtime_minutes: number;
}
