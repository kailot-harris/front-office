/**
 * Live win probability on the NFL cards (front-office#352) and its browser-collected
 * sparkline (front-office#353):
 *   - complete inputs: the probability and a "How this is computed" link to the live methodology;
 *   - a missing input: no figure at all (no %, no bar, no link), never a default;
 *   - one sparkline point per scoreboard poll, a line from the third poll, whose accessible
 *     name is the describe() text equivalent;
 *   - the history is dropped once the published data has the game.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, render, screen, waitFor, within } from '@testing-library/react';
import { LiveToday, WP_HISTORY_SPORT, type LiveTrackedGame } from '@/components/live/LiveToday';
import { LiveWall } from '@/components/live/LiveWall';
import { LIVE_METHODOLOGY_HREF } from '@/components/live/HowComputedLink';
import { liveHomeWp, pregameMargin } from '@/components/fo-shared/live/wp/nflLiveWp';
import { describe as describeHistory, historyKey, readHistory } from '@/components/fo-shared/live/wpHistory';

const NOW = new Date('2026-12-06T19:30:00Z');
const SIGMA = 12.6; // test-only sigma
const GAME: LiveTrackedGame = {
  game_id: '2026_13_DET_ATL',
  event_id: '401873098',
  game_date: '2026-12-06',
  home_team: 'ATL',
  away_team: 'DET',
  predicted_margin: -6.8,
  predicted_home_win_prob: 0.295,
};

/** A Q3 game (not clutch, so the card polls every 30 s) at the given score. */
function scoreboard(home: number, away: number, clock: number) {
  return {
    events: [
      {
        id: GAME.event_id,
        date: '2026-12-06T18:00Z',
        status: { clock, displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`, period: 3, type: { name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, shortDetail: 'Q3' } },
        competitions: [
          {
            competitors: [
              { homeAway: 'home', score: String(home), team: { id: '1', abbreviation: 'ATL' } },
              { homeAway: 'away', score: String(away), team: { id: '8', abbreviation: 'DET' } },
            ],
          },
        ],
      },
    ],
  };
}

/** Serves the given scoreboards in turn (the last one repeats). */
function mockPolls(boards: unknown[]) {
  let i = 0;
  const fn = vi.fn(async () => {
    const body = boards[Math.min(i, boards.length - 1)];
    i += 1;
    return { ok: true, status: 200, json: async () => body };
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

/** The number the card should show for a score and clock (the shared model, no situation). */
const expectedWp = (home: number, away: number, clock: number) =>
  liveHomeWp({ state: 'in', lead: home - away, period: 3, clockSec: clock, margin: pregameMargin(GAME, SIGMA)!.margin, sigma: SIGMA })!;
const pct = (p: number) => `${Math.round(p * 100)}%`;

beforeEach(() => window.sessionStorage.clear());
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  window.sessionStorage.clear();
});

describe('NFL live card win probability (front-office#352)', () => {
  it('shows the probability and a "How this is computed" link when every input is there', async () => {
    mockPolls([scoreboard(17, 14, 600)]);
    render(<LiveToday games={[GAME]} sigma={SIGMA} now={NOW} />);
    const block = await screen.findByTestId(`live-wp-${GAME.game_id}`);
    const wp = expectedWp(17, 14, 600);
    expect(block).toHaveTextContent(`ATL ${pct(wp)}`);
    expect(block).toHaveTextContent(`DET ${pct(1 - wp)}`);
    const link = within(block).getByRole('link', { name: 'How this is computed' });
    // next/link drops the trailing slash outside the Next build (trailingSlash is on there; the e2e checks the built href).
    expect(link.getAttribute('href')).toMatch(/\/matchups\/methodology\/?#live$/);
    expect(LIVE_METHODOLOGY_HREF).toBe('/matchups/methodology/#live');
    expect(link.getAttribute('style')).toContain('var(--fo-link, var(--fo-accent-text))');
  });

  it('shows no figure when an input is missing (sigma), never a default or 50%', async () => {
    mockPolls([scoreboard(17, 14, 600)]);
    // A logged margin but no logged probability: the margin is usable, the missing sigma is not.
    const noProb = { ...GAME, predicted_home_win_prob: null };
    render(<LiveToday games={[noProb]} sigma={Number.NaN} now={NOW} />);
    const missing = await screen.findByTestId(`live-wp-missing-${GAME.game_id}`);
    expect(missing).toHaveTextContent('not available');
    const card = screen.getByTestId(`live-card-${GAME.game_id}`);
    expect(card.textContent).not.toMatch(/\d+%/);
    expect(within(card).queryByRole('link', { name: 'How this is computed' })).toBeNull();
    expect(within(card).queryByTestId('wp-sparkline')).toBeNull();
    expect(window.sessionStorage.getItem(historyKey(WP_HISTORY_SPORT, GAME.game_id))).toBeNull();
  });

  it('shows no figure on the Live wall either when an input is missing', async () => {
    mockPolls([scoreboard(17, 14, 600)]);
    render(<LiveWall games={[{ ...GAME, predicted_home_win_prob: null }]} sigma={Number.NaN} now={NOW} animate={false} />);
    const missing = await screen.findByTestId(`wall-wp-missing-${GAME.game_id}`);
    expect(missing).toHaveTextContent('not available');
    expect(screen.getByTestId(`wall-tile-${GAME.game_id}`).textContent).not.toMatch(/\d+%/);
    expect(screen.queryByRole('link', { name: 'How this is computed' })).toBeNull();
  });

  it('links the Live wall tile probability to the methodology, outside the tile link', async () => {
    mockPolls([scoreboard(17, 14, 600)]);
    render(<LiveWall games={[GAME]} sigma={SIGMA} now={NOW} animate={false} />);
    const link = await screen.findByTestId(`wall-wp-how-${GAME.game_id}`);
    expect(link.getAttribute('href')).toMatch(/\/matchups\/methodology\/?#live$/);
    expect(link).toHaveTextContent('How this is computed');
    expect(link.closest('[data-testid^="wall-tile-"]')).toBeNull();
  });
});

describe('NFL live card sparkline (front-office#353)', () => {
  it('adds one point per poll, says "collecting…" until the third, then draws the line with its text equivalent', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    vi.setSystemTime(NOW);
    const polls: [number, number, number][] = [
      [17, 14, 600],
      [17, 21, 560],
      [24, 21, 520],
    ];
    const fetchFn = mockPolls(polls.map(([h, a, c]) => scoreboard(h, a, c)));
    render(<LiveToday games={[GAME]} sigma={SIGMA} now={NOW} />);

    await screen.findByTestId(`live-wp-${GAME.game_id}`);
    await waitFor(() => expect(readHistory(WP_HISTORY_SPORT, GAME.game_id)).toHaveLength(1));
    expect(screen.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'collecting');
    expect(screen.getByTestId('wp-sparkline-collecting')).toHaveTextContent('collecting…');

    await act(async () => {
      await vi.advanceTimersByTimeAsync(31_000);
    });
    await waitFor(() => expect(readHistory(WP_HISTORY_SPORT, GAME.game_id)).toHaveLength(2));
    expect(screen.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'collecting');

    await act(async () => {
      await vi.advanceTimersByTimeAsync(31_000);
    });
    await waitFor(() => expect(screen.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line'));
    expect(fetchFn).toHaveBeenCalledTimes(3); // no extra requests: one scoreboard call per poll

    const points = readHistory(WP_HISTORY_SPORT, GAME.game_id);
    expect(points.map((p) => p.wp)).toEqual(polls.map(([h, a, c]) => expectedWp(h, a, c)));
    const text = describeHistory(points, 'ATL')!;
    expect(text).toMatch(/^ATL win probability moved from \d+% to \d+% over the last 1 min$/);
    const img = screen.getByRole('img', { name: text });
    expect(img.tagName.toLowerCase()).toBe('svg');
    expect(screen.getByTestId('wp-sparkline-text')).toHaveTextContent(text);
    // The card's figure is the newest point.
    expect(screen.getByTestId(`live-wp-${GAME.game_id}`)).toHaveTextContent(`ATL ${pct(points[2].wp)}`);
  });

  it('drops the history once the published data has the game', async () => {
    window.sessionStorage.setItem(historyKey(WP_HISTORY_SPORT, GAME.game_id), JSON.stringify({ v: 1, points: [[NOW.getTime(), 0.4]] }));
    mockPolls([scoreboard(17, 14, 600)]);
    render(<LiveToday games={[{ ...GAME, is_completed: true }]} sigma={SIGMA} now={NOW} />);
    await screen.findByTestId(`live-card-${GAME.game_id}`);
    await waitFor(() => expect(window.sessionStorage.getItem(historyKey(WP_HISTORY_SPORT, GAME.game_id))).toBeNull());
  });
});
