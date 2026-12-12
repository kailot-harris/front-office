import { describe, expect, it, vi } from 'vitest';
import {
  BUDGET,
  createBudgetFetcher,
  gradePick,
  isClutch,
  loadLiveConfig,
  nextPollMs,
  parseLiveConfig,
  parseRetryAfter,
} from '@/components/fo-shared/liveBudget';

const ON = parseLiveConfig({ enabled: true });
const NOW = Date.parse('2026-12-10T01:00:00Z');
const live = (over: Record<string, unknown> = {}) => ({
  state: 'in' as const,
  startTime: '2026-12-10T00:00:00Z',
  period: 2,
  clockSec: 400,
  homeScore: 50,
  awayScore: 40,
  ...over,
});

describe('isClutch', () => {
  it('NBA and WNBA: last minute of Q1-Q3 regardless of score', () => {
    for (const sport of ['nba', 'wnba']) {
      expect(isClutch(sport, live({ period: 1, clockSec: 60, homeScore: 30, awayScore: 5 }))).toBe(true);
      expect(isClutch(sport, live({ period: 3, clockSec: 61 }))).toBe(false);
    }
  });
  it('NBA: Q4/OT needs 5:00 or less AND margin of 5 or fewer', () => {
    expect(isClutch('nba', live({ period: 4, clockSec: 300, homeScore: 100, awayScore: 95 }))).toBe(true);
    expect(isClutch('nba', live({ period: 4, clockSec: 300, homeScore: 100, awayScore: 94 }))).toBe(false);
    expect(isClutch('nba', live({ period: 4, clockSec: 301, homeScore: 100, awayScore: 100 }))).toBe(false);
    expect(isClutch('nba', live({ period: 5, clockSec: 200, homeScore: 110, awayScore: 108 }))).toBe(true);
  });
  it('breaks and non-live games are never clutch', () => {
    expect(isClutch('nba', live({ period: 1, clockSec: 0, inBreak: true }))).toBe(false);
    expect(isClutch('nba', live({ state: 'post', period: 4, clockSec: 0, homeScore: 1, awayScore: 1 }))).toBe(false);
  });
  it('NFL: last 2:00 of the first half, or Q4/OT within one score', () => {
    expect(isClutch('nfl', live({ period: 2, clockSec: 120, homeScore: 28, awayScore: 0 }))).toBe(true);
    expect(isClutch('nfl', live({ period: 1, clockSec: 30 }))).toBe(false);
    expect(isClutch('nfl', live({ period: 4, clockSec: 800, homeScore: 24, awayScore: 16 }))).toBe(true);
    expect(isClutch('nfl', live({ period: 4, clockSec: 100, homeScore: 24, awayScore: 15 }))).toBe(false);
  });
  it('MLB baseline: 7th or later and within a run, or tying run on base or at bat', () => {
    expect(isClutch('mlb', live({ period: 7, homeScore: 3, awayScore: 2 }))).toBe(true);
    expect(isClutch('mlb', live({ period: 8, homeScore: 5, awayScore: 2 }))).toBe(false);
    expect(isClutch('mlb', live({ period: 8, homeScore: 5, awayScore: 2, tyingRunOnBaseOrAtBat: true }))).toBe(true);
    expect(isClutch('mlb', live({ period: 6, homeScore: 2, awayScore: 2 }))).toBe(false);
  });
});

describe('nextPollMs', () => {
  const base = { sport: 'nba', nowMs: NOW, config: ON };
  it('stops when the config is missing or off', () => {
    expect(nextPollMs({ ...base, view: 'live', games: [live()], config: null })).toBeNull();
    expect(nextPollMs({ ...base, view: 'live', games: [live()], config: parseLiveConfig({ enabled: false }) })).toBeNull();
  });
  it('uses the view rate while a game is live', () => {
    expect(nextPollMs({ ...base, view: 'card', games: [live()] })).toBe(30_000);
    expect(nextPollMs({ ...base, view: 'live', games: [live()] })).toBe(10_000);
    expect(nextPollMs({ ...base, view: 'summary', games: [live()] })).toBe(10_000);
  });
  it('speeds every view up to 5 s in a clutch window, except the summary', () => {
    const clutch = live({ period: 4, clockSec: 120, homeScore: 99, awayScore: 98 });
    expect(nextPollMs({ ...base, view: 'card', games: [clutch] })).toBe(5_000);
    expect(nextPollMs({ ...base, view: 'live', games: [live(), clutch] })).toBe(5_000);
    expect(nextPollMs({ ...base, view: 'summary', games: [clutch] })).toBe(10_000);
  });
  it('treats a game past its scheduled start as due', () => {
    expect(nextPollMs({ ...base, view: 'live', games: [{ state: 'pre', startTime: '2026-12-10T00:55:00Z' }] })).toBe(10_000);
  });
  it('sleeps until the first start when nothing is live', () => {
    const games = [{ state: 'pre' as const, startTime: '2026-12-10T02:00:00Z' }, { state: 'post' as const, startTime: '2026-12-09T23:00:00Z' }];
    expect(nextPollMs({ ...base, view: 'card', games })).toBe(3_600_000);
    expect(nextPollMs({ ...base, view: 'live', games: [{ state: 'pre', startTime: '2026-12-10T01:00:03Z' }] })).toBe(10_000);
  });
  it('stops once every tracked game is final, but keeps looking for missing ones', () => {
    expect(nextPollMs({ ...base, view: 'live', games: [{ state: 'post', startTime: '2026-12-09T23:00:00Z' }] })).toBeNull();
    expect(nextPollMs({ ...base, view: 'live', games: [], missing: 2 })).toBe(10_000);
    expect(nextPollMs({ ...base, view: 'live', games: [] })).toBeNull();
  });
  it('backs off 30 s, 60 s, 2, 4 then 10 min, respects Retry-After, and stops after 5 failures', () => {
    const g = [live({ period: 4, clockSec: 10, homeScore: 1, awayScore: 1 })];
    expect([1, 2, 3, 4].map((failures) => nextPollMs({ ...base, view: 'live', games: g, failures }))).toEqual([30_000, 60_000, 120_000, 240_000]);
    expect(nextPollMs({ ...base, view: 'live', games: g, failures: 1, retryAfterMs: 90_000 })).toBe(90_000);
    expect(nextPollMs({ ...base, view: 'live', games: g, failures: 5 })).toBeNull();
  });
  it('config can raise the intervals but never lower them', () => {
    const slow = parseLiveConfig({ enabled: true, cardSec: 60, liveSec: 20, clutchSec: 15 });
    expect(nextPollMs({ ...base, view: 'card', games: [live()], config: slow })).toBe(60_000);
    expect(nextPollMs({ ...base, view: 'live', games: [live()], config: slow })).toBe(20_000);
    expect(nextPollMs({ ...base, view: 'live', games: [live({ period: 1, clockSec: 5 })], config: slow })).toBe(15_000);
    const fast = parseLiveConfig({ enabled: true, cardSec: 1, liveSec: 1, clutchSec: 1 });
    expect(fast).toMatchObject({ cardMs: 30_000, liveMs: 10_000, clutchMs: 5_000 });
  });
});

describe('live config', () => {
  it('anything but an explicit enabled:true is off', () => {
    expect(parseLiveConfig(null).enabled).toBe(false);
    expect(parseLiveConfig({}).enabled).toBe(false);
    expect(parseLiveConfig({ enabled: 'true' }).enabled).toBe(false);
    expect(parseLiveConfig({ enabled: true }).enabled).toBe(true);
  });
  it('a failed or invalid fetch is off', async () => {
    expect((await loadLiveConfig('/x', async () => new Response('nope', { status: 404 }))).enabled).toBe(false);
    expect((await loadLiveConfig('/x', async () => new Response('{bad json'))).enabled).toBe(false);
    expect((await loadLiveConfig('/x', async () => { throw new Error('net'); })).enabled).toBe(false);
    expect((await loadLiveConfig('/x', async () => Response.json({ enabled: true }))).enabled).toBe(true);
  });
});

describe('parseRetryAfter', () => {
  it('reads seconds or an HTTP date', () => {
    expect(parseRetryAfter('120')).toBe(120_000);
    expect(parseRetryAfter(new Date(NOW + 30_000).toUTCString(), NOW)).toBe(30_000);
    expect(parseRetryAfter(null)).toBe(0);
    expect(parseRetryAfter('soon')).toBe(0);
  });
});

describe('createBudgetFetcher', () => {
  it('shares in-flight requests and reuses results younger than the minimum age', async () => {
    let t = 0;
    const fetchImpl = vi.fn(async () => Response.json({ n: 1 }));
    const f = createBudgetFetcher({ fetchImpl, now: () => t, channel: null });
    await Promise.all([f.getJson('u', 30_000), f.getJson('u', 30_000)]);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    t = 29_000;
    await f.getJson('u', 30_000);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    await f.getJson('u', 10_000); // a faster view may refresh sooner
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });
  it('never refetches inside the 5 s floor', async () => {
    let t = 0;
    const fetchImpl = vi.fn(async () => Response.json({}));
    const f = createBudgetFetcher({ fetchImpl, now: () => t, channel: null });
    await f.getJson('u', 0);
    t = 4_999;
    await f.getJson('u', 0);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });
  it('counts failures, keeps Retry-After, does not retry immediately, and resets on success', async () => {
    const responses = [
      new Response('', { status: 429, headers: { 'Retry-After': '60' } }),
      new Response('', { status: 503 }),
      Response.json({ ok: 1 }),
    ];
    const fetchImpl = vi.fn(async () => responses.shift()!);
    let t = 0;
    const f = createBudgetFetcher({ fetchImpl, now: () => t, channel: null });
    await expect(f.getJson('u')).rejects.toThrow('HTTP 429');
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    expect(f.failuresFor('u')).toEqual({ count: 1, retryAfterMs: 60_000 });
    t = 60_000;
    await expect(f.getJson('u')).rejects.toThrow('HTTP 503');
    expect(f.failuresFor('u').count).toBe(2);
    t = 120_000;
    await expect(f.getJson('u')).resolves.toEqual({ ok: 1 });
    expect(f.failuresFor('u').count).toBe(0);
  });
  it('sends a plain GET with no custom headers (custom headers trigger a CORS preflight)', async () => {
    const fetchImpl = vi.fn(async (_u: string, _init?: RequestInit) => Response.json({}));
    await createBudgetFetcher({ fetchImpl, channel: null }).getJson('u');
    expect(fetchImpl.mock.calls[0][1]).toEqual({ cache: 'no-store' });
  });
});

describe('gradePick', () => {
  const g = (homeScore: number, awayScore: number, state: 'pre' | 'in' | 'post' = 'post') => ({ state, homeScore, awayScore, homeAbbr: 'BOS', awayAbbr: 'NYK' });
  it('grades the committed pick against the final winner', () => {
    expect(gradePick('BOS', g(110, 100))).toBe('correct');
    expect(gradePick('nyk', g(110, 100))).toBe('incorrect');
  });
  it('no grade for ties, missing picks or unfinished games', () => {
    expect(gradePick('BOS', g(20, 20))).toBeNull();
    expect(gradePick(null, g(110, 100))).toBeNull();
    expect(gradePick('BOS', g(110, 100, 'in'))).toBeNull();
  });
});

it('budget constants match the spec', () => {
  expect(BUDGET).toMatchObject({ cardMs: 30_000, liveMs: 10_000, summaryMs: 10_000, clutchMs: 5_000, floorMs: 5_000, maxFailures: 5 });
  expect(BUDGET.backoffMs).toEqual([30_000, 60_000, 120_000, 240_000, 600_000]);
});
