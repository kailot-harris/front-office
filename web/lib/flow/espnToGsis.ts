/**
 * ESPN athlete id -> GSIS id lookup (NFL_analytics#427).
 *
 * A game's replay archive names players by ESPN athlete id, but the player panel is keyed by
 * the nflverse GSIS id. live_season_lines.json already carries both as parallel columns
 * (`espn_athlete_id`, `gsis_id`), so the map is built from that one file; nothing is
 * fetched per name. A player is only in the map when both ids are present, which is also
 * what guarantees the panel can show them: the panel reads the same file by GSIS id.
 *
 * Pure and dependency-free so it can be tested without a DOM.
 */
export type EspnToGsis = ReadonlyMap<string, string>;

/** Builds the map from the parsed live_season_lines.json. Wrong-shaped input gives an empty map. */
export function espnToGsisFromSeasonLines(raw: unknown): EspnToGsis {
  const out = new Map<string, string>();
  const cols = (raw as { players?: Record<string, unknown> } | null)?.players;
  const espn = cols?.espn_athlete_id;
  const gsis = cols?.gsis_id;
  if (!Array.isArray(espn) || !Array.isArray(gsis)) return out;
  const clash = new Set<string>();
  espn.forEach((e, i) => {
    const eid = e === null || e === undefined ? '' : String(e).trim();
    const gid = gsis[i] === null || gsis[i] === undefined ? '' : String(gsis[i]).trim();
    if (!eid || !gid) return;
    // One ESPN id naming two different GSIS ids cannot be linked safely: leave it out.
    if (out.has(eid) && out.get(eid) !== gid) clash.add(eid);
    out.set(eid, gid);
  });
  clash.forEach((k) => out.delete(k));
  return out;
}

/** The GSIS id for an ESPN athlete id, or null when it is not in the map. */
export function gsisForEspn(map: EspnToGsis | null | undefined, espnId: string | null | undefined): string | null {
  if (!map || !espnId) return null;
  return map.get(String(espnId)) ?? null;
}
