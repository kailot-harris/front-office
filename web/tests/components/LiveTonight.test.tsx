import { afterEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor, fireEvent } from '@testing-library/react';
import { LiveTonight, type LiveTrackedGame } from '@/components/live/LiveTonight';

const NOW = new Date('2026-12-05T01:30:00Z'); // 8:30 PM ET, Dec 4
const games: LiveTrackedGame[] = [
  { game_id: '401909450', game_date: '2026-12-04', home_team: 'ATL', away_team: 'PHI', predicted_margin: 1.02, predicted_home_win_prob: 0.5341 },
  { game_id: '401909451', game_date: '2026-12-04', home_team: 'DAL', away_team: 'SAS', predicted_margin: -8.09, predicted_home_win_prob: 0.2472 },
  { game_id: '401909452', game_date: '2026-12-05', home_team: 'DET', away_team: 'BOS', predicted_margin: -1.43, predicted_home_win_prob: 0.4524 },
];

function ev(id: string, home: [string, string], away: [string, string], period: number, clock: number, state: string, name: string) {
  return {
    id,
    date: '2026-12-05T00:00Z',
    status: { clock, displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`, period, type: { name, state, completed: state === 'post', shortDetail: name } },
    competitions: [{ competitors: [
      { homeAway: 'home', score: home[1], team: { id: '1', abbreviation: home[0] } },
      { homeAway: 'away', score: away[1], team: { id: '2', abbreviation: away[0] } },
    ] }],
  };
}

function mockFetch(scoreboard: unknown, summary: unknown = { plays: [] }) {
  const fn = vi.fn(async (url: string) => ({
    ok: true,
    status: 200,
    json: async () => (String(url).includes('/summary') ? summary : scoreboard),
  }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

afterEach(() => vi.unstubAllGlobals());

describe('LiveTonight', () => {
  it('renders nothing when no game is today', () => {
    mockFetch({ events: [] });
    const { container } = render(<LiveTonight games={[games[2]]} sigma={11.8} now={NOW} />);
    expect(container.innerHTML).toBe('');
  });

  it('shows the beta label, live probability and badges for today only', async () => {
    const fetchFn = mockFetch({
      events: [
        ev('401909450', ['ATL', '100'], ['PHI', '98'], 4, 120, 'in', 'STATUS_IN_PROGRESS'),
        ev('401909451', ['DAL', '110'], ['SA', '104'], 4, 0, 'post', 'STATUS_FINAL'),
      ],
    });
    render(<LiveTonight games={games} sigma={11.8} now={NOW} />);
    expect(screen.queryByText(/Beta: no injury adjustment yet/)).toBeNull();
    expect(screen.getByText(/Live chances update with the score, possession and clock/i)).toBeInTheDocument();
    await waitFor(() => expect(screen.getByText(/Clutch time/)).toBeInTheDocument());
    // A final ESPN has but the published data does not: ESPN's score and the label (front-office#351).
    expect(screen.getByTestId('live-card-401909451')).toHaveAttribute('data-card-phase', 'final-unpublished');
    expect(screen.getByTestId('live-card-unpublished-401909451')).toHaveTextContent('Final, not yet in season totals');
    expect(screen.getByTestId('live-card-401909450')).toHaveAttribute('data-card-phase', 'live');
    expect(screen.queryByTestId('live-card-401909452')).toBeNull();
    // Plain GET, no custom headers (a header would trigger a CORS preflight).
    const [url, init] = fetchFn.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toContain('/scoreboard?dates=');
    expect(init?.headers).toBeUndefined();
  });

  it('grades a final on screen against the committed pick, and leaves ties and unpicked games unmarked', async () => {
    mockFetch({
      events: [
        ev('401909450', ['ATL', '101'], ['PHI', '99'], 4, 0, 'post', 'STATUS_FINAL'),
        ev('401909451', ['DAL', '110'], ['SA', '104'], 4, 0, 'post', 'STATUS_FINAL'),
      ],
    });
    const picked: LiveTrackedGame[] = [
      { ...games[0], predicted_winner: 'PHI' },
      { ...games[1], predicted_winner: null },
    ];
    render(<LiveTonight games={picked} sigma={11.8} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('live-card-grade-401909450')).toHaveTextContent('Pick incorrect (picked PHI)'));
    expect(screen.queryByTestId('live-card-grade-401909451')).toBeNull();
    expect(screen.getByTestId('live-card-unpublished-401909451')).toBeInTheDocument();
    // The game's detail stays one click away after the final.
    expect(screen.getAllByRole('button', { name: 'Follow this game' })).toHaveLength(2);
  });

  it('says live data is unavailable when a tracked game fails the schema', async () => {
    mockFetch({ events: [{ id: '401909450', status: { period: 'x' } }] });
    render(<LiveTonight games={[games[0]]} sigma={11.8} now={NOW} />);
    await waitFor(() => expect(screen.getByText(/Live data unavailable/)).toBeInTheDocument());
  });

  it('opens the game flow with recent plays', async () => {
    mockFetch(
      { events: [ev('401909450', ['ATL', '50'], ['PHI', '48'], 2, 300, 'in', 'STATUS_IN_PROGRESS')] },
      {
        plays: [
          { sequenceNumber: '1', text: 'Jump ball', homeScore: 0, awayScore: 0, period: { number: 1 }, clock: { displayValue: '12:00' } },
          { sequenceNumber: '2', text: 'Hawks layup', homeScore: 2, awayScore: 0, period: { number: 1 }, clock: { displayValue: '11:40' }, scoringPlay: true },
        ],
      },
    );
    render(<LiveTonight games={[games[0]]} sigma={11.8} now={NOW} />);
    const btn = await screen.findByRole('button', { name: /Follow this game/ });
    fireEvent.click(btn);
    await waitFor(() => expect(screen.getByText(/Hawks layup/)).toBeInTheDocument());
  });
});
