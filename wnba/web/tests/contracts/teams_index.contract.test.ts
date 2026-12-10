/**
 * teams_index.json contract (tools/build_teams_index.R, front-office#315 MT-4).
 *
 * Shape: {generated_at, teams: [{team, name, short_name, espn_abbr?}]}, read by the
 * shared My Teams loader (components/fo-shared/myTeams.ts parseTeamsIndex). Checks:
 *   - every row survives parseTeamsIndex unchanged (no row dropped or renamed);
 *   - one row per current team: the team-page routes (projections_season_teams.json)
 *     and lib/teams.ts metadata list exactly these codes;
 *   - every team code landing_digest.json and matchups_slates.json use is listed.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, WNBA_TEAMS } from '../helpers/datasets';
import { parseTeamsIndex } from '../../components/fo-shared/myTeams';
import { WNBA_TEAMS_METADATA } from '../../lib/teams';

const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf-8'));
const INDEX = read('teams_index.json');

const Row = z
  .object({
    team: z.string().regex(/^[A-Z]{2,4}$/),
    name: z.string().min(1),
    short_name: z.string().min(1),
    espn_abbr: z.string().min(1).optional(),
  })
  .strict();
const Schema = z
  .object({
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    teams: z.array(Row).min(1),
  })
  .strict();

describe('teams_index.json contract', () => {
  it('matches the schema', () => {
    expect(() => Schema.parse(INDEX)).not.toThrow();
  });

  it('every row survives the shared loader unchanged', () => {
    expect(parseTeamsIndex(INDEX)).toEqual(INDEX.teams);
  });

  it('lists every current team once (15 in 2026, expansion teams included)', () => {
    const codes = INDEX.teams.map((t: { team: string }) => t.team).sort();
    expect(codes).toEqual([...WNBA_TEAMS].sort());
    expect(new Set(codes).size).toBe(codes.length);
    const routed = (read('projections_season_teams.json') as { team: string }[]).map((t) => t.team).sort();
    expect(codes).toEqual(routed);
  });

  it('names agree with the app team metadata', () => {
    for (const t of INDEX.teams as { team: string; name: string; short_name: string }[]) {
      expect(WNBA_TEAMS_METADATA[t.team]?.fullName).toBe(t.name);
      expect(WNBA_TEAMS_METADATA[t.team]?.name).toBe(t.short_name);
    }
  });

  it('every team code in landing_digest.json and its game spine is listed', () => {
    const codes = new Set<string>(INDEX.teams.map((t: { team: string }) => t.team));
    const digest = read('landing_digest.json');
    const used: string[] = [];
    for (const g of [...(digest.today ?? []), ...(digest.yesterday ?? [])]) used.push(g.home, g.away);
    for (const w of Object.values(digest.movers?.windows ?? {}) as { items: { team: string }[] }[]) {
      for (const i of w.items ?? []) used.push(i.team);
    }
    const slates = read('matchups_slates.json');
    for (const m of slates.matchups as { home_team: string; away_team: string }[]) used.push(m.home_team, m.away_team);
    expect(used.length).toBeGreaterThan(0);
    expect(used.filter((c) => !codes.has(c))).toEqual([]);
  });
});
