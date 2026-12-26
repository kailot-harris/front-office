/**
 * Team defensive shot chart (front-office#337 DS-1, team level) on the committed
 * files in public/data/team_shot_defence/:
 *   - strict schema for index.json and every <team>.json, one file per NBA team;
 *   - every tier follows RS-1's team minimums in leader_methodology.json
 *     (ranked >= 0.7 minimum, early read >= 0.5 minimum, else hidden);
 *   - rim and paint shares and rim accuracy are held (NBA_analytics#626): hidden with a reason;
 *   - hidden numbers are not published; percentiles only for ranked numbers;
 *   - shares and accuracy are consistent with the counts and the league;
 *   - no betting vocabulary and no causal claims.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, NBA_TEAMS } from '../helpers/datasets';
import type { TeamShotDefenceFile, TeamShotDefenceIndex, TsdTier } from '@/lib/teamShotDefenceTypes';

const DIR = path.join(DATA_DIR, 'team_shot_defence');
const read = <T>(f: string): T => JSON.parse(fs.readFileSync(path.join(DIR, f), 'utf8')) as T;
const INDEX = read<TeamShotDefenceIndex>('index.json');
const FILES = fs.readdirSync(DIR).filter((f) => /^[a-z]{3}\.json$/.test(f)).sort();
const TEAMS = FILES.map((f) => read<TeamShotDefenceFile>(f));
const METH = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'leader_methodology.json'), 'utf8')) as {
  defensive: { recommended_minimums: { key: string; early_read: { recommended_minimum: number | null }; ranked: { recommended_minimum: number | null } }[] };
};
const RS1 = new Map(METH.defensive.recommended_minimums.map((r) => [r.key, r]));

const num = z.number().finite();
const tier = z.enum(['ranked', 'early_read', 'hidden']);
const measure = z
  .object({
    key: z.string().regex(/^(det|con)_team_(rim|paint|mid_range|corner_3|above_break_3)$/),
    tier,
    value: num.nullable(),
    raw: num.nullable(),
    team_rate: num.min(0).max(1).nullable(),
    league_rate: num.min(0).max(1),
    interval_lo: num.nullable(),
    interval_hi: num.nullable(),
    se: num.nonnegative().nullable(),
    percentile: num.min(0).max(100).nullable(),
    z_league: num.nullable(),
    attempts: z.number().int().nonnegative(),
    minimums: z.object({ early_read: num.nullable(), ranked: num.nullable() }).strict(),
    agreement: z.object({ n: num, r: num }).strict().nullable(),
    hold: z.literal('arena_recording').nullable(),
  })
  .strict();
const teamSchema = z
  .object({
    schema_version: z.literal('1.0'),
    sport: z.literal('nba'),
    issue: z.literal('front-office#337'),
    level: z.literal('team'),
    team: z.enum(NBA_TEAMS),
    season: z.string().regex(/^\d{4}-\d{2}$/),
    through_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    generated_at: z.string().regex(/Z$/),
    games: z.number().int().positive(),
    opponent_shots: z.number().int().positive(),
    sample_unit: z.literal('opponent shots faced'),
    label: z.literal('against this defense'),
    zones: z
      .array(
        z
          .object({
            zone: z.enum(['rim', 'paint', 'mid_range', 'corner_3', 'above_break_3']),
            label: z.string(),
            opponent_attempts: z.number().int().nonnegative(),
            opponent_made: z.number().int().nonnegative(),
            share: measure,
            contest: measure,
          })
          .strict(),
      )
      .length(5),
    three_point_combined: z
      .object({
        key: z.literal('det_team_three_combined'),
        tier,
        tier_rule: z.string(),
        value: num.nullable(),
        interval_lo: num.nullable(),
        interval_hi: num.nullable(),
        league_rate: num,
        attempts: z.number().int().nonnegative(),
      })
      .strict(),
    caveats: z.array(z.string()).min(1),
  })
  .strict();

function expectedTier(n: number, mins: { early_read: { recommended_minimum: number | null }; ranked: { recommended_minimum: number | null } }): TsdTier {
  if (mins.ranked.recommended_minimum !== null && n >= mins.ranked.recommended_minimum) return 'ranked';
  if (mins.early_read.recommended_minimum !== null && n >= mins.early_read.recommended_minimum) return 'early_read';
  return 'hidden';
}

describe('team shot defence files', () => {
  it('has one file per NBA team and an index listing them', () => {
    expect(FILES.length).toBe(30);
    expect(new Set(TEAMS.map((t) => t.team))).toEqual(new Set(NBA_TEAMS));
    expect(INDEX.teams.map((t) => t.file).sort()).toEqual(FILES);
    expect(INDEX.scatter.length).toBe(30);
  });

  it('every team file matches the strict schema', () => {
    for (const t of TEAMS) {
      const r = teamSchema.safeParse(t);
      expect(r.success, `${t.team}: ${r.success ? '' : JSON.stringify(r.error.issues.slice(0, 3))}`).toBe(true);
    }
  });

  it('tiers follow RS-1 team minimums; hidden values are unpublished; percentiles only when ranked', () => {
    const bad: string[] = [];
    for (const t of TEAMS) {
      for (const zn of t.zones) {
        for (const kind of ['share', 'contest'] as const) {
          const m = zn[kind];
          const rs1 = RS1.get(m.key);
          if (!rs1) { bad.push(`${t.team} ${m.key}: no RS-1 entry`); continue; }
          const held = INDEX.holds.some((h) => h.zone === zn.zone && h.measure === kind);
          if ((m.hold !== null) !== held) bad.push(`${t.team} ${m.key}: hold ${m.hold}, index says ${held}`);
          if (m.tier !== (held ? 'hidden' : expectedTier(t.opponent_shots, rs1))) bad.push(`${t.team} ${m.key}: ${m.tier}`);
          if (m.minimums.ranked !== rs1.ranked.recommended_minimum || m.minimums.early_read !== rs1.early_read.recommended_minimum) {
            bad.push(`${t.team} ${m.key}: minimums differ from RS-1`);
          }
          if (m.tier === 'hidden' && (m.value !== null || m.raw !== null || m.interval_lo !== null || m.interval_hi !== null || m.team_rate !== null)) bad.push(`${t.team} ${m.key}: hidden value published`);
          if (m.tier !== 'hidden' && (m.value === null || m.interval_lo === null || m.interval_hi === null)) bad.push(`${t.team} ${m.key}: shown value missing`);
          if (m.tier !== 'ranked' && (m.percentile !== null || m.z_league !== null)) bad.push(`${t.team} ${m.key}: percentile on unranked`);
          if (m.value !== null && (m.interval_lo! > m.value + 1e-9 || m.interval_hi! < m.value - 1e-9)) bad.push(`${t.team} ${m.key}: interval`);
        }
      }
    }
    expect(bad).toEqual([]);
  });

  it('holds rim and paint shares and rim accuracy, and the scatter and rim test carry no rim number', () => {
    expect(INDEX.holds.map((h) => `${h.measure}:${h.zone}`).sort()).toEqual(['contest:rim', 'share:paint', 'share:rim']);
    expect(INDEX.scatter.every((r) => r.rim.value === null && r.rim.tier === 'hidden')).toBe(true);
    expect(INDEX.hypothesis_test.idea_rim_pushes_out).toMatchObject({ n: 0, r: null });
    expect(INDEX.hypothesis_test.teams_in_test).toEqual([]);
  });

  it('counts add up: zone attempts sum to shots faced, league totals to all shots', () => {
    for (const t of TEAMS) {
      expect(t.zones.reduce((s, z) => s + z.opponent_attempts, 0)).toBe(t.opponent_shots);
      for (const z of t.zones) expect(z.opponent_made).toBeLessThanOrEqual(z.opponent_attempts);
    }
    expect(TEAMS.reduce((s, t) => s + t.opponent_shots, 0)).toBe(INDEX.total_opponent_shots);
    const shares = Object.values(INDEX.league).reduce((s, l) => s + l.share, 0);
    expect(Math.abs(shares - 1)).toBeLessThan(1e-3);
  });

  it('index tier counts match the team files', () => {
    for (const z of INDEX.zones) {
      for (const kind of ['share', 'contest'] as const) {
        const counts = INDEX.tier_counts[z.zone][kind]!;
        for (const tr of ['ranked', 'early_read', 'hidden'] as const) {
          expect(counts[tr], `${z.zone} ${kind} ${tr}`).toBe(TEAMS.filter((t) => t.zones.find((q) => q.zone === z.zone)![kind].tier === tr).length);
        }
      }
    }
  });

  it('uses no betting vocabulary and makes no causal claim', () => {
    const text = [JSON.stringify(INDEX), ...TEAMS.map((t) => JSON.stringify(t))].join(' ');
    expect(text).not.toMatch(/\b(bet|bets|betting|wager|stakes?|moneyline|parlay|spreads?|sportsbook|bookmaker|vig|gambling|over\/under|implied_probability|market_odds)\b/i);
    expect(text).not.toMatch(/\b(caused|causes|forced|forces|because of this defense)\b/i);
  });
});
