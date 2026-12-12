'use client';

/**
 * Data for the shared player detail panel (front-office#285, spec decision 9).
 *
 * Everything here comes from files the site already publishes; nothing is computed
 * that the pages do not already show. One id scheme throughout: the ESPN athlete id,
 * which every player payload uses (`player_id` in projections_season_players.json and
 * shots_index.json, `playerId` in the play style, clutch and defense files and in the playoff
 * series rotations).
 *
 * A section is null when the player has no row in its payload, or when the row holds
 * no sample at all (a clutch row with 0 clutch FGA and every rate null); the panel
 * leaves null sections out.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import type { PlayerProjection } from '@/lib/types';
import type { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import type { ClutchProfile } from '@/lib/clutchTypes';
import type { DefensiveProfile } from '@/lib/defenseTypes';
import type { PlayerCatalogEntry } from '@/lib/shotTypes';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

/** The published files the panel reads, relative to /data/. */
export const PLAYER_PAYLOADS = {
  projections: 'projections_season_players.json',
  projectionScores: 'projections_season_players.standard_scores.json',
  dna: 'player_dna_profiles.json',
  clutch: 'clutch_leverage_metrics.json',
  defense: 'defensive_metrics.json',
  shotsIndex: 'shots_index.json',
} as const;

/** The raw payloads (each a plain array); any may be missing (failed fetch), which drops its section. */
export interface PlayerPayloads {
  projections: PlayerProjection[] | null;
  dna: PlayerDnaProfile[] | null;
  clutch: ClutchProfile[] | null;
  defense: DefensiveProfile[] | null;
  shotsIndex: PlayerCatalogEntry[] | null;
  /** ZS-1 block for the projections (front-office#384); optional so older callers still type-check. */
  projectionScores?: StandardScoresBlock | null;
}

export interface PlayerDetail {
  id: string;
  name: string;
  team: string | null;
  position: string | null;
  /** Rating and projection: projections_season_players.json. */
  projection: PlayerProjection | null;
  /** ZS-1 block for the projection's percentiles and z-scores; null when the file is missing. */
  projectionScores: StandardScoresBlock | null;
  /** Play style overall rating (player_dna_profiles.json overallRating); null when unpublished. */
  rating: number | null;
  dna: PlayerDnaProfile | null;
  clutch: ClutchProfile | null;
  defense: DefensiveProfile | null;
  /** Shot chart: shots/<id>.json exists (listed in shots_index.json). */
  shots: PlayerCatalogEntry | null;
}

const allNull = (values: unknown[]) => values.every((v) => v === null || v === undefined);

/** True when a play style profile has nothing to show: no archetype, no scores, no skill vector, no peers. */
export function dnaIsEmpty(p: PlayerDnaProfile): boolean {
  return (
    !p.archetype &&
    (p.overallRating === null || p.overallRating === undefined) &&
    (p.similarPlayers ?? []).length === 0 &&
    allNull(Object.values(p.categoryScores ?? {})) &&
    allNull(Object.values(p.skillVector ?? {}))
  );
}

/** True when a clutch row has no clutch sample at all (0 attempts, every rate null). */
export function clutchIsEmpty(p: ClutchProfile): boolean {
  return (
    (p.clutchFga ?? 0) === 0 &&
    allNull([p.clutchPoints, p.clutchFgPct, p.clutchScoringPlays, p.clutchPpp])
  );
}

/** True when every defensive metric is missing. */
export function defenseIsEmpty(p: DefensiveProfile): boolean {
  return (
    !p.matchupDist &&
    !p.defensiveRole &&
    allNull([p.versatilityScore, p.rimDfgDelta, p.rimDeterrenceIndex, p.dRapm])
  );
}

/** Builds the panel's view of one player. Returns null when no payload knows the id. */
export function buildPlayerDetail(id: string, payloads: PlayerPayloads): PlayerDetail | null {
  const projection = payloads.projections?.find((p) => p.player_id === id) ?? null;
  const dna = payloads.dna?.find((p) => p.playerId === id) ?? null;
  const clutch = payloads.clutch?.find((p) => p.playerId === id) ?? null;
  const defense = payloads.defense?.find((p) => p.playerId === id) ?? null;
  const shots = payloads.shotsIndex?.find((s) => s.player_id === id) ?? null;

  const fromProfile = dna ?? clutch ?? defense;
  const named = projection
    ? { name: projection.player_name, team: projection.team, position: projection.position }
    : fromProfile
      ? { name: fromProfile.playerName, team: fromProfile.team, position: fromProfile.position }
      : shots
        ? { name: shots.player_name, team: shots.team, position: null }
        : null;
  if (!named) return null;

  return {
    id,
    name: named.name,
    team: named.team || null,
    position: named.position || null,
    projection,
    projectionScores: payloads.projectionScores ?? null,
    rating: dna?.overallRating ?? null,
    dna: dna && !dnaIsEmpty(dna) ? dna : null,
    clutch: clutch && !clutchIsEmpty(clutch) ? clutch : null,
    defense: defense && !defenseIsEmpty(defense) ? defense : null,
    shots,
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

const arrayOr = <T,>(v: unknown): T[] | null => (Array.isArray(v) ? (v as T[]) : null);

export async function loadPlayerPayloads(): Promise<PlayerPayloads> {
  const [projections, dna, clutch, defense, shotsIndex, projectionScores] = await Promise.all([
    fetchJson(PLAYER_PAYLOADS.projections),
    fetchJson(PLAYER_PAYLOADS.dna),
    fetchJson(PLAYER_PAYLOADS.clutch),
    fetchJson(PLAYER_PAYLOADS.defense),
    fetchJson(PLAYER_PAYLOADS.shotsIndex),
    fetchJson(PLAYER_PAYLOADS.projectionScores),
  ]);
  return {
    projections: arrayOr<PlayerProjection>(projections),
    dna: arrayOr<PlayerDnaProfile>(dna),
    clutch: arrayOr<ClutchProfile>(clutch),
    defense: arrayOr<DefensiveProfile>(defense),
    shotsIndex: arrayOr<PlayerCatalogEntry>(shotsIndex),
    projectionScores:
      projectionScores && typeof projectionScores === 'object' &&
      (projectionScores as { standard_scores?: { stats?: unknown } }).standard_scores?.stats
        ? (projectionScores as { standard_scores: StandardScoresBlock }).standard_scores
        : null,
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
