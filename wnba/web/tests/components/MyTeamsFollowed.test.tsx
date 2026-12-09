/**
 * My Teams (front-office#315, MT-4): a followed WNBA team is highlighted in the
 * standings table and chart, the hub team tables and the ATO team scatter, and is
 * listed first in team pickers. Storage holds `fo-teams` as the shared code writes it.
 * The no-follow side (markup unchanged) is MyTeamsNoFollow.test.tsx.
 */
import fs from 'fs';
import path from 'path';
import React from 'react';
import { describe, it, expect, beforeEach } from 'vitest';
import { render, fireEvent, screen, within, act } from '@testing-library/react';
import { StandingsClient } from '@/components/StandingsClient';
import { VariantsClient } from '@/components/VariantsClient';
import { CapSheetClient } from '@/components/CapSheetClient';
import { CoachesClient } from '@/components/CoachesClient';
import { MatchupsClient } from '@/components/MatchupsClient';
import { PlayersClient } from '@/components/PlayersClient';
import { PlayoffSeriesClient } from '@/components/PlayoffSeriesClient';
import { followedFirst } from '@/components/myTeams/wnbaMyTeams';
import { serializeMyTeams, writeMyTeams, FO_TEAMS_KEY } from '@/components/fo-shared/myTeams';

const DATA = path.resolve(__dirname, '../../public/data');
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const read = (f: string): any => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf-8'));

// LV is followed in WNBA; NY is followed only in the NBA, so it must NOT be marked here.
const FOLLOWED = serializeMyTeams([
  { sport: 'wnba', team: 'LV' },
  { sport: 'nba', team: 'NY' },
]);

beforeEach(() => {
  window.localStorage.clear();
  window.localStorage.setItem(FO_TEAMS_KEY, FOLLOWED);
});

const followedRows = (root: HTMLElement) => Array.from(root.querySelectorAll('[data-followed="true"]'));

describe('My Teams: followed team highlight', () => {
  it('standings table marks the followed row (class, attribute, star with text)', () => {
    const { container } = render(<StandingsClient teams={read('projections_season_teams.json')} initialTab="table" />);
    const rows = followedRows(container);
    expect(rows).toHaveLength(1);
    expect(rows[0].tagName).toBe('TR');
    expect(rows[0]).toHaveClass('fo-followed');
    expect(rows[0].textContent).toContain('LV');
    expect(within(rows[0] as HTMLElement).getByTestId('followed-mark')).toHaveTextContent('Followed');
    expect(container.querySelector('style')?.textContent).toContain('.fo-followed');
  });

  it('removes the mark when the team is unfollowed in another part of the page', () => {
    const { container } = render(<StandingsClient teams={read('projections_season_teams.json')} initialTab="table" />);
    expect(followedRows(container)).toHaveLength(1);
    act(() => {
      writeMyTeams([]);
    });
    expect(followedRows(container)).toHaveLength(0);
    expect(container.innerHTML).not.toContain('fo-followed');
  });

  it('standings box-whisker chart marks the followed team row', () => {
    const teams = read('projections_season_teams.json');
    const { container } = render(<StandingsClient teams={teams} initialTab="visualizer" />);
    const lv = teams.find((t: { team: string }) => t.team === 'LV');
    const shown = lv.ensemble_playoff_prob >= 0.4;
    const rows = followedRows(container);
    expect(rows).toHaveLength(shown ? 1 : 0);
    if (shown) expect(rows[0].textContent).toContain('LV');
  });

  it('model variants divergence table', () => {
    const { container } = render(
      <VariantsClient
        teams={read('projections_season_teams.json')}
        metadata={read('projections_models_metadata.json')}
        variantComparison={read('variant_comparison.json')}
      />,
    );
    const rows = followedRows(container);
    expect(rows).toHaveLength(1);
    expect(rows[0].textContent).toContain('LV');
  });

  it('payroll & cap team cards', () => {
    const { container } = render(<CapSheetClient initialData={read('cba_cap_sheet.json')} />);
    const rows = followedRows(container);
    expect(rows).toHaveLength(1);
    expect(rows[0].textContent).toContain('Las Vegas Aces');
    expect(within(rows[0] as HTMLElement).getByTestId('followed-mark')).toBeInTheDocument();
  });

  it('coaching list, ATO team scatter point, and followed-first coach picker', () => {
    const coaches = read('coaching_metrics.json');
    const { container } = render(<CoachesClient initialData={coaches} />);
    const rows = followedRows(container);
    expect(rows).toHaveLength(1);
    expect(rows[0].textContent).toContain('LV');

    fireEvent.click(screen.getByRole('button', { name: /ATO Tactical Scatter/ }));
    const points = Array.from(container.querySelectorAll('svg g[data-followed="true"]'));
    expect(points).toHaveLength(1);
    const halo = points[0].querySelectorAll('circle');
    const ring = halo[halo.length - 1];
    expect(Number(ring.getAttribute('r'))).toBeCloseTo(14 * 1.6);
    expect(ring.getAttribute('stroke')).toBe('var(--fo-text)');

    fireEvent.click(screen.getByRole('button', { name: /Talent-to-Wins Bridge/ }));
    const pills = screen.getByText('Select Head Coach:').parentElement!.querySelectorAll('button');
    expect(pills[0].textContent).toContain('LV');
    expect(within(pills[0]).getByTestId('followed-mark')).toBeInTheDocument();
  });

  it('matchups table marks games with the followed team', () => {
    const data = read('matchups_slates.json');
    const { container } = render(<MatchupsClient data={data} />);
    fireEvent.click(screen.getByRole('button', { name: /^Table$/ }));
    const rows = Array.from(container.querySelectorAll('tr[data-testid="matchup-row"]'));
    expect(rows.length).toBeGreaterThan(0);
    for (const r of rows) {
      const hasLv = r.querySelector('[data-team-link="LV"]') !== null;
      expect(r.getAttribute('data-followed') === 'true').toBe(hasLv);
    }
  });

  it('team pickers list followed teams first, in a "Your teams" group', () => {
    const players = render(<PlayersClient players={read('projections_season_players.json')} />);
    const sel = players.getAllByRole('combobox', { name: 'Team' })[0] as HTMLSelectElement;
    expect(sel.options[0].value).toBe('All');
    expect(sel.options[1].value).toBe('LV');
    expect((sel.options[1].parentElement as HTMLOptGroupElement).label).toBe('Your teams');
    expect(Array.from(sel.options).filter((o) => o.value === 'LV')).toHaveLength(1);
    players.unmount();

    const series = render(<PlayoffSeriesClient catalog={read('playoff_series_matchups.json')} />);
    for (const name of ['Team A', 'Team B']) {
      const s = series.getByRole('combobox', { name }) as HTMLSelectElement;
      expect(s.options[0].value).toBe('LV');
      expect(s.options.length).toBe(Object.keys(read('playoff_series_matchups.json').teams).length);
    }
  });

  it('followedFirst keeps each group in order and returns the input when nothing is followed', () => {
    const list = ['ATL', 'LV', 'NY', 'SEA'];
    const f = (t: string | null | undefined) => t === 'NY' || t === 'SEA';
    expect(followedFirst(list, (t) => t, f)).toEqual(['NY', 'SEA', 'ATL', 'LV']);
    expect(followedFirst(list, (t) => t, () => false)).toBe(list);
  });
});
