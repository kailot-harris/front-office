import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, render, screen, waitFor } from '@testing-library/react';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { setLiveConfigOverride } from '@/lib/live/liveConfig';
import { parseLiveConfig } from '@/components/fo-shared/liveBudget';

const ymd = (d: Date) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(d);

function ev(id: string, home: [string, string], away: [string, string], state: 'pre' | 'in' | 'post', name: string, date: string) {
  return {
    id,
    date: `${date}T23:00Z`,
    status: {
      clock: state === 'in' ? 300 : 0,
      displayClock: state === 'in' ? '5:00' : '0:00',
      period: state === 'pre' ? 0 : state === 'in' ? 2 : 4,
      type: { name, state, completed: state === 'post', shortDetail: state === 'post' ? 'Final' : state === 'in' ? '5:00 - 2nd' : '7:00 PM EDT' },
    },
    competitions: [{ competitors: [
      { homeAway: 'home', score: home[1], team: { id: '1', abbreviation: home[0] } },
      { homeAway: 'away', score: away[1], team: { id: '2', abbreviation: away[0] } },
    ] }],
  };
}

function mockFetch(scoreboard: () => unknown) {
  const fn = vi.fn(async () => ({ ok: true, status: 200, headers: new Headers(), json: async () => scoreboard() }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

beforeEach(() => {
  setLiveConfigOverride(parseLiveConfig({ enabled: true }));
  // Pin the clock to an evening: before 06:00 ET the strip shows only last night's slate
  // (front-office#483), so a real-clock run after midnight would not see "today" games.
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.setSystemTime(new Date('2026-07-16T23:00:00Z')); // 19:00 ET
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  liveFetcher.clear();
  setLiveConfigOverride(null);
});

describe('LiveResultStrip (front-office#351)', () => {
  it('shows live games and graded, labelled finals; scheduled games stay out by default', async () => {
    const today = ymd(new Date());
    const games = [
      { game_id: '9001', game_date: today, home_team: 'LV', away_team: 'SEA', predicted_winner: 'LV' },
      { game_id: '9002', game_date: today, home_team: 'DAL', away_team: 'NY', predicted_winner: null },
      { game_id: '9003', game_date: today, home_team: 'IND', away_team: 'CHI', predicted_winner: 'CHI' },
    ];
    mockFetch(() => ({ events: [
      ev('9001', ['LV', '81'], ['SEA', '79'], 'post', 'STATUS_FINAL', today),
      ev('9002', ['DAL', '40'], ['NY', '42'], 'in', 'STATUS_IN_PROGRESS', today),
      ev('9003', ['IND', '0'], ['CHI', '0'], 'pre', 'STATUS_SCHEDULED', today),
    ] }));
    render(<LiveResultStrip games={games} />);
    await waitFor(() => expect(screen.getAllByTestId('live-result-strip-game')).toHaveLength(2));
    const [fin, live] = screen.getAllByTestId('live-result-strip-game');
    expect(fin).toHaveAttribute('data-card-phase', 'final-unpublished');
    expect(fin).toHaveTextContent('SEA 79 @ LV 81');
    expect(fin).toHaveTextContent('Pick correct (picked LV)');
    expect(fin).toHaveTextContent('Final, not yet in season totals');
    expect(live).toHaveAttribute('data-card-phase', 'live');
    expect(live).toHaveTextContent('NY 42 @ DAL 40');
    expect(live).toHaveTextContent('5:00 - 2nd');
    expect(screen.getByTestId('live-credit')).toHaveTextContent('ESPN');
  });

  it('gives no mark to a final without a committed pick, and never to a tie', async () => {
    const today = ymd(new Date());
    mockFetch(() => ({ events: [
      ev('1', ['DAL', '81'], ['NY', '79'], 'post', 'STATUS_FINAL', today),
      ev('2', ['LV', '80'], ['SEA', '80'], 'post', 'STATUS_FINAL', today),
    ] }));
    render(
      <LiveResultStrip
        games={[
          { game_id: '1', game_date: today, home_team: 'DAL', away_team: 'NY', predicted_winner: null },
          { game_id: '2', game_date: today, home_team: 'LV', away_team: 'SEA', predicted_winner: 'LV' },
        ]}
      />,
    );
    await waitFor(() => expect(screen.getAllByTestId('live-result-strip-game')).toHaveLength(2));
    expect(screen.queryByTestId('live-result-strip-grade')).toBeNull();
    expect(screen.getAllByTestId('live-result-strip-unpublished')).toHaveLength(2);
  });

  it('walks one card scheduled -> live -> final on the 30 s card budget, with no remount', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    vi.setSystemTime(new Date('2026-07-16T23:00:00Z')); // 19:00 ET
    const date = '2026-07-16';
    let phase: 'pre' | 'in' | 'post' = 'pre';
    const fetchMock = mockFetch(() => ({
      events: [
        phase === 'pre'
          ? ev('401857072', ['DAL', '0'], ['NY', '0'], 'pre', 'STATUS_SCHEDULED', date)
          : phase === 'in'
            ? ev('401857072', ['DAL', '40'], ['NY', '38'], 'in', 'STATUS_IN_PROGRESS', date)
            : ev('401857072', ['DAL', '70'], ['NY', '79'], 'post', 'STATUS_FINAL', date),
      ],
    }));
    render(
      <LiveResultStrip
        testId="matchups-live"
        showScheduled
        title="Today"
        games={[{ game_id: '401857072', game_date: date, home_team: 'DAL', away_team: 'NY', predicted_winner: 'NY' }]}
      />,
    );
    const card = await screen.findByTestId('matchups-live-game');
    await waitFor(() => expect(fetchMock).toHaveBeenCalled());
    expect(card).toHaveAttribute('data-card-phase', 'scheduled');
    expect(card).toHaveTextContent('NY @ DAL');
    expect(card).toHaveTextContent('Scheduled');

    phase = 'in';
    await act(async () => {
      await vi.advanceTimersByTimeAsync(31_000);
    });
    await waitFor(() => expect(card).toHaveAttribute('data-card-phase', 'live'));
    expect(card).toHaveTextContent('NY 38 @ DAL 40');

    phase = 'post';
    await act(async () => {
      await vi.advanceTimersByTimeAsync(31_000);
    });
    await waitFor(() => expect(card).toHaveAttribute('data-card-phase', 'final-unpublished'));
    expect(card).toHaveTextContent('NY 79 @ DAL 70');
    expect(card).toHaveTextContent('Pick correct (picked NY)');
    expect(card).toHaveTextContent('Final, not yet in season totals');
    // The same element the whole way: no remount, no reload.
    expect(screen.getByTestId('matchups-live-game')).toBe(card);
    const urls = fetchMock.mock.calls.map((c) => String((c as unknown[])[0]));
    expect(urls.every((u) => u.includes('/sports/basketball/wnba/scoreboard?dates=20260716'))).toBe(true);
  });

  it('shows the published-data note when the feed fails', async () => {
    const today = ymd(new Date());
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: false, status: 503, headers: new Headers(), json: async () => ({}) })));
    render(<LiveResultStrip games={[{ game_id: '1', game_date: today, home_team: 'DAL', away_team: 'NY', predicted_winner: 'NY' }]} />);
    expect(await screen.findByTestId('live-result-strip-unavailable')).toHaveTextContent(
      'Live scores unavailable; showing last published results',
    );
    expect(screen.queryByTestId('live-result-strip-game')).toBeNull();
  });

  it('polls nothing while live is switched off', async () => {
    setLiveConfigOverride(parseLiveConfig(null));
    const today = ymd(new Date());
    const fetchMock = mockFetch(() => ({ events: [] }));
    render(<LiveResultStrip games={[{ game_id: '1', game_date: today, home_team: 'DAL', away_team: 'NY', predicted_winner: 'NY' }]} />);
    expect(await screen.findByTestId('live-result-strip-unavailable')).toBeInTheDocument();
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('renders nothing for games that are not today', () => {
    const fetchMock = mockFetch(() => ({ events: [] }));
    const { container } = render(
      <LiveResultStrip games={[{ game_id: '1', game_date: '2020-01-01', home_team: 'DAL', away_team: 'NY', predicted_winner: 'NY' }]} />,
    );
    expect(container.innerHTML).toBe('');
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
