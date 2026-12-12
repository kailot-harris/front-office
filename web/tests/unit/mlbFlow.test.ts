/**
 * MLB flow adapter (front-office#434): play-by-play to archive rows, game state to model
 * inputs, and the producer run end to end on one real game (LAA, 2026-04-03, 10 innings).
 * Fixtures are the Stats API answers the adapter asks for, saved with the same `fields`.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  burstOf, createMlbAdapter, createMlbWpModel, feedUrl, gameSec, listGames, liveInput,
  modelInputs, pregameLookup, rowsFromFeed, scheduleDate, scheduleUrl,
} from '@/lib/flow/mlbFlow.js';
import { archiveProblems } from '@/components/fo-shared/live/flow/archive.js';
import { runProducer } from '@/components/fo-shared/live/flow/producer.js';

const fx = (f: string) => JSON.parse(readFileSync(join(__dirname, '../fixtures/flow', f), 'utf8'));
const FEED = fx('feed_824056.json');
const SCHEDULE = fx('schedule_2026-04-03.json');
const RAW_MODEL = JSON.parse(readFileSync(join(__dirname, '../../public/data/live/live_wp_model.json'), 'utf8'));
const GAME = '824056';

/** fetchJson over the two fixtures; any other URL is a test error. */
const fetchJson = async (url: string) => {
  if (url.startsWith(scheduleUrl('2026-04-03'))) return SCHEDULE;
  if (url === feedUrl(GAME)) return FEED;
  throw new Error(`unexpected fetch ${url}`);
};

describe('rowsFromFeed', () => {
  const r = rowsFromFeed(FEED, '2026-12-12T00:00:00Z');
  if (!r.ok) throw new Error(r.error);
  const g = r.rows;

  it('reads the game, teams and final score', () => {
    expect(g.gameId).toBe(GAME);
    expect(g.season).toBe(2026);
    expect(g.date).toBe('2026-04-03');
    expect(g.gameType).toBe('R');
    expect(g.home.abbr).toBe('LAA');
    const last = g.plays.at(-1)!;
    expect([last.homeScore, last.awayScore]).toEqual([g.home.score, g.away.score]);
  });

  it('keeps one row per plate appearance, in order, with the state after it', () => {
    expect(g.plays.length).toBe(FEED.liveData.plays.allPlays.length);
    for (const row of g.plays) {
      const p = { ...row, mlb: row.mlb! };
      expect(p.clockSec).toBe(0);
      expect(p.side).toBe(p.mlb.half === 'top' ? 'away' : 'home');
      expect(p.mlb.outs).toBeGreaterThanOrEqual(0);
      expect(p.mlb.outs).toBeLessThanOrEqual(3);
      if (p.mlb.outs === 3) expect(p.mlb.bases).toBe(0);
      expect(p.mlb.bases).toBeGreaterThanOrEqual(0);
      expect(p.mlb.bases).toBeLessThanOrEqual(7);
    }
    expect(Math.max(...g.plays.map((p) => p.period))).toBe(10);
  });

  it('marks a play scoring exactly when the total went up', () => {
    let prev = 0;
    for (const p of g.plays) {
      expect(p.scoring).toBe(p.homeScore + p.awayScore > prev);
      prev = p.homeScore + p.awayScore;
    }
  });

  it('refuses a game that is not final, and one whose last play disagrees with the line score', () => {
    const live = structuredClone(FEED);
    live.gameData.status.abstractGameState = 'Live';
    expect(rowsFromFeed(live, 'x')).toEqual({ ok: false, error: 'feed: game is not final' });
    const bad = structuredClone(FEED);
    bad.liveData.linescore.teams.home.runs += 1;
    expect(rowsFromFeed(bad, 'x').ok).toBe(false);
  });
});

describe('listGames and scheduleDate', () => {
  it('lists the date\'s games with their type and extra innings', async () => {
    const r = await listGames('2026-04-03', fetchJson);
    if (!r.ok) throw new Error(r.error);
    const g = r.games.find((x) => x.gameId === GAME)!;
    expect(g).toMatchObject({ final: true, calledOff: false, otPeriods: 1, gameType: 'R' });
  });

  it('dates a game by its US Eastern calendar day', () => {
    expect(scheduleDate('2026-04-04T01:38:00Z')).toBe('2026-04-03');
    expect(scheduleDate('2026-04-04T05:00:00Z')).toBe('2026-04-04');
  });
});

describe('model inputs, chart position and replay step', () => {
  it('maps each stored play to the state before the next plate appearance', () => {
    const game = { wpInputs: { pregameHomeWp: 0.55, postseason: 1 }, plays: [
      { period: 3, homeScore: 2, awayScore: 1, mlb: { half: 'bottom', outs: 1, bases: 5 } },
    ] };
    expect(modelInputs(game as never)).toEqual([
      { state: 'in', pregameHomeProb: 0.55, inning: 3, half: 'bottom', outs: 1, bases: 5, lead: 1, postseason: true },
    ]);
  });

  it('reads ESPN middle and end of an inning as a finished half', () => {
    const base = { state: 'in', inning: 6, outs: 0, bases: null, home: { score: 3 }, away: { score: 4 } };
    expect(liveInput({ game: { ...base, half: 'middle' } as never, pregameHomeWp: 0.5 }))
      .toMatchObject({ inning: 6, half: 'top', outs: 3, bases: 0, lead: -1 });
    expect(liveInput({ game: { ...base, half: 'end' } as never, pregameHomeWp: 0.5 }))
      .toMatchObject({ inning: 6, half: 'bottom', outs: 3, bases: 0 });
    expect(liveInput({ game: { ...base, half: 'top', outs: 2, bases: { first: true, second: false, third: true } } as never, pregameHomeWp: 0.5 }))
      .toMatchObject({ half: 'top', outs: 2, bases: 5 });
  });

  it('counts three outs per half-inning on the chart and one replay step per half', () => {
    const p = (period: number, half: string, outs: number) => ({ period, mlb: { half, outs, bases: 0 } });
    expect(gameSec(p(1, 'top', 0) as never)).toBe(0);
    expect(gameSec(p(1, 'bottom', 3) as never)).toBe(6);
    expect(gameSec(p(9, 'bottom', 2) as never)).toBe(53);
    expect(burstOf(p(1, 'top', 2) as never)).toBe(0);
    expect(burstOf(p(1, 'bottom', 0) as never)).toBe(1);
    expect(burstOf(p(10, 'top', 1) as never)).toBe(18);
  });
});

describe('pregameLookup and wpInputsFor', () => {
  it('keeps only usable logged probabilities', () => {
    const m = pregameLookup([
      { game_id: 'a', home_win_probability: 0.6 },
      { game_id: 'b', home_win_probability: 1 },
      { game_id: 'c', home_win_probability: null },
    ] as never);
    expect([...m.entries()]).toEqual([['a', 0.6]]);
  });

  it('gives no inputs for a game it has not listed or has no probability for', async () => {
    const adapter = createMlbAdapter({ pregame: new Map([[GAME, 0.52]]) });
    expect(adapter.wpInputsFor(GAME)).toBeNull();
    await adapter.listGames('2026-04-03', fetchJson);
    expect(adapter.wpInputsFor(GAME)).toEqual({ pregameHomeWp: 0.52, postseason: 0 });
    expect(adapter.wpInputsFor('1')).toBeNull();
  });
});

describe('producer run on one real game', () => {
  it('writes a valid archive whose curve ends at the result', async () => {
    const written = new Map<string, any>();
    let state: any = null;
    const store = {
      readState: () => state,
      writeState: (s: any) => { state = s; },
      listArchives: () => [...written.values()],
      hasArchive: (id: string) => written.has(id),
      writeArchive: (id: string, a: any) => { written.set(id, a); },
    };
    const adapter = createMlbAdapter({ pregame: new Map([[GAME, 0.52]]) });
    const only = { ...adapter, listGames: async (d: string, f: typeof fetchJson) => {
      const r = await adapter.listGames(d, f);
      return r.ok ? { ...r, games: r.games.filter((g) => g.gameId === GAME) } : r;
    } };
    const summary = await runProducer({
      adapter: only, model: createMlbWpModel(RAW_MODEL), store, now: new Date('2026-12-12T00:00:00Z'),
      dates: ['2026-04-03'], fetchJson, delayMs: 0,
    });
    expect(summary.newFiles).toBe(1);
    const a = written.get(GAME);
    expect(archiveProblems(a)).toEqual([]);
    expect(a.modelVersion).toBe(RAW_MODEL.model_version);
    const last = a.plays.at(-1);
    expect(last.homeWp).toBe(last.homeScore > last.awayScore ? 1 : 0);
    for (const p of a.plays) expect(p.homeWp).toBeGreaterThanOrEqual(0);
  });
});

describe('mlbPlayLabel', () => {
  it('names the half, outs and runners after the play', async () => {
    const { mlbPlayLabel } = await import('@/components/flow/MlbGameFlow');
    const p = (period: number, half: string, outs: number, bases: number) => ({ period, mlb: { half, outs, bases } }) as never;
    expect(mlbPlayLabel(p(7, 'top', 2, 5))).toBe('Top 7th, 2 out, runners on 1st and 3rd');
    expect(mlbPlayLabel(p(1, 'bottom', 0, 2))).toBe('Bottom 1st, 0 out, runner on 2nd');
    expect(mlbPlayLabel(p(11, 'bottom', 1, 7))).toBe('Bottom 11th, 1 out, bases loaded');
    expect(mlbPlayLabel(p(12, 'top', 3, 0))).toBe('Top 12th, 3 out');
  });
});
