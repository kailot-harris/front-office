/**
 * Player ids for the shared player panel (front-office#285).
 *
 * One id scheme: the nflverse GSIS id (e.g. "00-0033873"). It is the id every player
 * payload already carries: `playerId` in player_dna_profiles.json,
 * clutch_leverage_metrics.json and the game files (leaders, box scores), `player_id` in
 * passing_index.json and player_leaders.json, and `gsis_id` in live_qb_rosters.json and
 * live_season_lines.json.
 *
 * player_qb_profiles.json is the one payload without an id. Its rows are matched to
 * clutch_leverage_metrics.json on (player_name, team): both files are built from the same
 * QB pool and every QB profile has exactly one clutch row with that name and team.
 *
 * No 'use client': the Players page calls attachQbIds() on the server.
 */
import type { ClutchProfile, QbProfile } from '@/lib/types';

/** A QB profile with the GSIS id found for it (null when no clutch row matches). */
export type QbProfileWithId = QbProfile & { player_id: string | null };

export function qbKey(name: string, team: string): string {
  return `${name.trim().toLowerCase()}|${team.trim().toUpperCase()}`;
}

/** (player_name, team) -> GSIS id, from the clutch payload. Ambiguous keys are dropped. */
export function qbIdIndex(clutch: Pick<ClutchProfile, 'playerId' | 'playerName' | 'team'>[]): Map<string, string> {
  const index = new Map<string, string>();
  const dup = new Set<string>();
  for (const c of clutch) {
    if (!c.playerId) continue;
    const k = qbKey(c.playerName, c.team);
    if (index.has(k) && index.get(k) !== c.playerId) dup.add(k);
    index.set(k, c.playerId);
  }
  dup.forEach((k) => index.delete(k));
  return index;
}

export function attachQbIds(qbs: QbProfile[], clutch: Pick<ClutchProfile, 'playerId' | 'playerName' | 'team'>[]): QbProfileWithId[] {
  const index = qbIdIndex(clutch);
  return qbs.map((q) => ({ ...q, player_id: index.get(qbKey(q.player_name, q.team)) ?? null }));
}
