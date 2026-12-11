/**
 * Live wall (NBA_analytics#395): tile count from the feed, ranked order, the 30 s re-sort
 * cadence under fake timers, the empty and one/two-game states, the tile href, and the
 * promotion banner on /matchups appearing at three games and not at two.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, render, screen, waitFor } from '@testing-library/react';
import { LiveWall } from '@/components/live/LiveWall';
import { LiveTonight, type LiveTrackedGame } from '@/components/live/LiveTonight';
import { WALL_RESORT_MS } from '@/lib/live/wallRank';
import { liveFetcher } from '@/lib/live/scoreboardFetch';

const NOW = new Date('2026-12-05T01:30:00Z'); // 8:30 PM ET, Dec 4
const SIGMA = 11.8;

const games: LiveTrackedGame[] = [
  { game_id: 'g1', game_date: '2026-12-04', home_team: 'ATL', away_team: 'PHI', predicted_margin: 1.02, predicted_home_win_prob: 0.5341 },
  { game_id: 'g2', game_date: '2026-12-04', home_team: 'DAL', away_team: 'SAS', predicted_margin: -8.09, predicted_home_win_prob: 0.2472 },
  { game_id: 'g3', game_date: '2026-12-04', home_team: 'DET', away_team: 'BOS', predicted_margin: -1.43, predicted_home_win_prob: 0.4524 },
  { game_id: 'g4', game_date: '2026-12-06', home_team: 'LAL', away_team: 'GSW', predicted_margin: 2.5, predicted_home_win_prob: 0.58 },
];

interface EvOpts {
  id: string;
  home: [string, number];
  away: [string, number];
  period: number;
  clock: number;
  state?: 'pre' | 'in' | 'post';
  name?: string;
  lastPlay?: string;
}

function ev({ id, home, away, period, clock, state = 'in', name = 'STATUS_IN_PROGRESS', lastPlay }: EvOpts) {
  return {
    id,
    date: '2026-12-05T00:00Z',
    status: {
      clock,
      displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`,
      period,
      type: { name, state, completed: state === 'post', shortDetail: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')} - Q${period}` },
    },
    competitions: [
      {
        ...(lastPlay ? { situation: { lastPlay: { text: lastPlay } } } : {}),
        competitors: [
          { homeAway: 'home', score: String(home[1]), team: { id: `${id}h`, abbreviation: home[0] } },
          { homeAway: 'away', score: String(away[1]), team: { id: `${id}a`, abbreviation: away[0] } },
        ],
      },
    ],
  };
}

/** One stubbed scoreboard. `boards` are served in order, the last one repeating. */
function mockFetch(boards: unknown[]) {
  let call = 0;
  const fn = vi.fn(async (..._args: unknown[]) => {
    const board = boards[Math.min(call, boards.length - 1)];
    call += 1;
    return { ok: true, status: 200, json: async () => board };
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

const tileOrder = () =>
  Array.from(document.querySelectorAll('[data-testid^="wall-tile-"]'))
    .filter((el) => el.getAttribute('data-wall-rank') !== null)
    .map((el) => el.getAttribute('data-testid'));

// useLiveScoreboard picks the scoreboard dates from the real clock, and before 06:00 ET it
// asks for yesterday's board too. Unpinned, these tests made two requests per poll when CI
// ran after midnight ET, and mockFetch handed the second board to the first poll (PR #400's
// Web suite, 2026-12-07 00:25 ET). Pin the clock to NOW, an evening slate with one date.
beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
});

/** Full fake timers for the poll and re-sort tests, still pinned to NOW. */
function fakeClockAtNow() {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.setSystemTime(NOW);
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe('LiveWall', () => {
  it('shows one tile per game in progress and nothing for pre, final or another day', async () => {
    mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 100], away: ['PHI', 98], period: 4, clock: 120 }),
          ev({ id: 'g2', home: ['DAL', 110], away: ['SAS', 104], period: 4, clock: 0, state: 'post', name: 'STATUS_FINAL' }),
          ev({ id: 'g3', home: ['DET', 20], away: ['BOS', 18], period: 0, clock: 720, state: 'pre', name: 'STATUS_SCHEDULED' }),
          ev({ id: 'g4', home: ['LAL', 50], away: ['GSW', 44], period: 2, clock: 300 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);

    await waitFor(() => expect(screen.getByTestId('wall-tile-g1')).toBeInTheDocument());
    expect(tileOrder()).toEqual(['wall-tile-g1']);
    // g2 is final, g3 has not tipped, g4 is not on today's list at all.
    expect(screen.queryByTestId('wall-tile-g2')).toBeNull();
    expect(screen.queryByTestId('wall-tile-g3')).toBeNull();
    expect(screen.queryByTestId('wall-tile-g4')).toBeNull();
    expect(screen.getByText('1 in progress')).toBeInTheDocument();
  });

  it('makes one scoreboard request for the whole slate and never calls the summary endpoint', async () => {
    const fetchFn = mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 58], period: 3, clock: 400 }),
          ev({ id: 'g2', home: ['DAL', 70], away: ['SAS', 55], period: 3, clock: 400 }),
          ev({ id: 'g3', home: ['DET', 44], away: ['BOS', 43], period: 2, clock: 100 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-g1')).toBeInTheDocument());

    const urls = fetchFn.mock.calls.map((c) => String(c[0]));
    expect(urls.length).toBe(1);
    expect(urls[0]).toContain('/scoreboard?dates=');
    expect(urls.some((u) => u.includes('/summary'))).toBe(false);
    // Plain GET: a custom header would trigger a CORS preflight ESPN answers with 403.
    const [, init] = fetchFn.mock.calls[0] as unknown as [string, RequestInit];
    expect(init?.headers).toBeUndefined();
  });

  it('orders tiles best game first on the very first paint, with no history yet', async () => {
    mockFetch([
      {
        events: [
          // Early and one-sided.
          ev({ id: 'g1', home: ['ATL', 40], away: ['PHI', 22], period: 2, clock: 600 }),
          // Late and tied: should lead.
          ev({ id: 'g2', home: ['DAL', 101], away: ['SAS', 101], period: 4, clock: 60 }),
          // Mid-game, moderately close.
          ev({ id: 'g3', home: ['DET', 70], away: ['BOS', 66], period: 3, clock: 300 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-g2')).toBeInTheDocument());
    expect(tileOrder()).toEqual(['wall-tile-g2', 'wall-tile-g3', 'wall-tile-g1']);
    expect(screen.getByTestId('wall-tile-g2')).toHaveAttribute('data-wall-rank', '1');
  });

  it('holds the DOM order until the 30 second re-sort, then slides the new best game up', async () => {
    fakeClockAtNow();
    const before = {
      events: [
        ev({ id: 'g1', home: ['ATL', 101], away: ['PHI', 101], period: 4, clock: 60 }),
        ev({ id: 'g2', home: ['DAL', 90], away: ['SAS', 70], period: 4, clock: 60 }),
      ],
    };
    // g1 becomes a blowout, g2 becomes the tied late game: the ranking flips.
    const after = {
      events: [
        ev({ id: 'g1', home: ['ATL', 125], away: ['PHI', 101], period: 4, clock: 30 }),
        ev({ id: 'g2', home: ['DAL', 99], away: ['SAS', 99], period: 4, clock: 30 }),
      ],
    };
    mockFetch([before, after]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);

    await waitFor(() => expect(screen.getByTestId('wall-tile-g1')).toBeInTheDocument());
    expect(tileOrder()).toEqual(['wall-tile-g1', 'wall-tile-g2']);

    // Second poll (10 s, the Live wall's budget): the rank has flipped but the DOM order must not move yet.
    await act(async () => {
      await vi.advanceTimersByTimeAsync(10_200);
    });
    expect(screen.getByTestId('wall-tile-g1')).toHaveAttribute('data-wall-rank', '1');
    expect(tileOrder()).toEqual(['wall-tile-g1', 'wall-tile-g2']);

    // Only on the 30 s cadence does the DOM re-sort.
    await act(async () => {
      await vi.advanceTimersByTimeAsync(WALL_RESORT_MS);
    });
    expect(tileOrder()).toEqual(['wall-tile-g2', 'wall-tile-g1']);
  });

  it('links each tile to the game detail panel on /matchups (?game=), with the ?live= companion behind it', async () => {
    mockFetch([{ events: [ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 58], period: 3, clock: 400 })] }]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    const tile = await screen.findByTestId('wall-tile-g1');
    expect(tile).toHaveAttribute('href', '/matchups?game=g1&live=g1');
  });

  it('prints the scoreboard last play, truncated, and says so when there is none', async () => {
    const long = 'Trae Young makes 26-foot three point jumper (Jalen Johnson assists) and the Hawks take the lead late';
    mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 58], period: 3, clock: 400, lastPlay: long }),
          ev({ id: 'g2', home: ['DAL', 70], away: ['SAS', 55], period: 3, clock: 400 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    const played = await screen.findByTestId('wall-tile-lastplay-g1');
    expect(played.textContent).toContain('Trae Young makes 26-foot three point jumper');
    expect(played.textContent!.length).toBeLessThan(long.length);
    expect(played).toHaveAttribute('title', long);
    expect(screen.getByTestId('wall-tile-lastplay-g2').textContent).toBe('No play reported yet');
  });

  it('renders an empty state pointing at Matchups when nothing is in progress', async () => {
    mockFetch([{ events: [] }]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-empty')).toBeInTheDocument());
    expect(screen.getByText('No games in progress.')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Scores and the schedule are on Matchups/ })).toHaveAttribute(
      'href',
      '/matchups',
    );
    expect(screen.queryByTestId('wall-grid')).toBeNull();
    expect(screen.getByText('Nothing in progress')).toBeInTheDocument();
  });

  it('always states the ranking rule and the re-sort cadence (the route markers in tests/e2e/routes.ts)', async () => {
    mockFetch([{ events: [] }]);
    const { container } = render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-empty')).toBeInTheDocument());
    const text = container.textContent ?? '';
    expect(text).toContain('Every game in progress, best game first');
    expect(text).toContain('re-sorts every 30 seconds');
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Live wall');
  });

  it('still renders the wall for one and for two games: nothing is gated on three', async () => {
    mockFetch([{ events: [ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 58], period: 3, clock: 400 })] }]);
    const one = render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-g1')).toBeInTheDocument());
    expect(tileOrder()).toEqual(['wall-tile-g1']);
    one.unmount();
    vi.unstubAllGlobals();
    // A second page load: drop the page-wide shared scoreboard response (front-office#268).
    liveFetcher.clear();

    mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 58], period: 3, clock: 400 }),
          ev({ id: 'g2', home: ['DAL', 70], away: ['SAS', 55], period: 3, clock: 400 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-g2')).toBeInTheDocument());
    expect(tileOrder()).toHaveLength(2);
    expect(screen.getByText('2 in progress')).toBeInTheDocument();
  });

  it('shows the live probability and the clutch and upset badges from the scoreboard alone', async () => {
    mockFetch([
      {
        events: [
          // DAL was the underdog pre-game (24.7%) and now leads late by 2: clutch and upset watch.
          ev({ id: 'g2', home: ['DAL', 101], away: ['SAS', 99], period: 4, clock: 90 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-g2')).toBeInTheDocument());
    expect(screen.getByText('Clutch time')).toBeInTheDocument();
    expect(screen.getByText('Upset watch: DAL now favored')).toBeInTheDocument();
    expect(screen.getByLabelText(/DAL win probability \d+%/)).toBeInTheDocument();
  });

  it('drops a tile as soon as its game goes final', async () => {
    fakeClockAtNow();
    mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 101], away: ['PHI', 99], period: 4, clock: 30 }),
          ev({ id: 'g2', home: ['DAL', 70], away: ['SAS', 68], period: 4, clock: 30 }),
        ],
      },
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 103], away: ['PHI', 99], period: 4, clock: 0, state: 'post', name: 'STATUS_FINAL' }),
          ev({ id: 'g2', home: ['DAL', 72], away: ['SAS', 70], period: 4, clock: 20 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('wall-tile-g1')).toBeInTheDocument());
    await act(async () => {
      await vi.advanceTimersByTimeAsync(10_200);
    });
    expect(screen.queryByTestId('wall-tile-g1')).toBeNull();
    expect(screen.getByTestId('wall-tile-g2')).toBeInTheDocument();
  });
});

describe('Live wall promotion banner on /matchups', () => {
  const liveEvents = (n: number) => ({
    events: [
      ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 58], period: 3, clock: 400 }),
      ev({ id: 'g2', home: ['DAL', 70], away: ['SAS', 55], period: 3, clock: 400 }),
      ev({ id: 'g3', home: ['DET', 44], away: ['BOS', 43], period: 2, clock: 100 }),
    ].slice(0, n),
  });

  it('appears at three games in progress and links to the wall', async () => {
    mockFetch([liveEvents(3)]);
    render(<LiveTonight games={games} sigma={SIGMA} now={NOW} />);
    const banner = await screen.findByTestId('live-wall-promotion');
    expect(banner).toHaveAttribute('href', '/live-wall');
    expect(banner.textContent).toContain('3 games in progress');
  });

  it('is absent at two games in progress', async () => {
    mockFetch([liveEvents(2)]);
    render(<LiveTonight games={games} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('live-card-g1')).toBeInTheDocument());
    expect(screen.queryByTestId('live-wall-promotion')).toBeNull();
  });
});

describe('scoreboard margin note', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it('labels a tied game "Tied" even when the model is lopsided', async () => {
    // g2 is DAL/SAS, a 0.2472 pregame home prob, so a tied scoreboard still leaves the
    // win probability well off a coin flip. Before this, the only badge such a tile
    // carried was the excitement tier, which read "Routine" on a tied game.
    mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 60], away: ['PHI', 44], period: 3, clock: 300 }),
          ev({ id: 'g2', home: ['DAL', 30], away: ['SAS', 30], period: 2, clock: 524 }),
          ev({ id: 'g3', home: ['DET', 45], away: ['BOS', 47], period: 2, clock: 284 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    expect((await screen.findByTestId('wall-tile-margin-g2')).textContent).toBe('Tied');
    // 2 apart is one possession.
    expect(screen.getByTestId('wall-tile-margin-g3').textContent).toBe('One possession');
    // 16 apart is neither.
    expect(screen.queryByTestId('wall-tile-margin-g1')).toBeNull();
  });

  it('yields to the clutch badge rather than repeating it', async () => {
    mockFetch([
      {
        events: [
          ev({ id: 'g1', home: ['ATL', 99], away: ['PHI', 97], period: 4, clock: 120 }),
          ev({ id: 'g2', home: ['DAL', 70], away: ['SAS', 55], period: 3, clock: 400 }),
          ev({ id: 'g3', home: ['DET', 44], away: ['BOS', 43], period: 2, clock: 100 }),
        ],
      },
    ]);
    render(<LiveWall games={games} sigma={SIGMA} now={NOW} />);
    await screen.findByTestId('wall-tile-g1');
    expect(screen.queryByTestId('wall-tile-margin-g1')).toBeNull();
    expect(screen.getByTestId('wall-tile-margin-g3').textContent).toBe('One possession');
  });
});
