/**
 * Live win probability and its sparkline on the NBA live cards and Live wall tiles
 * (front-office#352, #353):
 *   - complete inputs: the shared model's figure and a "How this is computed" link to the
 *     live methodology section;
 *   - a missing input (no pre-game projection): no figure, no link, no sparkline;
 *   - "collecting…" until 3 polls, then a line whose accessible name is the describe() text;
 *   - one point per poll, the same number as the card.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, render, screen, waitFor, within } from '@testing-library/react';
import { LiveTonight, type LiveTrackedGame } from '@/components/live/LiveTonight';
import { LiveWall } from '@/components/live/LiveWall';
import { LIVE_WP_METHOD_HREF } from '@/components/live/LiveWpMethodLink';

// next/link drops the trailing slash outside the app build (trailingSlash: true there).
const METHOD_HREF_RE = /\/matchups\/methodology\/?#live$/;
import { describe as describeHistory } from '@/components/fo-shared/live/wpHistory';
import { liveHomeWp, pregameMargin } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { wpHistoryFor } from '@/lib/live/wpSpark';

const NOW = new Date('2026-12-05T01:30:00Z'); // 8:30 PM ET, Dec 4
const SIGMA = 11.8;

const games: LiveTrackedGame[] = [
  { game_id: 'w1', game_date: '2026-12-04', home_team: 'ATL', away_team: 'PHI', predicted_margin: 1.02, predicted_home_win_prob: 0.5341 },
  // No pre-game projection: the shared model has no margin, so no figure.
  { game_id: 'w2', game_date: '2026-12-04', home_team: 'DAL', away_team: 'SAS', predicted_margin: null, predicted_home_win_prob: null },
];

function ev(id: string, home: [string, number], away: [string, number], period: number, clock: number) {
  const dc = `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`;
  return {
    id,
    date: '2026-12-05T00:00Z',
    status: { clock, displayClock: dc, period, type: { name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, shortDetail: `${dc} - Q${period}` } },
    competitions: [
      {
        competitors: [
          { homeAway: 'home', score: String(home[1]), team: { id: `${id}h`, abbreviation: home[0] } },
          { homeAway: 'away', score: String(away[1]), team: { id: `${id}a`, abbreviation: away[0] } },
        ],
      },
    ],
  };
}

/** Three polls: ATL pulls away in the 2nd quarter (never clutch, so the card rate holds). */
const STATES: { home: number; away: number; clock: number }[] = [
  { home: 40, away: 40, clock: 600 },
  { home: 46, away: 40, clock: 540 },
  { home: 54, away: 41, clock: 480 },
];
const boards = STATES.map((s) => ({
  events: [ev('w1', ['ATL', s.home], ['PHI', s.away], 2, s.clock), ev('w2', ['DAL', 30], ['SAS', 28], 2, s.clock)],
}));

function mockFetch() {
  let call = 0;
  const fn = vi.fn(async (url: string) => {
    if (String(url).includes('live-config')) return { ok: true, status: 200, json: async () => ({ enabled: true }) };
    const board = boards[Math.min(call, boards.length - 1)];
    call += 1;
    return { ok: true, status: 200, json: async () => board };
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

const expectedWp = (i: number) => {
  const pm = pregameMargin(games[0], SIGMA)!;
  const s = STATES[i];
  return liveHomeWp({ state: 'in', lead: s.home - s.away, period: 2, clockSec: s.clock, margin: pm.margin, sigma: SIGMA })!;
};
const pct = (p: number) => `${Math.round(p * 100)}%`;

beforeEach(() => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.setSystemTime(NOW);
  sessionStorage.clear();
  liveFetcher.clear();
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
  sessionStorage.clear();
});

async function nextPoll(ms: number) {
  await act(async () => {
    await vi.advanceTimersByTimeAsync(ms);
  });
}

describe('live card win probability (front-office#352)', () => {
  it('complete inputs: shows the shared figure and the "How this is computed" link', async () => {
    mockFetch();
    render(<LiveTonight games={games} sigma={SIGMA} now={NOW} />);
    const card = await screen.findByTestId('live-card-w1');
    await waitFor(() => expect(within(card).getByTestId('live-card-wp-w1')).toBeInTheDocument());
    expect(within(card).getByTestId('live-card-wp-w1')).toHaveTextContent(`ATL ${pct(expectedWp(0))}`);
    const link = within(card).getByRole('link', { name: 'How this is computed' });
    expect(LIVE_WP_METHOD_HREF).toBe('/matchups/methodology/#live');
    expect(link.getAttribute('href')).toMatch(METHOD_HREF_RE);
  });

  it('missing input: shows no figure, no link and no sparkline', async () => {
    mockFetch();
    render(<LiveTonight games={games} sigma={SIGMA} now={NOW} />);
    const card = await screen.findByTestId('live-card-w2');
    await waitFor(() => expect(within(card).getByTestId('live-card-no-wp-w2')).toBeInTheDocument());
    // The score is there; no probability of any kind (no "%", no 50%, no estimate).
    expect(card).toHaveTextContent('DAL 30');
    expect(card.textContent).not.toMatch(/%/);
    expect(within(card).queryByRole('link', { name: 'How this is computed' })).toBeNull();
    expect(within(card).queryByTestId('wp-sparkline')).toBeNull();
    expect(wpHistoryFor('w2')).toEqual([]);
  });

  it('collects one point per poll and draws the line after 3 polls, labelled by its text equivalent', async () => {
    const fetchFn = mockFetch();
    render(<LiveTonight games={games} sigma={SIGMA} now={NOW} />);
    const card = await screen.findByTestId('live-card-w1');
    await waitFor(() => expect(wpHistoryFor('w1')).toHaveLength(1));
    expect(within(card).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'collecting');
    expect(within(card).getByTestId('wp-sparkline-collecting')).toHaveTextContent('collecting…');

    await nextPoll(30_500);
    await waitFor(() => expect(wpHistoryFor('w1')).toHaveLength(2));
    expect(within(card).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'collecting');

    await nextPoll(30_500);
    await waitFor(() => expect(within(card).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line'));

    const points = wpHistoryFor('w1');
    // One point per poll, each the number the card showed at that poll.
    expect(points.map((p) => p.wp)).toEqual([expectedWp(0), expectedWp(1), expectedWp(2)]);
    const scoreboardCalls = fetchFn.mock.calls.filter(([u]) => String(u).includes('scoreboard')).length;
    expect(scoreboardCalls).toBe(3);
    const text = describeHistory(points, 'ATL')!;
    expect(text).toMatch(/^ATL win probability moved from \d+% to \d+% over the last \d+ min$/);
    expect(within(card).getByRole('img', { name: text })).toBeInTheDocument();
    expect(within(card).getByTestId('live-card-wp-w1')).toHaveTextContent(`ATL ${pct(expectedWp(2))}`);
  });
});

describe('Live wall tile win probability (front-office#352, #353)', () => {
  it('shows the figure, the link and the shared sparkline; no figure for a missing input', async () => {
    mockFetch();
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-wp-w1')).toBeInTheDocument());
    expect(screen.getByTestId('wall-tile-wp-w1')).toHaveTextContent(`ATL ${pct(expectedWp(0))}`);
    expect(screen.getByTestId('wall-wp-method-w1').getAttribute('href')).toMatch(METHOD_HREF_RE);
    expect(screen.getByTestId('wall-tile-no-wp-w2')).toBeInTheDocument();
    expect(screen.queryByTestId('wall-wp-method-w2')).toBeNull();
    expect(screen.getByTestId('wall-tile-w2').closest('div')!.textContent).not.toMatch(/%/);

    await nextPoll(10_500);
    await nextPoll(10_500);
    await waitFor(() => expect(within(screen.getByTestId('wall-spark-w1')).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line'));
    const text = describeHistory(wpHistoryFor('w1'), 'ATL')!;
    expect(screen.getByRole('img', { name: text })).toBeInTheDocument();
  });
});
