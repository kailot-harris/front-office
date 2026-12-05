import { describe, expect, it } from 'vitest';
import fixture from '../../fixtures/live/sim_summary_q3.json';
import { adaptSummary, type BoxPlayer, type BoxTeam, type LivePlay } from '@/lib/live/espnAdapter';
import { advancedPlayers, advancedTeams, effectiveFg, gameScore, possessions, teamTotals, trueShooting, usage } from '@/lib/live/boxStats';
import { keyMoments, RUN_MIN } from '@/lib/live/keyMoments';
import { buildRotation, LINEUP_SIZE, maxAbsPlusMinus, onCourtNow, type TeamRotation } from '@/lib/live/rotation';
import { gameSecondsAt, periodLabel, periodStartGameSec, formatClock } from '@/lib/live/liveClock';
import { hotCold, hotColdStatus } from '@/lib/live/hotCold';

const zero: BoxPlayer = { id: '', name: '', position: '', starter: false, dnp: false, min: 0, pts: 0, fgm: 0, fga: 0, tpm: 0, tpa: 0, ftm: 0, fta: 0, oreb: 0, dreb: 0, reb: 0, ast: 0, tov: 0, stl: 0, blk: 0, pf: 0, pm: 0 };
const bp = (o: Partial<BoxPlayer>): BoxPlayer => ({ ...zero, ...o });

describe('live clock', () => {
  it('maps period clocks to game seconds, overtime as 5 minutes', () => {
    expect(gameSecondsAt(1, 720)).toBe(0);
    expect(gameSecondsAt(3, 300)).toBe(2 * 720 + 420);
    expect(periodStartGameSec(5)).toBe(2880);
    expect(gameSecondsAt(5, 0)).toBe(2880 + 300);
    expect(periodLabel(4)).toBe('Q4');
    expect(periodLabel(5)).toBe('OT');
    expect(periodLabel(6)).toBe('2OT');
    expect(formatClock(65.7)).toBe('1:05');
  });
});

describe('box stats', () => {
  const p = bp({ min: 30, pts: 20, fgm: 7, fga: 14, tpm: 2, tpa: 5, ftm: 4, fta: 5, oreb: 1, dreb: 5, ast: 6, tov: 2, stl: 1, blk: 1, pf: 2 });
  it('uses the standard formulas', () => {
    expect(trueShooting(p)).toBeCloseTo(20 / (2 * (14 + 0.44 * 5)), 10);
    expect(effectiveFg(p)).toBeCloseTo(8 / 14, 10);
    expect(possessions(p)).toBeCloseTo(14 - 1 + 2 + 2.2, 10);
    expect(gameScore(p)).toBeCloseTo(20 + 2.8 - 9.8 - 0.4 + 0.7 + 1.5 + 1 + 4.2 + 0.7 - 0.8 - 2, 10);
  });
  it('returns null instead of NaN for empty denominators', () => {
    expect(trueShooting(zero)).toBeNull();
    expect(effectiveFg(zero)).toBeNull();
    expect(usage(zero, teamTotals({ teamId: '1', abbr: 'A', players: [] }))).toBeNull();
    expect(advancedTeams({ teams: [{ teamId: '1', abbr: 'A', players: [] }, { teamId: '2', abbr: 'B', players: [] }] }, 0)[0]).toMatchObject({ pace: null, ortg: null, efg: null, orbPct: null });
  });
  it('usage of a player who takes every shot for all 48 minutes is 100%', () => {
    const team: BoxTeam = { teamId: '1', abbr: 'A', players: [bp({ id: 'a', min: 48, fga: 20, fta: 5, tov: 3 }), ...['b', 'c', 'd', 'e'].map((id) => bp({ id, min: 48 }))] };
    expect(usage(team.players[0], teamTotals(team))).toBeCloseTo(1, 10);
    expect(advancedPlayers(team).map((x) => x.id)).toEqual(['a', 'b', 'c', 'd', 'e']);
  });
  it('rates teams per 100 possessions and pace per 48 minutes', () => {
    const a: BoxTeam = { teamId: '1', abbr: 'A', players: [bp({ pts: 50, fga: 40, oreb: 5, tov: 5, fta: 10, ftm: 8, fgm: 20 })] };
    const b: BoxTeam = { teamId: '2', abbr: 'B', players: [bp({ pts: 44, fga: 44, oreb: 4, tov: 4, fta: 0, dreb: 15, fgm: 20 })] };
    const [ta, tb] = advancedTeams({ teams: [a, b] }, 1440);
    const poss = (40 - 5 + 5 + 4.4 + (44 - 4 + 4)) / 2;
    expect(ta.poss).toBeCloseTo(poss, 10);
    expect(ta.pace).toBeCloseTo(poss * 2, 10);
    expect(ta.ortg).toBeCloseTo((100 * 50) / poss, 10);
    expect(ta.drtg).toBeCloseTo(tb.ortg!, 10);
    expect(ta.orbPct).toBeCloseTo(5 / 20, 10);
    expect(ta.ftRate).toBeCloseTo(8 / 40, 10);
  });
  it('skips DNP and zero-minute players', () => {
    const t: BoxTeam = { teamId: '1', abbr: 'A', players: [bp({ id: 'a', min: 10 }), bp({ id: 'b', dnp: true }), bp({ id: 'c', min: 0 })] };
    expect(advancedPlayers(t).map((x) => x.id)).toEqual(['a']);
  });
});

let seq = 0;
const sp = (period: number, clockSec: number, homeScore: number, awayScore: number, text = ''): LivePlay => ({
  seq: ++seq, order: seq, period, clockSec, homeScore, awayScore, text, scoring: true, shooting: false, points: 0, type: '', teamId: null, athletes: [],
});

describe('key moments', () => {
  it('counts lead changes against the last leader and ties only after a lead', () => {
    seq = 0;
    const plays = [
      sp(1, 700, 0, 0), // tip, not a tie
      sp(1, 690, 2, 0), // home leads
      sp(1, 680, 2, 2), // tie
      sp(1, 670, 4, 2), // home again: not a lead change
      sp(1, 660, 4, 5), // away: change 1
      sp(1, 650, 7, 5), // home: change 2
      sp(1, 640, 7, 7), // tie 2
    ];
    const k = keyMoments(plays, 0, 11.8);
    expect(k.leadChanges).toBe(2);
    expect(k.ties).toBe(2);
    expect(k.largestLead.home).toMatchObject({ lead: 2 });
    expect(k.largestLead.away).toMatchObject({ lead: 1 });
  });
  it('tracks unanswered runs and the biggest one', () => {
    seq = 0;
    const plays = [sp(1, 700, 2, 0), sp(1, 690, 2, 3), sp(1, 680, 2, 5), sp(1, 670, 2, 8), sp(1, 660, 4, 8), sp(1, 650, 4, 10), sp(1, 640, 4, 13), sp(1, 630, 4, 15)];
    const k = keyMoments(plays, 0, 11.8);
    expect(k.biggestRun).toMatchObject({ side: 'away', points: 8, fromClockSec: 690, toClockSec: 670 });
    expect(k.currentRun).toMatchObject({ side: 'away', points: 7 });
    expect(RUN_MIN).toBe(6);
    seq = 0;
    expect(keyMoments([sp(1, 700, 2, 0), sp(1, 690, 2, 3)], 0, 11.8).biggestRun).toBeNull();
  });
  it('reports a field goal drought of 3+ minutes; free throws do not end it', () => {
    seq = 0;
    const plays = [sp(1, 700, 2, 0), sp(1, 690, 2, 2), sp(1, 600, 3, 2), sp(1, 480, 3, 4)];
    const k = keyMoments(plays, 0, 11.8);
    expect(k.drought.home).toBe(240 - 20);
    expect(k.drought.away).toBeNull();
  });
  it('ranks swings by absolute win-probability change, late plays outweigh early ones', () => {
    seq = 0;
    const plays = [sp(1, 700, 3, 0, 'early three'), { ...sp(4, 8, 3, 0, 'rebound'), scoring: false }, sp(4, 5, 3, 3, 'late three')];
    const k = keyMoments(plays, 0, 11.8, 1);
    expect(k.swings[0].text).toBe('late three');
    expect(k.swings[0].delta).toBeLessThan(-0.3);
  });
});

describe('rotation (sim game paused at Q3 5:00)', () => {
  const s = adaptSummary(fixture);
  if (!s.ok || !s.box) throw new Error('fixture did not parse');
  const { plays, box } = s;
  const nowSec = gameSecondsAt(3, 300);
  const homeId = (fixture as { header: { competitions: { competitors: { id: string; homeAway: string }[] }[] } }).header.competitions[0].competitors.find((c) => c.homeAway === 'home')!.id;
  const rot = buildRotation(plays, box, nowSec, homeId);
  const raw = (fixture as { boxscore: { players: { team: { id: string }; statistics: { athletes: { active: boolean; athlete: { id: string } }[] }[] }[] } }).boxscore.players;

  it('puts exactly the five players the feed marks active on the floor for each team', () => {
    const now = onCourtNow(rot);
    for (const t of raw) {
      const active = t.statistics[0].athletes.filter((a) => a.active).map((a) => a.athlete.id).sort();
      expect([...now[t.team.id]].sort()).toEqual(active);
    }
  });
  it('stint minutes match box minutes within one minute', () => {
    for (const team of rot) {
      const boxTeam = box.teams.find((t) => t.teamId === team.teamId)!;
      for (const p of team.players) {
        const sec = p.stints.reduce((n, x) => n + x.end - x.start, 0);
        expect(Math.abs(sec / 60 - boxTeam.players.find((b) => b.id === p.id)!.min), p.name).toBeLessThanOrEqual(1);
      }
    }
  });
  it('infers period-start lineups when no substitution is logged', () => {
    const t: BoxTeam = { teamId: 'T', abbr: 'T', players: ['a', 'b', 'c', 'd', 'e', 'f'].map((id, i) => bp({ id, starter: i < 5, min: 1 })) };
    const pl = (period: number, clockSec: number, type: string, athletes: string[]): LivePlay => ({ ...sp(period, clockSec, 0, 0), scoring: false, type, athletes });
    seq = 0;
    const plays2 = [
      pl(1, 600, 'Jump Shot', ['a']),
      pl(2, 700, 'Jump Shot', ['f']), // f opened Q2 on the floor without a logged sub
      pl(2, 650, 'Substitution', ['e', 'b']), // e back in for b
      pl(2, 640, 'Injury Update', ['b']), // an injury note does not put b on the floor
    ];
    const r = buildRotation(plays2, { teams: [t] }, gameSecondsAt(2, 600), 'T');
    const on = [...onCourtNow(r).T].sort();
    expect(on).toEqual(['a', 'c', 'd', 'e', 'f']);
    const e = r[0].players.find((p) => p.id === 'e')!;
    expect(e.stints).toEqual([{ start: 0, end: 720, plusMinus: 0 }, { start: 790, end: 840, plusMinus: 0 }]);
  });
});

describe('rotation plus-minus', () => {
  const s = adaptSummary(fixture);
  if (!s.ok || !s.box) throw new Error('fixture did not parse');
  const { plays, box } = s;
  const nowSec = gameSecondsAt(3, 300);
  const homeId = (fixture as { header: { competitions: { competitors: { id: string; homeAway: string }[] }[] } }).header.competitions[0].competitors.find((c) => c.homeAway === 'home')!.id;
  const rot = buildRotation(plays, box, nowSec, homeId);
  const last = [...plays].sort((a, b) => a.seq - b.seq).at(-1)!;

  it('lineup stretches tile the game so far and add up to the team margin', () => {
    for (const team of rot) {
      const sign = team.teamId === homeId ? 1 : -1;
      expect(team.stretches[0].start).toBe(0);
      expect(team.stretches.at(-1)!.end).toBe(nowSec);
      for (let i = 1; i < team.stretches.length; i++) expect(team.stretches[i].start).toBe(team.stretches[i - 1].end);
      expect(team.stretches.reduce((n, x) => n + x.plusMinus, 0)).toBe(sign * (last.homeScore - last.awayScore));
      for (const x of team.stretches) expect(x.lineup).toHaveLength(LINEUP_SIZE);
    }
  });
  it('the two teams mirror each other and stints sum to five times the margin', () => {
    const [a, b] = rot;
    const total = (t: TeamRotation) => t.stretches.reduce((n, x) => n + x.plusMinus, 0);
    expect(total(a)).toBe(-total(b));
    for (const team of rot) {
      const stintSum = team.players.reduce((n, p) => n + p.stints.reduce((m, x) => m + x.plusMinus, 0), 0);
      expect(stintSum).toBe(LINEUP_SIZE * total(team));
    }
  });
  it('credits free throws after a substitution to the incoming five, in play order', () => {
    const t: BoxTeam = { teamId: 'H', abbr: 'H', players: ['a', 'b', 'c', 'd', 'e', 'f'].map((id, i) => bp({ id, starter: i < 5, min: 1 })) };
    const pl = (clockSec: number, home: number, away: number, type: string, athletes: string[]): LivePlay => ({ ...sp(1, clockSec, home, away), scoring: false, type, athletes });
    seq = 0;
    const plays2 = [
      pl(600, 2, 0, 'Jump Shot', ['a']),
      pl(500, 3, 0, 'Free Throw 1 of 2', ['b']),
      pl(500, 3, 0, 'Substitution', ['f', 'b']),
      pl(500, 4, 0, 'Free Throw 2 of 2', ['f']),
      pl(400, 4, 3, 'Jump Shot', []),
    ];
    const r = buildRotation(plays2, { teams: [t] }, gameSecondsAt(1, 400), 'H')[0];
    const stint = (id: string) => r.players.find((p) => p.id === id)!.stints;
    expect(stint('b')).toEqual([{ start: 0, end: 220, plusMinus: 3 }]);
    expect(stint('f')).toEqual([{ start: 220, end: 320, plusMinus: -2 }]);
    expect(r.stretches.map((x) => x.plusMinus)).toEqual([3, -2]);
    expect(maxAbsPlusMinus([r])).toBe(3);
    // the away side reads the same plays with the sign flipped
    const away = buildRotation(plays2, { teams: [t] }, gameSecondsAt(1, 400), 'other')[0];
    expect(away.stretches.map((x) => x.plusMinus)).toEqual([-3, 2]);
  });
});

describe('hot & cold', () => {
  const season = { a: { games: 10, min: 300, pts: 200, fga: 150, fta: 40, fg3m: 20, fg3a: 60 } }; // 0.667 pts/min
  it('needs enough minutes and a margin of max(4, 35% of expected)', () => {
    expect(hotColdStatus(7, 20, 5)).toBe('normal'); // too few minutes for hot
    expect(hotColdStatus(8, 9, 5)).toBe('hot');
    expect(hotColdStatus(8, 8.9, 5)).toBe('normal');
    expect(hotColdStatus(11, 0, 20)).toBe('normal'); // too few minutes for cold
    expect(hotColdStatus(12, 13, 20)).toBe('cold');
    expect(hotColdStatus(30, 27, 20)).toBe('hot'); // 35% of 20 = 7
    expect(hotColdStatus(30, 26.9, 20)).toBe('normal');
  });
  it('labels players without a season line and sorts by points over expected', () => {
    const rows = hotCold([bp({ id: 'a', name: 'A', min: 30, pts: 30, tpm: 2, tpa: 4 }), bp({ id: 'z', name: 'Z', min: 20, pts: 10 }), bp({ id: 'd', dnp: true })], season);
    expect(rows.map((r) => r.id)).toEqual(['a', 'z']);
    expect(rows[0]).toMatchObject({ status: 'hot', expected: 20, delta: 10, tpTonight: 0.5, tpSeason: 1 / 3 });
    expect(rows[1]).toMatchObject({ status: 'no_data', expected: null });
  });
});
