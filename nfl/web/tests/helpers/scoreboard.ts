/** A minimal ESPN scoreboard event, as the live adapter reads it, for the playoff live tests (NFL_analytics#516). */
import { vi } from 'vitest';

type Side = [abbr: string, score: number, espnId: string];

export function scoreboardEvent(
  id: string,
  home: Side,
  away: Side,
  { period = 2, clock = 600, state = 'in', situation = null }: { period?: number; clock?: number; state?: 'pre' | 'in' | 'post'; situation?: object | null } = {},
) {
  const name = state === 'in' ? 'STATUS_IN_PROGRESS' : state === 'post' ? 'STATUS_FINAL' : 'STATUS_SCHEDULED';
  const displayClock = `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`;
  const label = period > 4 ? 'OT' : `Q${period}`;
  return {
    id,
    date: '2027-01-12T01:00Z',
    status: { clock, displayClock, period, type: { name, state, completed: state === 'post', shortDetail: state === 'post' ? 'Final' : `${displayClock} - ${label}` } },
    competitions: [
      {
        competitors: [
          { homeAway: 'home', score: String(home[1]), team: { id: home[2], abbreviation: home[0] } },
          { homeAway: 'away', score: String(away[1]), team: { id: away[2], abbreviation: away[0] } },
        ],
        ...(situation ? { situation } : {}),
      },
    ],
  };
}

/** Answers every scoreboard request with `events` and every summary request with `summary`. */
export function mockEspn(events: unknown[], summary: unknown = {}) {
  const fn = vi.fn(async (url: string) => ({ ok: true, status: 200, json: async () => (String(url).includes('/summary') ? summary : { events }) }));
  vi.stubGlobal('fetch', fn);
  return fn;
}
