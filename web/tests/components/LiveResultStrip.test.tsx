// @vitest-environment jsdom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { setLiveConfigOverride } from '@/lib/live/liveConfig';
import { parseLiveConfig } from '@/components/fo-shared/liveBudget';
import fixture from '../fixtures/mlb-scoreboard-20261030.json';
import liveWpModel from '../../public/data/live/live_wp_model.json';
import { cardHomeWp, LIVE_WP_MISSING, LIVE_WP_MODEL_URL, resetLiveWpModel } from '@/lib/live/liveWpModel';
import { createMlbWpModel } from '@/lib/flow/mlbFlow.js';
import { adaptScoreboard, type LiveGame } from '@/lib/live/espnAdapter';
import { readHistory } from '@/components/fo-shared/live/wpHistory';

/** MLB live cards (front-office#351), from the recorded ESPN-shape fixture. Never calls ESPN. */
type Phase = 'pre' | 'in' | 'post';
const START = new Date('2026-10-31T00:08:00Z'); // first pitch, 20:08 ET on 2026-10-30
const GAME = { game_id: '849801', game_date: '2026-10-30', home_team: 'MIL', away_team: 'TB', predicted_winner: 'MIL' };

function mockFetch(payload: () => unknown) {
  const fn = vi.fn(async (_url: string) => ({ ok: true, status: 200, headers: new Headers(), json: async () => payload() }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

const phaseOf = (el: HTMLElement) => el.getAttribute('data-card-phase');

beforeEach(() => {
  setLiveConfigOverride(parseLiveConfig({ enabled: true }));
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.setSystemTime(START);
});
afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
  liveFetcher.clear();
  setLiveConfigOverride(null);
  resetLiveWpModel();
  sessionStorage.clear();
});

describe('LiveResultStrip, MLB (front-office#351)', () => {
  it('shows inning, half, outs, runners and the last play for a live game; no win probability', async () => {
    mockFetch(() => fixture.in);
    render(<LiveResultStrip games={[GAME]} />);
    const row = await screen.findByTestId('live-result-strip-game');
    expect(phaseOf(row)).toBe('live');
    expect(row.textContent).toContain('TB 3 @ MIL 2');
    expect(screen.getByTestId('live-result-strip-state').textContent).toBe('Bottom 7th · 1 out · Runners on 1st and 3rd');
    expect(screen.getByTestId('live-result-strip-last-play').textContent).toBe('Last play: Single to right field, runner to third.');
    expect(row.textContent).not.toMatch(/%/);
    expect(screen.getByTestId('live-credit').textContent).toContain('ESPN');
  });

  it('grades a final against the committed pick and labels it', async () => {
    mockFetch(() => fixture.post);
    render(<LiveResultStrip games={[GAME]} />);
    const row = await screen.findByTestId('live-result-strip-game');
    expect(phaseOf(row)).toBe('final-unpublished');
    expect(row.textContent).toContain('TB 3 @ MIL 4');
    expect(screen.getByTestId('live-result-strip-grade').textContent).toContain('Pick correct (picked MIL)');
    expect(screen.getByTestId('live-result-strip-unpublished').textContent).toBe('Final, not yet in season totals');
  });

  it('marks a wrong pick incorrect, and gives no mark without a committed pick', async () => {
    mockFetch(() => fixture.post);
    const { unmount } = render(<LiveResultStrip games={[{ ...GAME, predicted_winner: 'TB' }]} />);
    expect((await screen.findByTestId('live-result-strip-grade')).textContent).toContain('Pick incorrect (picked TB)');
    unmount();
    liveFetcher.clear();
    render(<LiveResultStrip games={[{ ...GAME, predicted_winner: null }]} />);
    await screen.findByTestId('live-result-strip-unpublished');
    expect(screen.queryByTestId('live-result-strip-grade')).toBeNull();
  });

  it('walks one card scheduled -> live -> final on the 30 s card budget, with no remount', async () => {
    let phase: Phase = 'pre';
    const fetchMock = mockFetch(() => fixture[phase]);
    render(<LiveResultStrip testId="matchups-live" showScheduled title="Today" games={[GAME]} />);
    const card = await screen.findByTestId('matchups-live-game');
    await waitFor(() => expect(fetchMock).toHaveBeenCalled());
    expect(phaseOf(card)).toBe('scheduled');
    expect(card.textContent).toContain('TB @ MIL');

    phase = 'in';
    await act(async () => {
      await vi.advanceTimersByTimeAsync(31_000);
    });
    await waitFor(() => expect(phaseOf(card)).toBe('live'));

    phase = 'post';
    await act(async () => {
      await vi.advanceTimersByTimeAsync(31_000);
    });
    await waitFor(() => expect(phaseOf(card)).toBe('final-unpublished'));
    expect(card.textContent).toContain('Final, not yet in season totals');
    expect(screen.getByTestId('matchups-live-game')).toBe(card);
    const urls = fetchMock.mock.calls.map((c) => String(c[0]));
    expect(urls.every((u) => u.includes('/sports/baseball/mlb/scoreboard?dates=20261030'))).toBe(true);
  });

  it('shows "Live scores unavailable" when the feed fails', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: false, status: 503, headers: new Headers(), json: async () => ({}) })));
    render(<LiveResultStrip games={[GAME]} />);
    expect((await screen.findByTestId('live-result-strip-unavailable')).textContent).toBe(
      'Live scores unavailable; showing last published results',
    );
    expect(screen.queryByTestId('live-result-strip-game')).toBeNull();
  });

  it('polls nothing while live is switched off', async () => {
    setLiveConfigOverride(parseLiveConfig(null));
    const fetchMock = mockFetch(() => ({ events: [] }));
    render(<LiveResultStrip games={[GAME]} />);
    await screen.findByTestId('live-result-strip-unavailable');
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('renders nothing and fetches nothing for games not today or postponed', async () => {
    const fetchMock = mockFetch(() => fixture.in);
    const { container } = render(
      <LiveResultStrip
        games={[
          { ...GAME, game_date: '2026-10-29' },
          { ...GAME, game_id: '1', status_detail: 'Postponed' },
        ]}
      />,
    );
    await act(async () => {
      await vi.advanceTimersByTimeAsync(100);
    });
    expect(container.innerHTML).toBe('');
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

describe('LiveResultStrip, live win probability (front-office#434)', () => {
  /** The scoreboard fixture, plus the site's own model file at its URL. */
  function mockWithModel(payload: () => unknown) {
    const fn = vi.fn(async (url: string) => ({
      ok: true, status: 200, headers: new Headers(),
      json: async () => (url === LIVE_WP_MODEL_URL ? liveWpModel : payload()),
    }));
    vi.stubGlobal('fetch', fn);
    return fn;
  }
  const liveGame = (): LiveGame => {
    const r = adaptScoreboard(fixture.in);
    if (!r.ok) throw new Error(r.error);
    const e = r.events.find((x) => x.ok && x.game.home.abbr === 'MIL');
    if (!e || !e.ok) throw new Error('fixture game missing');
    return e.game;
  };

  it('shows the model number for the ESPN game state and records a sparkline point', async () => {
    mockWithModel(() => fixture.in);
    render(<LiveResultStrip games={[{ ...GAME, pregame_home_wp: 0.55, postseason: true }]} />);
    const line = await screen.findByTestId('live-result-strip-wp');
    const want = cardHomeWp(createMlbWpModel(liveWpModel), liveGame(), 0.55, true) as number;
    expect(want).toBeGreaterThan(0);
    expect(want).toBeLessThan(1);
    expect(line.textContent).toContain(`MIL ${Math.round(want * 100)}%, TB ${Math.round((1 - want) * 100)}%`);
    await waitFor(() => expect(readHistory('mlb', GAME.game_id).map((p) => p.wp)).toEqual([want]));
  });

  it('says the number is not available without a committed pre-game probability, and shows none when not asked', async () => {
    mockWithModel(() => fixture.in);
    const { unmount } = render(<LiveResultStrip games={[{ ...GAME, pregame_home_wp: null }]} />);
    expect((await screen.findByTestId('live-result-strip-wp-missing')).textContent).toBe(LIVE_WP_MISSING);
    unmount();
    liveFetcher.clear();
    render(<LiveResultStrip games={[GAME]} />);
    await screen.findByTestId('live-result-strip-state');
    expect(screen.queryByTestId('live-result-strip-wp')).toBeNull();
    expect(screen.queryByTestId('live-result-strip-wp-missing')).toBeNull();
  });
});
