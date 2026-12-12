/** Pure helpers of the Rotation & Bullpen page (front-office#290). */
import { describe, expect, it } from 'vitest';
import {
  ENTRY_INNING_BUCKETS,
  SCORE_STATES,
  closeGameShare,
  findTeam,
  ipNotation,
  pct,
  relieversByRole,
  shares,
  sortedTeams,
  usualEntry,
} from '@/lib/rotationBullpen/view';
import { sampleDataset, sampleTeam } from '../fixtures/rotationBullpen/sample';

describe('rotationBullpen view helpers', () => {
  it('writes innings in baseball notation', () => {
    expect(ipNotation(5.6667)).toBe('5.2');
    expect(ipNotation(6)).toBe('6.0');
    expect(ipNotation(5.3333)).toBe('5.1');
    expect(ipNotation(null)).toBe('—');
  });

  it('sorts clubs by name and finds one by code', () => {
    expect(sortedTeams(sampleDataset).map((t) => t.team)).toEqual(['ATH', 'KC']);
    expect(sortedTeams(null)).toEqual([]);
    expect(findTeam(sampleDataset, 'KC')?.team_name).toBe('Kansas City Royals');
    expect(findTeam(sampleDataset, 'NYY')).toBeNull();
  });

  it('turns counts into shares, with 0 when there is nothing', () => {
    const closer = sampleTeam.bullpen[0];
    const s = shares(closer.entry_score, SCORE_STATES);
    expect(s.find((x) => x.key === 'lead_1_3')?.share).toBeCloseTo(5 / 6);
    const none = shares({ a: 0, b: 0 }, ['a', 'b']);
    expect(none.every((x) => x.share === 0)).toBe(true);
  });

  it('finds the usual entry inning', () => {
    expect(usualEntry(sampleTeam.bullpen[0].entry_inning, ENTRY_INNING_BUCKETS)).toBe('9+');
    expect(usualEntry({ '1-5': 0, '6': 0, '7': 0, '8': 0, '9+': 0 }, ENTRY_INNING_BUCKETS)).toBeNull();
  });

  it('measures the close-game share', () => {
    expect(closeGameShare(sampleTeam.bullpen[0])).toBe(1);
    expect(closeGameShare(sampleTeam.bullpen[1])).toBe(0);
    expect(pct(0.5)).toBe('50%');
    expect(pct(null)).toBe('—');
  });

  it('groups relievers closer, setup, middle relief', () => {
    const g = relieversByRole(sampleTeam);
    expect(g.map((x) => x.role)).toEqual(['closer', 'setup', 'middle']);
    expect(g.map((x) => x.relievers.map((r) => r.pitcher_id))).toEqual([['cl'], ['su'], ['mr']]);
  });
});
