/**
 * teams_index.json contract (front-office#313, MT-2).
 *
 * Written every run by tools/export_teams_index.R from team_crosswalk.json and
 * config.R NBA_TEAM_FULL_NAMES; read by the shared My Teams picker
 * (components/fo-shared, loadTeamsIndex / parseTeamsIndex) from every sport app.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, NBA_TEAMS } from '../helpers/datasets';
import { parseTeamsIndex } from '@/components/fo-shared/myTeams';
import { NBA_TEAMS_METADATA } from '@/lib/teams';

const UTC_ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf-8'));

const TeamsIndexSchema = z
  .object({
    generated_at: z.string().regex(UTC_ISO),
    sport: z.literal('nba'),
    source: z.string().min(1),
    team_count: z.number().int(),
    teams: z.array(
      z
        .object({
          team: z.string().regex(/^[A-Z]{3}$/),
          name: z.string().min(1),
          short_name: z.string().min(1),
          espn_abbr: z.string().regex(/^[A-Z]{2,4}$/),
        })
        .strict(),
    ),
  })
  .strict();

/** Every team code landing_digest.json carries (games, predicted winners, movers). */
function landingDigestTeams(digest: Record<string, unknown>): Set<string> {
  const codes = new Set<string>();
  const games = [...((digest.today as unknown[]) ?? []), ...((digest.yesterday as unknown[]) ?? [])] as Array<
    Record<string, unknown>
  >;
  for (const g of games) {
    for (const k of ['home', 'away', 'predicted_winner']) if (typeof g[k] === 'string') codes.add(g[k] as string);
  }
  const windows = ((digest.movers as { windows?: Record<string, { items?: Array<{ team?: string }> }> })?.windows ??
    {}) as Record<string, { items?: Array<{ team?: string }> }>;
  for (const w of Object.values(windows)) for (const it of w.items ?? []) if (it.team) codes.add(it.team);
  return codes;
}

describe('teams_index.json', () => {
  const idx = read('teams_index.json');

  it('matches the schema', () => {
    expect(TeamsIndexSchema.safeParse(idx).success).toBe(true);
  });

  it('lists all 30 teams once, sorted, with team_count', () => {
    const codes = idx.teams.map((t: { team: string }) => t.team);
    expect(codes).toHaveLength(30);
    expect(idx.team_count).toBe(30);
    expect(new Set(codes).size).toBe(30);
    expect([...codes].sort()).toEqual([...NBA_TEAMS].sort());
    expect(codes).toEqual([...codes].sort());
  });

  it('uses the abbreviations landing_digest.json uses', () => {
    const codes = new Set(idx.teams.map((t: { team: string }) => t.team));
    const digestCodes = landingDigestTeams(read('landing_digest.json'));
    expect(digestCodes.size).toBeGreaterThan(0);
    for (const c of digestCodes) expect(codes.has(c), `landing_digest team ${c}`).toBe(true);
  });

  it('is derived from team_crosswalk.json (team, espn_abbr, short name, stamp)', () => {
    const cw = read('team_crosswalk.json');
    expect(idx.generated_at).toBe(cw.generated_at);
    const byTeam = new Map(cw.teams.map((t: { team: string }) => [t.team, t]));
    for (const t of idx.teams) {
      const c = byTeam.get(t.team) as { espn_abbr: string; short_display_name: string };
      expect(c, t.team).toBeTruthy();
      expect(t.espn_abbr).toBe(c.espn_abbr);
      expect(t.short_name).toBe(c.short_display_name);
    }
  });

  it('full names agree with the web team metadata', () => {
    for (const t of idx.teams) expect(t.name, t.team).toBe(NBA_TEAMS_METADATA[t.team]?.fullName);
  });

  it('reads cleanly through the shared parseTeamsIndex', () => {
    const parsed = parseTeamsIndex(idx);
    expect(parsed).toHaveLength(30);
    expect(parsed.find((t) => t.team === 'BOS')).toEqual({
      team: 'BOS',
      name: 'Boston Celtics',
      short_name: 'Celtics',
      espn_abbr: 'BOS',
    });
  });

  it('is listed in data_manifest.json with its builder', () => {
    const m = read('data_manifest.json');
    expect(m.datasets['teams_index.json']?.builder).toBe('export_teams_index.R');
    expect(m.datasets['teams_index.json']?.generated_at).toBe(idx.generated_at);
  });
});
