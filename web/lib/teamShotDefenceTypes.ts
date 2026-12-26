/**
 * Team defensive shot chart (front-office#337 DS-1, team level).
 *
 * Files: public/data/team_shot_defence/index.json and <team>.json, written by
 * build_team_shot_defence.R. Every number is "against this defence", compared
 * with the league; tiers follow the owner's reliability rule with RS-1's team
 * minimums (ranked / early_read greyed with its count / hidden, value null).
 * A hidden number with a `hold` has enough shots but is under review (NBA_analytics#626).
 * Text built here stays descriptive: no causal wording.
 */

export type TsdTier = 'ranked' | 'early_read' | 'hidden';
export type TsdZoneKey = 'rim' | 'paint' | 'mid_range' | 'corner_3' | 'above_break_3';
export type TsdMeasureKind = 'share' | 'contest';
/** Why a number with enough shots is withheld. */
export type TsdHoldReason = 'arena_recording';

export const TSD_ZONE_KEYS: TsdZoneKey[] = ['rim', 'paint', 'mid_range', 'corner_3', 'above_break_3'];

export interface TsdAgreement {
  n: number;
  r: number;
}

export interface TsdMeasure {
  key: string;
  tier: TsdTier;
  /** Shrunk team rate minus the league rate (proportion, e.g. -0.041); null when hidden. */
  value: number | null;
  raw: number | null;
  team_rate: number | null;
  league_rate: number | null;
  interval_lo: number | null;
  interval_hi: number | null;
  se: number | null;
  /** Ranked defences only. */
  percentile: number | null;
  z_league: number | null;
  attempts: number;
  minimums: { early_read: number | null; ranked: number | null };
  agreement: TsdAgreement | null;
  /** Set when the number is withheld for a reason other than sample size. */
  hold: TsdHoldReason | null;
}

export interface TsdZone {
  zone: TsdZoneKey;
  label: string;
  opponent_attempts: number;
  opponent_made: number;
  share: TsdMeasure;
  contest: TsdMeasure;
}

export interface TsdThreeCombined {
  key: string;
  tier: TsdTier;
  tier_rule: string;
  value: number | null;
  interval_lo: number | null;
  interval_hi: number | null;
  league_rate: number | null;
  attempts: number;
}

export interface TeamShotDefenceFile {
  schema_version: string;
  sport: string;
  issue: string;
  level: 'team';
  team: string;
  season: string;
  through_date: string;
  generated_at: string;
  games: number;
  opponent_shots: number;
  sample_unit: string;
  label: string;
  zones: TsdZone[];
  three_point_combined: TsdThreeCombined;
  caveats: string[];
}

export interface TsdScatterRow {
  team: string;
  opponent_shots: number;
  rim: { value: number | null; tier: TsdTier };
  three: { value: number | null; tier: TsdTier };
  mid_range: { value: number | null; tier: TsdTier };
}

export interface TsdCorrelation {
  x: string;
  y: string;
  predicted_sign: 'negative' | 'positive';
  n: number;
  r: number | null;
  interval_lo: number | null;
  interval_hi: number | null;
}

export interface TeamShotDefenceIndex {
  schema_version: string;
  sport: string;
  issue: string;
  level: 'team';
  season: string;
  through_date: string;
  generated_at: string;
  source: string;
  total_opponent_shots: number;
  sample_unit: string;
  label: string;
  league: Record<TsdZoneKey, { attempts: number; made: number; share: number; accuracy: number }>;
  zones: { zone: TsdZoneKey; label: string }[];
  method: {
    zone_definitions: Record<string, string>;
    zone_source: string;
    shrinkage: string;
    eb_prior_weight: number;
    interval: string;
    percentile: string;
    z_league: string;
    bars: { ranked: number; early_read: number };
    tier_rule: string;
    minimums_source: string;
    minimums_status: string;
    minimums: Record<TsdZoneKey, Record<TsdMeasureKind, { early_read: number | null; ranked: number | null }>>;
    rs1_data_note: string;
    three_point_combined_tier: string;
  };
  holds: { measure: TsdMeasureKind; zone: TsdZoneKey; reason: TsdHoldReason; issue: string }[];
  tier_counts: Record<string, Partial<Record<TsdMeasureKind, Record<TsdTier, number>>>>;
  teams: { team: string; file: string; games: number; opponent_shots: number }[];
  scatter: TsdScatterRow[];
  hypothesis_test: {
    idea_rim_pushes_out: TsdCorrelation;
    idea_perimeter_pushes_mid: TsdCorrelation;
    quadrants: {
      fewer_rim_more_three: number;
      fewer_rim_fewer_three: number;
      more_rim_more_three: number;
      more_rim_fewer_three: number;
    };
    teams_in_test: string[];
  };
  caveats: string[];
  proposed: string[];
}

/** Where a zone's shots are taken, as a phrase after a verb ("took ... of their shots at the rim"). */
export const TSD_ZONE_PHRASE: Record<TsdZoneKey, string> = {
  rim: 'at the rim',
  paint: 'in the paint outside the rim area',
  mid_range: 'from mid-range',
  corner_3: 'from the corner 3',
  above_break_3: 'from above-the-break 3',
};

/** A proportion as percentage points with one decimal and no sign, e.g. 0.041 -> "4.1". */
export const points = (v: number): string => Math.abs(v * 100).toFixed(1);

/** Signed percentage points for labels, with a real minus sign: +5.1 / −4.1 / 0.0. */
export function signedPoints(v: number | null): string {
  if (v === null) return '—';
  const p = Math.round(v * 1000) / 10;
  if (p === 0) return '0.0';
  return `${p > 0 ? '+' : '−'}${Math.abs(p).toFixed(1)}`;
}

/** Shown wherever a held number would be. */
export const TSD_HOLD_LABEL = 'Under review';
export const TSD_HOLD_NOTE =
  'Home arenas appear to record shot distance differently, which moves these numbers, so they are not shown while that is studied.';

/** Whether a zone's measure is withheld across the league. */
export const isHeld = (index: TeamShotDefenceIndex, zone: TsdZoneKey, kind: TsdMeasureKind): boolean =>
  index.holds.some((h) => h.zone === zone && h.measure === kind);

/** The plain sentence under the chart, built only from the numbers. */
export function tsdSentence(zone: TsdZone, kind: TsdMeasureKind): string {
  const m = zone[kind];
  const where = TSD_ZONE_PHRASE[zone.zone];
  if (m.hold) {
    const what = kind === 'share' ? `The share of opponents’ shots ${where}` : `How well opponents shot ${where} against this defense`;
    return `${what} is under review. ${TSD_HOLD_NOTE}`;
  }
  if (m.tier === 'hidden' || m.value === null) {
    return `Not enough opponent shots yet to show ${kind === 'share' ? 'how often' : 'how well'} opponents shot ${where} against this defense (${m.attempts.toLocaleString('en-US')} ${kind === 'share' ? 'shots faced' : 'attempts in this zone'}).`;
  }
  const v = m.value;
  if (Math.abs(v) < 0.0005) {
    return kind === 'share'
      ? `Against this defense, opponents took about the same share of their shots ${where} as the league.`
      : `Against this defense, opponents shot about as well ${where} as the league.`;
  }
  if (kind === 'share') {
    return `Against this defense, opponents took ${points(v)} points ${v < 0 ? 'fewer' : 'more'} of their shots ${where} than the league.`;
  }
  return `Against this defense, opponents shot ${points(v)} points ${v < 0 ? 'worse' : 'better'} ${where} than the league.`;
}

export const TSD_TIER_LABEL: Record<TsdTier, string> = {
  ranked: 'Ranked',
  early_read: 'Early read',
  hidden: 'Not enough shots yet',
};

/** The tier as shown: a held number says so instead of blaming the sample. */
export const tierLabel = (m: Pick<TsdMeasure, 'tier' | 'hold'>): string => (m.hold ? TSD_HOLD_LABEL : TSD_TIER_LABEL[m.tier]);

/** "r = −0.43 (95% interval −0.68 to −0.08), 30 defences" or a not-enough note. */
export function correlationText(c: TsdCorrelation): string {
  if (c.r === null || c.interval_lo === null || c.interval_hi === null) {
    return `Not enough defenses with both numbers shown yet (${c.n}).`;
  }
  const f = (x: number) => `${x < 0 ? '−' : ''}${Math.abs(x).toFixed(2)}`;
  return `r = ${f(c.r)} (95% interval ${f(c.interval_lo)} to ${f(c.interval_hi)}), ${c.n} defenses`;
}

/** Whether the interval sits wholly on the predicted side of zero. */
export function correlationVerdict(c: TsdCorrelation): 'consistent' | 'not_settled' | 'against' | 'too_few' {
  if (c.r === null || c.interval_lo === null || c.interval_hi === null) return 'too_few';
  const neg = c.predicted_sign === 'negative';
  if (neg ? c.interval_hi < 0 : c.interval_lo > 0) return 'consistent';
  if (neg ? c.interval_lo > 0 : c.interval_hi < 0) return 'against';
  return 'not_settled';
}
