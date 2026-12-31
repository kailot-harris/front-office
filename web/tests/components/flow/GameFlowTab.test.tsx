import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, render, screen } from '@testing-library/react';
import { GameFlowTab, NO_REPLAY_MESSAGE } from '@/components/flow/GameFlowTab';
import { flowArchiveUrl as sharedFlowArchiveUrl } from '@/components/fo-shared/live/flow/useFlowArchive';
import { BASE_PATH } from '@/lib/basePath';
const flowArchiveUrl = (gameId: string) => sharedFlowArchiveUrl(BASE_PATH, gameId);
import { flowPoints, indexAtX, scoreAt, stepBack, stepForward } from '@/components/fo-shared/live/flow/replay';
import { nbaBurstEnds, nbaGameSec } from '@/lib/flow/nbaReplay';
import { REPLAY_TICK_MS } from '@/components/fo-shared/live/flow/replay';
import { buildNbaArchive } from '@/lib/flow/nbaArchive';
import { GENERATED_AT, archiveOf, loadSummary } from '../../unit/flow/fixtures';
import { resetSeasonLinesCache, seasonLinesUrl } from '@/components/flow/useSeasonLines';
import { adaptBox } from '@/lib/live/espnAdapter';

const archive = archiveOf('summary_401909088.json');
const ends = nbaBurstEnds(archive);
const last = archive.plays.length - 1;
const scoreText = (i: number) => {
  const s = scoreAt(archive.plays, i);
  return `BOS ${s.away} - ${s.home} DET`;
};

function stubFetch(res: { status: number; body?: unknown }) {
  const fetchMock = vi.fn(async () => ({ ok: res.status >= 200 && res.status < 300, status: res.status, json: async () => res.body }) as Response);
  vi.stubGlobal('fetch', fetchMock);
  return fetchMock;
}

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe('Game flow tab', () => {
  it('plots the stored homeWp (not recomputed) and shows it for the current play', async () => {
    const built = buildNbaArchive(loadSummary('summary_401909088.json'), GENERATED_AT, {
      margin: -2.5,
      sigma: 12,
      possession: { pointsPerPossession: 1.1, offensiveReboundRate: 0.3 },
    });
    if (!built.ok) throw new Error(built.error);
    // Overwrite the stored values: the UI must show what the file says.
    const stored = structuredClone(built.archive);
    stored.plays.forEach((p, i) => (p.homeWp = i === stored.plays.length - 1 ? 0.77 : 0.4));
    stubFetch({ status: 200, body: stored });
    render(<GameFlowTab gameId={stored.gameId} />);
    const chart = await screen.findByTestId('flow-chart');
    expect(chart).toHaveAttribute('data-mode', 'wp');
    expect(screen.getByTestId('flow-wp')).toHaveTextContent('DET win probability 77%');
    fireEvent.click(screen.getByRole('button', { name: 'Step back' }));
    expect(screen.getByTestId('flow-wp')).toHaveTextContent('DET win probability 40%');
  });

  it('falls back to the score margin when the game was archived without win-probability inputs', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    expect(await screen.findByTestId('flow-chart')).toHaveAttribute('data-mode', 'margin');
    expect(screen.queryByTestId('flow-wp')).not.toBeInTheDocument();
  });

  it('shows the plain message when no replay is archived (404)', async () => {
    const fetchMock = stubFetch({ status: 404 });
    render(<GameFlowTab gameId="401909001" />);
    expect(await screen.findByText(NO_REPLAY_MESSAGE)).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledWith(flowArchiveUrl('401909001'));
    expect(flowArchiveUrl('401909001')).toMatch(/\/nba\/data\/flow\/401909001\.json$/);
    expect(screen.queryByTestId('flow-chart')).not.toBeInTheDocument();
  });

  it('renders the chart, score, stat lines and replay controls; starts at the final play', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    expect(await screen.findByTestId('flow-chart')).toBeInTheDocument();
    expect(screen.getAllByTestId('flow-chart-period')).toHaveLength(4);
    expect(screen.getByTestId('flow-score')).toHaveTextContent('BOS 113 - 121 DET');
    expect(screen.getByTestId('flow-position')).toHaveTextContent('step 24 of 24');
    for (const name of ['Step back', 'Play', 'Step forward', '1x', '2x']) expect(screen.getByRole('button', { name })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Step forward' })).toBeDisabled();
    expect(screen.getByTestId('flow-stats-DET')).toBeInTheDocument();
    expect(screen.getByTestId('flow-stats-BOS')).toBeInTheDocument();
  });

  it('lists runs and stop streaks up to the current play', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    expect(await screen.findByTestId('flow-run-chips')).toHaveTextContent(/Runs \(10-0\+\) and stop streaks \(5\+\) · \d+/);
    expect(screen.getByTestId('flow-run-pill')).toBeInTheDocument();
  });

  it('steps one burst back and forward, and jumps on a chart click', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    await screen.findByTestId('flow-chart');
    const back = stepBack(last, ends);
    fireEvent.click(screen.getByRole('button', { name: 'Step back' }));
    expect(screen.getByTestId('flow-score')).toHaveTextContent(scoreText(back));
    expect(screen.getByTestId('flow-position')).toHaveTextContent('step 23 of 24');
    fireEvent.click(screen.getByRole('button', { name: 'Step forward' }));
    expect(screen.getByTestId('flow-score')).toHaveTextContent(scoreText(last));

    // Click at the middle of the chart (the test setup gives every element an 800 px wide box).
    const chart = screen.getByTestId('flow-chart');
    fireEvent.pointerDown(chart, { clientX: 400, pointerId: 1 });
    fireEvent.pointerUp(chart, { pointerId: 1 });
    const total = 4 * 720;
    const gx = ((400 / 800) * 600 - 40) / (600 - 40 - 8) * total;
    const target = indexAtX(flowPoints(archive.plays, nbaGameSec), gx);
    expect(screen.getByTestId('flow-score')).toHaveTextContent(scoreText(target));
    expect(target).toBeLessThan(last);
  });

  it('plays one burst every 10 s at 1x and every 5 s at 2x, from the start when at the end', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    await screen.findByTestId('flow-chart');
    vi.useFakeTimers();
    fireEvent.click(screen.getByRole('button', { name: 'Play' }));
    const first = stepForward(-1, ends);
    expect(screen.getByTestId('flow-score')).toHaveTextContent(scoreText(first));
    act(() => vi.advanceTimersByTime(REPLAY_TICK_MS - 1));
    expect(screen.getByTestId('flow-score')).toHaveTextContent(scoreText(first));
    act(() => vi.advanceTimersByTime(1));
    const second = stepForward(first, ends);
    expect(screen.getByTestId('flow-score')).toHaveTextContent(scoreText(second));
    expect(screen.getByTestId('flow-position')).toHaveTextContent('step 2 of 24');

    fireEvent.click(screen.getByRole('button', { name: '2x' }));
    act(() => vi.advanceTimersByTime(REPLAY_TICK_MS / 2));
    expect(screen.getByTestId('flow-position')).toHaveTextContent('step 3 of 24');

    fireEvent.click(screen.getByRole('button', { name: 'Pause' }));
    act(() => vi.advanceTimersByTime(REPLAY_TICK_MS * 3));
    expect(screen.getByTestId('flow-position')).toHaveTextContent('step 3 of 24');
  });
});

describe('Game flow sub-tabs (whole-game views)', () => {
  const leaders = (ids: string[]) => ({
    season_totals: {
      players: {
        player_id: ids,
        team: ids.map(() => 'DET'),
        games: ids.map(() => 20),
        min: ids.map(() => 600),
        pts: ids.map(() => 100),
        fga: ids.map(() => 90),
        fta: ids.map(() => 20),
        fg3m: ids.map(() => 10),
        fg3a: ids.map(() => 30),
      },
    },
  });

  afterEach(() => resetSeasonLinesCache());

  it('opens on the replay and lists the four extra views', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    expect(await screen.findByTestId('flow-chart')).toBeInTheDocument();
    const tabs = screen.getAllByRole('tab').map((t) => t.textContent);
    expect(tabs).toEqual(['Replay', 'Advanced', 'Key moments', 'Rotation', 'Hot & cold']);
    expect(screen.getByRole('tab', { name: 'Replay' })).toHaveAttribute('aria-selected', 'true');
  });

  it('shows the whole-game Advanced, Rotation and Key moments views', async () => {
    stubFetch({ status: 200, body: archive });
    render(<GameFlowTab gameId={archive.gameId} />);
    await screen.findByTestId('flow-chart');
    fireEvent.click(screen.getByRole('tab', { name: 'Advanced' }));
    expect(screen.queryByTestId('flow-chart')).not.toBeInTheDocument();
    expect(screen.getByRole('tabpanel')).toHaveTextContent(/DET/);
    fireEvent.click(screen.getByRole('tab', { name: 'Rotation' }));
    expect(screen.getByRole('tabpanel')).toHaveTextContent('Green names finished the game on the floor.');
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.getByRole('tabpanel')).toHaveTextContent('No win probability was stored for this game.');
  });

  it('loads season lines only when Hot & cold opens', async () => {
    const box = adaptBox((loadSummary('summary_401909088.json') as { boxscore: unknown }).boxscore)!;
    const ids = box.teams.flatMap((t) => t.players.map((p) => p.id));
    const fetchMock = vi.fn(async (url: string) =>
      url === seasonLinesUrl()
        ? ({ ok: true, status: 200, json: async () => leaders(ids) } as Response)
        : ({ ok: true, status: 200, json: async () => archive } as Response),
    );
    vi.stubGlobal('fetch', fetchMock);
    render(<GameFlowTab gameId={archive.gameId} />);
    await screen.findByTestId('flow-chart');
    expect(fetchMock).not.toHaveBeenCalledWith(seasonLinesUrl());
    fireEvent.click(screen.getByRole('tab', { name: 'Hot & cold' }));
    expect(await screen.findByText(/this game\u2019s minutes/)).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledWith(seasonLinesUrl());
  });
});
