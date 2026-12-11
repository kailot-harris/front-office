/**
 * NFL Players hub wiring for the ZS-1 percentile and z-score fields (front-office#386,
 * convention docs/zscore-convention.md sections 3 and 4; ported from NBA_analytics#475).
 *
 * The shared components (components/fo-shared: PercentileCell, StandardScoreTooltip,
 * OutlierMarker) take StandardScoreData props. This file maps the Players hub's own rows
 * onto those props:
 * - leader card rows (player_leaders.json rows + its standard_scores block),
 * - quarterback table rows (player_qb_profiles.json + its sidecar block),
 * - the methodology table rows (every published block, read at build time).
 *
 * Nothing here computes a percentile or a z-score: every figure is the published one.
 * The headline peer group is the player's position group (QB, RB, WR, TE; DL, LB, DB);
 * the league line comes second (convention 4.2 item 5). Outlier = |z_position| >= the
 * block's outlier_abs_z on the 2 dp z, ranked stats only (never early read, hidden or
 * null).
 */
import {
  readStandardScore,
  zTypeWords,
  type StandardScoreData,
  type StandardScoresBlock,
  type StandardScoreStatMeta,
  type StandardScoreStatus,
} from '@/components/fo-shared/standardScores';
import type { QbProfile } from '@/lib/types';
import type { LeaderCard, LeaderFormat, LeaderRow, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

type Obj = Record<string, unknown>;

/** Plural peer nouns for the NFL position groups (owner decision 6). */
export const POSITION_PEER_LABELS: Record<string, string> = {
  QB: 'quarterbacks',
  RB: 'running backs',
  WR: 'wide receivers',
  TE: 'tight ends',
  DL: 'defensive linemen',
  LB: 'linebackers',
  DB: 'defensive backs',
};

/** Peer noun when a row has no position group (its position fields are then null). */
export const NO_POSITION_PEER_LABEL = 'players in the same position group';

export function positionPeerLabel(position: string | null | undefined): string {
  return (position && POSITION_PEER_LABELS[position]) || NO_POSITION_PEER_LABEL;
}

// ---------------------------------------------------------------------------
// Leader cards

/** The ZS-1 fields each player_leaders.json row carries (front-office#386). */
export interface LeaderRowScores {
  /** The card's key, repeated on the row so the deploy gate can find the stat. */
  key?: string;
  /** QB, RB, WR, TE, DL, LB or DB; absent for positions with no group (OL, K, P). */
  position_group?: string | null;
  percentile_league?: number | null;
  z_league?: number | null;
  percentile_position?: number | null;
  z_position?: number | null;
}

export type LeaderRowWithScores = LeaderRow & LeaderRowScores;

/** One published position group and the roster positions it holds. */
export interface PositionGroupMapping {
  group: string;
  positions: string[];
}

/** player_leaders.json with its top-level standard_scores block and published mapping. */
export type PlayerLeadersWithScores = PlayerLeadersPayload & {
  standard_scores?: StandardScoresBlock | null;
  methods: PlayerLeadersPayload['methods'] & {
    percentiles_and_z_scores?: string;
    position_groups?: { groups: string[]; mapping: PositionGroupMapping[]; text: string };
  };
};

/** A card's status in the block; null when the block or its entry is missing (value only). */
export function leaderCardStatus(
  cardKey: string,
  block: StandardScoresBlock | null | undefined,
): StandardScoreStatus | null {
  return block?.stats?.[cardKey]?.status ?? null;
}

/** Decimals for a card's value in the tooltip, matching formatLeaderValue. */
function leaderDigits(format: LeaderFormat): number {
  switch (format) {
    case 'epa_play':
    case 'yards_play':
      return 2;
    case 'count':
      return 0;
    default:
      return 1;
  }
}

function leaderUnit(card: Pick<LeaderCard, 'label' | 'format'>, lowerIsBetter: boolean): string {
  const label = card.label.toLowerCase();
  let unit = card.format === 'pct' ? `percent (${label})` : label;
  if (lowerIsBetter) unit += ', lowest leads';
  return unit;
}

/**
 * One leader row's props for StandardScoreTooltip / OutlierMarker. The card's own value
 * text is not taken from here (it keeps formatLeaderValue); the tooltip's first line shows
 * the value on the card's scale (shares as percent).
 */
export function leaderScore(
  row: LeaderRowWithScores,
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
    digits: leaderDigits(card.format),
    sample: row.sample,
  });
  const value = data.value === null ? null : card.format === 'pct' ? data.value * 100 : data.value;
  return { ...data, value, sampleUnit: card.unit_label, lowerIsBetter };
}

// ---------------------------------------------------------------------------
// Quarterback table (player_qb_profiles.json + player_qb_profiles.standard_scores.json)

export type QbScoreStat = 'off_epa_roll' | 'off_cpoe_roll';

const QB_STATS: Record<QbScoreStat, { unit: string; digits: number }> = {
  off_epa_roll: { unit: 'EPA per play (rolling)', digits: 3 },
  off_cpoe_roll: { unit: 'percentage points of completion over expected (rolling)', digits: 1 },
};

/** One QB table figure's props; every row is a quarterback. */
export function qbScore(row: QbProfile, block: StandardScoresBlock | null | undefined, stat: QbScoreStat): StandardScoreData {
  return readStandardScore(row as unknown as Obj, block, stat, {
    peer: 'position',
    position: 'QB',
    peerLabel: positionPeerLabel('QB'),
    unit: QB_STATS[stat].unit,
    digits: QB_STATS[stat].digits,
    sample: row.attempts_2026 ?? null,
  });
}

// ---------------------------------------------------------------------------
// Methodology table

export interface StandardScoreMethodRow {
  key: string;
  label: string;
  source: string;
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
  hidden: 'Hidden: below 0.5 split-half agreement',
  pending_335: 'Pending: no reliability curve yet',
};

/** Readable labels for the stats outside the leader cards. */
export const STAT_LABELS: Record<string, string> = {
  off_epa_roll: 'QB table: EPA per play (rolling)',
  off_cpoe_roll: 'QB table: CPOE (rolling)',
  clutchEpa: 'Clutch: EPA per play in clutch situations',
  baselineEpa: 'Clutch: EPA per play outside clutch situations',
  clutchEpaDelta: 'Clutch: EPA change in clutch situations',
  clutchSuccessRate: 'Clutch: success rate in clutch situations',
  baselineSuccessRate: 'Clutch: success rate outside clutch situations',
  clutchCpoe: 'Clutch: CPOE in clutch situations',
  turnoverFragility: 'Clutch: turnover fragility (lower is better)',
  fourthDownConversionRate: 'Clutch: fourth-down conversion rate',
  comp_pct: 'Passing: completion %',
  avg_cpoe: 'Passing: CPOE',
  avg_epa: 'Passing: EPA per attempt',
  epaPerPlay: 'Player DNA: EPA per play',
};

function methodRow(key: string, label: string, meta: StandardScoreStatMeta, source: string, unitLabel: string | null): StandardScoreMethodRow {
  const minimumText =
    meta.sample_minimum === null
      ? meta.status === 'pending_335'
        ? 'Not set yet'
        : 'None reached'
      : `${meta.sample_minimum.toLocaleString('en-US')} ${unitLabel ?? meta.sample_unit.replace(/_/g, ' ')}`;
  return {
    key,
    label,
    source,
    status: meta.status,
    statusText: STATUS_TEXT[meta.status],
    zType: zTypeWords(meta.z_type),
    minimumText,
    splitHalf: meta.split_half_agreement === null ? '—' : meta.split_half_agreement.toFixed(2),
    leagueCount: typeof meta.peer_groups?.league === 'number' ? meta.peer_groups.league : null,
  };
}

/**
 * Every stat in the published blocks: leader cards first (in card order, labelled by
 * card), then each other file's stats in block order. Labels for keys with no card fall
 * back to STAT_LABELS, then the key.
 */
export function standardScoreMethodRows(
  leaders: { cards: Pick<LeaderCard, 'key' | 'label' | 'unit_label'>[]; block: StandardScoresBlock | null } | null,
  others: { source: string; block: StandardScoresBlock | null }[] = [],
): StandardScoreMethodRow[] {
  const rows: StandardScoreMethodRow[] = [];
  if (leaders?.block?.stats) {
    const stats = leaders.block.stats;
    const cards = new Map(leaders.cards.map((c) => [c.key, c]));
    const ordered = [
      ...leaders.cards.map((c) => c.key).filter((k) => k in stats),
      ...Object.keys(stats).filter((k) => !cards.has(k)),
    ];
    for (const key of ordered) {
      const card = cards.get(key);
      rows.push(methodRow(key, card ? `Leaders: ${card.label}` : key, stats[key], 'player_leaders.json', card?.unit_label ?? null));
    }
  }
  for (const o of others) {
    if (!o.block?.stats) continue;
    for (const [key, meta] of Object.entries(o.block.stats)) {
      rows.push(methodRow(key, STAT_LABELS[key] ?? key, meta, o.source, null));
    }
  }
  return rows;
}
