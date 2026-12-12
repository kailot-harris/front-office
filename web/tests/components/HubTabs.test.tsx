/**
 * Hub tab bar (front-office#278): every old page is a tab of its hub, sub-pages mark
 * their parent tab, and a single-tab hub shows no bar.
 */
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { HubTabBar, HubTabs } from '@/components/fo-shared/HubTabs';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

let mockPathname = '/';
vi.mock('next/navigation', () => ({
  usePathname: () => mockPathname,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

const cases: [string, string, string][] = [
  ['/', 'standings-playoffs', 'Standings'],
  ['/methodology/', 'standings-playoffs', 'Standings'],
  ['/teams/', 'standings-playoffs', 'Teams'],
  ['/playoffs/', 'standings-playoffs', 'Playoff Simulator'],
  ['/playoffs/methodology/', 'standings-playoffs', 'Playoff Simulator'],
  ['/matchups/', 'today', 'Matchups'],
  ['/matchups/methodology/', 'today', 'Matchups'],
  ['/live-wall/', 'today', 'Live wall'],
  ['/momentum/', 'today', 'Momentum'],
  ['/momentum/methodology/', 'today', 'Momentum'],
  ['/players/', 'players', 'Ratings'],
  ['/player-dna/', 'players', 'Play Style'],
  ['/clutch/', 'players', 'Clutch'],
  ['/passing/', 'players', 'Spatial Charts'],
  ['/defense/', 'players', 'Defense'],
  ['/defense/methodology/', 'players', 'Defense'],
  ['/cap-sheet/', 'roster-payroll', 'Payroll & Cap'],
  ['/coaches/', 'roster-payroll', 'Coaching'],
  ['/coaches/methodology/', 'roster-payroll', 'Coaching'],
  ['/offseason/', 'roster-payroll', 'Offseason'],
  ['/diagnostics/', 'model', 'Diagnostics'],
  ['/diagnostics/methodology/', 'model', 'Diagnostics'],
  ['/variants/', 'model', 'Variants'],
  ['/variants/methodology/', 'model', 'Variants'],
  ['/gallery/', 'model', 'Gallery'],
];

describe('HubTabBar', () => {
  beforeEach(() => {
    mockPathname = '/';
  });

  it.each(cases)('%s shows the %s hub with %s active', (path, hubId, tab) => {
    mockPathname = path;
    render(<HubTabBar config={SPORT_CONFIG} />);
    const bar = screen.getByTestId('hub-tabs');
    expect(bar).toHaveAttribute('data-hub', hubId);
    const current = within(bar).getAllByRole('link').filter((a) => a.getAttribute('aria-current') === 'page');
    expect(current.map((a) => a.textContent)).toEqual([tab]);
  });

  it('lists every tab of the hub in config order', () => {
    mockPathname = '/players/';
    render(<HubTabBar config={SPORT_CONFIG} />);
    const hub = SPORT_CONFIG.hubs.find((h) => h.id === 'players')!;
    expect(within(screen.getByTestId('hub-tabs')).getAllByRole('link').map((a) => a.getAttribute('href'))).toEqual(
      hub.tabs.map((t) => t.href),
    );
  });

  it('renders nothing for a hub with one tab', () => {
    const { container } = render(
      <HubTabs hub={{ id: 'model', label: 'Model', icon: 'x', tabs: [{ label: 'Only', href: '/only' }] }} activeHref="/only" />,
    );
    expect(container.innerHTML).toBe('');
  });

  it('renders nothing on a path outside every hub', () => {
    mockPathname = '/not-a-page/';
    const { container } = render(<HubTabBar config={SPORT_CONFIG} />);
    expect(container.innerHTML).toBe('');
  });
});
