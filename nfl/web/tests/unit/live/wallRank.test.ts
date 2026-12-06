/**
 * Live wall ranking (NFL_analytics#305).
 *
 * `wallRank` is pure and reads current state only, so these tests pin the
 * primary terms independently, prove the excitement index can only break ties,
 * and prove a cold open with no history still ranks correctly.
 */
import { describe, expect, it } from 'vitest';
import {
  CLUTCH_BONUS,
  EXCITEMENT_TIEBREAK_WEIGHT,
  SCORING_THREAT_BONUS,
  SCORING_THREAT_YARDS,
  TIME_PRESSURE_WEIGHT,
  TRAILING_POSSESSION_BONUS,
  WALL_PROMOTION_MIN,
  WALL_RESORT_MS,
  primaryScore,
  scoringThreatRamp,
  sortByWallRank,
  trailingTeamHasBall,
  wallOrder,
  wallRank,
  type WallRankInput,
} from '@/lib/live/wallRank';

/** A mid-first-quarter, dead-even game with nothing else going on. */
const base: WallRankInput = {
  state: 'in',
  homeWp: 0.5,
  period: 1,
  clockSec: 900,
  lead: 0,
  possSide: null,
  yardline100: null,
  excitement: null,
};
const at = (patch: Partial<WallRankInput>) => wallRank({ ...base, ...patch });

describe('wall ranking constants (#305)', () => {
  it('re-sorts on a 30 second cadence and promotes at three live games', () => {
    expect(WALL_RESORT_MS).toBe(30_000);
    expect(WALL_PROMOTION_MIN).toBe(3);
  });
});

describe('wallRank closeness', () => {
  it('is 1 at a coin flip, 0.5 at 75/25 and 0 at a settled game', () => {
    expect(at({ homeWp: 0.5 }).closeness).toBeCloseTo(1, 10);
    expect(at({ homeWp: 0.75 }).closeness).toBeCloseTo(0.5, 10);
    expect(at({ homeWp: 0.25 }).closeness).toBeCloseTo(0.5, 10);
    expect(at({ homeWp: 1 }).closeness).toBe(0);
    expect(at({ homeWp: 0 }).closeness).toBe(0);
  });

  it('scores a game with no usable probability at zero rather than throwing', () => {
    expect(at({ homeWp: Number.NaN }).score).toBe(0);
    expect(at({ state: 'pre' }).score).toBe(0);
    expect(at({ state: 'post', homeWp: 1 }).score).toBe(0);
  });
});

describe('wallRank time pressure', () => {
  it('rises as game time remaining falls, and is maxed in overtime', () => {
    const q1 = at({ period: 1, clockSec: 900 }).timePressure;
    const q3 = at({ period: 3, clockSec: 450 }).timePressure;
    const q4 = at({ period: 4, clockSec: 60 }).timePressure;
    expect(q1).toBeCloseTo(0, 10);
    expect(q3).toBeGreaterThan(q1);
    expect(q4).toBeGreaterThan(q3);
    expect(at({ period: 5, clockSec: 600 }).timePressure).toBeCloseTo(TIME_PRESSURE_WEIGHT, 10);
  });

  it('breaks a tie between two even games in favour of the later one', () => {
    const early = at({ period: 1, clockSec: 900 });
    const late = at({ period: 4, clockSec: 30 });
    expect(late.score).toBeGreaterThan(early.score);
  });
});

describe('wallRank clutch bonus', () => {
  it('is added for a one-score game late in the fourth quarter or in overtime', () => {
    expect(at({ period: 4, clockSec: 240, lead: 3 }).clutch).toBe(CLUTCH_BONUS);
    expect(at({ period: 5, clockSec: 500, lead: 0 }).clutch).toBe(CLUTCH_BONUS);
    // Still the fourth quarter, but a three-score game.
    expect(at({ period: 4, clockSec: 240, lead: 21 }).clutch).toBe(0);
    expect(at({ period: 2, clockSec: 240, lead: 3 }).clutch).toBe(0);
  });
});

describe('wallRank scoring-threat bonus (NFL)', () => {
  it('ramps from nothing at the threat line to the full bonus at the goal line', () => {
    expect(scoringThreatRamp('home', SCORING_THREAT_YARDS)).toBe(0);
    expect(scoringThreatRamp('home', SCORING_THREAT_YARDS + 20)).toBe(0);
    expect(scoringThreatRamp('home', 1)).toBeCloseTo((SCORING_THREAT_YARDS - 1) / SCORING_THREAT_YARDS, 10);
    expect(scoringThreatRamp('away', 5)).toBeGreaterThan(scoringThreatRamp('away', 15));
  });

  it('is zero when nobody is known to have the ball or the ball position is unknown', () => {
    expect(scoringThreatRamp(null, 3)).toBe(0);
    expect(scoringThreatRamp('home', null)).toBe(0);
    expect(at({ possSide: null, yardline100: 3 }).scoringThreat).toBe(0);
  });

  it('cannot exceed its own weight', () => {
    expect(at({ possSide: 'home', yardline100: 1 }).scoringThreat).toBeLessThanOrEqual(SCORING_THREAT_BONUS);
    expect(at({ possSide: 'home', yardline100: 1 }).scoringThreat).toBeGreaterThan(0);
  });
});

describe('wallRank trailing-team-has-the-ball bonus (NFL)', () => {
  it('fires only for the team that is behind, and only within one score', () => {
    expect(trailingTeamHasBall(3, 'away')).toBe(true); // home up 3, away has it
    expect(trailingTeamHasBall(-6, 'home')).toBe(true); // home down 6, home has it
    expect(trailingTeamHasBall(3, 'home')).toBe(false); // the leader has it
    expect(trailingTeamHasBall(0, 'home')).toBe(false); // nobody is trailing
    expect(trailingTeamHasBall(14, 'away')).toBe(false); // two scores down
    expect(trailingTeamHasBall(3, null)).toBe(false);
    expect(at({ lead: 3, possSide: 'away' }).trailingPossession).toBe(TRAILING_POSSESSION_BONUS);
    expect(at({ lead: 3, possSide: 'home' }).trailingPossession).toBe(0);
  });
});

describe('wallRank excitement tiebreak', () => {
  it('is null-safe, so a cold open ranks on state alone', () => {
    const cold = at({ homeWp: 0.52, excitement: null });
    expect(cold.excitement).toBe(0);
    expect(cold.score).toBe(primaryScore(cold));
    expect(cold.score).toBeGreaterThan(0);
  });

  it('adds at most its own weight and separates two otherwise identical games', () => {
    const dull = at({ excitement: 0 });
    const wild = at({ excitement: 10 });
    expect(wild.excitement).toBeCloseTo(EXCITEMENT_TIEBREAK_WEIGHT, 10);
    expect(wild.score - dull.score).toBeCloseTo(EXCITEMENT_TIEBREAK_WEIGHT, 10);
    expect(primaryScore(wild)).toBeCloseTo(primaryScore(dull), 10);
  });

  it('never overturns a primary difference', () => {
    // A noticeably closer game with the dullest possible history still outranks a
    // blowout with a maximal one.
    const closer = at({ homeWp: 0.52, excitement: 0 });
    const blowout = at({ homeWp: 0.9, excitement: 10 });
    expect(closer.score).toBeGreaterThan(blowout.score);
  });
});

describe('wall ordering', () => {
  const entries = [
    { id: 'c_blowout', rank: at({ homeWp: 0.95, period: 4, clockSec: 100, lead: 28 }) },
    { id: 'a_thriller', rank: at({ homeWp: 0.51, period: 4, clockSec: 90, lead: 3, possSide: 'away', yardline100: 4 }) },
    { id: 'b_early_even', rank: at({ homeWp: 0.5, period: 1, clockSec: 880 }) },
  ];

  it('puts the best game first regardless of input order', () => {
    expect(wallOrder(entries)).toEqual(['a_thriller', 'b_early_even', 'c_blowout']);
    expect(wallOrder([...entries].reverse())).toEqual(['a_thriller', 'b_early_even', 'c_blowout']);
  });

  it('breaks exact ties on the id, so the same slate always renders the same order', () => {
    const tied = [
      { id: 'zzz', rank: at({ homeWp: 0.5 }) },
      { id: 'aaa', rank: at({ homeWp: 0.5 }) },
    ];
    expect(wallOrder(tied)).toEqual(['aaa', 'zzz']);
    expect(wallOrder([...tied].reverse())).toEqual(['aaa', 'zzz']);
  });

  it('does not mutate the array it was given', () => {
    const input = [...entries];
    sortByWallRank(input);
    expect(input.map((e) => e.id)).toEqual(entries.map((e) => e.id));
  });

  it('sinks games with no usable live probability to the bottom', () => {
    const order = wallOrder([
      { id: 'unknown', rank: at({ homeWp: Number.NaN }) },
      { id: 'dull', rank: at({ homeWp: 0.9 }) },
    ]);
    expect(order).toEqual(['dull', 'unknown']);
  });
});
