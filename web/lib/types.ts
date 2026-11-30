/**
 * Variant fields are null when that variant's input was missing for the team (or
 * for the whole run); `variant_<name>_unavailable_reason` says why, and the team's
 * ensemble leaves the variant out with the remaining weights renormalised (#283).
 */
export interface TeamProjection {
  rank: number;
  team_id: number;
  team: string;
  team_name: string;
  conference: 'East' | 'West';
  division: string;
  proj_wins: number;
  proj_losses: number;
  win_pct: number;
  ensemble_mean_wins: number;
  ensemble_median_wins: number;
  ensemble_sd_wins: number;
  ensemble_p10: number;
  ensemble_p25: number;
  ensemble_p50: number;
  ensemble_p75: number;
  ensemble_p90: number;
  ensemble_playoff_prob: number;
  ensemble_title_prob: number;
  variant_bottom_up_mean_wins: number | null;
  variant_bottom_up_median_wins: number | null;
  variant_bottom_up_sd_wins: number | null;
  variant_bottom_up_p10: number | null;
  variant_bottom_up_p25: number | null;
  variant_bottom_up_p50: number | null;
  variant_bottom_up_p75: number | null;
  variant_bottom_up_p90: number | null;
  variant_bottom_up_playoff_prob: number | null;
  variant_bottom_up_title_prob: number | null;
  /** Why this variant has no value for this team (null when it does). Issue #283. */
  variant_bottom_up_unavailable_reason: string | null;
  variant_rapm_mean_wins: number | null;
  variant_rapm_median_wins: number | null;
  variant_rapm_sd_wins: number | null;
  variant_rapm_p10: number | null;
  variant_rapm_p25: number | null;
  variant_rapm_p50: number | null;
  variant_rapm_p75: number | null;
  variant_rapm_p90: number | null;
  variant_rapm_playoff_prob: number | null;
  variant_rapm_title_prob: number | null;
  /** Why this variant has no value for this team (null when it does). Issue #283. */
  variant_rapm_unavailable_reason: string | null;
  variant_shot_fatigue_mean_wins: number | null;
  variant_shot_fatigue_median_wins: number | null;
  variant_shot_fatigue_sd_wins: number | null;
  variant_shot_fatigue_p10: number | null;
  variant_shot_fatigue_p25: number | null;
  variant_shot_fatigue_p50: number | null;
  variant_shot_fatigue_p75: number | null;
  variant_shot_fatigue_p90: number | null;
  variant_shot_fatigue_playoff_prob: number | null;
  variant_shot_fatigue_title_prob: number | null;
  /** Why this variant has no value for this team (null when it does). Issue #283. */
  variant_shot_fatigue_unavailable_reason: string | null;
  variant_embeddings_mean_wins: number | null;
  variant_embeddings_median_wins: number | null;
  variant_embeddings_sd_wins: number | null;
  variant_embeddings_p10: number | null;
  variant_embeddings_p25: number | null;
  variant_embeddings_p50: number | null;
  variant_embeddings_p75: number | null;
  variant_embeddings_p90: number | null;
  variant_embeddings_playoff_prob: number | null;
  variant_embeddings_title_prob: number | null;
  /** Why this variant has no value for this team (null when it does). Issue #283. */
  variant_embeddings_unavailable_reason: string | null;
}

export interface PlayerProjection {
  /** ESPN athlete id from the roster cache; null when the player is not matched there (#283). */
  player_id: string | null;
  player_name: string;
  team: string;
  /** Roster position (G/F/C); null when the player is not matched to the roster cache (#283). */
  position: string | null;
  proj_games: number;
  proj_mpg: number;
  proj_min_total: number;
  proj_pts: number;
  proj_reb: number;
  proj_ast: number;
  proj_pts_total: number;
  proj_reb_total: number;
  proj_ast_total: number;
  pts_p10: number;
  pts_p25: number;
  pts_p50: number;
  pts_p75: number;
  pts_p90: number;
  reb_p10: number;
  reb_p25: number;
  reb_p50: number;
  reb_p75: number;
  reb_p90: number;
  ast_p10: number;
  ast_p25: number;
  ast_p50: number;
  ast_p75: number;
  ast_p90: number;
  games_p10: number;
  games_p25: number;
  games_p50: number;
  games_p75: number;
  games_p90: number;
  games_sd: number;
  pts_sd: number;
  reb_sd: number;
  ast_sd: number;
  pts_zscore: number;
  reb_zscore: number;
  ast_zscore: number;
  pra_zscore: number;
  is_outlier: boolean;
}

/**
 * A variant's inputs are not always observed in the season being projected. RAPM, for
 * instance, is fit on the last COMPLETED season because hoopR publishes no possession
 * table for a season in progress. `source_season_label` is the span those inputs came
 * from, e.g. '2025-2026', or '2025-2026 + 2026-2027' where an engine pools two seasons.
 * Undefined/null means the artifact carries no season stamp — show nothing rather than
 * assume it matches `ModelMetadata.season`.
 */
export type SourceSeasonLabel = string | null;

export interface VariantMetadata {
  name: string;
  /** Run-level ensemble weight actually used (0 when the variant did not run). */
  weight: number;
  description: string;
  source_season_label?: SourceSeasonLabel;
  /** Schema 1.3 (#283): whether the variant ran for at least one team. */
  available?: boolean;
  teams_available?: number;
  /** Teams the variant has no value for (absent when it covers all 30). */
  teams_unavailable?: string[];
  /** Why the variant is missing for some or all teams (absent when it is not). */
  unavailable_reason?: string;
  /** Provenance of the input: 'real', 'unstamped', 'synthetic', 'missing' or a file name. */
  input_provenance?: string;
  /** Shot-quality variant only: the xFG method its input was built with. */
  xfg_method?: string;
  /** Shot-quality variant only: location bins that used the hand-written prior curve. */
  xfg_prior_bins?: number;
}

/** A team whose ensemble used a different set of variants than the run (#283). */
export interface EnsembleTeamOverride {
  weights: Record<string, number>;
  left_out: Record<string, string>;
}

export interface PlayersUnavailable {
  team: string;
  reason: string;
}

export interface ModelMetadata {
  /** '1.2' added season_label and full-year per-variant source_season_label; '1.3' variant availability (#283). */
  schema_version: string;
  pipeline_stage: string;
  generated_at: string;
  /** The season being PROJECTED, not the season the inputs were observed in. */
  season: number;
  /** Full-year display label for the projected season, e.g. '2026-2027'. */
  season_label?: string;
  n_simulations: number;
  margin_sigma: number;
  home_court_advantage: number;
  total_schedule_games: number;
  /** Regular-season games already played and locked into every simulated season. */
  completed_games?: number;
  /** REAL_SCHEDULE, or SYNTHETIC_BALANCED when the real schedule cache is missing. */
  schedule_source?: 'REAL_SCHEDULE' | 'SYNTHETIC_BALANCED';
  teams_count: number;
  players_count: number;
  /** Projected players not matched to the roster cache (their position/player_id are null). */
  players_unmatched_roster?: number;
  /** Teams with no real rotation, so no player projections, and why. */
  players_unavailable?: PlayersUnavailable[];
  models: {
    ensemble: {
      name: string;
      weights: Record<string, number>;
      description: string;
      team_overrides?: Record<string, EnsembleTeamOverride>;
    };
    variant_bottom_up: VariantMetadata;
    variant_rapm: VariantMetadata;
    variant_shot_fatigue: VariantMetadata;
    variant_embeddings: VariantMetadata;
  };
}

export interface CalibrationBin {
  bin: string;
  midpoint: number;
  count: number;
  meanPredictedProb: number;
  empiricalWinRate: number;
}

export interface AccuracyDrift {
  season: string;
  games: number;
  accuracy: number;
  brierScore: number;
}

export interface ResidualBucket {
  bucket: string;
  count: number;
  label: string;
}

/**
 * One population's worth of calibration/accuracy figures - either the
 * genuine pre-game forecasts or the hindsight-seeded historical backtest.
 * See accuracy_governance.R's `.diag_block()`.
 */
export interface DiagnosticsBlock {
  totalGames: number;
  overallAccuracy: number;
  brierScore: number;
  brierSkillScore?: number;
  logLoss: number;
  homeWinRate: number;
  weightedCalibError?: number;
  calibrationStatus?: string;
  calibration: CalibrationBin[];
  accuracyDrift: AccuracyDrift[];
  residualDistribution: ResidualBucket[];
}

export interface DiagnosticsRowCounts {
  resolvedTotal: number;
  genuinePregame: number;
  seededHindsight: number;
}

export interface ModelDiagnostics {
  generated_at?: string;
  brierSkillScore?: number;
  weightedCalibError?: number;
  calibrationStatus?: string;
  // NOTE: these flat fields reflect GENUINE pre-game forecasts only
  // (log_source == "LOGGED_PREGAME" in prediction_accuracy_logger.R), not
  // every RESOLVED row in the log. See accuracy_governance.R - before this
  // fix these numbers pooled in ~2,656 hindsight-seeded backtest rows
  // alongside the genuine forecasts.
  totalResolvedGames: number;
  overallAccuracy: number;
  brierScore: number;
  logLoss: number;
  homeWinRate: number;
  calibration: CalibrationBin[];
  accuracyDrift: AccuracyDrift[];
  residualDistribution: ResidualBucket[];
  /** Explicit duplicate of the flat headline fields above, named for clarity. */
  genuineForecast?: DiagnosticsBlock;
  /** Hindsight-seeded rows (seed_prediction_log()), reported separately and never pooled into the figures above. */
  historicalBacktest?: DiagnosticsBlock | null;
  rowCounts?: DiagnosticsRowCounts;
}

export interface ActualTeamRecord {
  wins: number;
  losses: number;
  pointsFor: number;
  pointsAgainst: number;
}
