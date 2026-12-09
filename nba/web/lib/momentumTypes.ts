/**
 * Shape of public/data/momentum_board.json (written by build_momentum_dataset.R,
 * contract-tested in tests/contracts/momentum_board.contract.test.ts). The page
 * renders these values as published: it sorts, toggles and expands, and never
 * computes or fills a value.
 */
export interface MomentumSortOption {
  key: string;
  label: string;
  descending: boolean;
}

export interface MomentumFlag {
  id: number;
  key: string;
  group: 'luck' | 'context' | 'availability';
  value: number | null;
  statistic: number | null;
  significant: boolean;
  n?: number | null;
  value_shrunk?: number | null;
  null_reason?: string;
  detail?: unknown;
}

export interface MomentumRating {
  value: number;
  rank: number | null;
  season: number;
  before_window?: number | null;
  games_before_window?: number;
  change: number | null;
  change_null_reason?: string | null;
  change_rank?: number | null;
}

export interface MomentumNextWeekGame {
  date: string;
  opponent: string;
  home: boolean;
  opponent_win_pct: number;
}

export interface MomentumRow {
  team: string;
  team_name: string;
  games_played: number;
  record: { wins: number; losses: number };
  window: number;
  games_in_window: number;
  ranked: boolean;
  rank: number | null;
  rank_7d_ago: number | null;
  rank_change_7d: number | null;
  combined_score: {
    value: number | null;
    rank: number | null;
    components: {
      form_z: number | null;
      trend_z: number | null;
      residual_z: number | null;
      elo_z: number | null;
    };
    null_reason: string | null;
  };
  ratings: { ortg: MomentumRating; drtg: MomentumRating; net: MomentumRating };
  model_residual: {
    value: number | null;
    residual_games_in_window: number;
    ranked: boolean;
    rank: number | null;
    basis: string;
    null_reason: string | null;
  };
  residual_games_in_window: number;
  opponent_adjusted_form: { value: number | null; games: number; rank: number | null };
  drivers: Record<string, unknown> & {
    unit?: string;
    shot_profile?: Record<string, number | null>;
  };
  elo: {
    current: number;
    rank: number;
    change_7d: number;
    change_14d: number;
    rank_change_7d: number;
    rank_change_14d: number;
    change_in_window: number;
  };
  schedule_strength: {
    faced_window: number;
    faced_season: number;
    faced_season_rank: number;
    next_week: {
      games: number;
      opponent_win_pct: number | null;
      rank: number | null;
      null_reason: string | null;
      opponents: MomentumNextWeekGame[];
    };
  };
  flags: MomentumFlag[];
  sparkline: { date: string; net_rating: number }[];
  sort_keys: Record<string, number | null>;
  rank_history: {
    week_start: string;
    as_of: string;
    rank: number;
    combined_score: number;
    reconstruction: boolean;
  }[];
}

export interface MomentumBoard {
  window: number;
  ranked_count: number;
  team_count: number;
  note?: string | null;
  rows: MomentumRow[];
}

export interface MomentumFlagDefinition {
  id: number;
  key: string;
  group: string;
  label: string;
  test: string;
}

export interface MomentumValidationSample {
  sample: string;
  available: boolean;
  reason?: string;
  mean_ic?: number | null;
  equal_weight_mean_ic?: number | null;
  n_dates?: number;
  date_range?: string[];
  components_used?: string[];
  note?: string;
}

export interface MomentumMethods {
  windows: { sizes: number[]; default: number };
  possessions: string;
  ratings: string;
  model_residual: {
    min_games_for_rank: string;
    coverage: {
      resolved_logged_with_margin: number;
      panel_games: number;
      panel_games_with_margin: number;
    };
  };
  combined_score: {
    weights: { form: number; trend: number; residual: number; elo: number };
    source?: string;
    validation: {
      current_season: MomentumValidationSample[];
      previous_season: MomentumValidationSample[];
    };
  };
  elo: {
    k: number;
    home_advantage_elo: number;
    mean: number;
    season_carry: number;
    margin_multiplier: string;
  };
  schedule_strength: string;
  flags: { definitions: MomentumFlagDefinition[] };
  rank_history: { starts: string; reconstruction: boolean };
  /** Team clutch exposure method text (front-office#326, MB-2). */
  team_clutch?: TeamClutchMethods;
  /** Rolling shot quality method text (front-office#327, MB-3). */
  team_shot_quality?: TeamShotQualityMethods;
}

/* ---- Team clutch exposure (front-office#326, MB-2): new keys, board numbers unchanged ---- */

export type TeamClutchWindowKey = string; // "5" | "10" | "18" | "season"

export interface TeamClutchRow {
  team: string;
  team_name: string;
  games_played: number;
  ranked: boolean;
  clutch_games: number | null;
  clutch_exposure_rate: number | null;
  clutch_exposure_rank: number | null;
  clutch_wins: number | null;
  clutch_losses: number | null;
  clutch_win_pct: number | null;
  clutch_record_rank: number | null;
  clutch_points_for: number | null;
  clutch_points_against: number | null;
  clutch_possessions_for: number | null;
  clutch_possessions_against: number | null;
  clutch_possessions: number | null;
  /** Never ranked, at any window. */
  clutch_net_rtg: number | null;
  clutch_net_rtg_low: number | null;
  clutch_net_rtg_high: number | null;
  clutch_net_rtg_interval_includes_zero: boolean | null;
  clutch_net_rtg_reading: string | null;
  null_reasons: Record<string, string> | null;
  /** Season window only. */
  clutch_win_pct_last_season?: number | null;
  clutch_games_last_season?: number | null;
  clutch_win_pct_yoy_delta?: number | null;
  clutch_win_pct_yoy_delta_null_reason?: string | null;
}

export interface TeamClutchWindow {
  window: TeamClutchWindowKey;
  label: string;
  ranked_count: number;
  team_count: number;
  rows: TeamClutchRow[];
}

export interface TeamClutchLeague {
  by_window: Record<
    TeamClutchWindowKey,
    { clutch_exposure_rate: number | null; clutch_games: number | null; team_games: number | null; clutch_win_pct: number | null }
  >;
  clutch_win_pct_this_season: number | null;
  clutch_win_pct_last_season: number | null;
  this_season: string;
  last_season: string;
  last_season_scope: string;
  clutch_margin_sd_per_possession: number | null;
  clutch_team_games_for_sd: number;
}

export interface TeamClutchBlock {
  windows: TeamClutchWindowKey[];
  default_window: TeamClutchWindowKey;
  league: TeamClutchLeague;
  by_window: Record<TeamClutchWindowKey, TeamClutchWindow>;
}

export interface TeamClutchMethods {
  definition: string;
  windows: string;
  possessions: string;
  net_rating: string;
  interval: { method: string; level: number; z: number; per_possession_sd: number | null; reading: string };
  ranks: string;
  yoy_rebasing: string;
  nulls: string;
}

export interface MomentumPayload {
  schema_version: number;
  generated_at: string;
  season: string;
  through_date: string;
  windows: number[];
  default_window: number;
  ranked_counts: Record<string, number>;
  sort_options: MomentumSortOption[];
  boards: Record<string, MomentumBoard>;
  methods: MomentumMethods;
  team_clutch?: TeamClutchBlock;
  team_shot_quality?: TeamShotQualityBlock;
}

/* ---- Rolling shot quality, both ends (front-office#327, MB-3): new keys, board numbers unchanged ---- */

export interface TeamShotQualityEnd {
  attempts: number | null;
  /** Expected eFG% from the zone and shot-type mix (shrunk on the 5- and 10-game windows). */
  xefg: number | null;
  xefg_raw: number | null;
  xefg_rank: number | null;
  actual_efg: number | null;
  /** Actual minus expected (shrunk on the 5- and 10-game windows), with its 95% interval. */
  gap: number | null;
  gap_raw: number | null;
  gap_low: number | null;
  gap_high: number | null;
  gap_se: number | null;
  gap_interval_includes_zero: boolean | null;
  /** Null whenever the interval includes zero. */
  gap_rank: number | null;
  gap_reading: string | null;
  shrinkage: {
    xefg_target: number | null;
    gap_target: number | null;
    gap_target_rule: string;
    prior_weight_attempts: number;
  } | null;
  null_reasons: Record<string, string> | null;
}

export interface TeamShotQualityRow {
  team: string;
  team_name: string;
  games_played: number;
  ranked: boolean;
  complete: boolean;
  first_game: string;
  last_game: string;
  offence: TeamShotQualityEnd;
  defence: TeamShotQualityEnd;
}

export interface TeamShotQualityWindow {
  window: string;
  label: string;
  shrunk: boolean;
  ranked_count: number;
  team_count: number;
  rows: TeamShotQualityRow[];
}

export interface TeamShotQualityBlock {
  windows: string[];
  default_window: string;
  league: {
    by_window: Record<string, { attempts: number | null; xefg: number | null; actual_efg: number | null }>;
    total_attempts: number | null;
    cells: { zone: string; shot_type: string; attempts: number; made: number; zone_rate: number | null; rate: number | null }[];
  };
  by_window: Record<string, TeamShotQualityWindow>;
}

export interface TeamShotQualityMethods {
  definition: string;
  zones: string;
  windows: string;
  interval: { method: string; level: number; z: number; reading: string };
  shrinkage: {
    windows: string;
    form: string;
    xefg: string;
    defensive_gap: string;
    offensive_gap: string;
    target_season: string;
    published: string;
  };
  ranks: string;
  actual_vs_box: string;
  nulls: string;
}
