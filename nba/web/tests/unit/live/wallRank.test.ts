/**
 * Live wall ranking (NBA_analytics#395). The module is pure, so these tests pin the
 * scoring terms and the exact order they produce — including the cold-open case, where
 * no game has any win-probability history and the order must still be right.
 */
import { describe, expect, it } from 'vitest';
import {
  closeness,
  compareWallScores,
  rankWallGames,
  scoreWallGame,
  timePressure,
  wallOrder,
  WALL_CLUTCH_BONUS,
  WALL_PROMOTION_MIN,
  WALL_RESORT_MS,
  WALL_TIE_EPSILON,
  WALL_W_CLOSENESS,
  WALL_W_TIME,
  type WallRankInput,
} from '@/lib/live/wallRank';

const game = (over: Partial<WallRankInput> & { gameId: string }): WallRankInput => ({
  state: 'in',
  period: 1,
  clockSec: 720,
  homeWp: 0.5,
  lead: 0,
  excitement: null,
  ...over,
});

describe('wall constants', () => {
  it('re-sorts on a 30 second cadence and promotes at three games', () => {
    expect(WALL_RESORT_MS).toBe(30_000);
    expect(WALL_PROMOTION_MIN).toBe(3);
  });
});

describe('closeness', () => {
  it('is 1 at a coin flip and 0 at a decided game', () => {
    expect(closeness(0.5)).toBe(1);
    expect(closeness(1)).toBe(0);
    expect(closeness(0)).toBe(0);
  });

  it('falls off symmetrically either side of 50%', () => {
    expect(closeness(0.75)).toBeCloseTo(0.5, 10);
    expect(closeness(0.25)).toBeCloseTo(0.5, 10);
  });

  it('is 0 rather than NaN on a non-finite probability', () => {
    expect(closeness(Number.NaN)).toBe(0);
    expect(closeness(Number.POSITIVE_INFINITY)).toBe(0);
  });
});

describe('timePressure', () => {
  it('is 0 at tip and rises as the clock runs down', () => {
    expect(timePressure(1, 720)).toBe(0);
    expect(timePressure(3, 720)).toBeCloseTo(0.5, 10);
    expect(timePressure(4, 0)).toBe(1);
  });

  it('is monotone through the game', () => {
    const points = [
      timePressure(1, 720),
      timePressure(2, 360),
      timePressure(3, 120),
      timePressure(4, 300),
      timePressure(4, 10),
    ];
    for (let i = 1; i < points.length; i++) expect(points[i]).toBeGreaterThan(points[i - 1]);
  });

  it('treats overtime as late in the game', () => {
    expect(timePressure(5, 300)).toBeGreaterThan(0.85);
  });

  it('is 0 rather than NaN on non-finite input', () => {
    expect(timePressure(Number.NaN, 100)).toBe(0);
    expect(timePressure(4, Number.NaN)).toBe(0);
  });
});

describe('scoreWallGame', () => {
  it('sums the weighted closeness, time pressure and clutch bonus', () => {
    const s = scoreWallGame(game({ gameId: 'a', period: 4, clockSec: 120, homeWp: 0.5, lead: 2 }));
    expect(s.clutch).toBe(true);
    expect(s.closeness).toBe(1);
    expect(s.score).toBeCloseTo(
      WALL_W_CLOSENESS * s.closeness + WALL_W_TIME * s.timePressure + WALL_CLUTCH_BONUS,
      10,
    );
  });

  it('gives no clutch bonus to a blowout in the same minute', () => {
    const tight = scoreWallGame(game({ gameId: 'a', period: 4, clockSec: 120, homeWp: 0.52, lead: 2 }));
    const blowout = scoreWallGame(game({ gameId: 'b', period: 4, clockSec: 120, homeWp: 0.52, lead: 30 }));
    expect(tight.clutch).toBe(true);
    expect(blowout.clutch).toBe(false);
    expect(tight.score - blowout.score).toBeCloseTo(WALL_CLUTCH_BONUS, 10);
  });

  it('keeps a null excitement null and drops a non-finite one', () => {
    expect(scoreWallGame(game({ gameId: 'a' })).excitement).toBeNull();
    expect(scoreWallGame(game({ gameId: 'a', excitement: Number.NaN })).excitement).toBeNull();
    expect(scoreWallGame(game({ gameId: 'a', excitement: 7.5 })).excitement).toBe(7.5);
  });
});

describe('rankWallGames', () => {
  it('puts a close late game ahead of a close early one, and both ahead of a blowout', () => {
    const order = wallOrder([
      game({ gameId: 'blowout', period: 4, clockSec: 90, homeWp: 0.99, lead: 28 }),
      game({ gameId: 'early-close', period: 1, clockSec: 600, homeWp: 0.5, lead: 0 }),
      game({ gameId: 'late-close', period: 4, clockSec: 90, homeWp: 0.5, lead: 1 }),
    ]);
    expect(order).toEqual(['late-close', 'early-close', 'blowout']);
  });

  it('ranks correctly on a cold open, with no win-probability history anywhere', () => {
    const order = wallOrder([
      game({ gameId: 'c', period: 2, clockSec: 400, homeWp: 0.9, lead: 14, excitement: null }),
      game({ gameId: 'a', period: 4, clockSec: 45, homeWp: 0.51, lead: 1, excitement: null }),
      game({ gameId: 'b', period: 3, clockSec: 300, homeWp: 0.6, lead: 4, excitement: null }),
    ]);
    expect(order).toEqual(['a', 'b', 'c']);
  });

  it('uses excitement only to break a tie, never to beat a better primary score', () => {
    // Identical current state: excitement decides.
    const tied = wallOrder([
      game({ gameId: 'dull', period: 3, clockSec: 300, homeWp: 0.5, lead: 0, excitement: 1.2 }),
      game({ gameId: 'wild', period: 3, clockSec: 300, homeWp: 0.5, lead: 0, excitement: 8.8 }),
    ]);
    expect(tied).toEqual(['wild', 'dull']);

    // A clearly closer game is not demoted by a livelier but one-sided one.
    const notTied = wallOrder([
      game({ gameId: 'close-dull', period: 3, clockSec: 300, homeWp: 0.5, lead: 0, excitement: null }),
      game({ gameId: 'wide-wild', period: 3, clockSec: 300, homeWp: 0.95, lead: 20, excitement: 10 }),
    ]);
    expect(notTied).toEqual(['close-dull', 'wide-wild']);
  });

  it('puts a game with no excitement yet below a tied game that has one', () => {
    const order = wallOrder([
      game({ gameId: 'cold', period: 2, clockSec: 300, homeWp: 0.5, lead: 0, excitement: null }),
      game({ gameId: 'warm', period: 2, clockSec: 300, homeWp: 0.5, lead: 0, excitement: 0.1 }),
    ]);
    expect(order).toEqual(['warm', 'cold']);
  });

  it('breaks a complete tie by game id, so the order is stable across polls', () => {
    const inputs = [game({ gameId: 'b2' }), game({ gameId: 'a1' })];
    expect(wallOrder(inputs)).toEqual(['a1', 'b2']);
    expect(wallOrder([...inputs].reverse())).toEqual(['a1', 'b2']);
  });

  it('is pure: it does not touch the input array and repeats itself exactly', () => {
    const inputs = [
      game({ gameId: 'x', period: 4, clockSec: 10, homeWp: 0.5, lead: 1 }),
      game({ gameId: 'y', period: 1, clockSec: 700, homeWp: 0.8, lead: 6 }),
    ];
    const snapshot = JSON.stringify(inputs);
    const first = wallOrder(inputs);
    const second = wallOrder(inputs);
    expect(JSON.stringify(inputs)).toBe(snapshot);
    expect(second).toEqual(first);
  });

  it('returns an empty order for an empty slate', () => {
    expect(wallOrder([])).toEqual([]);
    expect(rankWallGames([])).toEqual([]);
  });

  it('treats scores inside the tie epsilon as tied and wider ones as ordered', () => {
    const a = scoreWallGame(game({ gameId: 'a', homeWp: 0.5 }));
    const b = { ...a, gameId: 'b', score: a.score - WALL_TIE_EPSILON / 2, excitement: 5 };
    // Within the epsilon: b's excitement wins despite the lower primary score.
    expect(compareWallScores(a, b)).toBeGreaterThan(0);
    const far = { ...a, gameId: 'c', score: a.score - WALL_TIE_EPSILON * 10, excitement: 10 };
    expect(compareWallScores(a, far)).toBeLessThan(0);
  });
});
