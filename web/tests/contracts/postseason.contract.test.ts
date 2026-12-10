/**
 * postseason.json contract (front-office#287), written by export_postseason.R (Stage 14.0f)
 * and read by /postseason. Only real scheduled postseason games; a final game is graded
 * only on a pre-game forecast.
 */
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { loadRaw } from '../helpers/datasets';

const ISO_UTC = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const team = z
  .object({
    team: z.string().regex(/^[A-Z]{2,3}$/),
    name: z.string().min(2),
    seed: z.number().int().min(1).max(7).nullable(),
    record: z.string().regex(/^\d+-\d+(-\d+)?$/).nullable(),
  })
  .strict();
const game = z
  .object({
    game_id: z.string().regex(/^\d{4}_(19|20|21|22)_[A-Z]{2,3}_[A-Z]{2,3}$/),
    conference: z.enum(['AFC', 'NFC']).nullable(),
    gameday: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    kickoff: z.string().regex(ISO_UTC).nullable(),
    neutral_site: z.boolean(),
    state: z.enum(['scheduled', 'in_progress', 'final']),
    home: team,
    away: team,
    home_score: z.number().int().nullable(),
    away_score: z.number().int().nullable(),
    winner: z.string().nullable(),
    forecast: z
      .object({
        kind: z.enum(['pregame', 'current']),
        home_win_probability: z.number().gt(0).lt(1),
        generated_at: z.string().regex(ISO_UTC).nullable(),
      })
      .strict()
      .nullable(),
    forecast_correct: z.boolean().nullable(),
  })
  .strict();
const Schema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nfl'),
    season: z.number().int(),
    generated_at: z.string().regex(ISO_UTC),
    status: z.enum(['not_set', 'in_progress', 'complete']),
    regular_season_complete: z.boolean(),
    seeds_verified: z.boolean(),
    rounds: z
      .array(
        z
          .object({ code: z.enum(['WC', 'DIV', 'CON', 'SB']), key: z.string(), label: z.string(), games: z.array(game) })
          .strict(),
      )
      .length(4),
    summary: z
      .object({ games_scheduled: z.number().int(), games_final: z.number().int(), graded: z.number().int(), correct: z.number().int() })
      .strict(),
  })
  .strict();

const data = () => Schema.parse(loadRaw('postseason.json'));

describe('postseason.json', () => {
  it('matches the schema', () => {
    const res = Schema.safeParse(loadRaw('postseason.json'));
    if (!res.success) throw new Error(JSON.stringify(res.error.issues.slice(0, 5)));
  });

  it('keeps the rounds in bracket order', () => {
    expect(data().rounds.map((r) => r.code)).toEqual(['WC', 'DIV', 'CON', 'SB']);
  });

  it('has no games before the bracket is set', () => {
    const d = data();
    if (d.status === 'not_set') expect(d.rounds.every((r) => r.games.length === 0)).toBe(true);
  });

  it('grades only final games, and only on a pre-game forecast', () => {
    for (const g of data().rounds.flatMap((r) => r.games)) {
      if (g.forecast_correct !== null) {
        expect(g.state, g.game_id).toBe('final');
        expect(g.forecast?.kind, g.game_id).toBe('pregame');
      }
      if (g.state === 'final') expect(g.forecast?.kind ?? 'pregame', `${g.game_id} final with a current forecast`).toBe('pregame');
      if (g.state !== 'final') expect(g.home_score, g.game_id).toBeNull();
    }
  });

  it('summary agrees with the games', () => {
    const d = data();
    const all = d.rounds.flatMap((r) => r.games);
    expect(d.summary.games_scheduled).toBe(all.length);
    expect(d.summary.games_final).toBe(all.filter((g) => g.state === 'final').length);
    expect(d.summary.graded).toBe(all.filter((g) => g.forecast_correct !== null).length);
    expect(d.summary.correct).toBe(all.filter((g) => g.forecast_correct === true).length);
  });
});
