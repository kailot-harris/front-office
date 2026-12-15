/**
 * Rusher run direction contract (front-office#340, NF-2).
 *
 * public/data/rushing/<gsis_id>.json and rushing/rushing_index.json are written by
 * build_rusher_lanes.R (Stage 14.4f). Checks: one file per index rusher, seven lanes in order
 * with carries adding up, the league figure on every lane, tiers consistent with the published
 * minimums (owner rule: ranked at the 0.7 minimum, early read at the 0.5 minimum, withheld
 * below), percentile / z only on ranked figures, minimums marked proposed, the limit sentence,
 * and no betting words.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { z } from 'zod';
import { RUN_LANE_ORDER, RUSH_STATS, type RushIndex, type RusherFile } from '../../lib/rusherLanes';

const DIR = path.join(process.cwd(), 'public', 'data', 'rushing');
const rawIndex = fs.readFileSync(path.join(DIR, 'rushing_index.json'), 'utf-8');
const index = JSON.parse(rawIndex) as RushIndex;
const fileIds = fs
  .readdirSync(DIR)
  .filter((f) => /^\d{2}-\d+\.json$/.test(f))
  .map((f) => f.replace(/\.json$/, ''));
// Decimals each figure is published to (RL_DIGITS in build_rusher_lanes.R). The exporter rounds
// value, league and difference separately, each once, from the unrounded figures.
const PUBLISHED_DECIMALS = { yards_per_carry: 2, success_rate: 1, epa_per_carry: 3 } as const;
// difference = round(value_raw - league_raw). Against the published (already rounded) value and
// league that can be off by half a step from each of the three roundings: 1.5 steps at most.
const differenceTolerance = (decimals: number): number => 1.5 * 10 ** -decimals + 1e-9;
const read = (id: string): { raw: string; data: RusherFile } => {
  const raw = fs.readFileSync(path.join(DIR, `${id}.json`), 'utf-8');
  return { raw, data: JSON.parse(raw) as RusherFile };
};

const num = z.number().finite();
const figure = z
  .object({
    tier: z.enum(['ranked', 'early_read', 'hidden']),
    sample: z.number().int().nonnegative(),
    value: num.nullable(),
    league: num.nullable(),
    difference: num.nullable(),
    min_early_read: z.number().int().positive().nullable(),
    min_ranked: z.number().int().positive().nullable(),
    percentile: z.number().min(0).max(100).nullable(),
    z: num.nullable(),
    rank: z.number().int().min(1).nullable(),
    ranked_rushers: z.number().int().nullable(),
  })
  .strict();
const lane = z
  .object({
    id: z.enum(RUN_LANE_ORDER),
    carries: z.number().int().nonnegative(),
    share: num.nullable(),
    yards_per_carry: figure,
    success_rate: figure,
    epa_per_carry: figure,
  })
  .strict();
const leagueLane = z
  .object({ id: z.enum(RUN_LANE_ORDER), carries: z.number().int().positive(), share: num, yards_per_carry: num, success_rate: num, epa_per_carry: num })
  .strict();
const rusherFile = z
  .object({
    schema_version: z.literal('1.0'),
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season: z.number().int(),
    through_week: z.number().int().positive(),
    issue: z.literal('front-office#340'),
    player_id: z.string().regex(/^\d{2}-\d+$/),
    player_name: z.string().min(1),
    team: z.string().min(2),
    position: z.string().nullable().optional(),
    carries: z.number().int().positive(),
    laned_carries: z.number().int().nonnegative(),
    carries_without_lane: z.number().int().nonnegative(),
    overall: z.object({ carries: z.number().int().nonnegative(), yards_per_carry: figure, success_rate: figure, epa_per_carry: figure }).strict(),
    lanes: z.array(lane).length(7),
    league: z.object({ lanes: z.array(leagueLane).length(7), overall: z.object({ carries: z.number().int().positive(), yards_per_carry: num, success_rate: num, epa_per_carry: num }).strict() }).strict(),
    limits: z.array(z.string()).min(1),
  })
  .strict();

describe('rushing/rushing_index.json', () => {
  it('lists every rusher once, and each has a file (and no file is unlisted)', () => {
    const ids = index.rushers.map((r) => r.player_id);
    expect(ids.length).toBeGreaterThan(0);
    expect(new Set(ids).size).toBe(ids.length);
    expect([...fileIds].sort()).toEqual([...ids].sort());
  });

  it('publishes 24 proposed minimums (7 lanes + all lanes x 3 figures) from the split-half curves', () => {
    expect(index.minimums).toHaveLength(24);
    expect(index.minimums_status).toMatch(/proposed/);
    for (const m of index.minimums) {
      expect(m.status).toBe('proposed');
      if (m.min_carries_ranked !== null) expect(m.min_carries_early_read).not.toBeNull();
      if (m.min_carries_early_read !== null && m.min_carries_ranked !== null) expect(m.min_carries_ranked).toBeGreaterThanOrEqual(m.min_carries_early_read);
      expect(m.curve.length).toBeGreaterThan(0);
    }
    expect(index.method.tier_rule.ranked_at).toBe(0.7);
    expect(index.method.tier_rule.early_read_at).toBe(0.5);
  });

  it('states the limit and uses no betting words', () => {
    expect(index.limits.join(' ')).toMatch(/recorded in play-by-play, not field coordinates/);
    expect(rawIndex).not.toMatch(
      /\b(bets?|betting|wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|gambling|spreads?|over\/under|over_under|implied_probability|market_odds)\b/i,
    );
  });
});

describe('rushing/<id>.json', () => {
  const mins = new Map(index.minimums.map((m) => [m.measure_id, m]));

  it('every rusher file has the shape, seven lanes in order and carries that add up', () => {
    for (const id of fileIds) {
      const { data } = read(id);
      rusherFile.parse(data);
      expect(data.player_id).toBe(id);
      expect(data.lanes.map((l) => l.id)).toEqual([...RUN_LANE_ORDER]);
      expect(data.lanes.reduce((s, l) => s + l.carries, 0)).toBe(data.laned_carries);
      expect(data.laned_carries + data.carries_without_lane).toBe(data.carries);
      expect(data.overall.carries).toBe(data.laned_carries);
    }
  });

  it('every lane figure carries the league figure; tiers follow the published minimums', () => {
    for (const id of fileIds) {
      const { data } = read(id);
      const rows = [...data.lanes.map((l) => ({ cat: l.id, l })), { cat: 'overall', l: data.overall }];
      for (const { cat, l } of rows) {
        for (const s of RUSH_STATS) {
          const f = l[s];
          const m = mins.get(`${cat}.${s}`)!;
          expect(f.league, `${id} ${cat} ${s}`).not.toBeNull();
          expect(f.min_early_read).toBe(m.min_carries_early_read);
          expect(f.min_ranked).toBe(m.min_carries_ranked);
          if (f.tier === 'hidden') {
            expect(f.value).toBeNull();
            expect(f.difference).toBeNull();
          } else {
            expect(f.value).not.toBeNull();
            const gap = Math.abs((f.difference as number) - ((f.value as number) - (f.league as number)));
            expect(gap, `${id} ${cat} ${s} difference vs value - league`).toBeLessThanOrEqual(differenceTolerance(PUBLISHED_DECIMALS[s]));
          }
          if (f.tier === 'ranked') expect(f.sample).toBeGreaterThanOrEqual(m.min_carries_ranked as number);
          if (f.tier === 'early_read') expect(f.sample).toBeGreaterThanOrEqual(m.min_carries_early_read as number);
          if (f.tier !== 'ranked') {
            expect(f.percentile).toBeNull();
            expect(f.z).toBeNull();
          }
          if (f.tier === 'hidden' && m.min_carries_early_read !== null) expect(f.sample).toBeLessThan(m.min_carries_early_read);
        }
      }
    }
  });

  it('the difference bound passes one-decimal rounding noise and still catches a wrong league figure', () => {
    // 2026-12-15 case: value 56.2, league 44.4, difference 11.9 (raw 56.24 - 44.36 = 11.88).
    const tol = differenceTolerance(PUBLISHED_DECIMALS.success_rate);
    expect(Math.abs(11.9 - (56.2 - 44.4))).toBeLessThanOrEqual(tol);
    // A league figure that is 0.3 off (three display steps) must fail, as must a flipped sign.
    expect(Math.abs(11.9 - (56.2 - 44.7))).toBeGreaterThan(tol);
    expect(Math.abs(-11.9 - (56.2 - 44.4))).toBeGreaterThan(tol);
    // Same for yards per carry (two decimals): 0.05 off is far outside 0.015.
    expect(Math.abs(0.36 - (4.52 - 4.11))).toBeGreaterThan(differenceTolerance(2));
  });

  it('uses the index league figures and no betting words', () => {
    for (const id of fileIds.slice(0, 25)) {
      const { raw, data } = read(id);
      expect(data.league).toEqual(index.league);
      expect(raw).not.toMatch(/\b(bets?|betting|wagers?|moneyline|parlay|sportsbook|bookmaker|gambling|spreads?|over\/under)\b/i);
    }
  });
});
