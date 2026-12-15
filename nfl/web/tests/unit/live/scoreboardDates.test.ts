/**
 * scoreboardDates (NFL_analytics#423): before 06:00 ET it is still last night's slate, so only
 * yesterday's ET date is returned; from 06:00 ET on it is today's date.
 */
import { describe, expect, it } from 'vitest';
import { scoreboardDates } from '@/lib/live/espnAdapter';

describe('scoreboardDates', () => {
  it('returns only yesterday at 1:30 AM ET', () => {
    expect(scoreboardDates(new Date('2026-12-05T06:30:00Z'))).toEqual(['20261204']);
  });
  it('returns only yesterday at 05:59 ET', () => {
    expect(scoreboardDates(new Date('2026-12-15T10:59:00Z'))).toEqual(['20261214']);
  });
  it('returns today from 06:00 ET', () => {
    expect(scoreboardDates(new Date('2026-12-15T11:00:00Z'))).toEqual(['20261215']);
  });
  it('returns that evening ET date at 8:30 PM ET (01:30Z)', () => {
    expect(scoreboardDates(new Date('2026-12-05T01:30:00Z'))).toEqual(['20261204']);
  });
});
