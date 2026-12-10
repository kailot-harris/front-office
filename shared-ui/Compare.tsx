'use client';
/**
 * Compare two players or two teams in one sport (CT-1, front-office#319).
 *
 * - `ComparePlayersView`: the Players hub "Compare" tab. Overall rating, archetype and
 *   position, the two skill shapes overlaid, category scores as paired bars, and the
 *   leader lists each player appears in.
 * - `CompareTeamsView`: the Standings & Playoffs hub "Compare" tab. Record, the sport's
 *   team rating and the team measures it already publishes.
 * - `CompareLink`: the entry points (team pages, the player panel, each DNA peer).
 *
 * State lives in the URL (?a=<id>&b=<id>), pushed to history, so a comparison can be
 * shared and reloaded (`useCompareQuery`). It works with the static export: the page
 * reads window.location on the client, like useDetailQuery() in DetailPanel.tsx.
 *
 * Each sport passes its data already adapted to the shapes in compareStats.ts (its own
 * web/lib/compareAdapter.ts), and its own exportToCsv / exportSvgAsPng helpers.
 * The picker searches the site search index (search-index.json at the site root, built
 * at deploy by front-office tools/build_search_index.mjs) for the current sport; when
 * the index is missing (local builds) it searches the page's own list. Players on
 * followed teams, and followed teams, are listed first.
 *
 * Styles use only the --fo-* design tokens, in scoped <style> blocks.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import Link from 'next/link';
import { useCallback, useEffect, useId, useMemo, useRef, useState, type ReactNode, type RefObject } from 'react';
import {
  COMPARE_CSV_COLUMNS,
  checkPlayerCompare,
  compareHref,
  compareOptions,
  compareSlug,
  compatiblePlayers,
  filterOptions,
  followedFirst,
  formatMeasure,
  mergedRanks,
  playerCompareRows,
  playerCompareSummary,
  readCompareIds,
  teamCompareRows,
  teamCompareSummary,
  type CompareIds,
  type CompareOption,
  type ComparePlayer,
  type CompareTeam,
  type SearchIndexEntry,
} from './compareStats';
import { COMPARE_CHART_CSS, CompareKey, PairedBars, SkillShapes } from './CompareCharts';
import type { FoSport } from './myTeams';
import { useMyTeams } from './useMyTeams';

// ---------------------------------------------------------------------------
// URL state
// ---------------------------------------------------------------------------

/** ?a=&b= state. `set` pushes a history entry, so Back returns to the previous pair. */
export function useCompareQuery(): { ids: CompareIds; set: (next: CompareIds) => void; ready: boolean } {
  const [ids, setIds] = useState<CompareIds>({ a: null, b: null });
  const [ready, setReady] = useState(false);
  useEffect(() => {
    setIds(readCompareIds(window.location.search));
    setReady(true);
    const onPop = () => setIds(readCompareIds(window.location.search));
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, []);
  const set = useCallback((next: CompareIds) => {
    const url = new URL(window.location.href);
    for (const k of ['a', 'b'] as const) {
      const v = next[k];
      if (v) url.searchParams.set(k, v);
      else url.searchParams.delete(k);
    }
    window.history.pushState(window.history.state, '', url.toString());
    setIds({ a: next.a, b: next.b });
  }, []);
  return { ids, set, ready };
}

// ---------------------------------------------------------------------------
// Search index
// ---------------------------------------------------------------------------

type SearchIndex = { e?: SearchIndexEntry[] } | null;
const indexCache = new Map<string, Promise<SearchIndex>>();

/** search-index.json from the site root, once per page; null when it cannot be read. */
export function loadSearchIndex(siteBase = ''): Promise<SearchIndex> {
  const url = `${siteBase.replace(/\/+$/, '')}/search-index.json`;
  let p = indexCache.get(url);
  if (!p) {
    p = fetch(url)
      .then((r) => (r.ok ? (r.json() as Promise<SearchIndex>) : null))
      .catch(() => null);
    indexCache.set(url, p);
  }
  return p;
}

function useSearchIndex(siteBase: string | undefined, loader?: () => Promise<SearchIndex>): SearchIndex {
  const [index, setIndex] = useState<SearchIndex>(null);
  useEffect(() => {
    let live = true;
    (loader ? loader() : loadSearchIndex(siteBase ?? '')).then((i) => {
      if (live) setIndex(i);
    });
    return () => {
      live = false;
    };
  }, [siteBase, loader]);
  return index;
}

// ---------------------------------------------------------------------------
// Picker
// ---------------------------------------------------------------------------

const CMP_CSS = `
.fo-cmp{display:flex;flex-direction:column;gap:var(--fo-space-4);color:var(--fo-text);font-family:var(--fo-font-sans)}
.fo-cmp p{margin:0}
.fo-cmp h2,.fo-cmp h3{margin:0;font-size:var(--fo-text-base);font-weight:var(--fo-weight-bold)}
.fo-cmp-pickers{display:grid;grid-template-columns:repeat(auto-fit,minmax(16rem,1fr));gap:var(--fo-space-3)}
.fo-cmp-pick{display:flex;flex-direction:column;gap:var(--fo-space-2);border:1px solid var(--fo-border);
  border-radius:var(--fo-radius-lg);background:var(--fo-surface);padding:var(--fo-space-3)}
.fo-cmp-pick label{font-size:var(--fo-text-sm);font-weight:var(--fo-weight-bold)}
.fo-cmp-pick input{min-height:44px;padding:0 var(--fo-space-3);border:1px solid var(--fo-border-strong);
  border-radius:var(--fo-radius);background:var(--fo-surface);color:var(--fo-text);font:inherit}
.fo-cmp-chosen{display:flex;align-items:center;gap:var(--fo-space-2);min-height:44px}
.fo-cmp-chosen strong{flex:1}
.fo-cmp-results{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;max-height:18rem;overflow-y:auto}
.fo-cmp-results button{width:100%;text-align:left;display:flex;justify-content:space-between;gap:var(--fo-space-2)}
.fo-cmp button{min-height:44px;padding:0 var(--fo-space-3);border:1px solid var(--fo-border-strong);border-radius:var(--fo-radius);
  background:transparent;color:var(--fo-text);cursor:pointer;font:inherit}
.fo-cmp-results button{border-color:transparent;border-bottom-color:var(--fo-border);border-radius:0}
.fo-cmp-detail{color:var(--fo-text-muted);font-size:var(--fo-text-sm)}
.fo-cmp-muted{color:var(--fo-text-muted);font-size:var(--fo-text-sm)}
.fo-cmp-note{border:1px solid var(--fo-border);border-radius:var(--fo-radius);background:var(--fo-surface);padding:var(--fo-space-3)}
.fo-cmp-summary{font-size:var(--fo-text-lg);font-weight:var(--fo-weight-medium)}
.fo-cmp-head{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:var(--fo-space-3)}
.fo-cmp-card{border:1px solid var(--fo-border);border-radius:var(--fo-radius-lg);background:var(--fo-surface);padding:var(--fo-space-3);
  display:flex;flex-direction:column;gap:var(--fo-space-1)}
.fo-cmp-card[data-side="a"]{border-top:3px solid var(--fo-accent)}
.fo-cmp-card[data-side="b"]{border-top:3px dashed var(--fo-text)}
.fo-cmp-card .big{font-family:var(--fo-font-mono);font-size:var(--fo-text-2xl);font-weight:var(--fo-weight-bold)}
.fo-cmp-card a{color:var(--fo-link, var(--fo-accent-text));text-decoration:underline;text-underline-offset:2px}
.fo-cmp-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(18rem,1fr));gap:var(--fo-space-4);align-items:start}
.fo-cmp-section{display:flex;flex-direction:column;gap:var(--fo-space-3)}
.fo-cmp table{width:100%;border-collapse:collapse;font-size:var(--fo-text-sm)}
.fo-cmp th,.fo-cmp td{padding:var(--fo-space-1) var(--fo-space-2);border-bottom:1px solid var(--fo-border);text-align:left}
.fo-cmp td.num,.fo-cmp th.num{text-align:right;font-family:var(--fo-font-mono)}
.fo-cmp td[data-lead="true"]{font-weight:var(--fo-weight-bold)}
.fo-cmp-actions{display:flex;flex-wrap:wrap;gap:var(--fo-space-2)}
.fo-cmp :focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-focus, var(--fo-accent));outline-offset:2px}
`;

const LINK_CSS = `
.fo-cmp-link{display:inline-flex;align-items:center;min-height:44px;padding:0 var(--fo-space-3);border:1px solid var(--fo-border-strong);
  border-radius:var(--fo-radius);color:var(--fo-text);text-decoration:none;font-size:var(--fo-text-sm)}
.fo-cmp-link:hover{border-color:var(--fo-accent)}
.fo-cmp-link:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-focus, var(--fo-accent));outline-offset:2px}
.fo-cmp-link[data-compact="true"]{min-height:32px;padding:0 var(--fo-space-2);font-size:var(--fo-text-xs)}
`;

interface PickerProps {
  side: 'a' | 'b';
  label: string;
  options: CompareOption[];
  chosen: CompareOption | null;
  onPick: (id: string | null) => void;
  placeholder: string;
}

function ComparePicker({ side, label, options, chosen, onPick, placeholder }: PickerProps): JSX.Element {
  const [query, setQuery] = useState('');
  const [editing, setEditing] = useState(chosen === null);
  const inputId = useId();
  const listId = useId();
  const inputRef = useRef<HTMLInputElement>(null);
  useEffect(() => setEditing(chosen === null), [chosen]);
  const results = useMemo(() => filterOptions(options, query), [options, query]);
  return (
    <div className="fo-cmp-pick" data-testid={`compare-picker-${side}`}>
      <label htmlFor={inputId}>{label}</label>
      {chosen && !editing ? (
        <div className="fo-cmp-chosen">
          <strong data-testid={`compare-chosen-${side}`}>{chosen.label}</strong>
          {chosen.detail ? <span className="fo-cmp-detail">{chosen.detail}</span> : null}
          <button
            type="button"
            onClick={() => {
              setEditing(true);
              setQuery('');
              requestAnimationFrame(() => inputRef.current?.focus());
            }}
            aria-label={`Change ${label.toLowerCase()}`}
          >
            Change
          </button>
        </div>
      ) : (
        <>
          <input
            ref={inputRef}
            id={inputId}
            type="search"
            autoComplete="off"
            placeholder={placeholder}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            aria-controls={listId}
            data-testid={`compare-search-${side}`}
          />
          <ul className="fo-cmp-results" id={listId} aria-label={`${label}: matches`}>
            {results.map((o) => (
              <li key={o.id}>
                <button type="button" onClick={() => onPick(o.id)} data-testid={`compare-option-${side}`} data-id={o.id}>
                  <span>{o.label}</span>
                  {o.detail ? <span className="fo-cmp-detail">{o.detail}</span> : null}
                </button>
              </li>
            ))}
            {results.length === 0 ? <li className="fo-cmp-muted">No matches.</li> : null}
          </ul>
        </>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Export buttons
// ---------------------------------------------------------------------------

export type CsvExporter = (data: Record<string, unknown>[], columns: { key: string; label: string }[], filename: string) => void;
export type PngExporter = (element: Element, filename: string) => void;

function ExportButtons({
  rows,
  columns,
  filename,
  target,
  exportCsv,
  exportPng,
}: {
  rows: Record<string, unknown>[];
  columns: { key: string; label: string }[];
  filename: string;
  target: RefObject<HTMLElement>;
  exportCsv?: CsvExporter;
  exportPng?: PngExporter;
}): JSX.Element | null {
  if (!exportCsv && !exportPng) return null;
  return (
    <div className="fo-cmp-actions" data-export-exclude="true">
      {exportCsv ? (
        <button type="button" onClick={() => exportCsv(rows, columns, filename)} data-testid="compare-export-csv">
          Download CSV
        </button>
      ) : null}
      {exportPng ? (
        <button
          type="button"
          onClick={() => target.current && exportPng(target.current, `${filename}.png`)}
          data-testid="compare-export-png"
        >
          Download PNG
        </button>
      ) : null}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Players
// ---------------------------------------------------------------------------

export interface ComparePlayersViewProps {
  sport: FoSport;
  /** Adapted players; null while loading. */
  players: ComparePlayer[] | null;
  /** Site root without the sport (process.env.PAGES_BASE_PATH ?? ''), for search-index.json. */
  siteBase?: string;
  /** App-relative link to one player (opens the player panel), e.g. id => `/players?player=${id}`. */
  playerHref?: (id: string) => string;
  exportCsv?: CsvExporter;
  exportPng?: PngExporter;
  /** Tests: replace the search index fetch. */
  loadIndex?: () => Promise<SearchIndex>;
  /** Short note under the heading (e.g. where the numbers come from). */
  note?: ReactNode;
}

const playerOption = (p: ComparePlayer): CompareOption => ({
  id: p.id,
  label: p.name,
  detail: [p.team, p.position, p.group].filter(Boolean).join(' · ') || undefined,
});

export function ComparePlayersView({
  sport,
  players,
  siteBase,
  playerHref,
  exportCsv,
  exportPng,
  loadIndex,
  note,
}: ComparePlayersViewProps): JSX.Element {
  const { ids, set } = useCompareQuery();
  const index = useSearchIndex(siteBase, loadIndex);
  const { teams } = useMyTeams();
  const shotRef = useRef<HTMLDivElement>(null);

  const byId = useMemo(() => new Map((players ?? []).map((p) => [p.id, p])), [players]);
  const a = ids.a ? byId.get(ids.a) ?? null : null;
  const b = ids.b ? byId.get(ids.b) ?? null : null;

  const followedTeams = useMemo(() => teams.filter((t) => t.sport === sport).map((t) => t.team), [teams, sport]);
  const optionsFor = useCallback(
    (list: ComparePlayer[]) => {
      const base = compareOptions(index, sport, 'pl', list.map(playerOption));
      const teamOf = new Map(list.map((p) => [p.id, p.team ?? '']));
      const rank = new Map(followedTeams.map((t, i) => [t, i]));
      return [...base].sort((x, y) => (rank.get(teamOf.get(x.id) ?? '') ?? 1e9) - (rank.get(teamOf.get(y.id) ?? '') ?? 1e9));
    },
    [index, sport, followedTeams],
  );
  const optionsA = useMemo(() => optionsFor(players ?? []), [optionsFor, players]);
  const optionsB = useMemo(() => optionsFor(compatiblePlayers(players ?? [], a)), [optionsFor, players, a]);

  const missing = players && ((ids.a && !a) || (ids.b && !b));
  const check = a && b ? checkPlayerCompare(a, b) : null;
  const slug = a && b ? compareSlug(sport, a.name, b.name) : '';

  return (
    <div className="fo-cmp" data-testid="compare-players">
      <style dangerouslySetInnerHTML={{ __html: CMP_CSS + COMPARE_CHART_CSS }} />
      {note ? <p className="fo-cmp-muted">{note}</p> : null}
      {players === null ? (
        <p className="fo-cmp-muted" data-testid="compare-loading">
          Loading players…
        </p>
      ) : (
        <div className="fo-cmp-pickers">
          <ComparePicker
            side="a"
            label="First player"
            options={optionsA}
            chosen={a ? playerOption(a) : null}
            onPick={(id) => set({ a: id, b: ids.b && id && byId.get(ids.b) && checkGroup(byId.get(id), byId.get(ids.b)) ? ids.b : null })}
            placeholder="Search players"
          />
          <ComparePicker
            side="b"
            label="Second player"
            options={optionsB}
            chosen={b ? playerOption(b) : null}
            onPick={(id) => set({ a: ids.a, b: id })}
            placeholder={a?.group ? `Search ${a.group.toLowerCase()}s` : 'Search players'}
          />
        </div>
      )}
      {missing ? (
        <p className="fo-cmp-note" data-testid="compare-missing">
          {[ids.a && !a ? ids.a : null, ids.b && !b ? ids.b : null].filter(Boolean).join(' and ')} is not in this
          season&rsquo;s player list. Pick another player above.
        </p>
      ) : null}
      {check && !check.ok ? (
        <p className="fo-cmp-note" data-testid="compare-incompatible" data-reason={check.reason}>
          {check.message}
        </p>
      ) : null}
      {a && b && check?.ok ? (
        <div className="fo-cmp" ref={shotRef} data-testid="compare-result">
          <p className="fo-cmp-summary" data-testid="compare-summary">
            {playerCompareSummary(a, b, check.sharedCategories)}
          </p>
          <div className="fo-cmp-head">
            {([a, b] as const).map((p, i) => (
              <div className="fo-cmp-card" data-side={i === 0 ? 'a' : 'b'} key={p.id} data-testid={`compare-card-${i === 0 ? 'a' : 'b'}`}>
                <strong>
                  {playerHref ? <Link href={playerHref(p.id)}>{p.name}</Link> : p.name}
                </strong>
                <span className="fo-cmp-detail">{[p.team, p.position].filter(Boolean).join(' · ')}</span>
                <span className="fo-cmp-detail">Overall rating</span>
                <span className="big" data-testid={`compare-rating-${i === 0 ? 'a' : 'b'}`}>
                  {formatMeasure(p.overallRating, 'decimal1')}
                </span>
                {p.archetype ? <span>{p.archetype}</span> : null}
              </div>
            ))}
          </div>
          <CompareKey aName={a.name} bName={b.name} />
          <div className="fo-cmp-grid">
            {check.sharedSkills.length > 0 ? (
              <section className="fo-cmp-section" aria-labelledby="fo-cmp-skills">
                <h3 id="fo-cmp-skills">Skill shape</h3>
                {check.sharedSkills.length >= 3 ? (
                  <SkillShapes
                    axes={a.skills.filter((s) => check.sharedSkills.includes(s.key)).map(({ key, label }) => ({ key, label }))}
                    a={a.skills}
                    b={b.skills}
                    aName={a.name}
                    bName={b.name}
                  />
                ) : null}
                <ScoreTable
                  keys={check.sharedSkills}
                  a={a.skills}
                  b={b.skills}
                  aName={a.name}
                  bName={b.name}
                  testId="compare-skills-table"
                />
                <p className="fo-cmp-muted">Each skill is a 0 to 100 score against the league.</p>
              </section>
            ) : null}
            {check.sharedCategories.length > 0 ? (
              <section className="fo-cmp-section" aria-labelledby="fo-cmp-cats">
                <h3 id="fo-cmp-cats">Category scores</h3>
                <PairedBars
                  rows={a.categories
                    .filter((s) => check.sharedCategories.includes(s.key))
                    .map((s) => ({ key: s.key, label: s.label, a: s.value, b: b.categories.find((x) => x.key === s.key)?.value ?? null }))}
                  aName={a.name}
                  bName={b.name}
                  testId="compare-categories"
                />
              </section>
            ) : null}
          </div>
          <RanksTable a={a} b={b} />
          <ExportButtons
            rows={playerCompareRows(a, b, check)}
            columns={COMPARE_CSV_COLUMNS(a.name, b.name)}
            filename={`compare_${slug}`}
            target={shotRef}
            exportCsv={exportCsv}
            exportPng={exportPng}
          />
        </div>
      ) : null}
      {players && (!a || !b) && !missing ? (
        <p className="fo-cmp-muted" data-testid="compare-empty">
          Pick two players to see them side by side.
        </p>
      ) : null}
    </div>
  );
}

function checkGroup(x: ComparePlayer | undefined, y: ComparePlayer | undefined): boolean {
  return !!x && !!y && x.id !== y.id && (x.group ?? null) === (y.group ?? null);
}

function ScoreTable({
  keys,
  a,
  b,
  aName,
  bName,
  testId,
}: {
  keys: string[];
  a: ComparePlayer['skills'];
  b: ComparePlayer['skills'];
  aName: string;
  bName: string;
  testId: string;
}): JSX.Element {
  const mb = new Map(b.map((s) => [s.key, s.value]));
  return (
    <table data-testid={testId}>
      <thead>
        <tr>
          <th scope="col">Skill</th>
          <th scope="col" className="num">{aName}</th>
          <th scope="col" className="num">{bName}</th>
        </tr>
      </thead>
      <tbody>
        {a
          .filter((s) => keys.includes(s.key))
          .map((s) => {
            const va = s.value;
            const vb = mb.get(s.key) ?? null;
            const ra = typeof va === 'number' ? Math.round(va * 10) : null;
            const rb = typeof vb === 'number' ? Math.round(vb * 10) : null;
            return (
              <tr key={s.key}>
                <th scope="row">{s.label}</th>
                <td className="num" data-lead={ra !== null && rb !== null && ra > rb}>
                  {formatMeasure(va, 'decimal1')}
                </td>
                <td className="num" data-lead={ra !== null && rb !== null && rb > ra}>
                  {formatMeasure(vb, 'decimal1')}
                </td>
              </tr>
            );
          })}
      </tbody>
    </table>
  );
}

function RanksTable({ a, b }: { a: ComparePlayer; b: ComparePlayer }): JSX.Element {
  const rows = mergedRanks(a, b);
  return (
    <section className="fo-cmp-section" aria-labelledby="fo-cmp-ranks" data-testid="compare-ranks">
      <h3 id="fo-cmp-ranks">League leader lists</h3>
      {rows.length === 0 ? (
        <p className="fo-cmp-muted">Neither player is in a top-10 leader list this season.</p>
      ) : (
        <>
          <table>
            <thead>
              <tr>
                <th scope="col">List</th>
                <th scope="col" className="num">{a.name}</th>
                <th scope="col" className="num">{b.name}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.key}>
                  <th scope="row">{r.label}</th>
                  <td className="num">{r.a ? `#${r.a}` : '—'}</td>
                  <td className="num">{r.b ? `#${r.b}` : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="fo-cmp-muted">Leader lists publish the top 10 qualified players; a dash means outside the top 10.</p>
        </>
      )}
    </section>
  );
}

// ---------------------------------------------------------------------------
// Teams
// ---------------------------------------------------------------------------

export interface CompareTeamsViewProps {
  sport: FoSport;
  /** Adapted teams; null while loading. */
  teams: CompareTeam[] | null;
  siteBase?: string;
  /** App-relative team page link, e.g. code => `/teams/${code}`. */
  teamHref?: (id: string) => string;
  exportCsv?: CsvExporter;
  exportPng?: PngExporter;
  loadIndex?: () => Promise<SearchIndex>;
  note?: ReactNode;
}

const recordText = (r: CompareTeam['record']) =>
  r ? `${r.wins}-${r.losses}${typeof r.ties === 'number' && r.ties > 0 ? `-${r.ties}` : ''}` : '—';

export function CompareTeamsView({
  sport,
  teams,
  siteBase,
  teamHref,
  exportCsv,
  exportPng,
  loadIndex,
  note,
}: CompareTeamsViewProps): JSX.Element {
  const { ids, set } = useCompareQuery();
  const index = useSearchIndex(siteBase, loadIndex);
  const { teams: followed } = useMyTeams();
  const shotRef = useRef<HTMLDivElement>(null);
  const byId = useMemo(() => new Map((teams ?? []).map((t) => [t.id, t])), [teams]);
  const a = ids.a ? byId.get(ids.a) ?? null : null;
  const b = ids.b ? byId.get(ids.b) ?? null : null;
  const followedCodes = useMemo(() => followed.filter((t) => t.sport === sport).map((t) => t.team), [followed, sport]);
  const options = useMemo(
    () =>
      followedFirst(
        compareOptions(index, sport, 'tm', (teams ?? []).map((t) => ({ id: t.id, label: t.name, detail: t.id }))),
        followedCodes,
      ),
    [index, sport, teams, followedCodes],
  );
  const optionsB = useMemo(() => options.filter((o) => o.id !== ids.a), [options, ids.a]);
  const missing = teams && ((ids.a && !a) || (ids.b && !b));
  const same = a && b && a.id === b.id;
  const slug = a && b ? compareSlug(sport, a.id, b.id) : '';
  const measureKeys = a && b ? a.measures.filter((m) => b.measures.some((x) => x.key === m.key)) : [];

  return (
    <div className="fo-cmp" data-testid="compare-teams">
      <style dangerouslySetInnerHTML={{ __html: CMP_CSS + COMPARE_CHART_CSS }} />
      {note ? <p className="fo-cmp-muted">{note}</p> : null}
      {teams === null ? (
        <p className="fo-cmp-muted" data-testid="compare-loading">
          Loading teams…
        </p>
      ) : (
        <div className="fo-cmp-pickers">
          <ComparePicker
            side="a"
            label="First team"
            options={options}
            chosen={a ? { id: a.id, label: a.name, detail: a.id } : null}
            onPick={(id) => set({ a: id, b: ids.b === id ? null : ids.b })}
            placeholder="Search teams"
          />
          <ComparePicker
            side="b"
            label="Second team"
            options={optionsB}
            chosen={b ? { id: b.id, label: b.name, detail: b.id } : null}
            onPick={(id) => set({ a: ids.a, b: id })}
            placeholder="Search teams"
          />
        </div>
      )}
      {missing ? (
        <p className="fo-cmp-note" data-testid="compare-missing">
          {[ids.a && !a ? ids.a : null, ids.b && !b ? ids.b : null].filter(Boolean).join(' and ')} is not a team
          in this season&rsquo;s data. Pick another team above.
        </p>
      ) : null}
      {same ? (
        <p className="fo-cmp-note" data-testid="compare-incompatible" data-reason="same-team">
          Pick two different teams to compare.
        </p>
      ) : null}
      {a && b && !same ? (
        <div className="fo-cmp" ref={shotRef} data-testid="compare-result">
          <p className="fo-cmp-summary" data-testid="compare-summary">
            {teamCompareSummary(a, b)}
          </p>
          <div className="fo-cmp-head">
            {([a, b] as const).map((t, i) => (
              <div className="fo-cmp-card" data-side={i === 0 ? 'a' : 'b'} key={t.id} data-testid={`compare-card-${i === 0 ? 'a' : 'b'}`}>
                <strong>{teamHref ? <Link href={teamHref(t.id)}>{t.name}</Link> : t.name}</strong>
                <span className="fo-cmp-detail">Record</span>
                <span className="big" data-testid={`compare-record-${i === 0 ? 'a' : 'b'}`}>
                  {recordText(t.record)}
                </span>
                {t.rating ? (
                  <span data-testid={`compare-rating-${i === 0 ? 'a' : 'b'}`}>
                    {t.rating.label}: <strong>{formatMeasure(t.rating.value, t.rating.format)}</strong>
                  </span>
                ) : null}
              </div>
            ))}
          </div>
          {measureKeys.length > 0 ? (
            <section className="fo-cmp-section" aria-labelledby="fo-cmp-measures">
              <h3 id="fo-cmp-measures">Team measures</h3>
              <table data-testid="compare-measures">
                <thead>
                  <tr>
                    <th scope="col">Measure</th>
                    <th scope="col" className="num">{a.name}</th>
                    <th scope="col" className="num">{b.name}</th>
                  </tr>
                </thead>
                <tbody>
                  {measureKeys.map((m) => {
                    const mb = b.measures.find((x) => x.key === m.key)!;
                    const sa = formatMeasure(m.value, m.format);
                    const sb = formatMeasure(mb.value, mb.format);
                    const na = Number(sa.replace(/[^0-9.-]/g, ''));
                    const nb = Number(sb.replace(/[^0-9.-]/g, ''));
                    const comparable = typeof m.value === 'number' && typeof mb.value === 'number' && na !== nb;
                    const aLeads = comparable && na > nb === m.higherIsBetter;
                    return (
                      <tr key={m.key} data-key={m.key}>
                        <th scope="row">
                          {m.label}
                          {m.higherIsBetter ? null : <span className="fo-cmp-muted"> (lower is better)</span>}
                        </th>
                        <td className="num" data-lead={comparable && aLeads}>
                          {sa}
                        </td>
                        <td className="num" data-lead={comparable && !aLeads}>
                          {sb}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
              <p className="fo-cmp-muted">The better figure in each row is in bold.</p>
            </section>
          ) : null}
          <ExportButtons
            rows={teamCompareRows(a, b)}
            columns={COMPARE_CSV_COLUMNS(a.name, b.name)}
            filename={`compare_${slug}`}
            target={shotRef}
            exportCsv={exportCsv}
            exportPng={exportPng}
          />
        </div>
      ) : null}
      {teams && (!a || !b) && !missing ? (
        <p className="fo-cmp-muted" data-testid="compare-empty">
          Pick two teams to see them side by side.
        </p>
      ) : null}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Entry points
// ---------------------------------------------------------------------------

export interface CompareLinkProps {
  /** COMPARE_PLAYERS_PATH or COMPARE_TEAMS_PATH. */
  path: string;
  a: string;
  b?: string | null;
  /** Visible text; defaults to "Compare". */
  children?: ReactNode;
  /** Accessible name when the visible text is short, e.g. "Compare Luka Doncic with another player". */
  label?: string;
  compact?: boolean;
  className?: string;
}

/** A link into Compare with one or both sides filled in. */
export function CompareLink({ path, a, b, children, label, compact, className }: CompareLinkProps): JSX.Element {
  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: LINK_CSS }} />
      <Link
        href={compareHref(path, a, b)}
        className={`fo-cmp-link${className ? ` ${className}` : ''}`}
        data-compact={compact ? 'true' : undefined}
        aria-label={label}
        data-testid="compare-link"
      >
        {children ?? 'Compare'}
      </Link>
    </>
  );
}
