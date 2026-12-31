// @vitest-environment jsdom
import React from 'react';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { GameFlowReplay } from '../../components/fo-shared/live/flow/GameFlowReplay';
import { GameFlowTab, NO_REPLAY_MESSAGE } from '../../components/fo-shared/live/flow/GameFlowTab';
import { flowArchiveUrl, loadFlowArchive } from '../../components/fo-shared/live/flow/useFlowArchive';
import { parseArchive, type FlowArchive, type FlowPlay } from '../../components/fo-shared/live/flow/archive.js';
import { REPLAY_TICK_MS, burstEnds, flowPoints } from '../../components/fo-shared/live/flow/replay.js';

/**
 * Shared Game flow components (front-office#434). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 *
 * Uses one real archive (MLB 824056, 2026-04-03, 10 innings) with a sport-neutral position:
 * one chart step per play and one replay burst per period. The runs and stop streaks list uses
 * hand-built basketball plays.
 */
afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const RAW = JSON.parse(readFileSync(join(__dirname, '../../components/fo-shared/live/flow/_fixtures/mlb_flow_824056.json'), 'utf8'));
const parsed = parseArchive(RAW);
if (!parsed.ok) throw new Error(parsed.error);
const ARCHIVE: FlowArchive = parsed.archive;
const N = ARCHIVE.plays.length;

function Replay({ archive = ARCHIVE }: { archive?: FlowArchive }) {
  const ends = burstEnds(archive.plays.map((p) => p.period - 1), archive.periods);
  const points = flowPoints(archive.plays, (p) => p.order);
  const periods = Array.from({ length: archive.periods }, (_, i) => ({ start: archive.plays.find((p) => p.period === i + 1)?.order ?? 0, label: String(i + 1) }));
  return <GameFlowReplay archive={archive} ends={ends} points={points} totalX={N} periods={periods} playLabel={(p) => `Inning ${p.period}`} />;
}

describe('GameFlowReplay', () => {
  it('opens at the final play with the final score and the stored win probability', () => {
    render(<Replay />);
    const last = ARCHIVE.plays[N - 1];
    expect(screen.getByTestId('flow-score').textContent).toBe(`${ARCHIVE.away.abbr} ${last.awayScore} - ${last.homeScore} ${ARCHIVE.home.abbr}`);
    expect(screen.getByTestId('flow-wp').textContent).toBe(`${ARCHIVE.home.abbr} win probability ${Math.round((last.homeWp as number) * 100)}%`);
    expect(screen.getByTestId('flow-position').textContent).toBe(`Inning ${last.period} · step ${ARCHIVE.periods} of ${ARCHIVE.periods}`);
    expect(screen.getByTestId('flow-chart').getAttribute('data-mode')).toBe('wp');
    expect(screen.getAllByTestId('flow-chart-period')).toHaveLength(ARCHIVE.periods);
  });

  it('steps back one period at a time and plays forward on the tick', () => {
    vi.useFakeTimers();
    render(<Replay />);
    fireEvent.click(screen.getByLabelText('Play'));
    expect(screen.getByTestId('flow-position').textContent).toContain('Inning 1 ·');
    act(() => {
      vi.advanceTimersByTime(REPLAY_TICK_MS);
    });
    expect(screen.getByTestId('flow-position').textContent).toContain('Inning 2 ·');
    fireEvent.click(screen.getByLabelText('Step back'));
    expect(screen.getByTestId('flow-position').textContent).toContain('Inning 1 ·');
    expect(screen.getByLabelText('Play').getAttribute('aria-pressed')).toBe('false');
  });

  it('takes a sport\'s narrower archive type, and shows no text for a play without any', () => {
    type Narrow = FlowArchive & { plays: (FlowPlay & { text: string | null; mlb: { half: string } })[] };
    const narrow = { ...ARCHIVE, plays: ARCHIVE.plays.map((p, i) => ({ ...p, text: i === N - 1 ? null : p.text, mlb: { half: 'top' } })) } as Narrow;
    const ends = burstEnds(narrow.plays.map((p) => p.period - 1), narrow.periods);
    render(
      <GameFlowReplay<Narrow>
        archive={narrow}
        ends={ends}
        points={flowPoints(narrow.plays, (p) => p.order)}
        totalX={N}
        periods={[{ start: 0, label: '1' }]}
        playLabel={(p) => `${p.mlb.half} ${p.period}`}
      />,
    );
    expect(screen.getByTestId('flow-position').textContent).toBe(`top ${ARCHIVE.plays[N - 1].period} · step ${ARCHIVE.periods} of ${ARCHIVE.periods}`);
    expect(screen.getByTestId('flow-play-text').textContent).toBe('');
  });

  it('draws the score margin when the archive has no stored win probability', () => {
    const noWp = { ...ARCHIVE, wpInputs: {}, plays: ARCHIVE.plays.map((p) => ({ ...p, homeWp: null })) } as FlowArchive;
    render(<Replay archive={noWp} />);
    expect(screen.getByTestId('flow-chart').getAttribute('data-mode')).toBe('margin');
    expect(screen.queryByTestId('flow-wp')).toBeNull();
  });
});

describe('GameFlowReplay runs and stop streaks', () => {
  type Row = [side: 'home' | 'away', type: string, points?: number, names?: string[]];
  const lost: Row = ['away', 'Out of Bounds - Lost Ball Turnover'];
  const stolen: Row = ['away', 'Bad Pass Turnover', 0, ['A', 'B']];
  const lostHome: Row = ['home', 'Out of Bounds - Lost Ball Turnover'];
  const homeBasket: Row = ['home', 'Jump Shot', 2];
  const awayBasket: Row = ['away', 'Jump Shot', 2];

  /** The real archive's shell with hand-built basketball plays, one clock step apart. */
  function basketball(sport: 'nba' | 'wnba' | 'nfl', rows: Row[]): FlowArchive {
    let homeScore = 0;
    let awayScore = 0;
    const plays = rows.map(([side, type, points = 0, athleteNames = ['A']], i) => {
      if (side === 'home') homeScore += points;
      else awayScore += points;
      const block = { points, shooting: type === 'Jump Shot', athleteNames };
      return { order: i, period: 1, clockSec: 700 - i, wallclock: null, homeScore, awayScore, side, type, text: '', scoring: points > 0, athleteIds: [], homeWp: 0.5, [sport]: block };
    });
    const team = { id: '1', name: 'Team', score: 0 };
    return { ...ARCHIVE, sport, periods: 1, plays, home: { ...team, abbr: 'DET' }, away: { ...team, abbr: 'BOS' } } as FlowArchive;
  }

  function show(archive: FlowArchive) {
    const n = archive.plays.length;
    render(
      <GameFlowReplay
        archive={archive}
        ends={archive.plays.map((_, i) => i)}
        points={flowPoints(archive.plays, (p) => p.order)}
        totalX={n}
        periods={[{ start: 0, label: '1' }]}
        playLabel={(p) => `play ${p.order}`}
        runLabels
      />,
    );
  }

  /** DET 10-0 with 5 stops (plays 1 to 10), then 5 more BOS stops with no run (plays 12 to 21). */
  const RUN = [awayBasket, lost, homeBasket, stolen, homeBasket, lost, homeBasket, stolen, homeBasket, lost, homeBasket];
  const QUIET = [awayBasket, ...Array.from({ length: 5 }, () => [lostHome, lost]).flat(), homeBasket, awayBasket];
  const ROWS = [...RUN, ...QUIET];

  for (const sport of ['nba', 'wnba'] as const) {
    it(`${sport}: adds the stops to a run and lists other streaks on their own, in game order`, () => {
      show(basketball(sport, ROWS));
      const chips = within(screen.getByTestId('flow-run-chips')).getAllByRole('button');
      expect(chips.map((c) => c.getAttribute('data-testid'))).toEqual(['flow-run-chip', 'flow-stop-chip', 'flow-stop-chip']);
      expect(within(chips[0]).getByText('Run')).toBeTruthy();
      expect(within(chips[0]).getByText('DET 10-0')).toBeTruthy();
      expect(within(chips[0]).getByText('5 straight stops: 5 turnovers (2 forced)')).toBeTruthy();
      expect(within(chips[1]).getByText('Stops')).toBeTruthy();
      expect(within(chips[1]).getByText('BOS 5 straight stops')).toBeTruthy();
      expect(within(chips[1]).getByText('5 turnovers')).toBeTruthy();
      expect(within(chips[2]).getByText('DET 5 straight stops')).toBeTruthy();
      expect(screen.getByText('Runs (10-0+) and stop streaks (5+) · 3')).toBeTruthy();
    });
  }

  it('tells the two kinds apart by marker shape as well as by tag', () => {
    show(basketball('nba', ROWS));
    const marker = (el: Element) => el.querySelector('[aria-hidden="true"]')?.className;
    expect(marker(screen.getByTestId('flow-run-chip'))).toBe('fo-flow-dot fo-flow-dot-home');
    expect(marker(screen.getAllByTestId('flow-stop-chip')[0])).toBe('fo-flow-dot fo-flow-dot-stops fo-flow-dot-away');
  });

  it('jumps to the last play of a stop streak', () => {
    show(basketball('nba', ROWS));
    const chip = screen.getAllByTestId('flow-stop-chip')[0];
    expect(chip.getAttribute('aria-pressed')).toBe('false');
    fireEvent.click(chip);
    expect(screen.getByTestId('flow-position').textContent).toContain('play 20 ·');
    expect(screen.getAllByTestId('flow-stop-chip')[0].getAttribute('aria-pressed')).toBe('true');
  });

  it('shows only what had happened by the current play', () => {
    show(basketball('nba', ROWS));
    fireEvent.click(screen.getByTestId('flow-run-chip'));
    expect(screen.getByTestId('flow-position').textContent).toContain('play 10 ·');
    expect(screen.queryAllByTestId('flow-stop-chip')).toEqual([]);
    expect(screen.getByText('Runs (10-0+) and stop streaks (5+) · 1')).toBeTruthy();
  });

  it('leaves the list of any other sport as it was', () => {
    show(basketball('nfl', ROWS));
    const list = screen.getByTestId('flow-run-chips');
    expect(within(list).getByText('Unanswered Runs (10-0+ · 1)')).toBeTruthy();
    expect(within(list).getByText('Click any run to jump to its peak')).toBeTruthy();
    expect(within(list).getAllByRole('button')).toHaveLength(1);
    expect(list.textContent).not.toMatch(/stops/i);
    expect(screen.getByTestId('game-flow-replay').querySelector('style')?.textContent).not.toContain('stops');
  });
});

describe('GameFlowTab and loadFlowArchive', () => {
  const respond = (status: number, body?: unknown) =>
    vi.fn(async () => ({ status, ok: status >= 200 && status < 300, json: async () => body }) as Response);

  it('builds the archive URL under the app base path', () => {
    expect(flowArchiveUrl('/front-office/mlb', '824056')).toBe('/front-office/mlb/data/flow/824056.json');
  });

  it('reads a 404 as not archived, a bad file or another game as an error', async () => {
    expect(await loadFlowArchive('', '1', respond(404))).toEqual({ status: 'missing' });
    expect(await loadFlowArchive('', '1', respond(500))).toEqual({ status: 'error', message: 'HTTP 500' });
    expect(await loadFlowArchive('', '1', respond(200, { nope: 1 }))).toEqual({ status: 'error', message: 'Replay file is malformed.' });
    expect(await loadFlowArchive('', '1', respond(200, RAW))).toEqual({ status: 'error', message: `Replay file is for game ${ARCHIVE.gameId}.` });
    expect((await loadFlowArchive('', ARCHIVE.gameId, respond(200, RAW))).status).toBe('ready');
  });

  it('shows the not-archived message, then the sport view once a file loads', async () => {
    vi.stubGlobal('fetch', respond(404));
    const { unmount } = render(<GameFlowTab gameId="1" basePath="" renderArchive={() => <p>view</p>} />);
    expect(await screen.findByTestId('flow-missing')).toBeTruthy();
    expect(screen.getByTestId('flow-missing').textContent).toBe(NO_REPLAY_MESSAGE);
    unmount();
    vi.stubGlobal('fetch', respond(200, RAW));
    render(<GameFlowTab gameId={ARCHIVE.gameId} basePath="" renderArchive={(a) => <p data-testid="sport-view">{a.home.abbr}</p>} />);
    expect((await screen.findByTestId('sport-view')).textContent).toBe(ARCHIVE.home.abbr);
  });
});
