/**
 * teams_index.json contract (front-office#314, MT-3 of My Teams #308).
 *
 * Written by tools/build_teams_index.R (Stage 14.0b2) from nfl_team_crosswalk.json and
 * fetched in the browser by the shared My Teams picker (fo-shared loadTeamsIndex). Every
 * `team` must be the abbreviation the rest of the NFL data uses: the landing digest, the
 * crosswalk's nflverse side and the team-page routes.
 */
import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { parseTeamsIndex } from '@/components/fo-shared/myTeams';
import { LANDING_DIGEST_FILE, TEAM_CROSSWALK_FILE, TEAMS_INDEX_FILE, loadRaw } from '../helpers/datasets';
import { getTeamCodes } from '@/lib/teamPageData';

const Row = z
  .object({
    team: z.string().regex(/^[A-Z]{2,3}$/),
    name: z.string().min(1),
    short_name: z.string().min(1),
    espn_abbr: z.string().regex(/^[A-Z]{2,3}$/),
  })
  .strict();
const Index = z
  .object({
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    teams: z.array(Row),
  })
  .strict();

type Crosswalk = { teams: { nflverse_abbr: string; espn_abbr: string; team_name: string }[] };
type Digest = {
  today: { home: string; away: string }[];
  yesterday: { home: string; away: string }[];
  movers: { windows: Record<string, { items: { team: string }[] }> };
};

const index = Index.parse(loadRaw(TEAMS_INDEX_FILE));
const codes = index.teams.map((t) => t.team);

describe('teams_index.json', () => {
  it('lists all 32 NFL teams once, sorted by team', () => {
    expect(index.teams).toHaveLength(32);
    expect(new Set(codes).size).toBe(32);
    expect(codes).toEqual([...codes].sort());
  });

  it('matches nfl_team_crosswalk.json row for row (name, ESPN abbreviation, nickname = last word)', () => {
    const cw = loadRaw(TEAM_CROSSWALK_FILE) as Crosswalk;
    const byTeam = new Map(cw.teams.map((t) => [t.nflverse_abbr, t]));
    expect(new Set(byTeam.keys())).toEqual(new Set(codes));
    for (const t of index.teams) {
      const c = byTeam.get(t.team)!;
      expect(t.name).toBe(c.team_name);
      expect(t.espn_abbr).toBe(c.espn_abbr);
      expect(t.short_name).toBe(c.team_name.split(/\s+/).pop());
    }
  });

  it('uses the abbreviations of landing_digest.json (every digest team is in the index)', () => {
    const d = loadRaw(LANDING_DIGEST_FILE) as Digest;
    const digestTeams = new Set<string>();
    for (const g of [...d.today, ...d.yesterday]) {
      digestTeams.add(g.home);
      digestTeams.add(g.away);
    }
    for (const w of Object.values(d.movers?.windows ?? {})) for (const i of w.items) digestTeams.add(i.team);
    expect(digestTeams.size).toBeGreaterThan(0);
    const missing = [...digestTeams].filter((t) => !codes.includes(t));
    expect(missing).toEqual([]);
  });

  it('uses the team-page route codes, so a followed team links to its page', () => {
    expect(new Set(getTeamCodes())).toEqual(new Set(codes));
  });

  it('reads cleanly through the shared loader parser', () => {
    const parsed = parseTeamsIndex(loadRaw(TEAMS_INDEX_FILE));
    expect(parsed).toHaveLength(32);
    expect(parsed.find((t) => t.team === 'KC')).toEqual({
      team: 'KC',
      name: 'Kansas City Chiefs',
      short_name: 'Chiefs',
      espn_abbr: 'KC',
    });
  });
});
