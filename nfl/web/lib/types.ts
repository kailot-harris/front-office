import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
// NFL Analytics Web Application — Core Data Types

export interface TeamStanding {
  team: string;
  team_name: string;
  conference: 'AFC' | 'NFC';
  division: string;
  rank: number;
  games_played: number;
  /**
   * Completed CURRENT_SEASON regular-season games for this team, counted independently
   * off CACHE_SCHEDULES by the R exporter (issue #44). `games_played` comes from the
   * model's team-stats path; this one comes from the schedule. They must be equal, and
   * `tests/contracts/invariants.test.ts` asserts that per team as a staleness gate.
   */
  schedule_games_completed: number;
  power_rating: number;
  prior_season_rating: number;
  off_epa_roll: number;
  def_epa_roll: number;
  net_epa_roll: number;
  points_for: number;
  points_against: number;
  point_diff: number;
  projected_wins: number | null;
  wins_p10: number;
  wins_p25: number;
  wins_p75: number;
  wins_p90: number;
  playoff_prob: number | null;
  division_title_prob: number;
  first_round_bye_prob: number;
  conf_champ_prob: number;
  super_bowl_prob: number;
  projected_wins_unavailable_reason?: string | null;
  playoff_prob_unavailable_reason?: string | null;
  off_epa_roll_percentile_league?: number | null;
  off_epa_roll_z_league?: number | null;
  def_epa_roll_percentile_league?: number | null;
  def_epa_roll_z_league?: number | null;
  net_epa_roll_percentile_league?: number | null;
  net_epa_roll_z_league?: number | null;
  points_for_percentile_league?: number | null;
  points_for_z_league?: number | null;
  points_against_percentile_league?: number | null;
  points_against_z_league?: number | null;
  point_diff_percentile_league?: number | null;
  point_diff_z_league?: number | null;
}

export interface NflActualTeamRecord {
  wins: number;
  losses: number;
  ties: number;
  pointsFor: number;
  pointsAgainst: number;
}

export interface StandingsDataset {
  season: number;
  generated_at: string;
  total_teams: number;
  teams: TeamStanding[];
  standard_scores?: StandardScoresBlock;
}

export interface MatchupGame {
  game_id: string;
  season: number;
  week: number;
  gameday: string;
  weekday: string | null;
  gametime: string | null;
  home_team: string;
  home_team_name: string;
  away_team: string;
  away_team_name: string;
  home_power_rating: number | null;
  away_power_rating: number | null;
  has_projection: boolean;
  projected_margin: number | null;
  home_win_prob: number | null;
  away_win_prob: number | null;
  home_rest_days: number | null;
  away_rest_days: number | null;
  rest_diff: number | null;
  home_travel_miles: number | null;
  away_travel_miles: number | null;
  kickoff_unavailable_reason?: string | null;
  rest_travel_unavailable_reason?: string | null;
  is_completed?: boolean;
  has_box_score?: boolean;
  has_game_detail?: boolean;
  home_score?: number | null;
  away_score?: number | null;
  actual_winner?: string | null;
  prediction_correct?: boolean | null;
}

export interface MatchupsDataset {
  generated_at: string;
  active_week: number;
  available_weeks: number[];
  total_games: number;
  matchups: MatchupGame[];
}

export interface TeamEpaProfile {
  generated_at: string;
  team: string;
  team_name: string;
  conference: 'AFC' | 'NFC';
  division: string;
  games_in_sample: number;
  off_epa_per_play: number;
  def_epa_per_play: number;
  net_epa_per_play: number;
  off_success_rate: number;
  def_success_rate: number;
  off_cpoe: number | null;
  off_early_down_epa: number | null;
  off_money_down_epa: number | null;
  def_early_down_epa: number | null;
  def_money_down_epa: number | null;
  off_redzone_success: number | null;
  def_redzone_success: number | null;
  off_explosive_rate: number | null;
  def_explosive_rate: number | null;
  unavailable_reasons?: Record<string, string> | null;
  off_epa_per_play_percentile_league?: number | null;
  off_epa_per_play_z_league?: number | null;
  def_epa_per_play_percentile_league?: number | null;
  def_epa_per_play_z_league?: number | null;
  net_epa_per_play_percentile_league?: number | null;
  net_epa_per_play_z_league?: number | null;
  off_success_rate_percentile_league?: number | null;
  off_success_rate_z_league?: number | null;
  def_success_rate_percentile_league?: number | null;
  def_success_rate_z_league?: number | null;
}

export interface PlayoffSeed {
  seed: number;
  team: string;
  team_name: string;
  division: string;
  role: string;
  win_pct: number;
  power_rating: number;
  wild_card_win_prob: number;
  divisional_win_prob: number;
  conf_champ_win_prob: number;
  super_bowl_win_prob: number;
}

export interface PlayoffBubbleTeam {
  team: string;
  team_name: string;
  division: string;
  playoff_prob: number;
}

export interface PlayoffDataset {
  season: number;
  generated_at: string;
  n_simulations: number;
  seeding_method: string;
  afc_seeds: PlayoffSeed[];
  nfc_seeds: PlayoffSeed[];
  afc_bubble: PlayoffBubbleTeam[];
  nfc_bubble: PlayoffBubbleTeam[];
}

export interface QbProfile {
  generated_at: string;
  player_name: string;
  team: string;
  jersey_number: number | null;
  years_exp: number;
  college: string;
  depth_position: string;
  headshot_url: string;
  off_epa_roll: number | null;
  off_cpoe_roll: number | null;
  status: string;
  is_starter?: boolean;
  attempts_2026?: number;
  attempts_career?: number;
  stat_basis?: '2026' | '2024-2026' | null;
  jersey_unavailable_reason?: string | null;
  epa_unavailable_reason?: string | null;
  cpoe_unavailable_reason?: string | null;
  /** Percentile and z-score fields (front-office#386); rules in player_qb_profiles.standard_scores.json. */
  off_epa_roll_percentile_league?: number | null;
  off_epa_roll_z_league?: number | null;
  off_epa_roll_percentile_position?: number | null;
  off_epa_roll_z_position?: number | null;
  off_cpoe_roll_percentile_league?: number | null;
  off_cpoe_roll_z_league?: number | null;
  off_cpoe_roll_percentile_position?: number | null;
  off_cpoe_roll_z_position?: number | null;
}

export interface CalibrationBin {
  bin: string;
  predicted_mid: number;
  actual_win_rate: number | null;
  count: number;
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

export interface ModelTrackRecord {
  n_games: number;
  accuracy: number | null;
  brier: number | null;
  logloss: number | null;
  unavailable_reason?: string | null;
  classification?: ClassificationReport;
}

/** The production ensemble's row from the walk-forward backtest harness output. */
export interface ProductionBacktest {
  candidate: string;
  brier: number | null;
  logloss: number | null;
  n_games: number | null;
  run_at: string | null;
}

export interface DiagnosticsDataset {
  generated_at: string;
  season: number | number[];
  last_evaluated: string | string[];
  n_games_graded: number | number[];
  /** Completed games behind the latest count that ended tied, so are not graded. */
  ties_left_out?: string[];
  overall_accuracy: number | null | (number | null)[];
  overall_brier: number | null | (number | null)[];
  overall_logloss: number | null | (number | null)[];
  brier_baseline: number;
  brier_improvement: number | null | (number | null)[];
  margin_sigma: number;
  home_field_adv: number;
  ensemble_weights: {
    ridge_massey: number;
    elo_dynamic: number;
    ridge_massey_fallback?: number;
  };
  calibration_curve: CalibrationBin[];
  calibration_unavailable_reason?: string | null;
  genuine_pregame: ModelTrackRecord;
  historical_backtest: ModelTrackRecord;
  /** Absent when the harness output has no row for the production ensemble. */
  production_backtest?: ProductionBacktest | null;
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

export interface VisualMediaItem {
  generated_at: string;
  filename: string;
  title: string;
  category: 'standings' | 'epa' | 'elo' | 'heatmaps' | 'players' | 'general';
  description: string;
  type: 'gif' | 'image';
  size_bytes: number;
  /** One full GIF loop in ms; null when unreadable; absent for images. */
  duration_ms?: number | null;
}

/**
 * One measured figure on /coaching (NFL_analytics#171). `value` is null when the sample `n`
 * is below `min_n` = max(floor, ceil(per_game * games_coached)); never a default or average.
 */
export interface CoachingFigure {
  value: number | null;
  n: number;
  min_n: number;
}

/** A row of the minimum-sample table; per_game is null for a fixed minimum. */
export interface CoachingMinSampleRule {
  metric: string;
  per_game: number | null;
  floor: number;
}

/** One team's head-coach profile, built by build_coaching_dataset.R from nflverse data. */
export interface CoachProfile {
  team: string;
  head_coach: string;
  latest_game_id: string;
  since_week: number | null;
  games_coached: number;
  tenure_seasons: number;
  career_wins: number;
  career_losses: number;
  career_ties: number;
  career_games: number;
  career_record: string;
  super_bowl_wins: number;
  career_first_season: number | null;
  career_possibly_truncated: boolean;
  fourth_down_go_rate: CoachingFigure; // % of qualifying 4th downs where the team went for it
  nfl4th_go_when_recommended: CoachingFigure; // % went, of 4th downs where nfl4th favoured going
  nfl4th_go_when_not_recommended: CoachingFigure; // % went, of 4th downs where nfl4th favoured kicking
  fourth_downs_without_model_estimate: number;
  pass_rate_over_expected: CoachingFigure; // mean pass_oe, percentage points
  early_down_pass_rate: CoachingFigure; // %
  play_action_rate: CoachingFigure; // % of FTN-charted dropbacks
  seconds_per_play: CoachingFigure; // neutral snap-to-snap seconds
  challenge_success_rate: CoachingFigure; // % of coach challenges reversed
  epa_after_own_timeout: CoachingFigure; // EPA per play
  timeouts_q1_q3_share: CoachingFigure; // %
  unused_timeouts_close_losses: CoachingFigure; // timeouts left, mean
}

export interface CoachingDataset {
  generated_at: string;
  season: number;
  through_week: number;
  play_action_through_week: number | null;
  history_start_season: number;
  min_sample_rules: CoachingMinSampleRule[];
  teams: CoachProfile[];
}

export interface PositionalSpendingItem {
  apy: number;
  pct: number;
  count: number;
}

export interface TopPaidPlayer {
  player: string;
  position: string;
  apy: number;
  guaranteed: number;
}

export interface TeamCapProfile {
  team: string;
  total_active_contracts: number;
  total_active_apy: number;
  total_guaranteed: number;
  // `estimated_cap_space`, `dead_money` and `cap_health_rating` were removed by
  // issue #48: the exporter generated them from an unseeded random draw rather
  // than from any real cap data, so they are no longer published.
  positional_spending: Record<string, PositionalSpendingItem>;
  top_paid_players: TopPaidPlayer[];
}

export interface LeagueTopContract {
  player: string;
  position: string;
  pos_group: string;
  team: string;
  value: number;
  apy: number;
  guaranteed: number;
  apy_cap_pct: number;
  years: number;
  year_signed: number;
}

export interface SalaryCapDataset {
  generated_at: string;
  season: number;
  cap_ceiling: number;
  source: string;
  last_updated: string;
  teams: TeamCapProfile[];
  top_league_contracts: LeagueTopContract[];
}

// -----------------------------------------------------------------------------
// Passing Charts & Throw Maps (NextGenStats Empirical Analytics)
// -----------------------------------------------------------------------------

export interface PassingZoneMetric {
  zone: string;
  attempts: number;
  completions: number;
  comp_pct: number;
  avg_cpoe: number;
  avg_epa: number;
  pct_of_passes: number;
}

export interface PassRecord {
  air_yards: number;
  pass_location: 'left' | 'middle' | 'right';
  complete_pass: 0 | 1;
  epa: number;
  cpoe?: number | null;
  zone: string;
  week: number;
  down?: number | null;
  ydstogo?: number | null;
  defteam?: string | null;
  game_id: string;
}

export interface PassingCatalogEntry {
  player_id: string;
  player_name: string;
  team: string;
  jersey_number: number | null;
  headshot_url: string | null;
  total_passes: number;
  completions: number;
  comp_pct: number;
  avg_cpoe: number;
  avg_epa: number;
  /** Percentile and z-score fields (front-office#386); rules in passing_index.standard_scores.json. */
  comp_pct_percentile_league?: number | null;
  comp_pct_z_league?: number | null;
  comp_pct_percentile_position?: number | null;
  comp_pct_z_position?: number | null;
  avg_cpoe_percentile_league?: number | null;
  avg_cpoe_z_league?: number | null;
  avg_cpoe_percentile_position?: number | null;
  avg_cpoe_z_position?: number | null;
  avg_epa_percentile_league?: number | null;
  avg_epa_z_league?: number | null;
  avg_epa_percentile_position?: number | null;
  avg_epa_z_position?: number | null;
}

export interface PassingChartData {
  player_id: string;
  player_name: string;
  team: string;
  jersey_number: number | null;
  headshot_url: string | null;
  total_passes: number;
  completions: number;
  comp_pct: number;
  avg_cpoe: number;
  avg_epa: number;
  zones: PassingZoneMetric[];
  passes: PassRecord[];
}

export interface PassingMetadata {
  updated_at: string;
  season: number;
  total_passes_sampled: number;
  zones: string[];
  league_averages: PassingZoneMetric[];
}

/** A same-position player from the same season window (never the player themself). */
export interface PlayerDnaPeerComp {
  playerId: string;
  compName: string;
  /** Season of the window, derived from CURRENT_SEASON in the builder. */
  era: string;
  archetype: string | null;
  position: 'QB' | 'WR' | 'RB' | 'TE';
  similarityPct: number;
  keySharedTrait: string;
}

export interface PlayerDnaRadarAxis {
  axis: string;
  label: string;
  /** null when the dimension could not be measured (never imputed). */
  value: number | null;
}

export interface PlayerDnaStatsSummary {
  games: number;
  passYards?: number;
  passTds?: number;
  interceptions?: number;
  rushYards?: number;
  rushTds?: number;
  receptions?: number;
  recYards?: number;
  recTds?: number;
  epaPerPlay: number | null;
}

export interface PlayerDnaProfile {
  playerId: string;
  playerName: string;
  team: string;
  position: 'QB' | 'WR' | 'RB' | 'TE';
  archetype: string | null;
  overallRating: number | null;
  statsSummary: PlayerDnaStatsSummary;
  manifoldX: number | null;
  manifoldY: number | null;
  radarAxes: PlayerDnaRadarAxis[];
  skillVector: Record<string, number | null>;
  categoryScores: Record<string, number | null>;
  peerComps: PlayerDnaPeerComp[];
}

/** player_dna_profiles.json envelope: provenance plus the profiles. */
export interface PlayerDnaDataset {
  season: number;
  /** Last completed regular-season week present in the play-by-play data. */
  throughWeek: number;
  /** ISO UTC build timestamp. */
  generatedAt: string;
  profiles: PlayerDnaProfile[];
  /** Percentile and z-score rules for statsSummary.epaPerPlay (front-office#386). */
  standard_scores?: StandardScoresBlock | null;
}

export interface ClutchProfile {
  playerId: string;
  playerName: string;
  team: string;
  position: string;
  isStarter: boolean;
  headshotUrl: string;
  /** Season the play-by-play covers (builder keeps only season == CURRENT_SEASON). */
  season: number;
  /** Latest week present in that season's play-by-play. */
  throughWeek: number;
  /** MIN_CLUTCH_PASS_ATTEMPTS used for this build: below it, no metrics, rank or archetype. */
  minClutchAttempts: number;
  /** pass_attempt == 1 rows in clutch situations (passes, sacks and spikes). */
  clutchAttempts: number;
  /** pass == 1 | qb_dropback == 1 rows in clutch situations (passes, sacks, and scrambles; no spikes). */
  clutchPlays: number;
  baselineAttempts: number;
  baselinePlays: number;
  clutchEpa: number | null;
  baselineEpa: number | null;
  clutchEpaDelta: number | null;
  clutchSuccessRate: number | null;
  baselineSuccessRate: number | null;
  clutchCpoe: number | null;
  turnoverFragility: number | null;
  /** 4th-down conversion rate (%) across the QB's 4th-down plays, or null when 0 4th-down plays. */
  fourthDownConversionRate?: number | null;
  /** Legacy field name from pre-#168 builds; prefer fourthDownConversionRate. */
  fourthDownAggressiveness?: number | null;
  clutchArchetype: string;
  provenance: string;
}

export * from './gameDetailTypes';


