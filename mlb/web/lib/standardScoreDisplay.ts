/**
 * Players hub wiring for the ZS-1 percentile and z-score fields (front-office#385,
 * convention docs/zscore-convention.md sections 3 and 4; NBA counterpart front-office#383).
 *
 * The shared components (components/fo-shared: PercentileCell, StandardScoreTooltip,
 * OutlierMarker) take StandardScoreData props. This file maps the Players hub's own
 * rows onto those props:
 * - projection rows (projections_season_players.json + its sidecar block),
 * - leader card rows (player_leaders.json rows + its standard_scores block),
 * - the methodology table rows (both blocks, read at build time).
 *
 * Nothing here computes a percentile or a z-score: every figure is the published one.
 * The headline peer group is the player's leader-card position group (IF, OF, C/DH for
 * batters; SP, RP for pitchers); the league line comes second (convention 4.2 item 5).
 * Outlier = |z_position| >= the block's outlier_abs_z on the 2 dp z, ranked stats only.
 */
import {
  readStandardScore,
  showsOutlierMarker,
  zTypeWords,
  type StandardScoreData,
  type StandardScoresBlock,
  type StandardScoreStatMeta,
  type StandardScoreStatus,
} from '@/components/fo-shared/standardScores';
import type { PlayerProjection } from '@/lib/types';
import type { LeaderCard, LeaderRow, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

type Obj = Record<string, unknown>;

/** Plural peer nouns for the MLB leader-card position groups. */
export const POSITION_PEER_LABELS: Record<string, string> = {
  IF: 'infielders',
  OF: 'outfielders',
  C_DH: 'catchers and designated hitters',
  SP: 'starting pitchers',
  RP: 'relief pitchers',
};

/** Peer noun when a row has no position group (its position fields are then null). */
export const NO_POSITION_PEER_LABEL = 'players in the same position group';

export function positionPeerLabel(position: string | null | undefined): string {
  return (position && POSITION_PEER_LABELS[position]) || NO_POSITION_PEER_LABEL;
}

/** The groups named in a column header, per player type. */
export function positionGroupsText(type: 'Batter' | 'Pitcher'): string {
  return type === 'Batter'
    ? 'batters in the same position group (IF, OF or C/DH)'
    : 'pitchers in the same role (SP or RP)';
}

// ---------------------------------------------------------------------------
// Projections

export type ProjectionStatKey =
  | 'proj_woba'
  | 'proj_iso'
  | 'proj_obp'
  | 'proj_hr'
  | 'proj_bb'
  | 'proj_so'
  | 'proj_k_pct'
  | 'proj_bb_pct'
  | 'proj_xfip'
  | 'proj_era'
  | 'proj_rgs'
  | 'proj_pitcher_so'
  | 'proj_pitcher_bb'
  | 'proj_k_per_9'
  | 'proj_pitcher_k_pct'
  | 'proj_pitcher_bb_pct';

export interface ProjectionStat {
  key: ProjectionStatKey;
  type: 'Batter' | 'Pitcher';
  /** The table column the value is published in. */
  column: keyof PlayerProjection;
  label: string;
  unit: string;
  digits: number;
}

/** The ranked projection stats, in display order per player type. */
export const PROJECTION_STATS: ProjectionStat[] = [
  { key: 'proj_woba', type: 'Batter', column: 'stat1_pooled', label: 'wOBA', unit: 'projected wOBA (pooled)', digits: 3 },
  { key: 'proj_iso', type: 'Batter', column: 'stat2_pooled', label: 'ISO', unit: 'projected ISO (pooled)', digits: 3 },
  { key: 'proj_obp', type: 'Batter', column: 'stat3_val', label: 'OBP', unit: 'projected OBP', digits: 3 },
  { key: 'proj_hr', type: 'Batter', column: 'count1_val', label: 'HR', unit: 'projected home runs', digits: 0 },
  { key: 'proj_bb', type: 'Batter', column: 'count2_val', label: 'BB', unit: 'projected walks', digits: 0 },
  { key: 'proj_so', type: 'Batter', column: 'count3_val', label: 'SO', unit: 'projected strikeouts', digits: 0 },
  { key: 'proj_k_pct', type: 'Batter', column: 'k_pct_pooled', label: 'K%', unit: 'projected strikeout rate, percent', digits: 1 },
  { key: 'proj_bb_pct', type: 'Batter', column: 'bb_pct_pooled', label: 'BB%', unit: 'projected walk rate, percent', digits: 1 },
  { key: 'proj_xfip', type: 'Pitcher', column: 'stat1_pooled', label: 'xFIP', unit: 'projected xFIP (pooled)', digits: 2 },
  { key: 'proj_era', type: 'Pitcher', column: 'stat2_pooled', label: 'ERA', unit: 'projected ERA (Marcel)', digits: 2 },
  { key: 'proj_rgs', type: 'Pitcher', column: 'stat3_val', label: 'rGS', unit: 'rotation game score (starters)', digits: 1 },
  { key: 'proj_pitcher_so', type: 'Pitcher', column: 'count1_val', label: 'SO', unit: 'projected strikeouts', digits: 0 },
  { key: 'proj_pitcher_bb', type: 'Pitcher', column: 'count2_val', label: 'BB', unit: 'projected walks', digits: 0 },
  { key: 'proj_k_per_9', type: 'Pitcher', column: 'count3_val', label: 'K/9', unit: 'projected strikeouts per nine innings', digits: 1 },
  { key: 'proj_pitcher_k_pct', type: 'Pitcher', column: 'k_pct_pooled', label: 'K%', unit: 'projected strikeout rate, percent', digits: 1 },
  { key: 'proj_pitcher_bb_pct', type: 'Pitcher', column: 'bb_pct_pooled', label: 'BB%', unit: 'projected walk rate, percent', digits: 1 },
];

/** The projected stat a table column holds for a player type, if it is ranked. */
export function projectionStatFor(type: 'Batter' | 'Pitcher', column: keyof PlayerProjection): ProjectionStat | null {
  return PROJECTION_STATS.find((s) => s.type === type && s.column === column) ?? null;
}

/** The headline stat of each player type: the table's first pooled column. */
export function headlineProjectionStat(type: 'Batter' | 'Pitcher'): ProjectionStatKey {
  return type === 'Batter' ? 'proj_woba' : 'proj_xfip';
}

/** One projected stat's props: position headline, league line second. */
export function projectionScore(
  row: PlayerProjection,
  block: StandardScoresBlock | null | undefined,
  stat: ProjectionStatKey,
): StandardScoreData {
  const spec = PROJECTION_STATS.find((s) => s.key === stat);
  const position = row.position_group ?? null;
  return readStandardScore(row as unknown as Obj, block, stat, {
    peer: 'position',
    position,
    peerLabel: positionPeerLabel(position),
    unit: spec?.unit ?? null,
    digits: spec?.digits,
  });
}

/** Outlier under the per-position rule on the row's headline stat (wOBA / xFIP). */
export function isProjectionHeadlineOutlier(row: PlayerProjection, block: StandardScoresBlock | null | undefined): boolean {
  return showsOutlierMarker(projectionScore(row, block, headlineProjectionStat(row.player_type)));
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

export type LeaderRowWithScores = LeaderRow;

/** player_leaders.json with its top-level standard_scores block. */
export type PlayerLeadersWithScores = PlayerLeadersPayload;

/** A card's status in the block; null when the block or its entry is missing (value only). */
export function leaderCardStatus(
  cardKey: string,
  block: StandardScoresBlock | null | undefined,
): StandardScoreStatus | null {
  return block?.stats?.[cardKey]?.status ?? null;
}

const LEADER_DIGITS: Record<LeaderCard['format'], number> = { avg: 3, era: 2, ip: 1, pct: 1, int: 0 };

function leaderUnit(card: Pick<LeaderCard, 'label' | 'format'>, lowerIsBetter: boolean): string {
  let unit = card.format === 'pct' ? `percent (${card.label})` : card.label;
  if (lowerIsBetter) unit += ', lowest leads';
  return unit;
}

/**
 * One leader row's props for StandardScoreTooltip / OutlierMarker. The card's own value
 * text is not taken from here (it keeps formatLeaderValue); the tooltip's first line shows
 * the value on the card's scale (fractions as percent).
 */
export function leaderScore(
  row: LeaderRow,
  card: Pick<LeaderCard, 'key' | 'label' | 'format' | 'lower_is_better' | 'unit_label'>,
  block: StandardScoresBlock | null | undefined,
): StandardScoreData {
  const position = row.position_group ?? null;
  const lowerIsBetter = block?.stats?.[card.key]?.lower_is_better ?? card.lower_is_better;
  const data = readStandardScore({ [card.key]: row } as Obj, block, card.key, {
    peer: 'position',
    position,
    peerLabel: positionPeerLabel(position),
    unit: leaderUnit(card, lowerIsBetter),
    digits: LEADER_DIGITS[card.format],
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
  source: 'leaders' | 'projections';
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
      const spec = PROJECTION_STATS.find((s) => s.key === key);
      const label = spec ? `${spec.type === 'Batter' ? 'Batters' : 'Pitchers'}: ${spec.unit}` : key;
      rows.push(methodRow(key, label, meta, 'projections', null));
    }
  }
  return rows;
}
