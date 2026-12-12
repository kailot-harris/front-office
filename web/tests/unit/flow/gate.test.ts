import { describe, expect, it } from 'vitest';
import {
  BACKOFF_MINUTES,
  afterArchived,
  afterNotFinal,
  backoffMs,
  computeMedians,
  expectedEnd,
  gameSpans,
  gateGame,
  initialGameState,
  median,
  refreshExpectedEnd,
} from '@/components/fo-shared/live/flow/gate';
import type { FlowMedians } from '@/components/fo-shared/live/flow/gate';
import { REGULATION_PERIODS } from '@/lib/gameClock';
import { archiveOf } from './fixtures';

const MIN = 60_000;
const START = '2026-12-04T00:00:00.000Z';
const t0 = Date.parse(START);
// Test medians only (round numbers so the arithmetic is readable); real ones come from archived files.
const M: FlowMedians = { regulationSec: 8000, regulationN: 10, perOtSec: 900, perOtN: 3 };
const BOOT: FlowMedians = { regulationSec: null, regulationN: 0, perOtSec: null, perOtN: 0 };

describe('gate: expected end and due checks', () => {
  it('expected end = start + regulation median, plus the per-OT median for each OT period', () => {
    expect(expectedEnd(START, 0, M)).toBe(new Date(t0 + 8000_000).toISOString());
    expect(expectedEnd(START, 2, M)).toBe(new Date(t0 + (8000 + 2 * 900) * 1000).toISOString());
  });

  it('is not due before the start or before the expected end', () => {
    const g = initialGameState(START, 0, M);
    expect(gateGame(g, t0 - MIN)).toEqual({ due: false, reason: 'not_started' });
    expect(gateGame(g, t0 + 60 * MIN)).toEqual({ due: false, reason: 'before_expected_end' });
    expect(gateGame(g, t0 + 8000_000)).toEqual({ due: true, reason: 'due' });
    expect(gateGame(afterArchived(g), t0 + 8000_000)).toEqual({ due: false, reason: 'archived' });
  });

  it('backs off +5, +10, +20, +40 minutes, then every 60 minutes (cap)', () => {
    expect(BACKOFF_MINUTES).toEqual([5, 10, 20, 40, 60]);
    let g = initialGameState(START, 0, M);
    let now = Date.parse(g.expectedEnd!);
    const waits: number[] = [];
    for (let i = 0; i < 7; i++) {
      expect(gateGame(g, now).due).toBe(true);
      g = afterNotFinal(g, now);
      const wait = Date.parse(g.nextCheck) - now;
      waits.push(wait / MIN);
      expect(gateGame(g, now + wait - 1)).toEqual({ due: false, reason: 'backoff_wait' });
      now += wait;
    }
    expect(waits).toEqual([5, 10, 20, 40, 60, 60, 60]);
    expect(backoffMs(99)).toBe(60 * MIN);
  });

  it('overtime pushes the expected end later and restarts the back-off from it', () => {
    let g = initialGameState(START, 0, M);
    const end0 = Date.parse(g.expectedEnd!);
    g = afterNotFinal(afterNotFinal(g, end0), end0 + 5 * MIN);
    expect(g.step).toBe(2);
    g = refreshExpectedEnd(g, 1, M);
    expect(Date.parse(g.expectedEnd!)).toBe(end0 + 900_000);
    expect(g.step).toBe(0);
    expect(g.nextCheck).toBe(g.expectedEnd);
    expect(gateGame(g, end0 + 10 * MIN)).toEqual({ due: false, reason: 'before_expected_end' });
    expect(gateGame(g, end0 + 900_000).due).toBe(true);
    // Same OT count again: no reset.
    const again = refreshExpectedEnd(afterNotFinal(g, end0 + 900_000), 1, M);
    expect(again.step).toBe(1);
  });

  it('bootstrap: with a null median every started, non-final game is due on every run', () => {
    const g = initialGameState(START, 0, BOOT);
    expect(g.expectedEnd).toBeNull();
    expect(gateGame(g, t0 - MIN)).toEqual({ due: false, reason: 'not_started' });
    for (const after of [1, 30, 200, 2000]) expect(gateGame(g, t0 + after * MIN)).toEqual({ due: true, reason: 'bootstrap' });
    // A not-final check leaves the entry unchanged, so the state file does not churn.
    expect(afterNotFinal(g, t0 + 30 * MIN)).toEqual(g);
    // An OT game with no OT median yet is also in bootstrap.
    const noOt: FlowMedians = { ...M, perOtSec: null, perOtN: 0 };
    expect(expectedEnd(START, 1, noOt)).toBeNull();
    expect(gateGame(refreshExpectedEnd(initialGameState(START, 0, noOt), 1, noOt), t0 + MIN).reason).toBe('bootstrap');
  });
});

describe('gate: medians from archived files', () => {
  const reg = archiveOf('summary_401909088.json');
  const ot = archiveOf('summary_401909299_ot.json');
  const wall = (a: typeof reg, pred: (p: (typeof reg.plays)[number]) => boolean) =>
    a.plays.filter((p) => p.wallclock && pred(p)).map((p) => Date.parse(p.wallclock!));

  it('measures first-play to last-regulation-play and per-OT spans from wallclocks', () => {
    const first = Math.min(...wall(reg, () => true));
    const lastQ4 = Math.max(...wall(reg, (p) => p.period === 4));
    expect(gameSpans(reg, REGULATION_PERIODS)).toEqual({ regulationSec: (lastQ4 - first) / 1000, otSec: [] });

    const s = gameSpans(ot, REGULATION_PERIODS);
    const otEnd = Math.max(...wall(ot, (p) => p.period === 5));
    const q4End = Math.max(...wall(ot, (p) => p.period === 4));
    expect(s.otSec).toEqual([(otEnd - q4End) / 1000]);
    expect(s.regulationSec).toBe((q4End - Math.min(...wall(ot, () => true))) / 1000);
    // Sanity: a game takes hours on the wall clock, an OT period tens of minutes.
    expect(s.regulationSec!).toBeGreaterThan(3600);
    expect(s.otSec[0]).toBeGreaterThan(5 * 60);
  });

  it('computes medians with sample sizes; empty input gives null medians (bootstrap)', () => {
    const r = gameSpans(reg, REGULATION_PERIODS).regulationSec!;
    const o = gameSpans(ot, REGULATION_PERIODS);
    expect(computeMedians([reg, ot], REGULATION_PERIODS)).toEqual({
      regulationSec: (r + o.regulationSec!) / 2,
      regulationN: 2,
      perOtSec: o.otSec[0],
      perOtN: 1,
    });
    expect(computeMedians([], REGULATION_PERIODS)).toEqual(BOOT);
    expect(computeMedians([reg], REGULATION_PERIODS)).toMatchObject({ regulationN: 1, perOtSec: null, perOtN: 0 });
    expect(median([3, 1, 2])).toBe(2);
    expect(median([])).toBeNull();
  });
});
