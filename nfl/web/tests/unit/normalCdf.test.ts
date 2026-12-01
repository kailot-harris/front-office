import { describe, it, expect } from 'vitest';
import { normalCdf } from '@/lib/math';

describe('normalCdf', () => {
  it('matches standard normal CDF reference values within 1e-6', () => {
    expect(normalCdf(0)).toBeCloseTo(0.5, 6);
    expect(normalCdf(1)).toBeCloseTo(0.841345, 6);
    expect(normalCdf(-1.96)).toBeCloseTo(0.024998, 6);
  });
});
