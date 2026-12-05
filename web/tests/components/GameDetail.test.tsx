import { afterEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/live/sim_summary_q3.json';
import { DETAIL_TABS, GameDetail } from '@/components/live/GameDetail';
import type { LiveGame } from '@/lib/live/espnAdapter';

// Sim game paused at Q3 5:00: PHI 76 @ ATL 69 per the fixture's last play.
const live: LiveGame = {
  eventId: '401909450',
  startTime: '2026-12-04T17:00Z',
  state: 'in',
  statusName: 'STATUS_IN_PROGRESS',
  detail: '5:00 - 3rd Quarter',
  period: 3,
  clockSec: 300,
  displayClock: '5:00',
  inBreak: false,
  home: { espnId: '1', abbr: 'ATL', score: 69 },
  away: { espnId: '20', abbr: 'PHI', score: 76 },
} as LiveGame;

function stubFeed(summary: unknown) {
  vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => summary })));
}

afterEach(() => vi.unstubAllGlobals());

const props = { gameId: '401909450', live, homeAbbr: 'ATL', awayAbbr: 'PHI', margin: 1.02, sigma: 11.8, season: {} };

describe('GameDetail', () => {
  it('shows the six tabs in order with Game flow selected', async () => {
    stubFeed(fixture);
    render(<GameDetail {...props} />);
    const tabs = screen.getAllByRole('tab');
    expect(tabs.map((t) => t.textContent)).toEqual(DETAIL_TABS.map((t) => t.label));
    expect(tabs.map((t) => t.textContent)).toEqual(['Game flow', 'Box score', 'Advanced', 'Key moments', 'Rotation', 'Hot & cold']);
    expect(tabs[0]).toHaveAttribute('aria-selected', 'true');
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());
  });

  it('switches between tabs and renders each view from the feed', async () => {
    stubFeed(fixture);
    render(<GameDetail {...props} />);
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());

    fireEvent.click(screen.getByRole('tab', { name: 'Box score' }));
    expect(screen.getByRole('tab', { name: 'Box score' })).toHaveAttribute('aria-selected', 'true');
    const phi = screen.getByTestId('box-PHI');
    expect(within(phi).getByText('Tyrese Maxey')).toBeInTheDocument();
    expect(screen.getByTestId('box-ATL')).toBeInTheDocument();
    // Away team first.
    expect(phi.compareDocumentPosition(screen.getByTestId('box-ATL')) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    fireEvent.click(screen.getByRole('tab', { name: 'Advanced' }));
    expect(screen.getByTestId('advanced-teams')).toBeInTheDocument();
    expect(screen.getByTestId('advanced-PHI')).toBeInTheDocument();
    expect(screen.queryByTestId('box-PHI')).toBeNull();

    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.getByText(/Lead changes:/)).toBeInTheDocument();
    expect(screen.getByTestId('key-swings').querySelectorAll('li').length).toBeGreaterThan(0);

    fireEvent.click(screen.getByRole('tab', { name: 'Rotation' }));
    expect(screen.getByTestId('rotation-PHI')).toBeInTheDocument();
    expect(screen.getByTestId('rotation-ATL')).toBeInTheDocument();
    // +/- heat is the default: a lineup strip per team, every stint bar carries its margin, and a legend
    expect(screen.getByTestId('rotation-heat-legend')).toBeInTheDocument();
    expect(screen.getByTestId('stretches-PHI').querySelectorAll('rect').length).toBeGreaterThan(0);
    const bars = screen.getByTestId('rotation-ATL').querySelectorAll('rect[data-pm]:not([data-stretch])');
    expect(bars.length).toBeGreaterThan(0);
    expect(bars[0].querySelector('title')!.textContent).toMatch(/ATL [+-]?\d+$/);
    fireEvent.click(screen.getByRole('button', { name: 'Starter / bench' }));
    expect(screen.queryByTestId('stretches-PHI')).toBeNull();
    expect(screen.queryByTestId('rotation-heat-legend')).toBeNull();

    fireEvent.click(screen.getByRole('tab', { name: 'Hot & cold' }));
    expect(within(screen.getByTestId('hotcold-ATL')).getAllByText('no season data').length).toBeGreaterThan(0);
  });

  it('says the box score is not ready when the feed has plays but no box', async () => {
    stubFeed({ plays: (fixture as { plays: unknown[] }).plays });
    render(<GameDetail {...props} />);
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());
    fireEvent.click(screen.getByRole('tab', { name: 'Box score' }));
    expect(screen.getByText('Box score not available yet.')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.getByText(/Lead changes:/)).toBeInTheDocument();
  });

  it('labels each swing and adds the defensive plays row when possession is known', async () => {
    stubFeed(fixture);
    render(<GameDetail {...props} possession={{ pointsPerPossession: 1.117, offensiveReboundRate: 0.305 }} />);
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    const swings = screen.getByTestId('key-swings').querySelectorAll('li');
    expect(swings.length).toBeGreaterThan(0);
    const threes = [...swings].filter((li) => li.textContent?.includes('[3PT]'));
    expect(threes.length).toBeLessThanOrEqual(2);
    expect(screen.getByText('Defensive plays that led to points')).toBeInTheDocument();
    expect(screen.getByText(/counts who has the ball/)).toBeInTheDocument();
  });

  it('stays score-only without possession inputs', async () => {
    stubFeed(fixture);
    render(<GameDetail {...props} />);
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.queryByText('Defensive plays that led to points')).toBeNull();
  });
});
