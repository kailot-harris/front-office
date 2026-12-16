/**
 * The player names table (NFL_analytics#433): web/public/data/player_names.json, written by
 * export_player_names.R. One row per player with the canonical full name and the GSIS, ESPN and
 * PFR ids. Lookups are by id; a name is never used as a key.
 *
 * Pure and dependency-free so it can be tested without a DOM. The one cached fetch is in
 * components/usePlayerNames.ts.
 */
export interface PlayerNameRow {
  id: string; // GSIS id, the profile key
  name: string; // canonical full name
  team?: string | null;
  espn?: string | null;
  pfr?: string | null;
  short?: string[];
}

export interface PlayerNames {
  rows: readonly PlayerNameRow[];
  byGsis: ReadonlyMap<string, PlayerNameRow>;
  /** ESPN athlete id -> GSIS id; an ESPN id two players share is left out. */
  espnToGsis: ReadonlyMap<string, string>;
}

const str = (v: unknown): string => (v === null || v === undefined ? '' : String(v).trim());

/** Builds the lookups from the parsed player_names.json. Wrong-shaped input gives an empty table. */
export function playerNamesFromJson(raw: unknown): PlayerNames {
  const list = (raw as { players?: unknown } | null)?.players;
  const rows: PlayerNameRow[] = [];
  const byGsis = new Map<string, PlayerNameRow>();
  const espnToGsis = new Map<string, string>();
  const clash = new Set<string>();
  if (Array.isArray(list)) {
    for (const r of list as Array<Record<string, unknown>>) {
      const id = str(r?.id);
      const name = str(r?.name);
      if (!id || !name || byGsis.has(id)) continue;
      const row: PlayerNameRow = {
        id,
        name,
        team: r.team ? str(r.team) : null,
        espn: r.espn ? str(r.espn) : null,
        pfr: r.pfr ? str(r.pfr) : null,
        short: Array.isArray(r.short) ? (r.short as unknown[]).map(str).filter(Boolean) : [],
      };
      rows.push(row);
      byGsis.set(id, row);
      if (row.espn) {
        // One ESPN id naming two different GSIS ids cannot be linked safely: leave it out.
        if (espnToGsis.has(row.espn) && espnToGsis.get(row.espn) !== id) clash.add(row.espn);
        espnToGsis.set(row.espn, id);
      }
    }
  }
  clash.forEach((k) => espnToGsis.delete(k));
  return { rows, byGsis, espnToGsis };
}

/** The full name for a GSIS id, or null when the table has no such player. */
export function fullNameForGsis(t: PlayerNames | null | undefined, gsisId: string | null | undefined): string | null {
  if (!t || !gsisId) return null;
  return t.byGsis.get(String(gsisId))?.name ?? null;
}

/** The GSIS id for an ESPN athlete id, or null when it is not in the table. */
export function gsisForEspnId(t: PlayerNames | null | undefined, espnId: string | null | undefined): string | null {
  if (!t || !espnId) return null;
  return t.espnToGsis.get(String(espnId)) ?? null;
}
