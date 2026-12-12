import { afterEach, describe, expect, it } from 'vitest';
import { mkdtempSync, readFileSync, readdirSync, rmSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { runNbaProducer as runProducer, datesBetween, STATE_FILE, type ProducerOptions } from '@/lib/flow/nbaProducer';
import { parseNbaArchive } from '@/lib/flow/nbaFlow';

const FlowArchiveSchema = { parse: (raw: unknown) => { const r = parseNbaArchive(raw); if (!r.ok) throw new Error(r.error); return r.archive; } };
const FlowStateSchema = { parse: (raw: unknown) => raw as { games: Record<string, { status: string; expectedEnd: string | null }> } };
import { scoreboardUrl } from '@/lib/live/espnAdapter';
import { parseWpContext } from '@/lib/flow/wpInputs';
import { loadSummary } from './fixtures';

const FINAL_ID = '401909088';
const LIVE_ID = '999000001';

const event = (id: string, date: string, state: 'pre' | 'in' | 'post', name: string, period: number, home: string, away: string) => ({
  id,
  date,
  status: { clock: 0, displayClock: '0:00', period, type: { name, state, completed: state === 'post' } },
  competitions: [
    {
      competitors: [
        { homeAway: 'home', score: home, team: { id: '8', abbreviation: 'DET' } },
        { homeAway: 'away', score: away, team: { id: '2', abbreviation: 'BOS' } },
      ],
    },
  ],
});

/** Mock ESPN: the 2026-10-20 slate has the fixture game (final) and one game still in progress. */
function mockFeed() {
  const calls: string[] = [];
  const fetchJson = async (url: string) => {
    calls.push(url);
    if (url.includes('scoreboard?dates=20261020')) {
      return { events: [event(FINAL_ID, '2026-10-20T19:00Z', 'post', 'STATUS_FINAL', 4, '121', '113'), event(LIVE_ID, '2026-10-21T02:30Z', 'in', 'STATUS_IN_PROGRESS', 2, '50', '48')] };
    }
    if (url.includes('scoreboard?dates=')) return { events: [] };
    if (url.includes(`summary?event=${FINAL_ID}`)) return loadSummary('summary_401909088.json');
    throw new Error(`unexpected ${url}`);
  };
  return { calls, fetchJson };
}

const dirs: string[] = [];
afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});
function opts(over: Partial<ProducerOptions> & Pick<ProducerOptions, 'fetchJson'>): ProducerOptions {
  const flowDir = mkdtempSync(path.join(tmpdir(), 'flow-'));
  dirs.push(flowDir);
  return { flowDir, dates: null, dryRun: false, now: new Date('2026-10-21T04:00:00Z'), feedBase: 'https://espn.test', delayMs: 0, wpContext: null, sleep: async () => {}, ...over };
}

describe('archive producer', () => {
  it('gated run archives the final game, keeps the live one pending, and is idempotent', async () => {
    const feed = mockFeed();
    const o = opts({ fetchJson: feed.fetchJson });
    const first = await runProducer(o);
    expect(first.mode).toBe('gated');
    expect(first.dates).toEqual(['2026-10-20', '2026-10-21']);
    expect(first.newFiles).toBe(1);
    expect(first.written).toEqual([FINAL_ID]);
    expect(first.pending).toBe(1);
    expect(first.errors).toEqual([]);
    expect(first.medians.regulationN).toBe(1);

    const file = path.join(o.flowDir, `${FINAL_ID}.json`);
    const archive = FlowArchiveSchema.parse(JSON.parse(readFileSync(file, 'utf8')));
    expect(archive.gameId).toBe(FINAL_ID);
    const state = FlowStateSchema.parse(JSON.parse(readFileSync(path.join(o.flowDir, STATE_FILE), 'utf8')));
    expect(state.games[FINAL_ID].status).toBe('archived');
    expect(state.games[LIVE_ID].status).toBe('pending');

    const before = readFileSync(file, 'utf8');
    feed.calls.length = 0;
    const second = await runProducer({ ...o });
    expect(second.newFiles).toBe(0);
    expect(second.summariesFetched).toBe(0);
    expect(second.skippedExisting).toBe(1);
    expect(feed.calls.some((u) => u.includes('summary?'))).toBe(false);
    expect(readFileSync(file, 'utf8')).toBe(before);
    // With a median known, the live game now has an expected end and is not checked again before it.
    const state2 = FlowStateSchema.parse(JSON.parse(readFileSync(path.join(o.flowDir, STATE_FILE), 'utf8')));
    expect(state2.games[LIVE_ID].expectedEnd).not.toBeNull();
    feed.calls.length = 0;
    const third = await runProducer({ ...o });
    // 10-20 is skipped (nothing due); 10-21 has no games in state yet, so it is still discovered.
    expect(third.dates).toEqual(['2026-10-21']);
    expect(feed.calls).toEqual([scoreboardUrl('https://espn.test', '20261021')]);
  });

  it('stores homeWp from the win-probability inputs when the game has a projection, null otherwise', async () => {
    const lp = { win_probability: { margin_sigma: 12, points_per_possession: 1.1, offensive_rebound_rate: 0.3 } };
    const withRow = opts({ fetchJson: mockFeed().fetchJson, wpContext: parseWpContext(lp, { matchups: [{ game_id: FINAL_ID, has_projection: true, predicted_margin: -2.5, predicted_home_win_prob: null }] }) });
    const s1 = await runProducer(withRow);
    expect(s1.noWpInputs).toEqual([]);
    const a1 = FlowArchiveSchema.parse(JSON.parse(readFileSync(path.join(withRow.flowDir, `${FINAL_ID}.json`), 'utf8')));
    expect(a1.wpInputs).toEqual({ margin: -2.5, sigma: 12 });
    expect(a1.plays.every((p) => p.homeWp != null)).toBe(true);

    const noRow = opts({ fetchJson: mockFeed().fetchJson, wpContext: parseWpContext(lp, { matchups: [] }) });
    const s2 = await runProducer(noRow);
    expect(s2.noWpInputs).toEqual([FINAL_ID]);
    const a2 = FlowArchiveSchema.parse(JSON.parse(readFileSync(path.join(noRow.flowDir, `${FINAL_ID}.json`), 'utf8')));
    expect(a2.wpInputs).toEqual({ margin: null, sigma: null });
    expect(a2.plays.every((p) => p.homeWp === null)).toBe(true);

    // No slate row, but a logged pre-game prediction (flow/_predictions.json, #386): the fallback is used and reported.
    const logged = { predictions: [{ game_id: FINAL_ID, predicted_margin: 1.5, predicted_home_win_prob: null, logged_at: '2026-10-18T02:38:27Z' }] };
    const fromLog = opts({ fetchJson: mockFeed().fetchJson, wpContext: parseWpContext(lp, { matchups: [] }, logged) });
    const s3 = await runProducer(fromLog);
    expect(s3.noWpInputs).toEqual([]);
    expect(s3.wpFromPredictionLog).toEqual([FINAL_ID]);
    const a3 = FlowArchiveSchema.parse(JSON.parse(readFileSync(path.join(fromLog.flowDir, `${FINAL_ID}.json`), 'utf8')));
    expect(a3.wpInputs).toEqual({ margin: 1.5, sigma: 12 });
    expect(s1.wpFromPredictionLog).toEqual([]);
  });

  it('dry run fetches and builds but writes nothing', async () => {
    const o = opts({ fetchJson: mockFeed().fetchJson, dryRun: true });
    const s = await runProducer(o);
    expect(s.newFiles).toBe(1);
    expect(readdirSync(o.flowDir)).toEqual([]);
  });

  it('backfill sweeps the listed dates with a delay between requests', async () => {
    const sleeps: number[] = [];
    const o = opts({ fetchJson: mockFeed().fetchJson, dates: datesBetween('2026-10-19', '2026-10-20'), delayMs: 750, sleep: async (ms) => void sleeps.push(ms) });
    const s = await runProducer(o);
    expect(s.mode).toBe('backfill');
    expect(s.dates).toEqual(['2026-10-19', '2026-10-20']);
    expect(s.scoreboardsFetched).toBe(2);
    expect(s.newFiles).toBe(1);
    expect(sleeps).toEqual([750, 750]);
    expect(existsSync(path.join(o.flowDir, `${FINAL_ID}.json`))).toBe(true);
  });
});
