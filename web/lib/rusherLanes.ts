/**
 * Run direction by rusher (front-office#340, NF-2).
 *
 * Shapes of web/public/data/rushing/<gsis_id>.json and rushing/rushing_index.json
 * (build_rusher_lanes.R) and the pure helpers the lane chart uses. Each rusher figure is
 * compared with the league figure for the same lane. Wording rules: describe what happened on
 * the rusher's carries; no causal wording. The percentile is shown for ranked figures; the
 * z-score only in the tooltip and the detail table.
 */
import { RUN_LANE_ORDER, cellLabel, directionGlyph, ordinal } from './defenceDeterrence';

export { RUN_LANE_ORDER, cellLabel, directionGlyph, ordinal };

export type RushStat = 'yards_per_carry' | 'success_rate' | 'epa_per_carry';
export type RushView = 'carries' | RushStat;
export type RushTier = 'ranked' | 'early_read' | 'hidden';

export const RUSH_STATS: RushStat[] = ['yards_per_carry', 'success_rate', 'epa_per_carry'];

export interface RushFigure {
  tier: RushTier;
  /** Carries behind this figure (in the lane, or in all seven lanes for overall). */
  sample: number;
  value: number | null;
  league: number | null;
  difference: number | null;
  /** Proposed minimums from the split-half method; null when the curve never reached the bar. */
  min_early_read: number | null;
  min_ranked: number | null;
  percentile: number | null;
  z: number | null;
  rank: number | null;
  ranked_rushers: number | null;
}

export interface RushLane {
  id: string;
  carries: number;
  /** Share of the rusher's laned carries, in percent. */
  share: number | null;
  yards_per_carry: RushFigure;
  success_rate: RushFigure;
  epa_per_carry: RushFigure;
}

export interface LeagueLane {
  id: string;
  carries: number;
  share: number;
  yards_per_carry: number | null;
  success_rate: number | null;
  epa_per_carry: number | null;
}

export interface RushLeague {
  lanes: LeagueLane[];
  overall: { carries: number; yards_per_carry: number | null; success_rate: number | null; epa_per_carry: number | null };
}

export interface RusherFile {
  schema_version: string;
  generated_at: string;
  season: number;
  through_week: number;
  issue: string;
  player_id: string;
  player_name: string;
  team: string;
  position?: string | null;
  carries: number;
  laned_carries: number;
  carries_without_lane: number;
  overall: { carries: number } & Record<RushStat, RushFigure>;
  lanes: RushLane[];
  league: RushLeague;
  limits: string[];
}

export interface RushIndexEntry {
  player_id: string;
  player_name: string;
  team: string;
  position?: string | null;
  carries: number;
  laned_carries: number;
  yards_per_carry: number | null;
  success_rate: number | null;
  epa_per_carry: number | null;
  overall_tier: RushTier;
  lanes_shown: number;
}

export interface RushMinimum {
  measure_id: string;
  category: string;
  stat: RushStat;
  unit: string;
  status: string;
  min_carries_early_read: number | null;
  min_carries_ranked: number | null;
  early_read_not_reached_share: number;
  ranked_not_reached_share: number;
  curve: { n_per_half: number; sample: number; rushers: number; r: number | null; r_sb: number | null }[];
}

export interface RushIndex {
  schema_version: string;
  generated_at: string;
  season: number;
  through_week: number;
  source: string;
  issue: string;
  method: Record<string, unknown> & { tier_rule: { ranked_at: number; early_read_at: number; note: string } };
  limits: string[];
  minimums_status: string;
  minimums: RushMinimum[];
  reliability_settings: Record<string, unknown>;
  league: RushLeague;
  rushers: RushIndexEntry[];
}

export const RUSH_LABEL: Record<RushView, string> = {
  carries: 'Carries',
  yards_per_carry: 'Yards per carry',
  success_rate: 'Success rate',
  epa_per_carry: 'EPA per carry',
};

/** File of one rusher, relative to /data/. */
export const rusherFilePath = (id: string): string => `rushing/${encodeURIComponent(id)}.json`;
export const RUSH_INDEX_PATH = 'rushing/rushing_index.json';

const digits = (s: RushStat): number => (s === 'epa_per_carry' ? 2 : 1);

/** A figure in its own units: "4.6", "47.3%", "+0.05". */
export function formatValue(v: number, s: RushStat): string {
  if (s === 'success_rate') return `${v.toFixed(1)}%`;
  if (s === 'epa_per_carry') return `${v > 0 ? '+' : v < 0 ? '−' : ''}${Math.abs(v).toFixed(2)}`;
  return v.toFixed(1);
}

/** A difference from the league: "+0.8 yds", "−3.1 pts", "+0.05". */
export function formatDifference(v: number, s: RushStat | 'carries'): string {
  const d = s === 'carries' ? 1 : digits(s);
  const sign = v > 0 ? '+' : v < 0 ? '−' : '±';
  const unit = s === 'yards_per_carry' ? ' yds' : s === 'success_rate' || s === 'carries' ? ' pts' : '';
  return `${sign}${Math.abs(v).toFixed(d)}${unit}`;
}

const where = (id: string): string => (id === 'middle' ? 'up the middle' : `at ${id.split('_').join(' ')}`);

/** "Below the minimum" label for a hidden figure: grey and labelled, with its carries. */
export function belowMinimumLabel(f: RushFigure): string {
  if (f.min_early_read === null) return `No minimum reached this season (${f.sample} carries)`;
  return `Below the minimum: ${f.sample} of ${f.min_early_read} carries`;
}

export function tierLabel(f: RushFigure): string {
  if (f.tier === 'ranked') return 'Ranked';
  if (f.tier === 'early_read') return `Early read (${f.sample} carries)`;
  return belowMinimumLabel(f);
}

/** One plain sentence for a lane figure. */
export function laneSentence(id: string, s: RushStat, f: RushFigure): string {
  if (f.tier === 'hidden' || f.value === null || f.difference === null) {
    return `Carries ${where(id)}: not enough for a reliable ${RUSH_LABEL[s].toLowerCase()} yet (${f.sample} carries).`;
  }
  const prefix = f.tier === 'early_read' ? `Early read, ${f.sample} carries: ` : '';
  const lg = f.league === null ? '' : ` (league ${formatValue(f.league, s)})`;
  const d = f.difference;
  if (d === 0) return `${prefix}${RUSH_LABEL[s]} ${where(id)} was ${formatValue(f.value, s)}, level with the league${lg}.`;
  return `${prefix}${RUSH_LABEL[s]} ${where(id)} was ${formatValue(f.value, s)}, ${formatDifference(Math.abs(d), s).slice(1)} ${
    d > 0 ? 'above' : 'below'
  } the league${lg}.`;
}

/** Sentence for the carries view of a lane. */
export function carriesSentence(lane: RushLane, league: LeagueLane | undefined): string {
  const share = lane.share ?? 0;
  const lg = league ? `; league ${league.share.toFixed(1)}%` : '';
  return `${lane.carries} carries ${where(lane.id)}, ${share.toFixed(1)}% of his laned carries${lg}.`;
}

/** Tooltip: the only place besides the detail table where the z-score appears. */
export function laneTooltip(id: string, s: RushStat, f: RushFigure): string {
  const parts = [`${cellLabel(id)}, ${RUSH_LABEL[s].toLowerCase()}`];
  if (f.tier === 'hidden' || f.value === null) {
    parts.push(belowMinimumLabel(f));
    if (f.league !== null) parts.push(`league ${formatValue(f.league, s)}`);
  } else {
    parts.push(`${formatValue(f.value, s)}`);
    if (f.league !== null) parts.push(`league ${formatValue(f.league, s)}`);
    if (f.difference !== null) parts.push(`difference ${formatDifference(f.difference, s)}`);
    parts.push(`${f.sample} carries`);
    if (f.tier === 'ranked' && f.percentile !== null) parts.push(`${ordinal(f.percentile)} percentile`);
    if (f.tier === 'ranked' && f.z !== null) parts.push(`z-score ${f.z.toFixed(2)}`);
    if (f.tier === 'early_read') parts.push('early read, unranked');
  }
  return parts.join('; ');
}

/** Largest absolute shown difference for the bar scale. */
export function differenceMax(lanes: RushLane[], view: RushView, league: LeagueLane[]): number {
  if (view === 'carries') {
    const vals = lanes.map((l) => Math.abs((l.share ?? 0) - (league.find((x) => x.id === l.id)?.share ?? 0)));
    return Math.max(5, ...vals);
  }
  const vals = lanes
    .map((l) => l[view])
    .filter((f) => f.tier !== 'hidden' && f.difference !== null)
    .map((f) => Math.abs(f.difference as number));
  const fallback = view === 'epa_per_carry' ? 0.2 : view === 'yards_per_carry' ? 1 : 5;
  return Math.max(fallback, ...vals);
}

/** The index without the reliability curves, for client components. */
export function clientIndex(index: RushIndex): RushIndex {
  return { ...index, minimums: index.minimums.map((m) => ({ ...m, curve: [] })) };
}
