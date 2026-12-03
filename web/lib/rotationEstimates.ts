/**
 * Ranked estimates list (NBA_analytics#294, step 3): client-safe helpers for
 * the controls, their URL state and the rows shown. No fs here; the file is
 * read at build time by lib/rotationsData.ts and passed down.
 *
 * URL query (all optional; a missing or bad value falls back to its default):
 *   stat  one of the 11 rotation stats (default: the first Impact stat in contract order)
 *   min   one of the file's minutes options (default: the file's minutes_default)
 *   sort  "effect" (default) or "minutes"
 *   show  "all" (default) or "clear"
 */
import type {
  RotationEstimate,
  RotationEstimatesFile,
  RotationEstimatesOption,
  RotationStatKey,
} from '@/lib/types';
import { ROTATION_STAT_META } from '@/lib/rotationsConfig';

export type EstimatesSort = 'effect' | 'minutes';
export type EstimatesShow = 'all' | 'clear';

export interface EstimatesSettings {
  stat: RotationStatKey;
  min: number;
  sort: EstimatesSort;
  show: EstimatesShow;
}

/** All 11 stats in contract order (the order of ROTATION_STAT_META). */
export const ESTIMATE_STATS = Object.keys(ROTATION_STAT_META) as RotationStatKey[];

/** The first Impact stat in contract order (net rating). */
export const ESTIMATE_DEFAULT_STAT: RotationStatKey =
  ESTIMATE_STATS.find((s) => ROTATION_STAT_META[s].category === 'impact') ?? ESTIMATE_STATS[0];

export const ESTIMATE_SORTS: readonly EstimatesSort[] = ['effect', 'minutes'];
export const ESTIMATE_SHOWS: readonly EstimatesShow[] = ['all', 'clear'];

/** Shown in the ranked-list slot when the team's estimates file is not published. */
export const ROTATION_ESTIMATES_MISSING_MESSAGE = 'Ranked pairing estimates have not been published yet.';

type ParamsLike = { get(name: string): string | null } | null | undefined;

export function defaultEstimatesSettings(file: Pick<RotationEstimatesFile, 'minutes_default'>): EstimatesSettings {
  return { stat: ESTIMATE_DEFAULT_STAT, min: file.minutes_default, sort: 'effect', show: 'all' };
}

/** Settings from the URL; each bad or missing value falls back to its default. */
export function parseEstimatesSettings(
  params: ParamsLike,
  file: Pick<RotationEstimatesFile, 'minutes_default' | 'minutes_options'>,
): EstimatesSettings {
  const d = defaultEstimatesSettings(file);
  const get = (k: string): string | null => (params ? params.get(k) : null);
  const stat = get('stat');
  const minRaw = get('min');
  const min = minRaw !== null && /^\d+$/.test(minRaw) ? Number(minRaw) : NaN;
  const sort = get('sort');
  const show = get('show');
  return {
    stat: stat && (ESTIMATE_STATS as string[]).includes(stat) ? (stat as RotationStatKey) : d.stat,
    min: file.minutes_options.includes(min) ? min : d.min,
    sort: sort && (ESTIMATE_SORTS as string[]).includes(sort) ? (sort as EstimatesSort) : d.sort,
    show: show && (ESTIMATE_SHOWS as string[]).includes(show) ? (show as EstimatesShow) : d.show,
  };
}

/**
 * The query string for these settings, keeping every other parameter (the
 * explorer's season/on/off). Defaults are left out so a plain page URL stays plain.
 */
export function estimatesQuery(
  current: string,
  s: EstimatesSettings,
  file: Pick<RotationEstimatesFile, 'minutes_default'>,
): string {
  const q = new URLSearchParams(current.startsWith('?') ? current.slice(1) : current);
  const d = defaultEstimatesSettings(file);
  const put = (k: string, v: string, dv: string) => (v === dv ? q.delete(k) : q.set(k, v));
  put('stat', s.stat, d.stat);
  put('min', String(s.min), String(d.min));
  put('sort', s.sort, d.sort);
  put('show', s.show, d.show);
  // Keep the explorer's literal commas readable.
  return q.toString().replace(/%2C/gi, ',');
}

export function estimatesOption(file: RotationEstimatesFile, min: number): RotationEstimatesOption | null {
  return file.options.find((o) => o.min_minutes === min) ?? null;
}

/**
 * Rows for one stat, filtered and sorted. "effect" ranks the best estimate
 * for the team first: largest first, or smallest first for lower-is-better
 * stats (defensive rating, turnover rate, opponent eFG%). Style stats have no
 * better direction and rank largest first. "minutes" ranks most minutes first.
 */
export function estimateRows(option: RotationEstimatesOption | null, s: EstimatesSettings): RotationEstimate[] {
  if (!option) return [];
  const lowerBetter = ROTATION_STAT_META[s.stat].better === 'lower';
  const rows = option.estimates.filter((e) => e.stat === s.stat && (s.show === 'all' || e.clear_of_zero));
  return rows.sort((a, b) => {
    if (s.sort === 'minutes') return b.minutes - a.minutes || b.adjusted - a.adjusted;
    return lowerBetter ? a.adjusted - b.adjusted : b.adjusted - a.adjusted;
  });
}

/** Shared axis for the bars: always holds zero and every interval shown, a little padded. */
export function estimatesAxis(rows: readonly RotationEstimate[]): { lo: number; hi: number } {
  let lo = 0;
  let hi = 0;
  for (const r of rows) {
    lo = Math.min(lo, r.interval_low, r.adjusted);
    hi = Math.max(hi, r.interval_high, r.adjusted);
  }
  if (lo === hi) return { lo: -1, hi: 1 };
  const pad = (hi - lo) * 0.05;
  return { lo: lo - pad, hi: hi + pad };
}

/** Position of a value on the axis, as a percentage from the left. */
export const axisPercent = (v: number, axis: { lo: number; hi: number }): number =>
  ((v - axis.lo) / (axis.hi - axis.lo)) * 100;

export const estimateReadText = (e: Pick<RotationEstimate, 'clear_of_zero'>): string =>
  e.clear_of_zero ? 'clear of zero' : 'too early to tell';

/**
 * Keeps only the fields the list renders, so the page's embedded data stays
 * small (the explorer and cards do not use this file).
 */
export function slimEstimatesFile(file: RotationEstimatesFile): RotationEstimatesFile {
  return {
    ...file,
    options: file.options.map((o) => ({
      ...o,
      estimates: o.estimates.map((e) => ({
        player_a_id: e.player_a_id,
        player_a_name: e.player_a_name,
        player_b_id: e.player_b_id,
        player_b_name: e.player_b_name,
        stat: e.stat,
        stat_category: e.stat_category,
        raw: e.raw,
        adjusted: e.adjusted,
        interval_low: e.interval_low,
        interval_high: e.interval_high,
        se: e.se,
        p_value: e.p_value,
        p_adjusted: e.p_adjusted,
        minutes: e.minutes,
        possessions: e.possessions,
        clear_of_zero: e.clear_of_zero,
        strong: e.strong,
      })),
    })),
  };
}
