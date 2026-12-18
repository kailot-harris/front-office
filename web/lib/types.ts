export interface TeamProjection {
  rank: number;
  team_id: number;
  team: string;
  team_name: string;
  full_name: string;
  conference: 'AL' | 'NL';
  league: 'AL' | 'NL';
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
  variant_bottom_up_mean_wins: number;
  variant_bottom_up_median_wins: number;
  variant_bottom_up_sd_wins: number;
  variant_bottom_up_p10: number;
  variant_bottom_up_p25: number;
  variant_bottom_up_p50: number;
  variant_bottom_up_p75: number;
  variant_bottom_up_p90: number;
  variant_bottom_up_playoff_prob: number;
  variant_bottom_up_title_prob: number;
  variant_rapm_mean_wins: number;
  variant_rapm_median_wins: number;
  variant_rapm_sd_wins: number;
  variant_rapm_p10: number;
  variant_rapm_p25: number;
  variant_rapm_p50: number;
  variant_rapm_p75: number;
  variant_rapm_p90: number;
  variant_rapm_playoff_prob: number;
  variant_rapm_title_prob: number;
  variant_shot_fatigue_mean_wins: number;
  variant_shot_fatigue_median_wins: number;
  variant_shot_fatigue_sd_wins: number;
  variant_shot_fatigue_p10: number;
  variant_shot_fatigue_p25: number;
  variant_shot_fatigue_p50: number;
  variant_shot_fatigue_p75: number;
  variant_shot_fatigue_p90: number;
  variant_shot_fatigue_playoff_prob: number;
  variant_shot_fatigue_title_prob: number;
  variant_embeddings_mean_wins: number;
  variant_embeddings_median_wins: number;
  variant_embeddings_sd_wins: number;
  variant_embeddings_p10: number;
  variant_embeddings_p25: number;
  variant_embeddings_p50: number;
  variant_embeddings_p75: number;
  variant_embeddings_p90: number;
  variant_embeddings_playoff_prob: number;
  variant_embeddings_title_prob: number;
  elo_rating: number;
  team_rgs: number;
  run_differential: number;
  pythag_win_pct: number;
  luck_wins: number;
  team_woba_pooled: number;
  team_xfip_pooled: number;
  net_talent_score: number;
  bullpen_fatigue: number;
  bullpen_grade: string;
  make_ds_prob: number;
  make_lcs_prob: number;
  win_pennant_prob: number;
  team_rgs_percentile_league?: number | null;
  team_rgs_z_league?: number | null;
  team_woba_pooled_percentile_league?: number | null;
  team_woba_pooled_z_league?: number | null;
  team_xfip_pooled_percentile_league?: number | null;
  team_xfip_pooled_z_league?: number | null;
  run_differential_percentile_league?: number | null;
  run_differential_z_league?: number | null;
  luck_wins_percentile_league?: number | null;
  luck_wins_z_league?: number | null;
}

export interface PlayerProjection {
  player_id: string;
  mlbam_id: string;
  player_name: string;
  team: string;
  player_type: 'Batter' | 'Pitcher';
  position: 'B' | 'SP' | 'RP';
  age: number;
  observed_workload: number;
  proj_workload: number;
  park_factor: number;
  stat1_label: string;
  stat1_raw: number;
  stat1_pooled: number;
  stat1_p10: number;
  stat1_p25: number;
  stat1_p50: number;
  stat1_p75: number;
  stat1_p90: number;
  stat1_sd: number;
  stat1_shrinkage: number;
  stat2_label: string;
  stat2_raw: number;
  stat2_pooled: number;
  stat3_label: string;
  stat3_val: number;
  k_pct_pooled: number;
  bb_pct_pooled: number;
  count1_label: string;
  count1_val: number;
  count1_p10: number;
  count1_p25: number;
  count1_p50: number;
  count1_p75: number;
  count1_p90: number;
  count2_label: string;
  count2_val: number;
  count3_label: string;
  count3_val: number;
  primary_zscore: number;
  secondary_zscore: number;
  counting_zscore: number;
  composite_zscore: number;
  is_outlier: boolean;
  // ZS-1 percentiles and z-scores (front-office#385). Leader-card peer group
  // (IF / OF / C_DH, SP / RP); null when the player is not in the leader cards.
  position_group?: 'IF' | 'OF' | 'C_DH' | 'SP' | 'RP' | null;
  // Each projected stat under its own name (a copy of the stat1_ / count1_ ...
  // column it comes from), then its percentile and z within the league and the
  // position group (null for a position group under 10). A row carries only its
  // own player type's keys. Block: projections_season_players.standard_scores.json.
  proj_woba?: number | null;
  proj_woba_percentile_league?: number | null;
  proj_woba_z_league?: number | null;
  proj_woba_percentile_position?: number | null;
  proj_woba_z_position?: number | null;
  proj_iso?: number | null;
  proj_iso_percentile_league?: number | null;
  proj_iso_z_league?: number | null;
  proj_iso_percentile_position?: number | null;
  proj_iso_z_position?: number | null;
  proj_obp?: number | null;
  proj_obp_percentile_league?: number | null;
  proj_obp_z_league?: number | null;
  proj_obp_percentile_position?: number | null;
  proj_obp_z_position?: number | null;
  proj_hr?: number | null;
  proj_hr_percentile_league?: number | null;
  proj_hr_z_league?: number | null;
  proj_hr_percentile_position?: number | null;
  proj_hr_z_position?: number | null;
  proj_bb?: number | null;
  proj_bb_percentile_league?: number | null;
  proj_bb_z_league?: number | null;
  proj_bb_percentile_position?: number | null;
  proj_bb_z_position?: number | null;
  proj_so?: number | null;
  proj_so_percentile_league?: number | null;
  proj_so_z_league?: number | null;
  proj_so_percentile_position?: number | null;
  proj_so_z_position?: number | null;
  proj_k_pct?: number | null;
  proj_k_pct_percentile_league?: number | null;
  proj_k_pct_z_league?: number | null;
  proj_k_pct_percentile_position?: number | null;
  proj_k_pct_z_position?: number | null;
  proj_bb_pct?: number | null;
  proj_bb_pct_percentile_league?: number | null;
  proj_bb_pct_z_league?: number | null;
  proj_bb_pct_percentile_position?: number | null;
  proj_bb_pct_z_position?: number | null;
  proj_xfip?: number | null;
  proj_xfip_percentile_league?: number | null;
  proj_xfip_z_league?: number | null;
  proj_xfip_percentile_position?: number | null;
  proj_xfip_z_position?: number | null;
  proj_era?: number | null;
  proj_era_percentile_league?: number | null;
  proj_era_z_league?: number | null;
  proj_era_percentile_position?: number | null;
  proj_era_z_position?: number | null;
  proj_rgs?: number | null;
  proj_rgs_percentile_league?: number | null;
  proj_rgs_z_league?: number | null;
  proj_rgs_percentile_position?: number | null;
  proj_rgs_z_position?: number | null;
  proj_pitcher_so?: number | null;
  proj_pitcher_so_percentile_league?: number | null;
  proj_pitcher_so_z_league?: number | null;
  proj_pitcher_so_percentile_position?: number | null;
  proj_pitcher_so_z_position?: number | null;
  proj_pitcher_bb?: number | null;
  proj_pitcher_bb_percentile_league?: number | null;
  proj_pitcher_bb_z_league?: number | null;
  proj_pitcher_bb_percentile_position?: number | null;
  proj_pitcher_bb_z_position?: number | null;
  proj_k_per_9?: number | null;
  proj_k_per_9_percentile_league?: number | null;
  proj_k_per_9_z_league?: number | null;
  proj_k_per_9_percentile_position?: number | null;
  proj_k_per_9_z_position?: number | null;
  proj_pitcher_k_pct?: number | null;
  proj_pitcher_k_pct_percentile_league?: number | null;
  proj_pitcher_k_pct_z_league?: number | null;
  proj_pitcher_k_pct_percentile_position?: number | null;
  proj_pitcher_k_pct_z_position?: number | null;
  proj_pitcher_bb_pct?: number | null;
  proj_pitcher_bb_pct_percentile_league?: number | null;
  proj_pitcher_bb_pct_z_league?: number | null;
  proj_pitcher_bb_pct_percentile_position?: number | null;
  proj_pitcher_bb_pct_z_position?: number | null;
}

export interface ModelMetadata {
  schema_version: string;
  pipeline_stage: string;
  generated_at: string;
  season: number;
  n_simulations: number;
  postseason_sims: number;
  margin_sigma: number;
  home_court_advantage: number;
  pythag_exponent: number;
  total_schedule_games: number;
  teams_count: number;
  players_count: number;
  batters_count: number;
  pitchers_count: number;
  models: {
    ensemble: {
      name: string;
      weights: Record<string, number>;
      description: string;
    };
    variant_bottom_up: {
      name: string;
      weight: number;
      description: string;
    };
    variant_rapm: {
      name: string;
      weight: number;
      description: string;
    };
    variant_shot_fatigue: {
      name: string;
      weight: number;
      description: string;
    };
    variant_embeddings: {
      name: string;
      weight: number;
      description: string;
    };
  };
}

export interface CalibrationBin {
  bin: string;
  midpoint: number;
  count: number;
  meanPredictedProb: number | null;
  empiricalWinRate: number | null;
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

export type VariantProvenance = 'production' | 'research_backtest' | 'component_signal';

export interface AccuracyInterval {
  low: number;
  high: number;
}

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

export interface ModelDiagnostics {
  generated_at: string;
  totalResolvedGames: number;
  overallAccuracy: number | null;
  brierScore: number | null;
  brierSkillScore: number | null;
  logLoss: number | null;
  homeWinRate: number | null;
  weightedCalibError: number | null;
  calibration: CalibrationBin[];
  accuracyDrift: AccuracyDrift[];
  residualDistribution: ResidualBucket[];
  classification?: ClassificationReport;
}

export interface PostseasonBracketTeam {
  team_id: number;
  team_name: string;
  full_name?: string;
  team: string;
  league: 'AL' | 'NL';
  division: string;
  seed: number;
  wins: number;
  elo_rating: number;
  make_ds: number;
  make_lcs: number;
  win_pennant: number;
  win_ws: number;
  pct_ds: number;
  pct_lcs: number;
  pct_pennant: number;
  pct_ws: number;
}

export interface BullpenStatusRow {
  rank: number;
  team_id: number;
  team: string;
  team_name: string;
  full_name: string;
  league: 'AL' | 'NL';
  division: string;
  proj_wins: number;
  elo_rating: number;
  active_relievers: number;
  relievers_fatigued: number;
  relievers_exhausted: number;
  avg_bullpen_fatigue: number;
  max_reliever_fatigue: number;
  b2b_relievers_count: number;
  bullpen_vulnerability: number;
  vulnerability_grade: string;
}

export interface PostseasonOpsData {
  generated_at: string;
  season: number;
  n_sims: number;
  bracket: PostseasonBracketTeam[];
  bullpen_status: BullpenStatusRow[];
}

export interface WorldSeriesGame {
  game_number: number;
  game_pk: number;
  game_date: string;
  venue_name: string;
  status_detail: string;
  is_completed: boolean;
  home_team: string;
  home_team_name: string;
  home_score: number | null;
  away_team: string;
  away_team_name: string;
  away_score: number | null;
  home_win_prob: number;
  winner: string | null;
}

export interface WorldSeriesSide {
  team: string;
  team_name: string;
  wins: number;
}

export interface WorldSeriesData {
  season: number;
  title: string;
  format: string;
  start_date: string;
  end_date: string;
  status: 'scheduled' | 'in_progress' | 'complete';
  games_played: number;
  games_scheduled: number;
  champion: string | null;
  home_field: WorldSeriesSide;
  challenger: WorldSeriesSide;
  games: WorldSeriesGame[];
}

// ----------------------------------------------------------------------------
// Statcast 4-Tier Spatial Analytics Interfaces
// ----------------------------------------------------------------------------
export interface BattedBallPoint {
  batter_id: string;
  batter_name: string;
  team: string;
  stand: 'L' | 'R';
  hc_x: number;
  hc_y: number;
  d_x: number;
  d_y: number;
  dist: number;
  bearing: number;
  exit_velocity: number;
  launch_angle: number;
  event: string;
  hit_type: 'Single' | 'Double' | 'Triple' | 'Home Run' | 'Out';
  parks_hr_count: number;
  parks_hr_pct: number;
}

export interface ParkDimension {
  team: string;
  park: string;
  lf: number;
  lcf: number;
  cf: number;
  rcf: number;
  rf: number;
  wall_lf: number;
  wall_cf: number;
  wall_rf: number;
}

export interface ZoneCell {
  zone_index: number;
  row: number;
  col: number;
  label: string;
  x_min: number;
  x_max: number;
  z_min: number;
  z_max: number;
  pitch_count: number;
  pct_of_zone: number;
  swing_rate: number;
  whiff_rate: number;
  called_strike_rate: number;
}

export interface CatcherFramingSummary {
  total_shadow_taken: number;
  called_strikes: number;
  called_balls: number;
  shadow_strike_rate: number;
  league_baseline_rate: number;
}

export interface PitchTypeMovement {
  pitch_type: string;
  count: number;
  name: string;
  velocity: number;
  hb: number;
  ivb: number;
  hb_sd: number;
  ivb_sd: number;
  release_x: number;
  release_z: number;
  release_ext: number;
  whiff_pct: number;
}

export interface PitcherArsenal {
  pitcher_id: number;
  pitcher_name: string;
  team: string;
  hand: 'L' | 'R';
  total_pitches: number;
  avg_release_x: number;
  avg_release_z: number;
  pitches: {
    pitch_type: string;
    count: number;
    name: string;
    velo: number;
    hb: number;
    ivb: number;
    whiff_rate: number;
  }[];
}

export interface DirectionalBabipRow {
  stand: 'L' | 'R';
  spray_dir: 'Pull' | 'Center' | 'Oppo';
  batted_balls: number;
  hits: number;
  babip: number;
  avg_ev: number;
  avg_dist: number;
}

export interface InfieldSector {
  sector: string;
  angle_range: string;
  balls: number;
}

export interface StatcastSpatialData {
  generated_at: string;
  sample_pitches_analyzed: number;
  sample_batted_balls: number;
  tier1_spray: {
    batted_balls: BattedBallPoint[];
    hr_hitters: {
      batter_id: string;
      batter_name: string;
      team: string;
      stand: string;
      total_balls: number;
      actual_hrs: number;
      expected_hrs_30_park_avg: number;
      max_dist: number;
      max_ev: number;
    }[];
    park_dimensions: Record<string, ParkDimension>;
  };
  tier2_zone: {
    zone_grid: ZoneCell[];
    framing_summary: CatcherFramingSummary;
    zone_specs: {
      x_min: number;
      x_max: number;
      z_min: number;
      z_max: number;
    };
  };
  tier3_movement: {
    league_pitch_types: PitchTypeMovement[];
    pitcher_arsenals: PitcherArsenal[];
  };
  tier4_defense: {
    directional_babip: DirectionalBabipRow[];
    infield_sectors: InfieldSector[];
    shift_rule_impact: {
      rule: string;
      lefty_pull_babip_gain: string;
      deep_outfield_shade_pct: string;
    };
  };
}

export interface PlayerBattedBall {
  x: number;
  y: number;
  dist: number;
  bearing: number;
  ev: number;
  la: number;
  hit_type: 'Single' | 'Double' | 'Triple' | 'Home Run' | 'Out';
  event: string;
  parks_hr_count: number;
}

export interface PlayerPitchItem {
  px: number;
  pz: number;
  pitch_type: string;
  pitch_name: string;
  velo: number;
  pfx_x: number;
  pfx_z: number;
  result: 'called_strike' | 'swinging_strike' | 'ball' | 'foul' | 'in_play';
  is_strike: boolean;
  in_zone: boolean;
}

export interface BatterSpatialSummary {
  total_balls: number;
  hits: number;
  home_runs: number;
  avg_ev: number;
  max_ev: number;
  avg_dist: number;
  max_dist: number;
  avg_la: number;
  hard_hit_pct: number;
  pull_pct: number;
  center_pct: number;
  oppo_pct: number;
}

export interface PitcherArsenalItem {
  pitch_type: string;
  pitch_name: string;
  count: number;
  pct: number;
  avg_velo: number;
  avg_hb: number;
  avg_ivb: number;
  whiff_pct: number;
}

export interface PitcherSpatialSummary {
  total_pitches: number;
  avg_velo: number;
  max_velo: number;
  strike_pct: number;
  zone_pct: number;
  whiff_pct: number;
  called_strike_pct: number;
  arsenal: PitcherArsenalItem[];
}

export interface PlayerSpatialIndexEntry {
  player_id: string;
  player_name: string;
  player_type: 'Batter' | 'Pitcher';
  team: string;
  position: string;
  is_statcast_tracked: boolean;
  sample_size: number;
}

export interface PlayerSpatialMap {
  player_id: string;
  player_name: string;
  player_type: 'Batter' | 'Pitcher';
  team: string;
  position: string;
  is_statcast_tracked: boolean;
  sample_size: number;
  batted_balls?: PlayerBattedBall[];
  batter_summary?: BatterSpatialSummary;
  pitches?: PlayerPitchItem[];
  pitcher_summary?: PitcherSpatialSummary;
}

export type PlayerSpatialDictionary = Record<string, PlayerSpatialMap>;

export interface ActualTeamRecord {
  wins: number;
  losses: number;
  runsFor: number;
  runsAgainst: number;
}



