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
  percentileHeaderLabel,
  type StandardScoreData,
  type StandardScoresBlock,
  standardScoreMethodRow,
  type StandardScoreMethodRow as SharedStandardScoreMethodRow,
} from '@/components/fo-shared/standardScores';
// Moved to the shared standardScores.ts with the score-view switcher; re-exported so callers keep this path.
export { compareNullsLast, leaderCardStatus } from '@/components/fo-shared/standardScores';
import type { ClutchReliabilityStudy } from '@/lib/leaderMethodologyTypes';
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
  return best ? { z: best.z, peerLabel: `players league-wide in ${best.label}` } : null;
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

/** What a last-N-games card knows about its own scores (from its window card in the file). */
export interface LeaderWindowScoreContext {
  games: number;
  /** Qualifiers per position group in the window (the window card's all.all.<G|F|C> view counts). */
  peerCount?: Partial<Record<'G' | 'F' | 'C', number>> | null;
  /** The window's z scale, when the file carries it; without it the tooltip leaves z out. */
  zType?: StandardScoreData['zType'];
}

/**
 * leaderScore for a row of a last-N-games card. The season block supplies only the status
 * (already the window's), unit and outlier threshold; everything that describes the
 * season is replaced or dropped: the label names the window, the peer count comes from
 * the window's own views (none if missing), no season minimum is paired with the window
 * sample, and the z scale is the window's or unknown.
 */
export function leaderWindowScore(
  row: LeaderRowWithScores,
  card: Pick<LeaderCard, 'key' | 'label' | 'format' | 'lower_is_better' | 'kind' | 'unit_label'>,
  block: StandardScoresBlock | null | undefined,
  ctx: LeaderWindowScoreContext,
): StandardScoreData {
  const d = leaderScore(row, card, block);
  const pos = row.position_group ?? null;
  const n = pos ? ctx.peerCount?.[pos] : undefined;
  return {
    ...d,
    season: `last ${ctx.games} games`,
    peerCount: typeof n === 'number' && Number.isFinite(n) ? n : null,
    sampleMinimum: null,
    zType: ctx.zType ?? null,
  };
}

/**
 * The tooltip's props for a window row. The shared tooltip always names a z scale, so
 * when the window's scale is not in the file the z (and the outlier sentence built on
 * it) and the league z are left out of the tooltip rather than shown on the season's
 * scale or with no scale at all.
 */
export function leaderWindowTooltipData(d: StandardScoreData): StandardScoreData {
  return d.zType ? d : { ...d, z: null, leagueZ: null };
}

/**
 * The qualifying line of a last-N-games card, from methods.windows (the same three
 * conditions as its qualifying_text: N+ games this season, the minutes and the recent
 * game); null when the file has no window rules.
 */
export function leaderWindowQualifying(
  games: number,
  rules: { min_minutes_per_game: number; active_days: number } | null | undefined,
): string | null {
  if (!rules) return null;
  const mpg = rules.min_minutes_per_game;
  const days = rules.active_days;
  if (typeof mpg !== 'number' || !Number.isFinite(mpg) || typeof days !== 'number' || !Number.isFinite(days)) return null;
  return `Qualifying: ${games}+ games, ${mpg.toLocaleString('en-US')}+ minutes a game over the last ${games} and a game in the last ${days} days`;
}

/** What the reliability rule allows a card to show (front-office#451). */
export type LeaderReliability = 'ranked' | 'early_read' | 'hidden';

/**
 * The RAPM cards' reliability state under the owner's rule; null for cards the rule is
 * not applied to here (box-score cards, which keep their own display). A RAPM card is
 * ranked only when both the card's own status and the standard_scores block say
 * "ranked"; any early_read makes it an early read; hidden, pending (no study figure) or
 * no status at all counts as below the bar.
 */
export function leaderCardReliability(
  card: Pick<LeaderCard, 'key' | 'kind' | 'reliability_status'>,
  block: StandardScoresBlock | null | undefined,
): LeaderReliability | null {
  const gated = card.kind === 'rapm' || (card.reliability_status ?? null) !== null;
  if (!gated) return null;
  const statuses = [card.reliability_status ?? null, block?.stats?.[card.key]?.status ?? null].filter(
    (s): s is NonNullable<typeof s> => s !== null,
  );
  if (!statuses.length) return 'hidden';
  if (statuses.every((s) => s === 'ranked')) return 'ranked';
  if (statuses.every((s) => s === 'ranked' || s === 'early_read')) return 'early_read';
  return 'hidden';
}

/** The rank a row may show: null on a card the reliability rule does not let rank. */
export function leaderDisplayRank(
  card: Pick<LeaderCard, 'key' | 'kind' | 'reliability_status'>,
  row: Pick<LeaderRow, 'rank'>,
  block: StandardScoresBlock | null | undefined,
): number | null {
  const rel = leaderCardReliability(card, block);
  if (rel !== null && rel !== 'ranked') return null;
  return typeof row.rank === 'number' ? row.rank : null;
}

// ---------------------------------------------------------------------------
// Methodology table

/** One methodology table row (built by the shared standardScoreMethodRow). */
export type StandardScoreMethodRow = SharedStandardScoreMethodRow<'leaders' | 'projections' | 'page'>;

const methodRow = standardScoreMethodRow;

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
  // Measured rim-share shift (front-office#336): on-floor minus off-floor share of opponent shots at the rim.
  { key: 'rimDeterrenceIndex', label: 'Rim shot share shift', unit: 'percentage points of opponent shots at the rim, on the floor minus off it', digits: 1 },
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

/** Status of a stat whose study is done but whose per-player sample counts are not in the published file yet. */
export const AWAITING_SAMPLES_TEXT = 'Pending: player sample counts not published yet';

/**
 * Methodology rows for one page's block, in the page's stat order (labels from the page).
 * A pending stat the study did settle shows the minimum it will use (the owner's, when
 * one is recorded) instead of "no reliability curve yet".
 */
export function pageStandardScoreMethodRows(
  stats: PageScoreStat[],
  block: StandardScoresBlock | null | undefined,
  study?: ClutchReliabilityStudy | null,
): StandardScoreMethodRow[] {
  if (!block?.stats) return [];
  return stats
    .filter((s) => s.key in block.stats)
    .map((s) => {
      const row = methodRow(s.key, s.label, block.stats[s.key], 'page', null);
      const curve = study?.stats[s.key];
      if (row.status !== 'pending_335' || !curve) return row;
      const decision = study?.owner_decisions.find((d) => d.key === s.key);
      const minimum = decision ? decision.minimum : (curve.ranked_minimum ?? curve.early_read_minimum);
      if (minimum === null) return row;
      return {
        ...row,
        statusText: AWAITING_SAMPLES_TEXT,
        minimumText: `${minimum.toLocaleString('en-US')} ${curve.unit_label}`,
      };
    });
}
