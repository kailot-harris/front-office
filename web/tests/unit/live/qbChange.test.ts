import { describe, expect, it } from 'vitest';
import fixture from '../../fixtures/live/espn_summary_kc_la_final.json';
import ruleCases from '../../fixtures/live/qb_change_rule_cases.json';
import { adaptSummary, type LivePlay } from '@/lib/live/espnAdapter';
import {
  activeShiftPts,
  adjustPregameMargin,
  cleanPlayText,
  detectQbChange,
  normalizeShort,
  parseLiveQbRosters,
  parsePassPlay,
  ruleStates,
  type TeamQbs,
} from '@/lib/live/qbChange';

const KC = '12';
const LAR = '14';
const MIN = 2;

const kcRoster: TeamQbs = {
  starter: 'P.Mahomes',
  qbs: [
    { gsis_id: '00-0033873', name: 'Patrick Mahomes', short: 'P.Mahomes', espn_short: ['P.Mahomes'] },
    { gsis_id: '00-0036945', name: 'Justin Fields', short: 'J.Fields', espn_short: ['J.Fields'] },
  ],
};
const larRoster: TeamQbs = {
  starter: 'M.Stafford',
  qbs: [
    { gsis_id: '00-0026498', name: 'Matthew Stafford', short: 'M.Stafford', espn_short: ['M.Stafford'] },
    { gsis_id: '00-0037000', name: 'Stetson Bennett', short: 'S.Bennett', espn_short: ['S.Bennett'] },
  ],
};

let seq = 0;
function play(text: string, teamId: string | null = KC): LivePlay {
  seq += 1;
  return {
    seq, order: seq, period: 1, clockSec: 900 - seq, homeScore: 0, awayScore: 0, text, scoring: false, type: 'Pass',
    teamId, driveId: null, downDistance: null, ballOn: null, yards: null, turnover: false, penalty: false,
  };
}
const pass = (name: string, teamId: string | null = KC) => play(`(Shotgun) ${name} pass short left to T.Kelce to KC 40 for 6 yards (Q.Lake).`, teamId);

describe('ESPN play-text parser', () => {
  it.each([
    ['(Shotgun) P.Mahomes pass short left to K.Walker pushed ob at KC 47 for 18 yards (N.Landman).', 'pass', 'P.Mahomes'],
    ['(No Huddle, Shotgun) M.Stafford pass short middle to C.Parkinson to KC 30 for 9 yards (N.Bolton).', 'pass', 'M.Stafford'],
    ['M.Caliendo reported in as eligible.  P.Mahomes pass short right to K.Walker to KC 31 for 4 yards.', 'pass', 'P.Mahomes'],
    ['P.Mahomes pass deep right intended for R.Rice INTERCEPTED by Q.Lake at LA 22. Q.Lake to LA 30 for 8 yards.', 'pass', 'P.Mahomes'],
    ['M.Stafford pass incomplete short right [C.Jones].Penalty on LA-K.Dotson, Ineligible Downfield Pass, declined.', 'pass', 'M.Stafford'],
    ['(Shotgun) P.Mahomes pass short left to J.Downs to LA 33 for 6 yards. The Replay Official reviewed the pass completion ruling, and the play was REVERSED.(Shotgun) P.Mahomes pass incomplete short left to J.Downs.', 'pass', 'P.Mahomes'],
    ['(Shotgun) P.Mahomes pass short right to T.Kelce for 8 yards, TOUCHDOWN. TWO-POINT CONVERSION ATTEMPT. P.Mahomes pass to T.Kelce is complete. ATTEMPT SUCCEEDS.', 'pass', 'P.Mahomes'],
    ['(:06) (Shotgun) 15-P.Mahomes pass short left to 87-T.Kelce to KC 40 for 6 yards.', 'pass', 'P.Mahomes'],
    ['(Shotgun) M.Penix Jr. pass short left to D.London for 7 yards.', 'pass', 'M.Penix Jr.'],
    ["(Shotgun) A.O'Connell pass deep left to J.Meyers for 30 yards.", 'pass', "A.O'Connell"],
    ['(Shotgun) D.Thompson-Robinson pass short right to J.Ford for 3 yards.', 'pass', 'D.Thompson-Robinson'],
    ['K.Walker pass deep left to P.Mahomes for 40 yards.', 'pass', 'K.Walker'],
    ['P.Mahomes pass short left to T.Kelce to KC 45 for 5 yards. T.Kelce lateral to K.Walker to LA 40 for 15 yards.', 'pass', 'P.Mahomes'],
    ['(Shotgun) M.Stafford sacked at KC 39 for -5 yards (C.Jones).', 'sack', 'M.Stafford'],
    ['(No Huddle, Shotgun) M.Stafford scrambles up the middle to KC 20 for 4 yards (N.Bolton).', 'scramble', 'M.Stafford'],
    ['(No Huddle) P.Mahomes spiked the ball to stop the clock.', 'spike', null],
    ['(Shotgun) P.Mahomes pass incomplete deep right to E.Johnson.PENALTY on LA-M.Garrett, Defensive Offside, 5 yards, enforced at KC 21 - No Play.', 'no_play', 'P.Mahomes'],
    ['K.Walker left end for 5 yards, TOUCHDOWN. TWO-POINT CONVERSION ATTEMPT. P.Mahomes pass to T.Kelce is complete. ATTEMPT SUCCEEDS.', 'other', null],
    ['TWO-POINT CONVERSION ATTEMPT. P.Mahomes pass to T.Kelce is incomplete. ATTEMPT FAILS.', 'two_point', 'P.Mahomes'],
    ['PENALTY on KC-T.Kelce, Defensive Pass Interference, 15 yards, enforced at LA 40.', 'other', null],
    ['K.Walker left end to KC 31 for 4 yards (Q.Lake).', 'other', null],
  ])('%s', (text, kind, name) => {
    expect(parsePassPlay(text)).toEqual({ kind, name });
  });

  it('cleans formations, times, jersey numbers and reviewed-away text', () => {
    expect(cleanPlayText('(:06) (Shotgun) 15-P.Mahomes pass')).toBe('P.Mahomes pass');
    expect(cleanPlayText('A pass REVERSED.(Shotgun) J.Fields pass')).toBe('J.Fields pass');
    expect(normalizeShort('M.Penix Jr.')).toBe('M.Penix');
    expect(normalizeShort('J. Fields')).toBe('J.Fields');
  });

  it('reads every quarterback pass of the recorded KC-LA game', () => {
    const s = adaptSummary(fixture);
    if (!s.ok) throw new Error('fixture did not parse');
    const parsed = s.plays.map((p) => parsePassPlay(p.text));
    const passers = new Set(parsed.filter((p) => p.kind === 'pass').map((p) => p.name));
    expect([...passers].sort()).toEqual(['M.Stafford', 'P.Mahomes']);
    expect(parsed.filter((p) => p.kind === 'pass').length).toBeGreaterThan(40);
  });
});

describe('QB-change rule (shared cases with tests/test_live_qb_change.R)', () => {
  it.each(ruleCases.cases.map((c) => [c.name, c] as const))('%s', (_name, c) => {
    expect(ruleStates(c.passers, c.is_qb, c.starter, c.min_passes)).toEqual(c.expected);
  });
});

describe('detectQbChange', () => {
  it('finds no change in the recorded game (both starters played throughout)', () => {
    const s = adaptSummary(fixture);
    if (!s.ok) throw new Error('fixture did not parse');
    expect(detectQbChange(s.plays, KC, kcRoster, MIN).active).toBe(false);
    expect(detectQbChange(s.plays, LAR, larRoster, MIN).active).toBe(false);
    expect(detectQbChange(s.plays, KC, kcRoster, MIN).passes).toBeGreaterThan(20);
  });

  it('switches on after two backup passes and off when the starter throws again', () => {
    const plays = [pass('P.Mahomes'), pass('J.Fields')];
    expect(detectQbChange(plays, KC, kcRoster, MIN).active).toBe(false);
    plays.push(pass('J.Fields'));
    const on = detectQbChange(plays, KC, kcRoster, MIN);
    expect(on).toMatchObject({ active: true, backup: 'J.Fields', sinceSeq: plays[2].seq });
    plays.push(pass('P.Mahomes'));
    expect(detectQbChange(plays, KC, kcRoster, MIN).active).toBe(false);
  });

  it('ignores sacks, scrambles, spikes, two-point tries, no-plays and trick plays', () => {
    const plays = [
      pass('J.Fields'),
      play('(Shotgun) P.Mahomes sacked at KC 30 for -6 yards.'),
      play('P.Mahomes scrambles right end to KC 40 for 7 yards.'),
      play('(No Huddle) P.Mahomes spiked the ball to stop the clock.'),
      play('TWO-POINT CONVERSION ATTEMPT. P.Mahomes pass to T.Kelce is incomplete. ATTEMPT FAILS.'),
      play('(Shotgun) P.Mahomes pass incomplete. PENALTY on LA-M.Garrett, Defensive Offside, 5 yards - No Play.'),
      play('K.Walker pass deep left to X.Worthy for 40 yards.'),
    ];
    expect(detectQbChange(plays, KC, kcRoster, MIN).active).toBe(false);
    plays.push(pass('J.Fields'));
    expect(detectQbChange(plays, KC, kcRoster, MIN).active).toBe(true);
  });

  it("counts only this team's passes; a play without a team id counts if the passer is on the list", () => {
    const plays = [pass('J.Fields'), pass('S.Bennett', LAR), pass('S.Bennett', LAR), pass('J.Fields', null)];
    expect(detectQbChange(plays, KC, kcRoster, MIN).active).toBe(true);
    expect(detectQbChange(plays, LAR, larRoster, MIN).active).toBe(true);
    expect(detectQbChange([pass('S.Bennett', null), pass('S.Bennett', null)], KC, kcRoster, MIN).active).toBe(false);
  });

  it('uses play order (feed order), not array order, and the file pass count', () => {
    const a = pass('J.Fields');
    const b = pass('J.Fields');
    const c = pass('P.Mahomes');
    expect(detectQbChange([c, b, a], KC, kcRoster, MIN).active).toBe(false);
    expect(detectQbChange([a, b], KC, kcRoster, 3).active).toBe(false);
  });
});

describe('margin adjustment', () => {
  it('home change lowers the home margin, away change raises it', () => {
    expect(adjustPregameMargin(3, false, false, 2.5)).toBe(3);
    expect(adjustPregameMargin(3, true, false, 2.5)).toBe(0.5);
    expect(adjustPregameMargin(3, false, true, 2.5)).toBe(5.5);
    expect(adjustPregameMargin(3, true, true, 2.5)).toBe(3);
  });

  it('applies the shift only when the file is shipped and valid', () => {
    const base = {
      schema_version: 1, generated_at: '2026-12-04T21:00:00Z', code_commit: null, season: 2026, week: 13,
      status: 'shipped', qb_change: { margin_shift_pts: 1.5, min_consecutive_passes: 2, backtest: { passed: true } },
      teams: { KC: kcRoster },
    };
    expect(activeShiftPts(parseLiveQbRosters(base))).toBe(1.5);
    expect(activeShiftPts(parseLiveQbRosters({ ...base, status: 'not_shipped' }))).toBe(0);
    expect(parseLiveQbRosters({ ...base, qb_change: { ...base.qb_change, backtest: { passed: false } } })).toBeNull();
    expect(parseLiveQbRosters({ ...base, teams: { KC: { ...kcRoster, starter: 'X.Nobody' } } })).toBeNull();
    expect(activeShiftPts(null)).toBe(0);
  });
});
