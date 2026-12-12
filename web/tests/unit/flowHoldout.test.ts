/** Scoring of the 2026 held-out curves (scripts/flow-holdout.mjs, front-office#434). */
import { describe, expect, it } from 'vitest';
import { holdout } from '../../scripts/flow-holdout.mjs';

const game = (id: string, pre: number, wps: number[], homeWon: boolean) => ({
  season: 2026, gameId: id, modelVersion: 'v', wpInputs: { pregameHomeWp: pre, postseason: 0 },
  home: { abbr: 'H' }, away: { abbr: 'A' },
  plays: [...wps, homeWon ? 1 : 0].map((homeWp, i, all) => ({
    period: i + 1, homeWp,
    homeScore: i === all.length - 1 && homeWon ? 1 : 0, awayScore: i === all.length - 1 && !homeWon ? 1 : 0,
  })),
});

describe('holdout', () => {
  it('scores every play but the last, against the result, with both baselines', () => {
    const h = holdout([game('1', 0.6, [0.6, 0.8], true)], 2026);
    expect(h.games_scored).toBe(1);
    expect(h.overall.plate_appearances).toBe(2);
    expect(h.overall.brier).toBeCloseTo(((0.4 ** 2) + (0.2 ** 2)) / 2, 4);
    expect(h.overall.pregame_only_brier).toBeCloseTo(0.16, 4);
    expect(h.overall.coin_flip_brier).toBe(0.25);
    expect(h.by_inning.map((x: { inning: string }) => x.inning)).toEqual(['1', '2']);
  });

  it('scores each team from its own side and skips games without pre-game inputs or of another season', () => {
    const noPre = { ...game('2', 0.5, [0.5], true), wpInputs: null };
    const other = { ...game('3', 0.5, [0.5], true), season: 2025 };
    const h = holdout([game('1', 0.3, [0.3], false), noPre, other], 2026);
    expect(h.games_scored).toBe(1);
    expect(h.games_unscored).toBe(1);
    const [a, home] = h.by_team;
    expect(a.team).toBe('A');
    expect(a.brier).toBeCloseTo(0.09, 4);
    expect(home.brier).toBeCloseTo(0.09, 4);
  });
});
