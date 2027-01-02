// cadenceSplit in projections_diagnostics.json (NBA_analytics#742).
//
// accuracy_governance.R only writes the key once a resolved genuine forecast is
// dated on or after NBA_DAILY_FORECAST_START, so the published file cannot be
// relied on to exercise it. These payloads are built here instead.
import { describe, it, expect } from 'vitest';
import { ModelDiagnosticsSchema } from './schemas';

const base = {
  totalResolvedGames: 502,
  overallAccuracy: 0.6315,
  brierScore: 0.2266,
  logLoss: 0.6449,
  homeWinRate: 0.55,
  // The smallest arrays the schema accepts.
  calibration: Array.from({ length: 5 }, (_, i) => ({
    bin: `bin ${i}`,
    midpoint: 0.5,
    count: 0,
    meanPredictedProb: null,
    empiricalWinRate: null,
  })),
  accuracyDrift: [{ season: '2027', games: 6, accuracy: 0.8333, brierScore: 0.1555 }],
  residualDistribution: ['low', 'mid', 'high'].map((bucket) => ({ bucket, count: 0, label: bucket })),
};

const weekly = { games: 496, overallAccuracy: 0.629, brierScore: 0.2275, logLoss: 0.6467 };
const gameDay = { games: 6, overallAccuracy: 0.8333, brierScore: 0.1555, logLoss: 0.4953 };
const split = { cutoverDate: '2027-01-01', weekly, gameDay };

const parse = (cadenceSplit: unknown) => ModelDiagnosticsSchema.safeParse({ ...base, cadenceSplit });

// The issue a strict object raises for a key it does not declare, with where it was found.
const unknownKeys = (cadenceSplit: unknown) =>
  (parse(cadenceSplit).error?.issues ?? []).map((i) => ({
    code: i.code,
    path: i.path.join('.'),
    keys: i.code === 'unrecognized_keys' ? i.keys : [],
  }));

describe('ModelDiagnosticsSchema cadenceSplit', () => {
  it('accepts the key as the R writer emits it', () => {
    expect(parse(split).error?.issues).toBeUndefined();
  });

  // Before the cutover, or with the daily switch off, the writer omits the key.
  it('accepts a payload without the key', () => {
    expect(ModelDiagnosticsSchema.safeParse(base).error?.issues).toBeUndefined();
  });

  // .build_cadence_split(): no genuine forecast dated before the cutover.
  it('accepts weekly: null', () => {
    expect(parse({ ...split, weekly: null }).error?.issues).toBeUndefined();
  });

  // Declared nullable by DiagnosticsCadenceSplit and DiagnosticsCadenceSummary | null
  // in lib/types.ts, although today's writer omits the whole key instead.
  it('accepts gameDay: null and cadenceSplit: null', () => {
    expect(parse({ ...split, gameDay: null }).error?.issues).toBeUndefined();
    expect(parse(null).error?.issues).toBeUndefined();
  });

  it('rejects an unknown key inside cadenceSplit', () => {
    expect(unknownKeys({ ...split, monthly: weekly })).toEqual([
      { code: 'unrecognized_keys', path: 'cadenceSplit', keys: ['monthly'] },
    ]);
  });

  it('rejects an unknown key inside a cadence summary', () => {
    expect(unknownKeys({ ...split, gameDay: { ...gameDay, ece: 0.1 } })).toEqual([
      { code: 'unrecognized_keys', path: 'cadenceSplit.gameDay', keys: ['ece'] },
    ]);
  });
});
