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
const groupCell = z.object(cellBase).strict();
const pooled = z.object({ plays: z.number().int().nonnegative(), success_rate: figure, epa_per_play: figure }).strict();
const team = z
  .object({
    team: z.string().min(2),
    team_name: z.string().min(1),
    games: z.number().int().positive(),
    pass_plays: z.number().int().positive(),
    run_plays: z.number().int().positive(),
    pass_grid: z.array(passCell).length(6),
    run_lanes: z.array(runLane).length(7),
    views: z
      .object({
        pass_direction: z.array(groupCell).length(3),
        pass_depth: z.array(groupCell).length(2),
        run_direction: z.array(groupCell).length(3),
        run_inside_outside: z.array(groupCell).length(2),
      })
      .strict(),
    pooled_contest: z.object({ pass: pooled, run: pooled }).strict(),
  })
  .strict();
const COARSE = ['pass_direction', 'pass_depth', 'run_direction', 'run_inside_outside'] as const;

/** Shared tier checks for one published figure against its reliability measure. */
function checkFigure(label: string, f: z.infer<typeof figure>, m: DeterrencePayload['reliability']['measures'][number] | undefined) {
  expect(m, `${label}: reliability measure`).toBeDefined();
  const agree = m!.full_season.r_sb ?? -Infinity;
  if (f.tier === 'hidden') {
    expect(f.value).toBeNull();
  } else {
    expect(f.value, label).not.toBeNull();
    expect(f.lo).not.toBeNull();
    expect(f.hi).not.toBeNull();
    expect(f.lo as number).toBeLessThanOrEqual(f.hi as number);
  }
  if (f.tier === 'ranked') {
    expect(agree).toBeGreaterThanOrEqual(0.7);
    expect(f.sample).toBeGreaterThanOrEqual(m!.min_sample_ranked as number);
    expect(f.percentile).not.toBeNull();
  } else {
    expect(f.percentile).toBeNull();
    expect(f.z).toBeNull();
    expect(f.rank).toBeNull();
  }
  if (f.tier === 'early_read') {
    expect(agree).toBeGreaterThanOrEqual(0.5);
    expect(f.sample).toBeGreaterThanOrEqual(m!.min_sample_early_read as number);
  }
}

describe('defence_deterrence.json', () => {
  it('has the expected shape, a UTC generated_at and 32 defenses', () => {
    expect(data.generated_at).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
    expect(data.teams).toHaveLength(32);
    expect(new Set(data.teams.map((t) => t.team)).size).toBe(32);
    for (const t of data.teams) team.parse(t);
  });

  it('every defense has the 6 cells and 7 lanes in the published order', () => {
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
    // 39 grid and lane figures (#339) + 4 pooled contest + 30 in the coarser groupings (#358).
    expect(rel.size).toBe(73);
    expect([...rel.values()].filter((m) => (m.view === 'pass_grid' || m.view === 'run_lanes') && m.category !== 'all')).toHaveLength(39);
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

  it('applies the same tier rule to the coarser groupings and the pooled contest (#358)', () => {
    const rel = new Map(data.reliability.measures.map((m) => [m.measure_id, m]));
    for (const t of data.teams) {
      for (const v of COARSE) {
        for (const c of t.views![v]) {
          for (const stat of ['deterrence', 'success_rate', 'epa_per_play'] as const) {
            checkFigure(`${t.team} ${v}.${c.id}.${stat}`, c[stat], rel.get(`${v}.${c.id}.${stat}`));
          }
        }
      }
      for (const fam of ['pass', 'run'] as const) {
        for (const stat of ['success_rate', 'epa_per_play'] as const) {
          checkFigure(`${t.team} ${fam} pooled ${stat}`, t.pooled_contest![fam][stat], rel.get(`${fam}.all.${stat}`));
        }
        expect(t.pooled_contest![fam].plays).toBe(fam === 'pass' ? t.pass_plays : t.run_plays);
      }
    }
  });

  it('reports every grouping, a valid default per family and the pooling finding (#358)', () => {
    expect(data.views.map((v) => v.id)).toEqual(['pass_grid', 'pass_direction', 'pass_depth', 'run_lanes', 'run_direction', 'run_inside_outside']);
    for (const v of data.views) {
      expect(v.figures).toBe(32 * v.categories.length * 3);
      expect(v.ranked + v.early_read + v.hidden).toBe(v.figures);
      expect(v.shown_share).toBeCloseTo((v.ranked + v.early_read) / v.figures, 3);
    }
    for (const fam of ['pass', 'run'] as const) {
      const d = data.default_view[fam];
      const rows = data.views.filter((v) => v.family === fam);
      expect(rows.map((v) => v.id)).toContain(d.view);
      const majority = rows.filter((v) => v.shown_share > 0.5);
      expect(d.majority_shown).toBe(majority.length > 0);
      if (majority.length) {
        // The finest grouping (most categories) among those where most figures are shown.
        const finest = Math.max(...majority.map((v) => v.categories.length));
        expect(rows.find((v) => v.id === d.view)!.categories.length).toBe(finest);
      } else {
        expect(d.shown_share).toBe(Math.max(...rows.map((v) => v.shown_share)));
      }
    }
    expect(data.pooling).toHaveLength(4);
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
