/**
 * When a late game's play-by-play is missing, the pipeline leaves that game's two teams
 * blank in the shot-quality block, with the reason. The publish gate accepts exactly that
 * and nothing looser. Synthetic rows only.
 */
import { describe, expect, it } from 'vitest';
import type { TeamShotQualityBlock, TeamShotQualityEnd, TeamShotQualityRow } from '@/lib/momentumTypes';
import {
  MAX_BLANK_TEAMS,
  MISSING_PLAY_BY_PLAY,
  blankShotQualityTeams,
  isBlankShotQualityRow,
  shotQualityBlankProblems,
} from '../helpers/shotQualityBlanks';

const fullEnd = (): TeamShotQualityEnd => ({
  attempts: 450, xefg: 0.53, xefg_raw: 0.53, xefg_rank: 10, actual_efg: 0.55, gap: 0.02, gap_raw: 0.02,
  gap_low: -0.03, gap_high: 0.07, gap_se: 0.0255, gap_interval_includes_zero: true, gap_rank: null,
  gap_reading: 'not distinguishable from expected', shrinkage: null, null_reasons: null,
});
const blankEnd = (): TeamShotQualityEnd => ({
  attempts: null, xefg: null, xefg_raw: null, xefg_rank: null, actual_efg: null, gap: null, gap_raw: null,
  gap_low: null, gap_high: null, gap_se: null, gap_interval_includes_zero: null, gap_rank: null,
  gap_reading: null, shrinkage: null, null_reasons: { row: MISSING_PLAY_BY_PLAY },
});
const row = (team: string, blank = false): TeamShotQualityRow => ({
  team, team_name: team, games_played: 5, ranked: true, complete: !blank, first_game: '2026-12-21',
  last_game: '2026-12-28', offence: blank ? blankEnd() : fullEnd(), defence: blank ? blankEnd() : fullEnd(),
});
const block = (rows: TeamShotQualityRow[]) =>
  ({ windows: ['5'], by_window: { '5': { window: '5', rows } } }) as unknown as TeamShotQualityBlock;

describe('shot-quality rows left blank for a missing game', () => {
  it('has no problem with full rows, or with both ends blank for the missing-game reason', () => {
    expect(shotQualityBlankProblems(block([row('AAA'), row('BBB')]))).toEqual([]);
    const b = block([row('AAA', true), row('BBB', true), row('CCC')]);
    expect(shotQualityBlankProblems(b)).toEqual([]);
    expect(blankShotQualityTeams(b)).toEqual(new Set(['AAA', 'BBB']));
    expect(isBlankShotQualityRow(row('AAA', true))).toBe(true);
    expect(isBlankShotQualityRow(row('AAA'))).toBe(false);
  });

  it('rejects a blank value in a row that claims to be complete', () => {
    const r = row('AAA');
    r.offence.xefg = null;
    expect(shotQualityBlankProblems(block([r])).join()).toMatch(/5 AAA offence xefg/);
  });

  it('rejects an incomplete row without the reason', () => {
    const r = row('AAA', true);
    r.defence.null_reasons = null;
    expect(shotQualityBlankProblems(block([r])).join()).toMatch(/5 AAA defence.*reason/);
  });

  it('rejects an incomplete row that still carries a number', () => {
    const r = row('AAA', true);
    r.offence.gap = 0.02;
    expect(shotQualityBlankProblems(block([r])).join()).toMatch(/5 AAA offence gap/);
  });

  it('rejects more blank teams than a couple of late games can explain', () => {
    const rows = Array.from({ length: MAX_BLANK_TEAMS + 1 }, (_, i) => row(`T${i}`, true));
    expect(shotQualityBlankProblems(block(rows.slice(1)))).toEqual([]);
    expect(shotQualityBlankProblems(block(rows)).join()).toMatch(/teams are blank/);
  });
});
