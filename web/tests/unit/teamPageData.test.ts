import { describe, expect, it } from 'vitest';
import type { MatchupGame } from '@/lib/matchupTypes';
import type { PlayerProjection, TeamProjection } from '@/lib/types';
import {
  buildRoster,
  buildSchedule,
  buildStanding,
  getTeamPageData,
  pickCap,
  pickCoach,
  readCrosswalkTeams,
} from '@/lib/teamPageData';
import { teamPageHref } from '@/components/teamPage/TeamLink';

const game = (over: Partial<MatchupGame>): MatchupGame =>
  ({
    game_id: '1',
    slate: 1,
    game_date: '2026-10-20',
    weekday: 'Tue',
    season: 2027,
    home_team: 'DET',
    away_team: 'BOS',
    home_team_name: 'Pistons',
    away_team_name: 'Celtics',
    is_completed: false,
    has_projection: true,
    projection_basis: null,
    predicted_margin: null,
    predicted_home_win_prob: 0.4,
    predicted_away_win_prob: 0.6,
    predicted_winner: null,
    home_score: null,
    away_score: null,
    actual_margin: null,
    actual_winner: null,
    prediction_correct: null,
    ...over,
  }) as MatchupGame;

const proj = (team: string, conference: 'East' | 'West', wins: number) =>
  ({ team, conference, ensemble_mean_wins: wins }) as unknown as TeamProjection;

describe('teamPageData (front-office#286)', () => {
  it('builds the schedule from the team side, in date order, with W/L from scores', () => {
    const games = [
      game({ game_id: '2', game_date: '2026-10-25', home_team: 'BOS', away_team: 'NYK', away_team_name: 'Knicks', home_team_name: 'Celtics' }),
      game({ game_id: '1', is_completed: true, home_score: 121, away_score: 113 }),
      game({ game_id: '3', home_team: 'LAL', away_team: 'GSW' }),
    ];
    const s = buildSchedule('BOS', games)!;
    expect(s.map((g) => g.game_id)).toEqual(['1', '2']);
    expect(s[0]).toMatchObject({ home: false, opponent: 'DET', result: 'L', team_score: 113, opponent_score: 121, win_prob: 0.6 });
    expect(s[1]).toMatchObject({ home: true, opponent: 'NYK', result: null, win_prob: 0.4 });
    expect(buildSchedule('PHX', games)).toBeNull();
  });

  it('ranks the team within its conference and counts its record', () => {
    const projections = [proj('BOS', 'East', 50), proj('NYK', 'East', 55), proj('LAL', 'West', 60)];
    const games = [game({ is_completed: true, home_score: 100, away_score: 110 })];
    const st = buildStanding('BOS', projections, games)!;
    expect(st.conferenceRank).toBe(2);
    expect(st.conferenceSize).toBe(2);
    expect(st.record).toEqual({ wins: 1, losses: 0, pointsFor: 110, pointsAgainst: 100 });
    expect(buildStanding('XXX', projections, games)).toBeNull();
    expect(buildStanding('LAL', projections, games)!.record).toBeNull();
  });

  it('roster sorts by minutes and is null for a team with no players', () => {
    const players = [
      { team: 'BOS', player_name: 'A', proj_mpg: 20 },
      { team: 'BOS', player_name: 'B', proj_mpg: 30 },
    ] as unknown as PlayerProjection[];
    expect(buildRoster('BOS', players)!.map((p) => p.player_name)).toEqual(['B', 'A']);
    expect(buildRoster('NYK', players)).toBeNull();
  });

  it('cap and coach are null when the payload has no row', () => {
    expect(pickCap('BOS', null)).toBeNull();
    expect(pickCoach('BOS', [])).toBeNull();
  });

  it('every crosswalk team has a page with data from the published payloads', () => {
    const teams = readCrosswalkTeams();
    expect(teams.length).toBeGreaterThan(0);
    for (const t of teams) {
      const d = getTeamPageData(t.team, [t.team.toLowerCase()]);
      expect(d.standing, t.team).not.toBeNull();
      expect(d.rotationsSlug).toBe(t.team.toLowerCase());
    }
  });

  it('links to the upper-case team route', () => {
    expect(teamPageHref('bos')).toBe('/teams/BOS');
  });
});
