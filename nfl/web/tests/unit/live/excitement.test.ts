/**
 * Excitement index, ported from the NBA board with its tests (NFL_analytics#305,
 * carved out of #306). Pure function of a win-probability trajectory, so the two
 * boards must score the same trajectory identically.
 */
import { describe, expect, it } from 'vitest';
import { computeExcitementIndex, excitementTier } from '@/lib/live/excitement';

describe('Excitement index (ported for #305)', () => {
  it('scores routine wire-to-wire games low and seesaw thrillers high', () => {
    expect(computeExcitementIndex([{ y: 0.5 }])).toBeNull();
    const routine = computeExcitementIndex([{ y: 0.65 }, { y: 0.75 }, { y: 0.88 }, { y: 0.96 }, { y: 1.0 }]);
    expect(routine).not.toBeNull();
    expect(routine!.tier).toBe('Routine');
    expect(routine!.leadChanges).toBe(0);

    const thriller = computeExcitementIndex([
      { y: 0.52 },
      { y: 0.25 },
      { y: 0.68 },
      { y: 0.30 },
      { y: 0.82 },
      { y: 0.40 },
      { y: 0.91 },
      { y: 0.35 },
      { y: 1.0 },
    ]);
    expect(thriller).not.toBeNull();
    expect(thriller!.score).toBeGreaterThanOrEqual(8.5);
    expect(thriller!.tier).toBe('Instant classic');
    expect(thriller!.leadChanges).toBe(8);
  });

  it('returns null until the trajectory has two points, so a cold open has no score', () => {
    expect(computeExcitementIndex([])).toBeNull();
    expect(computeExcitementIndex([{ y: 0.42 }])).toBeNull();
    expect(computeExcitementIndex([{ y: 0.42 }, { y: 0.42 }])).not.toBeNull();
  });

  it('caps the score at 10 and reports the swing it measured', () => {
    const wild = computeExcitementIndex(Array.from({ length: 40 }, (_, i) => ({ y: i % 2 === 0 ? 0.05 : 0.95 })));
    expect(wild!.score).toBe(10);
    expect(wild!.totalSwing).toBeGreaterThan(10);
    expect(wild!.leadChanges).toBe(39);
  });

  it('counts a flip of the 50% favorite, and does not count hovering on the line', () => {
    expect(computeExcitementIndex([{ y: 0.6 }, { y: 0.4 }])!.leadChanges).toBe(1);
    expect(computeExcitementIndex([{ y: 0.6 }, { y: 0.5 }, { y: 0.7 }])!.leadChanges).toBe(0);
    expect(computeExcitementIndex([{ y: 0.5 }, { y: 0.4 }])!.leadChanges).toBe(0);
  });

  it('skips points that are not finite instead of poisoning the total', () => {
    const summary = computeExcitementIndex([{ y: 0.5 }, { y: Number.NaN }, { y: 0.8 }]);
    expect(summary).not.toBeNull();
    expect(Number.isFinite(summary!.score)).toBe(true);
    expect(Number.isFinite(summary!.totalSwing)).toBe(true);
  });

  it('maps every tier boundary', () => {
    expect(excitementTier(0)).toBe('Routine');
    expect(excitementTier(2.49)).toBe('Routine');
    expect(excitementTier(2.5)).toBe('Competitive');
    expect(excitementTier(4.5)).toBe('Tense');
    expect(excitementTier(6.5)).toBe('Thriller');
    expect(excitementTier(8.5)).toBe('Instant classic');
    expect(excitementTier(10)).toBe('Instant classic');
  });
});
