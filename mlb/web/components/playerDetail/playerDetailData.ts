'use client';

/**
 * Data for the shared MLB player detail panel (front-office#285, spec decision 9).
 *
 * Everything here comes from files the site already publishes; nothing is computed
 * that the pages do not already show.
 *
 * One id scheme throughout: the FanGraphs-based player id the payloads already use,
 * `B_<fangraphs id>` for a batter and `P_<fangraphs id>` for a pitcher (two-way players
 * have one of each). It is `player_id` in projections_season_players.json and
 * spatial_index.json, and `playerId` in player_dna_profiles.json,
 * clutch_leverage_metrics.json, cbt_payroll_sheet.json and playoff_series_matchups.json.
 * Payloads keyed by the MLBAM id instead (player_leaders.json, statcast_spatial_analytics.json)
 * are mapped onto it through the `mlbam_id` column of projections_season_players.json
 * (see useMlbamPlayerId); a row that does not map stays plain text.
 *
 * clutch_leverage_metrics.json, spatial_index.json and spatial/<id>.json are not read: they
 * still hold generated numbers, and stay off the site until they are rebuilt (see
 * PlayerFiguresUnderConstruction).
 *
 * A section is null when the player has no row in its payload, or when every field the
 * section would show is null; the panel leaves null sections out. MLB publishes no
 * defensive payload, so there is no Defense section.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import type { PlayerProjection } from '@/lib/types';
import type { DnaCategory, DnaDimension, DnaPlayerType, PlayerDnaCatalog, PlayerDnaProfile } from '@/lib/playerDnaTypes';
import { teamPageCode } from '@/components/teamPage/TeamLink';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

/** The published files the panel reads, relative to /data/. */
export const PLAYER_PAYLOADS = {
  projections: 'projections_season_players.json',
  projectionScores: 'projections_season_players.standard_scores.json',
  dna: 'player_dna_profiles.json',
} as const;

/** True for an id in the panel's scheme (B_<n> or P_<n>); placeholders such as DEPTH_LAD are not players. */
export function isPlayerId(id: string | number | null | undefined): id is string {
  return typeof id === 'string' && /^[BP]_\d+$/.test(id);
}

/** The raw payloads; any of them may be missing (failed fetch), which drops its section. */
export interface PlayerPayloads {
  projections: PlayerProjection[] | null;
  dna: PlayerDnaCatalog | null;
  /** ZS-1 block for the projections (front-office#385); optional so older callers still type-check. */
  projectionScores?: StandardScoresBlock | null;
}

export interface PlayerDetail {
  id: string;
  name: string;
  playerType: DnaPlayerType;
  /** A club code with a team page, or null (no single club, or "MLB"). */
  team: string | null;
  position: string | null;
  /** Rating and projection: projections_season_players.json. */
  projection: PlayerProjection | null;
  /** ZS-1 block for the projection's percentiles and z-scores; null when the file is missing. */
  projectionScores: StandardScoresBlock | null;
  /** Play style overall rating (player_dna_profiles.json overallRating); null when unpublished. */
  rating: number | null;
  dna: {
    profile: PlayerDnaProfile;
    season: number | null;
    throughDate: string | null;
    dimensions: DnaDimension[];
    categories: DnaCategory[];
  } | null;
}

const allNull = (values: unknown[]) => values.every((v) => v === null || v === undefined);

/** True when a play style profile has nothing to show: no archetype, rating, peers, category or skill values. */
export function dnaIsEmpty(p: PlayerDnaProfile): boolean {
  return (
    p.archetype === null &&
    p.overallRating === null &&
    p.peerComps.length === 0 &&
    allNull(Object.values(p.categoryScores)) &&
    allNull(Object.values(p.skillVector))
  );
}

/** Builds the panel's view of one player. Returns null when no payload knows the id. */
export function buildPlayerDetail(id: string, payloads: PlayerPayloads): PlayerDetail | null {
  const projection = payloads.projections?.find((p) => p.player_id === id) ?? null;
  const dnaProfile = payloads.dna?.profiles.find((p) => p.playerId === id) ?? null;

  const named = projection
    ? { name: projection.player_name, team: projection.team, position: projection.position, type: projection.player_type }
    : dnaProfile
      ? { name: dnaProfile.playerName, team: dnaProfile.team, position: dnaProfile.position, type: dnaProfile.playerType }
      : null;
  if (!named) return null;

  // Projections list a player with no single club as "MLB"; fall back to the play style club.
  const team = teamPageCode(named.team) ?? teamPageCode(dnaProfile?.team) ?? null;

  const dnaPayload = payloads.dna;
  return {
    id,
    name: named.name,
    playerType: named.type,
    team,
    position: named.position || null,
    projection,
    projectionScores: payloads.projectionScores ?? null,
    rating: dnaProfile?.overallRating ?? null,
    dna:
      dnaProfile && dnaPayload && !dnaIsEmpty(dnaProfile)
        ? {
            profile: dnaProfile,
            season: dnaPayload.season ?? null,
            throughDate: dnaPayload.throughDate ?? null,
            dimensions: dnaPayload.dimensions?.[dnaProfile.playerType] ?? [],
            categories: dnaPayload.categories?.[dnaProfile.playerType] ?? [],
          }
        : null,
  };
}

// One fetch per file per page load, shared by every panel open and every name.
const cache = new Map<string, Promise<unknown>>();

export function fetchPlayerJson(file: string): Promise<unknown> {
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
  mlbamIndex = null;
}

export async function loadPlayerPayloads(): Promise<PlayerPayloads> {
  const [projections, dna, projectionScores] = await Promise.all([
    fetchPlayerJson(PLAYER_PAYLOADS.projections),
    fetchPlayerJson(PLAYER_PAYLOADS.dna),
    fetchPlayerJson(PLAYER_PAYLOADS.projectionScores),
  ]);
  const withProfiles = (v: unknown) =>
    v && typeof v === 'object' && Array.isArray((v as { profiles?: unknown }).profiles) ? v : null;
  const rows = (v: unknown) =>
    Array.isArray(v) ? v : v && typeof v === 'object' && Array.isArray((v as { players?: unknown }).players) ? (v as { players: unknown[] }).players : null;
  return {
    projections: rows(projections) as PlayerProjection[] | null,
    dna: withProfiles(dna) as PlayerDnaCatalog | null,
    projectionScores:
      projectionScores && typeof projectionScores === 'object' &&
      (projectionScores as { standard_scores?: { stats?: unknown } }).standard_scores?.stats
        ? (projectionScores as { standard_scores: StandardScoresBlock }).standard_scores
        : null,
  };
}

/** `${mlbamId}:${playerType}` -> panel id, from projections_season_players.json. */
export function buildMlbamIndex(projections: PlayerProjection[]): Map<string, string> {
  const map = new Map<string, string>();
  for (const p of projections) {
    if (p.mlbam_id) map.set(`${p.mlbam_id}:${p.player_type}`, p.player_id);
  }
  return map;
}

let mlbamIndex: Promise<Map<string, string>> | null = null;

function loadMlbamIndex(): Promise<Map<string, string>> {
  if (!mlbamIndex) {
    mlbamIndex = fetchPlayerJson(PLAYER_PAYLOADS.projections).then((v) => {
      const list = Array.isArray(v) ? (v as PlayerProjection[]) : null;
      if (!list) mlbamIndex = null;
      return buildMlbamIndex(list ?? []);
    });
  }
  return mlbamIndex;
}

/**
 * The panel id for an MLBAM id (player_leaders.json, statcast_spatial_analytics.json), or
 * null until the projections file has loaded or when it lists no such player.
 */
export function useMlbamPlayerId(
  mlbamId: string | number | null | undefined,
  playerType: DnaPlayerType,
): string | null {
  const key = mlbamId === null || mlbamId === undefined || mlbamId === '' ? null : `${mlbamId}:${playerType}`;
  const [id, setId] = useState<string | null>(null);
  useEffect(() => {
    if (!key) {
      setId(null);
      return undefined;
    }
    let cancelled = false;
    loadMlbamIndex().then((m) => {
      if (!cancelled) setId(m.get(key) ?? null);
    });
    return () => {
      cancelled = true;
    };
  }, [key]);
  return id;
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
