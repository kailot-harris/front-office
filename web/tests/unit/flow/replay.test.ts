import { describe, expect, it } from 'vitest';
import { burstAt, burstEnds, clampIndex, flowPoints, indexAtX, scoreAt, stepBack, stepForward } from '@/components/fo-shared/live/flow/replay';
import { NBA_BURST_GAME_SEC, burstsInPeriod, nbaBurstEnds, nbaBurstOf, nbaGameSec, nbaStatLinesAt, totalBursts } from '@/lib/flow/nbaReplay';
import { adaptBox } from '@/lib/live/espnAdapter';
import { archiveOf, loadSummary } from './fixtures';

const at = (period: number, clockSec: number) => ({ period, clockSec });

describe('NBA burst rule: one burst = 2 game-minutes', () => {
  it('regulation is 24 bursts (6 per 12-minute quarter)', () => {
    expect(NBA_BURST_GAME_SEC).toBe(120);
    expect(burstsInPeriod(1)).toBe(6);
    expect(totalBursts(4)).toBe(24);
  });

  it('an OT period is 3 bursts: 5 minutes = 2 + 2 + 1, rounded up to whole bursts', () => {
    expect(burstsInPeriod(5)).toBe(3);
    expect(totalBursts(5)).toBe(27);
    expect(totalBursts(6)).toBe(30);
  });

  it('puts boundary plays in the burst they close, never in another period', () => {
    expect(nbaBurstOf(at(1, 720))).toBe(0); // tip-off
    expect(nbaBurstOf(at(1, 601))).toBe(0);
    expect(nbaBurstOf(at(1, 600))).toBe(0); // 10:00 Q1 ends burst 0
    expect(nbaBurstOf(at(1, 599))).toBe(1);
    expect(nbaBurstOf(at(1, 0))).toBe(5); // end of Q1
    expect(nbaBurstOf(at(2, 720))).toBe(6); // 12:00 Q2 opens Q2
    expect(nbaBurstOf(at(4, 0))).toBe(23);
    expect(nbaBurstOf(at(5, 300))).toBe(24); // start of OT
    expect(nbaBurstOf(at(5, 180))).toBe(24); // 3:00 OT ends OT burst 1
    expect(nbaBurstOf(at(5, 60))).toBe(25);
    expect(nbaBurstOf(at(5, 59))).toBe(26); // the last 1-minute burst
    expect(nbaBurstOf(at(5, 0))).toBe(26);
  });

  it('burst ends cover every play, in feed order, for both fixtures', () => {
    for (const [f, n] of [['summary_401909088.json', 24], ['summary_401909299_ot.json', 27]] as const) {
      const a = archiveOf(f);
      const ends = nbaBurstEnds(a);
      expect(ends.length).toBe(n);
      expect(ends[n - 1]).toBe(a.plays.length - 1);
      for (let b = 1; b < n; b++) expect(ends[b]).toBeGreaterThanOrEqual(ends[b - 1]);
      // Every play up to a burst end is at or before that burst's game time.
      ends.forEach((e, b) => {
        if (e >= 0) expect(nbaBurstOf(a.plays[e])).toBeLessThanOrEqual(b);
      });
    }
  });
});

describe('replay index helpers', () => {
  const ends = burstEnds([0, 0, 1, 3, 3, 3], 5); // burst 2 is empty
  it('builds ends with empty bursts repeating the previous end', () => {
    expect(ends).toEqual([1, 2, 2, 5, 5]);
  });
  it('steps forward and back one burst', () => {
    expect(stepForward(-1, ends)).toBe(1);
    expect(stepForward(1, ends)).toBe(2);
    expect(stepForward(2, ends)).toBe(5);
    expect(stepForward(5, ends)).toBe(5);
    expect(stepBack(5, ends)).toBe(2);
    expect(stepBack(2, ends)).toBe(1);
    expect(stepBack(1, ends)).toBe(0);
    expect(burstAt(3, ends)).toBe(3);
    expect(clampIndex(99, 6)).toBe(5);
    expect(clampIndex(-3, 6)).toBe(0);
  });
});

describe('score, chart and stat lines at a play index', () => {
  const a = archiveOf('summary_401909088.json');
  const raw = loadSummary('summary_401909088.json') as { plays: { homeScore: number; awayScore: number }[]; boxscore: unknown };

  it('score after play i is that play\'s score', () => {
    for (const i of [0, 50, 250, a.plays.length - 1]) {
      expect(scoreAt(a.plays, i)).toEqual({ home: raw.plays[i].homeScore, away: raw.plays[i].awayScore });
    }
    expect(scoreAt(a.plays, a.plays.length - 1)).toEqual({ home: 121, away: 113 });
  });

  it('chart has one point per play and click-to-jump finds the last play at that time', () => {
    const pts = flowPoints(a.plays, nbaGameSec);
    expect(pts.length).toBe(a.plays.length);
    expect(pts[pts.length - 1].margin).toBe(121 - 113);
    // Jumping to 12:00 into the game lands on the last play at or before that game time
    // (Q1's last play, or a Q2 tip at 12:00 Q2, which is the same game second).
    const j = indexAtX(pts, 720);
    expect(pts[j].x).toBeLessThanOrEqual(720);
    expect(pts[j + 1].x).toBeGreaterThan(720);
    expect(j).toBeGreaterThanOrEqual(nbaBurstEnds(a)[5]);
    expect(indexAtX(pts, -10)).toBe(0);
    expect(indexAtX(pts, 1e9)).toBe(a.plays.length - 1);
  });

  it('stat lines progress with the index', () => {
    const empty = nbaStatLinesAt(a, -1);
    expect(empty.map((t) => t.players.length)).toEqual([0, 0]);
    const half = nbaStatLinesAt(a, nbaBurstEnds(a)[11]); // end of Q2
    const sumPts = (t: (typeof half)[number]) => t.players.reduce((s, p) => s + p.pts, 0);
    const halfScore = scoreAt(a.plays, nbaBurstEnds(a)[11]);
    expect(half.map((t) => t.abbr)).toEqual([a.away.abbr, a.home.abbr]);
    expect(sumPts(half[0])).toBe(halfScore.away);
    expect(sumPts(half[1])).toBe(halfScore.home);
  });

  it('final stat lines equal the ESPN box score for both fixtures', () => {
    for (const f of ['summary_401909088.json', 'summary_401909299_ot.json'] as const) {
      const g = archiveOf(f);
      const box = adaptBox((loadSummary(f) as { boxscore: unknown }).boxscore);
      const lines = nbaStatLinesAt(g, g.plays.length - 1);
      for (const t of lines) {
        const bt = box!.teams.find((x) => x.teamId === t.teamId)!;
        for (const p of t.players) {
          const b = bt.players.find((x) => x.id === p.id)!;
          for (const k of ['pts', 'fgm', 'fga', 'tpm', 'tpa', 'ftm', 'fta', 'oreb', 'dreb', 'reb', 'ast', 'stl', 'blk', 'tov', 'pf'] as const) {
            expect([f, p.name, k, p[k]]).toEqual([f, p.name, k, b[k]]);
          }
        }
      }
    }
  });
});
