/**
 * forecast_ledger.json contract (ledger contract v1).
 *
 * Written every run by tools/build_forecast_ledger.R from the prediction log
 * and the schedule. One row per game per kind; a row is "genuine" only if its
 * forecast was written before game_start. The file is append-only across runs
 * (checked in tests/test_forecast_ledger.R); this test checks the shape, the
 * genuine-before-tip rule, uniqueness, banned terms, and that the genuine
 * resolved rows reproduce projections_diagnostics.json's genuineForecast block.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, NBA_TEAMS } from '../helpers/datasets';

const UTC_ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf-8'));
// Strictly inside (0, 1); the builder clamps to [0.001, 0.999] (SB-1 schema).
const prob = z.number().finite().gt(0).lt(1);
const team = z.enum(NBA_TEAMS as unknown as [string, ...string[]]).and(z.string().regex(/^[A-Z]{2,4}$/));

export const ForecastLedgerRowSchema = z
  .object({
    game_id: z.string().min(1).max(64),
    game_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    game_start: z.string().regex(UTC_ISO),
    home_team: team,
    away_team: team,
    kind: z.enum(['genuine', 'backtest']),
    forecast_generated_at: z.string().regex(UTC_ISO),
    home_win_probability: prob,
    baseline_coin_flip: z.literal(0.5),
    baseline_home_record: prob,
    home_won: z.boolean().nullable(),
  })
  .strict();

export const ForecastLedgerSchema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nba'),
    season: z.string().regex(/^\d{4}-\d{2}$/),
    generated_at: z.string().regex(UTC_ISO),
    rows: z.array(ForecastLedgerRowSchema),
  })
  .strict();

type Ledger = z.infer<typeof ForecastLedgerSchema>;

const BANNED =
  /\b(bet|bets|betting|wager|wagers|stake|stakes|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|spread|spreads|over\/under|gambling|implied_probability|market_odds|american_odds|decimal_odds|fractional_odds)\b/i;

describe('forecast_ledger.json', () => {
  const raw = fs.readFileSync(path.join(DATA_DIR, 'forecast_ledger.json'), 'utf-8');
  const ledger = read('forecast_ledger.json') as Ledger;

  it('matches the v1 contract', () => {
    const r = ForecastLedgerSchema.safeParse(ledger);
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5))).toBe(true);
  });

  it('keeps the top-level field order, with generated_at near the start', () => {
    expect(Object.keys(ledger)).toEqual(['schema_version', 'sport', 'season', 'generated_at', 'rows']);
    expect(raw.slice(0, 4096)).toContain('"generated_at"');
  });

  it('keeps the row field order of the contract', () => {
    const order = Object.keys(ForecastLedgerRowSchema.shape);
    for (const row of ledger.rows) expect(Object.keys(row)).toEqual(order);
  });

  it('has a genuine forecast only when it was written before tip-off', () => {
    const late = ledger.rows.filter(
      (r) => r.kind === 'genuine' && Date.parse(r.forecast_generated_at) >= Date.parse(r.game_start),
    );
    expect(late.map((r) => r.game_id)).toEqual([]);
  });

  it('has no forecast written after the file itself', () => {
    const fileTime = Date.parse(ledger.generated_at);
    expect(ledger.rows.filter((r) => Date.parse(r.forecast_generated_at) > fileTime)).toEqual([]);
  });

  it('has one row per game per kind, and different teams in every game', () => {
    const keys = ledger.rows.map((r) => `${r.game_id}|${r.kind}`);
    expect(new Set(keys).size).toBe(keys.length);
    expect(ledger.rows.filter((r) => r.home_team === r.away_team)).toEqual([]);
  });

  it('game_date is the US calendar date of game_start (UTC date or the day before)', () => {
    for (const r of ledger.rows) {
      const utcDay = r.game_start.slice(0, 10);
      const prev = new Date(Date.parse(`${utcDay}T00:00:00Z`) - 86400000).toISOString().slice(0, 10);
      expect([utcDay, prev]).toContain(r.game_date);
    }
  });

  it('uses no betting terms in keys or strings', () => {
    expect(raw).not.toMatch(BANNED);
  });

  it('genuine resolved rows reproduce the genuineForecast block of projections_diagnostics.json', () => {
    const diag = read('projections_diagnostics.json');
    const gf = diag?.genuineForecast ?? diag?.accuracy?.genuineForecast;
    if (!gf || typeof gf.totalGames !== 'number') return; // block absent: nothing to compare
    const res = ledger.rows.filter((r) => r.kind === 'genuine' && r.home_won !== null);
    const clip = (p: number) => Math.min(Math.max(p, 1e-6), 1 - 1e-6);
    const brier =
      res.reduce((s, r) => s + (clip(r.home_win_probability) - (r.home_won ? 1 : 0)) ** 2, 0) / res.length;
    // The ledger and the diagnostics come from the same run; a later result can
    // reach one before the other only between pipeline stages.
    expect(res.length).toBe(gf.totalGames);
    expect(Math.round(brier * 1e4) / 1e4).toBeCloseTo(gf.brierScore, 4);
  });
});
