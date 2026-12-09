import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { buildTeamPageData, buildTeamSchedule, getTeamCodes, getTeamPageData } from '@/lib/teamPageData';
import { getTeamEpaProfiles } from '@/lib/data';
import { teamPageCode, teamPageHref } from '@/components/teamPage/TeamLink';
import TeamPage, { generateStaticParams } from '@/app/teams/[team]/page';
import type { MatchupGame } from '@/lib/types';

const game = (o: Partial<MatchupGame>): MatchupGame => ({
  game_id: '2026_01_NE_SEA',
  season: 2026,
  week: 1,
  gameday: '2026-09-09',
  weekday: 'Wednesday',
  gametime: '20:20',
  home_team: 'SEA',
  home_team_name: 'Seattle Seahawks',
  away_team: 'NE',
  away_team_name: 'New England Patriots',
  home_power_rating: 1,
  away_power_rating: 0,
  has_projection: true,
  projected_margin: 3,
  home_win_prob: 0.6,
  away_win_prob: 0.4,
  home_rest_days: null,
  away_rest_days: null,
  rest_diff: null,
  home_travel_miles: null,
  away_travel_miles: null,
  is_completed: true,
  home_score: 13,
  away_score: 10,
  ...o,
});

const empty = {
  epa: [],
  standings: [],
  playoff: null,
  matchups: [],
  qbRosters: null,
  dna: [],
  leaderCards: [],
  cap: null,
  coaches: [],
};

describe('team page data (front-office#286)', () => {
  it('one static param per team code in team_epa_profiles.json, case kept', () => {
    const codes = getTeamEpaProfiles().map((t) => t.team);
    expect(codes).toHaveLength(32);
    expect(generateStaticParams().map((p) => p.team)).toEqual(codes);
    expect(getTeamCodes()).toEqual(codes);
  });

  it("builds the schedule from this team's side of each game", () => {
    const rows = buildTeamSchedule('NE', [
      game({ game_id: '2026_02_NE_BUF', week: 2, home_team: 'BUF', away_team: 'NE', away_team_name: 'New England Patriots', home_team_name: 'Buffalo Bills', is_completed: false, home_score: null, away_score: null }),
      game({}),
      game({ game_id: '2026_01_X', home_team: 'DAL', away_team: 'NYG' }),
    ]);
    expect(rows.map((r) => r.game_id)).toEqual(['2026_01_NE_SEA', '2026_02_NE_BUF']);
    expect(rows[0]).toMatchObject({ home: false, opponent: 'SEA', result: 'L', team_score: 10, opponent_score: 13 });
    expect(rows[1]).toMatchObject({ result: null, win_prob: 0.4, is_completed: false, opponent: 'BUF' });
  });

  it('leaves out sections without data', () => {
    const d = buildTeamPageData('ZZZ', empty);
    expect(d).toMatchObject({ standing: null, schedule: null, roster: null, cap: null, coach: null });
  });

  it('a real team gets every section from the published payloads', () => {
    const { data } = getTeamPageData('KC');
    expect(data.standing?.standing.team).toBe('KC');
    expect(data.schedule?.length).toBe(17);
    expect(data.roster?.qbs.length).toBeGreaterThan(0);
    expect(data.cap?.profile.team).toBe('KC');
    expect(data.coach?.team).toBe('KC');
  });

  it('renders the shared layout with only the sections that have data', () => {
    const html = renderToStaticMarkup(createElement(TeamPage, { params: { team: 'KC' } }));
    expect(html).toContain('data-testid="team-page"');
    for (const id of ['standing', 'schedule', 'roster', 'cap', 'coach']) {
      expect(html).toContain(`data-testid="team-section-${id}"`);
    }
    expect(html).not.toContain('team-section-rotations');
    expect(html).toMatch(/href="(\/[\w-]+)*\/matchups\/?\?game=2026_\d\d_[A-Z]+_[A-Z]+"/);
    expect(html).toMatch(/data-player-id="00-\d+"/);
  });
});

describe('TeamLink', () => {
  it('links clubs, maps ESPN aliases, and skips non-club codes', () => {
    expect(teamPageHref('kc')).toBe('/teams/KC');
    expect(teamPageCode('LAR')).toBe('LA');
    expect(teamPageCode('WSH')).toBe('WAS');
    expect(teamPageCode('AFC')).toBeNull();
    expect(teamPageCode(null)).toBeNull();
  });
});
