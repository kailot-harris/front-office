'use client';

/**
 * Data for the shared player detail panel (front-office#285, spec decision 9).
 *
 * Everything here comes from files the site already publishes; nothing is computed
 * that the pages do not already show. One id scheme throughout: the ESPN athlete id,
 * which every payload uses (`player_id` in projections_season_players.json and
 * shots_index.json, `playerId` in the play style, clutch and defense files, and in game box
 * scores).
 *
 * A section is null when the player has no row in its payload, or when every field the
 * section would show is null; the panel leaves null sections out.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import type { PlayerProjection, StandardScoresBlock } from '@/lib/types';
import type { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import { CLUTCH_MIN_FGA, type ClutchProfile } from '@/lib/clutchTypes';
import type { DefensiveProfile } from '@/lib/defenseTypes';
import type { PlayerCatalogEntry } from '@/lib/shotTypes';
import type { ClutchSeasonWindow, RapmSeasonWindow } from '@/lib/seasonWindow';
import { wpaTier, type PlayerWpaFile, type WpaMethodology, type WpaPlayerRow, type WpaTier } from '@/lib/wpaTypes';

/** The published files the panel reads, relative to /data/. */
export const PLAYER_PAYLOADS = {
  projections: 'projections_season_players.json',
  projectionScores: 'projections_season_players.standard_scores.json',
  dna: 'player_dna_profiles.json',
  clutch: 'clutch_leverage_metrics.json',
  defense: 'defensive_metrics.json',
  shotsIndex: 'shots_index.json',
  wpa: 'player_wpa.json',
  wpaMethodology: 'wpa_methodology.json',
} as const;

type Window<W> = Omit<W, 'profiles'>;

/** The raw payloads; any of them may be missing (failed fetch), which drops its section. */
export interface PlayerPayloads {
  projections: PlayerProjection[] | null;
  dna: ({ profiles: PlayerDnaProfile[] } & RapmSeasonWindow) | null;
  clutch: ({ profiles: ClutchProfile[] } & ClutchSeasonWindow) | null;
  defense: ({ profiles: DefensiveProfile[] } & RapmSeasonWindow) | null;
  shotsIndex: PlayerCatalogEntry[] | null;
  /** Season win probability added (front-office#343); optional so older callers still type-check. */
  wpa?: PlayerWpaFile | null;
  wpaMethodology?: WpaMethodology | null;
  /** ZS-1 block for the projections (front-office#383); optional so older callers still type-check. */
  projectionScores?: StandardScoresBlock | null;
}

/** The player's season WPA rows (one per team) with the display tier of each. */
export interface PlayerWpaDetail {
  season: string;
  throughDate: string;
  sampleUnit: string;
  minimums: WpaMethodology['minimums'];
  rows: { row: WpaPlayerRow; tier: WpaTier }[];
}

export interface PlayerDetail {
  id: string;
  name: string;
  team: string | null;
  position: string | null;
  /** Rating and projection: projections_season_players.json, plus the play style overall rating. */
  projection: PlayerProjection | null;
  /** ZS-1 block for the projection's percentiles and z-scores; null when the file is missing. */
  projectionScores: StandardScoresBlock | null;
  /** Play style overall rating index (player_dna_profiles.json overallRating); null when unpublished. */
  rating: number | null;
  dna: { profile: PlayerDnaProfile; window: Window<RapmSeasonWindow> } | null;
  clutch: {
    profile: ClutchProfile;
    window: Window<ClutchSeasonWindow>;
    minDefGames: number;
    /** The USCI scale note shown on the Clutch page (range among qualified players). */
    usciRangeText: string;
    /** clutch_leverage_metrics.json's ZS-1 block (front-office#383); null when absent. */
    scores: StandardScoresBlock | null;
  } | null;
  defense: {
    profile: DefensiveProfile;
    window: Window<RapmSeasonWindow>;
    /** defensive_metrics.json's ZS-1 block (front-office#383); null when absent. */
    scores: StandardScoresBlock | null;
  } | null;
  /** Shot chart: shots/<id>.json exists (listed in shots_index.json). */
  shots: PlayerCatalogEntry | null;
  /** Season win probability added; null when the player has no row or the files are missing. */
  wpa: PlayerWpaDetail | null;
}

function windowOf<W extends object>(payload: W & { profiles: unknown[] }): Window<W> {
  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  const { profiles, ...rest } = payload;
  return rest as unknown as Window<W>;
}

/** A payload's ZS-1 standard_scores block, or null (front-office#383). */
function blockOf(payload: object): StandardScoresBlock | null {
  const b = (payload as { standard_scores?: unknown }).standard_scores;
  return b && typeof b === 'object' && 'stats' in b ? (b as StandardScoresBlock) : null;
}

const allNull = (values: unknown[]) => values.every((v) => v === null || v === undefined);

/** True when a play style profile has nothing to show: no archetype, no category scores, no peers, no rating. */
export function dnaIsEmpty(p: PlayerDnaProfile): boolean {
  return (
    p.archetype === null &&
    p.overallRating === null &&
    p.peerComps.length === 0 &&
    allNull(Object.values(p.categoryScores)) &&
    allNull(Object.values(p.skillVector))
  );
}

/** True when a clutch profile has no clutch sample at all (no attempts, every rate null). */
export function clutchIsEmpty(p: ClutchProfile): boolean {
  return (
    (p.clutchFga ?? 0) === 0 &&
    allNull([p.clutchMpg, p.clutchUsgPct, p.clutchTsPct, p.tsDelta, p.usciScore, p.cDwpa, p.unassistedFgmPct, p.tovFragility])
  );
}

/** True when every defensive metric is null and there is no matchup distribution. */
export function defenseIsEmpty(p: DefensiveProfile): boolean {
  return (
    p.matchupDist === null &&
    allNull([p.defensiveRole, p.versatilityScore, p.rimDfgDelta, p.rimDeterrenceIndex, p.poaNavigation, p.dRapm])
  );
}

/** Same text and rule as the Clutch page's USCI note (ClutchClient qualifiedUsciRange). */
export function usciRangeText(profiles: ClutchProfile[]): string {
  const qualified = profiles.filter((p) => p.qualified === true && p.clutchFga >= CLUTCH_MIN_FGA);
  const values = qualified
    .map((p) => p.usciScore)
    .filter((v): v is number => v != null && Number.isFinite(v));
  const scale =
    'USCI is not a 0-100 scale: it is the unassisted share of clutch makes times clutch points per shot attempt, times 100, capped at 0-150.';
  if (values.length === 0) return `${scale} No player meets the sample minimum yet.`;
  const above100 = values.filter((v) => v > 100).length;
  return `${scale} Among the ${qualified.length} qualified players it runs from ${Math.min(...values)} to ${Math.max(...values)}; ${above100} ${above100 === 1 ? 'is' : 'are'} above 100.`;
}

/** Builds the panel's view of one player. Returns null when no payload knows the id. */
export function buildPlayerDetail(id: string, payloads: PlayerPayloads): PlayerDetail | null {
  const projection = payloads.projections?.find((p) => p.player_id === id) ?? null;
  const dnaProfile = payloads.dna?.profiles.find((p) => p.playerId === id) ?? null;
  const clutchProfile = payloads.clutch?.profiles.find((p) => p.playerId === id) ?? null;
  const defenseProfile = payloads.defense?.profiles.find((p) => p.playerId === id) ?? null;
  const shots = payloads.shotsIndex?.find((s) => s.player_id === id) ?? null;
  const wpaRows = payloads.wpa?.players.filter((p) => p.player_id === id) ?? [];
  const wpaMeth = payloads.wpaMethodology ?? null;
  const wpa: PlayerWpaDetail | null =
    wpaRows.length && payloads.wpa && wpaMeth
      ? {
          season: payloads.wpa.season,
          throughDate: payloads.wpa.through_date,
          sampleUnit: wpaMeth.sample_unit,
          minimums: wpaMeth.minimums,
          rows: wpaRows.map((row) => ({ row, tier: wpaTier(row.sample_count, wpaMeth.minimums) })),
        }
      : null;

  const named = projection
    ? { name: projection.player_name, team: projection.team, position: projection.position }
    : dnaProfile ?? clutchProfile ?? defenseProfile
      ? (() => {
          const p = (dnaProfile ?? clutchProfile ?? defenseProfile)!;
          return { name: p.playerName, team: p.team, position: p.position };
        })()
      : shots
        ? { name: shots.player_name, team: shots.team, position: null }
        : wpaRows.length
          ? { name: wpaRows[0].player_name, team: wpaRows[wpaRows.length - 1].team, position: wpaRows[0].position }
          : null;
  if (!named) return null;

  return {
    id,
    name: named.name,
    team: named.team || null,
    position: named.position || null,
    projection,
    projectionScores: payloads.projectionScores ?? null,
    rating: dnaProfile?.overallRating ?? null,
    dna:
      dnaProfile && payloads.dna && !dnaIsEmpty(dnaProfile)
        ? { profile: dnaProfile, window: windowOf(payloads.dna) }
        : null,
    clutch:
      clutchProfile && payloads.clutch && !clutchIsEmpty(clutchProfile)
        ? {
            profile: clutchProfile,
            window: windowOf(payloads.clutch),
            minDefGames: typeof payloads.clutch.minDefGames === 'number' ? payloads.clutch.minDefGames : 5,
            usciRangeText: usciRangeText(payloads.clutch.profiles),
            scores: blockOf(payloads.clutch),
          }
        : null,
    defense:
      defenseProfile && payloads.defense && !defenseIsEmpty(defenseProfile)
        ? { profile: defenseProfile, window: windowOf(payloads.defense), scores: blockOf(payloads.defense) }
        : null,
    shots,
    wpa,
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

export async function loadPlayerPayloads(): Promise<PlayerPayloads> {
  const [projections, dna, clutch, defense, shotsIndex, wpa, wpaMethodology, projectionScores] = await Promise.all([
    fetchJson(PLAYER_PAYLOADS.projections),
    fetchJson(PLAYER_PAYLOADS.dna),
    fetchJson(PLAYER_PAYLOADS.clutch),
    fetchJson(PLAYER_PAYLOADS.defense),
    fetchJson(PLAYER_PAYLOADS.shotsIndex),
    fetchJson(PLAYER_PAYLOADS.wpa),
    fetchJson(PLAYER_PAYLOADS.wpaMethodology),
    fetchJson(PLAYER_PAYLOADS.projectionScores),
  ]);
  const withProfiles = (v: unknown) =>
    v && typeof v === 'object' && Array.isArray((v as { profiles?: unknown }).profiles) ? v : null;
  return {
    projections: Array.isArray(projections) ? (projections as PlayerProjection[]) : null,
    dna: withProfiles(dna) as PlayerPayloads['dna'],
    clutch: withProfiles(clutch) as PlayerPayloads['clutch'],
    defense: withProfiles(defense) as PlayerPayloads['defense'],
    shotsIndex: Array.isArray(shotsIndex) ? (shotsIndex as PlayerCatalogEntry[]) : null,
    wpa:
      wpa && typeof wpa === 'object' && Array.isArray((wpa as { players?: unknown }).players)
        ? (wpa as PlayerWpaFile)
        : null,
    wpaMethodology:
      wpaMethodology && typeof wpaMethodology === 'object' && (wpaMethodology as { minimums?: unknown }).minimums
        ? (wpaMethodology as WpaMethodology)
        : null,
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
