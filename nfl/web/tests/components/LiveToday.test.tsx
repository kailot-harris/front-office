import { afterEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/live/espn_summary_kc_la_final.json';
import { LiveToday, type LiveTrackedGame } from '@/components/live/LiveToday';
import { DETAIL_TABS } from '@/components/live/GameDetail';

const NOW = new Date('2026-12-06T19:30:00Z'); // 2:30 PM ET, Sunday Dec 6
const games: LiveTrackedGame[] = [
  { game_id: '2026_13_DET_ATL', event_id: '401873098', game_date: '2026-12-06', home_team: 'ATL', away_team: 'DET', predicted_margin: -6.8, predicted_home_win_prob: 0.295 },
  { game_id: '2026_13_GB_NO', event_id: '401873099', game_date: '2026-12-06', home_team: 'NO', away_team: 'GB', predicted_margin: -0.3, predicted_home_win_prob: 0.49 },
  { game_id: '2026_13_DAL_SEA', event_id: '401873100', game_date: '2026-12-07', home_team: 'SEA', away_team: 'DAL', predicted_margin: 7.8, predicted_home_win_prob: 0.731 },
];

function ev(id: string, home: [string, string, string], away: [string, string, string], period: number, clock: number, state: string, name: string, extra: object = {}) {
  return {
    id,
    date: '2026-12-06T18:00Z',
    status: { clock, displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`, period, type: { name, state, completed: state === 'post', shortDetail: name } },
    competitions: [{
      competitors: [
        { homeAway: 'home', score: home[1], team: { id: home[2], abbreviation: home[0] } },
        { homeAway: 'away', score: away[1], team: { id: away[2], abbreviation: away[0] } },
      ],
      ...extra,
    }],
  };
}

function mockFetch(scoreboard: unknown, summary: unknown = {}) {
  const fn = vi.fn(async (url: string) => ({ ok: true, status: 200, json: async () => (String(url).includes('/summary') ? summary : scoreboard) }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

afterEach(() => vi.unstubAllGlobals());

describe('LiveToday (NFL)', () => {
  it('renders nothing when no game is today', () => {
    mockFetch({ events: [] });
    const { container } = render(<LiveToday games={[games[2]]} sigma={12.6} now={NOW} />);
    expect(container.innerHTML).toBe('');
  });

  it('reads the feed by ESPN event id and shows live probability, situation and badges for today only', async () => {
    const fetchFn = mockFetch({
      events: [
        ev('401873098', ['ATL', '17', '1'], ['DET', '14', '8'], 4, 120, 'in', 'STATUS_IN_PROGRESS', {
          situation: { down: 2, distance: 6, possession: '8', shortDownDistanceText: '2nd & 6', possessionText: 'ATL 41', isRedZone: false },
        }),
        ev('401873099', ['NO', '20', '18'], ['GB', '27', '9'], 4, 0, 'post', 'STATUS_FINAL'),
      ],
    });
    render(<LiveToday games={games} sigma={12.6} now={NOW} />);
    expect(screen.getByText(/Live today/)).toBeInTheDocument();
    await waitFor(() => expect(screen.getByText(/Clutch time/)).toBeInTheDocument());
    expect(screen.getByText(/Upset watch: ATL now favored/)).toBeInTheDocument();
    expect(screen.getByTestId('live-situation-2026_13_DET_ATL').textContent).toContain('DET 2nd & 6 at ATL 41');
    expect(screen.queryByTestId('live-card-2026_13_DAL_SEA')).toBeNull();
    const [url, init] = fetchFn.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toMatch(/\/football\/nfl\/scoreboard\?dates=\d{8}$/);
    expect(init?.headers).toBeUndefined();
  });

  it('says live data is unavailable when a tracked game fails the schema', async () => {
    mockFetch({ events: [{ id: '401873098', status: { period: 'x' } }] });
    render(<LiveToday games={[games[0]]} sigma={12.6} now={NOW} />);
    await waitFor(() => expect(screen.getByText(/Live data unavailable/)).toBeInTheDocument());
  });

  it('opens the five game-detail tabs and renders each from a real summary', async () => {
    // The fixture is a real finished game (KC 17 @ LAR 10); the card here is just the vehicle.
    const kcLa: LiveTrackedGame = { game_id: '2026_13_KC_LA', event_id: '401873096', game_date: '2026-12-06', home_team: 'LA', away_team: 'KC', predicted_margin: 4.2, predicted_home_win_prob: 0.631 };
    mockFetch({ events: [ev('401873096', ['LAR', '10', '14'], ['KC', '17', '12'], 4, 0, 'post', 'STATUS_FINAL')] }, fixture);
    render(<LiveToday games={[kcLa]} sigma={12.6} now={NOW} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    const tabs = screen.getAllByRole('tab');
    expect(tabs.map((t) => t.textContent)).toEqual(DETAIL_TABS.map((t) => t.label));
    expect(tabs.map((t) => t.textContent)).toEqual(['Game flow', 'Box score', 'Team stats', 'Drives', 'Key moments']);
    expect(tabs[0]).toHaveAttribute('aria-selected', 'true');
    await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));

    fireEvent.click(screen.getByRole('tab', { name: 'Box score' }));
    const kc = screen.getByTestId('box-KC');
    expect(within(kc).getByTestId('box-KC-passing')).toBeInTheDocument();
    // Away team first.
    expect(kc.compareDocumentPosition(screen.getByTestId('box-LAR')) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    fireEvent.click(screen.getByRole('tab', { name: 'Team stats' }));
    expect(within(screen.getByTestId('team-stats')).getByText('Total yards')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('tab', { name: 'Drives' }));
    expect(screen.getByTestId('drives').querySelectorAll('tbody tr').length).toBe(18);

    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.getByText(/Lead changes:/)).toBeInTheDocument();
    expect(screen.getByTestId('key-swings').querySelectorAll('li').length).toBeGreaterThan(0);
  });

  it('says the box score is not ready when the summary has drives but no box', async () => {
    mockFetch(
      { events: [ev('401873098', ['ATL', '0', '1'], ['DET', '7', '8'], 1, 600, 'in', 'STATUS_IN_PROGRESS')] },
      { drives: { previous: (fixture as { drives: { previous: unknown[] } }).drives.previous.slice(0, 2) } },
    );
    render(<LiveToday games={[games[0]]} sigma={12.6} now={NOW} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());
    fireEvent.click(screen.getByRole('tab', { name: 'Box score' }));
    expect(screen.getByText('Box score not available yet.')).toBeInTheDocument();
  });
});
