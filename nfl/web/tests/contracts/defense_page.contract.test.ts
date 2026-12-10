/**
 * Defense page contract (front-office#292).
 *
 * The page writes no file of its own: it composes four published files. This checks, with zod,
 * exactly the fields the page reads from each (the full shapes have their own contract tests),
 * that the composed view model copies them unchanged, and that none of it carries a banned term.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { z } from 'zod';
import { buildDefensePageData } from '../../lib/defense/view';
import type { PlayerLeadersPayload } from '../../lib/playerLeadersTypes';
import type { CoverageIndex } from '../../lib/coverageDefenders';
import type { DeterrencePayload } from '../../lib/defenceDeterrence';
import type { TeamEpaProfile } from '../../lib/types';

const DATA = path.join(process.cwd(), 'public', 'data');
const raw = (file: string) => fs.readFileSync(path.join(DATA, file), 'utf-8');
const FILES = {
  leaders: 'player_leaders.json',
  coverage: 'coverage/coverage_index.json',
  deterrence: 'defence/defence_deterrence.json',
  epa: 'team_epa_profiles.json',
} as const;

const iso = z.string().datetime();
const num = z.number().finite();
const tier = z.enum(['ranked', 'early_read', 'hidden']);

const leaderCard = z
  .object({
    key: z.string().min(1),
    label: z.string().min(1),
    group: z.string(),
    through_date: z.string().nullable(),
    leaders: z.array(z.object({ player_id: z.string().min(1), player: z.string().min(1), team: z.string().min(2), value: num })),
  })
  .passthrough();
const leadersFile = z.object({ generated_at: iso, season: z.string().regex(/^\d{4}$/), cards: z.array(leaderCard) }).passthrough();

const coverageFile = z
  .object({
    generated_at: iso,
    season: z.number().int(),
    through_week: z.number().int().min(1),
    limits: z.array(z.string().min(1)).min(1),
    tier_counts: z.record(z.object({ ranked: z.number().int().nonnegative(), early_read: z.number().int().nonnegative(), hidden: z.number().int().nonnegative() })),
    players: z
      .array(
        z.object({
          player_id: z.string().min(1),
          player_name: z.string().min(1),
          team: z.string().min(2),
          position: z.enum(['CB', 'S']),
          games: z.number().int().nonnegative(),
          pass_snaps_estimated: z.number().int().nonnegative(),
          targets: z.number().int().nonnegative(),
          tiers: z.object({ targets_per_100_pass_snaps: tier, completion_rate: tier, yards_per_target: tier }),
        }),
      )
      .min(1),
  })
  .passthrough();

const teamRow = z
  .object({
    generated_at: iso,
    team: z.string().min(2),
    team_name: z.string().min(1),
    conference: z.enum(['AFC', 'NFC']),
    division: z.string().min(1),
    games_in_sample: z.number().int().min(1),
    def_epa_per_play: num,
    def_success_rate: num.min(0).max(100),
    def_early_down_epa: num.nullable(),
    def_money_down_epa: num.nullable(),
    def_redzone_success: num.min(0).max(100).nullable(),
    def_explosive_rate: num.min(0).max(100).nullable(),
  })
  .passthrough();

const deterrenceFile = z
  .object({ generated_at: iso, season: z.number().int(), through_week: z.number().int(), teams: z.array(z.object({ team: z.string(), team_name: z.string() }).passthrough()).length(32) })
  .passthrough();

const leaders = JSON.parse(raw(FILES.leaders)) as PlayerLeadersPayload;
const coverage = JSON.parse(raw(FILES.coverage)) as CoverageIndex;
const deterrence = JSON.parse(raw(FILES.deterrence)) as DeterrencePayload;
const epa = JSON.parse(raw(FILES.epa)) as TeamEpaProfile[];

describe('Defense page source files', () => {
  it('player_leaders.json has the defense cards the page shows', () => {
    leadersFile.parse(leaders);
    const cards = leaders.cards.filter((c) => c.group === 'defense');
    expect(cards.length).toBeGreaterThan(0);
  });

  it('coverage/coverage_index.json has the list fields the page reads, and its tier counts match the players', () => {
    coverageFile.parse(coverage);
    for (const stat of ['targets_per_100_pass_snaps', 'completion_rate', 'yards_per_target'] as const) {
      const c = coverage.tier_counts[stat];
      expect(c.ranked + c.early_read + c.hidden).toBe(coverage.players.length);
      expect(c.ranked).toBe(coverage.players.filter((p) => p.tiers[stat] === 'ranked').length);
    }
    expect(new Set(coverage.players.map((p) => p.player_id)).size).toBe(coverage.players.length);
  });

  it('team_epa_profiles.json has all 32 defenses with their defensive fields', () => {
    z.array(teamRow).length(32).parse(epa);
    expect(new Set(epa.map((t) => t.team)).size).toBe(32);
  });

  it('defence/defence_deterrence.json covers all 32 defenses', () => {
    deterrenceFile.parse(deterrence);
  });
});

describe('Defense page view model', () => {
  const data = buildDefensePageData(leaders, coverage, deterrence, epa);

  it('copies every figure unchanged', () => {
    expect(data.leaders?.cards).toEqual(leaders.cards.filter((c) => c.group === 'defense'));
    expect(data.coverage?.players).toEqual(coverage.players);
    for (const row of data.teams) {
      const src = epa.find((t) => t.team === row.team)!;
      for (const k of ['def_epa_per_play', 'def_success_rate', 'def_early_down_epa', 'def_money_down_epa', 'def_redzone_success', 'def_explosive_rate', 'games_in_sample'] as const) {
        expect(row[k]).toBe(src[k]);
      }
    }
    expect(data.deterrence?.teams).toEqual(deterrence.teams);
  });

  it('stamps the page with the latest generated_at of its four files', () => {
    const stamps = [leaders.generated_at, coverage.generated_at, deterrence.generated_at, ...epa.map((t) => t.generated_at)].sort(
      (a, b) => Date.parse(a) - Date.parse(b),
    );
    expect(data.generated_at).toBe(stamps[stamps.length - 1]);
  });

  it('carries no banned terms', () => {
    const text = JSON.stringify(data);
    expect(text).not.toMatch(/\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambling)\b|over\/under/i);
  });
});
