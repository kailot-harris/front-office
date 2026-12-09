// @vitest-environment jsdom
/**
 * Game flow tab (components/flow/NflGameFlowTab.tsx): renders the chart and
 * replay controls from an archived file, steps and seeks by play index, and
 * says so when no replay is archived. Lives under tests/unit/ (node project),
 * so it sets the jsdom environment itself and uses createElement (.ts file).
 */
import '@testing-library/jest-dom/vitest';
import React from 'react';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import { summaryToArchive } from '@/lib/flow/nflArchive';
import { NflGameFlowTab, NO_REPLAY_MESSAGE } from '@/components/flow/NflGameFlowTab';
import { REPLAY_BURST_MS } from '@/lib/flow/replay';
import { gameSecondsAt, REGULATION_GAME_SEC } from '@/lib/live/liveClock';
import { GameDetailPanel } from '@/components/gameDetail/GamePanel';
import type { MatchupGame } from '@/lib/types';

// Archived with pre-game inputs (any positive sigma; the test checks structure, not the model's numbers),
// and without them (older weeks): then every homeWp is null and the chart shows the lead.
const r = summaryToArchive(regFixture, new Date('2026-12-05T00:00:00Z'), { margin: -2.5, sigma: 13.5, model: null });
if (!r.ok) throw new Error(r.error);
const ARCHIVE = r.archive;
const r0 = summaryToArchive(regFixture, new Date('2026-12-05T00:00:00Z'));
if (!r0.ok) throw new Error(r0.error);
const ARCHIVE_NO_WP = r0.archive;

function mockFetch(status: number, body: unknown = null) {
  const fn = vi.fn(async () => ({ ok: status >= 200 && status < 300, status, json: async () => body }) as unknown as Response);
  vi.stubGlobal('fetch', fn);
  return fn;
}

const score = () => screen.getByTestId('flow-score').textContent ?? '';

beforeEach(() => {
  Element.prototype.getBoundingClientRect = function () {
    return { width: 600, height: 140, top: 0, left: 0, bottom: 140, right: 600, x: 0, y: 0, toJSON: () => ({}) } as DOMRect;
  };
});
afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe('NflGameFlowTab', () => {
  it('loads flow/<event id>.json and shows the chart, controls, score and stat lines for the whole game', async () => {
    const fetchFn = mockFetch(200, ARCHIVE);
    render(React.createElement(NflGameFlowTab, { espnEventId: '401873094' }));
    await waitFor(() => expect(screen.getByTestId('flow-replay')).toBeInTheDocument());
    expect(fetchFn).toHaveBeenCalledWith(expect.stringMatching(/\/nfl\/data\/flow\/401873094\.json$/));
    const chart = screen.getByTestId('flow-chart');
    expect(chart).toHaveAttribute('aria-valuenow', '182');
    expect(within(chart).getByTestId('flow-curve-whole')).toBeInTheDocument();
    expect(screen.getByTestId('replay-controls')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Play replay' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Back one drive' })).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Forward one drive' })).toBeDisabled();
    expect(screen.getByRole('button', { name: '1x' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByRole('button', { name: '2x' })).toBeInTheDocument();
    expect(score()).toMatch(/CAR 38 @ TB 20/);
    expect(screen.getByTestId('flow-stat-lines')).toBeInTheDocument();
    expect(screen.getByTestId('drives')).toBeInTheDocument();
    expect(screen.getByTestId('drive-heat-note')).toBeInTheDocument();
    // The number shown is the stored homeWp of the current play, not a recomputation.
    const lastWp = ARCHIVE.plays[ARCHIVE.plays.length - 1].homeWp as number;
    expect(screen.getByText(new RegExp(`TB win probability ${(lastWp * 100).toFixed(0)}%`))).toBeInTheDocument();
  });

  it('draws the curve from the stored homeWp values, even when they differ from what the live model gives today', async () => {
    // Shift every stored value: the chart must follow the file, not a refit model.
    const shifted = { ...ARCHIVE, plays: ARCHIVE.plays.map((p) => ({ ...p, homeWp: 0.25 })) };
    mockFetch(200, shifted);
    render(React.createElement(NflGameFlowTab, { espnEventId: '401873094' }));
    await waitFor(() => expect(screen.getByTestId('flow-replay')).toBeInTheDocument());
    expect(screen.getByText(/TB win probability 25%/)).toBeInTheDocument();
    expect(screen.getByText(/TB win probability over the whole game/)).toBeInTheDocument();
  });

  it('steps one drive at a time and jumps on a chart click', async () => {
    mockFetch(200, ARCHIVE);
    render(React.createElement(NflGameFlowTab, { espnEventId: '401873094' }));
    await waitFor(() => expect(screen.getByTestId('flow-replay')).toBeInTheDocument());
    const chart = screen.getByTestId('flow-chart');
    fireEvent.click(screen.getByRole('button', { name: 'Back one drive' }));
    expect(chart).toHaveAttribute('aria-valuenow', '162');
    // Click at the far left: before the first play.
    fireEvent.click(chart, { clientX: 0 });
    expect(chart).toHaveAttribute('aria-valuenow', '0');
    fireEvent.click(chart, { clientX: -5 });
    expect(chart).toHaveAttribute('aria-valuenow', '-1');
    expect(score()).toMatch(/CAR 0 @ TB 0/);
    fireEvent.click(screen.getByRole('button', { name: 'Forward one drive' }));
    expect(chart).toHaveAttribute('aria-valuenow', '4');
    // Halfway across the chart = halftime (the axis is the whole game).
    fireEvent.click(chart, { clientX: 300 });
    const half = Number(chart.getAttribute('aria-valuenow'));
    const gs = (k: number) => gameSecondsAt(ARCHIVE.plays[k].period, ARCHIVE.plays[k].clockSec);
    expect(gs(half)).toBeLessThanOrEqual(REGULATION_GAME_SEC / 2);
    expect(gs(half + 1)).toBeGreaterThan(REGULATION_GAME_SEC / 2);
    fireEvent.keyDown(chart, { key: 'ArrowRight' });
    expect(Number(chart.getAttribute('aria-valuenow'))).toBeGreaterThan(half);
  });

  it('plays one drive per tick (10 s at 1x, 5 s at 2x) and pauses', async () => {
    mockFetch(200, ARCHIVE_NO_WP);
    render(React.createElement(NflGameFlowTab, { espnEventId: '401873094' }));
    await waitFor(() => expect(screen.getByTestId('flow-replay')).toBeInTheDocument());
    vi.useFakeTimers();
    const chart = screen.getByTestId('flow-chart');
    // At the end, Play starts again from kickoff.
    fireEvent.click(screen.getByRole('button', { name: 'Play replay' }));
    expect(chart).toHaveAttribute('aria-valuenow', '-1');
    act(() => vi.advanceTimersByTime(REPLAY_BURST_MS));
    expect(chart).toHaveAttribute('aria-valuenow', '4');
    fireEvent.click(screen.getByRole('button', { name: '2x' }));
    act(() => vi.advanceTimersByTime(REPLAY_BURST_MS / 2));
    expect(chart).toHaveAttribute('aria-valuenow', '13');
    fireEvent.click(screen.getByRole('button', { name: 'Pause replay' }));
    act(() => vi.advanceTimersByTime(REPLAY_BURST_MS * 3));
    expect(chart).toHaveAttribute('aria-valuenow', '13');
    // No projection: the chart is the score lead, with no win-probability number.
    expect(screen.getByText(/no pre-game projection was archived/)).toBeInTheDocument();
  });

  it('shows the missing-file message on a 404', async () => {
    mockFetch(404);
    render(React.createElement(NflGameFlowTab, { espnEventId: '401873000' }));
    await waitFor(() => expect(screen.getByTestId('flow-missing')).toHaveTextContent(NO_REPLAY_MESSAGE));
    expect(NO_REPLAY_MESSAGE).toBe('No replay archived for this game.');
    expect(screen.queryByTestId('flow-chart')).toBeNull();
  });

  it('shows the missing-file message without an ESPN event id, and fetches nothing', async () => {
    const fetchFn = mockFetch(200, ARCHIVE);
    render(React.createElement(NflGameFlowTab, { espnEventId: null }));
    expect(screen.getByText(NO_REPLAY_MESSAGE)).toBeInTheDocument();
    expect(fetchFn).not.toHaveBeenCalled();
  });
});

describe('Game detail panel Game flow tab', () => {
  const matchup = {
    game_id: '2026_13_CAR_TB', season: 2026, week: 13, gameday: '2026-11-30', weekday: 'Monday', gametime: '20:15',
    home_team: 'TB', home_team_name: 'Tampa Bay Buccaneers', away_team: 'CAR', away_team_name: 'Carolina Panthers',
    home_power_rating: 0, away_power_rating: 0, has_projection: true, projected_margin: 2.5, home_win_prob: 0.57, away_win_prob: 0.43,
    home_rest_days: 7, away_rest_days: 7, rest_diff: 0, home_travel_miles: 0, away_travel_miles: 0,
    is_completed: true, has_box_score: false, has_game_detail: false, home_score: 20, away_score: 38, actual_winner: 'CAR', prediction_correct: false,
  } as MatchupGame;

  it('opens the replay for the ESPN event mapped from the game id', async () => {
    const fetchFn = vi.fn(async (url: string) =>
      (url.includes('/data/flow/401873094.json')
        ? { ok: true, status: 200, json: async () => ARCHIVE }
        : { ok: false, status: 404, json: async () => null }) as unknown as Response,
    );
    vi.stubGlobal('fetch', fetchFn);
    render(React.createElement(GameDetailPanel, { matchup, onClose: () => {}, eventIds: { '2026_13_CAR_TB': '401873094' } }));
    fireEvent.click(screen.getByRole('tab', { name: /Game flow/ }));
    await waitFor(() => expect(screen.getByTestId('flow-chart')).toBeInTheDocument());
    expect(screen.getByRole('tabpanel')).toHaveAttribute('id', 'panel-flow');
  });

  it('says no replay is archived when the game has no ESPN event id', () => {
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: false, status: 404, json: async () => null }) as unknown as Response));
    render(React.createElement(GameDetailPanel, { matchup, onClose: () => {} }));
    fireEvent.click(screen.getByRole('tab', { name: /Game flow/ }));
    expect(screen.getByText(NO_REPLAY_MESSAGE)).toBeInTheDocument();
  });
});
