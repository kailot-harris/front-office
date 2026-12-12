/**
 * Percentile and z-score display helpers (ZS-2.1, front-office#382; convention
 * docs/zscore-convention.md, ZS-1 #344, sections 3 and 4).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * No React here, so every rule the three components follow is unit-tested on its own:
 * - ordinalSuffix / percentileOrdinal: "92nd" from a published 1 dp percentile.
 * - zTypeWords: the z type in words for the tooltip.
 * - isStandardScoreOutlier: |round(z, 2)| >= outlier_abs_z (2.00 under convention 1).
 * - standardScoreDisplay: which state a cell shows (ranked, early read, value only).
 * - standardScoreLines: the tooltip lines, in the order of section 4.2.
 * - readStandardScore: one stat's props from a data row and its file's
 *   standard_scores block (snake_case, camelCase and nested `value` key styles).
 *
 * The percentile follows the raw value and is never flipped (owner decision 2); for
 * lower-is-better stats the tooltip says so in words.
 */

export type StandardScoreZType = 'plain' | 'log' | 'sqrt' | 'logit' | 'normal_score';
export type StandardScoreStatus = 'ranked' | 'early_read' | 'hidden' | 'pending_335';
export type StandardScoreBasis = 'observed' | 'projection';
export type StandardScorePeer = 'league' | 'position';

/** One stat's entry in a file's standard_scores block (schemas/standard_scores.schema.json). */
export interface StandardScoreStatMeta {
  z_type: StandardScoreZType;
  lower_is_better: boolean;
  peer_groups: { league?: number; position?: Record<string, number> };
  sample_unit: string;
  sample_minimum: number | null;
  split_half_agreement: number | null;
  status: StandardScoreStatus;
  basis?: StandardScoreBasis;
}

/** The standard_scores block a published file carries (convention section 3.6). */
export interface StandardScoresBlock {
  convention_version: number;
  season: string;
  outlier_abs_z: number;
  stats: Record<string, StandardScoreStatMeta>;
}

/** Plain props shared by PercentileCell and StandardScoreTooltip. */
export interface StandardScoreData {
  /** The raw value, shown as today. */
  value: number | null;
  /** Unit in words for the tooltip, e.g. "points per game". */
  unit?: string | null;
  /** Fixed decimals for the value; default: as published, up to 2. */
  digits?: number;
  /** Published percentile (0-100, 1 dp) in the headline peer group. */
  percentile?: number | null;
  /** Published z (2 dp) in the headline peer group. */
  z?: number | null;
  zType?: StandardScoreZType | null;
  /** Plural peer noun, e.g. "guards" or "NBA players". Shown in the tooltip, not in the cell. */
  peerLabel?: string | null;
  /** Qualified members in the headline peer group. */
  peerCount?: number | null;
  season?: string | null;
  /** This player's or team's sample, in sampleUnit. */
  sample?: number | null;
  sampleUnit?: string | null;
  sampleMinimum?: number | null;
  /** Only 'ranked' shows a percentile, z or marker. Missing means value only. */
  status?: StandardScoreStatus | null;
  basis?: StandardScoreBasis | null;
  lowerIsBetter?: boolean | null;
  /** Outlier threshold on |z| (the block's outlier_abs_z). Default 2. */
  outlierAbsZ?: number | null;
  /** League-wide figures, given when the position group is the headline. */
  leaguePercentile?: number | null;
  leagueZ?: number | null;
}

export const DEFAULT_OUTLIER_ABS_Z = 2;

const finite = (x: unknown): number | null => (typeof x === 'number' && Number.isFinite(x) ? x : null);

/** 'st' / 'nd' / 'rd' / 'th' for a whole number (11th, 12th, 13th, 21st, 112th). */
export function ordinalSuffix(n: number): string {
  const k = Math.abs(Math.trunc(n));
  const last2 = k % 100;
  if (last2 >= 11 && last2 <= 13) return 'th';
  switch (k % 10) {
    case 1:
      return 'st';
    case 2:
      return 'nd';
    case 3:
      return 'rd';
    default:
      return 'th';
  }
}

/** The whole-number percentile shown on the page. Mid-rank never gives 0 or 100, so 1 to 99. */
export function percentileWhole(p: number): number {
  return Math.min(99, Math.max(1, Math.round(p)));
}

/** "92nd" from 91.6; null when there is no percentile. */
export function percentileOrdinal(p: number | null | undefined): string | null {
  const v = finite(p);
  if (v === null) return null;
  const w = percentileWhole(v);
  return `${w}${ordinalSuffix(w)}`;
}

const Z_TYPE_WORDS: Record<StandardScoreZType, string> = {
  plain: 'standard',
  log: 'log scale',
  sqrt: 'square-root scale',
  logit: 'log-odds scale',
  normal_score: 'rank-based',
};

/** The z type in words (convention 4.2): plain is "standard", normal_score "rank-based". */
export function zTypeWords(t: StandardScoreZType | null | undefined): string {
  return t ? Z_TYPE_WORDS[t] ?? 'standard' : 'standard';
}

/** z to 2 dp, half away from zero, so +1.995 and -1.995 round alike. */
export function roundZ(z: number): number {
  return (Math.sign(z) * Math.round(Math.abs(z) * 100 + 1e-9)) / 100;
}

/** Outlier test (section 3.5): |z rounded to 2 dp| >= threshold (2.00 by default). */
export function isStandardScoreOutlier(z: number | null | undefined, outlierAbsZ?: number | null): boolean {
  const v = finite(z);
  if (v === null) return false;
  const t = finite(outlierAbsZ) ?? DEFAULT_OUTLIER_ABS_Z;
  return Math.abs(roundZ(v)) >= t;
}

/** "+1.84" / "−1.21" (true minus sign) / "0.00". */
export function formatZ(z: number): string {
  const r = roundZ(z);
  const s = Math.abs(r).toFixed(2);
  if (r > 0) return `+${s}`;
  if (r < 0) return `−${s}`;
  return '0.00';
}

/** "1,611" style count. */
export function formatCount(n: number): string {
  return n.toLocaleString('en-US', { maximumFractionDigits: 1 });
}

/** The raw value as text: fixed digits when given, otherwise as published (up to 2 dp). */
export function formatStatValue(value: number | null | undefined, digits?: number): string {
  const v = finite(value);
  if (v === null) return '–';
  const opts = digits === undefined
    ? { maximumFractionDigits: 2 }
    : { minimumFractionDigits: digits, maximumFractionDigits: digits };
  return v.toLocaleString('en-US', opts);
}

/** Column header text: "Percentile among guards, 2026-27" (convention 4.1). */
export function percentileHeaderLabel(peerLabel: string, season?: string | null, basis?: StandardScoreBasis | null): string {
  const head = basis === 'projection' ? 'Projected percentile' : 'Percentile';
  return season ? `${head} among ${peerLabel}, ${season}` : `${head} among ${peerLabel}`;
}

/** Outlier marker accessible name: "Outlier: 2.3 standard deviations above other guards". */
export function outlierLabel(z: number, peerLabel?: string | null): string {
  const dir = z < 0 ? 'below' : 'above';
  const size = (Math.round(Math.abs(roundZ(z)) * 10 + 1e-9) / 10).toFixed(1);
  return `Outlier: ${size} standard deviations ${dir} other ${peerLabel || 'peers'}`;
}

export type StandardScoreDisplay = 'ranked' | 'early_read' | 'value';

/**
 * What a cell shows. ranked: value, ordinal, and the marker when an outlier.
 * early_read: muted value, "early read", sample. Everything else (hidden, pending_335,
 * no status, or a ranked stat whose percentile is null, such as a small peer group):
 * the value only.
 */
export function standardScoreDisplay(d: Pick<StandardScoreData, 'status' | 'percentile'>): StandardScoreDisplay {
  if (d.status === 'ranked' && finite(d.percentile) !== null) return 'ranked';
  if (d.status === 'early_read') return 'early_read';
  return 'value';
}

/** Whether the cell shows the outlier marker: ranked, z published, |z| at the threshold. */
export function showsOutlierMarker(d: StandardScoreData): boolean {
  return standardScoreDisplay(d) === 'ranked' && isStandardScoreOutlier(d.z, d.outlierAbsZ);
}

/** Why an early read is not ranked yet (convention 4.4). */
export function earlyReadReason(d: StandardScoreData): string {
  const sample = finite(d.sample);
  const min = finite(d.sampleMinimum);
  const unit = d.sampleUnit || 'sample';
  if (sample !== null && min !== null && sample < min) {
    return `Not ranked yet: this stat needs more ${unit} to be stable (${formatCount(sample)} of the ${formatCount(min)} minimum).`;
  }
  return 'Not ranked yet: this stat is not stable enough to rank (reliability between 0.5 and 0.7 in the study).';
}

function sampleLine(d: StandardScoreData): string | null {
  const sample = finite(d.sample);
  const min = finite(d.sampleMinimum);
  const unit = d.sampleUnit ? ` ${d.sampleUnit}` : '';
  if (sample === null) {
    return d.basis === 'projection' ? 'A projection from the model, so no sample minimum applies.' : null;
  }
  const minPart = min === null ? '' : `; minimum ${formatCount(min)} (from the reliability study)`;
  return `Sample: ${formatCount(sample)}${unit}${minPart}`;
}

/**
 * Tooltip lines, in order (convention 4.2): value and unit; percentile and peer group
 * with count and season; z with its type in words; sample and minimum; league line when
 * the position group is the headline; the outlier sentence. Early reads: value, reason,
 * sample. Value-only states: the value line alone.
 */
export function standardScoreLines(d: StandardScoreData): string[] {
  const projected = d.basis === 'projection';
  const unit = d.unit ? ` ${d.unit}` : '';
  const lines: string[] = [`${formatStatValue(d.value, d.digits)}${unit}${projected ? ' (projected)' : ''}`];
  const state = standardScoreDisplay(d);
  if (state === 'early_read') {
    lines.push(`Early read. ${earlyReadReason(d)}`);
    const s = sampleLine(d);
    if (s) lines.push(s);
    return lines;
  }
  if (state !== 'ranked') return lines;

  const peer = d.peerLabel || 'peers';
  const p = percentileWhole(d.percentile as number);
  const ctx = [finite(d.peerCount) !== null ? `${formatCount(d.peerCount as number)} qualified` : null, d.season || null]
    .filter(Boolean)
    .join(', ');
  let pLine = `${projected ? 'Projected: higher' : 'Higher'} than ${p}% of ${peer}${ctx ? ` (${ctx})` : ''}.`;
  if (d.lowerIsBetter) pLine += ` Lower is better for this stat, so the lowest percentiles are the good end.`;
  lines.push(pLine);

  const z = finite(d.z);
  if (z !== null) lines.push(`z = ${formatZ(z)} (${zTypeWords(d.zType)})`);

  const s = sampleLine(d);
  if (s) lines.push(s);

  const lp = finite(d.leaguePercentile);
  const lz = finite(d.leagueZ);
  if (lp !== null || lz !== null) {
    const parts = [lp !== null ? percentileOrdinal(lp) : null, lz !== null ? `z = ${formatZ(lz)}` : null].filter(Boolean);
    lines.push(`League: ${parts.join(', ')}`);
  }

  if (z !== null && isStandardScoreOutlier(z, d.outlierAbsZ)) {
    const t = finite(d.outlierAbsZ) ?? DEFAULT_OUTLIER_ABS_Z;
    lines.push(`${outlierLabel(z, peer)} (outlier means |z| ≥ ${t}).`);
  }
  return lines;
}

// ---------------------------------------------------------------------------
// Reading one stat from a data row

type Obj = Record<string, unknown>;
const isObj = (x: unknown): x is Obj => typeof x === 'object' && x !== null && !Array.isArray(x);
const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

function getPath(row: Obj, path: string): unknown {
  let cur: unknown = row;
  for (const part of path.split('.')) {
    if (!isObj(cur)) return undefined;
    cur = cur[part];
  }
  return cur;
}

/** A peer field in any of the three key styles; null when absent or not a number. */
function peerField(row: Obj, stat: string, nested: Obj | null, kind: 'percentile' | 'z', peer: StandardScorePeer): number | null {
  if (nested) return finite(nested[`${kind}_${peer}`]);
  const snake = `${stat}_${kind}_${peer}`;
  if (snake in row) return finite(row[snake]);
  return finite(row[`${stat}${cap(kind)}${cap(peer)}`]);
}

export interface ReadStandardScoreOptions {
  /** Dotted path to a nested `{ value, percentile_league, ... }` object, e.g. "ratings.ortg". */
  path?: string;
  /** Headline peer group. Default: 'position' when a position is given, else 'league'. */
  peer?: StandardScorePeer;
  /** Position group for the peer count, e.g. "G". */
  position?: string | null;
  peerLabel?: string | null;
  unit?: string | null;
  digits?: number;
  /** This row's sample in the block's sample unit (files keep it in their own key). */
  sample?: number | null;
}

/**
 * One stat's StandardScoreData from a row and its file's standard_scores block
 * (or the whole file object that carries it). `stat` is the block's stats key
 * (proj_pts, clutchTsPct, ortg). With no block entry, status is null: value only.
 */
export function readStandardScore(
  row: Obj,
  block: StandardScoresBlock | { standard_scores?: StandardScoresBlock } | null | undefined,
  stat: string,
  opts: ReadStandardScoreOptions = {},
): StandardScoreData {
  const b: StandardScoresBlock | null = isObj(block)
    ? (isObj((block as Obj).standard_scores) ? ((block as Obj).standard_scores as StandardScoresBlock) : (block as StandardScoresBlock))
    : null;
  const meta: StandardScoreStatMeta | null = b && isObj(b.stats) && isObj(b.stats[stat]) ? b.stats[stat] : null;
  const peer: StandardScorePeer = opts.peer ?? (opts.position ? 'position' : 'league');

  const at = opts.path ? getPath(row, opts.path) : row[stat];
  const nested = isObj(at) && 'value' in at ? at : null;
  const value = finite(nested ? nested.value : at);

  const peerCount = !meta
    ? null
    : peer === 'league'
      ? finite(meta.peer_groups?.league)
      : opts.position
        ? finite(meta.peer_groups?.position?.[opts.position])
        : null;

  return {
    value,
    unit: opts.unit ?? null,
    digits: opts.digits,
    percentile: peerField(row, stat, nested, 'percentile', peer),
    z: peerField(row, stat, nested, 'z', peer),
    zType: meta?.z_type ?? null,
    peerLabel: opts.peerLabel ?? null,
    peerCount,
    season: b?.season ?? null,
    sample: finite(opts.sample),
    sampleUnit: meta?.sample_unit ?? null,
    sampleMinimum: meta ? finite(meta.sample_minimum) : null,
    status: meta?.status ?? null,
    basis: meta?.basis ?? (meta ? 'observed' : null),
    lowerIsBetter: meta?.lower_is_better ?? false,
    outlierAbsZ: b ? finite(b.outlier_abs_z) : null,
    leaguePercentile: peer === 'position' ? peerField(row, stat, nested, 'percentile', 'league') : null,
    leagueZ: peer === 'position' ? peerField(row, stat, nested, 'z', 'league') : null,
  };
}

// ---------------------------------------------------------------------------
// Helpers every sport's lib/standardScoreDisplay.ts used to copy (moved here with the
// score-view switcher). The rest of that file stays per sport: its stat lists, peer
// labels, row types and methodology wording differ.

/** Sorts numbers with nulls (no figure) last in either order. */
export function compareNullsLast(a: number | null, b: number | null, order: 'asc' | 'desc'): number {
  if (a === null && b === null) return 0;
  if (a === null) return 1;
  if (b === null) return -1;
  return order === 'desc' ? b - a : a - b;
}

/** A card's status in the block; null when the block or its entry is missing (value only). */
export function leaderCardStatus(
  cardKey: string,
  block: StandardScoresBlock | null | undefined,
): StandardScoreStatus | null {
  return block?.stats?.[cardKey]?.status ?? null;
}

// ---------------------------------------------------------------------------
// Methodology table rows (front-office#383). One row per published stat; each sport
// decides which blocks to list, in what order and with what labels, and passes each
// stat here. Same wording on every sport.

/** One methodology table row. `S` is the sport's own source names. */
export interface StandardScoreMethodRow<S extends string = string> {
  key: string;
  label: string;
  source: S;
  status: StandardScoreStatus;
  statusText: string;
  zType: string;
  minimumText: string;
  splitHalf: string;
  leagueCount: number | null;
}

/** The status column's words. */
export const STANDARD_SCORE_STATUS_TEXT: Record<StandardScoreStatus, string> = {
  ranked: 'Ranked',
  early_read: 'Early read',
  hidden: 'Hidden: below 0.5 split-half agreement',
  pending_335: 'Pending: no reliability curve yet',
};

/**
 * One stat's methodology row. Projection stats have no sample, so they say "labelled
 * projected" and "No sample gate (projection)". A null minimum reads "Not set yet" for a
 * pending stat and "None reached" otherwise. `unitLabel` overrides the block's sample unit.
 */
export function standardScoreMethodRow<S extends string>(
  key: string,
  label: string,
  meta: StandardScoreStatMeta,
  source: S,
  unitLabel: string | null = null,
): StandardScoreMethodRow<S> {
  const projection = meta.basis === 'projection';
  const statusText = projection
    ? `${STANDARD_SCORE_STATUS_TEXT[meta.status]}, labelled projected`
    : STANDARD_SCORE_STATUS_TEXT[meta.status];
  const minimumText = projection
    ? 'No sample gate (projection)'
    : meta.sample_minimum === null
      ? meta.status === 'pending_335'
        ? 'Not set yet'
        : 'None reached'
      : `${meta.sample_minimum.toLocaleString('en-US')} ${unitLabel ?? meta.sample_unit.replace(/_/g, ' ')}`;
  return {
    key,
    label,
    source,
    status: meta.status,
    statusText,
    zType: zTypeWords(meta.z_type),
    minimumText,
    splitHalf: meta.split_half_agreement === null ? '—' : meta.split_half_agreement.toFixed(2),
    leagueCount: typeof meta.peer_groups?.league === 'number' ? meta.peer_groups.league : null,
  };
}
