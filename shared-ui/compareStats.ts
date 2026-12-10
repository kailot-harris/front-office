/**
 * Compare two players or two teams in one sport (CT-1, front-office#319). No React.
 *
 * Each sport adapts its own files to the common shapes below (a thin adapter in its
 * web/lib/compareAdapter.ts); everything after that is shared:
 *   - players: player_dna_profiles.json (skill shape, category scores, rating, archetype)
 *     plus player_leaders.json (the top-10 lists a player appears in);
 *   - teams: rating, record and the team measures that sport already publishes.
 *
 * State lives in the URL (`?a=<id>&b=<id>`) so a comparison can be shared and reloaded;
 * readCompareIds()/compareHref() below own that format.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

/** One labelled score on a 0-100 scale (a skill-shape axis or a category score). */
export interface CompareScore {
  key: string;
  label: string;
  /** 0-100; null when the sport has no value for this player. */
  value: number | null;
}

/** A player's place in one of the sport's published leader lists (top 10 only). */
export interface CompareRank {
  /** Leader card key, e.g. "pts". */
  key: string;
  /** Leader card label, e.g. "Points per game". */
  label: string;
  rank: number;
  /** How many players qualified for the list, when the sport publishes it. */
  of?: number | null;
}

export interface ComparePlayer {
  id: string;
  name: string;
  team: string | null;
  position: string | null;
  overallRating: number | null;
  archetype: string | null;
  /**
   * Players compare only within one group. MLB sets 'Batter' or 'Pitcher'; other sports
   * leave it null (everyone is one group).
   */
  group: string | null;
  skills: CompareScore[];
  categories: CompareScore[];
  ranks: CompareRank[];
}

/** One team measure, shown as a paired row. */
export interface CompareMeasure {
  key: string;
  label: string;
  value: number | null;
  /** How to print it. */
  format: 'number' | 'decimal1' | 'decimal2' | 'decimal3' | 'percent' | 'signed1' | 'signed3' | 'integer';
  /** false when a smaller number is better (points allowed, defensive EPA). */
  higherIsBetter: boolean;
}

export interface CompareTeam {
  /** The sport's own team code, e.g. "BOS". */
  id: string;
  name: string;
  /** The sport's headline team rating, e.g. { label: 'Elo rating', value: 1584.6 }. */
  rating: { label: string; value: number | null; format: CompareMeasure['format'] } | null;
  record: { wins: number; losses: number; ties?: number } | null;
  measures: CompareMeasure[];
}

// ---------------------------------------------------------------------------
// URL state
// ---------------------------------------------------------------------------

export interface CompareIds {
  a: string | null;
  b: string | null;
}

/** Reads ?a=&b= from a query string or URLSearchParams. Empty values are null. */
export function readCompareIds(search: string | URLSearchParams): CompareIds {
  const q = typeof search === 'string' ? new URLSearchParams(search) : search;
  const clean = (v: string | null) => (v && v.trim() ? v.trim() : null);
  return { a: clean(q.get('a')), b: clean(q.get('b')) };
}

/** App-relative link to a comparison, e.g. compareHref('/compare-players', '1', '2'). */
export function compareHref(path: string, a?: string | null, b?: string | null): string {
  const q = new URLSearchParams();
  if (a) q.set('a', a);
  if (b) q.set('b', b);
  const s = q.toString();
  return s ? `${path}?${s}` : path;
}

/** Hub tab routes for Compare. Kept here so all four sports use the same URLs. */
export const COMPARE_PLAYERS_PATH = '/compare-players';
export const COMPARE_TEAMS_PATH = '/compare-teams';

// ---------------------------------------------------------------------------
// Which comparisons make sense
// ---------------------------------------------------------------------------

export type PlayerCompareCheck =
  | { ok: true; sharedSkills: string[]; sharedCategories: string[] }
  | { ok: false; reason: 'same-player' | 'different-group' | 'nothing-shared'; message: string };

const hasValue = (s: CompareScore) => typeof s.value === 'number' && Number.isFinite(s.value);

/** Keys both players have a value for, in player A's order. */
export function sharedKeys(a: CompareScore[], b: CompareScore[]): string[] {
  const inB = new Set(b.filter(hasValue).map((s) => s.key));
  return a.filter((s) => hasValue(s) && inB.has(s.key)).map((s) => s.key);
}

/** Lower-case plural for group names in messages: 'Batter' -> 'batters'. */
const groupPlural = (g: string) => `${g.toLowerCase()}s`;

/**
 * Whether two players can be compared. MLB batters compare only with batters and
 * pitchers only with pitchers; two players with no shared categories or skills get a
 * message instead of empty charts.
 */
export function checkPlayerCompare(a: ComparePlayer, b: ComparePlayer): PlayerCompareCheck {
  if (a.id === b.id) {
    return { ok: false, reason: 'same-player', message: 'Pick two different players to compare.' };
  }
  if ((a.group ?? null) !== (b.group ?? null)) {
    const ga = a.group ?? 'other';
    const gb = b.group ?? 'other';
    return {
      ok: false,
      reason: 'different-group',
      message: `${a.name} is a ${ga.toLowerCase()} and ${b.name} is a ${gb.toLowerCase()}. Compare ${groupPlural(ga)} with ${groupPlural(ga)} and ${groupPlural(gb)} with ${groupPlural(gb)}.`,
    };
  }
  const sharedSkills = sharedKeys(a.skills, b.skills);
  const sharedCategories = sharedKeys(a.categories, b.categories);
  if (sharedSkills.length === 0 && sharedCategories.length === 0) {
    return {
      ok: false,
      reason: 'nothing-shared',
      message: `${a.name} and ${b.name} are measured on different skills${
        a.position && b.position && a.position !== b.position ? ` (${a.position} and ${b.position})` : ''
      }, so there is nothing to put side by side.`,
    };
  }
  return { ok: true, sharedSkills, sharedCategories };
}

/** Players B may be compared with once A is chosen (same group, not A). */
export function compatiblePlayers(all: ComparePlayer[], a: ComparePlayer | null): ComparePlayer[] {
  if (!a) return all;
  return all.filter((p) => p.id !== a.id && (p.group ?? null) === (a.group ?? null));
}

// ---------------------------------------------------------------------------
// Summary lines, built only from the numbers shown
// ---------------------------------------------------------------------------

const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;
/** Rounded the way the page prints scores, so the sentence matches what is shown. */
const round1 = (x: number) => Math.round(x * 10) / 10;

/** Counts categories each player leads, over the given keys (ties count for neither). */
export function categoryLeads(
  a: CompareScore[],
  b: CompareScore[],
  keys: string[],
): { a: number; b: number; tied: number } {
  const byKey = (list: CompareScore[]) => new Map(list.map((s) => [s.key, s.value]));
  const ma = byKey(a);
  const mb = byKey(b);
  let la = 0;
  let lb = 0;
  let tied = 0;
  for (const k of keys) {
    const va = ma.get(k);
    const vb = mb.get(k);
    if (typeof va !== 'number' || typeof vb !== 'number') continue;
    const ra = round1(va);
    const rb = round1(vb);
    if (ra > rb) la++;
    else if (rb > ra) lb++;
    else tied++;
  }
  return { a: la, b: lb, tied };
}

/**
 * Plain-language line above the player charts, e.g.
 * "Luka Doncic rates higher overall (71.1 to 64.0); Jalen Brunson leads in 3 of 5 categories."
 */
export function playerCompareSummary(a: ComparePlayer, b: ComparePlayer, sharedCategories: string[]): string {
  const parts: string[] = [];
  if (typeof a.overallRating === 'number' && typeof b.overallRating === 'number') {
    const ra = round1(a.overallRating);
    const rb = round1(b.overallRating);
    if (ra === rb) parts.push(`${a.name} and ${b.name} have the same overall rating (${ra.toFixed(1)})`);
    else {
      const [hi, vh, vl] = ra > rb ? [a, ra, rb] : [b, rb, ra];
      parts.push(`${hi.name} rates higher overall (${vh.toFixed(1)} to ${vl.toFixed(1)})`);
    }
  }
  const n = sharedCategories.length;
  if (n > 0) {
    const leads = categoryLeads(a.categories, b.categories, sharedCategories);
    if (leads.a === leads.b) {
      parts.push(`they split the ${plural(n, 'category', 'categories')}${leads.tied ? ` (${leads.tied} level)` : ''}`);
    } else {
      const [who, k] = leads.a > leads.b ? [a, leads.a] : [b, leads.b];
      parts.push(`${who.name} leads in ${k} of ${plural(n, 'category', 'categories')}`);
    }
  }
  if (parts.length === 0) return `${a.name} and ${b.name}, side by side.`;
  const s = parts.join('; ');
  return `${s.charAt(0).toUpperCase()}${s.slice(1)}.`;
}

const recordText = (r: CompareTeam['record']) =>
  r ? `${r.wins}-${r.losses}${typeof r.ties === 'number' && r.ties > 0 ? `-${r.ties}` : ''}` : '';
const winShare = (r: NonNullable<CompareTeam['record']>) => {
  const g = r.wins + r.losses + (r.ties ?? 0);
  return g > 0 ? (r.wins + 0.5 * (r.ties ?? 0)) / g : null;
};

/** Measures each team leads, using each measure's direction. */
export function measureLeads(a: CompareTeam, b: CompareTeam): { a: number; b: number; compared: number } {
  const mb = new Map(b.measures.map((m) => [m.key, m]));
  let la = 0;
  let lb = 0;
  let compared = 0;
  for (const ma of a.measures) {
    const other = mb.get(ma.key);
    if (!other || typeof ma.value !== 'number' || typeof other.value !== 'number') continue;
    const va = Number(formatMeasure(ma.value, ma.format).replace(/[^0-9.-]/g, ''));
    const vb = Number(formatMeasure(other.value, other.format).replace(/[^0-9.-]/g, ''));
    compared++;
    if (va === vb) continue;
    if (va > vb === ma.higherIsBetter) la++;
    else lb++;
  }
  return { a: la, b: lb, compared };
}

/** Plain-language line above the team comparison. */
export function teamCompareSummary(a: CompareTeam, b: CompareTeam): string {
  const parts: string[] = [];
  if (a.record && b.record) {
    const wa = winShare(a.record);
    const wb = winShare(b.record);
    if (wa !== null && wb !== null) {
      if (wa === wb) parts.push(`${a.name} and ${b.name} have the same record so far (${recordText(a.record)} and ${recordText(b.record)})`);
      else {
        const [hi, lo] = wa > wb ? [a, b] : [b, a];
        parts.push(`${hi.name} have the better record (${recordText(hi.record)} to ${recordText(lo.record)})`);
      }
    }
  }
  const leads = measureLeads(a, b);
  if (leads.compared > 0) {
    if (leads.a === leads.b) parts.push(`they split the ${plural(leads.compared, 'measure', 'measures')}`);
    else {
      const [who, k] = leads.a > leads.b ? [a, leads.a] : [b, leads.b];
      parts.push(`${who.name} lead in ${k} of ${plural(leads.compared, 'measure', 'measures')}`);
    }
  }
  if (parts.length === 0) return `${a.name} and ${b.name}, side by side.`;
  const s = parts.join('; ');
  return `${s.charAt(0).toUpperCase()}${s.slice(1)}.`;
}

// ---------------------------------------------------------------------------
// Formatting and export rows
// ---------------------------------------------------------------------------

export function formatMeasure(v: number | null | undefined, format: CompareMeasure['format']): string {
  if (typeof v !== 'number' || !Number.isFinite(v)) return '—';
  switch (format) {
    case 'integer':
      return String(Math.round(v));
    case 'decimal1':
      return v.toFixed(1);
    case 'decimal2':
      return v.toFixed(2);
    case 'decimal3':
      return v.toFixed(3);
    case 'percent':
      return `${(v * 100).toFixed(1)}%`;
    case 'signed1':
      return `${v > 0 ? '+' : ''}${v.toFixed(1)}`;
    case 'signed3':
      return `${v > 0 ? '+' : ''}${v.toFixed(3)}`;
    default:
      return Number.isInteger(v) ? String(v) : v.toFixed(1);
  }
}

export interface CompareCsvRow extends Record<string, unknown> {
  section: string;
  measure: string;
  a: string;
  b: string;
}

/** Rows for exportToCsv(): one per figure shown, A and B side by side. */
export function playerCompareRows(a: ComparePlayer, b: ComparePlayer, check: PlayerCompareCheck): CompareCsvRow[] {
  const rows: CompareCsvRow[] = [
    { section: 'Player', measure: 'Name', a: a.name, b: b.name },
    { section: 'Player', measure: 'Team', a: a.team ?? '', b: b.team ?? '' },
    { section: 'Player', measure: 'Position', a: a.position ?? '', b: b.position ?? '' },
    { section: 'Player', measure: 'Archetype', a: a.archetype ?? '', b: b.archetype ?? '' },
    { section: 'Player', measure: 'Overall rating', a: formatMeasure(a.overallRating, 'decimal1'), b: formatMeasure(b.overallRating, 'decimal1') },
  ];
  if (check.ok) {
    const add = (section: string, keys: string[], la: CompareScore[], lb: CompareScore[]) => {
      const mb = new Map(lb.map((s) => [s.key, s]));
      for (const s of la) {
        if (!keys.includes(s.key)) continue;
        rows.push({ section, measure: s.label, a: formatMeasure(s.value, 'decimal1'), b: formatMeasure(mb.get(s.key)?.value, 'decimal1') });
      }
    };
    add('Category', check.sharedCategories, a.categories, b.categories);
    add('Skill', check.sharedSkills, a.skills, b.skills);
  }
  for (const r of mergedRanks(a, b)) {
    rows.push({ section: 'Leader rank', measure: r.label, a: r.a ? `#${r.a}` : '', b: r.b ? `#${r.b}` : '' });
  }
  return rows;
}

export function teamCompareRows(a: CompareTeam, b: CompareTeam): CompareCsvRow[] {
  const rows: CompareCsvRow[] = [{ section: 'Team', measure: 'Name', a: a.name, b: b.name }];
  if (a.record || b.record) rows.push({ section: 'Team', measure: 'Record', a: recordText(a.record), b: recordText(b.record) });
  if (a.rating || b.rating) {
    const r = a.rating ?? b.rating!;
    rows.push({ section: 'Team', measure: r.label, a: formatMeasure(a.rating?.value, r.format), b: formatMeasure(b.rating?.value, r.format) });
  }
  const mb = new Map(b.measures.map((m) => [m.key, m]));
  for (const m of a.measures) {
    rows.push({ section: 'Measure', measure: m.label, a: formatMeasure(m.value, m.format), b: formatMeasure(mb.get(m.key)?.value, m.format) });
  }
  return rows;
}

export const COMPARE_CSV_COLUMNS = (aName: string, bName: string) => [
  { key: 'section', label: 'Section' },
  { key: 'measure', label: 'Measure' },
  { key: 'a', label: aName },
  { key: 'b', label: bName },
];

/** Leader lists either player appears in, by list, A's lists first. */
export function mergedRanks(a: ComparePlayer, b: ComparePlayer): { key: string; label: string; a: number | null; b: number | null }[] {
  const out = new Map<string, { key: string; label: string; a: number | null; b: number | null }>();
  for (const r of a.ranks) out.set(r.key, { key: r.key, label: r.label, a: r.rank, b: null });
  for (const r of b.ranks) {
    const row = out.get(r.key);
    if (row) row.b = r.rank;
    else out.set(r.key, { key: r.key, label: r.label, a: null, b: r.rank });
  }
  return [...out.values()];
}

/** File-name-safe slug for exports. */
export function compareSlug(...names: string[]): string {
  return names
    .join('-vs-')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

// ---------------------------------------------------------------------------
// Picker options: the site search index, limited to one sport
// ---------------------------------------------------------------------------

/** One entry of the aggregator's search-index.json (tools/build_search_index.mjs). */
export interface SearchIndexEntry {
  s: string;
  k: 'pg' | 'tm' | 'pl';
  l: string;
  x?: string;
  u: string;
}

export interface CompareOption {
  id: string;
  label: string;
  detail?: string;
}

/** The id a search entry points at: ?player=<id> for players, /teams/<code>/ for teams. */
export function searchEntryId(e: SearchIndexEntry): string | null {
  if (e.k === 'pl') {
    const q = e.u.split('?')[1] ?? '';
    return new URLSearchParams(q).get('player');
  }
  if (e.k === 'tm') {
    const m = /\/teams\/([^/?#]+)\/?/.exec(e.u);
    return m ? decodeURIComponent(m[1]) : null;
  }
  return null;
}

/**
 * Picker options from the search index for one sport and kind. When the index is missing
 * (local builds; it is made at deploy) the page's own list is used instead. Either way
 * only ids the page has data for are offered.
 */
export function compareOptions(
  index: { e?: SearchIndexEntry[] } | null | undefined,
  sport: string,
  kind: 'pl' | 'tm',
  fallback: CompareOption[],
): CompareOption[] {
  const known = new Map(fallback.map((o) => [o.id, o]));
  const entries = Array.isArray(index?.e) ? index!.e : [];
  const fromIndex: CompareOption[] = [];
  const seen = new Set<string>();
  for (const e of entries) {
    if (e.s !== sport || e.k !== kind) continue;
    const id = searchEntryId(e);
    if (!id || seen.has(id) || !known.has(id)) continue;
    seen.add(id);
    fromIndex.push({ id, label: e.l, detail: e.x ?? known.get(id)?.detail });
  }
  return fromIndex.length > 0 ? fromIndex : fallback;
}

/** Followed teams first (in follow order), then the rest in their given order. */
export function followedFirst<T extends { id: string }>(options: T[], followed: string[]): T[] {
  const rank = new Map(followed.map((t, i) => [t, i]));
  return [...options].sort((x, y) => {
    const rx = rank.get(x.id);
    const ry = rank.get(y.id);
    if (rx !== undefined && ry !== undefined) return rx - ry;
    if (rx !== undefined) return -1;
    if (ry !== undefined) return 1;
    return 0;
  });
}

/** Case- and accent-insensitive filter on label and detail. */
export function filterOptions<T extends CompareOption>(options: T[], query: string, limit = 12): T[] {
  const norm = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
  const q = norm(query.trim());
  if (!q) return options.slice(0, limit);
  return options.filter((o) => norm(`${o.label} ${o.detail ?? ''}`).includes(q)).slice(0, limit);
}
