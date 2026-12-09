/**
 * Coverage defenders (front-office#341, NF-3).
 *
 * Shapes of web/public/data/coverage/<gsis_id>.json and coverage/coverage_index.json
 * (build_coverage_defenders.R) and the pure helpers the player panel section uses. Every figure
 * is compared with the norm for the player's position (corners with corners, safeties with
 * safeties). Wording rules: describe passes thrown his way while he was on the field; no causal
 * wording. Targets are Pro Football Reference's charting, one service's judgement. The
 * percentile is shown for ranked figures; the z-score only in the tooltip.
 */
import { directionGlyph, ordinal } from './defenceDeterrence';

export { directionGlyph, ordinal };

export type CoverageStat = 'targets_per_100_pass_snaps' | 'completion_rate' | 'yards_per_target';
export type CoverageTier = 'ranked' | 'early_read' | 'hidden';
export type CoverageGroup = 'CB' | 'S';

export const COVERAGE_STATS: CoverageStat[] = ['targets_per_100_pass_snaps', 'completion_rate', 'yards_per_target'];

export const COVERAGE_LABEL: Record<CoverageStat, string> = {
  targets_per_100_pass_snaps: 'Targets per 100 pass snaps',
  completion_rate: 'Completion rate allowed',
  yards_per_target: 'Yards per target allowed',
};

/** Which question each figure answers: deterrence or contest. */
export const COVERAGE_KIND: Record<CoverageStat, 'Deterrence' | 'Contest'> = {
  targets_per_100_pass_snaps: 'Deterrence',
  completion_rate: 'Contest',
  yards_per_target: 'Contest',
};

export const GROUP_LABEL: Record<CoverageGroup, { one: string; many: string }> = {
  CB: { one: 'corner', many: 'corners' },
  S: { one: 'safety', many: 'safeties' },
};

export interface CoverageFigure {
  tier: CoverageTier;
  /** Estimated pass snaps (deterrence) or targets (contest) behind the figure. */
  sample: number;
  unit: string;
  value: number | null;
  norm: number | null;
  difference: number | null;
  /** Proposed minimums from the split-half method; null when the curve never reached the bar. */
  min_early_read: number | null;
  min_ranked: number | null;
  percentile: number | null;
  z: number | null;
  rank: number | null;
  ranked_players: number | null;
}

export interface CoverageNorm {
  group: CoverageGroup;
  players: number;
  targets_per_100_pass_snaps: number | null;
  completion_rate: number | null;
  yards_per_target: number | null;
}

export interface CoverageFile {
  schema_version: string;
  generated_at: string;
  season: number;
  through_week: number;
  issue: string;
  player_id: string;
  pfr_player_id: string;
  player_name: string;
  team: string;
  position: CoverageGroup;
  games: number;
  defense_snaps: number;
  pass_snaps_estimated: number;
  targets: number;
  figures: Record<CoverageStat, CoverageFigure>;
  norm: CoverageNorm;
  limits: string[];
}

export interface CoverageIndexEntry {
  player_id: string;
  player_name: string;
  team: string;
  position: CoverageGroup;
  games: number;
  pass_snaps_estimated: number;
  targets: number;
  tiers: Record<CoverageStat, CoverageTier>;
}

export interface CoverageCurvePoint {
  n_per_half: number;
  sample: number;
  players: number;
  r: number | null;
  r_sb: number | null;
  r_sb_lo: number | null;
  r_sb_hi: number | null;
}

export interface CoverageMinimum {
  measure_id: string;
  stat: CoverageStat;
  unit: string;
  status: string;
  full_season: { players: number; r: number | null; r_sb: number | null; r_sb_lo: number | null; r_sb_hi: number | null };
  min_early_read: number | null;
  min_ranked: number | null;
  early_read_not_reached_share: number;
  ranked_not_reached_share: number;
  curve: CoverageCurvePoint[];
}

export interface CoverageIndex {
  schema_version: string;
  generated_at: string;
  season: number;
  through_week: number;
  source: string;
  issue: string;
  method: Record<string, unknown> & { tier_rule: { ranked_at: number; early_read_at: number; note: string } };
  limits: string[];
  minimums_status: string;
  minimums: CoverageMinimum[];
  reliability_settings: Record<string, unknown>;
  norms: CoverageNorm[];
  tier_counts: Record<CoverageStat, { ranked: number; early_read: number; hidden: number }>;
  players: CoverageIndexEntry[];
}

export function coverageFilePath(id: string): string {
  return `coverage/${encodeURIComponent(id)}.json`;
}

const DIGITS: Record<CoverageStat, number> = { targets_per_100_pass_snaps: 1, completion_rate: 1, yards_per_target: 1 };

export function formatCoverageValue(v: number, stat: CoverageStat): string {
  return `${v.toFixed(DIGITS[stat])}${stat === 'completion_rate' ? '%' : ''}`;
}

/** Signed difference with a real minus sign; never colour alone (pair with directionGlyph). */
export function formatCoverageDifference(v: number, stat: CoverageStat): string {
  const sign = v > 0 ? '+' : v < 0 ? '−' : '±';
  return `${sign}${Math.abs(v).toFixed(DIGITS[stat])}${stat === 'completion_rate' ? ' pts' : ''}`;
}

/** "232 est. pass snaps" / "23 targets". */
export function sampleText(f: CoverageFigure): string {
  return f.unit === 'targets' ? `${f.sample} targets` : `${f.sample} est. pass snaps`;
}

export function coverageTierLabel(f: CoverageFigure): string {
  if (f.tier === 'ranked') return `Ranked (${sampleText(f)})`;
  if (f.tier === 'early_read') return `Early read, unranked (${sampleText(f)})`;
  return `Withheld: below the reliability bar (${sampleText(f)})`;
}

/** Why a figure is withheld: his sample is short of the minimum, or no sample reaches the bar this season. */
export function withheldReason(f: CoverageFigure): string {
  if (f.min_early_read === null) return 'no sample size reached the 0.5 split-half bar this season';
  return `needs ${f.min_early_read} ${f.unit === 'targets' ? 'targets' : 'est. pass snaps'} for an early read`;
}

/** One plain sentence for a shown figure. */
export function coverageSentence(stat: CoverageStat, f: CoverageFigure, group: CoverageGroup): string {
  const many = GROUP_LABEL[group].many;
  if (f.tier === 'hidden' || f.value === null || f.difference === null || f.norm === null) {
    return `${COVERAGE_LABEL[stat]}: withheld (${sampleText(f)}; ${withheldReason(f)}). The ${many}' norm is ${
      f.norm === null ? 'not available' : formatCoverageValue(f.norm, stat)
    }.`;
  }
  const dir = f.difference > 0 ? 'above' : f.difference < 0 ? 'below' : 'level with';
  const lead =
    stat === 'targets_per_100_pass_snaps'
      ? `Passes went his way ${formatCoverageValue(f.value, stat)} times per 100 estimated pass snaps while he was on the field`
      : stat === 'completion_rate'
        ? `Passes thrown his way were completed ${formatCoverageValue(f.value, stat)} of the time`
        : `Passes thrown his way gained ${formatCoverageValue(f.value, stat)} yards per target`;
  return `${lead}, ${dir} the ${many}' ${formatCoverageValue(f.norm, stat)}${f.tier === 'early_read' ? ' (early read)' : ''}.`;
}

export function coverageTooltip(stat: CoverageStat, f: CoverageFigure, group: CoverageGroup): string {
  const base = coverageSentence(stat, f, group);
  if (f.tier === 'ranked' && f.percentile !== null) {
    return `${base} ${ordinal(f.percentile)} percentile among ${f.ranked_players ?? ''} ranked ${GROUP_LABEL[group].many}${
      f.z !== null ? `; z-score ${f.z.toFixed(2)}` : ''
    }.`;
  }
  return base;
}

/** True when no figure of the file is shown. */
export function allWithheld(file: CoverageFile): boolean {
  return COVERAGE_STATS.every((s) => file.figures[s].tier === 'hidden');
}
