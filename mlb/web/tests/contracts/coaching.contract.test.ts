/**
 * coaching_staffs.json contract (front-office#291, PA-5). Written by
 * build_coaching_dataset.R from the MLB Stats API; read by /coaches and the
 * Coaching section of /teams/[team] through lib/data.ts getCoachingStaffs().
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, MLB_TEAMS, LEAGUE } from '../helpers/datasets';

const raw = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'coaching_staffs.json'), 'utf-8')) as Record<string, unknown>;

const teamEnum = z.enum(MLB_TEAMS);
const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);
const count = z.number().int().min(0);
const season = z.number().int().min(1876).max(2100);

const Rate = z
  .object({ value: z.number().finite().min(0).nullable(), n: count, min_n: count })
  .strict()
  .refine((r) => (r.value === null) === (r.n < r.min_n || r.n === 0), 'value is withheld exactly below min_n');

const Tendencies = z
  .object({
    games: count,
    season,
    teams: z.array(teamEnum).min(1).optional(),
    pinch_hitters_per_game: Rate,
    pitchers_per_game: Rate,
    intentional_walks_per_game: Rate,
    sac_bunts_per_game: Rate,
    stolen_base_attempts_per_game: Rate,
  })
  .strict();

const RecordSchema = z
  .object({
    wins: count,
    losses: count,
    games: count,
    win_pct: z.number().min(0).max(1).nullable(),
    first_season: season,
    last_season: season,
    seasons: z.number().int().min(1),
    clubs: z.number().int().min(1).optional(),
    possibly_truncated: z.boolean().optional(),
  })
  .strict()
  .refine((r) => r.wins + r.losses <= r.games, 'wins + losses within games')
  .refine((r) => r.first_season <= r.last_season, 'season range ordered');

const Manager = z
  .object({
    person_id: z.number().int().positive(),
    name: z.string().min(1),
    title: z.string().min(1),
    interim: z.boolean(),
    club_stint_first_season: season.nullable(),
    club_record: RecordSchema.nullable(),
    career_record: RecordSchema.nullable(),
    tendencies: Tendencies.nullable(),
  })
  .strict();

const Team = z
  .object({
    team: teamEnum,
    team_name: z.string().min(1),
    manager: Manager.nullable(),
    staff: z.array(
      z.object({ person_id: z.number().int().positive(), name: z.string().min(1), job: z.string().min(1), title: z.string().min(1) }).strict(),
    ),
    season_managers: z.array(
      z
        .object({
          person_id: z.number().int().positive(),
          name: z.string().min(1).nullable(),
          first_game: isoDate,
          last_game: isoDate,
          wins: count,
          losses: count,
          games: z.number().int().min(1).max(LEAGUE.SEASON_GAMES + 1),
          tendencies: Tendencies.nullable(),
        })
        .strict(),
    ),
  })
  .strict();

const Dataset = z
  .object({
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season,
    staff_as_of: isoDate,
    history_start_season: season,
    through_date: isoDate.nullable(),
    min_games: z.number().int().min(1),
    source: z.literal('MLB Stats API'),
    league_tendencies: Tendencies,
    teams: z.array(Team).length(LEAGUE.TEAM_COUNT),
  })
  .strict();

const data = Dataset.parse(raw);

describe('coaching_staffs.json', () => {
  it('puts generated_at first (publish_web.R reads the stamp from the first 4096 bytes)', () => {
    expect(Object.keys(raw)[0]).toBe('generated_at');
  });

  it('lists every club once, sorted by code', () => {
    const codes = data.teams.map((t) => t.team);
    expect(codes).toEqual([...MLB_TEAMS].sort());
  });

  it('credits each club its season games once across its season managers', () => {
    for (const t of data.teams) {
      const games = t.season_managers.reduce((s, m) => s + m.games, 0);
      expect(games, t.team).toBeLessThanOrEqual(LEAGUE.SEASON_GAMES + 1);
      for (const m of t.season_managers) expect(m.first_game <= m.last_game, t.team).toBe(true);
    }
    // League tendencies cover two clubs per game.
    expect(data.league_tendencies.games % 2).toBe(0);
  });

  it('keeps career records at least as large as club records', () => {
    for (const t of data.teams) {
      const m = t.manager;
      if (!m?.club_record) continue;
      expect(m.career_record, t.team).not.toBeNull();
      expect(m.career_record!.games, t.team).toBeGreaterThanOrEqual(m.club_record.games);
      expect(m.career_record!.first_season, t.team).toBeGreaterThanOrEqual(data.history_start_season);
    }
  });

  it('names a manager for most clubs and a staff for every club with one', () => {
    const withManager = data.teams.filter((t) => t.manager !== null).length;
    expect(withManager).toBeGreaterThanOrEqual(LEAGUE.TEAM_COUNT - 3);
    for (const t of data.teams) {
      if (t.manager) expect(t.staff.some((s) => s.person_id === t.manager!.person_id && s.job === 'Manager'), t.team).toBe(false);
    }
  });
});
