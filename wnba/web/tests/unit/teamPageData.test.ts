import { describe, it, expect } from 'vitest';
import {
  buildCap,
  buildCoach,
  buildRoster,
  buildSchedule,
  buildStanding,
  getTeamPageData,
  readTeamCodes,
} from '@/lib/teamPageData';
import { getTeamsData } from '@/lib/data';
import type { Matchup } from '@/lib/matchupTypes';
import type { PlayerProjection, TeamProjection } from '@/lib/types';

const game = (over: Partial<Matchup>): Matchup =>
  ({
    game_id: '1',
    game_date: '2026-05-08',
    week: 1,
    season_type: 'regular',
    home_team: 'NY',
    away_team: 'CON',
    home_team_name: 'New York Liberty',
    away_team_name: 'Connecticut Sun',
    is_completed: true,
    home_score: 80,
    away_score: 70,
    actual_margin: 10,
    actual_winner: 'NY',
    has_prediction: true,
    has_logged_prediction: false,
    projection_basis: 'team_rating_differential',
    projected_margin: 3,
    home_win_prob: 0.6,
    predicted_winner: 'NY',
    is_graded: false,
    prediction_correct: null,
    ...over,
  }) as Matchup;

describe('teamPageData (front-office#286)', () => {
  it('readTeamCodes lists every team in projections_season_teams.json', () => {
    const codes = readTeamCodes();
    expect(codes.length).toBe(getTeamsData().length);
    expect(codes).toContain('NY');
  });

  it('buildSchedule orients scores and win chance to the team, sorted by date', () => {
    const s = buildSchedule('CON', [
      game({ game_id: '2', game_date: '2026-06-01', is_completed: false, home_score: null, away_score: null }),
      game({}),
    ])!;
    expect(s.map((g) => g.game_id)).toEqual(['1', '2']);
    expect(s[0]).toMatchObject({ home: false, opponent: 'NY', team_score: 70, opponent_score: 80, result: 'L' });
    expect(s[1].result).toBeNull();
    expect(s[1].win_prob).toBeCloseTo(0.4);
    expect(buildSchedule('LV', [game({})])).toBeNull();
  });

  it('buildStanding ranks inside the conference and is null for unknown teams', () => {
    const mk = (team: string, conference: string, w: number) =>
      ({ team, conference, ensemble_mean_wins: w }) as TeamProjection;
    const teams = [mk('A', 'East', 20), mk('B', 'East', 25), mk('C', 'West', 30)];
    expect(buildStanding('A', teams, {})).toMatchObject({ conferenceRank: 2, conferenceSize: 2, record: null });
    expect(buildStanding('Z', teams, {})).toBeNull();
  });

  it('buildRoster, buildCap and buildCoach return null when the team has no data', () => {
    const p = [{ team: 'NY', proj_mpg: 10 }, { team: 'NY', proj_mpg: 30 }] as PlayerProjection[];
    expect(buildRoster('NY', p)!.map((x) => x.proj_mpg)).toEqual([30, 10]);
    expect(buildRoster('LV', p)).toBeNull();
    expect(buildCap('NY', null)).toBeNull();
    expect(buildCoach('NY', [])).toBeNull();
  });

  it('getTeamPageData reads every section for a real team', () => {
    const d = getTeamPageData('NY');
    expect(d.standing?.projection.team).toBe('NY');
    expect(d.schedule?.length).toBeGreaterThan(0);
    expect(d.roster?.every((p) => p.team === 'NY')).toBe(true);
    expect(d.cap?.rosterCount).toBeGreaterThan(0);
    expect(d.cap?.corePlayer).not.toBe('Unassigned');
    expect(d.coach?.teamAbbr).toBe('NY');
  });
});
