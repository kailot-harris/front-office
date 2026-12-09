/**
 * teams_index.json contract (front-office#316, MT-5). Written by tools/build_teams_index.R;
 * read by the shared My Teams picker (components/fo-shared/TeamPicker.tsx) through
 * parseTeamsIndex, in this app and on the other sport apps and landing page.
 *
 * - The shape the orchestrator set for all four sports:
 *   {generated_at, teams: [{team, name, short_name, espn_abbr?}]}.
 * - Every current team: the 30 clubs of projections_season_teams.json, i.e. every
 *   /teams/[team]/ route.
 * - The codes landing_digest.json uses: the digest takes its team codes from
 *   matchups/week-NN.json (tools/export_landing_digest.R), so the index must hold
 *   exactly those, and every code in the digest itself.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { parseTeamsIndex } from '@/components/fo-shared/myTeams';
import { DATA_DIR, MATCHUPS_DIR, MLB_TEAMS, LEAGUE } from '../helpers/datasets';

const read = (f: string): unknown => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf-8'));

const TeamsIndexSchema = z
  .object({
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    teams: z
      .array(
        z
          .object({
            team: z.string().regex(/^[A-Z]{2,3}$/),
            name: z.string().min(1),
            short_name: z.string().min(1),
            espn_abbr: z.string().min(1).optional(),
          })
          .strict(),
      )
      .length(LEAGUE.TEAM_COUNT),
  })
  .strict();

const index = TeamsIndexSchema.parse(read('teams_index.json'));
const codes = index.teams.map((t) => t.team);

describe('teams_index.json', () => {
  it('has the decided shape, 30 unique teams sorted by code', () => {
    expect(new Set(codes).size).toBe(codes.length);
    expect(codes).toEqual([...codes].sort());
    // generated_at first: publish_web.R reads the stamp from the file's first 4096 bytes.
    expect(Object.keys(read('teams_index.json') as object)[0]).toBe('generated_at');
  });

  it('lists every current team: the codes of the team pages and the shared test list', () => {
    const routes = (read('projections_season_teams.json') as { team: string }[]).map((t) => t.team);
    expect([...codes].sort()).toEqual([...routes].sort());
    expect(codes).toEqual([...MLB_TEAMS]);
  });

  it('uses the team codes of landing_digest.json', () => {
    const logged = new Set<string>();
    for (const f of fs.readdirSync(MATCHUPS_DIR).filter((n) => /^week-\d+\.json$/.test(n))) {
      for (const g of JSON.parse(fs.readFileSync(path.join(MATCHUPS_DIR, f), 'utf-8')) as {
        home_team: string;
        away_team: string;
      }[]) {
        logged.add(g.home_team);
        logged.add(g.away_team);
      }
    }
    expect([...logged].sort()).toEqual([...codes].sort());

    const digest = read('landing_digest.json') as {
      today: { home: string; away: string }[];
      yesterday: { home: string; away: string }[];
      movers: { windows: Record<string, { items: { team: string }[] }> };
    };
    const inDigest = [
      ...[...digest.today, ...digest.yesterday].flatMap((g) => [g.home, g.away]),
      ...Object.values(digest.movers.windows).flatMap((w) => w.items.map((i) => i.team)),
    ];
    expect(inDigest.filter((t) => !codes.includes(t))).toEqual([]);
  });

  it('names come from the same table as the standings full names', () => {
    const teams = read('projections_season_teams.json') as { team: string; full_name: string; team_name: string }[];
    for (const t of index.teams) {
      const row = teams.find((r) => r.team === t.team)!;
      expect(t.name, t.team).toBe(row.full_name);
      expect(t.short_name, t.team).toBe(row.team_name);
    }
  });

  it('reads through the shared loader unchanged', () => {
    const parsed = parseTeamsIndex(read('teams_index.json'));
    expect(parsed).toEqual(index.teams);
  });
});
