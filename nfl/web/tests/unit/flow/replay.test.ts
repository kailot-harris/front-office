/** Replay bursts (one per drive, OT included), stepping, and score / stat values at given play indices. */
import { describe, expect, it } from 'vitest';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import otFixture from '../../fixtures/flow/espn_summary_ot_final.json';
import { summaryToArchive } from '@/lib/flow/nflArchive';
import { archiveDrivesToLive, archivePlaysToLive, nflBursts, nflStatLinesAt } from '@/lib/flow/nflReplay';
import { REPLAY_BURST_MS, REPLAY_SPEEDS, burstOf, indexAtX, stepBack, stepForward } from '@/lib/flow/replay';
import { gameSecondsAt } from '@/lib/live/liveClock';

const archiveOf = (raw: unknown) => {
  const r = summaryToArchive(raw, new Date('2026-12-05T00:00:00Z'));
  if (!r.ok) throw new Error(r.error);
  return r.archive;
};
const REG = archiveOf(regFixture);
const OT = archiveOf(otFixture);

describe('bursts', () => {
  it('one burst per drive, contiguous and covering every play', () => {
    for (const [a, fx] of [[REG, regFixture], [OT, otFixture]] as const) {
      const b = nflBursts(a);
      expect(b).toHaveLength(fx.drives.previous.length);
      expect(b[0].start).toBe(0);
      expect(b[b.length - 1].end).toBe(a.plays.length - 1);
      for (let k = 1; k < b.length; k++) expect(b[k].start).toBe(b[k - 1].end + 1);
      b.forEach((x, k) => expect(x.end - x.start + 1).toBe(fx.drives.previous[k].plays.length));
    }
  });

  it('regulation boundaries', () => {
    const b = nflBursts(REG);
    expect(b).toHaveLength(21);
    expect(b.slice(0, 3)).toEqual([
      { key: 0, start: 0, end: 4 },
      { key: 1, start: 5, end: 13 },
      { key: 2, start: 14, end: 28 },
    ]);
    expect(b[20]).toEqual({ key: 20, start: 163, end: 182 });
  });

  it('overtime drives are their own bursts', () => {
    const b = nflBursts(OT);
    expect(b).toHaveLength(24);
    const ot = b.filter((x) => OT.plays[x.start].period > 4);
    expect(ot).toEqual([
      { key: 22, start: 185, end: 190 },
      { key: 23, start: 191, end: 201 },
    ]);
    expect(OT.plays[184].period).toBe(4);
    expect(OT.plays[185].period).toBe(5);
  });
});

describe('stepping', () => {
  const b = nflBursts(REG);
  it('forward: from before kickoff to the end of the first drive, then drive by drive, then stays at the end', () => {
    expect(stepForward(b, -1)).toBe(4);
    expect(stepForward(b, 4)).toBe(13);
    expect(stepForward(b, 7)).toBe(13); // mid-drive: finish the drive
    expect(stepForward(b, 182)).toBe(182);
  });
  it('back: to the end of the previous drive, or before kickoff', () => {
    expect(stepBack(b, 13)).toBe(4);
    expect(stepBack(b, 7)).toBe(4);
    expect(stepBack(b, 4)).toBe(-1);
    expect(stepBack(b, -1)).toBe(-1);
  });
  it('steps through overtime drives', () => {
    const o = nflBursts(OT);
    expect(stepForward(o, 184)).toBe(190);
    expect(stepForward(o, 190)).toBe(201);
    expect(stepBack(o, 201)).toBe(190);
    expect(burstOf(o, 186)).toBe(22);
  });
  it('one burst per 10 s at 1x; speeds 1x and 2x', () => {
    expect(REPLAY_BURST_MS).toBe(10_000);
    expect([...REPLAY_SPEEDS]).toEqual([1, 2]);
  });
  it('chart position maps to the last play at or before it', () => {
    const xs = REG.plays.map((p) => gameSecondsAt(p.period, p.clockSec));
    expect(indexAtX(xs, -1)).toBe(-1);
    expect(indexAtX(xs, 1e9)).toBe(REG.plays.length - 1);
    const mid = indexAtX(xs, 1800);
    expect(xs[mid]).toBeLessThanOrEqual(1800);
    expect(xs[mid + 1]).toBeGreaterThan(1800);
  });
});

describe('score and stat lines at an index', () => {
  it('before kickoff all zero', () => {
    const s = nflStatLinesAt(REG, -1);
    expect(s.home).toEqual({ score: 0, drives: 0, scoringDrives: 0, scrimmagePlays: 0, scrimmageYards: 0, turnovers: 0 });
    expect(s.away).toEqual(s.home);
  });
  it('regulation game: after the first drive, at play 99, and at the end', () => {
    expect(nflStatLinesAt(REG, 4).away).toEqual({ score: 0, drives: 1, scoringDrives: 0, scrimmagePlays: 3, scrimmageYards: 7, turnovers: 0 });
    expect(nflStatLinesAt(REG, 99)).toEqual({
      home: { score: 14, drives: 6, scoringDrives: 2, scrimmagePlays: 30, scrimmageYards: 248, turnovers: 0 },
      away: { score: 17, drives: 7, scoringDrives: 3, scrimmagePlays: 35, scrimmageYards: 285, turnovers: 0 },
    });
    const end = nflStatLinesAt(REG, 182);
    expect([end.home.score, end.away.score]).toEqual([REG.home.score, REG.away.score]);
    expect(end.home.drives + end.away.drives).toBe(21);
    expect(end).toEqual({
      home: { score: 20, drives: 11, scoringDrives: 3, scrimmagePlays: 65, scrimmageYards: 430, turnovers: 2 },
      away: { score: 38, drives: 10, scoringDrives: 6, scrimmagePlays: 57, scrimmageYards: 486, turnovers: 0 },
    });
  });
  it('overtime game: after the first drive and at the walk-off', () => {
    expect(nflStatLinesAt(OT, 9).home).toEqual({ score: 3, drives: 1, scoringDrives: 1, scrimmagePlays: 7, scrimmageYards: 48, turnovers: 0 });
    const tied = nflStatLinesAt(OT, 184);
    expect(tied.home.score).toBe(tied.away.score);
    expect(nflStatLinesAt(OT, 201)).toEqual({
      home: { score: 26, drives: 12, scoringDrives: 6, scrimmagePlays: 74, scrimmageYards: 379, turnovers: 0 },
      away: { score: 23, drives: 12, scoringDrives: 5, scrimmagePlays: 60, scrimmageYards: 376, turnovers: 1 },
    });
  });
  it('drives so far: the drive holding the index is in progress until its last play', () => {
    const d = archiveDrivesToLive(REG, 99);
    expect(d).toHaveLength(13);
    expect(d[12].inProgress).toBe(true);
    expect(archiveDrivesToLive(REG, 4)).toHaveLength(1);
    expect(archiveDrivesToLive(REG, 4)[0].inProgress).toBe(false);
    expect(archiveDrivesToLive(REG).every((x) => !x.inProgress)).toBe(true);
  });
  it('archived plays convert to live plays in order', () => {
    const live = archivePlaysToLive(OT);
    expect(live.map((p) => p.order)).toEqual(OT.plays.map((_, i) => i));
    expect(live[201].homeScore).toBe(26);
  });
});
