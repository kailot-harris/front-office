/**
 * Live wall (NFL_analytics#305).
 *
 * Covers what the spec asks of the page: tile count comes from the feed, the
 * order is the ranked order, the DOM only re-sorts on the 30s cadence, the empty
 * and one-or-two-game states still render, tiles link into /matchups?game=&live=, and
 * the promotion banner on /matchups appears at three live games but not two.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, render, screen, waitFor } from '@testing-library/react';
import { LiveWall } from '@/components/live/LiveWall';
import { LiveToday, type LiveTrackedGame } from '@/components/live/LiveToday';
import { WALL_RESORT_MS } from '@/lib/live/wallRank';
import { resetLiveGameCount } from '@/lib/live/liveWallCount';
import { liveParamId } from '@/lib/live/liveDeepLink';

const NOW = new Date('2026-12-06T19:30:00Z'); // 2:30 PM ET, Sunday Dec 6
const SIGMA = 12.6;

const tracked = (gameId: string, eventId: string, away: string, home: string, prob: number, margin: number): LiveTrackedGame => ({
  game_id: gameId,
  event_id: eventId,
  game_date: '2026-12-06',
  home_team: home,
  away_team: away,
  predicted_margin: margin,
  predicted_home_win_prob: prob,
});

const GAMES: LiveTrackedGame[] = [
  tracked('2026_13_DET_ATL', '401873098', 'DET', 'ATL', 0.5, 0),
  tracked('2026_13_GB_NO', '401873099', 'GB', 'NO', 0.5, 0),
  tracked('2026_13_DAL_SEA', '401873100', 'DAL', 'SEA', 0.5, 0),
  tracked('2026_13_KC_LA', '401873101', 'KC', 'LA', 0.5, 0),
];
/** Next Sunday: never on today's slate, so it must never reach the wall. */
const TOMORROW: LiveTrackedGame = { ...tracked('2026_13_NYJ_BUF', '401873102', 'NYJ', 'BUF', 0.5, 0), game_date: '2026-12-13' };

interface EventOptions {
  period?: number;
  clock?: number;
  state?: 'pre' | 'in' | 'post';
  situation?: object | null;
}

function ev(
  id: string,
  home: [abbr: string, score: string, espnId: string],
  away: [abbr: string, score: string, espnId: string],
  { period = 2, clock = 600, state = 'in', situation = null }: EventOptions = {},
) {
  const name = state === 'in' ? 'STATUS_IN_PROGRESS' : state === 'post' ? 'STATUS_FINAL' : 'STATUS_SCHEDULED';
  return {
    id,
    date: '2026-12-06T18:00Z',
    status: {
      clock,
      displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`,
      period,
      type: { name, state, completed: state === 'post', shortDetail: `${Math.floor(clock / 60)}:00 - Q${period}` },
    },
    competitions: [
      {
        competitors: [
          { homeAway: 'home', score: home[1], team: { id: home[2], abbreviation: home[0] } },
          { homeAway: 'away', score: away[1], team: { id: away[2], abbreviation: away[0] } },
        ],
        ...(situation ? { situation } : {}),
      },
    ],
  };
}

function mockFetch(scoreboard: unknown) {
  const fn = vi.fn(async (url: string) => ({ ok: true, status: 200, json: async () => scoreboard, url }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

const tileOrder = () =>
  Array.from(document.querySelectorAll('[data-testid^="wall-tile-"]')).map(
    (el) => el.getAttribute('data-testid')!.replace('wall-tile-', ''),
  );

beforeEach(() => resetLiveGameCount());
afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe('LiveWall tiles come from the feed', () => {
  it('renders one tile per game in progress and nothing for pre, final or another day', async () => {
    mockFetch({
      events: [
        ev('401873098', ['ATL', '17', '1'], ['DET', '14', '8']),
        ev('401873099', ['NO', '20', '18'], ['GB', '27', '9'], { state: 'post', period: 4, clock: 0 }),
        ev('401873100', ['SEA', '0', '26'], ['DAL', '0', '6'], { state: 'pre', period: 0, clock: 0 }),
        ev('401873102', ['BUF', '10', '2'], ['NYJ', '7', '20']),
      ],
    });
    render(<LiveWall games={[...GAMES, TOMORROW]} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(tileOrder()).toEqual(['2026_13_DET_ATL']));
    expect(screen.getByTestId('wall-live-count').textContent).toBe('1');
    expect(screen.queryByTestId('wall-tile-2026_13_GB_NO')).toBeNull();
    expect(screen.queryByTestId('wall-tile-2026_13_DAL_SEA')).toBeNull();
    expect(screen.queryByTestId('wall-tile-2026_13_NYJ_BUF')).toBeNull();
  });

  it('reads the scoreboard only: no summary request however many games are live', async () => {
    const fetchFn = mockFetch({
      events: [
        ev('401873098', ['ATL', '17', '1'], ['DET', '14', '8']),
        ev('401873099', ['NO', '20', '18'], ['GB', '21', '9']),
        ev('401873100', ['SEA', '3', '26'], ['DAL', '24', '6']),
      ],
    });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(tileOrder().length).toBe(3));
    const urls = fetchFn.mock.calls.map((c) => String(c[0]));
    expect(urls.length).toBeGreaterThan(0);
    expect(urls.every((u) => /\/football\/nfl\/scoreboard\?dates=\d{8}$/.test(u))).toBe(true);
    expect(urls.some((u) => u.includes('/summary'))).toBe(false);
  });

  it('shows the score, clock, possession, down and distance, last play and badges', async () => {
    mockFetch({
      events: [
        ev('401873098', ['ATL', '20', '1'], ['DET', '17', '8'], {
          period: 4,
          clock: 95,
          situation: {
            down: 2,
            distance: 4,
            possession: '8',
            shortDownDistanceText: '2nd & 4',
            possessionText: 'ATL 6',
            isRedZone: true,
            lastPlay: { text: 'J.Gibbs right tackle for 7 yards to the ATL 6' },
          },
        }),
      ],
    });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    const tile = await screen.findByTestId('wall-tile-2026_13_DET_ATL');
    expect(tile.textContent).toContain('ATL');
    expect(tile.textContent).toContain('20');
    expect(tile.textContent).toContain('DET');
    expect(tile.textContent).toContain('17');
    expect(screen.getByTestId('wall-situation-2026_13_DET_ATL').textContent).toBe('2nd & 4 at ATL 6');
    expect(screen.getByTestId('wall-last-play-2026_13_DET_ATL').textContent).toContain('J.Gibbs right tackle');
    expect(tile.textContent).toContain('DET ball');
    expect(tile.textContent).toContain('Clutch time');
    // The scoring-threat badge, never ESPN's own field name for it.
    expect(screen.getByTestId('wall-threat-2026_13_DET_ATL').textContent).toContain('Scoring threat');
    expect(tile.textContent?.toLowerCase()).not.toContain('red zone');
    expect(tile.querySelector('[aria-label^="ATL win probability"]')).not.toBeNull();
  });

  it('links each tile into the matchups live panel by model game id', async () => {
    mockFetch({ events: [ev('401873098', ['ATL', '7', '1'], ['DET', '7', '8'])] });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    const tile = await screen.findByTestId('wall-tile-2026_13_DET_ATL');
    const href = tile.getAttribute('href')!;
    // Next normalizes the helper's trailing slash away here because the test
    // environment does not load next.config.mjs; the contract is the param.
    expect(href.startsWith('/matchups')).toBe(true);
    expect(liveParamId(`https://x.test${href}`)).toBe('2026_13_DET_ATL');
    // ?game= opens the game in the shared detail panel on /matchups (front-office#283).
    expect(new URL(`https://x.test${href}`).searchParams.get('game')).toBe('2026_13_DET_ATL');
  });

  it('says live data is unavailable instead of inventing tiles', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: false, status: 503, json: async () => ({}) })));
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    // One retry after a short backoff, then the fallback line (front-office#268).
    await waitFor(() => expect(screen.getByText('Live scores unavailable; showing last published results')).toBeInTheDocument(), { timeout: 5_000 });
    expect(tileOrder()).toEqual([]);
    expect(screen.getByTestId('wall-empty')).toBeInTheDocument();
  });
});

describe('LiveWall ranked order and the 30s re-sort', () => {
  // DET @ ATL: a tie in the last two minutes, so it must lead on the first paint.
  // GB @ NO: a three-score game early. DAL @ SEA: even but only in the second quarter.
  const firstPaint = {
    events: [
      ev('401873099', ['NO', '31', '18'], ['GB', '10', '9'], { period: 2, clock: 400 }),
      ev('401873100', ['SEA', '14', '26'], ['DAL', '14', '6'], { period: 2, clock: 700 }),
      ev('401873098', ['ATL', '21', '1'], ['DET', '21', '8'], { period: 4, clock: 110 }),
    ],
  };

  it('puts the best game first on the very first paint, from state alone', async () => {
    mockFetch(firstPaint);
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(tileOrder().length).toBe(3));
    expect(tileOrder()).toEqual(['2026_13_DET_ATL', '2026_13_DAL_SEA', '2026_13_GB_NO']);
  });

  it('holds the DOM order until the 30s cadence, then re-sorts', async () => {
    // No shouldAdvanceTime, and no vi.waitFor before the cadence assertions
    // below: both let real elapsed time move the mock clock, so on a loaded
    // machine the 30s re-sort interval had already fired by the time the
    // "well short of the cadence" assertion ran and the wall had re-sorted
    // early, blocking the 2026-12-06 17:01 NFL publish on assertion G. Here
    // the clock moves only when this test advances it, so the total is exact.
    vi.useFakeTimers();
    const payload = { events: [...firstPaint.events] };
    const fetchFn = vi.fn(async () => ({ ok: true, status: 200, json: async () => payload }));
    vi.stubGlobal('fetch', fetchFn);

    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    // Flush the mount fetch without letting the clock run.
    await act(async () => {
      await vi.advanceTimersByTimeAsync(0);
    });
    expect(tileOrder().length).toBe(3);
    expect(tileOrder()[0]).toBe('2026_13_DET_ATL');

    // GB @ NO draws level in the fourth and DET @ ATL is no longer tied: the
    // ranking changes on the next poll, the DOM order must not.
    payload.events = [
      ev('401873099', ['NO', '31', '18'], ['GB', '31', '9'], { period: 4, clock: 100 }),
      ev('401873100', ['SEA', '14', '26'], ['DAL', '14', '6'], { period: 2, clock: 850 }),
      ev('401873098', ['ATL', '24', '1'], ['DET', '21', '8'], { period: 4, clock: 90 }),
    ];
    // One poll, well short of the re-sort cadence.
    await act(async () => {
      await vi.advanceTimersByTimeAsync(16_000);
    });
    expect(tileOrder()).toEqual(['2026_13_DET_ATL', '2026_13_DAL_SEA', '2026_13_GB_NO']);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(WALL_RESORT_MS);
    });
    expect(tileOrder()).toEqual(['2026_13_GB_NO', '2026_13_DET_ATL', '2026_13_DAL_SEA']);
  });

  it('drops a game that goes final and keeps the rest', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const payload = { events: [...firstPaint.events] };
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => payload })));
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await vi.waitFor(() => expect(tileOrder().length).toBe(3));

    payload.events = [
      ev('401873099', ['NO', '31', '18'], ['GB', '10', '9'], { period: 2, clock: 300 }),
      ev('401873100', ['SEA', '14', '26'], ['DAL', '14', '6'], { period: 2, clock: 600 }),
      ev('401873098', ['ATL', '24', '1'], ['DET', '21', '8'], { state: 'post', period: 4, clock: 0 }),
    ];
    await act(async () => {
      await vi.advanceTimersByTimeAsync(16_000);
    });
    expect(tileOrder()).not.toContain('2026_13_DET_ATL');
    expect(tileOrder().length).toBe(2);
    expect(screen.getByTestId('wall-live-count').textContent).toBe('2');
  });

  it('appends a game that kicks off between re-sorts rather than promoting it early', async () => {
    // Plain fake timers, and an explicit flush instead of vi.waitFor: see the
    // cadence test above. Both let real elapsed time move the mock clock, which
    // can carry it past the 30s re-sort before the sub-cadence assertion below.
    vi.useFakeTimers();
    // One dull game, settled into the DOM order by a completed re-sort.
    const payload: { events: unknown[] } = {
      events: [ev('401873100', ['SEA', '31', '26'], ['DAL', '3', '6'], { period: 3, clock: 400 })],
    };
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => payload })));
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await act(async () => {
      await vi.advanceTimersByTimeAsync(0);
    });
    expect(tileOrder()).toEqual(['2026_13_DAL_SEA']);
    await act(async () => {
      await vi.advanceTimersByTimeAsync(WALL_RESORT_MS);
    });

    // A far better game kicks off. It appears at once, but at the end: the order
    // only changes on the cadence.
    payload.events = [
      ev('401873100', ['SEA', '31', '26'], ['DAL', '3', '6'], { period: 3, clock: 300 }),
      ev('401873098', ['ATL', '21', '1'], ['DET', '21', '8'], { period: 4, clock: 100 }),
    ];
    await act(async () => {
      await vi.advanceTimersByTimeAsync(16_000);
    });
    expect(tileOrder()).toEqual(['2026_13_DAL_SEA', '2026_13_DET_ATL']);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(WALL_RESORT_MS);
    });
    expect(tileOrder()).toEqual(['2026_13_DET_ATL', '2026_13_DAL_SEA']);
  });
});

describe('LiveWall small and empty slates', () => {
  it('renders the one live game it has, with no gate', async () => {
    mockFetch({ events: [ev('401873098', ['ATL', '14', '1'], ['DET', '13', '8'])] });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(tileOrder()).toEqual(['2026_13_DET_ATL']));
    expect(screen.queryByTestId('wall-empty')).toBeNull();
  });

  it('renders both live games on a two-game slate', async () => {
    mockFetch({
      events: [
        ev('401873098', ['ATL', '14', '1'], ['DET', '13', '8']),
        ev('401873099', ['NO', '3', '18'], ['GB', '28', '9']),
      ],
    });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(tileOrder().length).toBe(2));
    expect(screen.getByTestId('wall-live-count').textContent).toBe('2');
  });

  it('shows an empty state pointing at matchups when nothing is in progress', async () => {
    mockFetch({ events: [ev('401873098', ['ATL', '24', '1'], ['DET', '21', '8'], { state: 'post', period: 4, clock: 0 })] });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(screen.getByText(/No game is in progress right now/)).toBeInTheDocument());
    const link = screen.getByTestId('wall-empty').querySelector('a');
    expect(link?.getAttribute('href')).toBe('/matchups');
    expect(screen.getByTestId('wall-live-count').textContent).toBe('0');
  });

  it('renders the empty state out of season, when no game is even tracked', async () => {
    const fetchFn = mockFetch({ events: [] });
    render(<LiveWall games={[]} sigma={SIGMA} now={NOW} animate={false} />);
    expect(screen.getByTestId('wall-empty')).toBeInTheDocument();
    expect(fetchFn).not.toHaveBeenCalled();
  });
});

describe('Live wall promotion on /matchups (#305)', () => {
  const sb = (count: number) => ({
    events: [
      ev('401873098', ['ATL', '14', '1'], ['DET', '13', '8'], { state: count > 0 ? 'in' : 'post' }),
      ev('401873099', ['NO', '7', '18'], ['GB', '10', '9'], { state: count > 1 ? 'in' : 'post' }),
      ev('401873100', ['SEA', '21', '26'], ['DAL', '20', '6'], { state: count > 2 ? 'in' : 'post' }),
    ],
  });

  it('shows the banner at three games in progress', async () => {
    mockFetch(sb(3));
    render(<LiveToday games={GAMES} sigma={SIGMA} now={NOW} />);
    const banner = await screen.findByTestId('live-wall-banner');
    expect(banner.getAttribute('href')).toBe('/live-wall');
    expect(banner.textContent).toContain('3 games in progress');
  });

  it('does not show the banner at two games in progress', async () => {
    mockFetch(sb(2));
    render(<LiveToday games={GAMES} sigma={SIGMA} now={NOW} />);
    await waitFor(() => expect(screen.getAllByTestId(/^live-card-/).length).toBeGreaterThan(0));
    expect(screen.queryByTestId('live-wall-banner')).toBeNull();
  });
});

describe('scoreboard margin note', () => {
  it('labels a tied game "Tied" and a one-score game, but yields to clutch', async () => {
    mockFetch({
      events: [
        // Tied in the 2nd: no win-probability signal calls this close, the scoreboard does.
        ev('401873098', ['ATL', '14', '1'], ['DET', '14', '8'], { period: 2, clock: 524 }),
        // 8 apart is one score; 9 would not be.
        ev('401873099', ['NO', '20', '18'], ['GB', '12', '9'], { period: 2, clock: 400 }),
        // Clutch time: Q4 inside 5:00 within one score, so the note yields to it.
        ev('401873100', ['SEA', '24', '26'], ['DAL', '21', '6'], { period: 4, clock: 120 }),
        // 21 apart: neither.
        ev('401873101', ['LA', '35', '14'], ['KC', '14', '12'], { period: 3, clock: 300 }),
      ],
    });
    render(<LiveWall games={GAMES} sigma={SIGMA} now={NOW} animate={false} />);
    await waitFor(() => expect(tileOrder().length).toBe(4));

    expect(screen.getByTestId('wall-margin-2026_13_DET_ATL').textContent).toBe('Tied');
    expect(screen.getByTestId('wall-margin-2026_13_GB_NO').textContent).toBe('One score');
    expect(screen.queryByTestId('wall-margin-2026_13_DAL_SEA')).toBeNull();
    expect(screen.queryByTestId('wall-margin-2026_13_KC_LA')).toBeNull();
  });
});
