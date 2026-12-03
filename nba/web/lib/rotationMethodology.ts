/**
 * Every number the /rotations/methodology page cites. The page and its
 * component import from here and type no figures of their own.
 *
 * Sources, checked by tests/unit/rotationMethodology.test.ts:
 *   - config.R, the ROTATION_* block (q, method, bootstrap N, caps, floors,
 *     small-sample minutes, teams with live rotation pages);
 *   - docs/rotation_floor_study.md (study data counts, the rule's thresholds,
 *     the floor table: floor, tier and reliability per stat);
 *   - rotation_models.R (ridge prior minutes, bootstrap percentiles);
 *   - tests/test_rotation_models.R section 4 (the no-effect guard's seed count);
 *   - tools/study_rotation_pvalue_calibration.R header (the calibration figures);
 *   - lib/rotationSplits.ts (explorer interval quantile, small-sample minutes).
 *
 * No server-only imports, so components and tests can use it.
 */
import type { RotationStatKey } from '@/lib/types';

export type FloorTier = 'a' | 'b' | 'c';

export interface RotationFloorRow {
  stat: RotationStatKey;
  /** ROTATION_FLOOR_MINUTES_<STAT> in config.R: minimum shared minutes. */
  floor: number;
  /** Which tier of the study's rule set the floor. */
  tier: FloorTier;
  /** Full-season (Spearman-Brown) reliability in the floor's band, as printed in the study's floor table. */
  reliability: number;
  /** The band that reliability was measured in, e.g. "450-600" or "800+". */
  band: string;
  /** Best reliability in any band, and its band, from the same table. */
  bestReliability: number;
  bestBand: string;
}

export const ROTATION_METHODOLOGY = {
  /** ROTATION_PILOT_TEAMS: teams with live rotation pages (all 30, in config.R order). */
  pilotTeams: [
    'ATL', 'BOS', 'BKN', 'CHA', 'CHI', 'CLE', 'DAL', 'DEN', 'DET', 'GSW',
    'HOU', 'IND', 'LAC', 'LAL', 'MEM', 'MIA', 'MIL', 'MIN', 'NOP', 'NYK',
    'OKC', 'ORL', 'PHI', 'PHX', 'POR', 'SAC', 'SAS', 'TOR', 'UTA', 'WAS',
  ] as readonly string[],

  /** ROTATION_FDR_Q: false discovery rate across one team's Impact tests. */
  fdrQ: 0.1,
  /** ROTATION_FDR_METHOD (p.adjust code) and its plain name. */
  fdrMethod: 'BH',
  fdrMethodName: 'Benjamini-Hochberg',

  /** ROTATION_BOOTSTRAP_N: game-level bootstrap refits behind each card's interval. */
  bootstrapN: 1000,
  /** Percentile interval of the refitted pair coefficient (rotation_models.R header). */
  bootstrapLowerPercentile: 2.5,
  bootstrapUpperPercentile: 97.5,
  /** Width of that interval, and of the explorer's approximate interval. */
  intervalPercent: 95,
  /** ROTATION_INTERVAL_Z in lib/rotationSplits.ts. */
  explorerIntervalZ: 1.96,

  /** ROTATION_RIDGE_PRIOR_MINUTES in rotation_models.R: each pair term's prior is worth this many minutes at zero. */
  ridgePriorMinutes: 100,
  /** ROTATION_RIDGE_PLAYER_PRIOR_MINUTES: the much weaker prior on player (and teammate) terms. */
  playerPriorMinutes: 1,

  /** ROTATION_MAX_CARDS and ROTATION_MAX_CARDS_PER_PAIR. */
  maxCards: 9,
  maxCardsPerPair: 3,

  /** ROTATION_SMALL_SAMPLE_MINUTES: under this, the explorer marks a split "very small sample". */
  smallSampleMinutes: 100,

  /** ROTATION_FLOOR_MINUTES_DEFAULT and ROTATION_FLOOR_MINUTES_MIN. */
  floorDefault: 300,
  floorMin: 100,

  /** The study's rule (docs/rotation_floor_study.md, "The rule"). */
  ruleTierAReliability: 0.5,
  ruleTierBReliability: 0.25,
  ruleTierCMinutes: 800,

  /** No-effect guard in tests/test_rotation_models.R section 4: seeds and allowed share. */
  noEffectSeeds: 20,
  noEffectMaxShare: 0.15,

  /** Calibration study (tools/study_rotation_pvalue_calibration.R header, "Measured with the shipped model"). */
  calibration: {
    seeds: 300,
    p01Low: 0.008,
    p01High: 0.011,
    falseCardShare: 0.077,
    falseCardLow: 0.049,
    falseCardHigh: 0.113,
  },

  /** Data behind the floor study (docs/rotation_floor_study.md, "Data"). */
  study: {
    runDate: '2026-12-02',
    season: '2025-26',
    teams: 30,
    games: 1229,
    teamGames: 2453,
    stints: 78788,
    pairs: 5055,
  },
} as const;

/** Per-stat floors and the reliability behind them (docs/rotation_floor_study.md, "Floors"). Contract stat order. */
export const ROTATION_FLOOR_ROWS: readonly RotationFloorRow[] = [
  { stat: 'net_rating', floor: 450, tier: 'b', reliability: 0.34, band: '450-600', bestReliability: 0.35, bestBand: '600-800' },
  { stat: 'off_rating', floor: 450, tier: 'b', reliability: 0.36, band: '450-600', bestReliability: 0.39, bestBand: '600-800' },
  { stat: 'def_rating', floor: 450, tier: 'b', reliability: 0.25, band: '450-600', bestReliability: 0.45, bestBand: '600-800' },
  { stat: 'ast_rate', floor: 450, tier: 'a', reliability: 0.57, band: '450-600', bestReliability: 0.61, bestBand: '800+' },
  { stat: 'ts_pct', floor: 800, tier: 'c', reliability: 0.247, band: '800+', bestReliability: 0.247, bestBand: '800+' },
  { stat: 'shot_mix', floor: 100, tier: 'a', reliability: 0.55, band: '100-200', bestReliability: 0.81, bestBand: '600-800' },
  { stat: 'tov_rate', floor: 300, tier: 'b', reliability: 0.33, band: '300-450', bestReliability: 0.49, bestBand: '450-600' },
  { stat: 'oreb_rate', floor: 450, tier: 'a', reliability: 0.53, band: '450-600', bestReliability: 0.63, bestBand: '600-800' },
  { stat: 'dreb_rate', floor: 450, tier: 'b', reliability: 0.29, band: '450-600', bestReliability: 0.39, bestBand: '600-800' },
  { stat: 'usage', floor: 200, tier: 'a', reliability: 0.6, band: '200-300', bestReliability: 0.83, bestBand: '800+' },
  { stat: 'opp_efg_pct', floor: 450, tier: 'b', reliability: 0.27, band: '450-600', bestReliability: 0.31, bestBand: '800+' },
];

/** Minutes bands of the study, by full-season shared minutes (as labelled in its tables). */
export const ROTATION_STUDY_BANDS: readonly string[] = ['<100', '100-200', '200-300', '300-450', '450-600', '600-800', '800+'];

/** "1 in N" for a rate, e.g. 0.1 -> 10, 0.2 -> 5. */
export const oneIn = (rate: number): number => Math.round(1 / rate);

/** A fraction as a whole percent, e.g. 0.1 -> "10%". */
export const asPercent = (rate: number): string => `${Math.round(rate * 100)}%`;

/** Reliability as printed in the study (0.34, 0.247, 0.60 -> "0.60"). */
export const formatReliability = (r: number): string => {
  const s = String(r);
  const decimals = s.includes('.') ? s.split('.')[1].length : 0;
  return r.toFixed(Math.max(2, decimals));
};
