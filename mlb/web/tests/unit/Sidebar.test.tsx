/**
 * Sidebar hub navigation (front-office#270 / #280): home link plus the 5 hubs, by name
 * only, the same in the desktop panel, the phone drawer and the collapsed icon rail.
 */
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Sidebar } from '@/components/Sidebar';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

let mockPathname = '/';
vi.mock('next/navigation', () => ({ usePathname: () => mockPathname }));

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const HUBS = ['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model'];
const KEY = 'fo-sidebar-collapsed';

let host: HTMLDivElement;
let root: Root;

const mount = (pathname = '/') => {
  mockPathname = pathname;
  act(() => {
    root.render(<Sidebar />);
  });
};
const q = (id: string) => host.querySelector<HTMLElement>(`[data-testid="${id}"]`);
const click = (el: HTMLElement | null) => {
  expect(el).not.toBeNull();
  act(() => {
    el!.click();
  });
};
const openDrawer = () => click(host.querySelector<HTMLElement>('[aria-label="Toggle navigation menu"]'));
const hubLinks = (scope: Element) =>
  Array.from(scope.querySelectorAll<HTMLAnchorElement>('nav[aria-label="Main navigation"] a[data-hub]'));
const aside = () => host.querySelector('aside')!;

beforeEach(() => {
  window.localStorage.clear();
  host = document.createElement('div');
  document.body.appendChild(host);
  root = createRoot(host);
});

afterEach(() => {
  act(() => root.unmount());
  host.remove();
});

describe('Sidebar hub navigation (front-office#280)', () => {
  it('shows the sport home link and the 5 hubs in order, with no groups, badges or descriptions', () => {
    mount('/');
    const home = aside().querySelector('[data-testid="sport-home-link"]');
    expect(home?.getAttribute('href')).toBe('/');
    expect(home?.hasAttribute('aria-label')).toBe(false);
    const links = hubLinks(aside());
    expect(links.map((a) => a.textContent?.trim())).toEqual(HUBS);
    expect(links.map((a) => a.getAttribute('href'))).toEqual(['/matchups', '/', '/players', '/cap-sheet', '/diagnostics']);
    expect(aside().querySelectorAll('button[aria-expanded]')).toHaveLength(0);
    for (const a of links) expect(a.querySelectorAll('p, small')).toHaveLength(0);
  });

  it.each([
    ['/', 'Standings & Playoffs'],
    ['/methodology/', 'Standings & Playoffs'],
    ['/teams/', 'Standings & Playoffs'],
    ['/postseason/', 'Standings & Playoffs'],
    ['/matchups/', 'Today'],
    ['/players/', 'Players'],
    ['/spatial/', 'Players'],
    ['/rotation-bullpen/', 'Players'],
    ['/offseason/', 'Roster & Payroll'],
    ['/retrospective/', 'Model'],
    ['/gallery/', 'Model'],
  ])('marks the hub of %s (%s) as current', (path, hub) => {
    mount(path);
    const active = hubLinks(aside()).filter((a) => a.getAttribute('aria-current') === 'page');
    expect(active.map((a) => a.textContent?.trim())).toEqual([hub]);
  });

  it('renders the same hubs in the mobile drawer', () => {
    mount('/');
    openDrawer();
    const drawer = host.querySelector('[role="dialog"]')!;
    expect(hubLinks(drawer).map((a) => a.textContent?.trim())).toEqual(HUBS);
  });
});

describe('Sidebar Front Office home link (front-office #220)', () => {
  it('is the first link in the desktop sidebar, never aria-current, followed by the MLB home link', () => {
    mount('/');
    const first = aside().querySelector('a')!;
    expect(first.textContent).toContain('Front Office home');
    expect(first.getAttribute('href')).toBe('/front-office/');
    expect(first.hasAttribute('aria-current')).toBe(false);
    const hrefs = Array.from(aside().querySelectorAll('a'))
      .filter((a) => !a.closest('nav[aria-label="Switch sport"]'))
      .map((a) => a.getAttribute('href'));
    expect(hrefs.slice(0, 3)).toEqual(['/front-office/', '/', '/matchups']);
  });

  it('is the first link in the phone drawer', () => {
    mount('/');
    openDrawer();
    const first = host.querySelector('[role="dialog"] a')!;
    expect(first.textContent).toContain('Front Office home');
    expect(first.getAttribute('href')).toBe('/front-office/');
    expect(host.querySelectorAll('a[href="/front-office/"]')).toHaveLength(2);
  });
});

describe('Sidebar icon set', () => {
  it('gives every hub its icon-set icon (the icon of its first page)', () => {
    mount('/');
    const links = hubLinks(aside());
    expect(links).toHaveLength(SPORT_CONFIG.hubs.length);
    for (const a of links) expect(a.querySelector('svg.fo-lucide')).not.toBeNull();
    expect(links.map((a) => a.querySelector('svg.fo-icon')?.getAttribute('data-ic'))).toEqual(
      SPORT_CONFIG.hubs.map((h) => h.icon),
    );
  });
});

describe('Sidebar footer badge', () => {
  it('shows no "verified" badge in the desktop sidebar or the mobile drawer', () => {
    mount('/');
    openDrawer();
    expect(host.querySelector('[role="dialog"]')).not.toBeNull();
    expect(host.textContent).not.toContain('18-Stage DAG Active');
    expect(host.textContent).not.toContain('Walk-Forward Verified');
  });
});

describe('Sidebar collapse to an icon rail (desktop)', () => {
  it('collapses to one icon per hub with the hub name as tooltip, and expands again', () => {
    mount('/matchups/');
    expect(q('sidebar-rail')).toBeNull();
    click(q('sidebar-collapse'));

    const rail = q('sidebar-rail');
    expect(rail).not.toBeNull();
    expect(host.querySelectorAll('aside')).toHaveLength(1);
    const links = Array.from(rail!.querySelectorAll('nav a'));
    expect(links.map((a) => a.getAttribute('aria-label'))).toEqual(HUBS);
    expect(links.map((a) => a.getAttribute('title'))).toEqual(HUBS);
    const active = links.filter((a) => a.getAttribute('aria-current') === 'page');
    expect(active.map((a) => a.getAttribute('aria-label'))).toEqual(['Today']);
    expect(window.localStorage.getItem(KEY)).toBe('1');

    click(q('sidebar-expand'));
    expect(q('sidebar-rail')).toBeNull();
    expect(q('sidebar-collapse')).not.toBeNull();
    expect(window.localStorage.getItem(KEY)).toBe('0');
  });

  it('remembers the collapsed state across reloads', () => {
    window.localStorage.setItem(KEY, '1');
    mount('/');
    expect(q('sidebar-rail')).not.toBeNull();
  });

  it('does not put a collapse button in the phone drawer', () => {
    mount('/');
    openDrawer();
    expect(host.querySelector('[role="dialog"]')).not.toBeNull();
    expect(host.querySelectorAll('[data-testid="sidebar-collapse"]')).toHaveLength(1);
  });
});
