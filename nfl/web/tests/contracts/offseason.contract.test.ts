/**
 * offseason.json contract (front-office#292), written by export_offseason.R (Stage 14.0g) and
 * read by /offseason. Money in $ millions; nothing estimated: cap space only once the cap is
 * announced, draft order only from final results, trades only after the Super Bowl.
 */
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { loadRaw } from '../helpers/datasets';

const ISO_UTC = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TEAM = z.string().regex(/^[A-Z]{2,3}$/);
const money = z.number().finite();
const fa = z
  .object({
    player: z.string().min(1),
    position: z.string().min(1),
    team: TEAM,
    apy: money.nonnegative(),
    value: money.nonnegative(),
    guaranteed: money.nonnegative(),
    year_signed: z.number().int(),
    years: z.number().int().positive(),
  })
  .strict()
  .refine((r) => r.guaranteed <= r.value + 1e-9, 'guaranteed above value');
const capTeam = z
  .object({
    team: TEAM,
    name: z.string().min(2),
    committed: money.nonnegative(),
    players_under_contract: z.number().int().nonnegative(),
    cap_space: money.nullable(),
    pending_fa_count: z.number().int().nonnegative(),
    pending_fa_apy: money.nonnegative(),
  })
  .strict();
const pick = z
  .object({
    pick: z.number().int().min(1).max(32),
    team: TEAM,
    name: z.string().min(2),
    group: z.enum(['non_playoff', 'wild_card_loser', 'divisional_loser', 'conference_loser', 'super_bowl_loser', 'super_bowl_winner']),
    record: z.string().regex(/^\d+-\d+(-\d+)?$/),
    win_pct: z.number().min(0).max(1),
    sos: z.number().min(0).max(1),
    tie_unresolved: z.boolean(),
  })
  .strict();
const item = z
  .object({
    from: TEAM,
    to: TEAM,
    kind: z.enum(['player', 'pick']),
    player: z.string().nullable(),
    pick_season: z.number().int().nullable(),
    pick_round: z.number().int().nullable(),
    pick_number: z.number().int().nullable(),
    conditional: z.boolean(),
  })
  .strict();
const Schema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nfl'),
    season: z.number().int(),
    next_season: z.number().int(),
    generated_at: z.string().regex(ISO_UTC),
    phase: z.enum(['regular_season', 'postseason', 'offseason']),
    sources: z
      .object({
        contracts: z.string(),
        contracts_fetched_at: z.string().regex(ISO_UTC).nullable(),
        trades: z.string(),
        trades_fetched_at: z.string().regex(ISO_UTC).nullable(),
        schedule: z.string(),
      })
      .strict(),
    free_agents: z
      .object({
        final_season: z.number().int(),
        total: z.number().int().nonnegative(),
        total_apy: money.nonnegative(),
        per_team_limit: z.number().int().positive(),
        league_top: z.array(fa),
        by_team: z.record(TEAM, z.array(fa)),
      })
      .strict(),
    cap: z.object({ season: z.number().int(), cap_ceiling: money.positive().nullable(), teams: z.array(capTeam) }).strict(),
    draft_order: z
      .object({ draft_year: z.number().int(), status: z.enum(['not_set', 'partial', 'complete']), picks: z.array(pick) })
      .strict(),
    trades: z
      .object({
        available: z.boolean(),
        window_start: z.string().regex(DATE).nullable(),
        latest_source_date: z.string().regex(DATE).nullable(),
        trades: z.array(
          z.object({ trade_id: z.number().int(), trade_date: z.string().regex(DATE), teams: z.array(TEAM).min(2), items: z.array(item).min(1) }).strict(),
        ),
      })
      .strict(),
  })
  .strict();

const raw = loadRaw('offseason.json');

describe('offseason.json contract', () => {
  it('matches the schema', () => {
    const r = Schema.safeParse(raw);
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5))).toBe(true);
  });

  const d = Schema.parse(raw);

  it('covers next season and all 32 teams', () => {
    expect(d.next_season).toBe(d.season + 1);
    expect(d.cap.season).toBe(d.next_season);
    expect(d.free_agents.final_season).toBe(d.season);
    expect(new Set(d.cap.teams.map((t) => t.team)).size).toBe(32);
    expect(Object.keys(d.free_agents.by_team)).toHaveLength(32);
  });

  it('keeps free-agent counts consistent across sections', () => {
    expect(d.cap.teams.reduce((s, t) => s + t.pending_fa_count, 0)).toBe(d.free_agents.total);
    for (const t of d.cap.teams) {
      const rows = d.free_agents.by_team[t.team];
      expect(rows.length).toBe(Math.min(t.pending_fa_count, d.free_agents.per_team_limit));
      expect(rows.every((r) => r.team === t.team)).toBe(true);
    }
    const apys = d.free_agents.league_top.map((r) => r.apy);
    expect([...apys].sort((a, b) => b - a)).toEqual(apys);
  });

  it('shows cap space only once the cap is announced', () => {
    if (d.cap.cap_ceiling == null) expect(d.cap.teams.every((t) => t.cap_space == null)).toBe(true);
    else for (const t of d.cap.teams) expect(t.cap_space).toBeCloseTo(d.cap.cap_ceiling - t.committed, 1);
  });

  it('has no draft order before the regular season ends, and picks numbered in order', () => {
    if (d.phase === 'regular_season') expect(d.draft_order.status).toBe('not_set');
    expect(d.draft_order.picks.map((p) => p.pick)).toEqual(d.draft_order.picks.map((_, i) => i + 1));
    expect(d.draft_order.status === 'complete').toBe(d.draft_order.picks.length === 32);
    expect(new Set(d.draft_order.picks.map((p) => p.team)).size).toBe(d.draft_order.picks.length);
  });

  it('lists trades only after the Super Bowl', () => {
    if (d.phase !== 'offseason') expect(d.trades.trades).toHaveLength(0);
    for (const t of d.trades.trades) expect(t.trade_date > (d.trades.window_start ?? '9999')).toBe(true);
  });

  it('uses no banned term', () => {
    expect(JSON.stringify(raw)).not.toMatch(/\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambling)\b|over\/under|implied_probability/i);
  });
});
