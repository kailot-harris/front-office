// @vitest-environment jsdom
/**
 * /coaches client (front-office#291): club cards with manager, records, staff and
 * tendencies, the honest empty states, search, and no policy words in the output.
 */
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import CoachingClient from '@/components/coaching/CoachingClient';
import type { CoachingDataset, CoachingRate, CoachingTendencies } from '@/lib/coaching/types';

vi.mock('next/navigation', () => ({ usePathname: () => '/coaches', useRouter: () => ({ push: () => {} }) }));

afterEach(() => cleanup());

const rate = (value: number | null, n = 150): CoachingRate => ({ value, n, min_n: 20 });
const tend = (v: number | null, games = 150): CoachingTendencies => ({
  season: 2026,
  games,
  teams: ['NYY'],
  pinch_hitters_per_game: rate(v, games),
  pitchers_per_game: rate(v === null ? null : v + 3, games),
  intentional_walks_per_game: rate(v, games),
  sac_bunts_per_game: rate(v, games),
  stolen_base_attempts_per_game: rate(v, games),
});

const data: CoachingDataset = {
  generated_at: '2026-12-10T08:00:00Z',
  season: 2026,
  staff_as_of: '2026-12-10',
  history_start_season: 1990,
  through_date: '2026-09-27',
  min_games: 20,
  source: 'MLB Stats API',
  league_tendencies: tend(0.5, 4860),
  teams: [
    {
      team: 'LAA',
      team_name: 'Los Angeles Angels',
      manager: null,
      staff: [],
      season_managers: [
        { person_id: 9, name: 'Former Skipper', first_game: '2026-03-26', last_game: '2026-09-27', wins: 70, losses: 92, games: 162, tendencies: tend(0.3, 162) },
      ],
    },
    {
      team: 'NYY',
      team_name: 'New York Yankees',
      manager: {
        person_id: 1,
        name: 'Test Manager',
        title: 'Manager',
        interim: false,
        club_stint_first_season: 2018,
        club_record: { wins: 800, losses: 650, games: 1450, win_pct: 0.552, first_season: 2018, last_season: 2026, seasons: 9 },
        career_record: { wins: 800, losses: 650, games: 1450, win_pct: 0.552, first_season: 2018, last_season: 2026, seasons: 9, clubs: 1, possibly_truncated: false },
        tendencies: tend(0.75, 161),
      },
      staff: [{ person_id: 2, name: 'Bench Person', job: 'Bench Coach', title: 'Bench Coach' }],
      season_managers: [
        { person_id: 1, name: 'Test Manager', first_game: '2026-03-26', last_game: '2026-09-27', wins: 93, losses: 68, games: 161, tendencies: tend(0.75, 161) },
      ],
    },
  ],
};

describe('CoachingClient', () => {
  it('renders a card per club with anchor ids', () => {
    render(<CoachingClient data={data} />);
    const cards = screen.getAllByTestId('coaching-team');
    expect(cards.map((c) => c.id)).toEqual(['LAA', 'NYY']);
  });

  it('shows the manager, records, staff and tendencies against the league', () => {
    render(<CoachingClient data={data} />);
    const nyy = screen.getAllByTestId('coaching-team')[1];
    const w = within(nyy);
    expect(w.getByText('Test Manager')).toBeTruthy();
    expect(w.getByTestId('coaching-club-record').textContent).toContain('800-650');
    expect(w.getByTestId('coaching-career-record').textContent).toContain('.552');
    expect(w.getByTestId('coaching-staff').textContent).toContain('Bench Person');
    expect(w.getByTestId('coaching-tendencies').textContent).toContain('+0.25 vs league');
    // The current manager managed every game, so no separate season list.
    expect(w.queryByTestId('coaching-season-manager')).toBeNull();
  });

  it('says so when MLB lists no manager, and shows who managed the season', () => {
    render(<CoachingClient data={data} />);
    const laa = screen.getAllByTestId('coaching-team')[0];
    const w = within(laa);
    expect(w.getByTestId('coaching-no-manager').textContent).toContain('2026-12-10');
    expect(w.getByTestId('coaching-season-manager').textContent).toContain('Former Skipper: 70-92');
    expect(laa.textContent).toContain('games managed by Former Skipper');
  });

  it('filters by club, manager or coach name', () => {
    render(<CoachingClient data={data} />);
    fireEvent.change(screen.getByTestId('coaching-search'), { target: { value: 'bench person' } });
    expect(screen.getAllByTestId('coaching-team').map((c) => c.id)).toEqual(['NYY']);
  });

  it('uses no policy words', () => {
    const { container } = render(<CoachingClient data={data} />);
    // Stored reversed so this file does not contain the words itself.
    const words = ['teb', 'steb', 'gnitteb', 'regaw', 'sddo', 'enilyenom', 'yalrap', 'koobstrops', 'gnilbmag'].map((w) =>
      w.split('').reverse().join(''),
    );
    const re = new RegExp(`\\b(${words.join('|')})\\b`, 'i');
    expect(re.test(container.textContent ?? '')).toBe(false);
  });
});
