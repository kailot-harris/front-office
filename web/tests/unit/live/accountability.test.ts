/**
 * Public model accountability summary (NFL_analytics#306).
 *
 * The rows the bar grades are decided twice: export_live_accountability.R narrows the
 * prediction log, and computeAccountability() re-checks the basis. These tests cover the
 * browser half -- above all that a non-logged row can never reach the published number.
 */
import { describe, expect, it } from 'vitest';
import {
  computeAccountability,
  isLoggedProjectionBasis,
  type AccountabilityGameInput,
} from '@/lib/live/accountability';

const SINCE = '2026-11-16';

function game(over: Partial<AccountabilityGameInput> = {}): AccountabilityGameInput {
  return {
    game_id: '2026_11_KC_BUF',
    game_date: '2026-11-23',
    home_team: 'BUF',
    away_team: 'KC',
    is_completed: true,
    projection_basis: 'logged_pregame',
    predicted_winner: 'BUF',
    home_win_prob: 0.6,
    actual_winner: 'BUF',
    correct: true,
    ...over,
  };
}

describe('isLoggedProjectionBasis', () => {
  it('accepts only the logged pre-game basis', () => {
    expect(isLoggedProjectionBasis('logged_pregame')).toBe(true);
    expect(isLoggedProjectionBasis('backtest_preweek')).toBe(false);
    expect(isLoggedProjectionBasis('primary_ensemble')).toBe(false);
    expect(isLoggedProjectionBasis(null)).toBe(false);
    expect(isLoggedProjectionBasis(undefined)).toBe(false);
  });
});

describe('computeAccountability', () => {
  it('grades a correct logged game', () => {
    const s = computeAccountability([game()], SINCE);
    expect(s.graded).toBe(1);
    expect(s.correct).toBe(1);
    expect(s.accuracyPct).toBe(100);
    expect(s.brierScore).toBe(0.16); // (0.6 - 1)^2
    expect(s.upsetCount).toBe(0);
    expect(s.biggestUpset).toBeNull();
    expect(s.sinceDate).toBe(SINCE);
  });

  it('counts an upset when the winner was below even money, and keeps the biggest', () => {
    const s = computeAccountability(
      [
        game({ game_id: 'a', home_win_prob: 0.8, predicted_winner: 'BUF', actual_winner: 'KC', correct: false }),
        game({ game_id: 'b', home_win_prob: 0.95, predicted_winner: 'BUF', actual_winner: 'KC', correct: false }),
      ],
      SINCE,
    );
    expect(s.graded).toBe(2);
    expect(s.correct).toBe(0);
    expect(s.upsetCount).toBe(2);
    expect(s.biggestUpset).toMatchObject({ gameId: 'b', winner: 'KC', loser: 'BUF' });
    expect(s.biggestUpset!.winnerPregameProb).toBeCloseTo(0.05, 10);
    expect(s.biggestUpset!.magnitude).toBe(0.45);
  });

  it('skips rows that are not a graded logged forecast', () => {
    const rows = [
      game({ game_id: 'in-progress', is_completed: false }),
      game({ game_id: 'backtest', projection_basis: 'backtest_preweek' }),
      game({ game_id: 'no-basis', projection_basis: null }),
      game({ game_id: 'before-start', game_date: '2026-10-05' }),
      game({ game_id: 'no-result', actual_winner: null }),
      game({ game_id: 'no-pick', predicted_winner: null }),
    ];
    const s = computeAccountability(rows, SINCE);
    expect(s.graded).toBe(0);
    expect(s.accuracyPct).toBeNull();
    expect(s.brierScore).toBeNull();
  });

  it('grades a row with no probability for accuracy but not for Brier', () => {
    const s = computeAccountability([game({ home_win_prob: null })], SINCE);
    expect(s.graded).toBe(1);
    expect(s.correct).toBe(1);
    expect(s.brierScore).toBeNull();
  });

  it('falls back to comparing the winner when the exporter wrote no verdict', () => {
    const s = computeAccountability([game({ correct: null, predicted_winner: 'KC' })], SINCE);
    expect(s.graded).toBe(1);
    expect(s.correct).toBe(0);
  });

  it('grades every row when no start date is given', () => {
    expect(computeAccountability([game({ game_date: '2001-01-01' })], '').graded).toBe(1);
  });
});
