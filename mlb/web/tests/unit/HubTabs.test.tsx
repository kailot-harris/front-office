/**
 * Hub tab bar (front-office#280): every old page is a tab of its hub, sub-pages mark
 * their parent tab, and a single-tab hub (MLB's Today) shows no bar.
 */
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { HubTabBar, HubTabs } from '@/components/fo-shared/HubTabs';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

let mockPathname = '/';
vi.mock('next/navigation', () => ({ usePathname: () => mockPathname }));

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let host: HTMLDivElement;
let root: Root;
const renderEl = (el: JSX.Element) => {
  act(() => {
    root.render(el);
  });
};

beforeEach(() => {
  mockPathname = '/';
  host = document.createElement('div');
  document.body.appendChild(host);
  root = createRoot(host);
});

afterEach(() => {
  act(() => root.unmount());
  host.remove();
});

const cases: [string, string, string][] = [
  ['/', 'standings-playoffs', 'Standings'],
  ['/methodology/', 'standings-playoffs', 'Standings'],
  ['/teams/', 'standings-playoffs', 'Teams'],
  ['/playoffs/', 'standings-playoffs', 'Playoff Simulator'],
  ['/postseason/', 'standings-playoffs', 'Postseason'],
  ['/players/', 'players', 'Ratings'],
  ['/player-dna/', 'players', 'Play Style'],
  ['/clutch/', 'players', 'Clutch'],
  ['/spatial/', 'players', 'Spatial Charts'],
  ['/rotation-bullpen/', 'players', 'Rotation & Bullpen'],
  ['/cap-sheet/', 'roster-payroll', 'Payroll & Cap'],
  ['/offseason/', 'roster-payroll', 'Offseason'],
  ['/coaches/', 'roster-payroll', 'Coaching'],
  ['/diagnostics/', 'model', 'Diagnostics'],
  ['/variants/', 'model', 'Variants'],
  ['/retrospective/', 'model', 'Retrospective'],
  ['/gallery/', 'model', 'Gallery'],
];

describe('HubTabBar', () => {
  it.each(cases)('%s shows the %s hub with %s active', (path, hubId, tab) => {
    mockPathname = path;
    renderEl(<HubTabBar config={SPORT_CONFIG} />);
    const bar = host.querySelector('[data-testid="hub-tabs"]');
    expect(bar?.getAttribute('data-hub')).toBe(hubId);
    const current = Array.from(bar!.querySelectorAll('a')).filter((a) => a.getAttribute('aria-current') === 'page');
    expect(current.map((a) => a.textContent)).toEqual([tab]);
  });

  it('lists every tab of the hub in config order', () => {
    mockPathname = '/players/';
    renderEl(<HubTabBar config={SPORT_CONFIG} />);
    const hub = SPORT_CONFIG.hubs.find((h) => h.id === 'players')!;
    const hrefs = Array.from(host.querySelectorAll('[data-testid="hub-tabs"] a')).map((a) => a.getAttribute('href'));
    expect(hrefs).toEqual(hub.tabs.map((t) => t.href));
  });

  it('shows no bar on Matchups, the only tab of Today', () => {
    mockPathname = '/matchups/';
    renderEl(<HubTabBar config={SPORT_CONFIG} />);
    expect(host.innerHTML).toBe('');
  });

  it('renders nothing for a hub with one tab', () => {
    renderEl(
      <HubTabs hub={{ id: 'model', label: 'Model', icon: 'x', tabs: [{ label: 'Only', href: '/only' }] }} activeHref="/only" />,
    );
    expect(host.innerHTML).toBe('');
  });

  it('renders nothing on a path outside every hub', () => {
    mockPathname = '/not-a-page/';
    renderEl(<HubTabBar config={SPORT_CONFIG} />);
    expect(host.innerHTML).toBe('');
  });

  it('puts every page under app/ in exactly one hub tab', async () => {
    const fs = await import('node:fs');
    const path = await import('node:path');
    const appDir = path.join(process.cwd(), 'app');
    const routes = fs
      .readdirSync(appDir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && fs.existsSync(path.join(appDir, d.name, 'page.tsx')))
      .map((d) => `/${d.name}`)
      .filter((r) => r !== '/methodology');
    const tabHrefs = SPORT_CONFIG.hubs.flatMap((h) => h.tabs.map((t) => t.href));
    expect(new Set(tabHrefs).size).toBe(tabHrefs.length);
    expect([...routes, '/'].sort()).toEqual([...tabHrefs].sort());
  });
});
