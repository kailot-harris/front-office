/** The two pages themselves list a playoff game from postseason.json (NFL_analytics#516), with the matchups file untouched. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor } from '@testing-library/react';
import fixture from '../fixtures/postseason/in_progress.json';
import LiveWallPage from '@/app/live-wall/page';
import MatchupsPage from '@/app/matchups/page';
import { getMatchupsData } from '@/lib/data';
import { mockEspn, scoreboardEvent } from '../helpers/scoreboard';

vi.mock('@/lib/data', async (original) => {
  const real = await original<typeof import('@/lib/data')>();
  return {
    ...real,
    getPostseason: () => fixture,
    getLiveEventIds: () => ({ ...real.getLiveEventIds(), '2026_19_GB_DET': '501' }),
  };
});
vi.mock('next/navigation', () => ({
  usePathname: () => '/matchups',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(window.location.search),
}));

const ID = '2026_19_GB_DET';

beforeEach(() => {
  vi.stubEnv('NEXT_PUBLIC_NFL_LIVE_SIM_TODAY', '2027-01-11');
  mockEspn([scoreboardEvent('501', ['DET', 24, '8'], ['GB', 21, '9'], { period: 4, clock: 300 })]);
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

describe('a playoff game in progress', () => {
  it('is on the live wall', async () => {
    render(<LiveWallPage />);
    await waitFor(() => expect(screen.getByTestId(`wall-tile-${ID}`)).toHaveTextContent('Wild Card'));
  });

  it('is under Live today and in the ribbon on Matchups, and the header covers the playoffs', async () => {
    render(<MatchupsPage />);
    await waitFor(() => expect(screen.getByTestId(`live-card-${ID}`)).toHaveTextContent('Wild Card'));
    expect(screen.getByRole('tab', { name: /Wild Card/ })).toBeInTheDocument();
    expect(screen.getByText(/Weeks 1 – 18 .* and the playoffs/)).toBeInTheDocument();
  });

  it('is not in the regular-season file those pages also read', () => {
    const data = getMatchupsData();
    expect(data.matchups).toHaveLength(272);
    expect(data.matchups.some((m) => m.week > 18)).toBe(false);
  });
});
