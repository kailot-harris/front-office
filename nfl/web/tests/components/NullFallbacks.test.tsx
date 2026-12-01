import { describe, it, expect } from 'vitest';
import { render, screen } from '@testing-library/react';
import { StandingsClient } from '@/components/StandingsClient';
import { MatchupCard } from '@/components/MatchupCard';
import { TeamsClient } from '@/components/TeamsClient';
import PlayersClient from '@/components/PlayersClient';
import { matchups, standings, teamEpa } from '../helpers/datasets';
import qbsData from '@/public/data/player_qb_profiles.json';
import type { QbProfile } from '@/lib/types';
import { deriveActualTeamRecords } from '@/lib/standingsRecords';

describe('Bucket C null-with-reason UI rendering (#252 PR A)', () => {
  it('StandingsClient renders "not available" with tooltip when projected_wins and playoff_prob are null', () => {
    const ds = standings();
    const modified = {
      ...ds,
      teams: ds.teams.map((t, idx) =>
        idx === 0
          ? {
              ...t,
              projected_wins: null,
              playoff_prob: null,
              projected_wins_unavailable_reason: 'No completed or projected matchup rows for team',
              playoff_prob_unavailable_reason: 'Team absent from CACHE_PLAYOFF_ODDS simulation field',
            }
          : t,
      ),
    };
    render(<StandingsClient dataset={modified} actualRecords={deriveActualTeamRecords(matchups())} />);
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(2);
    expect(screen.getByTitle('No completed or projected matchup rows for team')).toBeInTheDocument();
    expect(screen.getByTitle('Team absent from CACHE_PLAYOFF_ODDS simulation field')).toBeInTheDocument();
  });

  it('MatchupCard renders "not available" when rest/travel metrics are null and "TBD" when gametime is null', () => {
    const m = {
      ...matchups().matchups[0],
      is_completed: false,
      weekday: null,
      gametime: null,
      home_rest_days: null,
      away_rest_days: null,
      rest_diff: null,
      home_travel_miles: null,
      away_travel_miles: null,
      kickoff_unavailable_reason: 'Kickoff day/time not yet scheduled',
      rest_travel_unavailable_reason: 'Rest/travel metrics unavailable for this matchup',
    };
    render(<MatchupCard matchup={m} />);
    expect(screen.getByText(/TBD/)).toBeInTheDocument();
    expect(screen.getAllByText('not available').length).toBe(2);
    expect(screen.getAllByTitle('Rest/travel metrics unavailable for this matchup').length).toBe(2);
  });

  it('TeamsClient renders "not available" when rolling situational EPA/CPOE/redzone/explosive are null', () => {
    const teams = teamEpa();
    const modified = teams.map((t, idx) =>
      idx === 0
        ? {
            ...t,
            off_cpoe: null,
            off_money_down_epa: null,
            off_redzone_success: null,
            off_explosive_rate: null,
            unavailable_reasons: {
              off_cpoe: 'Insufficient play-by-play sample in rolling window',
              off_redzone_success: 'Insufficient play-by-play sample in rolling window',
            },
          }
        : t,
    );
    render(<TeamsClient teams={modified} />);
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(3);
  });

  it('PlayersClient renders "not available" when off_cpoe_roll is null', () => {
    const qbs = (qbsData as QbProfile[]).map((q) => ({
      ...q,
      jersey_number: null,
      off_cpoe_roll: null,
      jersey_unavailable_reason: 'Jersey number not listed in roster cache',
      cpoe_unavailable_reason: 'No passing attempts with CPOE recorded',
    }));
    render(<PlayersClient initialQbs={qbs} />);
    expect(screen.getAllByText(/not available/).length).toBeGreaterThanOrEqual(1);
  });
});
