/**
 * Players hub wiring for the ZS-1 percentile and z-score fields (front-office#383,
 * convention docs/zscore-convention.md sections 3 and 4).
 *
 * The shared components (components/fo-shared: PercentileCell, StandardScoreTooltip,
 * OutlierMarker) take StandardScoreData props. This file maps the Players hub's own
 * rows onto those props:
 * - projection rows (projections_season_players.json + its sidecar block),
 * - leader card rows (player_leaders.json rows + its standard_scores block),
 * - the methodology table rows (both blocks, read at build time).
 *
 * Nothing here computes a percentile or a z-score: every figure is the published one.
 * The headline peer group is the player's position (G, F, C); the league line comes second
 * (convention 4.2 item 5). Outlier = |z_position| >= the block's outlier_abs_z on the
 * 2 dp z, ranked stats only (never early read, hidden or null).
 */
import {
  isStandardScoreOutlier,
  readStandardScore,
  showsOutlierMarker,
  zTypeWords,
  percentileHeaderLabel,
  type StandardScoreData,
  type StandardScoresBlock,
  type StandardScoreStatMeta,
  type StandardScoreStatus,
} from '@/components/fo-shared/standardScores';
import type { PlayerProjection } from '@/lib/types';
import type { LeaderCard, LeaderRow, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

type Obj = Record<string, unknown>;

/** Plural peer nouns for the NBA position groups. */
export const POSITION_PEER_LABELS: Record<string, string> = { G: 'guards', F: 'forwards', C: 'centers' };

/** Peer noun when a row has no position group (its position fields are then null). */
export const NO_POSITION_PEER_LABEL = 'players at the same position';

export function positionPeerLabel(position: string | null | undefined): string {
  return (position && POSITION_PEER_LABELS[position]) || NO_POSITION_PEER_LABEL;
}

/** Column-header label for a position-group percentile column ("Projected percentile among ..."). */
export function positionHeaderLabel(season?: string | null, basis?: 'observed' | 'projection' | null): string {
  return percentileHeaderLabel('players at the same position (G, F or C)', season, basis);
}

// ---------------------------------------------------------------------------
// Projections

export type ProjectionStatKey = 'proj_pts' | 'proj_reb' | 'proj_ast' | 'proj_pra';

/** The four ranked projection stats, in display order, with the unit used in the tooltip. */
export const PROJECTION_STATS: { key: ProjectionStatKey; label: string; unit: string }[] = [
  { key: 'proj_pts', label: 'PTS', unit: 'points per game' },
  { key: 'proj_reb', label: 'REB', unit: 'rebounds per game' },
  { key: 'proj_ast', label: 'AST', unit: 'assists per game' },
  { key: 'proj_pra', label: 'PRA', unit: 'points + rebounds + assists per game' },
];

/** One projected stat's props: position headline, league line second, 1 dp like the table. */
export function projectionScore(
  row: PlayerProjection,
  block: StandardScoresBlock | null | undefined,
  stat: ProjectionStatKey,
): StandardScoreData {
  const unit = PROJECTION_STATS.find((s) => s.key === stat)?.unit ?? null;
  return readStandardScore(row as unknown as Obj, block, stat, {
    peer: 'position',
    position: row.position ?? null,
    peerLabel: positionPeerLabel(row.position),
    unit,
    digits: 1,
  });
}

/** Projected PRA outlier under the per-position rule (ranked, |round(z, 2)| >= threshold). */
export function isProjectionPraOutlier(row: PlayerProjection, block: StandardScoresBlock | null | undefined): boolean {
  return showsOutlierMarker(projectionScore(row, block, 'proj_pra'));
}

/**
 * Raw view's outlier rule (owner, 2026-12-10): today's set, the published `is_outlier`
 * from season_simulator.R (league-wide z on projected points, rebounds, assists or their
 * sum, |z| >= 2; the sum since front-office#422). Returns the marker props for the
 * separate stat with the largest |z|; the PRA sum only when none of the three reaches 2,
 * so a player flagged on one stat keeps that stat's label. Null when the row is not an
 * outlier. Percentile and z-score views use isProjectionPraOutlier.
 */
const RAW_OUTLIER_STATS = [
  { key: 'pts_zscore', label: 'projected points' },
  { key: 'reb_zscore', label: 'projected rebounds' },
  { key: 'ast_zscore', label: 'projected assists' },
] as const;
const RAW_OUTLIER_SUM = { key: 'pra_zscore', label: 'projected points + rebounds + assists' } as const;

export function rawOutlierMarker(row: PlayerProjection): { z: number; peerLabel: string } | null {
  if (!row.is_outlier) return null;
  let best: { z: number; label: string } | null = null;
  for (const s of RAW_OUTLIER_STATS) {
    const z = row[s.key];
    if (typeof z !== 'number' || !Number.isFinite(z)) continue;
    if (!best || Math.abs(z) > Math.abs(best.z)) best = { z, label: s.label };
  }
  const sum = row[RAW_OUTLIER_SUM.key];
  if ((!best || !isStandardScoreOutlier(best.z)) && typeof sum === 'number' && Number.isFinite(sum)) {
    best = { z: sum, label: RAW_OUTLIER_SUM.label };
  }
  return best ? { z: best.z, peerLabel: `players in ${best.label}` } : null;
}

/** Sort value for the PRA percentile column; null sorts last in both directions. */
export function praPercentileSortValue(row: PlayerProjection): number | null {
  const v = row.proj_pra_percentile_position;
  return typeof v === 'number' && Number.isFinite(v) ? v : null;
}

/** Sort value for the PRA z column (position z, 2 dp); null sorts last in both directions. */
export function praZSortValue(row: PlayerProjection): number | null {
  const v = row.proj_pra_z_position;
  return typeof v === 'number' && Number.isFinite(v) ? v : null;
}

/**
 * Sort value of the Players table's PRA column in each score view: the old league PRA
 * z-score in the raw view (as before the switcher), the position percentile in the
 * percentile view, the position z in the z view.
 */
export function praScoreSortValue(row: PlayerProjection, view: 'raw' | 'percentile' | 'z'): number | null {
  if (view === 'percentile') return praPercentileSortValue(row);
  if (view === 'z') return praZSortValue(row);
  return typeof row.pra_zscore === 'number' && Number.isFinite(row.pra_zscore) ? row.pra_zscore : null;
}

/** Compare two nullable numbers; nulls always last, whatever the order. */
export function compareNullsLast(a: number | null, b: number | null, order: 'asc' | 'desc'): number {
  if (a === null && b === null) return 0;
  if (a === null) return 1;
  if (b === null) return -1;
  return order === 'desc' ? b - a : a - b;
}

// ---------------------------------------------------------------------------
// Leader cards

/** The ZS-1 fields each player_leaders.json row carries (front-office#383). */
export interface LeaderRowScores {
  percentile_league?: number | null;
  z_league?: number | null;
  percentile_position?: number | null;
  z_position?: number | null;
}

export type LeaderRowWithScores = LeaderRow & LeaderRowScores;

/** player_leaders.json with its top-level standard_scores block. */
export type PlayerLeadersWithScores = PlayerLeadersPayload & { standard_scores?: StandardScoresBlock | null };

/** A card's status in the block; null when the block or its entry is missing (value only). */
export function leaderCardStatus(
  cardKey: string,
  block: StandardScoresBlock | null | undefined,
): StandardScoreStatus | null {
  return block?.stats?.[cardKey]?.status ?? null;
}

function leaderUnit(card: Pick<LeaderCard, 'label' | 'format'>, lowerIsBetter: boolean): string {
  const label = card.label.toLowerCase();
  let unit: string;
  switch (card.format) {
    case 'pct':
    case 'rate':
      unit = `percent (${label})`;
      break;
    case 'rapm':
      unit = `points per 100 possessions (${card.label})`;
      break;
    default:
      unit = label;
  }
  if (lowerIsBetter) unit += card.format === 'per_game' ? ', fewest leads' : ', lowest leads';
  return unit;
}

/**
 * One leader row's props for StandardScoreTooltip / OutlierMarker. The card's own value
 * text is not taken from here (it keeps formatLeaderValue); the tooltip's first line shows
 * the value on the card's scale (fractions as percent, 1 dp; RAPM 2 dp).
 */
export function leaderScore(
  row: LeaderRowWithScores,
  card: Pick<LeaderCard, 'key' | 'label' | 'format' | 'lower_is_better' | 'kind' | 'unit_label'>,
  block: StandardScoresBlock | null | undefined,
): StandardScoreData {
  const position = row.position_group ?? null;
  // The block's flag decides the wording; the card's flag is the fallback.
  const lowerIsBetter = block?.stats?.[card.key]?.lower_is_better ?? card.lower_is_better;
  const data = readStandardScore({ [card.key]: row } as Obj, block, card.key, {
    peer: 'position',
    position,
    peerLabel: positionPeerLabel(position),
    unit: leaderUnit(card, lowerIsBetter),
    digits: card.format === 'rapm' ? 2 : 1,
    sample: row.sample,
  });
  const value = data.value === null ? null : card.format === 'pct' ? data.value * 100 : data.value;
  return { ...data, value, sampleUnit: card.unit_label, lowerIsBetter };
}

// ---------------------------------------------------------------------------
// Methodology table

export interface StandardScoreMethodRow {
  key: string;
  label: string;
  source: 'leaders' | 'projections' | 'page';
  status: StandardScoreStatus;
  statusText: string;
  zType: string;
  minimumText: string;
  splitHalf: string;
  leagueCount: number | null;
}

const STATUS_TEXT: Record<StandardScoreStatus, string> = {
  ranked: 'Ranked',
  early_read: 'Early read',
  hidden: 'Hidden',
  pending_335: 'Pending',
};

function prettyUnit(unit: string): string {
  return unit.replace(/_/g, ' ');
}

function methodRow(
  key: string,
  label: string,
  meta: StandardScoreStatMeta,
  source: StandardScoreMethodRow['source'],
  unitLabel: string | null,
): StandardScoreMethodRow {
  const projection = meta.basis === 'projection';
  const statusText = projection
    ? `${STATUS_TEXT[meta.status]}, labelled projected`
    : meta.status === 'hidden'
      ? 'Hidden: below 0.5 split-half agreement'
      : STATUS_TEXT[meta.status];
  const minimumText = projection
    ? 'No sample gate (projection)'
    : meta.sample_minimum === null
      ? 'None reached'
      : `${meta.sample_minimum.toLocaleString('en-US')} ${unitLabel ?? prettyUnit(meta.sample_unit)}`;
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

/**
 * Every stat in the two published blocks, leader cards first (in card order, labelled by
 * card), then the projections. Labels for keys with no card fall back to the key.
 */
export function standardScoreMethodRows(
  leaders: { cards: Pick<LeaderCard, 'key' | 'label' | 'unit_label'>[]; block: StandardScoresBlock | null } | null,
  projections: StandardScoresBlock | null,
): StandardScoreMethodRow[] {
  const rows: StandardScoreMethodRow[] = [];
  if (leaders?.block?.stats) {
    const cards = new Map(leaders.cards.map((c) => [c.key, c]));
    const ordered = [
      ...leaders.cards.map((c) => c.key).filter((k) => k in leaders.block!.stats),
      ...Object.keys(leaders.block.stats).filter((k) => !cards.has(k)),
    ];
    for (const key of ordered) {
      const card = cards.get(key);
      rows.push(methodRow(key, card?.label ?? key, leaders.block.stats[key], 'leaders', card?.unit_label ?? null));
    }
  }
  if (projections?.stats) {
    for (const [key, meta] of Object.entries(projections.stats)) {
      const label = PROJECTION_STATS.find((s) => s.key === key);
      rows.push(methodRow(key, label ? `Projected ${label.unit}` : key, meta, 'projections', null));
    }
  }
  return rows;
}

// ---------------------------------------------------------------------------
// Clutch and Defense pages (front-office#383, Clutch and Defense rows N-068 to N-082)

/** One page stat: block key, short label for lists and notes, tooltip unit, decimals. */
export interface PageScoreStat {
  key: string;
  label: string;
  unit: string;
  digits: number;
  /** Dotted path to a nested `{ est }` value (the c-dWPA lenses); default: the key itself. */
  path?: string;
}

/** Defense page stats, in the page's own order (defensive_metrics.json). */
export const DEFENSE_SCORE_STATS: PageScoreStat[] = [
  { key: 'versatilityScore', label: 'Switch entropy (Hv)', unit: 'switch entropy, 0 to 100', digits: 1 },
  { key: 'rimDfgDelta', label: 'Rim FG% allowed vs expected', unit: 'percentage points of rim FG% allowed vs expected', digits: 1 },
  { key: 'rimDeterrenceIndex', label: 'Rim deterrence index', unit: 'rim deterrence index', digits: 1 },
  { key: 'poaNavigation', label: 'Screen navigation', unit: 'screen navigation, 0 to 100', digits: 1 },
  { key: 'dRapm', label: 'D-RAPM', unit: 'points per 100 possessions (D-RAPM)', digits: 2 },
];

/** Clutch page stats, in the page's own order (clutch_leverage_metrics.json). */
export const CLUTCH_SCORE_STATS: PageScoreStat[] = [
  { key: 'usciScore', label: 'USCI', unit: 'unassisted shot creation index (0 to 150)', digits: 1 },
  { key: 'clutchTsPct', label: 'Clutch TS%', unit: 'percent (clutch true shooting)', digits: 1 },
  { key: 'tsDelta', label: 'TS% change vs baseline', unit: 'percentage points of true shooting vs the player’s baseline', digits: 1 },
  { key: 'clutchUsgPct', label: 'Clutch usage', unit: 'percent (clutch usage)', digits: 1 },
  { key: 'unassistedFgmPct', label: 'Unassisted FGM%', unit: 'percent of clutch makes unassisted', digits: 1 },
  { key: 'clutchPpp', label: 'Clutch points per possession', unit: 'points per clutch possession', digits: 2 },
  { key: 'tovFragility', label: 'Turnover fragility', unit: 'percentage points of turnover rate under pressure', digits: 1 },
  { key: 'cDwpa', label: 'c-dWPA', unit: 'percent win probability added on defense in the clutch', digits: 2 },
];

/** One Defense or Clutch row's props for a stat: position headline, league line second. */
export function pageStatScore(
  row: object,
  block: StandardScoresBlock | null | undefined,
  stat: PageScoreStat,
  position: string | null | undefined,
): StandardScoreData {
  return readStandardScore(row as Obj, block, stat.key, {
    peer: 'position',
    position: position ?? null,
    peerLabel: positionPeerLabel(position),
    unit: stat.unit,
    digits: stat.digits,
    path: stat.path,
  });
}

/** The page stat for a block key; null when the page does not list it. */
export function findPageStat(stats: PageScoreStat[], key: string): PageScoreStat | null {
  return stats.find((s) => s.key === key) ?? null;
}

/**
 * The page's stats grouped by status, for the note under the switcher. A stat with no
 * block entry counts as not ranked yet (value only, like pending).
 */
export function pageStatusGroups(
  stats: PageScoreStat[],
  block: StandardScoresBlock | null | undefined,
): { ranked: PageScoreStat[]; earlyRead: PageScoreStat[]; hidden: PageScoreStat[]; pending: PageScoreStat[] } {
  const out = { ranked: [] as PageScoreStat[], earlyRead: [] as PageScoreStat[], hidden: [] as PageScoreStat[], pending: [] as PageScoreStat[] };
  for (const s of stats) {
    const status = block?.stats?.[s.key]?.status ?? null;
    if (status === 'ranked') out.ranked.push(s);
    else if (status === 'early_read') out.earlyRead.push(s);
    else if (status === 'hidden') out.hidden.push(s);
    else out.pending.push(s);
  }
  return out;
}

/** Methodology rows for one page's block, in the page's stat order (labels from the page). */
export function pageStandardScoreMethodRows(
  stats: PageScoreStat[],
  block: StandardScoresBlock | null | undefined,
): StandardScoreMethodRow[] {
  if (!block?.stats) return [];
  return stats
    .filter((s) => s.key in block.stats)
    .map((s) => methodRow(s.key, s.label, block.stats[s.key], 'page', null));
}
