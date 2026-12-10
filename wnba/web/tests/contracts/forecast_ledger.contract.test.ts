/**
 * forecast_ledger.json contract v1 (build_forecast_ledger.R).
 *
 * Shape: {schema_version: 1, sport: "wnba", season, generated_at, rows[]}, every
 * row carrying exactly the contract's fields. Rules checked here:
 *   - a "genuine" row's forecast_generated_at is strictly before its game_start
 *     (anything reconstructed later must be "backtest");
 *   - all times are UTC ISO 8601 ("...Z");
 *   - one row per game per kind;
 *   - probabilities in [0, 1], baseline_coin_flip is 0.5, home_won is boolean or null;
 *   - rows sorted by game_start, game_id, kind (the writer's order);
 *   - the current season is present as backtest rows;
 *   - no betting vocabulary anywhere in the file.
 * The append-only rule across runs is covered by the R unit test
 * tests/unit/test_forecast_ledger.R (it needs two runs, not one file).
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR } from '../helpers/datasets';
import type { ForecastLedger } from '../../lib/forecastLedgerTypes';

const FILE = path.join(DATA_DIR, 'forecast_ledger.json');
const RAW = fs.readFileSync(FILE, 'utf-8');
const DATA = JSON.parse(RAW) as ForecastLedger;

// Same list as player_leaders.contract.test.ts (betting-term policy, owner 2026-12-04).
const FORBIDDEN_BETTING_RE =
  /\b(betting odds|odds-on|american[_ -]?odds|decimal[_ -]?odds|fractional[_ -]?odds|market[_ -]?odds|implied[_ -]?probability|wagers?|wagered|wagering|stakes?|staked|moneylines?|parlays?|sportsbooks?|bookmakers?|vig|vigorish|spreads?|over\/under|over_under|overunder|bets?|bettors?|betting|gambl(?:e|er|ers|ing))\b/i;
const UTC_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
// Strictly inside (0, 1): the shared schema (front-office#298) forbids 0 and 1.
const prob = z.number().finite().gt(0).lt(1);

const RowSchema = z
  .object({
    game_id: z.string().min(1),
    game_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    game_start: z.string().regex(UTC_RE),
    home_team: z.string().min(1),
    away_team: z.string().min(1),
    kind: z.enum(['genuine', 'backtest']),
    forecast_generated_at: z.string().regex(UTC_RE),
    home_win_probability: prob,
    baseline_coin_flip: z.literal(0.5),
    baseline_home_record: prob,
    home_won: z.boolean().nullable(),
  })
  .strict();

const LedgerSchema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('wnba'),
    season: z.string().regex(/^\d{4}$/),
    generated_at: z.string().regex(UTC_RE),
    rows: z.array(RowSchema),
  })
  .strict();

describe('forecast_ledger.json contract v1', () => {
  it('matches the schema', () => {
    const r = LedgerSchema.safeParse(DATA);
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5))).toBe(true);
  });

  it('every genuine forecast was written before the game started', () => {
    const late = DATA.rows.filter(
      (r) => r.kind === 'genuine' && !(Date.parse(r.forecast_generated_at) < Date.parse(r.game_start)),
    );
    expect(late.map((r) => r.game_id)).toEqual([]);
  });

  it('has one row per game per kind', () => {
    const keys = DATA.rows.map((r) => `${r.game_id}|${r.kind}`);
    expect(new Set(keys).size).toBe(keys.length);
  });

  // game_start is left out: a postponed game's genuine row keeps its old start
  // when the forecast no longer precedes the new one (the row is flagged instead).
  it('a game keeps the same teams and result across its rows', () => {
    const byGame = new Map<string, string>();
    for (const r of DATA.rows) {
      const sig = `${r.home_team}|${r.away_team}|${r.home_won}`;
      const seen = byGame.get(r.game_id);
      if (seen !== undefined) expect(sig, `game ${r.game_id}`).toBe(seen);
      byGame.set(r.game_id, sig);
    }
  });

  it('rows are sorted by game_start, game_id, kind', () => {
    const k = DATA.rows.map((r) => [r.game_start, r.game_id, r.kind].join('|'));
    expect(k).toEqual([...k].sort());
  });

  it('the season is present as backtest rows', () => {
    const backtest = DATA.rows.filter((r) => r.kind === 'backtest' && r.game_date.startsWith(DATA.season));
    expect(backtest.length).toBeGreaterThan(0);
  });

  it('has no betting vocabulary', () => {
    expect(RAW).not.toMatch(FORBIDDEN_BETTING_RE);
  });
});
