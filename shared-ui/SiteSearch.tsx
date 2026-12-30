'use client';

/**
 * Site search in each sport app's header (front-office#318, SS-2).
 *
 * One shared component for all four apps, reading the index SS-1 (#317) publishes at the
 * site root (`search-index.json`). It behaves like the landing search
 * (front-office assets/landing/search.js):
 *
 * - The header shows a "Search" button. It, or "/" anywhere on the page, opens the search
 *   panel and focuses its box. "/" is left alone while the visitor is typing in a field
 *   (the per-page filters), holds a modifier, or has another dialog open.
 * - The index is fetched the first time the panel opens, never on page load.
 * - Up/Down move through results, Enter opens the highlighted one (the first if none is),
 *   Esc closes the panel and returns focus to the button.
 * - Results are grouped by kind (Teams, Players, Pages) and labelled with their sport;
 *   followed teams (My Teams, #312) come first, then this app's sport, then the others.
 * - Every result is an ordinary link (`<a href>`), so one in another sport opens that app.
 * - Desktop: a panel near the top of the window. Under 768px: a full-width sheet.
 *
 * ARIA 1.2 combobox inside a dialog: input[role=combobox] controls a listbox of options in
 * labelled groups; the highlighted option is aria-activedescendant, so focus stays in the box.
 *
 * `siteBase` is the app's PAGES_BASE_PATH (not its /<sport> basePath): '' at the domain
 * root, '/front-office' on the live site. Styles use only --fo-* tokens, in a scoped
 * <style> block.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useCallback, useEffect, useId, useMemo, useRef, useState, type KeyboardEvent as ReactKeyboardEvent } from 'react';
import { useMyTeams } from './useMyTeams';
import {
  SEARCH_SPORT_LABEL,
  loadSearchIndex,
  searchResultHref,
  searchSite,
  slashBelongsToPage,
  type PreparedEntry,
  type SearchSport,
} from './siteSearchIndex';
import { SettingsButton } from './SettingsPanel';

export interface SiteSearchProps {
  /** This app's sport; its results rank above the other sports'. */
  sport: SearchSport;
  /** Site root without the sport: process.env.PAGES_BASE_PATH ?? ''. */
  siteBase?: string;
  /** Override how the index is loaded (tests). */
  loadIndex?: (siteBase: string) => Promise<PreparedEntry[]>;
  /** Override navigation on Enter (tests). Defaults to window.location.assign. */
  navigate?: (href: string) => void;
}

const SEARCH_CSS = `
.fo-ss{font-family:var(--fo-font-sans);color:var(--fo-text)}
.fo-ss-trigger{display:inline-flex;align-items:center;gap:var(--fo-space-2);min-height:44px;min-width:44px;
  padding:0 var(--fo-space-3);border:1px solid var(--fo-border);border-radius:var(--fo-radius);
  background:var(--fo-surface-raised);color:var(--fo-text-muted);font:inherit;font-size:var(--fo-text-sm);cursor:pointer}
.fo-ss-trigger:hover{color:var(--fo-text);border-color:var(--fo-text-muted)}
.fo-ss-trigger svg{width:1rem;height:1rem;flex:none}
.fo-ss-trigger .fo-ss-word{min-width:8rem;text-align:left}
.fo-ss kbd{font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);padding:0 var(--fo-space-1);
  border:1px solid var(--fo-border);border-radius:var(--fo-radius-sm);background:var(--fo-surface);color:var(--fo-text)}
.fo-ss :focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-accent);outline-offset:2px}
.fo-ss-backdrop{position:fixed;inset:0;z-index:60;background:color-mix(in oklab,var(--fo-surface) 70%,transparent)}
.fo-ss-panel{position:fixed;z-index:61;top:10vh;left:50%;transform:translateX(-50%);box-sizing:border-box;
  width:min(40rem,calc(100vw - 2rem));max-height:80vh;display:flex;flex-direction:column;gap:var(--fo-space-2);
  padding:var(--fo-space-3);background:var(--fo-surface-raised);color:var(--fo-text);
  border:1px solid var(--fo-border);border-radius:var(--fo-radius-lg)}
.fo-ss-label{font-size:var(--fo-text-sm);font-weight:var(--fo-weight-medium)}
.fo-ss-row{display:flex;gap:var(--fo-space-2);align-items:center}
.fo-ss-input{box-sizing:border-box;flex:1;min-width:0;min-height:44px;font:inherit;font-size:var(--fo-text-base);
  padding:var(--fo-space-2) var(--fo-space-3);color:var(--fo-text);background:var(--fo-surface);
  border:1px solid var(--fo-border);border-radius:var(--fo-radius)}
.fo-ss-input::placeholder{color:var(--fo-text-muted);opacity:1}
.fo-ss-close{min-width:44px;min-height:44px;border:1px solid var(--fo-border);border-radius:var(--fo-radius);
  background:transparent;color:var(--fo-text);font:inherit;font-size:var(--fo-text-sm);cursor:pointer}
.fo-ss-status{margin:0;font-size:var(--fo-text-sm);color:var(--fo-text-muted)}
.fo-ss-status:empty{display:none}
.fo-ss-list{overflow-y:auto;min-height:0;border-top:1px solid var(--fo-border)}
.fo-ss-list[hidden]{display:none}
.fo-ss-head{font-size:var(--fo-text-xs);font-weight:var(--fo-weight-bold);text-transform:uppercase;letter-spacing:0.06em;
  color:var(--fo-text-muted);padding:var(--fo-space-2) var(--fo-space-3) var(--fo-space-1)}
.fo-ss-opt{display:flex;align-items:baseline;gap:var(--fo-space-2);padding:var(--fo-space-2) var(--fo-space-3);
  font-size:var(--fo-text-sm);color:var(--fo-text);text-decoration:none;border-left:3px solid transparent;cursor:pointer}
.fo-ss-opt:hover{background:var(--fo-surface)}
.fo-ss-opt[aria-selected="true"]{background:var(--fo-surface);border-left-color:var(--fo-accent)}
.fo-ss-sport{flex:none;font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);font-weight:var(--fo-weight-bold);min-width:3.2em}
.fo-ss-name{min-width:0;overflow-wrap:anywhere}
.fo-ss-sub,.fo-ss-mine{font-size:var(--fo-text-xs);color:var(--fo-text-muted);white-space:nowrap}
.fo-ss-mine{margin-left:auto}
.fo-app-header{display:flex;justify-content:flex-end;align-items:center;gap:var(--fo-space-2);box-sizing:border-box;width:100%;max-width:80rem;
  margin:0 auto;padding:var(--fo-space-2) var(--fo-space-4) 0}
@media (max-width:767.98px){
  .fo-ss-trigger .fo-ss-word{min-width:0}
  .fo-ss-trigger kbd{display:none}
  .fo-ss-panel{top:0;left:0;right:0;transform:none;width:100vw;max-height:100dvh;height:100dvh;
    border-radius:0;border-width:0 0 1px}
}
`;

function SearchIcon(): JSX.Element {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true" focusable="false">
      <circle cx="11" cy="11" r="7" />
      <path d="m20 20-3.5-3.5" />
    </svg>
  );
}

type LoadState = 'idle' | 'loading' | 'ready' | 'error';

export function SiteSearch({ sport, siteBase = '', loadIndex, navigate }: SiteSearchProps): JSX.Element {
  const { teams } = useMyTeams();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');
  const [active, setActive] = useState(-1);
  const [prepared, setPrepared] = useState<PreparedEntry[] | null>(null);
  const [loadState, setLoadState] = useState<LoadState>('idle');
  const uid = useId().replace(/:/g, '');
  const panelId = `fo-ss-panel-${uid}`;
  const inputId = `fo-ss-input-${uid}`;
  const listId = `fo-ss-list-${uid}`;
  const triggerRef = useRef<HTMLButtonElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);

  const load = useCallback(() => {
    if (prepared || loadState === 'loading') return;
    setLoadState('loading');
    (loadIndex ?? ((b: string) => loadSearchIndex(b)))(siteBase)
      .then((rows) => {
        setPrepared(rows);
        setLoadState('ready');
      })
      .catch(() => setLoadState('error'));
  }, [prepared, loadState, loadIndex, siteBase]);

  const openSearch = useCallback(() => {
    setOpen(true);
  }, []);

  const closeSearch = useCallback((returnFocus: boolean) => {
    setOpen(false);
    setQuery('');
    setActive(-1);
    if (returnFocus) triggerRef.current?.focus();
  }, []);

  // Focus the box and start the first fetch when the panel opens.
  useEffect(() => {
    if (!open) return;
    inputRef.current?.focus();
    load();
    // load is stable enough here: only the open transition matters.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  // "/" opens the search, unless the page is using the key.
  useEffect(() => {
    const onKey = (ev: KeyboardEvent) => {
      if (open || slashBelongsToPage(ev)) return;
      if (document.querySelector('[aria-modal="true"]')) return;
      ev.preventDefault();
      openSearch();
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [open, openSearch]);

  const groups = useMemo(
    () => (prepared && query.trim() ? searchSite(prepared, query, teams, sport) : []),
    [prepared, query, teams, sport],
  );
  const flat = useMemo(() => groups.flatMap((g) => g.items), [groups]);
  const count = flat.length;

  useEffect(() => setActive(-1), [query]);

  useEffect(() => {
    if (active < 0) return;
    const el = document.getElementById(`${listId}-o${active}`);
    el?.scrollIntoView?.({ block: 'nearest' });
  }, [active, listId]);

  const href = (i: number) => searchResultHref(flat[i].e, siteBase);
  const go = (url: string) => (navigate ?? ((u: string) => window.location.assign(u)))(url);

  const onInputKey = (ev: ReactKeyboardEvent<HTMLInputElement>) => {
    if (ev.key === 'ArrowDown' || ev.key === 'Down') {
      if (count) setActive((a) => (a + 1 >= count ? 0 : a + 1));
      ev.preventDefault();
    } else if (ev.key === 'ArrowUp' || ev.key === 'Up') {
      if (count) setActive((a) => (a <= 0 ? count - 1 : a - 1));
      ev.preventDefault();
    } else if (ev.key === 'Enter') {
      if (count) go(href(active >= 0 ? active : 0));
      ev.preventDefault();
    }
  };

  // Esc closes; Tab stays inside the panel while it is open.
  const onPanelKey = (ev: ReactKeyboardEvent<HTMLDivElement>) => {
    if (ev.key === 'Escape' || ev.key === 'Esc') {
      ev.preventDefault();
      ev.stopPropagation();
      closeSearch(true);
    } else if (ev.key === 'Tab' && panelRef.current) {
      const items = Array.from(
        panelRef.current.querySelectorAll<HTMLElement>('input, button, [href]:not([tabindex="-1"])'),
      );
      if (!items.length) return;
      const first = items[0];
      const last = items[items.length - 1];
      if (ev.shiftKey && document.activeElement === first) {
        ev.preventDefault();
        last.focus();
      } else if (!ev.shiftKey && document.activeElement === last) {
        ev.preventDefault();
        first.focus();
      }
    }
  };

  let status = '';
  if (open) {
    if (loadState === 'loading') status = 'Loading search.';
    else if (loadState === 'error') status = 'Search is not available right now.';
    else if (prepared && query.trim())
      status = count
        ? `${count} ${count === 1 ? 'result' : 'results'}. Use the up and down arrows to choose, Enter to open.`
        : 'No matches.';
  }

  let n = 0;
  return (
    <div className="fo-ss" data-testid="site-search">
      <style dangerouslySetInnerHTML={{ __html: SEARCH_CSS }} />
      <button
        ref={triggerRef}
        type="button"
        className="fo-ss-trigger"
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        aria-keyshortcuts="/"
        aria-label="Search teams, players and pages"
        data-testid="site-search-open"
        onClick={openSearch}
      >
        <SearchIcon />
        <span className="fo-ss-word">Search</span>
        <kbd aria-hidden="true">/</kbd>
      </button>
      {open && (
        <>
          <div className="fo-ss-backdrop" data-testid="site-search-backdrop" onClick={() => closeSearch(true)} />
          <div
            ref={panelRef}
            id={panelId}
            className="fo-ss-panel"
            role="dialog"
            aria-modal="true"
            aria-label="Search Front Office"
            data-testid="site-search-panel"
            onKeyDown={onPanelKey}
          >
            <label className="fo-ss-label" htmlFor={inputId}>
              Search teams, players and pages in all four sports
            </label>
            <div className="fo-ss-row">
              <input
                ref={inputRef}
                id={inputId}
                className="fo-ss-input"
                type="text"
                role="combobox"
                aria-autocomplete="list"
                aria-expanded={count > 0}
                aria-controls={listId}
                aria-activedescendant={active >= 0 ? `${listId}-o${active}` : undefined}
                autoComplete="off"
                autoCorrect="off"
                autoCapitalize="off"
                spellCheck={false}
                placeholder={`Try a ${SEARCH_SPORT_LABEL[sport]} team, a player or a page`}
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                onKeyDown={onInputKey}
              />
              <button type="button" className="fo-ss-close" onClick={() => closeSearch(true)}>
                Close
              </button>
            </div>
            <p className="fo-ss-status" role="status" aria-live="polite">
              {status}
            </p>
            <div id={listId} className="fo-ss-list" role="listbox" aria-label="Search results" hidden={!count}>
              {groups.map((g) => (
                <div key={g.kind} role="group" aria-label={g.label}>
                  <div className="fo-ss-head" aria-hidden="true">
                    {g.label}
                  </div>
                  {g.items.map((it) => {
                    const i = n++;
                    const e = it.e;
                    return (
                      <a
                        key={`${e.s}:${e.k}:${e.u}`}
                        id={`${listId}-o${i}`}
                        className="fo-ss-opt"
                        role="option"
                        aria-selected={i === active}
                        tabIndex={-1}
                        href={searchResultHref(e, siteBase)}
                        data-sport={e.s}
                        data-kind={e.k}
                        onMouseDown={(ev) => ev.preventDefault()}
                      >
                        <span className="fo-ss-sport">{SEARCH_SPORT_LABEL[e.s]}</span>
                        <span className="fo-ss-name">{e.l}</span>
                        {e.x ? <span className="fo-ss-sub">{e.x}</span> : null}
                        {it.followed ? <span className="fo-ss-mine">Following</span> : null}
                      </a>
                    );
                  })}
                </div>
              ))}
            </div>
          </div>
        </>
      )}
    </div>
  );
}

/** The app header: one row above the page, holding the site search and the settings gear. */
export function SiteSearchHeader(props: SiteSearchProps): JSX.Element {
  return (
    <header className="fo-app-header" data-testid="app-header">
      <SiteSearch {...props} />
      <SettingsButton siteBase={props.siteBase} />
    </header>
  );
}

export default SiteSearch;
