import { describe, it, expect } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { StandingsClient } from '@/components/StandingsClient';
import { MatchupCard } from '@/components/MatchupCard';
import { TeamsClient } from '@/components/TeamsClient';
import PlayersClient from '@/components/PlayersClient';
import QbEfficiencyScatter from '@/components/QbEfficiencyScatter';
import DiagnosticsClient from '@/components/DiagnosticsClient';
import { matchups, standings, teamEpa, diagnostics } from '../helpers/datasets';
import qbsData from '@/public/data/player_qb_profiles.json';
import type { QbProfile } from '@/lib/types';
import { PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import type { PlayerDetail } from '@/components/playerDetail/playerDetailData';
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

  it('PlayersClient renders "not available" when off_epa_roll and off_cpoe_roll are null', () => {
    const qbs = (qbsData as QbProfile[]).map((q) => ({
      ...q,
      jersey_number: null,
      off_epa_roll: null,
      off_cpoe_roll: null,
      jersey_unavailable_reason: 'Jersey number not listed in roster cache',
      epa_unavailable_reason: 'No passing or rushing plays recorded in 2024-2026',
      cpoe_unavailable_reason: 'No passing attempts with CPOE recorded',
    }));
    render(<PlayersClient initialQbs={qbs} />);
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(2);
    expect(screen.getAllByTitle('No passing or rushing plays recorded in 2024-2026').length).toBeGreaterThanOrEqual(1);
    expect(screen.getAllByTitle('No passing attempts with CPOE recorded').length).toBeGreaterThanOrEqual(1);
  });

  it('DiagnosticsClient renders "not available" for empty calibration bins and empty curve reason (#252 PR B)', () => {
    const diag = diagnostics();
    const withEmptyBin = {
      ...diag,
      // Exactly one empty bin, whatever the live bins hold.
      calibration_curve: diag.calibration_curve.map((b, idx) =>
        idx === diag.calibration_curve.length - 1
          ? { ...b, count: 0, actual_win_rate: null }
          : { ...b, count: Math.max(b.count, 1), actual_win_rate: b.actual_win_rate ?? 0.5 },
      ),
    };
    const { unmount } = render(<DiagnosticsClient data={withEmptyBin} />);
    // Scoped to the calibration table: other live metrics may also be unavailable.
    const bins = screen.getByRole('region', { name: 'Decile probability breakdown' });
    expect(within(bins).getByText('not available')).toBeInTheDocument();
    unmount();

    const emptyCurve = {
      ...diag,
      calibration_curve: [],
      calibration_unavailable_reason: 'No graded games available to build calibration curve',
    };
    render(<DiagnosticsClient data={emptyCurve} />);
    expect(screen.getAllByText('No graded games available to build calibration curve').length).toBeGreaterThanOrEqual(1);
  });

  it('PlayersClient renders "career" tag for stat_basis "2024-2026" in leader cards, table, and detail panel, and QbEfficiencyScatter excludes career points (#252 PR B)', () => {
    const base = (qbsData as QbProfile[]).slice(0, 2);
    const seasonQb: QbProfile = {
      ...base[0],
      player_name: 'Season Starter',
      team: 'BUF',
      is_starter: true,
      attempts_2026: 300,
      attempts_career: 900,
      off_epa_roll: 0.12,
      off_cpoe_roll: 2.5,
      stat_basis: '2026',
    };
    const careerQb: QbProfile = {
      ...base[1],
      player_name: 'Career Backup',
      team: 'CAR',
      is_starter: true,
      attempts_2026: 1,
      attempts_career: 198,
      off_epa_roll: -0.05,
      off_cpoe_roll: -1.2,
      stat_basis: '2024-2026',
    };
    render(<PlayersClient initialQbs={[seasonQb, careerQb]} />);
    // Appears in EPA Leaders, CPOE Leaders, and the table
    expect(screen.getAllByText('career').length).toBeGreaterThanOrEqual(3);

    // The former detail card is the player panel (front-office#285); its identity block shows the tag too.
    const detail: PlayerDetail = {
      id: '00-TEST-CAREER',
      name: careerQb.player_name,
      team: careerQb.team,
      position: 'QB',
      headshotUrl: null,
      jerseyNumber: careerQb.jersey_number,
      rating: { dnaOverall: null, qb: careerQb },
      season: null,
      dna: null,
      clutch: null,
      passing: null,
      leaders: null,
    };
    const panel = render(<PlayerPanelBody detail={detail} />);
    expect(panel.getByTestId('player-identity')).toHaveTextContent('career');
    panel.unmount();

    // QbEfficiencyScatter excludes career-basis points
    const { container } = render(<QbEfficiencyScatter qbs={[careerQb]} />);
    expect(container.textContent).toContain('No quarterback efficiency coordinates available.');
  });
});

describe('a missing jersey number is left out, not stood in for (NFL_analytics#541)', () => {
  const base = (qbsData as QbProfile[])[0];
  const noNumber: QbProfile = { ...base, player_name: 'No Number', jersey_number: null, depth_position: 'QB' };
  const detail: PlayerDetail = {
    id: '00-TEST-NONUMBER',
    name: noNumber.player_name,
    team: noNumber.team,
    position: 'QB',
    headshotUrl: null,
    jerseyNumber: null,
    rating: { dnaOverall: null, qb: noNumber },
    season: null,
    dna: null,
    clutch: null,
    passing: null,
    leaders: null,
  };

  it('player panel identity line has no "#" and no "null"', () => {
    render(<PlayerPanelBody detail={detail} />);
    const identity = screen.getByTestId('player-identity');
    expect(identity).not.toHaveTextContent('#');
    expect(identity).not.toHaveTextContent('null');
    expect(identity).toHaveTextContent(`${noNumber.team} • QB`);
  });

  it('player panel keeps a recorded number, 0 included', () => {
    render(<PlayerPanelBody detail={{ ...detail, jerseyNumber: 0 }} />);
    expect(screen.getByTestId('player-identity')).toHaveTextContent(`#0 • ${noNumber.team}`);
  });

  it('PlayersClient row has no "#" and no "null"', () => {
    render(<PlayersClient initialQbs={[noNumber]} />);
    const row = screen.getAllByRole('row').find((r) => r.textContent?.includes('No Number'));
    expect(row).toBeDefined();
    expect(row!.textContent).not.toContain('#');
    expect(row!.textContent).not.toContain('null');
  });
});
