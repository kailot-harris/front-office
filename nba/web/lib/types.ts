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
  /** Projected points + rebounds + assists per game, 1 dp (front-office#383). */
  proj_pra?: number;
  // ZS-1 percentile (1 dp) and z (2 dp) of the projected values within the league
  // and the row's position group (front-office#383); ranked, labelled projected.
  // null for a position group under 10. Block: projections_season_players.standard_scores.json.
  proj_pts_percentile_league?: number | null;
  proj_pts_z_league?: number | null;
  proj_pts_percentile_position?: number | null;
  proj_pts_z_position?: number | null;
  proj_reb_percentile_league?: number | null;
  proj_reb_z_league?: number | null;
  proj_reb_percentile_position?: number | null;
  proj_reb_z_position?: number | null;
  proj_ast_percentile_league?: number | null;
  proj_ast_z_league?: number | null;
  proj_ast_percentile_position?: number | null;
  proj_ast_z_position?: number | null;
  proj_pra_percentile_league?: number | null;
  proj_pra_z_league?: number | null;
  proj_pra_percentile_position?: number | null;
  proj_pra_z_position?: number | null;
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
  /** null when the bin has no games. */
  meanPredictedProb: number | null;
  /** null when the bin has no games. */
  empiricalWinRate: number | null;
}

export interface AccuracyDrift {
  season: string;
  games: number;
  accuracy: number;
  brierScore: number;
}

/**
 * One game behind a residual bucket, as published by accuracy_governance.R.
 * `gameId` is the ESPN event id the site addresses a game by, and is null for
 * an early-season row logged before that id was recorded.
 */
export interface ResidualGame {
  gameId: string | null;
  date: string;
  homeTeam: string;
  awayTeam: string;
  predictedHomeWinProb: number;
  actualWinner: string;
  residual: number;
}

export interface ResidualBucket {
  bucket: string;
  count: number;
  label: string;
  /**
   * The largest misses in this bucket, at most RESIDUAL_TOP_GAMES of `count`.
   * Absent in a diagnostics file published before the field existed.
   */
  topGames?: ResidualGame[];
}

export interface ClassificationRow {
  label: string;
  games: number;
  correct: number;
  accuracy: number | null;
  smallSample: boolean;
}

export interface ClassificationReport {
  games: number;
  excluded: number;
  matrix: {
    tp: number;
    fp: number;
    fn: number;
    tn: number;
  };
  metrics: {
    accuracy: number | null;
    precision: number | null;
    recall: number | null;
    specificity: number | null;
    f1: number | null;
    precisionAwayForecast: number | null;
  };
  breakdowns: {
    confidence: ClassificationRow[];
    side: ClassificationRow[];
    team: ClassificationRow[];
    period: ClassificationRow[];
  };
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
  calibration: CalibrationBin[];
  accuracyDrift: AccuracyDrift[];
  residualDistribution: ResidualBucket[];
  classification?: ClassificationReport;
}

export interface DiagnosticsRowCounts {
  resolvedTotal: number;
  genuinePregame: number;
  seededHindsight: number;
}

export interface DiagnosticsCadenceSummary {
  games: number;
  overallAccuracy: number;
  brierScore: number;
  logLoss: number;
}

export interface DiagnosticsCadenceSplit {
  cutoverDate: string;
  weekly: DiagnosticsCadenceSummary | null;
  gameDay: DiagnosticsCadenceSummary | null;
}

export interface ModelDiagnostics {
  generated_at?: string;
  brierSkillScore?: number;
  weightedCalibError?: number;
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
  classification?: ClassificationReport;
  /** Explicit duplicate of the flat headline fields above, named for clarity. */
  genuineForecast?: DiagnosticsBlock;
  /** Weekly-vs-game-day genuine-forecast cadence split (#515 Q4); null while 0 post-cutover game-day rows exist. */
  cadenceSplit?: DiagnosticsCadenceSplit | null;
  /** Hindsight-seeded rows (seed_prediction_log()), reported separately and never pooled into the figures above. */
  historicalBacktest?: DiagnosticsBlock | null;
  rowCounts?: DiagnosticsRowCounts;
}

export interface AccuracyInterval {
  low: number;
  high: number;
}

export type VariantProvenance = 'production' | 'research_backtest' | 'component_signal';

export interface VariantComparisonEntry {
  id: string;
  name: string;
  family: string | null;
  provenance: VariantProvenance;
  classification: ClassificationReport | null;
  accuracyInterval: AccuracyInterval | null;
}

export interface VariantPopulation {
  id: string;
  label: string;
  games: number;
  note: string | null;
  variants: VariantComparisonEntry[];
}

/** variant_comparison.json (Plan C): every variant graded on the production row's games. */
export interface VariantComparison {
  generated_at?: string;
  populations: VariantPopulation[];
  generatedAt: string;
  sources: string[];
}

export interface ActualTeamRecord {
  wins: number;
  losses: number;
  pointsFor: number;
  pointsAgainst: number;
}

// ----------------------------------------------------------------------------
// Rotation analysis (NBA_analytics#295). Files under public/data/rotations/;
// zod schemas in tests/contracts/schemas.ts, contract in docs/rotations_contract.md.
// ----------------------------------------------------------------------------

/** The 11 stats a rotation card can be about. */
export type RotationStatKey =
  | 'net_rating'
  | 'off_rating'
  | 'def_rating'
  | 'ast_rate'
  | 'ts_pct'
  | 'shot_mix'
  | 'tov_rate'
  | 'oreb_rate'
  | 'dreb_rate'
  | 'usage'
  | 'opp_efg_pct';

export interface RotationPlayer {
  player_id: string;
  player_name: string;
  position: string | null;
}

/** One game in a stint file; points are final, from this team's side. */
export interface RotationGame {
  game_id: string;
  game_date: string;
  opponent: string;
  is_home: boolean;
  /** 4 plus the number of overtimes. Game length in minutes = 48 + 5 * (periods - 4). */
  periods: number;
  team_points: number;
  opponent_points: number;
}

/** One player's own event counts during one stint. Zones: rim, mid (other twos), three. */
export interface RotationStintPlayerCounts {
  player_id: string;
  fga_rim: number;
  fgm_rim: number;
  fga_mid: number;
  fgm_mid: number;
  fga_three: number;
  fgm_three: number;
  fta: number;
  ftm: number;
  ast: number;
  tov: number;
  oreb: number;
  dreb: number;
}

export interface RotationOpponentShooting {
  fga: number;
  fgm: number;
  fg3a: number;
  fg3m: number;
  fta: number;
  ftm: number;
}

export interface RotationStint {
  stint_id: string;
  game_id: string;
  game_date: string;
  period: number;
  /** Elapsed game seconds since the opening tip. */
  start_clock: number;
  end_clock: number;
  minutes: number;
  possessions: number;
  team_points: number;
  opponent_points: number;
  /** team_points - opponent_points from this team's side (home margin flipped for away games). */
  team_margin: number;
  opponent: string;
  /** The team's five player ids, in the same order as player_counts. */
  lineup: string[];
  player_counts: RotationStintPlayerCounts[];
  oreb_chances: number;
  dreb_chances: number;
  opponent_shooting: RotationOpponentShooting;
}

/** rotations/<team>_stints_<season>.json */
export interface RotationStintsFile {
  team: string;
  season: string;
  generated_at: string;
  players: RotationPlayer[];
  games: RotationGame[];
  stints: RotationStint[];
}

/** The explorer split a card opens; it reproduces the card's `raw` value. */
export interface RotationExplorerLink {
  season: string;
  on: string[];
  off: string[];
}

/**
 * Category of a stat (NBA_analytics#317). Impact stats have a better direction
 * and are the only stats tested and carded; Style stats only describe how the
 * team plays and stay in the explorer.
 */
export type RotationStatCategory = 'impact' | 'style';

/** A pair x Impact-stat finding that passed both bars (cards[] and also_passed[]). */
export interface RotationCard {
  /** 1..n over the cards; also_passed ranks continue after the last card. */
  rank: number;
  player_a_id: string;
  player_a_name: string;
  player_b_id: string;
  player_b_name: string;
  stat: RotationStatKey;
  adjusted: number;
  raw: number;
  interval_low: number;
  interval_high: number;
  minutes: number;
  possessions: number;
  passed_fdr: boolean;
  explorer: RotationExplorerLink;
}

export interface RotationNearQualifying {
  player_a_id: string;
  player_a_name: string;
  player_b_id: string;
  player_b_name: string;
  stat: RotationStatKey;
  minutes: number;
  minutes_needed: number;
}

export type RotationFloors = Record<RotationStatKey, number>;

/** rotations/<team>_cards.json */
export interface RotationCardsFile {
  team: string;
  season: string;
  generated_at: string;
  fdr_q: number;
  bootstrap_n: number;
  floors: RotationFloors;
  cards: RotationCard[];
  also_passed: RotationCard[];
  near_qualifying: RotationNearQualifying[];
  /** Why there are no cards; null whenever cards is non-empty. */
  unavailable_reason: string | null;
}

/**
 * One tested pairing in rotations/<team>_estimates.json (ranked-estimates
 * spec, #294): every pair x stat at or above the option's minutes.
 */
export interface RotationEstimate {
  player_a_id: string;
  player_a_name: string;
  player_b_id: string;
  player_b_name: string;
  stat: RotationStatKey;
  stat_category: RotationStatCategory;
  raw: number;
  /** Shrunk (ridge) pair effect; the ranking key. */
  adjusted: number;
  /** Bootstrap 2.5% / 97.5% percentiles. */
  interval_low: number;
  interval_high: number;
  se: number;
  p_value: number;
  /** BH-adjusted p across the option's Impact rows; null for Style rows. */
  p_adjusted: number | null;
  minutes: number;
  possessions: number;
  /** The interval excludes zero. */
  clear_of_zero: boolean;
  /** Passes today's card rule: p_adjusted <= fdr_q and clear_of_zero. */
  strong: boolean;
}

export interface RotationEstimatesOption {
  min_minutes: number;
  /** Impact tests corrected together for this option. */
  tests: number;
  /** Tested rows left out (estimate outside its interval or no raw figure). */
  dropped: number;
  clear_of_zero: number;
  strong: number;
  estimates: RotationEstimate[];
}

/** rotations/<team>_estimates.json */
export interface RotationEstimatesFile {
  team: string;
  season: string;
  generated_at: string;
  fdr_q: number;
  fdr_method: string;
  bootstrap_n: number;
  minutes_options: number[];
  minutes_default: number;
  options: RotationEstimatesOption[];
}

export interface RotationMapPlayer {
  player_id: string;
  player_name: string;
  /** Season on-court share for game minutes 1..48 (index 0 = minute 1). */
  share: number[];
  /** Share of the team's overtime minutes on court; null when the team played no overtime. */
  ot_share: number | null;
}

export interface RotationMapGamePlayer {
  player_id: string;
  /** Fraction of each game minute on court, one entry per game minute. */
  on_court: number[];
}

export interface RotationMapGame {
  game_id: string;
  game_date: string;
  opponent: string;
  is_home: boolean;
  periods: number;
  /** This team's score margin at the end of each game minute. */
  margin: number[];
  players: RotationMapGamePlayer[];
}

/** rotations/<team>_map.json */
export interface RotationMapFile {
  team: string;
  season: string;
  generated_at: string;
  players: RotationMapPlayer[];
  games: RotationMapGame[];
}

export interface RotationIndexTeam {
  team: string;
  pilot_active: boolean;
}

/** rotations/index.json */
export interface RotationIndex {
  generated_at: string;
  current_season: string;
  seasons: string[];
  teams: RotationIndexTeam[];
}

/**
 * One qualifying (clear_of_zero) pairing in rotations/league_estimates.json
 * (League summary grid, NBA_analytics#294).
 */
export interface RotationLeagueEstimateRow {
  team: string;
  player_a_id: string;
  player_a_name: string;
  player_b_id: string;
  player_b_name: string;
  stat: RotationStatKey;
  stat_category: RotationStatCategory;
  raw: number;
  adjusted: number;
  interval_low: number;
  interval_high: number;
  se: number;
  p_value: number;
  p_adjusted: number | null;
  clear_of_zero: boolean;
  strong: boolean;
  minutes: number;
  possessions: number;
}

export interface RotationLeagueStatBucket {
  total_clear: number;
  rows: RotationLeagueEstimateRow[];
}

export interface RotationLeagueEstimatesOption {
  min_minutes: number;
  stats: Record<RotationStatKey, RotationLeagueStatBucket>;
}

/** rotations/league_estimates.json */
export interface RotationLeagueEstimatesFile {
  generated_at: string;
  season: string;
  top_n: number;
  minutes_options: number[];
  minutes_default: number;
  missing_teams: string[];
  options: RotationLeagueEstimatesOption[];
}

/** One stat in a ZS-1 `standard_scores` block (convention 3.6, front-office#383). */
export interface StandardScoreStat {
  z_type: 'plain' | 'log' | 'sqrt' | 'logit' | 'normal_score';
  lower_is_better: boolean;
  peer_groups: { league?: number; position?: Record<string, number> };
  sample_unit: string;
  sample_minimum: number | null;
  split_half_agreement: number | null;
  status: 'ranked' | 'early_read' | 'hidden' | 'pending_335';
  basis?: 'observed' | 'projection';
}

/** ZS-1 `standard_scores` metadata block (convention 3.6, front-office#383). */
export interface StandardScoresBlock {
  convention_version: 1;
  season: string;
  outlier_abs_z: number;
  stats: Record<string, StandardScoreStat>;
}
