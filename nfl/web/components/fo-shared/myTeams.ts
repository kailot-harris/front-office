/**
 * My Teams storage (front-office#312, MT-1). No React here, so plain Node can import it
 * (tools/test_fo_my_teams.mjs checks it against the plain-JS twin, assets/fo-my-teams.js).
 *
 * One localStorage key, `fo-teams`, next to `fo-theme` and `fo-mode`. All four sport apps
 * and the landing page share one origin, so they share this value.
 *
 *   {"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"}]}
 *
 * - `teams` is ordered (the visitor's order) and holds each sport's own abbreviation.
 * - Reading never throws: missing, corrupt, blocked or unknown-version storage reads as
 *   no teams. Bad rows (unknown sport, odd team code) and duplicates are dropped.
 * - Writing never throws. When storage is blocked the list lives in memory for this tab.
 * - Changes reach other tabs through the `storage` event and other parts of this tab
 *   through the `fo-teams-change` window event.
 *
 * KEEP IN STEP with assets/fo-my-teams.js: same key, version, rules and byte-identical
 * serialized value. tools/test_fo_my_teams.mjs fails if they disagree.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

export const FO_TEAMS_KEY = 'fo-teams';
export const FO_TEAMS_VERSION = 1;
/** Same-tab change event (the `storage` event only fires in other tabs). */
export const FO_TEAMS_EVENT = 'fo-teams-change';
export const FO_SPORTS = ['mlb', 'nba', 'nfl', 'wnba'] as const;

export type FoSport = (typeof FO_SPORTS)[number];

export interface FollowedTeam {
  sport: FoSport;
  /** The sport's own team abbreviation, as used in its data and team-page route. */
  team: string;
}

const TEAM_CODE = /^[A-Za-z0-9_-]{1,12}$/;

export function isFoSport(value: unknown): value is FoSport {
  return typeof value === 'string' && (FO_SPORTS as readonly string[]).includes(value);
}

/** Keep valid rows only, in order, first occurrence wins. */
export function normalizeMyTeams(rows: unknown): FollowedTeam[] {
  if (!Array.isArray(rows)) return [];
  const out: FollowedTeam[] = [];
  const seen = new Set<string>();
  for (const row of rows) {
    if (!row || typeof row !== 'object') continue;
    const sport = (row as { sport?: unknown }).sport;
    const rawTeam = (row as { team?: unknown }).team;
    if (!isFoSport(sport) || typeof rawTeam !== 'string') continue;
    const team = rawTeam.trim();
    if (!TEAM_CODE.test(team)) continue;
    const id = `${sport}:${team}`;
    if (seen.has(id)) continue;
    seen.add(id);
    out.push({ sport, team });
  }
  return out;
}

/** Parse a stored value. Anything unreadable, or another version, is no teams. */
export function parseMyTeams(raw: string | null | undefined): FollowedTeam[] {
  if (typeof raw !== 'string' || raw === '') return [];
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    return [];
  }
  if (!value || typeof value !== 'object' || (value as { v?: unknown }).v !== FO_TEAMS_VERSION) return [];
  return normalizeMyTeams((value as { teams?: unknown }).teams);
}

/** The stored form. Key order is fixed so both implementations write the same bytes. */
export function serializeMyTeams(teams: readonly FollowedTeam[]): string {
  return JSON.stringify({
    v: FO_TEAMS_VERSION,
    teams: normalizeMyTeams(teams).map((t) => ({ sport: t.sport, team: t.team })),
  });
}

/* ---- pure list helpers ------------------------------------------------------------ */

export function isFollowed(teams: readonly FollowedTeam[], sport: string, team: string): boolean {
  return teams.some((t) => t.sport === sport && t.team === team);
}

/** Add to the end; no change if already followed or invalid. */
export function withTeam(teams: readonly FollowedTeam[], sport: FoSport, team: string): FollowedTeam[] {
  return normalizeMyTeams([...teams, { sport, team }]);
}

export function withoutTeam(teams: readonly FollowedTeam[], sport: string, team: string): FollowedTeam[] {
  return teams.filter((t) => !(t.sport === sport && t.team === team));
}

/** Move the entry at `from` to index `to` (both clamped). */
export function moveTeam(teams: readonly FollowedTeam[], from: number, to: number): FollowedTeam[] {
  const list = teams.slice();
  if (from < 0 || from >= list.length) return list;
  const [item] = list.splice(from, 1);
  list.splice(Math.max(0, Math.min(list.length, to)), 0, item);
  return list;
}

/* ---- storage ------------------------------------------------------------------------ */

/** The slice of the Web Storage API this needs; tests pass a fake. */
export interface MyTeamsStorage {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

let memoryRaw: string | null = null;
/** Storages that refused a write (full or blocked): this tab then trusts memory for them. */
const refused = new WeakSet<object>();

function defaultStorage(): MyTeamsStorage | null {
  try {
    return typeof window === 'undefined' ? null : window.localStorage;
  } catch {
    return null; // e.g. a SecurityError when storage is blocked
  }
}

/** The raw stored string (or the in-memory copy when storage is blocked). */
export function readMyTeamsRaw(storage: MyTeamsStorage | null = defaultStorage()): string | null {
  if (storage && !refused.has(storage)) {
    try {
      return storage.getItem(FO_TEAMS_KEY);
    } catch {
      /* fall through to memory */
    }
  }
  return memoryRaw;
}

export function readMyTeams(storage: MyTeamsStorage | null = defaultStorage()): FollowedTeam[] {
  return parseMyTeams(readMyTeamsRaw(storage));
}

/**
 * Save the list and tell this tab. Returns false when it could only be kept in memory
 * (blocked or full storage); the list still applies for the rest of this tab's life.
 */
export function writeMyTeams(
  teams: readonly FollowedTeam[],
  storage: MyTeamsStorage | null = defaultStorage(),
): boolean {
  const raw = serializeMyTeams(teams);
  memoryRaw = raw;
  let saved = false;
  if (storage) {
    try {
      storage.setItem(FO_TEAMS_KEY, raw);
      saved = true;
    } catch {
      saved = false;
    }
  }
  if (storage) {
    if (saved) refused.delete(storage);
    else refused.add(storage);
  }
  if (typeof window !== 'undefined' && typeof window.dispatchEvent === 'function') {
    try {
      window.dispatchEvent(new Event(FO_TEAMS_EVENT));
    } catch {
      /* very old browsers: other hook instances catch up on their next read */
    }
  }
  return saved;
}

/** Call `onChange` when the list changes in this tab or another. Returns the unsubscribe. */
export function subscribeMyTeams(onChange: () => void): () => void {
  if (typeof window === 'undefined') return () => {};
  const onStorage = (e: StorageEvent) => {
    // key is null when another tab cleared all storage
    if (e.key === FO_TEAMS_KEY || e.key === null) onChange();
  };
  window.addEventListener('storage', onStorage);
  window.addEventListener(FO_TEAMS_EVENT, onChange);
  return () => {
    window.removeEventListener('storage', onStorage);
    window.removeEventListener(FO_TEAMS_EVENT, onChange);
  };
}

/* ---- teams_index.json (MT-2..MT-5, #313-#316) ------------------------------------- */

/**
 * One row of a sport's web/public/data/teams_index.json. PROPOSED shape: #313 lists the
 * fields (team, name, short_name, espn_abbr, top-level generated_at) but not the name of
 * the list; this reads `{ "teams": [...] }` and also a bare array.
 */
export interface TeamsIndexEntry {
  team: string;
  name: string;
  short_name?: string;
  espn_abbr?: string;
}

export function parseTeamsIndex(json: unknown): TeamsIndexEntry[] {
  const rows = Array.isArray(json)
    ? json
    : json && typeof json === 'object' && Array.isArray((json as { teams?: unknown }).teams)
      ? ((json as { teams: unknown[] }).teams)
      : [];
  const out: TeamsIndexEntry[] = [];
  const seen = new Set<string>();
  for (const row of rows) {
    if (!row || typeof row !== 'object') continue;
    const r = row as Record<string, unknown>;
    const team = typeof r.team === 'string' ? r.team.trim() : '';
    if (!TEAM_CODE.test(team) || seen.has(team)) continue;
    seen.add(team);
    const name = typeof r.name === 'string' && r.name.trim() ? r.name.trim() : team;
    const entry: TeamsIndexEntry = { team, name };
    if (typeof r.short_name === 'string' && r.short_name.trim()) entry.short_name = r.short_name.trim();
    if (typeof r.espn_abbr === 'string' && r.espn_abbr.trim()) entry.espn_abbr = r.espn_abbr.trim();
    out.push(entry);
  }
  return out;
}

/**
 * URL of a sport's index. `siteBase` is the site root without the sport, i.e. the
 * sport app's PAGES_BASE_PATH ('' locally, '/front-office' on GitHub Pages).
 */
export function teamsIndexUrl(sport: FoSport, siteBase = ''): string {
  return `${siteBase.replace(/\/+$/, '')}/${sport}/data/teams_index.json`;
}

/**
 * Load one sport's teams. A missing, unreadable or empty file gives [] and never throws,
 * so that sport simply shows no teams.
 */
export async function loadTeamsIndex(
  sport: FoSport,
  siteBase = '',
  fetchImpl: typeof fetch | undefined = typeof fetch === 'function' ? fetch : undefined,
): Promise<TeamsIndexEntry[]> {
  if (!fetchImpl) return [];
  try {
    const res = await fetchImpl(teamsIndexUrl(sport, siteBase));
    if (!res.ok) return [];
    return parseTeamsIndex(await res.json());
  } catch {
    return [];
  }
}
