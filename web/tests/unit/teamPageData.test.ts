import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { buildTeamPageData, buildTeamSchedule, getTeamCodes, getTeamPageData } from '@/lib/teamPageData';
import { getTeamsData } from '@/lib/data';
import { teamPageCode, teamPageHref } from '@/components/teamPage/TeamLink';
import TeamPage, { generateStaticParams } from '@/app/teams/[team]/page';
import type { Matchup } from '@/lib/matchupTypes';

const game = (o: Partial<Matchup>): Matchup => ({
  game_pk: 1,
  game_date: '2026-06-01',
  week: 10,
  game_type: 'R',
  series_description: 'Regular Season',
  status_detail: 'Final',
  venue_name: 'Ballpark',
  home_team_id: 158,
  home_team_name: 'Milwaukee Brewers',
  home_team: 'MIL',
  away_team_id: 112,
  away_team_name: 'Chicago Cubs',
  away_team: 'CHC',
  is_completed: true,
  home_win_prob: 0.55,
  away_win_prob: 0.45,
  projection_source: 'walk_forward',
  home_score: 5,
  away_score: 2,
  prediction_correct: true,
  ...o,
});

describe('team page data (front-office#286)', () => {
  it('one static param per team code in projections_season_teams.json, case kept', () => {
    const codes = getTeamsData().map((t) => t.team);
    expect(generateStaticParams().map((p) => p.team)).toEqual(codes);
    expect(getTeamCodes()).toEqual(codes);
  });

  it('builds the schedule from this team’s side of each game', () => {
    const rows = buildTeamSchedule('CHC', [
      game({ game_pk: 2, game_date: '2026-06-02', is_completed: false, home_score: null, away_score: null }),
      game({ game_pk: 1 }),
      game({ game_pk: 3, home_team: 'NYY', away_team: 'BOS' }),
    ]);
    expect(rows.map((r) => r.game_id)).toEqual(['1', '2']);
    expect(rows[0]).toMatchObject({ home: false, opponent: 'MIL', result: 'L', team_score: 2, opponent_score: 5 });
    expect(rows[1]).toMatchObject({ result: null, win_prob: 0.45, is_completed: false });
  });

  it('leaves out sections without data', () => {
    const d = buildTeamPageData('ZZZ', { teams: [], matchups: [], players: [], capTeams: [] });
    expect(d).toMatchObject({ standing: null, schedule: null, roster: null, cap: null });
  });

  it('a real team gets standing, schedule, roster and payroll from the published payloads', () => {
    const { data } = getTeamPageData('MIL');
    expect(data.standing?.projection.team).toBe('MIL');
    expect(data.schedule?.length).toBeGreaterThan(100);
    expect(data.roster?.batters.length).toBeGreaterThan(0);
    expect(data.cap?.teamAbbr).toBe('MIL');
  });

  it('renders the shared layout with only the sections that have data', () => {
    const html = renderToStaticMarkup(createElement(TeamPage, { params: { team: 'MIL' } }));
    expect(html).toContain('data-testid="team-page"');
    for (const id of ['standing', 'schedule', 'roster', 'cap', 'coach']) expect(html).toContain(`data-testid="team-section-${id}"`);
    // Coaching (front-office#291) links to the club's entry on /coaches.
    expect(html).toMatch(/href="(\/mlb)?\/coaches\/?#MIL"/);
    expect(html).not.toContain('team-section-rotations');
    expect(html).toMatch(/href="(\/mlb)?\/matchups\/?\?game=\d+"/);
    expect(html).toMatch(/data-player-id="[BP]_\d+"/);
  });
});

describe('TeamLink', () => {
  it('links known clubs, maps OAK to ATH, and skips non-club codes', () => {
    expect(teamPageHref('mil')).toBe('/teams/MIL');
    expect(teamPageCode('OAK')).toBe('ATH');
    expect(teamPageCode('MLB')).toBeNull();
    expect(teamPageCode(null)).toBeNull();
  });
});
