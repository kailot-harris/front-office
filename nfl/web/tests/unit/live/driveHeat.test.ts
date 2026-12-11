import { describe, expect, it } from 'vitest';
import { driveHeat } from '@/lib/live/driveHeat';
import type { LiveDrive, LivePlay } from '@/lib/live/espnAdapter';

const HOME = 'h';
const AWAY = 'a';

function drive(id: string, teamId: string | null, extra: Partial<LiveDrive> = {}): LiveDrive {
  return { id, teamId, abbr: teamId === HOME ? 'HOM' : 'AWY', period: 1, startClock: '', startText: '', endText: '', plays: null, yards: null, time: '', result: 'Punt', isScore: false, inProgress: false, ...extra };
}
function play(seq: number, driveId: string | null, period: number, clockSec: number): LivePlay {
  return { seq, order: seq, period, clockSec, homeScore: 0, awayScore: 0, text: '', scoring: false, type: 'Rush', teamId: null, driveId, downDistance: null, ballOn: null, yards: null, turnover: false, penalty: false };
}

// Away receives the kickoff (d1, plays 1-2), home answers (d2, plays 3-4), away drive in progress (d3, play 5).
const drives = [drive('d1', AWAY), drive('d2', HOME), drive('d3', AWAY, { inProgress: true, result: '' })];
// Deliberately out of game order: driveHeat sorts by feed order before aligning homeWps.
const plays = [play(3, 'd2', 1, 600), play(1, 'd1', 1, 900), play(2, 'd1', 1, 780), play(5, 'd3', 2, 850), play(4, 'd2', 1, 300)];
const KICKOFF = 0.6;
// Home WP after plays 1..5 in game order.
const wps = [0.58, 0.5, 0.55, 0.7, 0.65];

describe('driveHeat', () => {
  const r = driveHeat(drives, plays, wps, HOME, KICKOFF);
  const byId = Object.fromEntries(r.drives.map((d) => [d.driveId, d]));

  it('uses the kickoff WP as the baseline for the first drive and signs it for the away offense', () => {
    // Home went 0.60 -> 0.50, so away gained 10 points.
    expect(byId.d1.side).toBe('away');
    expect(byId.d1.homeWpBefore).toBe(KICKOFF);
    expect(byId.d1.homeWpAfter).toBe(0.5);
    expect(byId.d1.swing).toBeCloseTo(0.1, 10);
  });

  it('signs a home drive from the previous play to its last play', () => {
    // Before = after seq 2 (0.50), after = after seq 4 (0.70).
    expect(byId.d2.side).toBe('home');
    expect(byId.d2.swing).toBeCloseTo(0.2, 10);
  });

  it('includes the in-progress drive with its swing so far', () => {
    expect(byId.d3.inProgress).toBe(true);
    expect(byId.d3.swing).toBeCloseTo(0.05, 10); // home 0.70 -> 0.65, away +5
    expect(byId.d3.start).toEqual({ period: 2, clockSec: 850, gameSec: 950 });
  });

  it('gives each drive the game time of its first and last plays', () => {
    expect(byId.d1.start).toEqual({ period: 1, clockSec: 900, gameSec: 0 });
    expect(byId.d1.end).toEqual({ period: 1, clockSec: 780, gameSec: 120 });
    expect(byId.d2.end?.gameSec).toBe(600);
  });

  it('scales to the largest |swing| in the game', () => {
    expect(r.maxAbsSwing).toBeCloseTo(0.2, 10);
  });

  it('a home drive that loses WP is negative', () => {
    const lost = driveHeat([drive('x', HOME)], [play(1, 'x', 1, 900)], [0.4], HOME, 0.5);
    expect(lost.drives[0].swing).toBeCloseTo(-0.1, 10);
    expect(lost.maxAbsSwing).toBeCloseTo(0.1, 10);
  });

  it('a drive whose plays are not in the list gets no swing and no time, and does not move the scale', () => {
    const missing = driveHeat([...drives, drive('ghost', HOME)], plays, wps, HOME, KICKOFF);
    const g = missing.drives.find((d) => d.driveId === 'ghost')!;
    expect(g.swing).toBeNull();
    expect(g.start).toBeNull();
    expect(g.end).toBeNull();
    expect(missing.maxAbsSwing).toBeCloseTo(0.2, 10);
  });

  it('gives no swing when the WP series does not cover the drive or the offense is unknown', () => {
    const short = driveHeat(drives, plays, wps.slice(0, 3), HOME, KICKOFF);
    expect(short.drives.map((d) => d.swing === null)).toEqual([false, true, true]);
    const noTeam = driveHeat([drive('d1', null)], plays, wps, HOME, KICKOFF);
    expect(noTeam.drives[0].side).toBeNull();
    expect(noTeam.drives[0].swing).toBeNull();
    expect(noTeam.maxAbsSwing).toBe(0);
  });
});

describe('driveHeat with a missing probability (front-office#352)', () => {
  it('gives no swing where a probability is null, and keeps the others', () => {
    const r = driveHeat(drives, plays, [0.58, null, 0.55, 0.7, 0.65], HOME, null);
    const byId = Object.fromEntries(r.drives.map((d) => [d.driveId, d]));
    expect(byId.d1.swing).toBeNull();
    expect(byId.d1.homeWpBefore).toBeNull();
    expect(byId.d2.swing).toBeNull();
    expect(byId.d3.swing).toBeCloseTo(-(0.65 - 0.7), 10);
  });
});
