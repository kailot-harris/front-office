/**
 * postseason_projected_field.json contract (NFL_analytics#507), written by
 * run_export_projected_field() in export_postseason.R. `.strict()` keeps scheduled games and
 * forecasts out of it: a game_id or win probability here would fail.
 */
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { loadRaw } from '../helpers/datasets';

const ISO_UTC = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const code = z.string().regex(/^[A-Z]{2,3}$/);
const record = z.string().regex(/^\d+-\d+(-\d+)?$/);
const conf = z.enum(['AFC', 'NFC']);
const club = z
  .object({
    seed: z.number().int().min(1).max(7),
    team: code,
    name: z.string().min(2),
    role: z.enum(['division_winner', 'wildcard']),
    record,
    win_pct: z.number().min(0).max(1),
    playoff_prob: z.number().min(0).max(1).nullable(),
  })
  .strict();
const Schema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nfl'),
    season: z.number().int(),
    generated_at: z.string().regex(ISO_UTC),
    as_of: z.string().regex(ISO_UTC).nullable(),
    status: z.enum(['projected', 'no_games', 'bracket_set', 'not_available']),
    conferences: z.array(
      z
        .object({
          conference: conf,
          seeds: z.array(club).length(7),
          wild_card: z.array(z.object({ home_seed: z.number().int(), away_seed: z.number().int() }).strict()).length(3),
          next_out: z.array(z.object({ team: code, name: z.string().min(2), playoff_prob: z.number().gt(0).lte(1) }).strict()),
          level_on_record: z.array(z.object({ record: record.nullable(), in_field: z.array(code).min(1), out: z.array(code) }).strict()),
        })
        .strict(),
    ),
    byes: z.array(z.object({ conference: conf, seed: z.literal(1), team: code, name: z.string().min(2), record: record.nullable() }).strict()),
  })
  .strict();

const data = () => Schema.parse(loadRaw('postseason_projected_field.json'));

describe('postseason_projected_field.json', () => {
  it('matches the schema', () => {
    const res = Schema.safeParse(loadRaw('postseason_projected_field.json'));
    if (!res.success) throw new Error(JSON.stringify(res.error.issues.slice(0, 5)));
  });

  it('carries clubs only while projected, and bye clubs only once the bracket is set', () => {
    const d = data();
    expect(d.conferences.map((c) => c.conference)).toEqual(d.status === 'projected' ? ['AFC', 'NFC'] : []);
    if (d.status !== 'bracket_set') expect(d.byes).toEqual([]);
  });

  it('lists seeds 1 to 7 once each, with pairings 2v7, 3v6 and 4v5', () => {
    for (const c of data().conferences) {
      expect(c.seeds.map((s) => s.seed)).toEqual([1, 2, 3, 4, 5, 6, 7]);
      expect(new Set(c.seeds.map((s) => s.team)).size).toBe(7);
      expect(c.wild_card).toEqual([{ home_seed: 2, away_seed: 7 }, { home_seed: 3, away_seed: 6 }, { home_seed: 4, away_seed: 5 }]);
    }
  });

  it('names a club as in or out of the field consistently', () => {
    for (const c of data().conferences) {
      const field = c.seeds.map((s) => s.team);
      for (const t of [...c.next_out.map((n) => n.team), ...c.level_on_record.flatMap((l) => l.out)]) expect(field).not.toContain(t);
      for (const t of c.level_on_record.flatMap((l) => l.in_field)) expect(field).toContain(t);
    }
  });
});
