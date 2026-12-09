/**
 * Coverage defenders contract (front-office#341, NF-3).
 *
 * public/data/coverage/<gsis_id>.json and coverage/coverage_index.json are written by
 * build_coverage_defenders.R (Stage 14.4g). Checks: one file per index player, corners and
 * safeties only, the three figures with the norm of the player's position, tiers consistent
 * with the published minimums (owner rule: ranked at the 0.7 minimum, early read at the 0.5
 * minimum, withheld below), minimums equal to the first curve point reaching each bar, curve
 * points only with >= 30 players, percentile / z only on ranked figures, minimums marked
 * proposed, the charting-judgement limit, and no betting words.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { z } from 'zod';
import { COVERAGE_STATS, type CoverageFile, type CoverageIndex } from '../../lib/coverageDefenders';

const DIR = path.join(process.cwd(), 'public', 'data', 'coverage');
const rawIndex = fs.readFileSync(path.join(DIR, 'coverage_index.json'), 'utf-8');
const index = JSON.parse(rawIndex) as CoverageIndex;
const fileIds = fs
  .readdirSync(DIR)
  .filter((f) => /^\d{2}-\d+\.json$/.test(f))
  .map((f) => f.replace(/\.json$/, ''));
const read = (id: string): { raw: string; data: CoverageFile } => {
  const raw = fs.readFileSync(path.join(DIR, `${id}.json`), 'utf-8');
  return { raw, data: JSON.parse(raw) as CoverageFile };
};

const num = z.number().finite();
const figure = z
  .object({
    tier: z.enum(['ranked', 'early_read', 'hidden']),
    sample: z.number().int().nonnegative(),
    unit: z.enum(['estimated pass snaps', 'targets']),
    value: num.nullable(),
    norm: num.nullable(),
    difference: num.nullable(),
    min_early_read: z.number().int().positive().nullable(),
    min_ranked: z.number().int().positive().nullable(),
    percentile: z.number().min(0).max(100).nullable(),
    z: num.nullable(),
    rank: z.number().int().min(1).nullable(),
    ranked_players: z.number().int().nullable(),
  })
  .strict();
const norm = z
  .object({
    group: z.enum(['CB', 'S']),
    players: z.number().int().positive(),
    targets_per_100_pass_snaps: num,
    completion_rate: num,
    yards_per_target: num,
  })
  .strict();
const playerFile = z
  .object({
    schema_version: z.literal('1.0'),
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season: z.number().int(),
    through_week: z.number().int().positive(),
    issue: z.literal('front-office#341'),
    player_id: z.string().regex(/^\d{2}-\d+$/),
    pfr_player_id: z.string().min(1),
    player_name: z.string().min(1),
    team: z.string().min(2),
    position: z.enum(['CB', 'S']),
    games: z.number().int().positive(),
    defense_snaps: z.number().int().positive(),
    pass_snaps_estimated: z.number().int().nonnegative(),
    targets: z.number().int().nonnegative(),
    figures: z
      .object({ targets_per_100_pass_snaps: figure, completion_rate: figure, yards_per_target: figure })
      .strict(),
    norm,
    limits: z.array(z.string().min(1)).min(1),
  })
  .strict();

const minimumOf = (stat: string) => index.minimums.find((m) => m.stat === stat)!;
const tierFor = (sample: number, early: number | null, ranked: number | null) =>
  ranked !== null && sample >= ranked ? 'ranked' : early !== null && sample >= early ? 'early_read' : 'hidden';

describe('coverage/coverage_index.json', () => {
  it('lists corners and safeties of one season, with one file each', () => {
    expect(index.issue).toBe('front-office#341');
    expect(index.players.length).toBeGreaterThan(0);
    expect(index.players.every((p) => p.position === 'CB' || p.position === 'S')).toBe(true);
    expect(new Set(fileIds)).toEqual(new Set(index.players.map((p) => p.player_id)));
  });

  it('publishes one proposed minimum per figure, from its own curve', () => {
    expect(index.minimums_status).toMatch(/^proposed/);
    expect(index.minimums.map((m) => m.stat).sort()).toEqual([...COVERAGE_STATS].sort());
    for (const m of index.minimums) {
      expect(m.status).toBe('proposed');
      expect(m.curve.length).toBeGreaterThan(0);
      const first = (bar: number) => m.curve.find((p) => p.r_sb !== null && p.r_sb >= bar)?.sample ?? null;
      expect(m.min_early_read).toBe(first(index.method.tier_rule.early_read_at));
      expect(m.min_ranked).toBe(first(index.method.tier_rule.ranked_at));
      for (const p of m.curve) if (p.r !== null) expect(p.players).toBeGreaterThanOrEqual(30);
    }
    expect(index.method.tier_rule.ranked_at).toBe(0.7);
    expect(index.method.tier_rule.early_read_at).toBe(0.5);
  });

  it('has a norm for corners and for safeties', () => {
    expect(index.norms.map((n) => n.group).sort()).toEqual(['CB', 'S']);
    for (const n of index.norms) norm.parse(n);
  });

  it('states that coverage assignment is one charting service judgement', () => {
    expect(index.limits.some((l) => /charting judgement, one service/.test(l))).toBe(true);
  });
});

describe.each(fileIds)('coverage/%s.json', (id) => {
  const { raw, data } = read(id);

  it('matches the schema', () => {
    playerFile.parse(data);
  });

  it('carries the norm of his own position on every figure', () => {
    const n = index.norms.find((x) => x.group === data.position)!;
    expect(data.norm.group).toBe(data.position);
    for (const s of COVERAGE_STATS) expect(data.figures[s].norm).toBe(n[s]);
  });

  it('applies the tier rule and withholds below the minimum', () => {
    for (const s of COVERAGE_STATS) {
      const f = data.figures[s];
      const m = minimumOf(s);
      expect(f.min_early_read).toBe(m.min_early_read);
      expect(f.min_ranked).toBe(m.min_ranked);
      const want = tierFor(f.sample, m.min_early_read, m.min_ranked);
      expect(f.tier === want || (f.tier === 'hidden' && f.value === null)).toBe(true);
      if (f.tier === 'hidden') expect([f.value, f.difference, f.percentile, f.z, f.rank]).toEqual([null, null, null, null, null]);
      if (f.tier !== 'ranked') expect([f.percentile, f.z, f.rank]).toEqual([null, null, null]);
      if (f.tier !== 'hidden') expect(f.value).not.toBeNull();
    }
  });

  it('has no betting words', () => {
    expect(raw).not.toMatch(/\b(bets?|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spread|gambling)\b|over\/under/i);
  });
});
