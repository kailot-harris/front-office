// @vitest-environment jsdom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { SiteSearch, SiteSearchHeader } from '../../components/fo-shared/SiteSearch';
import {
  prepareSearchIndex,
  searchIndexUrl,
  searchResultHref,
  searchSite,
  slashBelongsToPage,
  type SearchEntry,
} from '../../components/fo-shared/siteSearchIndex';

/**
 * Site search in the app header (front-office#318, SS-2). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 *
 * Entries are copied from the published search-index.json (labels, codes and URLs as
 * tools/build_search_index.mjs writes them).
 */
const ENTRIES: SearchEntry[] = [
  { s: 'nba', k: 'tm', l: 'Boston Celtics', x: 'BOS', u: 'nba/teams/BOS/' },
  { s: 'nfl', k: 'tm', l: 'Atlanta Falcons', x: 'ATL', u: 'nfl/teams/ATL/' },
  { s: 'nba', k: 'tm', l: 'Atlanta Hawks', x: 'ATL', u: 'nba/teams/ATL/' },
  { s: 'wnba', k: 'tm', l: 'Atlanta Dream', x: 'ATL', u: 'wnba/teams/ATL/' },
  { s: 'nba', k: 'pl', l: 'Luka Doncic', x: 'LAL · G', u: 'nba/players/?player=3945274' },
  { s: 'wnba', k: 'pl', l: "A'ja Wilson", x: 'LV · C', u: 'wnba/players/?player=3149391' },
  { s: 'nba', k: 'pg', l: 'Payroll & Cap', x: 'Roster & Payroll', u: 'nba/cap-sheet/' },
  { s: 'mlb', k: 'pg', l: 'Payroll & Cap', x: 'Roster & Payroll', u: 'mlb/cap-sheet/' },
  { s: 'wnba', k: 'pg', l: 'Payroll & Cap', x: 'Roster & Payroll', u: 'wnba/cap-sheet/' },
];
const PREPARED = prepareSearchIndex({ v: 1, at: '2026-12-09T16:00:00Z', e: ENTRIES });

const labels = (sport: 'nba' | 'wnba' | undefined, q: string, followed = []) =>
  searchSite(PREPARED, q, followed, sport).map((g) => [g.label, g.items.map((i) => `${i.e.s}:${i.e.l}`)]);

describe('siteSearch (pure)', () => {
  it('groups by kind in the landing order: Teams, Players, Pages', () => {
    expect(searchSite(PREPARED, 'a', [], 'nba').map((g) => g.label)).toEqual(['Teams', 'Players', 'Pages']);
  });

  it('ranks the current sport above the others, and keeps the landing order without one', () => {
    expect(labels('nba', 'atlanta')).toEqual([['Teams', ['nba:Atlanta Hawks', 'wnba:Atlanta Dream', 'nfl:Atlanta Falcons']]]);
    expect(labels('wnba', 'atlanta')).toEqual([['Teams', ['wnba:Atlanta Dream', 'nba:Atlanta Hawks', 'nfl:Atlanta Falcons']]]);
    // Landing order: score, then shorter label, then alphabetical.
    expect(labels(undefined, 'atlanta')).toEqual([['Teams', ['wnba:Atlanta Dream', 'nba:Atlanta Hawks', 'nfl:Atlanta Falcons']]]);
    expect(labels('wnba', 'payroll')).toEqual([['Pages', ['wnba:Payroll & Cap', 'nba:Payroll & Cap', 'mlb:Payroll & Cap']]]);
  });

  it('puts followed teams first, before the current sport', () => {
    const followed = [{ sport: 'nfl' as const, team: 'ATL' }];
    const groups = searchSite(PREPARED, 'atlanta', followed, 'nba');
    expect(groups[0].items.map((i) => [i.e.s, i.followed])).toEqual([
      ['nfl', true],
      ['nba', false],
      ['wnba', false],
    ]);
  });

  it('ignores accents and matches the sport name and team code', () => {
    expect(labels('nba', 'dončić')).toEqual([['Players', ['nba:Luka Doncic']]]);
    expect(labels('nba', 'wnba atl')).toEqual([['Teams', ['wnba:Atlanta Dream']]]);
  });

  it('builds the index URL and result links from the site root', () => {
    expect(searchIndexUrl('')).toBe('/search-index.json');
    expect(searchIndexUrl('/front-office')).toBe('/front-office/search-index.json');
    expect(searchResultHref(ENTRIES[1], '/front-office')).toBe('/front-office/nfl/teams/ATL/');
    expect(searchResultHref(ENTRIES[4], '')).toBe('/nba/players/?player=3945274');
  });

  it('leaves "/" to text fields, modifiers and other handlers', () => {
    const input = document.createElement('input');
    const div = document.createElement('div');
    expect(slashBelongsToPage({ key: '/', target: input })).toBe(true);
    expect(slashBelongsToPage({ key: '/', target: document.createElement('textarea') })).toBe(true);
    expect(slashBelongsToPage({ key: '/', target: document.createElement('select') })).toBe(true);
    expect(slashBelongsToPage({ key: '/', target: div, ctrlKey: true })).toBe(true);
    expect(slashBelongsToPage({ key: '/', target: div, defaultPrevented: true })).toBe(true);
    expect(slashBelongsToPage({ key: 'a', target: div })).toBe(true);
    expect(slashBelongsToPage({ key: '/', target: div })).toBe(false);
  });
});

describe('SiteSearch', () => {
  let loads = 0;
  const loadIndex = () => {
    loads++;
    return Promise.resolve(PREPARED);
  };
  beforeEach(() => {
    loads = 0;
    window.localStorage.clear();
  });
  afterEach(() => cleanup());

  async function openWithSlash() {
    await act(async () => {
      fireEvent.keyDown(document.body, { key: '/' });
    });
    return screen.getByRole('combobox');
  }

  it('renders only the button until opened, and fetches nothing on load', () => {
    render(<SiteSearchHeader sport="nba" loadIndex={loadIndex} />);
    expect(screen.getByRole('banner')).toBeTruthy();
    expect(screen.getByRole('button', { name: /search/i }).getAttribute('aria-expanded')).toBe('false');
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(loads).toBe(0);
  });

  it('opens on "/", focuses the box and loads the index once', async () => {
    render(<SiteSearch sport="nba" loadIndex={loadIndex} />);
    const box = await openWithSlash();
    expect(document.activeElement).toBe(box);
    expect(screen.getByRole('dialog', { name: 'Search Front Office' })).toBeTruthy();
    expect(loads).toBe(1);
  });

  it('does not open on "/" typed in another field', async () => {
    render(
      <>
        <input aria-label="Filter players" />
        <SiteSearch sport="nba" loadIndex={loadIndex} />
      </>,
    );
    const filter = screen.getByLabelText('Filter players');
    filter.focus();
    await act(async () => {
      fireEvent.keyDown(filter, { key: '/' });
    });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('shows grouped, sport-labelled links; arrows move, Enter opens, Esc closes', async () => {
    const went: string[] = [];
    render(<SiteSearch sport="nba" siteBase="/front-office" loadIndex={loadIndex} navigate={(u) => went.push(u)} />);
    const box = await openWithSlash();
    await act(async () => {
      fireEvent.change(box, { target: { value: 'atlanta' } });
    });
    const group = screen.getByRole('group', { name: 'Teams' });
    const options = screen.getAllByRole('option');
    expect(options.map((o) => o.getAttribute('href'))).toEqual([
      '/front-office/nba/teams/ATL/',
      '/front-office/wnba/teams/ATL/',
      '/front-office/nfl/teams/ATL/',
    ]);
    expect(group.contains(options[0])).toBe(true);
    expect(options[1].textContent).toContain('WNBA');
    expect(box.getAttribute('aria-expanded')).toBe('true');

    fireEvent.keyDown(box, { key: 'ArrowDown' });
    fireEvent.keyDown(box, { key: 'ArrowDown' });
    expect(box.getAttribute('aria-activedescendant')).toBe(options[1].id);
    expect(options[1].getAttribute('aria-selected')).toBe('true');
    fireEvent.keyDown(box, { key: 'ArrowUp' });
    fireEvent.keyDown(box, { key: 'ArrowUp' });
    expect(box.getAttribute('aria-activedescendant')).toBe(options[2].id);
    fireEvent.keyDown(box, { key: 'Enter' });
    expect(went).toEqual(['/front-office/nfl/teams/ATL/']);

    fireEvent.keyDown(box, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(document.activeElement).toBe(screen.getByRole('button', { name: /search/i }));
  });

  it('marks followed teams and lists them first', async () => {
    window.localStorage.setItem('fo-teams', JSON.stringify({ v: 1, teams: [{ sport: 'wnba', team: 'ATL' }] }));
    render(<SiteSearch sport="nba" loadIndex={loadIndex} />);
    const box = await openWithSlash();
    await act(async () => {
      fireEvent.change(box, { target: { value: 'atlanta' } });
    });
    const first = screen.getAllByRole('option')[0];
    expect(first.getAttribute('href')).toBe('/wnba/teams/ATL/');
    expect(first.textContent).toContain('Following');
  });

  it('says so when nothing matches or the index cannot load', async () => {
    render(<SiteSearch sport="nba" loadIndex={() => Promise.reject(new Error('HTTP 404'))} />);
    await openWithSlash();
    expect(screen.getByRole('status').textContent).toBe('Search is not available right now.');
    cleanup();
    render(<SiteSearch sport="nba" loadIndex={loadIndex} />);
    const box = await openWithSlash();
    await act(async () => {
      fireEvent.change(box, { target: { value: 'zzzz' } });
    });
    expect(screen.getByRole('status').textContent).toBe('No matches.');
    expect(screen.queryAllByRole('option')).toHaveLength(0);
  });
});
