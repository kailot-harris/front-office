/** The bracket tool keeps finished playoff games and only simulates the rest. */
import { describe, expect, it } from 'vitest';
import { simulateBracket } from '@/lib/postseason/simulateBracket';
import { finishedPlayoffs } from '../helpers/finishedPlayoffs';
import { playoffs } from '../helpers/datasets';

const field = playoffs();
const ROLLS = Array.from({ length: 60 }, (_, i) => i);
const run = (through: Parameters<typeof finishedPlayoffs>[1], roll = 0) => {
  const r = simulateBracket(field, finishedPlayoffs(field, through), roll);
  if (r.status !== 'ok') throw new Error(r.status);
  return r;
};

describe('simulateBracket', () => {
  it('a team that lost a finished game never reaches the Super Bowl, on any roll', () => {
    for (const [conf, seeds] of [['afc', field.afc_seeds], ['nfc', field.nfc_seeds]] as const) {
      const wildCardWinners = [seeds[0], seeds[4], seeds[5], seeds[6]].map((s) => s.team);
      const divisionalWinners = [seeds[4], seeds[6]].map((s) => s.team);
      for (const roll of ROLLS) {
        expect(wildCardWinners).toContain(run('WC', roll)[conf].team);
        expect(divisionalWinners).toContain(run('DIV', roll)[conf].team);
        expect(run('CON', roll)[conf].team).toBe(seeds[6].team);
      }
    }
  });

  it('still simulates the games that are left', () => {
    expect(new Set(ROLLS.map((r) => run('WC', r).champion.team)).size).toBeGreaterThan(1);
    expect(run('CON').superBowlFinal).toBe(false);
  });

  it('shows the real champion and margin once the Super Bowl is final', () => {
    for (const roll of ROLLS) {
      expect(run('SB', roll)).toMatchObject({ superBowlFinal: true, margin: 17, finishedGames: 13 });
      expect(run('SB', roll).champion.team).toBe(field.afc_seeds[6].team);
    }
  });

  it('counts the finished games it kept', () => {
    expect((['none', 'WC', 'DIV', 'CON'] as const).map((t) => run(t).finishedGames)).toEqual([0, 6, 10, 12]);
  });

  it('a scheduled or unfinished game is simulated, whatever its score so far', () => {
    const post = finishedPlayoffs(field, 'WC');
    for (const g of post.rounds[0].games) Object.assign(g, { state: 'in_progress', winner: null });
    expect(simulateBracket(field, post, 0)).toEqual(simulateBracket(field, null, 0));
  });

  it('ignores another season', () => {
    const post = { ...finishedPlayoffs(field, 'SB'), season: field.season - 1 };
    expect(simulateBracket(field, post, 0)).toEqual(simulateBracket(field, null, 0));
  });

  it('refuses when a finished game does not fit the projected field, instead of dropping it', () => {
    const post = finishedPlayoffs(field, 'WC');
    post.rounds[0].games[0].home.team = field.afc_seeds[2].team;
    expect(simulateBracket(field, post, 0).status).toBe('mismatch');
  });

  it('refuses a results file it cannot read, instead of replaying finished games', () => {
    const post = finishedPlayoffs(field, 'WC');
    const noRounds = { ...post, rounds: undefined } as unknown as typeof post;
    const noGames = { ...post, rounds: [{ ...post.rounds[0], games: undefined }] } as unknown as typeof post;
    expect(simulateBracket(field, noRounds, 0).status).toBe('unreadable');
    expect(simulateBracket(field, noGames, 0).status).toBe('unreadable');
  });

  it('gives no margin for a finished game without scores', () => {
    for (const side of ['home_score', 'away_score'] as const) {
      const post = finishedPlayoffs(field, 'SB');
      post.rounds[3].games[0][side] = null;
      expect(simulateBracket(field, post, 0)).toMatchObject({ status: 'ok', superBowlFinal: true, margin: null });
    }
  });

  it('refuses a field without seven seeds a side', () => {
    expect(simulateBracket({ ...field, afc_seeds: [] }, null, 0).status).toBe('no_field');
  });
});
