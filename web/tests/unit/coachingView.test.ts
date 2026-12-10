/**
 * Coaching page display helpers (front-office#291): formatting only, every value
 * comes from coaching_staffs.json.
 */
import { describe, expect, it } from 'vitest';
import type { CoachingRate, CoachingTeam, CoachingTendencies } from '@/lib/coaching/types';
import {
  TENDENCIES,
  cardTendencies,
  coachAnchor,
  diffFromLeague,
  diffText,
  rateText,
  recordText,
  sortTeams,
  tenureText,
  winPctText,
} from '@/lib/coaching/view';

const rate = (value: number | null, n = 100, min_n = 20): CoachingRate => ({ value, n, min_n });
const tend = (v: number | null): CoachingTendencies => ({
  season: 2026,
  games: 100,
  teams: ['AAA'],
  pinch_hitters_per_game: rate(v),
  pitchers_per_game: rate(v),
  intentional_walks_per_game: rate(v),
  sac_bunts_per_game: rate(v),
  stolen_base_attempts_per_game: rate(v),
});
const team = (code: string, v: number | null, stint: number | null = 2024): CoachingTeam => ({
  team: code,
  team_name: `${code} Club`,
  manager: {
    person_id: 1,
    name: `${code} Boss`,
    title: 'Manager',
    interim: false,
    club_stint_first_season: stint,
    club_record: { wins: 90, losses: 72, games: 162, win_pct: 0.556, first_season: 2024, last_season: 2026, seasons: 3 },
    career_record: null,
    tendencies: v === undefined ? null : tend(v),
  },
  staff: [],
  season_managers: [],
});

describe('coaching view helpers', () => {
  it('formats records and winning percentage', () => {
    const r = team('AAA', 1).manager!.club_record;
    expect(recordText(r)).toBe('90-72');
    expect(winPctText(r)).toBe('.556');
    expect(recordText(null)).toBe('—');
    expect(winPctText(null)).toBe('—');
  });

  it('shows the sample note instead of a withheld rate', () => {
    expect(rateText(rate(3.456))).toBe('3.46');
    expect(rateText(rate(null, 12, 20))).toBe('insufficient sample (n = 12, needs 20)');
  });

  it('compares with the league rate', () => {
    expect(diffFromLeague(rate(3.5), rate(3.25))).toBe(0.25);
    expect(diffText(0.25)).toBe('+0.25 vs league');
    expect(diffText(-0.1)).toBe('−0.10 vs league');
    expect(diffFromLeague(rate(null), rate(3))).toBeNull();
    expect(diffText(null)).toBe('');
  });

  it('describes tenure, including a manager with no games yet', () => {
    expect(tenureText(team('AAA', 1, 2024), 2026)).toBe('With the club since 2024 (3 seasons through 2026)');
    expect(tenureText(team('AAA', 1, null), 2026)).toBe('No 2026 regular-season games with this club');
  });

  it('falls back to the season manager with most games for card tendencies', () => {
    const t = team('AAA', 1);
    t.manager!.tendencies = null;
    t.season_managers = [
      { person_id: 2, name: 'Short', first_game: '2026-03-26', last_game: '2026-04-30', wins: 10, losses: 15, games: 25, tendencies: tend(1) },
      { person_id: 3, name: 'Long', first_game: '2026-05-01', last_game: '2026-09-27', wins: 70, losses: 67, games: 137, tendencies: tend(2) },
    ];
    expect(cardTendencies(t)?.who).toBe('Long');
  });

  it('sorts clubs by a tendency with missing values last', () => {
    const order = sortTeams([team('BBB', 1), team('AAA', null), team('CCC', 3)], 'pitchers_per_game').map((t) => t.team);
    expect(order).toEqual(['CCC', 'BBB', 'AAA']);
    expect(sortTeams([team('BBB', 1), team('AAA', 2)], 'team').map((t) => t.team)).toEqual(['AAA', 'BBB']);
  });

  it('has one spec per tendency and an upper-case anchor', () => {
    expect(new Set(TENDENCIES.map((s) => s.key)).size).toBe(5);
    expect(coachAnchor('nyy')).toBe('NYY');
  });
});
