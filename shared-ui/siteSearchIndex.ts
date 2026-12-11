/**
 * Site search for the sport apps (front-office#318, SS-2): the matching and ranking,
 * with no React, so it is also tested from plain Node.
 *
 * Reads the index SS-1 (#317) publishes at the site root, `search-index.json`, built at
 * deploy by front-office tools/build_search_index.mjs:
 *   { v: 1, at: "<ISO time>", e: [ { s: sport, k: "pg"|"tm"|"pl", l: label, x?: secondary, u: url } ] }
 * `u` is relative to the site root (/front-office/), e.g. "nba/teams/BOS/".
 *
 * Matching and ranking are the landing search's (front-office assets/landing/search.js),
 * line for line, plus one rule: inside each group, results from the app's own sport come
 * after followed teams and before every other sport. With no current sport the results are
 * exactly the landing page's (front-office tools/test_site_search.mjs checks this).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import type { FollowedTeam } from './myTeams';

export type SearchSport = 'nfl' | 'nba' | 'wnba' | 'mlb';
export type SearchKind = 'pg' | 'tm' | 'pl';

export interface SearchEntry {
  /** Sport. */
  s: SearchSport;
  /** Kind: page, team or player. */
  k: SearchKind;
  /** Label: page title, team name or player name. */
  l: string;
  /** Secondary text: hub name, team code (what My Teams stores), or "TEAM · POS". */
  x?: string;
  /** URL relative to the site root, e.g. "nba/teams/BOS/". */
  u: string;
}

export interface SearchIndex {
  v?: number;
  at?: string;
  e: SearchEntry[];
}

export const SEARCH_INDEX_FILE = 'search-index.json';

export const SEARCH_SPORT_LABEL: Record<SearchSport, string> = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };

/** Group order and how many results each shows: the landing search's (#317). */
export const SEARCH_GROUPS: ReadonlyArray<{ kind: SearchKind; label: string; max: number }> = [
  { kind: 'tm', label: 'Teams', max: 6 },
  { kind: 'pl', label: 'Players', max: 8 },
  { kind: 'pg', label: 'Pages', max: 6 },
];

export interface PreparedEntry {
  e: SearchEntry;
  name: string;
  nameWords: string[];
  otherWords: string[];
}

export interface SearchResultItem {
  e: SearchEntry;
  followed: boolean;
}

export interface SearchResultGroup {
  kind: SearchKind;
  label: string;
  items: SearchResultItem[];
}

export function normalizeSearchText(s: unknown): string {
  let t = String(s == null ? '' : s);
  // Strip combining marks (U+0300 to U+036F) so "Doncic" finds "Dončić".
  if (t.normalize) t = t.normalize('NFD').replace(new RegExp('[\\u0300-\\u036f]', 'g'), '');
  return t.toLowerCase();
}

function words(s: unknown): string[] {
  return normalizeSearchText(s).split(/[^a-z0-9]+/).filter(Boolean);
}

function isSearchSport(s: unknown): s is SearchSport {
  return typeof s === 'string' && Object.prototype.hasOwnProperty.call(SEARCH_SPORT_LABEL, s);
}

/** Precompute what each entry is matched on. Rows without a label, URL or known sport are skipped. */
export function prepareSearchIndex(index: unknown): PreparedEntry[] {
  const rows = index && Array.isArray((index as SearchIndex).e) ? (index as SearchIndex).e : [];
  const out: PreparedEntry[] = [];
  for (const e of rows) {
    if (!e || typeof e.l !== 'string' || typeof e.u !== 'string' || !isSearchSport(e.s)) continue;
    out.push({
      e,
      name: normalizeSearchText(e.l),
      nameWords: words(e.l),
      otherWords: words(`${e.x || ''} ${SEARCH_SPORT_LABEL[e.s]}`),
    });
  }
  return out;
}

function hasPrefix(list: string[], token: string): boolean {
  for (const w of list) if (w.indexOf(token) === 0) return true;
  return false;
}

/** Lower is better; -1 = no match. */
function score(p: PreparedEntry, q: string, tokens: string[]): number {
  if (p.name === q) return 0;
  if (p.name.indexOf(q) === 0) return 1;
  let inName = 0;
  for (const token of tokens) {
    if (hasPrefix(p.nameWords, token)) inName++;
    else if (!hasPrefix(p.otherWords, token)) return p.name.indexOf(q) !== -1 ? 4 : -1;
  }
  if (inName === tokens.length) return 2;
  return inName ? 3 : 5;
}

/**
 * @param prepared     from prepareSearchIndex()
 * @param query        what the visitor typed
 * @param followed     My Teams, in the visitor's order
 * @param currentSport the app's own sport, ranked above the others; omit for the landing order
 * @returns non-empty groups in SEARCH_GROUPS order
 */
export function searchSite(
  prepared: readonly PreparedEntry[],
  query: string,
  followed: readonly FollowedTeam[] = [],
  currentSport?: SearchSport,
): SearchResultGroup[] {
  const q = normalizeSearchText(query).replace(/\s+/g, ' ').trim();
  if (!q) return [];
  const tokens = words(q);
  if (!tokens.length) return [];
  const fol = new Set(followed.map((t) => `${t.sport}:${t.team}`));
  type Row = { p: PreparedEntry; sc: number; f: number; c: number };
  const buckets: Record<SearchKind, Row[]> = { tm: [], pl: [], pg: [] };
  for (const p of prepared) {
    const bucket = buckets[p.e.k];
    if (!bucket) continue;
    const sc = score(p, q, tokens);
    if (sc < 0) continue;
    const f = p.e.k === 'tm' && fol.has(`${p.e.s}:${p.e.x}`) ? 0 : 1;
    const c = currentSport && p.e.s !== currentSport ? 1 : 0;
    bucket.push({ p, sc, f, c });
  }
  const out: SearchResultGroup[] = [];
  for (const g of SEARCH_GROUPS) {
    const list = buckets[g.kind];
    if (!list.length) continue;
    list.sort(
      (a, b) =>
        a.f - b.f ||
        a.c - b.c ||
        a.sc - b.sc ||
        a.p.e.l.length - b.p.e.l.length ||
        (a.p.e.l < b.p.e.l ? -1 : a.p.e.l > b.p.e.l ? 1 : 0),
    );
    out.push({
      kind: g.kind,
      label: g.label,
      items: list.slice(0, g.max).map((r) => ({ e: r.p.e, followed: r.f === 0 })),
    });
  }
  return out;
}

/** Where the index lives: the site root. `siteBase` is PAGES_BASE_PATH ('' at the domain root). */
export function searchIndexUrl(siteBase = ''): string {
  return `${siteBase.replace(/\/+$/, '')}/${SEARCH_INDEX_FILE}`;
}

/** A result's link: an ordinary absolute path from the site root, in this sport or another. */
export function searchResultHref(entry: Pick<SearchEntry, 'u'>, siteBase = ''): string {
  return `${siteBase.replace(/\/+$/, '')}/${entry.u.replace(/^\/+/, '')}`;
}

/**
 * True when a "/" keypress belongs to what the visitor is typing or doing, so the search
 * must not take it: a text field, select or editable element has focus, a modifier is held,
 * the key is part of an IME composition, or another handler already used it.
 */
export function slashBelongsToPage(ev: {
  key: string;
  ctrlKey?: boolean;
  metaKey?: boolean;
  altKey?: boolean;
  isComposing?: boolean;
  defaultPrevented?: boolean;
  target?: EventTarget | null;
}): boolean {
  if (ev.key !== '/') return true;
  if (ev.ctrlKey || ev.metaKey || ev.altKey || ev.isComposing || ev.defaultPrevented) return true;
  const t = ev.target as (HTMLElement & { isContentEditable?: boolean }) | null | undefined;
  const tag = t && typeof t.tagName === 'string' ? t.tagName.toLowerCase() : '';
  if (tag === 'input' || tag === 'textarea' || tag === 'select') return true;
  if (t && t.isContentEditable) return true;
  if (t && typeof t.getAttribute === 'function') {
    const role = t.getAttribute('role');
    if (role === 'textbox' || role === 'combobox' || role === 'searchbox') return true;
  }
  return false;
}

// One fetch per page load, shared by every SiteSearch on the page. A failed load is
// forgotten, so the next open tries again.
const loads = new Map<string, Promise<PreparedEntry[]>>();

export function loadSearchIndex(siteBase = '', fetchImpl: typeof fetch = fetch): Promise<PreparedEntry[]> {
  const url = searchIndexUrl(siteBase);
  let p = loads.get(url);
  if (!p) {
    p = fetchImpl(url)
      .then((r) => {
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        return r.json();
      })
      .then((json) => prepareSearchIndex(json));
    p.catch(() => loads.delete(url));
    loads.set(url, p);
  }
  return p;
}

/** Tests only: forget cached index loads. */
export function resetSearchIndexCache(): void {
  loads.clear();
}
