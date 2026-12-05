import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { possessionPoints, possessionStates, type PossessionPlay, type PossessionState } from '@/lib/live/possession';

const fixture = JSON.parse(readFileSync(resolve(__dirname, '../../../../tests/fixtures/live/possession_cases.json'), 'utf8')) as {
  cases: { name: string; plays: PossessionPlay[]; expect: PossessionState[] }[];
};

describe('possession states (shared cases with R/live_possession.R)', () => {
  it('has cases', () => expect(fixture.cases.length).toBeGreaterThan(0));
  for (const c of fixture.cases) {
    it(c.name, () => expect(possessionStates(c.plays)).toEqual(c.expect));
  }
});

describe('possession points', () => {
  const params = { pointsPerPossession: 1.2, offensiveReboundRate: 0.25 };
  it('is half a possession either way, and less after a miss', () => {
    expect(possessionPoints('home', params)).toBeCloseTo(0.6);
    expect(possessionPoints('away', params)).toBeCloseTo(-0.6);
    expect(possessionPoints('loose_home', params)).toBeCloseTo(-0.3);
    expect(possessionPoints('loose_away', params)).toBeCloseTo(0.3);
    expect(possessionPoints('none', params)).toBe(0);
  });
  it('a steal moves the term by one possession', () => {
    expect(possessionPoints('home', params) - possessionPoints('away', params)).toBeCloseTo(params.pointsPerPossession);
  });
});
