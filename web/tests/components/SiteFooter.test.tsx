// @vitest-environment jsdom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { SiteFooter } from '../../components/fo-shared/SiteFooter';
import type { HubConfig } from '../../components/fo-shared/hubConfig';

/**
 * Shared site footer (NBA_analytics#645). SYNCED FILE: source front-office/shared-ui/_test/,
 * copied by front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * The config and table below are invented (only their shape matters), so a sport moving a
 * hub's first tab never breaks this test.
 */
const IDS = ['today', 'standings-playoffs', 'players', 'roster-payroll', 'model'] as const;
const NAMES = ['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model'];
const config: HubConfig = {
  sport: 'nba',
  sportColor: 'var(--fo-accent)',
  homeHref: '/',
  hubs: IDS.map((id, i) => ({
    id,
    label: NAMES[i],
    icon: 'x',
    tabs: [
      { label: 'first', href: i === 1 ? '/' : `/own-${id}` },
      { label: 'second', href: `/own-${id}-2` },
    ],
  })),
};
const rows = (tag: string) => IDS.map((id, i) => ({ id, label: NAMES[i], path: i === 1 ? '/' : `/${tag}-${id}` }));
const TABLE = { hubs: { nfl: rows('f'), nba: rows('stale'), wnba: rows('w'), mlb: rows('m') } };

const fetchMock = vi.fn();
const media = (desktop: boolean) =>
  vi.stubGlobal('matchMedia', (q: string) => ({ matches: desktop && q.includes('min-width'), media: q }));
const ok = () => fetchMock.mockResolvedValue({ ok: true, json: async () => TABLE });

beforeEach(() => {
  fetchMock.mockReset();
  vi.stubGlobal('fetch', fetchMock);
  media(false);
  ok();
});
afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

const button = (name: string) => screen.getByRole('button', { name });
const panel = (name: string) => document.getElementById(button(name).getAttribute('aria-controls')!)!;
const hrefs = (el: Element) => [...el.querySelectorAll('a')].map((a) => a.getAttribute('href'));
// act() lets the mocked fetch settle before the test looks.
const draw = async (siteBase = '/front-office', children?: React.ReactNode) => {
  await act(async () => {
    render(
      <SiteFooter config={config} siteBase={siteBase}>
        {children}
      </SiteFooter>,
    );
  });
};

describe('SiteFooter', () => {
  it('is one footer landmark with the sentence and the four links', async () => {
    await draw();
    expect(screen.getAllByRole('contentinfo')).toHaveLength(1);
    expect(
      screen.getByText('Front Office forecasts NBA, NFL, WNBA and MLB games, shows its reasoning, and keeps score on itself.'),
    ).toBeTruthy();
    const about = screen.getByRole('navigation', { name: 'About this site' });
    expect([...about.querySelectorAll('a')].map((a) => [a.textContent, a.getAttribute('href')])).toEqual([
      ['Start here', '/front-office/guide/'],
      ['How the models work', '/front-office/how-it-works/'],
      ['For AI agents', '/front-office/llms.txt'],
      ['Source code', 'https://github.com/kailot-harris/front-office'],
    ]);
  });

  it('has no date line', async () => {
    await draw();
    expect(screen.getByRole('contentinfo').textContent).not.toMatch(/\b(19|20)\d\d\b|updated|daily|weekly/i);
  });

  it('lists a button per sport and starts with everything closed on a phone', async () => {
    await draw();
    const map = screen.getByRole('navigation', { name: 'Site map' });
    expect([...map.querySelectorAll('button')].map((b) => b.textContent)).toEqual(['NFL', 'NBA', 'WNBA', 'MLB']);
    for (const s of ['NFL', 'NBA', 'WNBA', 'MLB']) {
      expect(button(s).getAttribute('aria-expanded')).toBe('false');
      expect(panel(s).hidden).toBe(true);
    }
  });

  it('starts with the current sport open on desktop, and opens one sport at a time', async () => {
    media(true);
    await draw();
    expect(button('NBA').getAttribute('aria-expanded')).toBe('true');
    expect(panel('NBA').hidden).toBe(false);
    fireEvent.click(button('MLB'));
    expect(panel('MLB').hidden).toBe(false);
    expect(panel('NBA').hidden).toBe(true);
    fireEvent.click(button('MLB'));
    expect(panel('MLB').hidden).toBe(true);
  });

  it('links the current sport from its own config, not the table', async () => {
    await draw();
    expect(hrefs(panel('NBA'))).toEqual([
      '/front-office/nba/',
      '/front-office/nba/own-today/',
      '/front-office/nba/',
      '/front-office/nba/own-players/',
      '/front-office/nba/own-roster-payroll/',
      '/front-office/nba/own-model/',
    ]);
  });

  it('links the other sports from nav/switcher.json under the site base', async () => {
    await draw();
    expect(fetchMock).toHaveBeenCalledWith('/front-office/nav/switcher.json');
    expect(hrefs(panel('WNBA'))).toEqual([
      '/front-office/wnba/',
      '/front-office/wnba/w-today/',
      '/front-office/wnba/',
      '/front-office/wnba/w-players/',
      '/front-office/wnba/w-roster-payroll/',
      '/front-office/wnba/w-model/',
    ]);
    expect(panel('WNBA').textContent).toContain('Roster & Payroll');
  });

  it('works with an empty site base', async () => {
    await draw('');
    expect(hrefs(panel('MLB'))[0]).toBe('/mlb/');
    expect(screen.getByText('Start here').getAttribute('href')).toBe('/guide/');
  });

  it.each([
    ['the request fails', () => fetchMock.mockRejectedValue(new Error('offline'))],
    ['the file is missing', () => fetchMock.mockResolvedValue({ ok: false, text: async () => 'Not found' })],
    ['the file has no hubs block', () => fetchMock.mockResolvedValue({ ok: true, json: async () => ({}) })],
  ])('still links every sport home when %s', async (_, arrange) => {
    arrange();
    await draw();
    expect(fetchMock).toHaveBeenCalled();
    expect(hrefs(panel('WNBA'))).toEqual(['/front-office/wnba/']);
    expect(hrefs(panel('NBA'))).toHaveLength(6);
  });

  // A body nobody reads keeps the browser's request open, so the page never goes idle.
  it.each([
    ['a 404 page', '<h1>Not found</h1>', 404],
    ['a server error', 'oops', 500],
    ['invalid JSON', '<h1>Hello</h1>', 200],
    ['JSON without a hubs block', '{}', 200],
  ])('reads the answer to its end and links every sport home for %s', async (_, body, status) => {
    const answer = new Response(body, { status });
    fetchMock.mockResolvedValue(answer);
    await draw();
    await waitFor(() => expect(answer.bodyUsed).toBe(true));
    for (const s of ['NFL', 'WNBA', 'MLB']) expect(hrefs(panel(s))).toEqual([`/front-office/${s.toLowerCase()}/`]);
  });

  it('shows the two keyboard hints and keeps whatever it is given (the theme strip)', async () => {
    await draw('', <div data-testid="strip" />);
    const footer = screen.getByRole('contentinfo');
    expect([...footer.querySelectorAll('kbd')].map((k) => k.textContent)).toEqual(['/', 'Esc']);
    expect(footer.textContent).toContain('Search');
    expect(footer.textContent).toContain('Close panel');
    expect(footer.contains(screen.getByTestId('strip'))).toBe(true);
  });

  it('styles none of what it is given (the theme strip has its own buttons)', async () => {
    await draw(
      '',
      <div data-testid="strip">
        <div>
          <button type="button" aria-expanded="true">
            theme
          </button>
          <a href="#x">x</a>
          <ul>
            <li>one</li>
          </ul>
          <p>words</p>
          <span hidden>gone</span>
        </div>
      </div>,
    );
    const strip = screen.getByTestId('strip');
    const inside = [strip, ...strip.querySelectorAll('*')];
    const css = screen.getByRole('contentinfo').querySelector('style')!.textContent!;
    const selectors = css
      .replace(/@media[^{]*\{/g, '')
      .split('}')
      .map((rule) => rule.split('{')[0].trim())
      .filter(Boolean)
      .flatMap((list) => list.split(','))
      .map((sel) => sel.replace(/:(hover|focus-visible)/g, '').trim());
    expect(selectors.length).toBeGreaterThan(10);
    expect(selectors.filter((sel) => inside.some((el) => el.matches(sel)))).toEqual([]);
  });
});
