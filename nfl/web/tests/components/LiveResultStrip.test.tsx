import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor } from '@testing-library/react';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';

const ymd = (d: Date) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(d);
// Pin the clock to an evening: before 06:00 ET the strip shows only last night's slate
// (front-office#483), so a real-clock run after midnight would not see "today" games.
const NOW = new Date('2026-12-06T23:00:00Z'); // 18:00 ET
const today = ymd(NOW);

function ev(id: string, home: [string, string], away: [string, string], state: string, name: string) {
  return {
    id,
    date: `${today}T23:00Z`,
    status: { clock: 0, displayClock: '0:00', period: 4, type: { name, state, completed: state === 'post', shortDetail: state === 'post' ? 'Final' : 'Q4 2:00' } },
    competitions: [{ competitors: [
      { homeAway: 'home', score: home[1], team: { id: '1', abbreviation: home[0] } },
      { homeAway: 'away', score: away[1], team: { id: '2', abbreviation: away[0] } },
    ] }],
  };
}
function mockFetch(scoreboard: unknown) {
  vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => scoreboard })));
}
beforeEach(() => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const games = [
  { game_id: '2026_14_PHI_ATL', event_id: '9001', game_date: today, home_team: 'ATL', away_team: 'PHI', predicted_winner: 'ATL' },
  { game_id: '2026_14_DAL_SF', event_id: '9002', game_date: today, home_team: 'SF', away_team: 'DAL', predicted_winner: null },
  { game_id: '2026_14_BUF_DET', event_id: '9003', game_date: today, home_team: 'DET', away_team: 'BUF', predicted_winner: 'BUF' },
];

describe('LiveResultStrip (front-office#351)', () => {
  it('shows live games and graded, labelled finals; scheduled games stay out', async () => {
    mockFetch({ events: [
      ev('9001', ['ATL', '101'], ['PHI', '99'], 'post', 'STATUS_FINAL'),
      ev('9002', ['SF', '17'], ['DAL', '21'], 'in', 'STATUS_IN_PROGRESS'),
      ev('9003', ['DET', '0'], ['BUF', '0'], 'pre', 'STATUS_SCHEDULED'),
    ] });
    render(<LiveResultStrip games={games} />);
    await waitFor(() => expect(screen.getAllByTestId('live-result-strip-game')).toHaveLength(2));
    const [fin, live] = screen.getAllByTestId('live-result-strip-game');
    expect(fin).toHaveAttribute('data-card-phase', 'final-unpublished');
    expect(fin).toHaveTextContent('PHI 99 @ ATL 101');
    expect(fin).toHaveAttribute('data-game-id', '2026_14_PHI_ATL');
    expect(fin).toHaveTextContent('Pick correct (picked ATL)');
    expect(fin).toHaveTextContent('Final, not yet in season totals');
    expect(live).toHaveAttribute('data-card-phase', 'live');
    expect(screen.getByTestId('live-credit')).toHaveTextContent('Live scores: ESPN');
  });

  it('renders nothing for games that are not today', () => {
    mockFetch({ events: [] });
    const { container } = render(<LiveResultStrip games={[{ ...games[0], game_date: '2020-01-01' }]} />);
    expect(container.innerHTML).toBe('');
  });
});
