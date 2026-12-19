'use client';

/**
 * Data for the shared player detail panel (front-office#285, spec decision 9).
 *
 * Everything here comes from files the site already publishes; nothing is computed
 * that the pages do not already show. One id scheme throughout: the nflverse GSIS id
 * (see playerIds.ts for which field carries it in each payload).
 *
 * A section is null when the player has no row in its payload, or when every field the
 * section would show is null; the panel leaves null sections out. NFL publishes no
 * per-player projection file and no defensive player page, so there is no projection
 * or Defense section.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import type { ClutchProfile, PassingCatalogEntry, PlayerDnaDataset, PlayerDnaProfile, QbProfile } from '@/lib/types';
import type { LeaderCard, LeaderFormat, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { isClutchQualified } from '@/components/playerDetail/clutchFormat';
import { qbIdIndex, qbKey } from '@/components/playerDetail/playerIds';
import type { RushIndex, RushIndexEntry } from '@/lib/rusherLanes';
import type { CoverageIndex, CoverageIndexEntry } from '@/lib/coverageDefenders';
import type { StandardScoreData } from '@/components/fo-shared/standardScores';
import { leaderScore, type LeaderRowWithScores, type PlayerLeadersWithScores } from '@/lib/standardScoreDisplay';

/** The published files the panel reads, relative to /data/. */
export const PLAYER_PAYLOADS = {
  dna: 'player_dna_profiles.json',
  clutch: 'clutch_leverage_metrics.json',
  qbProfiles: 'player_qb_profiles.json',
  passing: 'passing_index.json',
  leaders: 'player_leaders.json',
  seasonLines: 'live_season_lines.json',
  qbRosters: 'live_qb_rosters.json',
  /** Run direction index (front-office#340); the lane chart loads rushing/<id>.json itself. */
  rushing: 'rushing/rushing_index.json',
  /** Coverage defenders index (front-office#341); the section loads coverage/<id>.json itself. */
  coverage: 'coverage/coverage_index.json',
} as const;

/** live_season_lines.json: a columnar `players` block (one array per column). */
export interface SeasonLinesPayload {
  season?: number;
  through_week?: number | null;
  through_date?: string | null;
  players: Record<string, unknown[]>;
}

/** live_qb_rosters.json: QBs on file per team (identity only). */
export interface QbRostersPayload {
  teams: Record<string, { starter?: string | null; qbs: { gsis_id: string; name: string }[] }>;
}

/** The raw payloads; any of them may be missing (failed fetch), which drops its section. */
export interface PlayerPayloads {
  dna: PlayerDnaDataset | null;
  clutch: ClutchProfile[] | null;
  qbProfiles: QbProfile[] | null;
  passing: PassingCatalogEntry[] | null;
  leaders: PlayerLeadersPayload | null;
  seasonLines: SeasonLinesPayload | null;
  qbRosters: QbRostersPayload | null;
  /** Optional so callers that predate front-office#340 need not pass it. */
  rushing?: RushIndex | null;
  /** Optional so callers that predate front-office#341 need not pass it. */
  coverage?: CoverageIndex | null;
}

/** One player's row of live_season_lines.json. */
export interface SeasonLineRow {
  games: number;
  completions: number | null;
  passAttempts: number | null;
  passingYards: number | null;
  passingTds: number | null;
  interceptions: number | null;
  carries: number | null;
  rushingYards: number | null;
  rushingTds: number | null;
  targets: number | null;
  receptions: number | null;
  receivingYards: number | null;
  receivingTds: number | null;
}

export interface PlayerLeaderEntry {
  key: string;
  label: string;
  rank: number;
  value: number;
  format: LeaderFormat;
  lowerIsBetter: boolean;
  throughDate: string | null;
  /** The card's published `source` (credited under the list). */
  source: string;
  /** The row's published percentile and z-score props (front-office#386). */
  score?: StandardScoreData;
}

export interface PlayerDetail {
  id: string;
  name: string;
  team: string | null;
  position: string | null;
  headshotUrl: string | null;
  jerseyNumber: number | null;
  /** Rating: player_qb_profiles.json (QB efficiency) and the play style overall rating. */
  rating: { dnaOverall: number | null; qb: QbProfile | null } | null;
  /** Season box totals: live_season_lines.json. */
  season: { line: SeasonLineRow; season: number | null; throughWeek: number | null } | null;
  /** Play style: player_dna_profiles.json. */
  dna: { profile: PlayerDnaProfile; season: number; throughWeek: number } | null;
  /** Clutch: clutch_leverage_metrics.json. */
  clutch: ClutchProfile | null;
  /** Passing efficiency: passing_index.json. */
  passing: PassingCatalogEntry | null;
  /** League-leader top 10s the player is in: player_leaders.json. */
  leaders: PlayerLeaderEntry[] | null;
  /** Run direction by lane: rushing/rushing_index.json (front-office#340). */
  rushing?: { entry: RushIndexEntry; season: number; throughWeek: number } | null;
  /** Coverage defender figures, corners and safeties only: coverage/coverage_index.json (front-office#341). */
  coverage?: { entry: CoverageIndexEntry; season: number; throughWeek: number } | null;
}

const allNull = (values: unknown[]) => values.every((v) => v === null || v === undefined);

/** True when a play style profile has nothing to show. */
export function dnaIsEmpty(p: PlayerDnaProfile): boolean {
  return (
    p.archetype === null &&
    p.overallRating === null &&
    p.peerComps.length === 0 &&
    allNull(p.radarAxes.map((a) => a.value)) &&
    (p.statsSummary?.games ?? 0) === 0
  );
}

/** True when a clutch row has no clutch sample at all (no attempts, every rate null). */
export function clutchIsEmpty(p: ClutchProfile): boolean {
  return (
    !isClutchQualified(p) &&
    (p.clutchAttempts ?? 0) === 0 &&
    allNull([p.clutchEpa, p.baselineEpa, p.clutchEpaDelta, p.clutchSuccessRate, p.clutchCpoe, p.turnoverFragility])
  );
}

/** True when a QB profile has neither efficiency figure nor any biographical field. */
export function qbProfileIsEmpty(q: QbProfile): boolean {
  return q.off_epa_roll === null && q.off_cpoe_roll === null && !q.college && q.jersey_number === null;
}

const numOrNull = (v: unknown): number | null => {
  if (v === null || v === undefined || v === '') return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};

/** Finds a player's row in the columnar season lines by GSIS id. */
export function seasonLineFor(payload: SeasonLinesPayload, id: string): { line: SeasonLineRow; name: string; team: string; position: string } | null {
  const cols = payload.players;
  const ids = cols?.gsis_id;
  if (!Array.isArray(ids)) return null;
  const i = ids.findIndex((v) => String(v) === id);
  if (i < 0) return null;
  const n = (k: string) => (Array.isArray(cols[k]) ? numOrNull(cols[k][i]) : null);
  const s = (k: string) => (Array.isArray(cols[k]) ? String(cols[k][i] ?? '') : '');
  return {
    name: s('name'),
    team: s('team'),
    position: s('position'),
    line: {
      games: n('games') ?? 0,
      completions: n('completions'),
      passAttempts: n('pass_attempts'),
      passingYards: n('passing_yards'),
      passingTds: n('passing_tds'),
      interceptions: n('interceptions'),
      carries: n('carries'),
      rushingYards: n('rushing_yards'),
      rushingTds: n('rushing_tds'),
      targets: n('targets'),
      receptions: n('receptions'),
      receivingYards: n('receiving_yards'),
      receivingTds: n('receiving_tds'),
    },
  };
}

/** True when a season line has no games and no counting stat. */
export function seasonLineIsEmpty(line: SeasonLineRow): boolean {
  const { games, ...rest } = line;
  return games === 0 && Object.values(rest).every((v) => v === null || v === 0);
}

/** The player's places in the published league-leader top 10s, in the payload's card order. */
export function leaderEntries(payload: PlayerLeadersPayload, id: string): PlayerLeaderEntry[] {
  const out: PlayerLeaderEntry[] = [];
  for (const card of payload.cards as LeaderCard[]) {
    const row = card.leaders.find((r) => r.player_id === id);
    if (!row) continue;
    out.push({
      key: card.key,
      label: card.label,
      rank: row.rank,
      value: row.value,
      format: card.format,
      lowerIsBetter: card.lower_is_better,
      throughDate: card.through_date,
      source: card.source,
      score: leaderScore(row as LeaderRowWithScores, card, (payload as PlayerLeadersWithScores).standard_scores ?? null),
    });
  }
  return out;
}

function leaderIdentity(payload: PlayerLeadersPayload, id: string) {
  for (const card of payload.cards) {
    const row = card.leaders.find((r) => r.player_id === id);
    if (row) return { name: row.player, team: row.team, position: row.position };
  }
  return null;
}

function rosterIdentity(payload: QbRostersPayload, id: string) {
  for (const [team, t] of Object.entries(payload.teams ?? {})) {
    const q = t.qbs?.find((x) => x.gsis_id === id);
    if (q) return { name: q.name, team, position: 'QB' };
  }
  return null;
}

/** Builds the panel's view of one player. Returns null when no payload knows the id. */
export function buildPlayerDetail(id: string, payloads: PlayerPayloads): PlayerDetail | null {
  const dnaProfile = payloads.dna?.profiles.find((p) => p.playerId === id) ?? null;
  const clutch = payloads.clutch?.find((p) => p.playerId === id) ?? null;
  const passing = payloads.passing?.find((p) => p.player_id === id) ?? null;
  const seasonRow = payloads.seasonLines ? seasonLineFor(payloads.seasonLines, id) : null;
  const leaders = payloads.leaders ? leaderEntries(payloads.leaders, id) : [];
  const rushEntry = payloads.rushing?.rushers.find((r) => r.player_id === id) ?? null;
  const coverageEntry = payloads.coverage?.players.find((p) => p.player_id === id) ?? null;

  // player_qb_profiles.json has no id: match through the clutch row's (name, team).
  let qb: QbProfile | null = null;
  if (payloads.qbProfiles && payloads.clutch && clutch) {
    const index = qbIdIndex(payloads.clutch);
    qb = payloads.qbProfiles.find((q) => index.get(qbKey(q.player_name, q.team)) === id) ?? null;
  }

  const identity =
    (dnaProfile && { name: dnaProfile.playerName, team: dnaProfile.team, position: dnaProfile.position }) ||
    (clutch && { name: clutch.playerName, team: clutch.team, position: clutch.position }) ||
    (qb && { name: qb.player_name, team: qb.team, position: qb.depth_position || 'QB' }) ||
    (passing && { name: passing.player_name, team: passing.team, position: 'QB' }) ||
    (payloads.leaders && leaderIdentity(payloads.leaders, id)) ||
    (seasonRow && { name: seasonRow.name, team: seasonRow.team, position: seasonRow.position }) ||
    (payloads.qbRosters && rosterIdentity(payloads.qbRosters, id)) ||
    (rushEntry && { name: rushEntry.player_name, team: rushEntry.team, position: rushEntry.position ?? '' }) ||
    (coverageEntry && { name: coverageEntry.player_name, team: coverageEntry.team, position: coverageEntry.position }) ||
    null;
  if (!identity || !identity.name) return null;

  const dnaOverall = dnaProfile?.overallRating ?? null;
  const qbShown = qb && !qbProfileIsEmpty(qb) ? qb : null;

  return {
    id,
    name: identity.name,
    team: identity.team || null,
    position: identity.position || null,
    headshotUrl: qb?.headshot_url || clutch?.headshotUrl || passing?.headshot_url || null,
    jerseyNumber: qb?.jersey_number ?? passing?.jersey_number ?? null,
    rating: dnaOverall !== null || qbShown ? { dnaOverall, qb: qbShown } : null,
    season:
      seasonRow && !seasonLineIsEmpty(seasonRow.line)
        ? {
            line: seasonRow.line,
            season: numOrNull(payloads.seasonLines?.season),
            throughWeek: numOrNull(payloads.seasonLines?.through_week),
          }
        : null,
    dna:
      dnaProfile && payloads.dna && !dnaIsEmpty(dnaProfile)
        ? { profile: dnaProfile, season: payloads.dna.season, throughWeek: payloads.dna.throughWeek }
        : null,
    clutch: clutch && !clutchIsEmpty(clutch) ? clutch : null,
    passing: passing && passing.total_passes > 0 ? passing : null,
    leaders: leaders.length > 0 ? leaders : null,
    rushing:
      rushEntry && payloads.rushing && rushEntry.carries > 0
        ? { entry: rushEntry, season: payloads.rushing.season, throughWeek: payloads.rushing.through_week }
        : null,
    coverage:
      coverageEntry && payloads.coverage && (coverageEntry.position === 'CB' || coverageEntry.position === 'S')
        ? { entry: coverageEntry, season: payloads.coverage.season, throughWeek: payloads.coverage.through_week }
        : null,
  };
}

// One fetch per file per page load, shared by every panel open.
const cache = new Map<string, Promise<unknown>>();

function fetchJson(file: string): Promise<unknown> {
  let p = cache.get(file);
  if (!p) {
    p = fetch(`${BASE_PATH}/data/${file}`)
      .then((res) => (res.ok ? res.json() : null))
      .catch(() => null);
    // A failed fetch is not cached, so the next open tries again.
    p.then((v) => {
      if (v === null) cache.delete(file);
    });
    cache.set(file, p);
  }
  return p;
}

/** Test hook: forget fetched payloads. */
export function clearPlayerPayloadCache(): void {
  cache.clear();
}

const isObj = (v: unknown): v is Record<string, unknown> => !!v && typeof v === 'object' && !Array.isArray(v);

export async function loadPlayerPayloads(): Promise<PlayerPayloads> {
  const keys = Object.keys(PLAYER_PAYLOADS) as (keyof typeof PLAYER_PAYLOADS)[];
  const values = await Promise.all(keys.map((k) => fetchJson(PLAYER_PAYLOADS[k])));
  const raw = Object.fromEntries(keys.map((k, i) => [k, values[i]])) as Record<keyof typeof PLAYER_PAYLOADS, unknown>;
  return {
    dna: isObj(raw.dna) && Array.isArray(raw.dna.profiles) ? (raw.dna as unknown as PlayerDnaDataset) : null,
    clutch: Array.isArray(raw.clutch) ? (raw.clutch as ClutchProfile[]) : null,
    qbProfiles: Array.isArray(raw.qbProfiles) ? (raw.qbProfiles as QbProfile[]) : null,
    passing: Array.isArray(raw.passing) ? (raw.passing as PassingCatalogEntry[]) : null,
    leaders: isObj(raw.leaders) && Array.isArray(raw.leaders.cards) ? (raw.leaders as unknown as PlayerLeadersPayload) : null,
    seasonLines: isObj(raw.seasonLines) && isObj(raw.seasonLines.players) ? (raw.seasonLines as unknown as SeasonLinesPayload) : null,
    qbRosters: isObj(raw.qbRosters) && isObj(raw.qbRosters.teams) ? (raw.qbRosters as unknown as QbRostersPayload) : null,
    rushing: isObj(raw.rushing) && Array.isArray(raw.rushing.rushers) ? (raw.rushing as unknown as RushIndex) : null,
    coverage: isObj(raw.coverage) && Array.isArray(raw.coverage.players) ? (raw.coverage as unknown as CoverageIndex) : null,
  };
}

export interface PlayerDetailState {
  detail: PlayerDetail | null;
  loading: boolean;
  /** Set when no payload could be read, or no payload lists the id. */
  error: string | null;
}

/** Loads the published payloads when a player is open and picks out that player. */
export function usePlayerDetailData(id: string | null): PlayerDetailState {
  const [state, setState] = useState<PlayerDetailState>({ detail: null, loading: false, error: null });

  useEffect(() => {
    if (!id) {
      setState({ detail: null, loading: false, error: null });
      return undefined;
    }
    let cancelled = false;
    setState({ detail: null, loading: true, error: null });
    loadPlayerPayloads().then((payloads) => {
      if (cancelled) return;
      const none = Object.values(payloads).every((v) => v === null);
      const detail = none ? null : buildPlayerDetail(id, payloads);
      setState({
        detail,
        loading: false,
        error: none
          ? 'The player files could not be loaded.'
          : detail
            ? null
            : `No published data for player id ${id}.`,
      });
    });
    return () => {
      cancelled = true;
    };
  }, [id]);

  return state;
}
