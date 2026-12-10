/**
 * rotation_bullpen.json contract (front-office#290). Written by mlb_rotation_bullpen.R from MLB
 * Stats API box scores and play-by-play plus FanGraphs gmLI; read by /rotation-bullpen.
 *
 * - Strict shape (zod), one regular season, every club of the shared team list.
 * - Internal consistency: rest buckets never exceed starts, roles follow the published rules,
 *   entry counts never exceed appearances, lineups split cleanly by the opposing starter's hand.
 * - No forbidden terms (CLAUDE.md term policy) anywhere in the file.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, MLB_TEAMS, LEAGUE } from '../helpers/datasets';
import { FORBIDDEN_TERMS } from '../helpers/forbiddenTerms';

const YMD = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);
const int = z.number().int().nonnegative();
const counts = <K extends string>(keys: readonly [K, ...K[]]) =>
  z.object(Object.fromEntries(keys.map((k) => [k, int])) as Record<K, typeof int>).strict();

const Reliever = z
  .object({
    pitcher_id: z.string().min(1),
    pitcher: z.string().min(1),
    role: z.enum(['closer', 'setup', 'middle']),
    appearances: int,
    saves: int,
    holds: int,
    blown_saves: int,
    games_finished: int,
    outs_per_appearance: z.number().nonnegative().nullable(),
    gm_li: z.number().nonnegative().nullable(),
    entry_inning: counts(['1-5', '6', '7', '8', '9+'] as const),
    entry_score: counts(['lead_4plus', 'lead_1_3', 'tied', 'trail_1_3', 'trail_4plus'] as const),
  })
  .strict();

const Player = z.object({ player_id: z.string().min(1), player: z.string().min(1), starts: int }).strict();
const PositionPlayer = Player.extend({ vs_rhp: int, vs_lhp: int }).strict();
const Slot = z.object({ slot: z.number().int().min(1).max(9), players: z.array(Player) }).strict();

const Team = z
  .object({
    team: z.string().regex(/^[A-Z]{2,3}$/),
    team_name: z.string().min(1),
    games: int,
    rotation: z
      .object({
        turn: z.array(
          z.object({ slot: int, pitcher_id: z.string(), pitcher: z.string().min(1), date: YMD }).strict(),
        ),
        starters: z.array(
          z
            .object({
              pitcher_id: z.string().min(1),
              pitcher: z.string().min(1),
              starts: int,
              ip_per_start: z.number().nonnegative().nullable(),
              median_rest_days: z.number().nonnegative().nullable(),
              rest_4_or_less: int,
              rest_5: int,
              rest_6_plus: int,
              long_breaks: int,
              first_start: YMD,
              last_start: YMD,
            })
            .strict(),
        ),
        other_starts: int,
      })
      .strict(),
    bullpen: z.array(Reliever),
    lineups: z
      .object({
        games: int,
        games_vs_rhp: int,
        games_vs_lhp: int,
        distinct_lineups: int,
        batting_order_vs_rhp: z.array(Slot),
        batting_order_vs_lhp: z.array(Slot),
        positions: z.array(
          z.object({ position: z.string().min(1), players: z.array(PositionPlayer), platoon: z.boolean() }).strict(),
        ),
      })
      .strict(),
  })
  .strict();

const Dataset = z
  .object({
    schema_version: z.literal(1),
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season: z.number().int(),
    season_label: z.string().regex(/^\d{4} regular season$/),
    through_date: YMD.nullable(),
    games: int,
    games_expected: int,
    games_missing: z.array(z.string()),
    rules: z
      .object({
        rotation_min_starts: int,
        long_break_days: int,
        bullpen_min_appearances: int,
        closer_min_saves: int,
        setup_min_holds: int,
        setup_max: int,
        lineup_top_n: int,
      })
      .strict(),
    sources: z.object({ games: z.string().min(1), leverage: z.string().min(1) }).strict(),
    teams: z.array(Team),
  })
  .strict();

const raw = fs.readFileSync(path.join(DATA_DIR, 'rotation_bullpen.json'), 'utf-8');
const data = Dataset.parse(JSON.parse(raw));

describe('rotation_bullpen.json', () => {
  it('covers one regular season and every club', () => {
    expect(data.season_label).toBe(`${data.season} regular season`);
    expect(data.teams.map((t) => t.team).sort()).toEqual([...MLB_TEAMS]);
    expect(data.games + data.games_missing.length).toBe(data.games_expected);
    expect(data.games_expected).toBeLessThanOrEqual(LEAGUE.GAMES_PER_SEASON);
    expect(data.through_date?.startsWith(String(data.season))).toBe(true);
  });

  it('keeps rotation counts consistent', () => {
    for (const t of data.teams) {
      for (const s of t.rotation.starters) {
        expect(s.starts).toBeGreaterThanOrEqual(data.rules.rotation_min_starts);
        expect(s.rest_4_or_less + s.rest_5 + s.rest_6_plus + s.long_breaks).toBe(s.starts - 1);
        expect(s.first_start <= s.last_start).toBe(true);
      }
      const total = t.rotation.starters.reduce((n, s) => n + s.starts, 0) + t.rotation.other_starts;
      expect(total, t.team).toBe(t.games);
    }
  });

  it('assigns bullpen roles by the published rules', () => {
    for (const t of data.teams) {
      const closers = t.bullpen.filter((r) => r.role === 'closer');
      const setup = t.bullpen.filter((r) => r.role === 'setup');
      expect(closers.length).toBeLessThanOrEqual(1);
      expect(setup.length).toBeLessThanOrEqual(data.rules.setup_max);
      for (const c of closers) {
        expect(c.saves).toBeGreaterThanOrEqual(data.rules.closer_min_saves);
        expect(Math.max(...t.bullpen.map((r) => r.saves))).toBe(c.saves);
      }
      for (const s of setup) expect(s.holds).toBeGreaterThanOrEqual(data.rules.setup_min_holds);
      for (const r of t.bullpen) {
        expect(r.appearances).toBeGreaterThanOrEqual(data.rules.bullpen_min_appearances);
        const inn = Object.values(r.entry_inning).reduce((a, b) => a + b, 0);
        const sc = Object.values(r.entry_score).reduce((a, b) => a + b, 0);
        expect(inn).toBeLessThanOrEqual(r.appearances);
        expect(sc).toBeLessThanOrEqual(r.appearances);
      }
    }
  });

  it('splits lineups by the opposing starter hand', () => {
    for (const t of data.teams) {
      const l = t.lineups;
      expect(l.games_vs_rhp + l.games_vs_lhp).toBeLessThanOrEqual(l.games);
      expect(l.distinct_lineups).toBeLessThanOrEqual(l.games);
      expect(l.batting_order_vs_rhp.map((s) => s.slot)).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9]);
      for (const p of l.positions) {
        for (const pl of p.players) expect(pl.vs_rhp + pl.vs_lhp).toBeLessThanOrEqual(pl.starts);
        expect(p.players.length).toBeLessThanOrEqual(data.rules.lineup_top_n);
      }
    }
  });

  it('carries no forbidden terms (CLAUDE.md term policy)', () => {
    expect(raw).not.toMatch(FORBIDDEN_TERMS);
  });
});
