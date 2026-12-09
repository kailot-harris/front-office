/**
 * Defence deterrence and contest contract (front-office#339, NF-1).
 *
 * public/data/defence/defence_deterrence.json is written by build_defence_deterrence.R
 * (Stage 14.4e). Checks: 32 defences, 6 pass cells and 7 run lanes each, an interval for
 * every shown figure, tiers consistent with the published reliability (owner rule: ranked at
 * 0.7 with the derived minimum, early read at 0.5, hidden below), percentile / z only on
 * ranked figures, no player or defender fields and no betting words.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { z } from 'zod';
import type { DeterrencePayload } from '../../lib/defenceDeterrence';
import { PASS_CELL_ORDER, RUN_LANE_ORDER } from '../../lib/defenceDeterrence';

const FILE = path.join(process.cwd(), 'public', 'data', 'defence', 'defence_deterrence.json');
const raw = fs.readFileSync(FILE, 'utf-8');
const data = JSON.parse(raw) as DeterrencePayload;

const num = z.number().finite();
const figure = z
  .object({
    tier: z.enum(['ranked', 'early_read', 'hidden']),
    sample: z.number().int().nonnegative(),
    value: num.nullable(),
    observed: num.nullable(),
    expected: num.nullable(),
    lo: num.nullable(),
    hi: num.nullable(),
    percentile: z.number().min(0).max(100).nullable(),
    z: num.nullable(),
    rank: z.number().int().min(1).nullable(),
    ranked_teams: z.number().int().nullable(),
  })
  .strict();
const cellBase = {
  id: z.string(),
  plays: z.number().int().nonnegative(),
  deterrence: figure,
  success_rate: figure,
  epa_per_play: figure,
};
const passCell = z
  .object({ ...cellBase, depth: z.enum(['short', 'deep']), direction: z.enum(['left', 'middle', 'right']), mean_air_yards: num.nullable() })
  .strict();
const runLane = z.object(cellBase).strict();
const team = z
  .object({
    team: z.string().min(2),
    team_name: z.string().min(1),
    games: z.number().int().positive(),
    pass_plays: z.number().int().positive(),
    run_plays: z.number().int().positive(),
    pass_grid: z.array(passCell).length(6),
    run_lanes: z.array(runLane).length(7),
  })
  .strict();

describe('defence_deterrence.json', () => {
  it('has the expected shape, a UTC generated_at and 32 defences', () => {
    expect(data.generated_at).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
    expect(data.teams).toHaveLength(32);
    expect(new Set(data.teams.map((t) => t.team)).size).toBe(32);
    for (const t of data.teams) team.parse(t);
  });

  it('every defence has the 6 cells and 7 lanes in the published order', () => {
    for (const t of data.teams) {
      expect(new Set(t.pass_grid.map((c) => c.id))).toEqual(new Set(PASS_CELL_ORDER));
      expect(t.run_lanes.map((c) => c.id).sort()).toEqual([...RUN_LANE_ORDER].sort());
      expect(t.pass_grid.reduce((s, c) => s + c.plays, 0)).toBe(t.pass_plays);
      expect(t.run_lanes.reduce((s, c) => s + c.plays, 0)).toBe(t.run_plays);
    }
  });

  it('applies the owner tier rule using the published reliability', () => {
    expect(data.method.tier_rule.ranked_at).toBe(0.7);
    expect(data.method.tier_rule.early_read_at).toBe(0.5);
    const rel = new Map(data.reliability.measures.map((m) => [m.measure_id, m]));
    expect(rel.size).toBe(39);
    for (const t of data.teams) {
      for (const [family, cells] of [['pass', t.pass_grid], ['run', t.run_lanes]] as const) {
        for (const c of cells) {
          for (const stat of ['deterrence', 'success_rate', 'epa_per_play'] as const) {
            const f = c[stat];
            const m = rel.get(`${family}.${c.id}.${stat}`)!;
            const agree = m.full_season.r_sb ?? -Infinity;
            if (f.tier === 'hidden') {
              expect(f.value).toBeNull();
            } else {
              expect(f.value, `${t.team} ${c.id} ${stat}`).not.toBeNull();
              expect(f.lo).not.toBeNull();
              expect(f.hi).not.toBeNull();
              expect(f.lo as number).toBeLessThanOrEqual(f.hi as number);
            }
            if (f.tier === 'ranked') {
              expect(agree).toBeGreaterThanOrEqual(0.7);
              expect(f.sample).toBeGreaterThanOrEqual(m.min_sample_ranked as number);
              expect(f.percentile).not.toBeNull();
            } else {
              expect(f.percentile).toBeNull();
              expect(f.z).toBeNull();
              expect(f.rank).toBeNull();
            }
            if (f.tier === 'early_read') {
              expect(agree).toBeGreaterThanOrEqual(0.5);
              expect(f.sample).toBeGreaterThanOrEqual(m.min_sample_early_read as number);
            }
          }
        }
      }
    }
  });

  it('states its limits and holds no player or defender fields', () => {
    expect(data.limits.join(' ')).toMatch(/not field coordinates/);
    expect(data.limits.join(' ')).toMatch(/where defenders lined up/);
    expect(raw).not.toMatch(/"[a-z_]*(player|defender|gsis|passer|rusher)[a-z_]*":/i);
  });

  it('uses no betting words', () => {
    expect(raw).not.toMatch(
      /\b(bets?|betting|wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|gambling|spreads?|over\/under|over_under|implied_probability|market_odds)\b/i,
    );
  });
});
