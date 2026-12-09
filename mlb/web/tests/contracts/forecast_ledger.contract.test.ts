/**
 * Forecast ledger contract v1 (MLB-Analytics#217; schema owner front-office#298,
 * aggregator schemas/forecast_ledger.schema.json).
 *
 * web/public/data/forecast_ledger.json is written by tools/build_forecast_ledger.R.
 * This mirrors the aggregator's gate 5 rules that can be checked on one file:
 * exact keys and order, string game_id, UTC `Z` timestamps, team codes,
 * probabilities strictly inside (0, 1), coin flip exactly 0.5, genuine strictly
 * before first pitch, one row per game per kind, one season per file, and no
 * betting vocabulary. Append-only history is checked by the aggregator against
 * the last deployed copy.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR } from '../helpers/datasets';

const UTC_Z = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/;
const YMD = /^\d{4}-\d{2}-\d{2}$/;
const TEAM = /^[A-Z]{2,4}$/;
const ROW_KEYS = [
  'game_id', 'game_date', 'game_start', 'home_team', 'away_team', 'kind',
  'forecast_generated_at', 'home_win_probability', 'baseline_coin_flip',
  'baseline_home_record', 'home_won',
];
const TOP_KEYS = ['schema_version', 'sport', 'season', 'generated_at', 'rows'];
const probability = z.number().gt(0).lt(1);

const RowSchema = z
  .object({
    game_id: z.string().min(1).max(64),
    game_date: z.string().regex(YMD),
    game_start: z.string().regex(UTC_Z),
    home_team: z.string().regex(TEAM),
    away_team: z.string().regex(TEAM),
    kind: z.enum(['genuine', 'backtest']),
    forecast_generated_at: z.string().regex(UTC_Z),
    home_win_probability: probability,
    baseline_coin_flip: z.literal(0.5),
    baseline_home_record: probability,
    home_won: z.boolean().nullable(),
  })
  .strict();

const LedgerSchema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('mlb'),
    season: z.string().regex(/^\d{4}$/),
    generated_at: z.string().regex(UTC_Z),
    rows: z.array(RowSchema),
  })
  .strict();

// Same list as tools/publish_web.R .PW_FORBIDDEN_BETTING_TERMS.
const BANNED = [
  /sportsbook/i, /betmgm/i, /draftkings/i, /fanduel/i, /pointsbet/i, /bovada/i, /bet365/i,
  /moneyline/i, /runline/i, /over\/under/i, /\bparlay\b/i, /\bvig\b/i, /\bjuice\b/i, /\bprop bet\b/i,
  /\bodds\b/i, /\bwager/i, /\bbetting\b/i, /\bspread\b/i,
];

const file = path.join(DATA_DIR, 'forecast_ledger.json');
const raw = fs.readFileSync(file, 'utf8');
const ledger = JSON.parse(raw);
const ms = (s: string) => Date.parse(s);

describe('forecast_ledger.json (contract v1)', () => {
  it('parses against the strict schema', () => {
    const r = LedgerSchema.safeParse(ledger);
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5))).toBe(true);
  });

  it('keeps contract key order at the top level and in every row', () => {
    expect(Object.keys(ledger)).toEqual(TOP_KEYS);
    for (const row of ledger.rows) expect(Object.keys(row)).toEqual(ROW_KEYS);
  });

  it('has one row per game per kind, distinct teams, one season', () => {
    const keys = ledger.rows.map((r: { game_id: string; kind: string }) => `${r.game_id}|${r.kind}`);
    expect(new Set(keys).size).toBe(keys.length);
    for (const r of ledger.rows) {
      expect(r.home_team).not.toBe(r.away_team);
      expect(r.game_date.slice(0, 4)).toBe(ledger.season);
    }
  });

  it('logs genuine rows strictly before first pitch and never after the file stamp', () => {
    const stamp = ms(ledger.generated_at);
    for (const r of ledger.rows) {
      expect(ms(r.forecast_generated_at)).toBeLessThanOrEqual(stamp);
      if (r.kind === 'genuine') expect(ms(r.forecast_generated_at)).toBeLessThan(ms(r.game_start));
    }
  });

  it('carries no betting vocabulary in keys or strings', () => {
    for (const re of BANNED) expect(re.test(raw), String(re)).toBe(false);
  });
});
