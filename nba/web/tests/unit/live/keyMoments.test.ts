import { describe, expect, it } from 'vitest';
import type { LivePlay } from '@/lib/live/espnAdapter';
import { keyMoments, MAX_THREES_IN_SWINGS, pickSwings, playKind, type Swing } from '@/lib/live/keyMoments';
import type { PossessionContext } from '@/lib/live/possession';

const H = 'H';
const A = 'A';
const ctx: PossessionContext = { params: { pointsPerPossession: 1.1, offensiveReboundRate: 0.3 }, homeId: H, awayId: A };

/** A tiny game: each play keeps the running score unless it changes it. */
function game(steps: { team: string | null; type: string; text?: string; shooting?: boolean; pts?: number }[], period = 4, startClock = 120) {
  let home = 0;
  let away = 0;
  return steps.map((s, i): LivePlay => {
    const pts = s.pts ?? 0;
    if (s.team === H) home += pts;
    if (s.team === A) away += pts;
    return {
      seq: i + 1,
      order: i,
      period,
      clockSec: startClock - i * 4,
      homeScore: home,
      awayScore: away,
      text: s.text ?? s.type,
      scoring: pts > 0,
      shooting: s.shooting ?? false,
      points: pts,
      type: s.type,
      teamId: s.team,
      athletes: [],
    };
  });
}

const swing = (seq: number, kind: Swing['kind'], delta: number): Swing => ({ seq, kind, delta, period: 1, clockSec: 0, text: '', wpAfter: 0.5, homeScore: 0, awayScore: 0 });

describe('swing variety', () => {
  it(`keeps at most ${MAX_THREES_IN_SWINGS} threes, filling with the next biggest other plays`, () => {
    const c = [swing(1, 'three', 0.09), swing(2, 'three', 0.08), swing(3, 'three', 0.07), swing(4, 'steal', -0.05), swing(5, 'two', 0.04), swing(6, 'three', 0.03)];
    const got = pickSwings(c, 4);
    expect(got.map((s) => s.seq)).toEqual([1, 2, 4, 5]);
  });
  it('returns fewer when there are not enough plays', () => {
    expect(pickSwings([swing(1, 'three', 0.1), swing(2, 'three', 0.1), swing(3, 'three', 0.1)], 5)).toHaveLength(MAX_THREES_IN_SWINGS);
  });
});

describe('play kinds', () => {
  const p = (type: string, text: string, shooting = false, scoring = false) => ({ type, text, shooting, scoring });
  it('reads made shots from the score change', () => {
    expect(playKind(p('Jump Shot', 'x makes three', true, true), 3)).toBe('three');
    expect(playKind(p('Layup Shot', 'x makes layup', true, true), 2)).toBe('two');
    expect(playKind(p('Free Throw - 1 of 2', 'x makes free throw', true, true), 1)).toBe('free_throw');
  });
  it('tells steals from other turnovers, and blocks from misses', () => {
    expect(playKind(p('Bad Pass\nTurnover', 'Ann bad pass (Bo Ray steals)'), 0)).toBe('steal');
    expect(playKind(p('Traveling', 'Ann traveling'), 0)).toBe('turnover');
    expect(playKind(p('Layup Shot', "Bo Ray blocks Ann 's 2-foot layup", true), 0)).toBe('block');
    expect(playKind(p('Layup Shot', 'Ann misses layup', true), 0)).toBe('other');
    expect(playKind(p('Offensive Rebound', 'Ann offensive rebound'), 0)).toBe('offensive_rebound');
    expect(playKind(p('Defensive Rebound', 'Bo Ray defensive rebound'), 0)).toBe('defensive_rebound');
  });
});

describe('defensive plays', () => {
  const start = [{ team: A, type: 'Defensive Rebound' }];
  it('credits a steal that the stealing side scores on', () => {
    const plays = game([...start, { team: A, type: 'Bad Pass\nTurnover', text: 'Ann bad pass (Bo Ray steals)' }, { team: H, type: 'Layup Shot', shooting: true, pts: 2 }]);
    const k = keyMoments(plays, 0, 11.8, 5, ctx);
    expect(k.defensive).toHaveLength(1);
    expect(k.defensive[0]).toMatchObject({ kind: 'steal', side: 'home', player: 'Bo Ray', points: 2 });
    expect(k.defensive[0].gain).toBeGreaterThan(0);
  });
  it('gives no credit when the stealing side does not score', () => {
    const plays = game([...start, { team: A, type: 'Bad Pass\nTurnover', text: 'Ann bad pass (Bo Ray steals)' }, { team: H, type: 'Jump Shot', shooting: true }, { team: A, type: 'Defensive Rebound' }]);
    expect(keyMoments(plays, 0, 11.8, 5, ctx).defensive).toEqual([]);
  });
  it('credits a block only when the blocking side gets the rebound and scores', () => {
    const block = { team: A, type: 'Layup Shot', text: "Bo Ray blocks Ann 's 2-foot layup", shooting: true };
    const won = game([...start, block, { team: H, type: 'Defensive Rebound' }, { team: H, type: 'Jump Shot', shooting: true, pts: 3 }]);
    expect(keyMoments(won, 0, 11.8, 5, ctx).defensive[0]).toMatchObject({ kind: 'block', side: 'home', player: 'Bo Ray', points: 3 });
    const lost = game([...start, block, { team: A, type: 'Offensive Rebound' }, { team: A, type: 'Layup Shot', shooting: true }, { team: H, type: 'Defensive Rebound' }, { team: H, type: 'Layup Shot', shooting: true, pts: 2 }]);
    expect(keyMoments(lost, 0, 11.8, 5, ctx).defensive).toEqual([]);
  });
  it('counts the free throw of an and-one', () => {
    const plays = game([
      ...start,
      { team: A, type: 'Lost Ball Turnover', text: 'Ann lost ball (Bo Ray steals)' },
      { team: H, type: 'Layup Shot', shooting: true, pts: 2 },
      { team: A, type: 'Shooting Foul' },
      { team: H, type: 'Free Throw - 1 of 1', shooting: true, pts: 1 },
    ]);
    expect(keyMoments(plays, 0, 11.8, 5, ctx).defensive[0].points).toBe(3);
  });
  it('is empty without the possession context', () => {
    const plays = game([...start, { team: A, type: 'Bad Pass\nTurnover', text: 'Ann bad pass (Bo Ray steals)' }, { team: H, type: 'Layup Shot', shooting: true, pts: 2 }]);
    expect(keyMoments(plays, 0, 11.8).defensive).toEqual([]);
  });
});

describe('possession swings', () => {
  const plays = game([{ team: A, type: 'Defensive Rebound' }, { team: A, type: 'Bad Pass\nTurnover', text: 'Ann bad pass (Bo Ray steals)' }], 4, 20);
  it('a steal moves the win probability toward the stealing side', () => {
    const s = keyMoments(plays, 0, 11.8, 5, ctx).swings.find((x) => x.kind === 'steal');
    expect(s).toBeDefined();
    expect(s!.delta).toBeGreaterThan(0);
  });
  it('without the context only score changes are swings', () => {
    expect(keyMoments(plays, 0, 11.8).swings).toEqual([]);
  });
});

describe('play order', () => {
  /** Drop seq ids so two runs over the same plays compare by content. */
  const stripSeq = (v: unknown): unknown =>
    Array.isArray(v) ? v.map(stripSeq) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).filter(([k]) => k !== 'seq').map(([k, x]) => [k, stripSeq(x)])) : v;

  it('follows feed order, not seq: a late-logged play (high seq) stays at its place in the game', () => {
    const plays = game([
      { team: H, type: 'Layup Shot', shooting: true, pts: 2 },
      { team: A, type: 'Jump Shot', shooting: true, pts: 3 },
      { team: H, type: 'Jump Shot', shooting: true, pts: 3 },
      { team: A, type: 'Layup Shot', shooting: true, pts: 2 },
      { team: H, type: 'Free Throw - 1 of 1', shooting: true, pts: 1 },
    ]);
    // The second play was logged last: its seq is the highest, and the array arrives shuffled.
    const relabeled = plays.map((p, i) => ({ ...p, seq: i === 1 ? 99 : p.seq }));
    const shuffled = [relabeled[4], relabeled[1], relabeled[0], relabeled[3], relabeled[2]];
    expect(stripSeq(keyMoments(shuffled, 0, 12))).toEqual(stripSeq(keyMoments(plays, 0, 12)));
  });
});
