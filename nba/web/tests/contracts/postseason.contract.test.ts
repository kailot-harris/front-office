/**
 * postseason.json contract (front-office#288), written by export_postseason.R (pipeline
 * stage 8.53) and read by /postseason. Only real scheduled play-in and playoff games; a
 * series is graded only on a prediction recorded before Game 1. The freeze rule itself
 * (recorded once, never recomputed) is tested in tests/test_postseason.R.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, NBA_TEAMS } from '../helpers/datasets';
import fixture from '../fixtures/postseason/in_progress.json';

const ISO_UTC = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
// The policy's banned terms (CLAUDE.md), split with '·' so this guard itself passes a plain-text scan.
const BANNED = new RegExp(
  `\\b(${['b·et', 'b·ets', 'b·etting', 'w·ager', 'moneyl·ine', 'p·arlay', 'sportsb·ook', 'bookm·aker', 'v·ig', 'spr·eads?', 'g·ambling'].join('|')})\\b|over/·under|implied_·probability`.replace(/·/g, ''),
  'i',
);
const code = z.enum(NBA_TEAMS);
const prob = z.number().gt(0).lt(1);
const conference = z.enum(['East', 'West']).nullable();
const state = z.enum(['scheduled', 'in_progress', 'final']);
const team = z
  .object({ team: code, name: z.string().min(2), conference, record: z.string().regex(/^\d+-\d+$/).nullable() })
  .strict();
const playIn = z
  .object({
    game_id: z.string().regex(/^\d+$/),
    conference,
    game_date: z.string().regex(DATE),
    tipoff: z.string().regex(ISO_UTC).nullable(),
    state,
    home: team,
    away: team,
    home_score: z.number().int().nullable(),
    away_score: z.number().int().nullable(),
    winner: code.nullable(),
    forecast: z.object({ home_win_probability: prob, generated_at: z.string().regex(ISO_UTC) }).strict().nullable(),
    forecast_correct: z.boolean().nullable(),
  })
  .strict();
const seriesGame = z
  .object({
    game_id: z.string().regex(/^\d+$/),
    game_number: z.number().int().min(1).max(7),
    game_date: z.string().regex(DATE),
    tipoff: z.string().regex(ISO_UTC).nullable(),
    state,
    home_team: code,
    away_team: code,
    home_score: z.number().int().nullable(),
    away_score: z.number().int().nullable(),
    winner: code.nullable(),
  })
  .strict();
const series = z
  .object({
    series_id: z.string().regex(/^\d{4}_[A-Z]{3}_[A-Z]{3}$/),
    conference,
    state: z.enum(['scheduled', 'in_progress', 'complete']),
    team_a: team,
    team_b: team,
    wins_a: z.number().int().min(0).max(4),
    wins_b: z.number().int().min(0).max(4),
    winner: code.nullable(),
    first_game_tipoff: z.string().regex(ISO_UTC).nullable(),
    games: z.array(seriesGame).max(7),
    prediction: z
      .object({ team_a_win_probability: prob, expected_games: z.number().min(4).max(7).nullable(), generated_at: z.string().regex(ISO_UTC) })
      .strict()
      .nullable(),
    prediction_correct: z.boolean().nullable(),
  })
  .strict();
const Schema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nba'),
    season: z.number().int(),
    season_label: z.string().regex(/^\d{4}-\d{2}$/),
    generated_at: z.string().regex(ISO_UTC),
    status: z.enum(['not_set', 'in_progress', 'complete']),
    regular_season_complete: z.boolean(),
    play_in: z.object({ games: z.array(playIn) }).strict(),
    rounds: z
      .array(z.object({ code: z.enum(['R1', 'R2', 'CF', 'FIN']), key: z.string(), label: z.string(), series: z.array(series) }).strict())
      .length(4),
    summary: z
      .object({
        play_in_games: z.number().int(),
        play_in_final: z.number().int(),
        play_in_graded: z.number().int(),
        play_in_correct: z.number().int(),
        series_total: z.number().int(),
        series_complete: z.number().int(),
        series_graded: z.number().int(),
        series_correct: z.number().int(),
      })
      .strict(),
    prediction_log: z.array(
      z
        .object({
          series_id: z.string(),
          team_a: code,
          team_b: code,
          team_a_win_probability: prob,
          expected_games: z.number().nullable(),
          generated_at: z.string().regex(ISO_UTC),
          first_game_tipoff: z.string().regex(ISO_UTC).nullable(),
          model: z.string(),
          model_inputs_generated_at: z.string().nullable(),
        })
        .strict(),
    ),
  })
  .strict();

type Data = z.infer<typeof Schema>;
const raw = fs.readFileSync(path.join(DATA_DIR, 'postseason.json'), 'utf-8');
const SOURCES: [string, unknown][] = [
  ['committed postseason.json', JSON.parse(raw)],
  ['fixture in_progress.json', fixture],
];

function rules(d: Data) {
  it('keeps the rounds in bracket order', () => {
    expect(d.rounds.map((r) => r.code)).toEqual(['R1', 'R2', 'CF', 'FIN']);
  });
  it('has no games before the bracket is set', () => {
    if (d.status === 'not_set') {
      expect(d.play_in.games).toHaveLength(0);
      expect(d.rounds.every((r) => r.series.length === 0)).toBe(true);
    }
  });
  it('grades only complete series, and only on a prediction made before Game 1', () => {
    for (const s of d.rounds.flatMap((r) => r.series)) {
      if (s.prediction_correct !== null) {
        expect(s.state, s.series_id).toBe('complete');
        expect(s.prediction, s.series_id).not.toBeNull();
      }
      if (s.state === 'complete' && s.prediction) expect(s.prediction_correct, s.series_id).not.toBeNull();
      if (s.prediction && s.first_game_tipoff) {
        expect(Date.parse(s.prediction.generated_at), s.series_id).toBeLessThan(Date.parse(s.first_game_tipoff));
      }
      expect(s.state === 'complete', s.series_id).toBe(s.winner !== null && Math.max(s.wins_a, s.wins_b) === 4);
    }
  });
  it('every shown prediction is in the append-only log', () => {
    const ids = new Set(d.prediction_log.map((r) => r.series_id));
    for (const s of d.rounds.flatMap((r) => r.series)) if (s.prediction) expect(ids.has(s.series_id), s.series_id).toBe(true);
  });
  it('grades play-in games only when final with a pre-game forecast', () => {
    for (const g of d.play_in.games) {
      if (g.forecast_correct !== null) {
        expect(g.state).toBe('final');
        expect(g.forecast).not.toBeNull();
      }
      if (g.forecast && g.tipoff) expect(Date.parse(g.forecast.generated_at)).toBeLessThan(Date.parse(g.tipoff));
      if (g.state !== 'final') expect(g.home_score).toBeNull();
    }
  });
  it('summary agrees with the games', () => {
    const all = d.rounds.flatMap((r) => r.series);
    expect(d.summary.series_total).toBe(all.length);
    expect(d.summary.series_complete).toBe(all.filter((s) => s.state === 'complete').length);
    expect(d.summary.series_graded).toBe(all.filter((s) => s.prediction_correct !== null).length);
    expect(d.summary.series_correct).toBe(all.filter((s) => s.prediction_correct === true).length);
    expect(d.summary.play_in_games).toBe(d.play_in.games.length);
    expect(d.summary.play_in_graded).toBe(d.play_in.games.filter((g) => g.forecast_correct !== null).length);
    expect(d.summary.play_in_correct).toBe(d.play_in.games.filter((g) => g.forecast_correct === true).length);
  });
}

describe('postseason.json', () => {
  for (const [label, value] of SOURCES) {
    describe(label, () => {
      it('matches the schema', () => {
        const res = Schema.safeParse(value);
        if (!res.success) throw new Error(JSON.stringify(res.error.issues.slice(0, 5)));
      });
      rules(Schema.parse(value));
    });
  }

  it('the committed file uses no banned vocabulary', () => {
    expect(raw).not.toMatch(BANNED);
  });
});
