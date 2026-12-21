/**
 * Runtime schemas for every dataset in `public/data/`.
 *
 * `lib/types.ts` describes these shapes to the compiler, but the files are
 * produced by R (`tools/export_web_datasets.R`) and read with a bare
 * `JSON.parse(...) as T` cast in `lib/data.ts` — so TypeScript proves nothing
 * about them at runtime. These schemas are the actual enforcement point.
 *
 * They are deliberately STRICTER than `lib/types.ts` in two ways:
 *   1. numeric ranges are bounded (probabilities in [0,1], rates in [0,100], ...)
 *   2. `.strict()` rejects unexpected keys, so a field added upstream in R
 *      shows up as a test failure rather than silently going unrendered.
 */
import { z } from 'zod';
import { LEAGUE } from '../helpers/datasets';

const prob = z.number().min(0).max(1);
const pct100 = z.number().min(0).max(100);
const teamCode = z.string().regex(/^[A-Z]{2,3}$/, 'team code must be 2-3 uppercase letters');
const conference = z.enum(['AFC', 'NFC']);
const division = z.enum([
  'AFC East', 'AFC North', 'AFC South', 'AFC West',
  'NFC East', 'NFC North', 'NFC South', 'NFC West',
]);
const isoishDate = z.string().regex(/^\d{4}-\d{2}-\d{2}/, 'expected a YYYY-MM-DD prefix');
const isoUtcStamp = z.string().datetime();

// ---- Percentile and z-score fields (front-office#386, convention 3.6) --------------
// Shape only; the value rules (null unless ranked, peer group of 10) are gate 7's job
// (tools/fo-contract-checks/standard_scores_repo_check.mjs) and the R tests'.
const ssPercentile = z.number().gt(0).lt(100).nullable();
const ssZ = z.number().finite().nullable();

/** The four ZS-1 fields of each stat, optional and nullable, in one key style. */
function scoreFields(stats: string[], style: 'snake' | 'camel') {
  const shape: Record<string, z.ZodTypeAny> = {};
  for (const k of stats) {
    if (style === 'snake') {
      shape[`${k}_percentile_league`] = ssPercentile.optional();
      shape[`${k}_z_league`] = ssZ.optional();
      shape[`${k}_percentile_position`] = ssPercentile.optional();
      shape[`${k}_z_position`] = ssZ.optional();
    } else {
      shape[`${k}PercentileLeague`] = ssPercentile.optional();
      shape[`${k}ZLeague`] = ssZ.optional();
      shape[`${k}PercentilePosition`] = ssPercentile.optional();
      shape[`${k}ZPosition`] = ssZ.optional();
    }
  }
  return shape;
}

const ssStatMetaSchema = z.object({
  z_type: z.enum(['plain', 'log', 'sqrt', 'logit', 'normal_score']),
  lower_is_better: z.boolean(),
  peer_groups: z.object({
    league: z.number().int().min(0),
    position: z.record(z.enum(['QB', 'RB', 'WR', 'TE', 'DL', 'LB', 'DB']), z.number().int().min(0)).optional(),
  }).strict(),
  sample_unit: z.string().min(1),
  sample_minimum: z.number().positive().nullable(),
  split_half_agreement: z.number().min(-1).max(1).nullable(),
  status: z.enum(['ranked', 'early_read', 'hidden', 'pending_335']),
  basis: z.enum(['observed', 'projection']).optional(),
}).strict();

export const standardScoresBlockSchema = z.object({
  convention_version: z.literal(1),
  season: z.string().regex(/^\d{4}$/),
  outlier_abs_z: z.number().positive(),
  stats: z.record(z.string(), ssStatMetaSchema),
}).strict();

/** `<name>.standard_scores.json` sidecars (files whose top level is an array). */
export const standardScoresSidecarSchema = z.object({ standard_scores: standardScoresBlockSchema }).strict();

export const teamStandingSchema = z.object({
  team: teamCode,
  team_name: z.string().min(3),
  conference,
  division,
  rank: z.number().int().min(1).max(32),
  games_played: z.number().int().min(0).max(LEAGUE.SEASON_GAMES),
  // Schedule-derived twin of games_played (issue #44), published by export_web_datasets.R
  // straight off CACHE_SCHEDULES. Same bounds; invariants.test.ts asserts the two are equal.
  schedule_games_completed: z.number().int().min(0).max(LEAGUE.SEASON_GAMES),
  power_rating: z.number().finite(),
  prior_season_rating: z.number().finite(),
  off_epa_roll: z.number().min(-1).max(1),
  def_epa_roll: z.number().min(-1).max(1),
  net_epa_roll: z.number().min(-2).max(2),
  points_for: z.number().int().min(0),
  points_against: z.number().int().min(0),
  point_diff: z.number().int(),
  projected_wins: z.number().min(0).max(17).nullable(),
  wins_p10: z.number().min(0).max(17),
  wins_p25: z.number().min(0).max(17),
  wins_p75: z.number().min(0).max(17),
  wins_p90: z.number().min(0).max(17),
  playoff_prob: prob.nullable(),
  division_title_prob: prob,
  first_round_bye_prob: prob,
  conf_champ_prob: prob,
  super_bowl_prob: prob,
  projected_wins_unavailable_reason: z.string().nullable().optional(),
  playoff_prob_unavailable_reason: z.string().nullable().optional(),
  off_epa_roll_percentile_league: z.number().nullable().optional(),
  off_epa_roll_z_league: z.number().nullable().optional(),
  def_epa_roll_percentile_league: z.number().nullable().optional(),
  def_epa_roll_z_league: z.number().nullable().optional(),
  net_epa_roll_percentile_league: z.number().nullable().optional(),
  net_epa_roll_z_league: z.number().nullable().optional(),
  points_for_percentile_league: z.number().nullable().optional(),
  points_for_z_league: z.number().nullable().optional(),
  points_against_percentile_league: z.number().nullable().optional(),
  points_against_z_league: z.number().nullable().optional(),
  point_diff_percentile_league: z.number().nullable().optional(),
  point_diff_z_league: z.number().nullable().optional(),
}).strict();

export const standingsDatasetSchema = z.object({
  generated_at: isoUtcStamp,
  season: z.number().int().min(2020).max(2100),
  total_teams: z.number().int(),
  teams: z.array(teamStandingSchema),
  standard_scores: z.unknown().optional(),
}).strict();

export const matchupGameSchema = z.object({
  game_id: z.string().min(4),
  season: z.number().int(),
  week: z.number().int().min(1).max(22),
  gameday: isoishDate,
  weekday: z.enum(['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']).nullable(),
  gametime: z.string().regex(/^\d{2}:\d{2}$/, 'expected HH:MM').nullable(),
  home_team: teamCode,
  home_team_name: z.string().min(3),
  away_team: teamCode,
  away_team_name: z.string().min(3),
  home_power_rating: z.number().finite().nullable().optional(),
  away_power_rating: z.number().finite().nullable().optional(),
  has_projection: z.boolean(),
  projected_margin: z.number().min(-60).max(60).nullable().optional(),
  home_win_prob: prob.nullable().optional(),
  away_win_prob: prob.nullable().optional(),
  home_rest_days: z.number().int().min(0).max(30).nullable(),
  away_rest_days: z.number().int().min(0).max(30).nullable(),
  rest_diff: z.number().int().min(-30).max(30).nullable(),
  home_travel_miles: z.number().min(0).max(12000).nullable(),
  away_travel_miles: z.number().min(0).max(12000).nullable(),
  kickoff_unavailable_reason: z.string().nullable().optional(),
  rest_travel_unavailable_reason: z.string().nullable().optional(),
  // The R export emits JSON `null` (not an absent key) for games that have not
  // been played. `lib/types.ts` declares these as `?: number` / `?: string`,
  // i.e. `undefined`-able but NOT null-able — so at runtime these fields hold a
  // value the declared type says is impossible. Consumers must therefore use
  // `=== true` / `!= null` style guards, never a bare `!== undefined`.
  is_completed: z.boolean().optional(),
  has_box_score: z.boolean().optional(),
  has_game_detail: z.boolean().optional(),
  home_score: z.number().int().min(0).max(100).nullable().optional(),
  away_score: z.number().int().min(0).max(100).nullable().optional(),
  actual_winner: z.string().nullable().optional(),
  prediction_correct: z.boolean().nullable().optional(),
}).strict();

export const matchupsDatasetSchema = z.object({
  generated_at: isoUtcStamp,
  active_week: z.number().int().min(1).max(22),
  available_weeks: z.array(z.number().int().min(1).max(22)).nonempty(),
  total_games: z.number().int().min(0),
  matchups: z.array(matchupGameSchema),
}).strict();

export const teamEpaProfileSchema = z.object({
  generated_at: isoUtcStamp,
  team: teamCode,
  team_name: z.string().min(3),
  conference,
  division,
  games_in_sample: z.number().int().min(0).max(17),
  off_epa_per_play: z.number().min(-1).max(1),
  def_epa_per_play: z.number().min(-1).max(1),
  net_epa_per_play: z.number().min(-2).max(2),
  // NOTE: these five pairs are PERCENTAGE POINTS (0-100), not proportions.
  // TeamsClient renders them with `.toFixed(1)%` and no *100, so a future
  // upstream switch to proportions would silently show "0.5%" instead of "50%".
  off_success_rate: pct100,
  def_success_rate: pct100,
  off_cpoe: z.number().min(-25).max(25).nullable(),
  off_early_down_epa: z.number().min(-1).max(1).nullable(),
  off_money_down_epa: z.number().min(-2).max(2).nullable(),
  def_early_down_epa: z.number().min(-1).max(1).nullable(),
  def_money_down_epa: z.number().min(-2).max(2).nullable(),
  off_redzone_success: pct100.nullable(),
  def_redzone_success: pct100.nullable(),
  off_explosive_rate: pct100.nullable(),
  def_explosive_rate: pct100.nullable(),
  unavailable_reasons: z.record(z.string(), z.string()).nullable().optional(),
  off_epa_per_play_percentile_league: z.number().nullable().optional(),
  off_epa_per_play_z_league: z.number().nullable().optional(),
  def_epa_per_play_percentile_league: z.number().nullable().optional(),
  def_epa_per_play_z_league: z.number().nullable().optional(),
  net_epa_per_play_percentile_league: z.number().nullable().optional(),
  net_epa_per_play_z_league: z.number().nullable().optional(),
  off_success_rate_percentile_league: z.number().nullable().optional(),
  off_success_rate_z_league: z.number().nullable().optional(),
  def_success_rate_percentile_league: z.number().nullable().optional(),
  def_success_rate_z_league: z.number().nullable().optional(),
}).strict();

export const playoffSeedSchema = z.object({
  seed: z.number().int().min(1).max(7),
  team: teamCode,
  team_name: z.string().min(3),
  division,
  role: z.string().min(1),
  win_pct: prob,
  power_rating: z.number().finite(),
  wild_card_win_prob: prob,
  divisional_win_prob: prob,
  conf_champ_win_prob: prob,
  super_bowl_win_prob: prob,
}).strict();

export const playoffBubbleSchema = z.object({
  team: teamCode,
  team_name: z.string().min(3),
  division,
  playoff_prob: prob,
}).strict();

export const playoffDatasetSchema = z.object({
  generated_at: isoUtcStamp,
  season: z.number().int(),
  n_simulations: z.number().int().min(1),
  seeding_method: z.string().min(1),
  afc_seeds: z.array(playoffSeedSchema).length(7),
  nfc_seeds: z.array(playoffSeedSchema).length(7),
  afc_bubble: z.array(playoffBubbleSchema),
  nfc_bubble: z.array(playoffBubbleSchema),
}).strict();

export const qbProfileSchema = z.object({
  generated_at: isoUtcStamp,
  player_name: z.string().min(2),
  team: teamCode,
  jersey_number: z.number().int().min(0).max(99).nullable(),
  years_exp: z.number().int().min(0).max(30),
  college: z.string(),
  depth_position: z.string().min(1),
  headshot_url: z.string().url(),
  off_epa_roll: z.number().min(-2).max(2).nullable(),
  off_cpoe_roll: z.number().min(-30).max(30).nullable(),
  status: z.string().min(1),
  is_starter: z.boolean().optional(),
  attempts_2026: z.number().int().min(0).optional(),
  attempts_career: z.number().int().min(0).optional(),
  stat_basis: z.enum(['2026', '2024-2026']).nullable().optional(),
  jersey_unavailable_reason: z.string().nullable().optional(),
  epa_unavailable_reason: z.string().nullable().optional(),
  cpoe_unavailable_reason: z.string().nullable().optional(),
  ...scoreFields(['off_epa_roll', 'off_cpoe_roll'], 'snake'),
}).strict();

export const calibrationBinSchema = z.object({
  bin: z.string().min(1),
  predicted_mid: prob,
  actual_win_rate: prob.nullable(),
  count: z.number().int().min(0),
}).strict().refine((b) => b.count > 0 || b.actual_win_rate === null, {
  message: 'an empty calibration bin has no actual_win_rate',
  path: ['actual_win_rate'],
});

/**
 * `model_diagnostics.json` ships several fields as ARRAYS (one entry per
 * graded snapshot) even though a reader might expect a scalar. `lib/types.ts`
 * models that with `number | number[]`; the schema mirrors that union so it
 * cannot quietly collapse to one side without a test noticing.
 */
const numberOrArray = z.union([z.number(), z.array(z.number()).nonempty()]);
const stringOrArray = z.union([z.string(), z.array(z.string()).nonempty()]);
const nullableNumberOrArray = z.union([z.number(), z.null(), z.array(z.number().nullable()).nonempty()]);

export const productionBacktestSchema = z.object({
  candidate: z.string().min(1),
  brier: z.number().min(0).max(1).nullable(),
  logloss: z.number().min(0).max(5).nullable(),
  n_games: z.number().int().min(0).nullable(),
  run_at: isoUtcStamp.nullable(),
}).strict();

export const ClassificationRowSchema = z
  .object({
    label: z.string().min(1),
    games: z.number().int().min(0),
    correct: z.number().int().min(0),
    accuracy: prob.nullable(),
    smallSample: z.boolean(),
  })
  .strict()
  .refine((r) => r.correct <= r.games, {
    message: 'correct cannot exceed games',
  })
  .refine((r) => r.games === 0 || r.accuracy !== null, {
    message: 'a row with games must carry accuracy',
  });

export const ClassificationSchema = z
  .object({
    games: z.number().int().min(0),
    excluded: z.number().int().min(0),
    matrix: z
      .object({
        tp: z.number().int().min(0),
        fp: z.number().int().min(0),
        fn: z.number().int().min(0),
        tn: z.number().int().min(0),
      })
      .strict(),
    metrics: z
      .object({
        accuracy: prob.nullable(),
        precision: prob.nullable(),
        recall: prob.nullable(),
        specificity: prob.nullable(),
        f1: prob.nullable(),
        precisionAwayForecast: prob.nullable(),
      })
      .strict(),
    breakdowns: z
      .object({
        confidence: z.array(ClassificationRowSchema).length(4),
        side: z.array(ClassificationRowSchema).length(2),
        team: z.array(ClassificationRowSchema),
        period: z.array(ClassificationRowSchema),
      })
      .strict(),
  })
  .strict()
  .refine(
    (c) => c.matrix.tp + c.matrix.fp + c.matrix.fn + c.matrix.tn === c.games,
    { message: 'matrix cells must sum to games' },
  );

export const AccuracyIntervalSchema = z
  .object({ low: prob, high: prob })
  .strict()
  .refine((i) => i.low <= i.high, { message: 'interval low must not exceed high' });

export const VariantComparisonEntrySchema = z
  .object({
    id: z.string().regex(/^[a-z0-9_]+$/),
    name: z.string().min(2),
    family: z.string().min(1).nullable(),
    provenance: z.enum(['production', 'research_backtest', 'component_signal']),
    classification: ClassificationSchema.nullable(),
    accuracyInterval: AccuracyIntervalSchema.nullable(),
  })
  .strict()
  .refine((v) => (v.accuracyInterval === null) === (v.classification === null || v.classification.games === 0), {
    message: 'an interval is present exactly when the variant has graded games',
  });

export const VariantPopulationSchema = z
  .object({
    id: z.string().regex(/^[a-z0-9_]+$/),
    label: z.string().min(2),
    games: z.number().int().min(0),
    note: z.string().min(1).nullable(),
    variants: z.array(VariantComparisonEntrySchema).min(1),
  })
  .strict()
  .refine((p) => p.variants[0].provenance === 'production', { message: 'the production row comes first' })
  .refine((p) => p.variants.filter((v) => v.provenance === 'production').length === 1, {
    message: 'exactly one production row per population',
  })
  .refine((p) => p.variants.every((v) => v.classification === null || v.classification.games === p.games), {
    message: 'every graded variant covers the population games',
  });

export const VariantComparisonSchema = z
  .object({
    generated_at: z.string().datetime().optional(),
    populations: z.array(VariantPopulationSchema),
    generatedAt: z.string().datetime(),
    sources: z.array(z.string().min(1)).min(1),
  })
  .strict();

export const modelTrackRecordSchema = z.object({
  n_games: z.number().int().min(0),
  accuracy: pct100.nullable(),
  brier: z.number().min(0).max(1).nullable(),
  logloss: z.number().min(0).max(5).nullable(),
  unavailable_reason: z.string().nullable().optional(),
  classification: ClassificationSchema.optional(),
}).strict();

export const diagnosticsDatasetSchema = z.object({
  generated_at: isoUtcStamp,
  season: z.union([z.number().int(), z.array(z.number().int()).nonempty()]),
  last_evaluated: stringOrArray,
  n_games_graded: numberOrArray,
  ties_left_out: z.array(z.string().regex(/^\d{4}_\d{2}_[A-Z]{2,3}_[A-Z]{2,3}$/)).optional(),
  overall_accuracy: nullableNumberOrArray,
  overall_brier: nullableNumberOrArray,
  overall_logloss: nullableNumberOrArray,
  brier_baseline: z.number().min(0).max(1),
  brier_improvement: nullableNumberOrArray,
  margin_sigma: z.number().min(5).max(25),
  home_field_adv: z.number().min(0).max(6),
  ensemble_weights: z.object({
    ridge_massey: prob,
    elo_dynamic: prob,
    ridge_massey_fallback: prob.optional(),
  }).strict(),
  calibration_curve: z.array(calibrationBinSchema),
  calibration_unavailable_reason: z.string().nullable().optional(),
  genuine_pregame: modelTrackRecordSchema,
  historical_backtest: modelTrackRecordSchema,
  production_backtest: productionBacktestSchema.nullable().optional(),
}).strict();

export const visualMediaItemSchema = z.object({
  generated_at: isoUtcStamp,
  filename: z.string().regex(/^[\w.\-]+\.(gif|png|jpg|jpeg|webp)$/i, 'unsafe or unexpected filename'),
  title: z.string().min(1),
  category: z.enum(['standings', 'epa', 'elo', 'heatmaps', 'players', 'general']),
  description: z.string(),
  type: z.enum(['gif', 'image']),
  size_bytes: z.number().int().min(1),
  duration_ms: z.number().int().min(1).nullable().optional(),
}).strict();

/**
 * coaching_profiles.json (NFL_analytics#171): built by build_coaching_dataset.R from nflverse
 * data. A figure's value is null when n < min_n; it is never a default or league average.
 */
export const coachingFigureSchema = z.object({
  value: z.number().finite().nullable(),
  n: z.number().int().min(0),
  min_n: z.number().int().min(1),
}).strict();

export const COACHING_FIGURE_KEYS = [
  'fourth_down_go_rate',
  'nfl4th_go_when_recommended',
  'nfl4th_go_when_not_recommended',
  'pass_rate_over_expected',
  'early_down_pass_rate',
  'play_action_rate',
  'seconds_per_play',
  'challenge_success_rate',
  'epa_after_own_timeout',
  'timeouts_q1_q3_share',
  'unused_timeouts_close_losses',
] as const;

/** Fields the hand-typed file carried that #171 removed; none may come back. */
export const COACHING_REMOVED_FIELDS = [
  'offensive_coordinator',
  'defensive_coordinator',
  'play_caller',
  'offensive_play_caller',
  'defensive_play_caller',
  'offensive_scheme',
  'defensive_scheme',
  'timeout_management_grade',
  'fourth_down_aggression_index',
] as const;

const pctFigure = coachingFigureSchema.refine((f) => f.value === null || (f.value >= 0 && f.value <= 100), 'expected 0-100');

export const coachProfileSchema = z.object({
  team: teamCode,
  head_coach: z.string().min(2),
  latest_game_id: z.string().regex(/^\d{4}_\d{2}_[A-Z]{2,3}_[A-Z]{2,3}$/),
  since_week: z.number().int().min(1).max(22).nullable(),
  games_coached: z.number().int().min(0).max(LEAGUE.SEASON_GAMES + 4),
  tenure_seasons: z.number().int().min(1).max(40),
  career_wins: z.number().int().min(0),
  career_losses: z.number().int().min(0),
  career_ties: z.number().int().min(0),
  career_games: z.number().int().min(0),
  career_record: z.string().regex(/^\d+-\d+(-\d+)?$/, 'expected W-L or W-L-T'),
  super_bowl_wins: z.number().int().min(0).max(10),
  career_first_season: z.number().int().min(1999).nullable(),
  career_possibly_truncated: z.boolean(),
  fourth_down_go_rate: pctFigure,
  nfl4th_go_when_recommended: pctFigure,
  nfl4th_go_when_not_recommended: pctFigure,
  fourth_downs_without_model_estimate: z.number().int().min(0),
  pass_rate_over_expected: coachingFigureSchema.refine((f) => f.value === null || Math.abs(f.value) <= 100),
  early_down_pass_rate: pctFigure,
  play_action_rate: pctFigure,
  seconds_per_play: coachingFigureSchema.refine((f) => f.value === null || (f.value > 0 && f.value < 60)),
  challenge_success_rate: pctFigure,
  epa_after_own_timeout: coachingFigureSchema.refine((f) => f.value === null || Math.abs(f.value) < 10),
  timeouts_q1_q3_share: pctFigure,
  unused_timeouts_close_losses: coachingFigureSchema.refine((f) => f.value === null || (f.value >= 0 && f.value <= 3)),
}).strict();

export const coachingMinSampleRuleSchema = z.object({
  metric: z.enum(COACHING_FIGURE_KEYS),
  per_game: z.number().positive().nullable(),
  floor: z.number().int().min(1),
}).strict();

export const coachingDatasetSchema = z.object({
  generated_at: isoUtcStamp,
  season: z.number().int().min(2020),
  through_week: z.number().int().min(1).max(22),
  play_action_through_week: z.number().int().min(1).max(22).nullable(),
  history_start_season: z.literal(1999),
  min_sample_rules: z.array(coachingMinSampleRuleSchema).length(COACHING_FIGURE_KEYS.length),
  teams: z.array(coachProfileSchema).length(LEAGUE.TEAM_COUNT),
}).strict();

export const positionalSpendingItemSchema = z.object({
  apy: z.number().min(0),
  pct: pct100,
  count: z.number().int().min(0),
}).strict();

export const topPaidPlayerSchema = z.object({
  player: z.string().min(2),
  position: z.string().min(1),
  apy: z.number().min(0),
  guaranteed: z.number().min(0),
}).strict();

export const teamCapProfileSchema = z.object({
  team: teamCode,
  total_active_contracts: z.number().int().min(0).max(120),
  total_active_apy: z.number().min(0),
  total_guaranteed: z.number().min(0),
  positional_spending: z.record(z.string(), positionalSpendingItemSchema),
  top_paid_players: z.array(topPaidPlayerSchema),
}).strict();

export const leagueTopContractSchema = z.object({
  player: z.string().min(2),
  position: z.string().min(1),
  pos_group: z.string().min(1),
  team: teamCode,
  value: z.number().min(0),
  apy: z.number().min(0),
  guaranteed: z.number().min(0),
  apy_cap_pct: pct100,
  years: z.number().int().min(1).max(12),
  year_signed: z.number().int().min(2010).max(2100),
}).strict();

export const salaryCapDatasetSchema = z.object({
  generated_at: isoUtcStamp,
  season: z.number().int(),
  cap_ceiling: z.number().min(100).max(1000),
  source: z.string().min(1),
  last_updated: z.string().min(4),
  teams: z.array(teamCapProfileSchema),
  top_league_contracts: z.array(leagueTopContractSchema),
}).strict();

// -----------------------------------------------------------------------------
// Passing Charts & Throw Maps (NextGenStats Empirical Analytics)
// -----------------------------------------------------------------------------

export const EXPECTED_PASSING_ZONES = [
  'Deep Left',
  'Deep Middle',
  'Deep Right',
  'Intermediate Left',
  'Intermediate Middle',
  'Intermediate Right',
  'Short Left',
  'Short Middle',
  'Short Right',
  'Behind LOS Left',
  'Behind LOS Middle',
  'Behind LOS Right',
] as const;

export const passingZoneEnum = z.enum(EXPECTED_PASSING_ZONES);

export const passingZoneMetricSchema = z.object({
  zone: passingZoneEnum,
  attempts: z.number().int().min(0),
  completions: z.number().int().min(0),
  comp_pct: z.number().min(0).max(1),
  avg_cpoe: z.number(),
  avg_epa: z.number(),
  pct_of_passes: z.number().min(0).max(1),
  ...scoreFields(['comp_pct', 'avg_cpoe'], 'snake'),
}).strict();

export const passRecordSchema = z.object({
  air_yards: z.number(),
  pass_location: z.enum(['left', 'middle', 'right']),
  complete_pass: z.union([z.literal(0), z.literal(1)]),
  epa: z.number(),
  cpoe: z.number().nullable().optional(),
  zone: passingZoneEnum,
  week: z.number().int().min(1).max(22),
  down: z.number().int().min(1).max(4).nullable().optional(),
  ydstogo: z.number().int().min(0).max(99).nullable().optional(),
  defteam: z.string().nullable().optional(),
  game_id: z.string().min(5),
}).strict();

export const passingCatalogEntrySchema = z.object({
  player_id: z.string().min(5),
  player_name: z.string().min(2),
  team: z.string().min(2).max(3),
  jersey_number: z.number().int().nullable(),
  headshot_url: z.string().nullable(),
  total_passes: z.number().int().positive(),
  completions: z.number().int().min(0),
  comp_pct: z.number().min(0).max(1),
  avg_cpoe: z.number(),
  avg_epa: z.number(),
  ...scoreFields(['comp_pct', 'avg_cpoe', 'avg_epa'], 'snake'),
}).strict();

export const PassingChartSchema = z.object({
  player_id: z.string().min(5),
  player_name: z.string().min(2),
  team: z.string().min(2).max(3),
  jersey_number: z.number().int().nullable(),
  headshot_url: z.string().nullable(),
  total_passes: z.number().int().positive(),
  completions: z.number().int().min(0),
  comp_pct: z.number().min(0).max(1),
  avg_cpoe: z.number(),
  avg_epa: z.number(),
  zones: z.array(passingZoneMetricSchema).length(12),
  passes: z.array(passRecordSchema).min(1),
  standard_scores: standardScoresBlockSchema.optional(),
}).strict();

export const passingMetadataSchema = z.object({
  updated_at: isoUtcStamp,
  season: z.number().int().min(2020).max(2030),
  total_passes_sampled: z.number().int().positive(),
  zones: z.array(passingZoneEnum).length(12),
  league_averages: z.array(passingZoneMetricSchema).length(12),
}).strict();

export const playerDnaPeerCompSchema = z.object({
  playerId: z.string().min(1),
  compName: z.string().min(2),
  era: z.string().regex(/^20\d{2}$/),
  archetype: z.string().min(2).nullable(),
  position: z.enum(['QB', 'WR', 'RB', 'TE']),
  similarityPct: z.number().min(0).max(100),
  keySharedTrait: z.string().min(2),
}).strict();

export const playerDnaRadarAxisSchema = z.object({
  axis: z.string().min(1),
  label: z.string().min(1),
  value: z.number().min(0).max(100).nullable(),
}).strict();

export const playerDnaStatsSummarySchema = z.object({
  games: z.number().int().min(1),
  passYards: z.number().int().optional(),
  passTds: z.number().int().optional(),
  interceptions: z.number().int().optional(),
  rushYards: z.number().int().optional(),
  rushTds: z.number().int().optional(),
  receptions: z.number().int().optional(),
  recYards: z.number().int().optional(),
  recTds: z.number().int().optional(),
  epaPerPlay: z.number().finite().nullable(),
  ...scoreFields(['epaPerPlay'], 'camel'),
}).strict();

export const playerDnaProfileSchema = z.object({
  playerId: z.string().min(1),
  playerName: z.string().min(2),
  team: teamCode,
  position: z.enum(['QB', 'WR', 'RB', 'TE']),
  archetype: z.string().min(2).nullable(),
  overallRating: z.number().min(0).max(100).nullable(),
  statsSummary: playerDnaStatsSummarySchema,
  manifoldX: z.number().finite().nullable(),
  manifoldY: z.number().finite().nullable(),
  radarAxes: z.array(playerDnaRadarAxisSchema).min(3),
  skillVector: z.record(z.string(), z.number().min(0).max(100).nullable()),
  categoryScores: z.record(z.string(), z.number().min(0).max(100).nullable()),
  peerComps: z.array(playerDnaPeerCompSchema).max(5),
}).strict();

export const playerDnaDatasetSchema = z.object({
  season: z.number().int().min(2020).max(2030),
  throughWeek: z.number().int().min(1).max(22),
  generatedAt: isoUtcStamp,
  profiles: z.array(playerDnaProfileSchema).min(1),
  standard_scores: standardScoresBlockSchema.optional(),
}).strict();

export const clutchProfileSchema = z.object({
  playerId: z.string().min(1),
  playerName: z.string().min(2),
  team: teamCode,
  position: z.literal('QB'),
  isStarter: z.boolean(),
  headshotUrl: z.string(),
  season: z.number().int().min(1999),
  throughWeek: z.number().int().min(1).max(22),
  minClutchAttempts: z.number().int().min(1),
  clutchAttempts: z.number().int().min(0),
  clutchPlays: z.number().int().min(0),
  baselineAttempts: z.number().int().min(0),
  baselinePlays: z.number().int().min(0),
  clutchEpa: z.number().nullable(),
  baselineEpa: z.number().nullable(),
  clutchEpaDelta: z.number().nullable(),
  clutchSuccessRate: pct100.nullable(),
  baselineSuccessRate: pct100.nullable(),
  clutchCpoe: z.number().nullable(),
  turnoverFragility: z.number().nullable(),
  fourthDownConversionRate: pct100.nullable().optional(),
  fourthDownAggressiveness: pct100.nullable().optional(),
  clutchArchetype: z.string().min(1),
  provenance: z.enum(['REAL_CURRENT_SEASON', 'INSUFFICIENT_SAMPLE']),
  ...scoreFields(
    ['clutchEpa', 'baselineEpa', 'clutchEpaDelta', 'clutchSuccessRate', 'baselineSuccessRate', 'clutchCpoe',
      'turnoverFragility', 'fourthDownConversionRate'],
    'camel',
  ),
})
  .strict()
  .refine(
    (p) => p.fourthDownConversionRate !== undefined || p.fourthDownAggressiveness !== undefined,
    { message: 'ClutchProfile must carry fourthDownConversionRate (or legacy fourthDownAggressiveness)' },
  );

export const gameTeamSummarySchema = z.object({
  teamAbbr: teamCode,
  teamName: z.string().min(2),
  score: z.number().int().min(0).nullable(),
  is_winner: z.boolean().nullable(),
}).strict();

export const nflGameForecastSchema = z.object({
  projected_margin: z.number().nullable(),
  home_win_prob: prob.nullable(),
  away_win_prob: prob.nullable(),
  home_power_rating: z.number().nullable(),
  away_power_rating: z.number().nullable(),
  prediction_correct: z.boolean().nullable(),
}).strict();

export const nflEfficiencyFactorItemSchema = z.object({
  key: z.enum([
    'epa_per_play',
    'success_rate',
    'dropback_epa',
    'rush_epa',
    'cpoe',
    'yards_per_play',
    'early_down_epa',
    'late_down_success_rate',
  ]),
  label: z.string().min(2),
  away_value: z.number().nullable(),
  home_value: z.number().nullable(),
  unit: z.enum(['epa', 'pct', 'yards']),
  higher_is_better: z.boolean(),
  description: z.string().min(5),
}).strict();

export const nflTeamComparisonItemSchema = z.object({
  stat_key: z.string().min(2),
  label: z.string().min(2),
  away_value: z.union([z.number(), z.string()]).nullable(),
  home_value: z.union([z.number(), z.string()]).nullable(),
}).strict();

export const nflBoxCategorySchema = z.enum(['passing', 'rushing', 'receiving', 'defense', 'kicking']);

export const nflPlayerBoxRowSchema = z.object({
  playerId: z.string().min(2),
  playerName: z.string().min(2),
  teamAbbr: teamCode,
  position: z.string().nullable(),
  categories: z.array(nflBoxCategorySchema),
  snap_pct: pct100.nullable(),

  // Passing
  completions: z.number().int().min(0).optional(),
  attempts: z.number().int().min(0).optional(),
  passing_yards: z.number().int().optional(),
  passing_tds: z.number().int().min(0).optional(),
  passing_interceptions: z.number().int().min(0).optional(),
  sacks_suffered: z.number().int().min(0).optional(),
  sack_yards_lost: z.number().int().optional(),
  passing_epa: z.number().nullable().optional(),
  passing_cpoe: z.number().nullable().optional(),

  // Rushing
  carries: z.number().int().min(0).optional(),
  rushing_yards: z.number().int().optional(),
  rushing_tds: z.number().int().min(0).optional(),
  rushing_fumbles: z.number().int().min(0).optional(),
  rushing_fumbles_lost: z.number().int().min(0).optional(),
  rushing_first_downs: z.number().int().min(0).optional(),
  rushing_epa: z.number().nullable().optional(),

  // Receiving
  receptions: z.number().int().min(0).optional(),
  targets: z.number().int().min(0).optional(),
  receiving_yards: z.number().int().optional(),
  receiving_tds: z.number().int().min(0).optional(),
  receiving_fumbles: z.number().int().min(0).optional(),
  receiving_fumbles_lost: z.number().int().min(0).optional(),
  receiving_first_downs: z.number().int().min(0).optional(),
  receiving_epa: z.number().nullable().optional(),

  // Defense
  def_tackles_solo: z.number().int().min(0).optional(),
  def_tackle_assists: z.number().int().min(0).optional(),
  def_tackles_for_loss: z.number().int().min(0).optional(),
  def_sacks: z.number().min(0).optional(),
  def_qb_hits: z.number().int().min(0).optional(),
  def_interceptions: z.number().int().min(0).optional(),
  def_pass_defended: z.number().int().min(0).optional(),
  def_fumbles_forced: z.number().int().min(0).optional(),

  // Kicking
  fg_made: z.number().int().min(0).optional(),
  fg_att: z.number().int().min(0).optional(),
  fg_long: z.number().int().min(0).max(100).nullable().optional(),
  pat_made: z.number().int().min(0).optional(),
  pat_att: z.number().int().min(0).optional(),
}).strict();

export const categoryLeaderSchema = z.object({
  category: nflBoxCategorySchema,
  teamAbbr: teamCode,
  playerId: z.string().min(2),
  playerName: z.string().min(2),
  stat_line: z.string().min(2),
}).strict();

export const injuryDesignationRowSchema = z.object({
  playerId: z.string().nullable(),
  playerName: z.string().min(2),
  position: z.string().nullable(),
  designation: z.enum(['Out', 'IR', 'Doubtful', 'Questionable']),
  body_part: z.string().nullable(),
  played: z.boolean(),
}).strict();

export const waterfallStepSchema = z.object({
  key: z.string().min(1),
  label: z.string().min(1),
  points: z.number().finite(),
  description: z.string().optional(),
}).strict();

export const pointsWaterfallPayloadSchema = z.object({
  projected_margin: z.number().finite(),
  home_win_prob: prob,
  steps: z.array(waterfallStepSchema),
  rounding: z.number().finite(),
  sigma: z.number().positive(),
  intercept: z.number().finite().optional(),
}).strict();

export const shapFactorItemSchema = z.object({
  feature: z.string().min(1),
  label: z.string().min(1),
  value: z.number().finite(),
  shap_value: z.number().finite(),
}).strict();

export const secondaryModelOutOfSampleRecordSchema = z.object({
  n_games: z.number().int().min(0),
  accuracy: z.number().min(0).max(100),
  brier: z.number().min(0).max(1),
  logloss: z.number().min(0),
}).strict();

export const secondaryModelSummarySchema = z.object({
  model_id: z.string().min(1),
  model_label: z.string().min(1),
  model_win_prob: prob,
  logit: z.number().finite(),
  base_value: z.number().finite(),
  factors: z.array(shapFactorItemSchema),
  out_of_sample_record: secondaryModelOutOfSampleRecordSchema.optional(),
  agreement: z.enum(['agree', 'differ']),
}).strict();

export const efficiencyBaselineComparisonSchema = z.object({
  metric_key: z.string().min(1),
  metric_label: z.string().min(1),
  team_abbr: z.string().optional(),
  entering_baseline: z.number().finite().nullable(),
  realized_value: z.number().finite().nullable(),
  delta: z.number().finite().nullable(),
  prior_games_n: z.number().int().min(0),
  is_low_sample: z.boolean(),
}).strict();

export const gameExplainabilityPayloadSchema = z.object({
  game_id: z.string().min(4),
  season: z.number().int().min(2000).max(2030),
  week: z.number().int().min(1).max(22),
  projection_basis: z.enum(['primary_ensemble', 'logged_pregame', 'backtest_preweek']).nullable().optional(),
  predicted_margin: z.number().finite().nullable().optional(),
  predicted_home_win_prob: prob.nullable().optional(),
  waterfall: pointsWaterfallPayloadSchema,
  secondary_model: secondaryModelSummarySchema.nullable(),
  entering_baselines: z.array(efficiencyBaselineComparisonSchema),
  divergence_note: z.string().nullable(),
  margin_waterfall: z.array(waterfallStepSchema).nullable().optional(),
}).strict();

export const nflGameExplainabilityPayloadSchema = gameExplainabilityPayloadSchema;

export const weeklyAttributionDatasetSchema = z.object({
  schema_version: z.literal('1.0'),
  generated_at: isoUtcStamp,
  season: z.number().int().min(2000).max(2030),
  week: z.number().int().min(1).max(22),
  games: z.array(gameExplainabilityPayloadSchema),
}).strict();

export const nflGameDetailPayloadSchema = z.object({
  game_id: z.string().min(4),
  season: z.number().int(),
  season_label: z.string().min(4),
  week: z.number().int().min(1).max(22),
  week_label: z.string().min(4),
  gameday: isoishDate,
  weekday: z.enum(['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']).nullable(),
  gametime: z.string().regex(/^\d{2}:\d{2}$/, 'expected HH:MM').nullable(),
  is_completed: z.boolean(),
  has_box_score: z.boolean(),

  away_team: gameTeamSummarySchema,
  home_team: gameTeamSummarySchema,

  forecast: nflGameForecastSchema.nullable(),
  efficiency_factors: z.array(nflEfficiencyFactorItemSchema).nullable(),
  team_stats: z.array(nflTeamComparisonItemSchema).nullable(),
  leaders: z.array(categoryLeaderSchema).nullable(),

  box_score: z.object({
    away_players: z.array(nflPlayerBoxRowSchema),
    home_players: z.array(nflPlayerBoxRowSchema),
  }).nullable(),

  injury_designations: z.array(injuryDesignationRowSchema).nullable(),
  explainability: nflGameExplainabilityPayloadSchema.nullable(),
}).strict();

export const gameDetailEnvelopeSchema = z.object({
  schema_version: z.literal('1.0'),
  generated_at: isoUtcStamp,
  sport: z.literal('nfl'),
  endpoint: z.literal('game_detail'),
  season: z.number().int(),
  season_label: z.string().min(4),
  game_id: z.string().min(4),
  source: z.string().min(1).optional(),
  data: nflGameDetailPayloadSchema,
}).strict();


/** Filename -> schema, so one test can iterate every shipped dataset. */
export const DATASET_SCHEMAS = {
  'standings_projections.json': standingsDatasetSchema,
  'matchups_current_week.json': matchupsDatasetSchema,
  'team_epa_profiles.json': z.array(teamEpaProfileSchema),
  'playoff_picture.json': playoffDatasetSchema,
  'player_qb_profiles.json': z.array(qbProfileSchema),
  'model_diagnostics.json': diagnosticsDatasetSchema,
  'variant_comparison.json': VariantComparisonSchema,
  'visual_media_index.json': z.array(visualMediaItemSchema),
  'coaching_profiles.json': coachingDatasetSchema,
  'salary_cap_profiles.json': salaryCapDatasetSchema,
  'passing_index.json': z.array(passingCatalogEntrySchema),
  'passing_metadata.json': passingMetadataSchema,
  'player_dna_profiles.json': playerDnaDatasetSchema,
  'clutch_leverage_metrics.json': z.array(clutchProfileSchema),
  'player_qb_profiles.standard_scores.json': standardScoresSidecarSchema,
  'passing_index.standard_scores.json': standardScoresSidecarSchema,
  'clutch_leverage_metrics.standard_scores.json': standardScoresSidecarSchema,
} as const;
