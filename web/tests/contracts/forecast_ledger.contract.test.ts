/**
 * Forecast ledger contract (NFL_analytics#338, epic front-office#297, schema SB-1 front-office#298).
 *
 * public/data/forecast_ledger.json is written by export_forecast_ledger.R (pipeline
 * Stage 14.0e). One row per game per kind ("genuine" = written before kickoff,
 * "backtest" = scored after the fact), each with the model's home win probability,
 * two baselines and the result. The front-office scoreboard reads it; this app does not.
 *
 * Checks the shape field by field, that genuine rows really were written before
 * kickoff, that the genuine record agrees with model_diagnostics.json, the manifest
 * registration, and that no key or string uses betting vocabulary. Ties stay
 * home_won = null and ungraded (SB-1 rule 4, proposed).
 */
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import {
  DATA_MANIFEST_FILE,
  DATASET_FILES,
  FORECAST_LEDGER_FILE,
  loadRaw,
} from '../helpers/datasets';
import { genuineRecordRows } from '../helpers/genuineRecord';
import { excusedGameIds } from '../helpers/refreshState';

const ISO_UTC = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const prob = z.number().gt(0).lt(1);

const RowSchema = z
  .object({
    game_id: z.string().regex(/^\d{4}_\d{2}_[A-Z]{2,4}_[A-Z]{2,4}$/),
    game_date: z.string().regex(DATE),
    game_start: z.string().regex(ISO_UTC),
    home_team: z.string().regex(/^[A-Z]{2,4}$/),
    away_team: z.string().regex(/^[A-Z]{2,4}$/),
    kind: z.enum(['genuine', 'backtest']),
    forecast_generated_at: z.string().regex(ISO_UTC),
    home_win_probability: prob,
    baseline_coin_flip: z.literal(0.5),
    baseline_home_record: prob,
    home_won: z.boolean().nullable(),
  })
  .strict();

const LedgerSchema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nfl'),
    season: z.string().regex(/^\d{4}$/),
    generated_at: z.string().regex(ISO_UTC),
    rows: z.array(RowSchema),
  })
  .strict();

type Ledger = z.infer<typeof LedgerSchema>;
type Row = Ledger['rows'][number];

const raw = loadRaw(FORECAST_LEDGER_FILE);
const ledger = raw as Ledger;

const brier = (rows: Row[], pick: (r: Row) => number) =>
  rows.reduce((s, r) => s + (pick(r) - (r.home_won ? 1 : 0)) ** 2, 0) / rows.length;

describe('forecast_ledger.json', () => {
  it('matches the SB-1 row contract exactly', () => {
    const result = LedgerSchema.safeParse(raw);
    if (!result.success) {
      const issues = result.error.issues
        .slice(0, 20)
        .map((i) => `  ${i.path.join('.') || '(root)'}: ${i.message}`);
      throw new Error(`forecast_ledger.json failed the contract:\n${issues.join('\n')}`);
    }
    expect(ledger.rows.length).toBeGreaterThan(0);
  });

  it('has one row per game per kind', () => {
    const keys = ledger.rows.map((r) => `${r.game_id}|${r.kind}`);
    expect(new Set(keys).size).toBe(keys.length);
  });

  it('is for one season, and every game id names its own teams and season', () => {
    for (const r of ledger.rows) {
      expect(r.game_id.startsWith(`${ledger.season}_`)).toBe(true);
      expect(r.game_id.endsWith(`_${r.away_team}_${r.home_team}`)).toBe(true);
      expect(r.home_team).not.toBe(r.away_team);
    }
  });

  it('only calls a forecast genuine if it was written before kickoff', () => {
    for (const r of ledger.rows.filter((x) => x.kind === 'genuine')) {
      expect(
        Date.parse(r.forecast_generated_at) < Date.parse(r.game_start),
        `${r.game_id} genuine forecast at ${r.forecast_generated_at} is not before ${r.game_start}`,
      ).toBe(true);
    }
  });

  it('has no forecast written after the file itself', () => {
    const generated = Date.parse(ledger.generated_at);
    for (const r of ledger.rows) expect(Date.parse(r.forecast_generated_at) <= generated).toBe(true);
  });

  it('has no result for a game that has not started', () => {
    const generated = Date.parse(ledger.generated_at);
    for (const r of ledger.rows) {
      if (Date.parse(r.game_start) > generated) expect(r.home_won).toBeNull();
    }
  });

  it('agrees with the genuine pre-game record in model_diagnostics.json', () => {
    const diag = loadRaw(DATASET_FILES.getDiagnosticsData) as {
      genuine_pregame?: { n_games: number; brier: number; accuracy: number };
    };
    const g = diag.genuine_pregame;
    expect(g, 'model_diagnostics.json has no genuine_pregame block').toBeDefined();
    // Refresh state only: model_diagnostics.json already grades a freshly refreshed game
    // and the ledger does not yet, so grade that ledger row from the published score.
    const excused = excusedGameIds();
    const finals = new Map(
      (loadRaw(DATASET_FILES.getMatchupsData) as {
        matchups: { game_id: string; home_score: number | null; away_score: number | null }[];
      }).matchups.map((m) => [m.game_id, m]),
    );
    // The record covers the regular season only; the ledger also keeps playoff games.
    const graded = genuineRecordRows(
      ledger.rows.map((r) => {
        if (r.home_won !== null || !excused.has(r.game_id)) return r;
        const m = finals.get(r.game_id);
        if (m?.home_score == null || m.away_score == null || m.home_score === m.away_score) return r;
        return { ...r, home_won: m.home_score > m.away_score };
      }),
    );
    expect(graded.length).toBe(g!.n_games);
    if (graded.length === 0) return;
    expect(Math.abs(brier(graded, (r) => r.home_win_probability) - g!.brier)).toBeLessThan(5e-4);
    const right = graded.filter((r) => (r.home_win_probability >= 0.5) === r.home_won).length;
    expect(Math.abs((100 * right) / graded.length - g!.accuracy)).toBeLessThan(0.051);
  });

  it('scores the coin-flip baseline at exactly 0.25', () => {
    const graded = ledger.rows.filter((r) => r.home_won !== null);
    if (graded.length === 0) return;
    expect(brier(graded, (r) => r.baseline_coin_flip)).toBeCloseTo(0.25, 10);
  });

  it('is registered in data_manifest.json', () => {
    const m = loadRaw(DATA_MANIFEST_FILE) as {
      datasets: Record<string, { builder: string; static: boolean; generated_at: string }>;
    };
    const entry = m.datasets[FORECAST_LEDGER_FILE];
    expect(entry, 'forecast_ledger.json missing from data_manifest.json').toBeDefined();
    expect(entry.builder).toBe('export_forecast_ledger.R');
    expect(entry.static).toBe(false);
    expect(entry.generated_at).toBe(ledger.generated_at);
  });

  it('uses no betting vocabulary in any key or string', () => {
    const BANNED = new Set([
      'bet', 'bets', 'betting', 'wager', 'wagers', 'stake', 'stakes', 'moneyline', 'parlay',
      'sportsbook', 'bookmaker', 'vig', 'vigorish', 'spread', 'gambling', 'odds', 'juice',
    ]);
    const BANNED_PHRASES = ['over_under', 'implied_probability', 'market_odds', 'american_odds'];
    const hits: string[] = [];
    const check = (text: string, where: string) => {
      const lower = text.toLowerCase();
      for (const p of BANNED_PHRASES) if (lower.includes(p)) hits.push(`${where}: ${p}`);
      for (const tok of lower.split(/[^a-z]+/)) if (BANNED.has(tok)) hits.push(`${where}: ${tok}`);
    };
    const walk = (v: unknown, where: string) => {
      if (typeof v === 'string') check(v, where);
      else if (Array.isArray(v)) v.forEach((x, i) => walk(x, `${where}[${i}]`));
      else if (v && typeof v === 'object') {
        for (const [k, x] of Object.entries(v)) {
          check(k, `${where}.${k} (key)`);
          walk(x, `${where}.${k}`);
        }
      }
    };
    walk(raw, '$');
    expect(hits).toEqual([]);
  });
});
