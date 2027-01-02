export interface MatchupDist {
  pgPct: number;
  sgPct: number;
  sfPct: number;
  pfPct: number;
  cPct: number;
}

/**
 * Owner's reliability rule (2026-12-09), per player, from the existing study curves:
 * ranked at split-half 0.7 or more, early_read from 0.5 (greyed, unranked, with its
 * sample count), hidden below 0.5 (the value is null and the page says so).
 */
export type DefenseReliabilityStatus = 'ranked' | 'early_read' | 'hidden';

export interface DefensiveProfile {
  playerId: string;
  playerName: string;
  team: string;
  position: string;
  projMpg: number;
  // Every field below is null when its inputs are unobserved (no current-season box row,
  // no observed matchup events, or not in the RAPM fit). Nothing is imputed (#191).
  defensiveRole: string | null;
  versatilityScore: number | null; // Shannon Entropy [0-100]
  /**
   * Measured rim-share shift (front-office#336): the player's share of opponent shots
   * taken at the rim while he is on the floor minus the share while he is off it, in
   * the same games, in percentage points. Negative = a smaller share of opponent shots
   * at the rim while he is on the floor. null when hidden by the reliability rule.
   */
  rimDeterrenceIndex: number | null;
  rimDeterrenceIndexStatus: DefenseReliabilityStatus;
  /** Opponent field-goal attempts faced while on the floor (the rule's sample). */
  rimDeterrenceIndexSample: number;
  poaNavigation: number | null; // Screen navigation [0-100]
  /** Ridge D-RAPM from the season named by the payload's rapmSeason; null when hidden. */
  dRapm: number | null;
  dRapmStatus: DefenseReliabilityStatus;
  /** Defensive possessions in that fit (the rule's sample). */
  dRapmSample: number;
  /** Blocks, steals and fouls behind matchupDist (front-office#383); absent in older files. */
  matchupEvents?: number;
  matchupDist: MatchupDist | null;
  // ZS-1 percentile (1 dp) and z (2 dp) within the league and the G/F/C group
  // (front-office#383). null unless the stat is ranked in the payload's
  // standard_scores block.
  dRapmPercentileLeague?: number | null;
  dRapmZLeague?: number | null;
  dRapmPercentilePosition?: number | null;
  dRapmZPosition?: number | null;
  rimDeterrenceIndexPercentileLeague?: number | null;
  rimDeterrenceIndexZLeague?: number | null;
  rimDeterrenceIndexPercentilePosition?: number | null;
  rimDeterrenceIndexZPosition?: number | null;
  poaNavigationPercentileLeague?: number | null;
  poaNavigationZLeague?: number | null;
  poaNavigationPercentilePosition?: number | null;
  poaNavigationZPosition?: number | null;
  versatilityScorePercentileLeague?: number | null;
  versatilityScoreZLeague?: number | null;
  versatilityScorePercentilePosition?: number | null;
  versatilityScoreZPosition?: number | null;
}

/** What the page shows in place of a value the reliability rule hides. */
export const NOT_ENOUGH_DATA_TEXT = 'Not enough data yet this season';

export type GatedDefenseKey = 'rimDeterrenceIndex' | 'dRapm';

const SAMPLE_UNIT: Record<GatedDefenseKey, string> = {
  rimDeterrenceIndex: 'opponent shots faced on the floor',
  dRapm: 'defensive possessions',
};

export interface GatedDefenseValue {
  status: DefenseReliabilityStatus;
  /** The value, or null when hidden. */
  value: number | null;
  /** Display text: the signed value (with "pp" for the rim shift), or the hidden text. */
  text: string;
  /** "early read, 812 opponent shots faced on the floor" for an early read; null otherwise. */
  note: string | null;
  sample: number;
}

const signedText = (v: number, digits: number, suffix: string) =>
  `${v > 0 ? '+' : ''}${v.toFixed(digits)}${suffix}`;

/**
 * The rim shift or D-RAPM of one profile, through the reliability rule. A hidden value
 * (or a value missing for any reason) shows NOT_ENOUGH_DATA_TEXT; nothing stands in.
 */
export function gatedDefenseValue(p: DefensiveProfile, key: GatedDefenseKey): GatedDefenseValue {
  const raw = p[key];
  const statusKey = key === 'dRapm' ? 'dRapmStatus' : 'rimDeterrenceIndexStatus';
  const sampleKey = key === 'dRapm' ? 'dRapmSample' : 'rimDeterrenceIndexSample';
  const sample = typeof p[sampleKey] === 'number' ? p[sampleKey] : 0;
  const declared = p[statusKey];
  const status: DefenseReliabilityStatus =
    raw == null || !Number.isFinite(raw) || (declared !== 'ranked' && declared !== 'early_read') ? 'hidden' : declared;
  if (status === 'hidden') return { status, value: null, text: NOT_ENOUGH_DATA_TEXT, note: null, sample };
  const v = raw as number;
  const text = key === 'dRapm' ? signedText(v, 2, '') : signedText(v, 1, ' pp');
  const note = status === 'early_read' ? `early read, ${sample.toLocaleString('en-US')} ${SAMPLE_UNIT[key]}` : null;
  return { status, value: v, text, note, sample };
}

/** Display order for a gated sort: ranked by value, then early reads (unranked, by sample), then hidden. */
export function compareGated(a: GatedDefenseValue, b: GatedDefenseValue, lowerFirst: boolean): number {
  const tier = (g: GatedDefenseValue) => (g.status === 'ranked' ? 0 : g.status === 'early_read' ? 1 : 2);
  const t = tier(a) - tier(b);
  if (t !== 0) return t;
  if (a.status === 'ranked') return lowerFirst ? (a.value as number) - (b.value as number) : (b.value as number) - (a.value as number);
  return b.sample - a.sample;
}
