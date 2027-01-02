/**
 * Layer 1 — strict Zod schemas for every dataset in public/data.
 *
 * `.strict()` everywhere: an unexpected key from the R exporters is a contract
 * break (the TS interfaces in lib/*Types.ts would silently not know about it).
 * Numeric fields carry domain bounds (82-game season, 48-minute games,
 * probabilities in [0,1], percentages in [0,100]).
 */
import { z } from 'zod';
import {
  NBA_TEAMS,
  NBA_CONFERENCES,
  NBA_DIVISIONS,
  NBA_POSITIONS,
  EXPECTED_SHOT_ZONES,
} from '../helpers/datasets';

const teamEnum = z.enum(NBA_TEAMS);
const conferenceEnum = z.enum(NBA_CONFERENCES);
const divisionEnum = z.enum(NBA_DIVISIONS);
const positionEnum = z.enum(NBA_POSITIONS);
const shotZoneEnum = z.enum(EXPECTED_SHOT_ZONES);
/** Draft/transaction positions use the granular form, e.g. "SF", "PG/SG", "PF/C". */
const granularPosition = z
  .string()
  .regex(/^(PG|SG|SF|PF|C|G|F)(\/(PG|SG|SF|PF|C|G|F))?$/, 'unrecognised position');
const prob = z.number().finite().min(0).max(1);
const pct = z.number().finite().min(0).max(100);
const num = z.number().finite();
const wins = num.min(0).max(82);
// Provenance tags the R exporters stamp onto metric blocks. Anything not in this
// set means a builder started emitting a label the site does not know how to show.
const provenanceTag = z.enum([
  'observed_pbp',
  'model_residual_ensemble_minus_bottom_up',
  'unobserved',
]);
// A season span an artifact's inputs were observed in: one 'YYYY-YY' label, or
// several joined by ' + ' where a builder pools seasons. This is deliberately NOT
// the season being projected -- see SeasonSourceBadge.
const seasonSpan = z
  .string()
  .regex(/^\d{4}-\d{4}( \+ \d{4}-\d{4})*$/, 'expected e.g. "2025-2026" or "2025-2026 + 2026-2027"');

// ----------------------------------------------------------------------------
// 1. projections_season_teams.json -> TeamProjection[] (lib/types.ts)
// ----------------------------------------------------------------------------
// A variant's fields are null when its input was missing for the team (#283);
// `<prefix>_unavailable_reason` then says why, and is null when the variant ran.
const variantBlock = (prefix: string) => ({
  [`${prefix}_mean_wins`]: wins.nullable(),
  [`${prefix}_median_wins`]: wins.nullable(),
  [`${prefix}_sd_wins`]: num.min(0).max(41).nullable(),
  [`${prefix}_p10`]: wins.nullable(),
  [`${prefix}_p25`]: wins.nullable(),
  [`${prefix}_p50`]: wins.nullable(),
  [`${prefix}_p75`]: wins.nullable(),
  [`${prefix}_p90`]: wins.nullable(),
  [`${prefix}_playoff_prob`]: prob.nullable(),
  [`${prefix}_title_prob`]: prob.nullable(),
  [`${prefix}_unavailable_reason`]: z.string().min(5).nullable(),
});

export const TeamProjectionSchema = z
  .object({
    rank: z.number().int().min(1).max(30),
    team_id: z.number().int().positive(),
    team: teamEnum,
    team_name: z.string().min(2),
    conference: conferenceEnum,
    division: divisionEnum,
    proj_wins: wins,
    proj_losses: wins,
    win_pct: prob,
    ensemble_mean_wins: wins,
    ensemble_median_wins: wins,
    ensemble_sd_wins: num.min(0).max(41),
    ensemble_p10: wins,
    ensemble_p25: wins,
    ensemble_p50: wins,
    ensemble_p75: wins,
    ensemble_p90: wins,
    ensemble_playoff_prob: prob,
    ensemble_title_prob: prob,
    ...variantBlock('variant_bottom_up'),
    ...variantBlock('variant_rapm'),
    ...variantBlock('variant_shot_fatigue'),
    ...variantBlock('variant_embeddings'),
  })
  .strict();

// ----------------------------------------------------------------------------
// 2. projections_season_players.json -> PlayerProjection[] (lib/types.ts)
// ----------------------------------------------------------------------------
const nonNeg = num.min(0);
const games = num.min(0).max(82);
/** ZS-1 fields for each projected stat: <key>_percentile_league, _z_league,
 *  _percentile_position, _z_position (percentile 1 dp in (0, 100), z 2 dp). */
const pctl = num.gt(0).lt(100).nullable().optional();
const zval = num.nullable().optional();
function projectionScoreFields<K extends string>(keys: readonly K[]) {
  const out: Record<string, typeof pctl | typeof zval> = {};
  for (const k of keys) {
    out[`${k}_percentile_league`] = pctl;
    out[`${k}_z_league`] = zval;
    out[`${k}_percentile_position`] = pctl;
    out[`${k}_z_position`] = zval;
  }
  return out;
}
/** Same four fields in camelCase files: <key>PercentileLeague, <key>ZLeague,
 *  <key>PercentilePosition, <key>ZPosition (clutch and defense profiles). */
function camelScoreFields<K extends string>(keys: readonly K[]) {
  const out: Record<string, typeof pctl | typeof zval> = {};
  for (const k of keys) {
    out[`${k}PercentileLeague`] = pctl;
    out[`${k}ZLeague`] = zval;
    out[`${k}PercentilePosition`] = pctl;
    out[`${k}ZPosition`] = zval;
  }
  return out;
}
/** ZS-1 standard_scores block (convention 3.6; aggregator schemas/standard_scores.schema.json). */
const ssCount = z.number().int().min(0);
export const StandardScoreStatSchema = z
  .object({
    z_type: z.enum(['plain', 'log', 'sqrt', 'logit', 'normal_score']),
    lower_is_better: z.boolean(),
    peer_groups: z
      .object({ league: ssCount.optional(), position: z.record(ssCount).optional() })
      .strict(),
    sample_unit: z.string().min(1),
    sample_minimum: num.min(0).nullable(),
    split_half_agreement: num.min(-1).max(1).nullable(),
    status: z.enum(['ranked', 'early_read', 'hidden', 'pending_335']),
    basis: z.enum(['observed', 'projection']).optional(),
  })
  .strict();
export const StandardScoresBlockSchema = z
  .object({
    convention_version: z.literal(1),
    season: z.string().regex(/^\d{4}(-\d{2})?$/),
    outlier_abs_z: num.positive(),
    stats: z.record(StandardScoreStatSchema),
  })
  .strict();
/** Stats with ZS-1 fields on the Clutch and Defense profiles (front-office#383). */
export const CLUTCH_SS_STATS = [
  'clutchTsPct', 'tsDelta', 'clutchUsgPct', 'usciScore', 'unassistedFgmPct', 'clutchPpp',
  'tovFragility', 'cDwpa', 'cDwpaEvent', 'cDwpaOnCourt', 'cDwpaHybrid',
  'shotBreakdownRimPct', 'shotBreakdownMidPct', 'shotBreakdownThreePct',
] as const;
export const DEFENSE_SS_STATS = [
  'dRapm', 'rimDeterrenceIndex', 'poaNavigation', 'versatilityScore',
] as const;

export const PlayerProjectionSchema = z
  .object({
    // null when the player is not matched to the roster cache (#283) -- never a
    // defaulted position or a synthetic id.
    player_id: z.string().regex(/^\d+$/).nullable(),
    player_name: z.string().min(2),
    team: teamEnum,
    position: positionEnum.nullable(),
    proj_games: num.min(1).max(82),
    proj_mpg: num.min(0).max(48),
    proj_min_total: nonNeg,
    proj_pts: num.min(0).max(50),
    proj_reb: num.min(0).max(25),
    proj_ast: num.min(0).max(20),
    proj_pts_total: nonNeg,
    proj_reb_total: nonNeg,
    proj_ast_total: nonNeg,
    pts_p10: nonNeg, pts_p25: nonNeg, pts_p50: nonNeg, pts_p75: nonNeg, pts_p90: nonNeg,
    reb_p10: nonNeg, reb_p25: nonNeg, reb_p50: nonNeg, reb_p75: nonNeg, reb_p90: nonNeg,
    ast_p10: nonNeg, ast_p25: nonNeg, ast_p50: nonNeg, ast_p75: nonNeg, ast_p90: nonNeg,
    games_p10: games, games_p25: games, games_p50: games, games_p75: games, games_p90: games,
    games_sd: nonNeg,
    pts_sd: nonNeg,
    reb_sd: nonNeg,
    ast_sd: nonNeg,
    pts_zscore: num,
    reb_zscore: num,
    ast_zscore: num,
    pra_zscore: num,
    // ZS-1 percentile and z of the projected values (front-office#383): ranked
    // within the league and the row's position group, labelled projected. The
    // standard_scores block is in projections_season_players.standard_scores.json.
    // Optional until every reader has the fields; null for a group under 10.
    proj_pra: num.min(0).max(95).optional(),
    ...projectionScoreFields(['proj_pts', 'proj_reb', 'proj_ast', 'proj_pra']),
    is_outlier: z.boolean(),
  })
  .strict();

// ----------------------------------------------------------------------------
// 3. projections_models_metadata.json -> ModelMetadata (lib/types.ts)
// ----------------------------------------------------------------------------
const VariantMetaSchema = z
  .object({
    name: z.string().min(2),
    weight: prob,
    description: z.string().min(5),
    source_season_label: seasonSpan.optional(),
    // Schema 1.3 (#283): what the variant actually ran on.
    available: z.boolean().optional(),
    teams_available: z.number().int().min(0).max(30).optional(),
    teams_unavailable: z.array(teamEnum).min(1).optional(),
    unavailable_reason: z.string().min(5).optional(),
    input_provenance: z.string().min(1).optional(),
    xfg_method: z.string().min(1).optional(),
    xfg_prior_bins: z.number().int().min(0).optional(),
  })
  .strict();

export const ModelMetadataSchema = z
  .object({
    schema_version: z.string().min(1),
    pipeline_stage: z.string().min(1),
    generated_at: z.string().datetime(),
    season: z.number().int().min(2020).max(2035),
    season_label: seasonSpan,
    n_simulations: z.number().int().positive(),
    margin_sigma: num.positive(),
    home_court_advantage: num,
    total_schedule_games: z.literal(1230),
    completed_games: z.number().int().min(0).max(1230).optional(),
    schedule_source: z.enum(['REAL_SCHEDULE', 'SYNTHETIC_BALANCED']).optional(),
    teams_count: z.literal(30),
    players_count: z.number().int().min(0),
    players_unmatched_roster: z.number().int().min(0).optional(),
    players_unavailable: z
      .array(z.object({ team: teamEnum, reason: z.string().min(5) }).strict())
      .optional(),
    models: z
      .object({
        ensemble: z
          .object({
            name: z.string().min(2),
            weights: z.record(z.string(), prob),
            description: z.string().min(5),
            team_overrides: z
              .record(
                teamEnum,
                z
                  .object({
                    weights: z.record(z.string(), prob),
                    left_out: z.record(z.string(), z.string().min(5)),
                  })
                  .strict(),
              )
              .optional(),
          })
          .strict(),
        variant_bottom_up: VariantMetaSchema,
        variant_rapm: VariantMetaSchema,
        variant_shot_fatigue: VariantMetaSchema,
        variant_embeddings: VariantMetaSchema,
      })
      .strict(),
  })
  .strict();

// ----------------------------------------------------------------------------
// 4. projections_diagnostics.json -> ModelDiagnostics (lib/types.ts)
// ----------------------------------------------------------------------------
const DiagnosticsCalibrationSchema = z
  .array(
    z
      .object({
        bin: z.string().min(1),
        midpoint: prob,
        count: z.number().int().min(0),
        meanPredictedProb: prob.nullable(),
        empiricalWinRate: prob.nullable(),
      })
      .strict()
      // Only an empty bin may be without figures. Payloads published earlier
      // carry numbers in empty bins; pages ignore them.
      .refine((b) => b.count === 0 || (b.meanPredictedProb !== null && b.empiricalWinRate !== null), {
        message: 'a bin with games must carry meanPredictedProb and empiricalWinRate',
      }),
  )
  .min(5);

const DiagnosticsAccuracyDriftSchema = z
  .array(
    z
      .object({
        season: z.string().regex(/^\d{4}$/),
        games: z.number().int().positive(),
        accuracy: prob,
        brierScore: num.min(0).max(1),
      })
      .strict(),
  )
  .min(1);

/**
 * The games behind one residual bucket. Optional: a diagnostics file published
 * before the field existed is still valid, and the page degrades to a plain bar.
 */
const DiagnosticsResidualGamesSchema = z
  .array(
    z
      .object({
        gameId: z.string().min(1).nullable(),
        date: z.string().min(1),
        homeTeam: z.string().min(1),
        awayTeam: z.string().min(1),
        predictedHomeWinProb: z.number().min(0).max(1),
        actualWinner: z.string().min(1),
        residual: z.number().min(-1).max(1),
      })
      .strict(),
  )
  .max(5);

const DiagnosticsResidualsSchema = z
  .array(
    z
      .object({
        bucket: z.string().min(1),
        count: z.number().int().min(0),
        label: z.string().min(1),
        topGames: DiagnosticsResidualGamesSchema.optional(),
      })
      .strict()
      .refine((b) => (b.topGames?.length ?? 0) <= b.count, {
        message: 'topGames lists more games than the bucket counts',
      }),
  )
  .min(3);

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

// ----------------------------------------------------------------------------
// 4b. variant_comparison.json -> VariantComparison (lib/types.ts), Plan C
// ----------------------------------------------------------------------------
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

// No longer written by accuracy_governance.R and not read by any page; accepted
// so payloads published earlier still validate.
const legacyCalibrationStatus = z.string().optional();

// One population of resolved predictions. Genuine pre-game forecasts and
// hindsight-seeded rows are each reported in a block of this shape and are
// never pooled.
const DiagnosticsBlockSchema = z
  .object({
    totalGames: z.number().int().positive(),
    overallAccuracy: prob,
    brierScore: num.min(0).max(1),
    brierSkillScore: z.number().optional(),
    logLoss: num.positive(),
    homeWinRate: prob,
    weightedCalibError: z.number().optional(),
    calibrationStatus: legacyCalibrationStatus,
    calibration: DiagnosticsCalibrationSchema,
    accuracyDrift: DiagnosticsAccuracyDriftSchema,
    residualDistribution: DiagnosticsResidualsSchema,
    classification: ClassificationSchema.optional(),
  })
  .strict();

// Weekly-vs-game-day cadence split (.build_cadence_split() in
// accuracy_governance.R; DiagnosticsCadenceSplit in lib/types.ts). The writer
// omits the whole key until a resolved genuine forecast is dated on or after
// the cutover, and writes `weekly: null` when none is dated before it.
const DiagnosticsCadenceSummarySchema = z
  .object({
    games: z.number().int().positive(),
    overallAccuracy: prob,
    brierScore: num.min(0).max(1),
    logLoss: nonNeg, // rounded to 4 places, so a near-certain correct call is 0
  })
  .strict();

const DiagnosticsCadenceSplitSchema = z
  .object({
    cutoverDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    weekly: DiagnosticsCadenceSummarySchema.nullable(),
    gameDay: DiagnosticsCadenceSummarySchema.nullable(),
  })
  .strict();

export const ModelDiagnosticsSchema = z
  .object({
    generated_at: z.string().optional(),
    brierSkillScore: z.number().optional(),
    weightedCalibError: z.number().optional(),
    calibrationStatus: legacyCalibrationStatus,
    totalResolvedGames: z.number().int().positive(),
    overallAccuracy: prob,
    brierScore: num.min(0).max(1),
    logLoss: num.positive(),
    homeWinRate: prob,
    calibration: DiagnosticsCalibrationSchema,
    accuracyDrift: DiagnosticsAccuracyDriftSchema,
    residualDistribution: DiagnosticsResidualsSchema,
    classification: ClassificationSchema.optional(),
    genuineForecast: DiagnosticsBlockSchema.optional(),
    historicalBacktest: DiagnosticsBlockSchema.nullable().optional(),
    cadenceSplit: DiagnosticsCadenceSplitSchema.nullable().optional(),
    rowCounts: z
      .object({
        resolvedTotal: z.number().int().min(0),
        genuinePregame: z.number().int().min(0),
        seededHindsight: z.number().int().min(0),
      })
      .strict()
      .optional(),
  })
  .strict();

// ----------------------------------------------------------------------------
// 5. cba_cap_sheet.json -> CbaLeagueOverview (lib/cbaTypes.ts)
// ----------------------------------------------------------------------------
export const PlayerContractSchema = z
  .object({
    playerId: z.union([z.string().min(1), z.number().int()]),
    playerName: z.string().min(2),
    position: positionEnum,
    salary2026: nonNeg,
    salary2027: nonNeg,
    salary2028: nonNeg,
    contractType: z.enum(['Guaranteed', 'Player Option', 'Team Option', 'Qualifying Offer', 'Two-Way']),
    notes: z.string().optional(),
  })
  .strict();

export const DeadCapLineSchema = z
  .object({
    playerName: z.string().min(2),
    label: z.string().min(2),
    salary2026: nonNeg,
    salary2027: nonNeg,
    salary2028: nonNeg,
  })
  .strict();

export const FranchiseCbaProfileSchema = z
  .object({
    teamAbbr: teamEnum,
    teamName: z.string().min(2),
    conference: conferenceEnum,
    totalPayroll2026: num.positive().nullable(),
    totalPayroll2027: nonNeg.nullable(),
    totalPayroll2028: nonNeg.nullable(),
    salaryCap: num.positive(),
    luxuryTaxThreshold: num.positive(),
    firstApron: num.positive(),
    secondApron: num.positive(),
    capSpace2026: nonNeg.nullable(),
    taxSpace2026: num.nullable(),
    firstApronSpace2026: num.nullable(),
    secondApronSpace2026: num.nullable(),
    cbaTier: z
      .enum([
        'Under Cap Room',
        'Over Cap (Non-Taxpayer)',
        'Taxpayer (Below Apron 1)',
        'First Apron Team',
        'Second Apron Restricted',
      ])
      .nullable(),
    isRepeaterTax: z.boolean(),
    luxuryTaxBill: nonNeg.nullable(),
    totalFinancialCommitment: num.positive().nullable(),
    projectedCapSpace2027: nonNeg.nullable(),
    projectedCapSpace2028: nonNeg.nullable(),
    handcuffs: z
      .object({
        frozenPick7Years: z.boolean().nullable(),
        noSalaryAggregation: z.boolean().nullable(),
        noCashInTrades: z.boolean().nullable(),
        noTpmle: z.boolean().nullable(),
        tradeSalaryMatchingPct: num.min(100).max(250).nullable(),
        signAndTradeHardCapped: z.boolean().nullable(),
      })
      .strict(),
    contracts: z.array(PlayerContractSchema),
    // optional until a pipeline run has written a payload that carries it
    deadCap: z.array(DeadCapLineSchema).optional(),
  })
  .strict();

export const CbaLeagueOverviewSchema = z
  .object({
    // Written by build_cba_cap_dataset.R for tools/publish_web.R's assertion F
    // (payload provenance). Declared here because this schema is .strict() --
    // without it the stamp would fail contracts and block the publish via
    // assertion G. .datetime() enforces the trailing Z that F's parser needs.
    //
    // .optional() is TRANSITIONAL, not the intended end state. The payload
    // currently on disk predates the stamp, and contracts run against whatever
    // is on disk, so requiring it here would turn assertion G red immediately
    // and block the very publish that would ship the first stamped copy.
    // TODO: drop .optional() once one pipeline run has written a stamped
    // cba_cap_sheet.json -- at that point a missing stamp is a real defect.
    generated_at: z.string().datetime(),
    season: z.string().regex(/^\d{4}-\d{4}$/),
    cbaThresholdSources: z.string().min(2).optional(),
    salaryCap: num.positive(),
    luxuryTaxThreshold: num.positive(),
    firstApron: num.positive(),
    secondApron: num.positive(),
    averagePayroll: num.positive().nullable(),
    totalLeagueTaxRevenue: nonNeg.nullable(),
    secondApronTeamCount: z.number().int().min(0).max(30).nullable(),
    firstApronTeamCount: z.number().int().min(0).max(30).nullable(),
    taxTeamCount: z.number().int().min(0).max(30).nullable(),
    capRoomTeamCount: z.number().int().min(0).max(30).nullable(),
    teams: z.array(FranchiseCbaProfileSchema).length(30),
  })
  .strict();

// ----------------------------------------------------------------------------
// Season-window envelope shared by clutch / defense / play style (lib/seasonWindow.ts)
// ----------------------------------------------------------------------------
const seasonLabel = z.string().regex(/^\d{4}-\d{2}$/);
export const SeasonWindowSchema = z
  .object({
    season: seasonLabel,
    throughDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    generatedAt: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    rapmSeason: seasonLabel.optional(),
    // ZS-1 metadata block (front-office#383); clutch and defense files carry it.
    standard_scores: StandardScoresBlockSchema.optional(),
  })
  .strict();
/** Defense and play style publish ridge RAPM fit on another season, so rapmSeason is required there. */
export const RapmSeasonWindowSchema = SeasonWindowSchema.extend({ rapmSeason: seasonLabel });
/**
 * Clutch adds the defensive-qualification context written by build_clutch_dataset.R (#340):
 * minDefGames = games floor for qualifiedDef, medianTeamGames = league median team games.
 * .optional() is transitional: payloads written before #340 lack both keys.
 */
export const ClutchSeasonWindowSchema = SeasonWindowSchema.extend({
  minDefGames: z.number().int().min(1).optional(),
  medianTeamGames: z.number().int().min(0).optional(),
});

// ----------------------------------------------------------------------------
// 6. clutch_leverage_metrics.json -> ClutchProfile[] (lib/clutchTypes.ts)
// ----------------------------------------------------------------------------
const ShotZoneStatsSchema = z
  .object({ fga: z.number().int().min(0), fgm: z.number().int().min(0), pct })
  .strict();

/** One c-dWPA lens (lib/clutchTypes.ts ClutchDwpaLens); all four fields are null when the sample is too thin. */
const ClutchDwpaLensSchema = z
  .object({ est: num.nullable(), se: nonNeg.nullable(), ciLow: num.nullable(), ciHigh: num.nullable() })
  .strict();

export const ClutchProfileSchema = z
  .object({
    playerId: z.string().regex(/^\d+$/),
    playerName: z.string().min(2),
    team: teamEnum,
    position: positionEnum,
    clutchFga: z.number().int().min(0),
    qualified: z.boolean(),
    // #340 defensive qualification; optional until every published payload carries them.
    clutchGames: z.number().int().min(0).optional(),
    qualifiedDef: z.boolean().optional(),
    clutchRank: z.number().int().min(1).nullable(),
    clutchArchetype: z.string().min(2).nullable(),
    clutchMpg: num.min(0).max(5).nullable(),
    clutchUsgPct: pct.nullable(),
    clutchTsPct: pct.nullable(),
    // True shooting can legitimately exceed 100 on a handful of early-season attempts
    // (free throws and and-ones inflate pts per shot); the full-season bound is 100, so the
    // <=150 bound only exists for tiny early-season samples. null = no box row or no attempts.
    // clutchTsPct needs no such widening: the builder clamps it to [0, 100]. tsDelta is an
    // unbounded difference, so it already tolerates a >100 baseline.
    baseTsPct: num.min(0).max(150).nullable(),
    tsDelta: num.nullable(),
    usciScore: num.min(0).max(150).nullable(),
    unassistedFgmPct: pct.nullable(),
    clutchPpp: nonNeg.nullable(),
    tovFragility: num.nullable(),
    cDwpa: num.nullable(),
    cDwpaEvent: ClutchDwpaLensSchema.optional(),
    cDwpaOnCourt: ClutchDwpaLensSchema.optional(),
    cDwpaHybrid: ClutchDwpaLensSchema.optional(),
    shotBreakdown: z
      .object({
        totalClutchFga: z.number().int().min(0),
        rim: ShotZoneStatsSchema,
        mid: ShotZoneStatsSchema,
        three: ShotZoneStatsSchema,
      })
      .strict(),
    // ZS-1 percentile and z fields (front-office#383); optional, null unless ranked.
    ...camelScoreFields(CLUTCH_SS_STATS),
  })
  .strict();

// ----------------------------------------------------------------------------
// 7. coaching_metrics.json -> CoachingStaffMetric[] (lib/coachingTypes.ts)
// ----------------------------------------------------------------------------
export const CoachingStaffMetricSchema = z
  .object({
    teamAbbr: teamEnum,
    teamName: z.string().min(2),
    metrics: z
      .object({
        coachImpactRating: pct.nullable(),
        talentExpectedWins: wins,
        actualProjectedWins: wins,
        coachingWinsAdded: num,
        atoOffensivePpp: num.positive().nullable(),
        atoDefensivePppAllowed: num.positive().nullable(),
        challengeSuccessRate: prob.nullable(),
        atoOffPossessions: z.number().int().min(0),
        atoDefPossessions: z.number().int().min(0),
        challengeAttempts: z.number().int().min(0),
      })
      .strict(),
    radarPercentiles: z
      .object({
        atoMastery: pct.nullable(),
        tacticalInnovation: pct,
        rotationEfficiency: pct,
        inGameWpa: pct.nullable(),
        playerDevelopment: pct,
      })
      .strict(),
    // Per-field provenance emitted by build_coaching_dataset.R.
    provenance: z
      .object({
        atoMetrics: provenanceTag,
        challengeMetrics: provenanceTag,
        coachingWinsAdded: provenanceTag,
        // Season span the observed_pbp fields were measured over, e.g. '2025-2026'.
        // Omitted entirely when nothing on the card is observed, so optional.
        observedSeasons: seasonSpan.nullable().optional(),
        generatedAt: z.string().min(10),
      })
      .strict(),
  })
  .strict();

// ----------------------------------------------------------------------------
// 8. defensive_metrics.json -> DefensiveProfile[] (lib/defenseTypes.ts)
// ----------------------------------------------------------------------------
export const DefensiveProfileSchema = z
  .object({
    playerId: z.string().regex(/^\d+$/),
    playerName: z.string().min(2),
    team: teamEnum,
    position: positionEnum,
    projMpg: num.min(0).max(48),
    defensiveRole: z.string().min(2).nullable(),
    versatilityScore: pct.nullable(),
    // Measured rim-share shift, percentage points (front-office#336); null when hidden.
    rimDeterrenceIndex: num.min(-100).max(100).nullable(),
    rimDeterrenceIndexStatus: z.enum(['ranked', 'early_read', 'hidden']),
    rimDeterrenceIndexSample: z.number().int().nonnegative(),
    poaNavigation: pct.nullable(),
    dRapm: num.nullable(),
    dRapmStatus: z.enum(['ranked', 'early_read', 'hidden']),
    dRapmSample: z.number().int().nonnegative(),
    // Sample of versatilityScore and poaNavigation (front-office#383); files
    // built before it was added do not carry it.
    matchupEvents: z.number().int().nonnegative().optional(),
    matchupDist: z
      .object({ pgPct: pct, sgPct: pct, sfPct: pct, pfPct: pct, cPct: pct })
      .strict()
      .nullable(),
    // ZS-1 percentile and z fields (front-office#383); optional, null unless ranked.
    ...camelScoreFields(DEFENSE_SS_STATS),
  })
  .strict();

// ----------------------------------------------------------------------------
// 9. player_dna_profiles.json -> PlayerDnaProfile[] (lib/playerDnaTypes.ts)
// ----------------------------------------------------------------------------
export const PlayerDnaProfileSchema = z
  .object({
    playerId: z.string().regex(/^\d+$/),
    playerName: z.string().min(2),
    team: teamEnum,
    position: positionEnum,
    archetype: z.string().min(2).nullable(),
    projPts: nonNeg,
    projReb: nonNeg,
    projAst: nonNeg,
    projMpg: num.min(0).max(48),
    overallRating: pct.nullable(),
    manifoldX: num.nullable(),
    manifoldY: num.nullable(),
    skillVector: z
      .object({
        rim_fg: pct.nullable(), dunks: pct.nullable(), paint_touches: pct.nullable(), cns_3p: pct.nullable(), pullup_3p: pct.nullable(), ft_pct: pct.nullable(),
        ast_pct: pct.nullable(), tov_control: pct.nullable(), drive_ast: pct.nullable(), switchability: pct.nullable(),
        rim_protection: pct.nullable(), perimeter_havoc: pct.nullable(), d_rapm: pct.nullable(), oreb: pct.nullable(), dreb: pct.nullable(),
      })
      .strict(),
    categoryScores: z
      .object({
        finishing: pct.nullable(), shooting: pct.nullable(), playmaking: pct.nullable(),
        defense: pct.nullable(), rebounding: pct.nullable(),
      })
      .strict(),
    peerComps: z
      .array(
        z
          .object({
            compName: z.string().min(2),
            playerId: z.string().min(1),
            era: seasonLabel,
            archetype: z.string().min(2),
            position: z.string().min(1),
            similarityPct: pct,
            keySharedTrait: z.string().min(2),
          })
          .strict(),
      )
      .max(5),
  })
  .strict();

// ----------------------------------------------------------------------------
// 10. offseason_draft.json -> RookieDraftProfile[] (lib/offseasonTypes.ts)
// ----------------------------------------------------------------------------
export const RookieDraftProfileSchema = z
  .object({
    round: z.union([z.literal(1), z.literal(2)]),
    pick: z.number().int().min(1).max(60),
    player_name: z.string().min(2),
    original_team: teamEnum.optional(),
    team: teamEnum,
    position: granularPosition,
    school_or_club: z.string().min(2),
    height: z.string().regex(/^\d'\d{1,2}"?$/),
    archetype: z.string().min(2),
    projected_bpm_prior: num,
    projected_mpg: num.min(0).max(48),
    upside_tier: z.enum(['Franchise Pillar', 'Core Starter', 'Specialist', 'Developmental']),
    trade_note: z.string().nullable().optional(),
    strengths: z.array(z.string().min(2)).min(1),
    swing_skills: z.array(z.string().min(2)).min(1),
    comp: z.string().min(2),
  })
  .strict();

// ----------------------------------------------------------------------------
// 11. offseason_teams.json -> TeamOffseasonProfile[] (lib/offseasonTypes.ts)
// ----------------------------------------------------------------------------
const TeamTxSummarySchema = z
  .object({
    name: z.string().min(2),
    type: z.enum(['trade', 'free_agency', 'draft']),
    bpm: num,
    pos: positionEnum,
  })
  .strict();

export const TeamOffseasonProfileSchema = z
  .object({
    team: teamEnum,
    team_name: z.string().min(2),
    conference: conferenceEnum,
    division: divisionEnum,
    baseline_wins: wins,
    projected_wins_with_moves: wins,
    net_wins_change: num,
    net_bpm_added: num,
    roster_continuity_pct: prob,
    grade: z.enum(['A+', 'A', 'A-', 'B+', 'B', 'B-', 'C+', 'C', 'C-', 'D+', 'D']),
    strategic_posture: z.string().min(2),
    additions: z.array(TeamTxSummarySchema),
    departures: z.array(TeamTxSummarySchema),
    draft_picks: z.array(
      z
        .object({
          name: z.string().min(2),
          pick: z.number().int().min(1).max(60),
          school: z.string().min(2),
          archetype: z.string().min(2),
        })
        .strict(),
    ),
    offseason_verdict: z.string().min(5),
  })
  .strict();

// ----------------------------------------------------------------------------
// 12. offseason_transactions.json -> OffseasonTransaction[] (lib/offseasonTypes.ts)
// ----------------------------------------------------------------------------
export const OffseasonTransactionSchema = z
  .object({
    id: z.string().min(1),
    type: z.enum(['trade', 'free_agency', 'draft']),
    date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    player_name: z.string().min(2),
    player_id: z.string().regex(/^\d+$/).optional(),
    position: granularPosition,
    from_team: teamEnum.optional(),
    to_team: teamEnum,
    contract_terms: z.string().min(2).optional(),
    draft_pick: z
      .object({
        round: z.union([z.literal(1), z.literal(2)]),
        pick: z.number().int().min(1).max(60),
        school_or_club: z.string().min(2),
      })
      .strict()
      .optional(),
    trade_details: z
      .object({
        counterparts_received: z.array(z.string()).optional(),
        draft_assets: z.array(z.string()).optional(),
      })
      .strict()
      .optional(),
    player_bpm: num,
    player_pts: nonNeg,
    player_reb: nonNeg,
    player_ast: nonNeg,
    projected_minutes: num.min(0).max(48),
    delta_net_rating: num,
    delta_projected_wins: num,
    impact_tier: z.enum(['superstar', 'starter', 'rotation', 'depth', 'prospect']),
    fit_score: pct,
    age: z.number().int().min(18).max(45),
    headline: z.string().min(5),
    analysis: z
      .object({
        summary: z.string().min(5),
        offensive_impact: z.string().min(5),
        defensive_impact: z.string().min(5),
        risk_factor: z.string().min(5),
      })
      .strict(),
  })
  .strict();

// ----------------------------------------------------------------------------
// 13. playoff_series_matchups.json -> PlayoffMatchupsCatalog (lib/playoffTypes.ts)
// ----------------------------------------------------------------------------
const tacticalFill = z.enum(['league_median', 'scale_midpoint', 'unweighted_mean']).optional();

const PlayoffPlayerSchema = z
  .object({
    // null when the player is not matched to the roster cache (#283).
    playerId: z.union([z.string().min(1), z.number().int()]).nullable(),
    playerName: z.string().min(2),
    position: positionEnum.nullable(),
    regularMpg: num.min(0).max(48),
    playoffMpg: num.min(0).max(48),
    pts: nonNeg,
    reb: nonNeg,
    ast: nonNeg,
    praZscore: num,
    role: z.enum(['Starter', 'Sixth Man', 'Rotation Bench']),
  })
  .strict();

export const TeamPlayoffProfileSchema = z
  .object({
    teamAbbr: teamEnum,
    teamName: z.string().min(2),
    conference: conferenceEnum,
    regularWins: wins,
    regularNetRtg: num,
    playoffNetRtg: num,
    top3TalentBump: num,
    tacticalRatings: z
      .object({
        perimeterCreation: pct,
        dropVulnerability: pct,
        interiorDominance: pct,
        switchability: pct,
        clutchExecution: pct,
      })
      .strict(),
    // Ratings that are fills, by name -> fill method; {} when all were measured (#283).
    tacticalInputsFilled: z
      .object({
        perimeterCreation: tacticalFill,
        dropVulnerability: tacticalFill,
        interiorDominance: tacticalFill,
        switchability: tacticalFill,
        clutchExecution: tacticalFill,
      })
      .strict(),
    rotation: z.array(PlayoffPlayerSchema).length(8),
  })
  .strict();

export const PlayoffSeriesMatchupResultSchema = z
  .object({
    teamA: teamEnum,
    teamB: teamEnum,
    hcaTeam: teamEnum,
    ratingDiffRaw: num,
    tacticalMismatchAdjustment: num,
    netRatingMargin: num,
    winProbA: prob,
    winProbB: prob,
    avgGames: num.min(4).max(7),
    sweepProb: pct,
    gameDistributions: z
      .array(
        z
          .object({ games: z.number().int().min(4).max(7), winner: teamEnum, probPct: pct })
          .strict(),
      )
      .length(8),
    tacticalEdges: z.array(
      z
        .object({
          title: z.string().min(2),
          advantageTeam: teamEnum,
          description: z.string().min(5),
          deltaMargin: num,
        })
        .strict(),
    ),
  })
  .strict();

export const PlayoffMatchupsCatalogSchema = z
  .object({
    // Written by playoff_simulator.R for tools/publish_web.R's assertion F
    // (payload provenance). Declared here because this schema is .strict() --
    // without it the stamp would fail contracts and block the publish via
    // assertion G. .datetime() enforces the trailing Z that F's parser needs.
    //
    // .optional() is TRANSITIONAL, same as the other generated_at fields in
    // this file. The payload on disk predates the stamp, and contracts run
    // against whatever is on disk, so requiring it now turns assertion G red
    // before any run can ship a stamped copy.
    // TODO: drop .optional() once one pipeline run has written a stamped
    // playoff_series_matchups.json.
    generated_at: z.string().datetime(),
    teams: z.record(teamEnum, TeamPlayoffProfileSchema),
    sampleMatchups: z.array(PlayoffSeriesMatchupResultSchema).min(1),
  })
  .strict();

// ----------------------------------------------------------------------------
// 14/15/16. shots_index.json, shots_metadata.json, shots/<id>.json (lib/shotTypes.ts)
// ----------------------------------------------------------------------------
export const PlayerCatalogEntrySchema = z
  .object({
    player_id: z.string().regex(/^\d+$/),
    player_name: z.string().min(2),
    team: teamEnum,
    total_shots: z.number().int().positive(),
  })
  .strict();

export const ShotsMetadataSchema = z
  .object({
    generated_at: z.string().datetime().optional(),
    updated_at: z.string().datetime(),
    through_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable().optional(),
    total_shots_sampled: z.number().int().positive(),
    source_season_label: seasonSpan,
    league_averages: z
      .array(
        z
          .object({
            zone: shotZoneEnum,
            total_fga: z.number().int().positive(),
            total_fgm: z.number().int().min(0),
            lg_fg_pct: prob,
          })
          .strict(),
      )
      .length(14),
    zones: z.array(shotZoneEnum).length(14),
  })
  .strict();

export const ShotRecordSchema = z
  .object({
    x: num.min(-25).max(25),
    y: num.min(0).max(47),
    dist: num.min(0).max(60),
    val: z.union([z.literal(2), z.literal(3)]),
    made: z.boolean(),
    zone: shotZoneEnum,
    type: z.string().min(1),
    period: z.number().int().min(1).max(10),
    clock: z.string().regex(/^\d{1,2}:\d{1,2}(\.\d+)?$/),
  })
  .strict();

export const PlayerShotDataSchema = z
  .object({
    player_id: z.string().regex(/^\d+$/),
    player_name: z.string().min(2),
    team: teamEnum,
    total_shots: z.number().int().positive(),
    shots: z.array(ShotRecordSchema).min(1),
  })
  .strict();

// ----------------------------------------------------------------------------
// Shared Phase 2 explainability schemas (lib/gameDetailTypes.ts)
// ----------------------------------------------------------------------------
const matchupLogSourceEnum = z.enum(['LOGGED_PREGAME', 'BACKTEST_PREWEEK', 'BACKTEST_SEEDED']);

export const MarginWaterfallStepSchema = z
  .object({
    key: z.enum(['bottom_up', 'rapm', 'shot_fatigue', 'embeddings', 'home_court', 'schedule', 'rounding']),
    label: z.string().min(1),
    points: num,
    detail: z.string().nullable(),
  })
  .strict();

export const EnteringBaselineSchema = z
  .object({
    teamAbbr: teamEnum,
    prior_games_n: z.number().int().min(0),
    factors: z.array(
      z
        .object({
          key: z.string().min(1),
          entering: num.nullable(),
          realized: num.nullable(),
          difference: num.nullable(),
        })
        .strict(),
    ),
  })
  .strict();

export const XgboostShapFactorKeySchema = z.enum([
  'diff_roll_pts',
  'diff_roll_efg',
  'diff_roll_ts',
  'diff_roll_tovp',
  'diff_roll_oreb',
  'diff_roll_dreb',
  'diff_roll_ast',
  'diff_roll_stl',
  'diff_roll_blk',
  'diff_days_rest',
  'diff_fatigue_index',
  'diff_is_b2b',
  'style_similarity',
]);

export const XgboostShapFactorSchema = z
  .object({
    feature: XgboostShapFactorKeySchema,
    label: z.string().min(1),
    feature_value: num,
    z_score: num,
    shap_log_odds: num,
    shap_prob_approx: num,
  })
  .strict();

export const XgboostShapPayloadSchema = z
  .object({
    model_id: z.literal('xgboost_feature_fusion_v1'),
    model_label: z.string().min(1),
    train_seasons_label: z.string().min(1),
    window_games: z.number().int().positive(),
    away_prior_games_n: z.number().int().min(0),
    home_prior_games_n: z.number().int().min(0),
    base_value_log_odds: num,
    total_log_odds: num,
    predicted_home_win_prob: prob,
    factors: z.array(XgboostShapFactorSchema),
  })
  .strict();

export const GameExplainabilityPayloadSchema = z
  .object({
    projection_basis: z.enum(['primary_ensemble', 'logged_model_margin', 'margin_from_logged_win_prob']).nullable(),
    predicted_margin: num.nullable(),
    predicted_home_win_prob: prob.nullable(),
    sigma_game: num.positive().nullable(),
    margin_waterfall: z.array(MarginWaterfallStepSchema).nullable(),
    schedule_context_available: z.boolean().nullable().optional(),
    logged_forecast: z
      .object({
        prediction_timestamp: z.string().min(1),
        log_source: matchupLogSourceEnum,
        brier_component: num.nullable(),
        log_loss_component: num.nullable(),
      })
      .strict()
      .nullable(),
    entering_baselines: z.array(EnteringBaselineSchema).nullable(),
    xgboost_shap: XgboostShapPayloadSchema.nullable().optional(),
  })
  .strict();

// web/public/data/explainability/<game_id>.json -> GameExplainabilityEnvelope
// (issue #147): one file per game WITHOUT a detail file.
export const GameExplainabilityEnvelopeSchema = z
  .object({
    schema_version: z.literal('1.0'),
    game_id: z.string().regex(/^\d+$/),
    generated_at: z.string().datetime(),
    data: GameExplainabilityPayloadSchema,
  })
  .strict();

// ----------------------------------------------------------------------------
// 14. matchups_slates.json -> MatchupsDataset (lib/matchupTypes.ts)
// ----------------------------------------------------------------------------
export const ProjectionBasisSchema = z.enum([
  'logged_model_margin',
  'margin_from_logged_win_prob',
  'primary_ensemble',
  'team_rating_differential',
]);

export const MatchupGameSchema = z
  .object({
    game_id: z.string().min(1),
    slate: z.number().int().positive(),
    game_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    weekday: z.string().min(2),
    season: z.number().int().positive(),
    home_team: teamEnum,
    away_team: teamEnum,
    home_team_name: z.string().min(1),
    away_team_name: z.string().min(1),
    is_completed: z.boolean(),
    has_projection: z.boolean(),
    projection_basis: ProjectionBasisSchema.nullable(),
    predicted_margin: num.nullable(),
    predicted_home_win_prob: num.min(0).max(1).nullable(),
    predicted_away_win_prob: num.min(0).max(1).nullable(),
    predicted_winner: teamEnum.nullable(),
    home_score: z.number().int().nullable(),
    away_score: z.number().int().nullable(),
    actual_margin: z.number().int().nullable(),
    actual_winner: teamEnum.nullable(),
    prediction_correct: z.boolean().nullable(),
    has_box_score: z.boolean(),
    has_game_detail: z.boolean(),
    has_explainability: z.boolean(),
    log_source: matchupLogSourceEnum.nullable().optional(),
    // The pipeline omits these three on an ordinary game. The results refresh
    // (tools/refresh_live_results.R) reads the file into a data frame and writes
    // it back with na = "null", so once any game has them every other game
    // carries them as null (first seen 2026-12-11). Null means the same as
    // absent: an ordinary game.
    neutral_site: z.literal(true).nullable().optional(),
    counts_in_standings: z.literal(false).nullable().optional(),
    game_note: z.string().min(1).nullable().optional(),
  })
  .strict();

export const MatchupSlateSchema = z
  .object({
    slate: z.number().int().positive(),
    label: z.string().min(1),
    start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    end_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    status: z.enum(['past', 'active', 'future']),
    games_total: z.number().int().min(0),
    logged_projection_total: z.number().int().min(0),
    ratings_projection_total: z.number().int().min(0),
    ensemble_projection_total: z.number().int().min(0).optional(),
    graded_total: z.number().int().min(0),
    correct_total: z.number().int().min(0),
    accuracy_pct: num.min(0).max(100).nullable(),
  })
  .strict();

export const MatchupsDatasetSchema = z
  .object({
    season: z.number().int().positive(),
    season_label: seasonSpan,
    generated_at: z.string().datetime(),
    slate_granularity: z.literal('week_of_season'),
    season_start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    season_end_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    schedule_source: z.string().min(1),
    active_slate: z.number().int().positive(),
    available_slates: z.array(z.number().int().positive()),
    total_games: z.number().int().positive(),
    completed_games: z.number().int().min(0),
    pending_games: z.number().int().min(0),
    games_with_projection: z.number().int().min(0),
    games_without_projection: z.number().int().min(0),
    games_logged_basis: z.number().int().min(0),
    games_ratings_basis: z.number().int().min(0),
    games_ensemble_basis: z.number().int().min(0).optional(),
    ratings_source: z.string().min(1),
    rating_match_rate_pct: num.min(0).max(100),
    logged_predictions_in_season: z.number().int().min(0),
    logged_predictions_matched: z.number().int().min(0),
    join_match_rate_pct: num.min(0).max(100),
    graded_games_available: z.boolean(),
    grading_state: z.enum(['graded', 'no_games_graded_yet']),
    slates: z.array(MatchupSlateSchema),
    matchups: z.array(MatchupGameSchema),
  })
  .strict();

// ----------------------------------------------------------------------------
// 15. games/<game_id>.json -> GameDetailEnvelope (lib/gameDetailTypes.ts)
// ----------------------------------------------------------------------------
export const GameTeamSummarySchema = z
  .object({
    teamAbbr: teamEnum,
    teamName: z.string().min(1),
    score: z.number().int().min(0).nullable(),
    is_winner: z.boolean().nullable(),
  })
  .strict();

export const EfficiencyFactorItemSchema = z
  .object({
    key: z.enum(['efg_pct', 'ts_pct', 'tov_pct', 'oreb_pct', 'fta_rate', 'ortg', 'drtg', 'pace']),
    label: z.string().min(1),
    away_value: num.nullable(),
    home_value: num.nullable(),
    unit: z.enum(['pct', 'per100fga', 'per100poss', 'poss48']),
    higher_is_better: z.boolean().nullable(),
    description: z.string().min(1),
  })
  .strict();

export const ContextSplitItemSchema = z
  .object({
    key: z.string().min(1),
    label: z.string().min(1),
    away_value: num.nullable(),
    home_value: num.nullable(),
  })
  .strict();

export const TeamBoxTotalsSchema = z
  .object({
    minutes: nonNeg,
    points: z.number().int().min(0),
    fgm: z.number().int().min(0),
    fga: z.number().int().min(0),
    fg_pct: pct.nullable(),
    fg3m: z.number().int().min(0),
    fg3a: z.number().int().min(0),
    fg3_pct: pct.nullable(),
    ftm: z.number().int().min(0),
    fta: z.number().int().min(0),
    ft_pct: pct.nullable(),
    oreb: z.number().int().min(0),
    dreb: z.number().int().min(0),
    reb: z.number().int().min(0),
    ast: z.number().int().min(0),
    stl: z.number().int().min(0),
    blk: z.number().int().min(0),
    tov: z.number().int().min(0),
    team_tov: z.number().int().min(0),
    total_tov: z.number().int().min(0),
    pf: z.number().int().min(0),
    efg_pct: num.gt(0).max(150).nullable(),
    ts_pct: num.gt(0).max(150).nullable(),
    possessions_est: num.positive().nullable(),
    ortg: num.positive().nullable(),
    drtg: num.positive().nullable(),
    pace: num.positive().nullable(),
  })
  .strict();

export const PlayerBoxRowSchema = z
  .object({
    playerId: z.string().min(1),
    playerName: z.string().min(1),
    short_name: z.string().min(1),
    jersey: z.string().min(1).nullable(),
    position: z.string().min(1).nullable(),
    starter: z.boolean(),
    minutes: nonNeg,
    points: z.number().int().min(0),
    oreb: z.number().int().min(0),
    dreb: z.number().int().min(0),
    reb: z.number().int().min(0),
    ast: z.number().int().min(0),
    stl: z.number().int().min(0),
    blk: z.number().int().min(0),
    tov: z.number().int().min(0),
    pf: z.number().int().min(0),
    plus_minus: num.nullable(),
    fgm: z.number().int().min(0),
    fga: z.number().int().min(0),
    fg_pct: pct.nullable(),
    fg3m: z.number().int().min(0),
    fg3a: z.number().int().min(0),
    fg3_pct: pct.nullable(),
    ftm: z.number().int().min(0),
    fta: z.number().int().min(0),
    ft_pct: pct.nullable(),
    efg_pct: num.min(0).max(150).nullable(),
    ts_pct: num.min(0).max(150).nullable(),
    game_score: num,
  })
  .strict();

export const InactivePlayerRowSchema = z
  .object({
    playerId: z.string().min(1),
    playerName: z.string().min(1),
    position: z.string().min(1).nullable(),
    reason: z.string().min(1).nullable(),
  })
  .strict();

export const TopPerformerItemSchema = z
  .object({
    teamAbbr: teamEnum,
    playerId: z.string().min(1),
    playerName: z.string().min(1),
    points: z.number().int().min(0),
    reb: z.number().int().min(0),
    ast: z.number().int().min(0),
    game_score: num,
  })
  .strict();

export const GameFlowPayloadSchema = z
  .object({
    linescore: z
      .object({
        periods: z.array(z.string().min(1)),
        away_period_pts: z.array(z.number().int().min(0)),
        home_period_pts: z.array(z.number().int().min(0)),
      })
      .strict(),
    largest_lead_home: z.number().int().min(0),
    largest_lead_away: z.number().int().min(0),
    lead_changes: z.number().int().min(0),
    times_tied: z.number().int().min(0),
    timeline: z.array(
      z
        .object({
          elapsed_sec: nonNeg,
          period: z.number().int().positive(),
          home_score: z.number().int().min(0),
          away_score: z.number().int().min(0),
          margin: z.number().int(),
          model_home_win_prob: prob.nullable(),
        })
        .strict(),
    ),
  })
  .strict();

export const GameBoxScoreSchema = z
  .object({
    away_totals: TeamBoxTotalsSchema,
    home_totals: TeamBoxTotalsSchema,
    away_players: z.array(PlayerBoxRowSchema),
    home_players: z.array(PlayerBoxRowSchema),
    away_inactive: z.array(InactivePlayerRowSchema),
    home_inactive: z.array(InactivePlayerRowSchema),
    top_performers: z.array(TopPerformerItemSchema),
  })
  .strict();

export const GameDetailPayloadSchema = z
  .object({
    game_id: z.string().min(1),
    slate: z.number().int().positive(),
    slate_label: z.string().min(1),
    game_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    weekday: z.string().min(2),
    is_completed: z.boolean(),
    has_box_score: z.boolean(),
    away_team: GameTeamSummarySchema,
    home_team: GameTeamSummarySchema,
    efficiency_factors: z.array(EfficiencyFactorItemSchema).nullable(),
    context_splits: z.array(ContextSplitItemSchema).nullable(),
    box_score: GameBoxScoreSchema.nullable(),
    explainability: GameExplainabilityPayloadSchema.nullable(),
    game_flow: GameFlowPayloadSchema.nullable(),
  })
  .strict();

export const GameDetailEnvelopeSchema = z
  .object({
    schema_version: z.literal('1.0'),
    generated_at: z.string().datetime(),
    sport: z.enum(['nba', 'wnba', 'nfl', 'mlb']),
    endpoint: z.literal('game_detail'),
    season: z.number().int().positive(),
    season_label: seasonSpan,
    source: z.string().min(1).optional(),
    data: GameDetailPayloadSchema,
  })
  .strict();

// ---------------------------------------------------------------------------
// momentum_methodology.json (lib/momentumMethodologyTypes.ts): the momentum
// measures study results plus provenance, written by
// tools/publish_momentum_methodology.R. Read by /momentum/methodology.
// ---------------------------------------------------------------------------
const mmInterval = z
  .tuple([num, num])
  .refine(([lo, hi]) => lo <= hi, 'interval low must not exceed high');
const mmId = z.string().regex(/^[a-z0-9_]+$/);
const mmFeatureId = z.string().regex(/^[a-z0-9_]+__[a-z0-9_]+$/);
const mmSeasonLabel = z.string().regex(/^\d{4}-\d{2}$/);
const mmIsoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);
const mmVerdict = z.enum(['kept', 'discarded', 'inconclusive']);
const mmWeights = z.object({ form: prob, trend: prob, elo: prob }).strict();
const mmDelta = z
  .object({ delta: num, ci_lo: num, ci_hi: num })
  .strict()
  .refine((d) => d.ci_lo <= d.ci_hi, 'ci_lo must not exceed ci_hi');
const mmFlatness = z
  .object({ within_ci_of_best: z.number().int().nonnegative(), of: z.number().int().positive() })
  .strict()
  .refine((f) => f.within_ci_of_best <= f.of, 'within_ci_of_best cannot exceed of');
const mmCount = z.number().int().nonnegative();
const mmFamilyGroup = z.union([mmId, z.array(mmId).min(1)]);
const mmClusterGroup = z.union([mmFeatureId, z.array(mmFeatureId).min(1)]);

export const MmSingleFeatureResultSchema = z
  .object({
    feature: mmFeatureId,
    series: mmId,
    measure: mmId,
    target: mmId,
    incremental_ic: num,
    ic_metric: z.string().min(1),
    r2_gain: num,
    gain_metric: z.string().min(1),
    ci_95: mmInterval,
    fdr_q_value: prob,
    p_value: prob,
    n: z.number().int().positive(),
    missing_count: mmCount,
    verdict: mmVerdict,
    reason: z.string().min(1),
  })
  .strict();

const mmFold = z
  .object({
    held_out: mmSeasonLabel,
    series: z.array(mmId).min(1),
    measures: z.array(mmId).min(1),
    ridge_alpha: num.positive(),
    top6_series: z.array(mmId).min(1),
    top6_measures: z.array(mmId).min(1),
    inner_r2_gain: num,
    held_out_r2_gain: num,
    held_out_rows: z.number().int().positive(),
  })
  .strict();
const mmComparison = z.object({ r2_gain: num, ci: mmInterval, ic: num }).strict();
const mmStability = z
  .object({
    series_counts: z.record(mmCount),
    measure_counts: z.record(mmCount),
    series_family_counts: z.record(mmCount),
    measure_family_counts: z.record(mmCount),
    distinct_combinations: mmCount,
    combination_counts: z.record(mmCount),
    folds_needed: mmCount,
    stable_exact: z.boolean(),
    stable_family: z.boolean(),
    seasons_with_positive_gain: mmCount,
    of_seasons: z.number().int().positive(),
  })
  .strict();
const mmByFoldWeights = z.record(mmSeasonLabel, mmWeights);
const mmHoldoutCell = z
  .object({
    target: mmId,
    rows: mmCount,
    teams: mmCount.optional(),
    best_weights: mmWeights.optional(),
    current_r2_gain: num.optional(),
    best_r2_gain: num.optional(),
    result: z.string().min(1),
  })
  .strict();

export const MmBlendWindowSchema = z
  .object({
    window: z.number().int().positive(),
    target: mmId,
    rows: z.number().int().positive(),
    current_weights: mmWeights,
    current_r2_gain: num,
    current_incremental_ic: num,
    best_weights: mmWeights,
    best_r2_gain: num,
    best_incremental_ic: num,
    best_vs_current: mmDelta,
    flatness: mmFlatness,
    loso_selected: z.object({ weights_by_fold: mmByFoldWeights, r2_gain: num, vs_current: mmDelta }).strict(),
    nonnegative_regression: z.object({ weights_by_fold: mmByFoldWeights, r2_gain: num, vs_current: mmDelta }).strict(),
    component_alone_r2_gain: z.object({ form: num, trend: num, elo: num }).strict(),
    next5: z
      .object({ current_r2_gain: num, best_weights: mmWeights, best_r2_gain: num, best_vs_current: mmDelta })
      .strict(),
    residual_small_sample_check: z
      .object({
        label: z.string().min(1),
        rows: mmCount,
        teams: mmCount,
        ic_current_4: num.optional(),
        ic_current_3_no_residual: num.optional(),
        ic_residual_alone: num.optional(),
        ic_4_minus_3: mmDelta.optional(),
      })
      .strict(),
    trend_swap: z
      .object({
        feature: mmFeatureId,
        rows: z.number().int().positive(),
        best_3_component_on_same_rows: z.object({ weights: mmWeights, r2_gain: num }).strict(),
        swap: z
          .object({
            weights: z.record(prob),
            r2_gain: num,
            vs_best_3_component: mmDelta,
            loso_selected_vs_current_swap: mmDelta.optional(),
          })
          .strict(),
        join: z
          .object({
            weights: z.record(prob),
            r2_gain: num,
            vs_best_3_component: mmDelta,
            flatness: mmFlatness.optional(),
          })
          .strict(),
      })
      .strict(),
    sensitivity_without_2019_20_2020_21: z
      .object({
        best_weights: mmWeights,
        current_r2_gain: num,
        best_vs_current: mmDelta,
        loso_selected_vs_current: mmDelta,
      })
      .strict(),
    recommendation: z.string().min(1),
  })
  .strict();

export const MomentumMethodologySchema = z
  .object({
    source_commit: z.string().regex(/^[0-9a-f]{40}$/),
    source_sha256: z.string().regex(/^[0-9a-f]{64}$/),
    published_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    study: z
      .object({
        title: z.string().min(1),
        run_date: mmIsoDate,
        seasons: z
          .array(
            z
              .object({
                season: mmSeasonLabel,
                hoopr_season: z.number().int(),
                role: z.string().min(1),
                games: z.number().int().positive(),
                team_games: z.number().int().positive(),
                teams: z.number().int().positive(),
                first: mmIsoDate,
                last: mmIsoDate,
                neutral_games: mmCount,
              })
              .strict(),
          )
          .min(1),
        holdout: z.string().min(1),
        protocol: z.array(z.string().min(1)).min(1),
        seeds: z.object({ study: z.number().int(), permutation: z.number().int(), bootstrap: z.string().min(1) }).strict(),
        runtime_minutes: num.positive(),
        permutation_minutes: num.positive(),
      })
      .strict(),
    targets: z.array(z.object({ id: mmId, definition: z.string().min(1), primary: z.boolean() }).strict()).min(1),
    measures: z
      .array(
        z
          .object({
            id: mmId,
            name: z.string().min(1),
            field_of_origin: z.string().min(1),
            forward_only_definition: z.string().min(1),
          })
          .strict(),
      )
      .min(1),
    series: z.array(z.object({ id: mmId, name: z.string().min(1), definition: z.string().min(1) }).strict()).min(1),
    single_feature_results: z.array(MmSingleFeatureResultSchema).min(1),
    single_feature_sensitivity_primary: z.array(
      z
        .object({
          feature: mmFeatureId,
          r2_gain: num,
          ci_95: mmInterval,
          fdr_q_value: prob,
          n: z.number().int().positive(),
          verdict: mmVerdict,
        })
        .strict(),
    ),
    families: z
      .object({
        feature_clusters_abs_r_0_7: z.array(mmClusterGroup),
        measure_families: z.array(mmFamilyGroup),
        series_families: z.array(mmFamilyGroup),
        measure_mean_abs_r: z.record(z.array(prob)),
        series_mean_abs_r: z.record(z.array(prob)),
      })
      .strict(),
    combination_search: z
      .object({
        target: mmId,
        rows: z.number().int().positive(),
        folds: z.array(mmFold).min(1),
        pooled_r2_gain: num,
        pooled_ci_95: mmInterval,
        pooled_incremental_ic: num,
        comparisons: z.record(mmComparison),
        combination_vs_board_score: z.object({ r2_gain: num, ci_95: mmInterval }).strict(),
        greedy_selected_by_fold: z.record(mmSeasonLabel, z.array(mmFeatureId)),
        elastic_net_nonzero_by_fold: z.record(mmSeasonLabel, mmCount),
        selection_stability: mmStability,
        permutation: z
          .object({
            runs: z.number().int().positive(),
            p95: num,
            mean: num,
            max: num,
            share_at_or_above_real: prob,
            minutes: num.positive(),
          })
          .strict(),
        final_choice: z
          .object({
            series: z.array(mmId).min(1),
            measures: z.array(mmId).min(1),
            ridge_alpha: num.positive(),
            inner_r2_gain: num,
            tied_with_best_within_ci: mmCount,
            of_combinations: z.number().int().positive(),
          })
          .strict(),
        reliability_checks: z.record(z.boolean()),
        final_verdict: z.string().min(1),
        sensitivity_without_2019_20_2020_21: z
          .object({
            rows: z.number().int().positive(),
            folds: z.array(mmFold).min(1),
            pooled_r2_gain: num,
            pooled_ci_95: mmInterval,
            comparisons: z.record(z.object({ r2_gain: num, ic: num, ci: mmInterval.optional() }).strict()),
            selection_stability: mmStability,
          })
          .strict(),
      })
      .strict(),
    blend_weights: z.array(MmBlendWindowSchema).min(1),
    holdout: z
      .object({
        note: z.string().min(1),
        part_a: z
          .object({
            choice: z
              .object({
                series: z.array(mmId).min(1),
                measures: z.array(mmId).min(1),
                ridge_alpha: num.positive(),
                reliable: z.boolean(),
              })
              .strict(),
            primary: mmHoldoutCell,
            next5: mmHoldoutCell,
          })
          .strict(),
        part_b: z.record(z.string().regex(/^w\d+$/), z.record(mmId, mmHoldoutCell)),
      })
      .strict(),
    limits: z.array(z.string().min(1)).min(1),
  })
  .strict();

// ---------------------------------------------------------------------------
// leader_methodology.json (lib/leaderMethodologyTypes.ts)
// ---------------------------------------------------------------------------
const lmCrossing = z
  .object({
    bar: num,
    point: num.nullable(),
    lo: num.nullable(),
    hi: num.nullable(),
    share_not_reached: num,
  })
  .strict();

const lmSplitHalfPoint = z
  .object({
    n: z.number().int().positive(),
    n_players: z.number().int().nonnegative(),
    n_missing: z.number().int().nonnegative(),
    mean_realised_units: num.nullable(),
    r: num.nullable(),
    r_lo: num.nullable(),
    r_hi: num.nullable(),
    sb_sample: z.number().int().positive(),
    r_sb: num.nullable(),
    r_sb_lo: num.nullable(),
    r_sb_hi: num.nullable(),
  })
  .strict();

const lmRestOfSeasonPoint = z
  .object({
    n: z.number().int().positive(),
    n_players: z.number().int().nonnegative(),
    n_missing: z.number().int().nonnegative(),
    mean_realised_units: num.nullable(),
    r: num.nullable(),
    r_lo: num.nullable(),
    r_hi: num.nullable(),
  })
  .strict();

const lmStatStudy = z
  .object({
    label: z.string().min(1),
    group: z.enum(['counting', 'shooting', 'rates']),
    unit: z.string().min(1),
    unit_label: z.string().min(1),
    split_half: z.array(lmSplitHalfPoint).min(1),
    rest_of_season: z.array(lmRestOfSeasonPoint).min(1),
    crossings: z
      .object({
        split_half: z.array(lmCrossing).min(1),
        spearman_brown: z.array(lmCrossing).min(1),
        rest_of_season: z.array(lmCrossing).min(1),
      })
      .strict(),
  })
  .strict();

const lmRapmPoint = z
  .object({
    measure: z.enum(['orapm', 'drapm', 'total_rapm']),
    kind: z.enum(['bin', 'threshold']),
    lo: num,
    hi: num.nullable(),
    n_players: z.number().int().nonnegative(),
    r: num,
    r_lo: num,
    r_hi: num,
    r_sb: num,
    r_sb_lo: num,
    r_sb_hi: num,
  })
  .strict();

const lmMinimumRow = z
  .object({
    key: z.string().min(1),
    label: z.string().min(1),
    group: z.enum(['counting', 'shooting', 'rates', 'rapm']),
    bucket: z.enum(['early', 'middle', 'late', 'attempts', 'possessions']),
    unit: z.string().min(1),
    unit_label: z.string().min(1),
    constant: z.string().min(1),
    minimum_full_season: z.number().int().positive(),
    minimum_minutes_constant: z.string().min(1).nullable(),
    minimum_minutes_full_season: z.number().int().positive().nullable(),
    noise_note: z.boolean(),
    reliability: z
      .object({
        split_half_n: z.number().int().positive(),
        split_half_r: num,
        split_half_lo: num,
        split_half_hi: num,
        split_half_n_players: z.number().int().positive(),
        spearman_brown_n: z.number().int().positive().nullable(),
        spearman_brown_r: num.nullable(),
        spearman_brown_lo: num.nullable(),
        spearman_brown_hi: num.nullable(),
        spearman_brown_n_players: z.number().int().positive().nullable(),
        spearman_brown_null_reason: z.string().min(1).nullable(),
        rest_of_season_r: num.nullable(),
        rest_of_season_lo: num.nullable(),
        rest_of_season_hi: num.nullable(),
        rest_of_season_n_players: z.number().int().positive().nullable(),
        rest_of_season_null_reason: z.string().min(1).nullable(),
      })
      .strict(),
  })
  .strict();

// Defensive measures (front-office#335 RS-1). Minimums are recommendations only.
const LM_DEF_STATUS = 'recommended, pending owner confirmation';
const lmDefRecTier = z
  .object({
    tier: z.enum(['early_read', 'ranked']),
    bar: num,
    recommended_minimum: num.nullable(),
    interval_lo: num.nullable(),
    interval_hi: num.nullable(),
    share_of_resamples_not_reached: num.nullable(),
    basis: z.string().min(1),
    status: z.literal(LM_DEF_STATUS),
    note: z.string().min(1).nullable(),
  })
  .strict();

const lmDefensive = z
  .object({
    issue: z.string().min(1),
    extends: z.string().min(1),
    note: z.string().min(1),
    run: z.enum(['full', 'reduced']),
    run_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable(),
    n_boot: z.number().int().positive(),
    source_path: z.string().min(1),
    source_sha256: z.string().regex(/^[0-9a-f]{64}$/),
    settings: z
      .object({
        seasons: z.array(z.number().int().positive()).min(1),
        seed: z.number().int(),
        n_boot: z.number().int().positive(),
        grid_attempts_253: z.array(z.number().int().positive()).min(1),
        grid_shots: z.array(z.number().int().positive()).min(1),
        grid_minutes: z.array(z.number().int().positive()).min(1),
        reference_bars: z.array(num).min(1),
        min_players_per_point: z.number().int().positive(),
        zones: z.array(z.string().min(1)).length(5),
      })
      .strict(),
    halving_method: z.string().min(1),
    zone_definitions: z.record(z.string(), z.string().min(1)),
    earlier_seasons_note: z.string().min(1),
    player_seasons: z.number().int().positive(),
    team_seasons: z.number().int().positive(),
    rim_player_seasons: z.number().int().positive(),
    data_audit: z.array(z.record(z.string(), z.unknown())).min(1),
    rim_proxy_audit: z.array(z.record(z.string(), z.unknown())).min(1),
    stats: z.record(
      z.string(),
      z
        .object({
          label: z.string().min(1),
          group: z.enum(['deterrence_player', 'contest_player', 'deterrence_team', 'contest_team', 'rim_proxy']),
          unit: z.string().min(1),
          unit_label: z.string().min(1),
          level: z.enum(['player', 'team']),
          family: z.enum(['deterrence', 'contest', 'rim_proxy']),
          zone: z.string().min(1),
          status: z.literal('measured'),
          split_half: z.array(lmSplitHalfPoint).min(1),
          rest_of_season: z.array(lmRestOfSeasonPoint).min(1),
          crossings: z
            .object({
              split_half: z.array(lmCrossing).min(1),
              spearman_brown: z.array(lmCrossing).min(1),
              rest_of_season: z.array(lmCrossing).min(1),
            })
            .strict(),
          recommended_minimum_early_read: num.nullable(),
          recommended_minimum_ranked: num.nullable(),
          recommended_minimum_status: z.literal(LM_DEF_STATUS),
        })
        .strict(),
    ),
    pending: z
      .array(
        z
          .object({
            key: z.string().min(1),
            label: z.string().min(1),
            family: z.string().min(1),
            level: z.string().min(1),
            zone: z.string().min(1).nullable(),
            depends_on: z.string().min(1),
            status: z.literal('pending'),
          })
          .strict(),
      )
      .min(1),
    never_crosses: z.array(
      z
        .object({
          key: z.string().min(1),
          label: z.string().min(1),
          bar: num,
          max_split_half_r: num.nullable(),
          at_n: num.nullable(),
          largest_n_reported: num.nullable(),
          r_at_largest_n: num.nullable(),
        })
        .strict(),
    ),
    prior_test: z.array(
      z
        .object({
          key: z.string().min(1),
          label: z.string().min(1),
          shrinkage_k: num,
          prior_source: z.string().min(1),
          compared_with: z.string().min(1),
          curve: z.array(
            z
              .object({
                n: num,
                n_players: z.number().int().nonnegative(),
                r_raw: num.nullable(),
                r_raw_lo: num.nullable(),
                r_raw_hi: num.nullable(),
                r_with_start: num.nullable(),
                r_with_start_lo: num.nullable(),
                r_with_start_hi: num.nullable(),
              })
              .strict(),
          ),
          crossings_raw: z.array(lmCrossing).length(2),
          crossings_with_start: z.array(lmCrossing).length(2),
          reaches_0_5_with_start: z.boolean(),
          reaches_0_7_with_start: z.boolean(),
        })
        .strict(),
    ),
    recommended_minimums: z
      .array(
        z
          .object({
            key: z.string().min(1),
            label: z.string().min(1),
            unit: z.string().min(1),
            unit_label: z.string().min(1),
            early_read: lmDefRecTier,
            ranked: lmDefRecTier,
          })
          .strict(),
      )
      .min(1),
    owner_decisions_needed: z.array(z.string().min(1)).min(1),
    runtime_minutes: num.positive(),
  })
  .strict();

// The clutch and matchup study (front-office#383), copied from
// docs/research/clutch_reliability_study_results.json.
const lmClutchTier = z
  .object({
    status: z.enum(['ranked', 'early_read', 'hidden']),
    max_r: num,
    ranked_n: num.nullable(),
    early_n: num.nullable(),
  })
  .strict();

const lmClutchStat = z
  .object({
    label: z.string().min(1),
    group: z.enum(['Clutch', 'Defense']),
    unit: z.string().min(1),
    unit_label: z.string().min(1),
    grid_setting: z.string().regex(/^grid_/),
    level: z.string().min(1),
    status: z.literal('measured'),
    split_half: z
      .array(
        lmSplitHalfPoint
          .omit({ r_sb_lo: true, r_sb_hi: true })
          .extend({ r_within_position: num.optional(), r_sb: num.optional() }) // absent where too few players
          .strict(),
      )
      .min(1),
    rest_of_season: z.array(lmRestOfSeasonPoint).min(1),
    crossings: z
      .object({ split_half: z.array(lmCrossing).length(2), rest_of_season: z.array(lmCrossing).length(2) })
      .strict(),
    verdict: z.enum(['ranked', 'early_read', 'hidden']),
    ranked_minimum: num.nullable(),
    early_read_minimum: num.nullable(),
    stays_above_ranked: z.boolean().nullable(),
    stays_above_early: z.boolean().nullable(),
    max_r: num,
    max_r_n: num,
    last_n: num,
    last_n_players: z.number().int().positive(),
    checks: z
      .object({
        rest_of_season: lmClutchTier,
        within_position: lmClutchTier,
        with_2020: lmClutchTier,
        leave_one_season_out: z.array(lmClutchTier.extend({ left_out: z.number().int() }).strict()).min(1),
        leave_one_statuses: z.string().min(1),
      })
      .strict(),
  })
  .strict();

const lmGrid = z.array(z.number().int().positive()).min(1);
const lmClutchDecision = z
  .object({
    key: z.string().min(1),
    figure: z.string().min(1),
    date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    study_status: z.enum(['ranked', 'early_read']),
    study_minimum: z.number().int().positive(),
    status: z.enum(['ranked', 'early_read', 'hidden']),
    minimum: z.number().int().positive().nullable(),
    reason: z.string().min(1),
  })
  .strict()
  .refine((d) => (d.status === 'hidden') === (d.minimum === null), { message: 'only a hidden stat has no minimum' });

const lmClutch = z
  .object({
    issue: z.string().min(1),
    run: z.literal('full'),
    run_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    n_boot: z.number().int().positive(),
    source_path: z.string().min(1),
    source_sha256: z.string().regex(/^[0-9a-f]{64}$/),
    settings: z
      .object({
        seasons: lmGrid,
        seasons_sensitivity: z.number().int(),
        seed: z.number().int(),
        n_boot: z.number().int().positive(),
        reference_bars: z.array(num).length(2),
        min_players_per_point: z.number().int().positive(),
        skill: z.string().min(1),
        n_stats: z.number().int().positive(),
        grid_clutch_fga: lmGrid,
        grid_clutch_games: lmGrid,
        grid_clutch_fgm: lmGrid,
        grid_matchup_events: lmGrid,
      })
      .strict(),
    halving_method: z.string().min(1),
    stats: z.record(z.string(), lmClutchStat),
    owner_decisions: z.array(lmClutchDecision).min(1),
  })
  .strict()
  // A decision names a measured stat and the study verdict it was made on.
  .superRefine((study, ctx) => {
    study.owner_decisions.forEach((d, i) => {
      const s = study.stats[d.key];
      const min = s && (s.verdict === 'ranked' ? s.ranked_minimum : s.early_read_minimum);
      if (!s || s.verdict !== d.study_status || min !== d.study_minimum) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['owner_decisions', i], message: `${d.key} does not match the study` });
      }
    });
  });

export const LeaderMethodologySchema = z
  .object({
    schema_version: z.literal(1),
    source_commit: z.string().regex(/^[0-9a-f]{40}$/),
    source_sha256: z.string().regex(/^[0-9a-f]{64}$/),
    study_run_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable(),
    published_at: z.string().min(1),
    issue: z.string().min(1),
    note: z.string().min(1),
    base_games: z.number().int().positive(),
    settings: z
      .object({
        seasons: z.array(z.number().int().positive()).min(1),
        rapm_seasons: z.array(z.number().int().positive()).min(1),
        seed: z.number().int(),
        n_boot: z.number().int().positive(),
        grid_games: z.array(z.number().int().positive()).min(1),
        grid_attempts: z.array(z.number().int().positive()).min(1),
        grid_minutes: z.array(z.number().int().positive()).min(1),
        rapm_bin_edges_per_side_per_half: z.array(num).min(1),
        rapm_thresholds_per_side_per_half: z.array(num).min(1),
        reference_bars: z.array(num).min(1),
        min_players_per_point: z.number().int().positive(),
        rapm_lambda: num.positive(),
        rapm_rule_poss_per_side: num.positive(),
      })
      .strict(),
    data_audit: z
      .array(
        z
          .object({
            season: z.number().int().positive(),
            player_box_source: z.string().min(1),
            regular_season_rows: z.number().int().nonnegative(),
            did_not_play_rows: z.number().int().nonnegative(),
            played_but_minutes_missing_rows: z.number().int().nonnegative(),
            player_games_used: z.number().int().nonnegative(),
            games: z.number().int().nonnegative(),
            players: z.number().int().nonnegative(),
            player_games_missing_any_box_stat: z.number().int().nonnegative(),
            player_games_missing_team_context: z.number().int().nonnegative(),
          })
          .strict(),
      )
      .min(1),
    player_seasons: z.number().int().positive(),
    runtime_minutes: num.positive(),
    scaling_example: z
      .object({
        formula: z.string().min(1),
        team_games_played: z.number().int().positive(),
        base_games: z.number().int().positive(),
        examples: z
          .array(
            z
              .object({
                key: z.string().min(1),
                label: z.string().min(1),
                unit_label: z.string().min(1),
                minimum_full_season: z.number().int().positive(),
                required: num.positive(),
              })
              .strict(),
          )
          .min(1),
      })
      .strict(),
    minimums: z.array(lmMinimumRow).length(21),
    stats: z.record(z.string(), lmStatStudy),
    rapm: z
      .object({
        available: z.boolean(),
        seasons_fit: z.array(z.number().int().positive()),
        seasons_failed: z.array(z.number().int().positive()),
        audit: z.array(z.unknown()),
        player_seasons: z.number().int().positive(),
        bins: z.array(lmRapmPoint).min(1),
        thresholds: z.array(lmRapmPoint).min(1),
        at_current_rule: z.array(lmRapmPoint).min(1),
        crossings: z.record(
          z.enum(['orapm', 'drapm', 'total_rapm']),
          z
            .object({
              split_half: z.array(lmCrossing).min(1),
              spearman_brown: z.array(lmCrossing).min(1),
            })
            .strict(),
        ),
      })
      .strict(),
    defensive: lmDefensive.optional(),
    clutch: lmClutch.optional(),
  })
  .strict();

// ----------------------------------------------------------------------------
// Rotation analysis (NBA_analytics#295, epic #294) -> lib/types.ts Rotation*
// ----------------------------------------------------------------------------
// Four file kinds under public/data/rotations/. The full contract, field units
// and invariants are in docs/rotations_contract.md; the invariants a schema
// cannot express (caps, floors, game length, sums) are enforced in
// tests/contracts/rotations.contract.test.ts. Constants mirror the ROTATION_*
// block in config.R.

/** The 11 stats a card can be about, in display order. */
export const ROTATION_STAT_KEYS = [
  'net_rating',
  'off_rating',
  'def_rating',
  'ast_rate',
  'ts_pct',
  'shot_mix',
  'tov_rate',
  'oreb_rate',
  'dreb_rate',
  'usage',
  'opp_efg_pct',
] as const;
export const rotationStatEnum = z.enum(ROTATION_STAT_KEYS);

/** ESPN athlete id, as a digit string (same as PlayerProjection.player_id). */
const rotationPlayerId = z.string().regex(/^\d+$/, 'expected a digit-string player id');
/** ESPN game id, as a digit string. */
const rotationGameId = z.string().regex(/^\d+$/, 'expected a digit-string game id');
/** "<game_id>-<period>-<n>": stable across runs, unlike a factor index. */
const rotationStintId = z.string().regex(/^\d+-\d+-\d+$/, 'expected "<game_id>-<period>-<n>"');
const rotationDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'expected YYYY-MM-DD');
const rotationCount = z.number().int().min(0);
/** 4 regulation periods plus any 5-minute overtimes. */
const rotationPeriods = z.number().int().min(4).max(10);

/** One row of a stint file's roster table. */
export const RotationPlayerSchema = z
  .object({
    player_id: rotationPlayerId,
    player_name: z.string().min(2),
    position: granularPosition.nullable(),
  })
  .strict();

/** One game in a stint file. Points are final, from this team's side. */
export const RotationGameSchema = z
  .object({
    game_id: rotationGameId,
    game_date: rotationDate,
    opponent: teamEnum,
    is_home: z.boolean(),
    periods: rotationPeriods,
    team_points: rotationCount,
    opponent_points: rotationCount,
  })
  .strict();

/** One player's own event counts during one stint. */
export const RotationStintPlayerCountsSchema = z
  .object({
    player_id: rotationPlayerId,
    fga_rim: rotationCount,
    fgm_rim: rotationCount,
    fga_mid: rotationCount,
    fgm_mid: rotationCount,
    fga_three: rotationCount,
    fgm_three: rotationCount,
    fta: rotationCount,
    ftm: rotationCount,
    ast: rotationCount,
    tov: rotationCount,
    oreb: rotationCount,
    dreb: rotationCount,
  })
  .strict();

/** The opponent's shooting while this stint's five were on the floor. */
export const RotationOpponentShootingSchema = z
  .object({
    fga: rotationCount,
    fgm: rotationCount,
    fg3a: rotationCount,
    fg3m: rotationCount,
    fta: rotationCount,
    ftm: rotationCount,
  })
  .strict();

export const RotationStintSchema = z
  .object({
    stint_id: rotationStintId,
    game_id: rotationGameId,
    game_date: rotationDate,
    period: z.number().int().min(1).max(10),
    // Elapsed game seconds since the opening tip (2880 = end of regulation).
    start_clock: num.min(0),
    end_clock: num.min(0),
    minutes: num.positive().max(12),
    possessions: num.min(0),
    team_points: rotationCount,
    opponent_points: rotationCount,
    // team_points - opponent_points from THIS team's side. The cache's
    // net_points is the home margin; the exporter flips it for away games.
    team_margin: num,
    opponent: teamEnum,
    lineup: z.array(rotationPlayerId).length(5),
    player_counts: z.array(RotationStintPlayerCountsSchema).length(5),
    oreb_chances: rotationCount,
    dreb_chances: rotationCount,
    opponent_shooting: RotationOpponentShootingSchema,
  })
  .strict();

/** rotations/<team>_stints_<season>.json */
export const RotationStintsFileSchema = z
  .object({
    team: teamEnum,
    season: seasonLabel,
    generated_at: z.string().datetime(),
    players: z.array(RotationPlayerSchema).min(5),
    games: z.array(RotationGameSchema),
    stints: z.array(RotationStintSchema),
  })
  .strict();

/** Explorer link parameters: the split a card opens, which reproduces `raw`. */
export const RotationExplorerLinkSchema = z
  .object({
    season: seasonLabel,
    on: z.array(rotationPlayerId).min(1).max(5),
    off: z.array(rotationPlayerId).max(5),
  })
  .strict();

const rotationPairFields = {
  player_a_id: rotationPlayerId,
  player_a_name: z.string().min(2),
  player_b_id: rotationPlayerId,
  player_b_name: z.string().min(2),
};

/** A finding that passed both bars. Used for cards[] and also_passed[]. */
export const RotationCardSchema = z
  .object({
    rank: z.number().int().min(1),
    ...rotationPairFields,
    stat: rotationStatEnum,
    adjusted: num,
    raw: num,
    interval_low: num,
    interval_high: num,
    minutes: num.min(0),
    possessions: num.min(0),
    passed_fdr: z.boolean(),
    explorer: RotationExplorerLinkSchema,
  })
  .strict();

export const RotationNearQualifyingSchema = z
  .object({
    ...rotationPairFields,
    stat: rotationStatEnum,
    minutes: num.min(0),
    minutes_needed: num.positive(),
  })
  .strict();

/** Minimum shared minutes per stat; all 11 keys required. */
export const RotationFloorsSchema = z
  .object({
    net_rating: num.min(0),
    off_rating: num.min(0),
    def_rating: num.min(0),
    ast_rate: num.min(0),
    ts_pct: num.min(0),
    shot_mix: num.min(0),
    tov_rate: num.min(0),
    oreb_rate: num.min(0),
    dreb_rate: num.min(0),
    usage: num.min(0),
    opp_efg_pct: num.min(0),
  })
  .strict();

/** rotations/<team>_cards.json */
export const RotationCardsFileSchema = z
  .object({
    team: teamEnum,
    season: seasonLabel,
    generated_at: z.string().datetime(),
    fdr_q: prob,
    bootstrap_n: z.number().int().positive(),
    floors: RotationFloorsSchema,
    cards: z.array(RotationCardSchema),
    also_passed: z.array(RotationCardSchema),
    near_qualifying: z.array(RotationNearQualifyingSchema),
    unavailable_reason: z.string().min(5).nullable(),
  })
  .strict();

/** One tested pairing in rotations/<team>_estimates.json. */
export const RotationEstimateSchema = z
  .object({
    ...rotationPairFields,
    stat: rotationStatEnum,
    stat_category: z.enum(['impact', 'style']),
    raw: num,
    adjusted: num,
    interval_low: num,
    interval_high: num,
    se: num.positive(),
    p_value: prob,
    p_adjusted: prob.nullable(),
    minutes: num.min(0),
    possessions: num.min(0),
    clear_of_zero: z.boolean(),
    strong: z.boolean(),
  })
  .strict();

export const RotationEstimatesOptionSchema = z
  .object({
    min_minutes: num.positive(),
    tests: z.number().int().min(0),
    dropped: z.number().int().min(0),
    clear_of_zero: z.number().int().min(0),
    strong: z.number().int().min(0),
    estimates: z.array(RotationEstimateSchema),
  })
  .strict();

/** rotations/<team>_estimates.json */
export const RotationEstimatesFileSchema = z
  .object({
    team: teamEnum,
    season: seasonLabel,
    generated_at: z.string().datetime(),
    fdr_q: prob,
    fdr_method: z.string().min(1),
    bootstrap_n: z.number().int().positive(),
    minutes_options: z.array(num.positive()).min(1),
    minutes_default: num.positive(),
    options: z.array(RotationEstimatesOptionSchema).min(1),
  })
  .strict();

export const RotationMapPlayerSchema = z
  .object({
    player_id: rotationPlayerId,
    player_name: z.string().min(2),
    // Season on-court share for game minutes 1..48 (index 0 = minute 1).
    share: z.array(prob).length(48),
    // Share of all of the team's overtime minutes on court; null with no overtime.
    ot_share: prob.nullable(),
  })
  .strict();

export const RotationMapGamePlayerSchema = z
  .object({
    player_id: rotationPlayerId,
    // Fraction of each game minute on court, one entry per game minute.
    on_court: z.array(prob),
  })
  .strict();

export const RotationMapGameSchema = z
  .object({
    game_id: rotationGameId,
    game_date: rotationDate,
    opponent: teamEnum,
    is_home: z.boolean(),
    periods: rotationPeriods,
    // This team's score margin at the end of each game minute.
    margin: z.array(num),
    players: z.array(RotationMapGamePlayerSchema).min(5),
  })
  .strict();

/** rotations/<team>_map.json */
export const RotationMapFileSchema = z
  .object({
    team: teamEnum,
    season: seasonLabel,
    generated_at: z.string().datetime(),
    players: z.array(RotationMapPlayerSchema),
    games: z.array(RotationMapGameSchema),
  })
  .strict();

export const RotationIndexTeamSchema = z
  .object({
    team: teamEnum,
    pilot_active: z.boolean(),
  })
  .strict();

/** rotations/index.json */
export const RotationIndexSchema = z
  .object({
    generated_at: z.string().datetime(),
    current_season: seasonLabel,
    seasons: z.array(seasonLabel).min(1),
    teams: z.array(RotationIndexTeamSchema).length(30),
  })
  .strict();

/** One qualifying (clear_of_zero) pairing in rotations/league_estimates.json. */
export const RotationLeagueEstimateRowSchema = z
  .object({
    team: teamEnum,
    ...rotationPairFields,
    stat: rotationStatEnum,
    stat_category: z.enum(['impact', 'style']),
    raw: num,
    adjusted: num,
    interval_low: num,
    interval_high: num,
    se: num.positive(),
    p_value: prob,
    p_adjusted: prob.nullable(),
    clear_of_zero: z.boolean(),
    strong: z.boolean(),
    minutes: num.min(0),
    possessions: num.min(0),
  })
  .strict();

export const RotationLeagueStatBucketSchema = z
  .object({
    total_clear: z.number().int().min(0),
    rows: z.array(RotationLeagueEstimateRowSchema),
  })
  .strict();

export const RotationLeagueEstimatesOptionSchema = z
  .object({
    min_minutes: num.positive(),
    stats: z
      .object({
        net_rating: RotationLeagueStatBucketSchema,
        off_rating: RotationLeagueStatBucketSchema,
        def_rating: RotationLeagueStatBucketSchema,
        ast_rate: RotationLeagueStatBucketSchema,
        ts_pct: RotationLeagueStatBucketSchema,
        shot_mix: RotationLeagueStatBucketSchema,
        tov_rate: RotationLeagueStatBucketSchema,
        oreb_rate: RotationLeagueStatBucketSchema,
        dreb_rate: RotationLeagueStatBucketSchema,
        usage: RotationLeagueStatBucketSchema,
        opp_efg_pct: RotationLeagueStatBucketSchema,
      })
      .strict(),
  })
  .strict();

/** rotations/league_estimates.json */
export const RotationLeagueEstimatesFileSchema = z
  .object({
    generated_at: z.string().datetime(),
    season: seasonLabel,
    top_n: z.number().int().positive(),
    minutes_options: z.array(num.positive()).min(1),
    minutes_default: num.positive(),
    missing_teams: z.array(teamEnum),
    options: z.array(RotationLeagueEstimatesOptionSchema).min(1),
  })
  .strict();

// ---------------------------------------------------------------------------
// halftime_comebacks.json (lib/halftimeComebacksTypes.ts, front-office#380)
// ---------------------------------------------------------------------------
const hcDeficitRow = z
  .object({
    deficit: z.enum(['all', '1-5', '6-10', '11-15', '16+']),
    games: z.number().int().nonnegative(),
    comeback_wins: z.number().int().nonnegative(),
    win_rate: num.min(0).max(1),
    expected_win_rate: num.min(0).max(1),
    second_half_margin: num,
    expected_second_half_margin: num,
  })
  .strict();
const hcCalibration = z
  .object({ trailing_win_rate: num, expected_trailing_win_rate: num, slope: num, intercept: num })
  .strict();
const hcPoint = z
  .object({
    n: z.number().int().positive(),
    team_seasons: z.number().int().min(30),
    r: num.min(-1).max(1),
    r_lo: num.nullable(),
    r_hi: num.nullable(),
  })
  .strict();
const hcMeasure = z
  .object({
    state: z.enum(['trailing', 'leading', 'any']),
    measure: z.enum(['wins_over_expected', 'sh_margin_over_expected']),
    label: z.string().min(1),
    tier: z.enum(['ranked', 'early_read', 'hidden']),
    games_for_early_read: z.number().int().positive().nullable(),
    games_for_ranked: z.number().int().positive().nullable(),
    best_r_within_season: num,
    within_season: z.array(hcPoint),
    two_seasons_pooled: z.array(hcPoint),
    season_to_season: z
      .object({ pairs: z.number().int().positive(), r: num, r_lo: num, r_hi: num })
      .strict()
      .nullable(),
  })
  .strict();
export const HalftimeComebacksSchema = z
  .object({
    generated_at: z.string().min(1),
    study_generated_at: z.string().min(1),
    study_source_commit: z.string().regex(/^[0-9a-f]{40}$/),
    issue: z.literal('front-office#380'),
    season: z.string().regex(/^\d{4}-\d{2}$/),
    through_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    games: z
      .object({
        current: z.number().int().positive(),
        tied_at_half_current: z.number().int().nonnegative(),
        fit: z.number().int().positive(),
      })
      .strict(),
    model: z
      .object({
        fit_seasons: z.array(z.string().regex(/^\d{4}-\d{2}$/)).min(5),
        inputs: z.array(z.string().min(1)).min(1),
        why_earlier_seasons: z.string().min(1),
        calibration: z
          .object({ past: hcCalibration, current: hcCalibration, first_look_expected_trailing_win_rate: num })
          .strict(),
      })
      .strict(),
    deficit_table: z
      .object({ current: z.array(hcDeficitRow).length(5), past_seasons: z.array(hcDeficitRow).length(5) })
      .strict(),
    reliability: z
      .object({ rule: z.string().min(1), method: z.string().min(1), measures: z.array(hcMeasure).min(4) })
      .strict(),
    finding: z.object({ headline: z.string().min(1), points: z.array(z.string().min(1)).min(1) }).strict(),
    teams: z.array(z.unknown()),
  })
  .strict();

// trade_catalog.json (NBA_analytics#690): in-season moves, one record per deal.
// Cross-record rules (duplicate ids, sent/received balance, known player ids) are
// in R/trade_catalog.R.
const tcDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/)
  .refine((s) => new Date(`${s}T00:00:00Z`).toJSON()?.startsWith(s) === true, 'not a real date');
const tcPlayer = z.object({ player_id: z.string().regex(/^\d+$/), player_name: z.string().min(1) }).strict();
const tcPick = z
  .object({
    year: z.number().int().min(2000).max(2100),
    round: z.union([z.literal(1), z.literal(2)]),
    original_team: teamEnum,
    terms: z.string().min(1).nullable(),
  })
  .strict();
const tcTeam = z
  .object({
    team: teamEnum,
    players_received: z.array(tcPlayer),
    players_sent: z.array(tcPlayer),
    picks_received: z.array(tcPick),
    picks_sent: z.array(tcPick),
    other_received: z.array(z.string().min(1)),
    other_sent: z.array(z.string().min(1)),
  })
  .strict();
const tcDeal = z
  .object({
    id: z.string().regex(/^[a-z0-9][a-z0-9-]*$/),
    kind: z.enum(['trade', 'signing', 'waiver_claim']),
    status: z.enum(['pending', 'confirmed']),
    source: z.enum(['detected', 'backfill']),
    move_date: tcDate,
    detected_date: tcDate,
    confirmed_by: z.string().min(1).nullable(),
    confirmed_at: z.string().datetime({ precision: 0 }).nullable(),
    issue_url: z.string().regex(/^https:\/\/github\.com\/kailot-harris\/NBA_analytics\/issues\/[1-9]\d*$/).nullable(),
    teams: z.array(tcTeam).min(1),
  })
  .strict()
  .superRefine((d, ctx) => {
    const fail = (message: string) => ctx.addIssue({ code: z.ZodIssueCode.custom, message });
    if (d.status === 'confirmed' && (!d.confirmed_by || !d.confirmed_at || !d.issue_url)) {
      fail('confirmed deal needs confirmed_by, confirmed_at and issue_url');
    }
    if (d.status === 'pending' && (d.confirmed_by || d.confirmed_at)) fail('pending deal names a confirmer');
    if (d.kind === 'trade' && d.teams.length < 2) fail('a trade needs two or more teams');
    if (d.kind !== 'trade' && d.teams.every((t) => t.players_received.length === 0)) {
      fail('a signing or claim needs a player received');
    }
  });

export const TradeCatalogSchema = z.object({ schema_version: z.literal(1), deals: z.array(tcDeal) }).strict();
