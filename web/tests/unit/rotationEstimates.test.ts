/** URL settings, ranking and axis helpers of the ranked pairings list (#294 step 3). */
import { describe, expect, it } from 'vitest';
import {
  ESTIMATE_DEFAULT_STAT,
  estimateRows,
  estimatesAxis,
  estimatesOption,
  estimatesQuery,
  parseEstimatesSettings,
  slimEstimatesFile,
} from '@/lib/rotationEstimates';
import type { RotationEstimatesFile } from '@/lib/types';
import nykEstimates from '../fixtures/rotations/nyk_estimates.json';

const file = nykEstimates as RotationEstimatesFile;

describe('rotation estimates helpers', () => {
  it('defaults to the first Impact stat and the file default', () => {
    expect(ESTIMATE_DEFAULT_STAT).toBe('net_rating');
    expect(parseEstimatesSettings(null, file)).toEqual({ stat: 'net_rating', min: 250, sort: 'effect', show: 'all' });
  });

  it('parses good values and drops bad ones one by one', () => {
    const p = (q: string) => parseEstimatesSettings(new URLSearchParams(q), file);
    expect(p('stat=usage&min=450&sort=minutes&show=clear')).toEqual({ stat: 'usage', min: 450, sort: 'minutes', show: 'clear' });
    expect(p('stat=usage&min=451')).toMatchObject({ stat: 'usage', min: 250 });
    expect(p('min=450.0&sort=EFFECT')).toMatchObject({ min: 250, sort: 'effect' });
    expect(p('stat=__proto__')).toMatchObject({ stat: 'net_rating' });
  });

  it('round-trips through the query and leaves defaults out', () => {
    const s = { stat: 'def_rating' as const, min: 100, sort: 'minutes' as const, show: 'all' as const };
    const q = estimatesQuery('?on=1,2', s, file);
    expect(q).toBe('on=1,2&stat=def_rating&min=100&sort=minutes');
    expect(parseEstimatesSettings(new URLSearchParams(q), file)).toEqual(s);
    expect(estimatesQuery('', parseEstimatesSettings(null, file), file)).toBe('');
  });

  it('sorts by effect (best for the team first) or minutes, and filters', () => {
    const opt = estimatesOption(file, 100);
    const base = { stat: 'net_rating' as const, min: 100, sort: 'effect' as const, show: 'all' as const };
    expect(estimateRows(opt, base).map((r) => r.adjusted)).toEqual([6.2, 1.2]);
    expect(estimateRows(opt, { ...base, sort: 'minutes' }).map((r) => r.minutes)).toEqual([640.5, 310]);
    expect(estimateRows(opt, { ...base, show: 'clear' })).toHaveLength(1);
    expect(estimateRows(null, base)).toEqual([]);
    expect(estimatesOption(file, 999)).toBeNull();
  });

  it('builds an axis that holds zero and every interval', () => {
    const rows = estimateRows(estimatesOption(file, 250), { stat: 'net_rating', min: 250, sort: 'effect', show: 'all' });
    const axis = estimatesAxis(rows);
    expect(axis.lo).toBeLessThan(-3.5);
    expect(axis.hi).toBeGreaterThan(11);
    expect(estimatesAxis([])).toEqual({ lo: -1, hi: 1 });
  });

  it('keeps the rendered fields when slimming', () => {
    const slim = slimEstimatesFile(file);
    expect(slim.options[0].estimates[0]).toEqual(file.options[0].estimates[0]);
  });
});
