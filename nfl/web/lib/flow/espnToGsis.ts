/**
 * ESPN athlete id -> GSIS id lookup for the Game flow awards (NFL_analytics#427, #433).
 *
 * A game's replay archive names players by ESPN athlete id, but the player panel is keyed by the
 * nflverse GSIS id. The map comes from the player names table (lib/playerNames.ts), which
 * carries both ids on one row. A player is only in the map when both ids are present.
 */
import type { PlayerNames } from '@/lib/playerNames';
import { gsisForEspnId } from '@/lib/playerNames';

export type EspnToGsis = ReadonlyMap<string, string>;

/** The ESPN -> GSIS map of a loaded names table; empty when the table is not loaded. */
export function espnToGsisFromPlayerNames(t: PlayerNames | null | undefined): EspnToGsis {
  return t ? t.espnToGsis : new Map<string, string>();
}

/** The GSIS id for an ESPN athlete id, or null when it is not in the map. */
export function gsisForEspn(map: EspnToGsis | null | undefined, espnId: string | null | undefined): string | null {
  if (!map || !espnId) return null;
  return map.get(String(espnId)) ?? null;
}

export { gsisForEspnId };
