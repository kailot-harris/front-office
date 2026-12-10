/**
 * My Teams (front-office#315, MT-4): nothing changes for a visitor who follows no teams.
 *
 * Renders every view that got the followed-team highlight or a followed-first team
 * picker, with empty storage, from the real published data, and compares the markup
 * with snapshots recorded from the code BEFORE My Teams was wired in (the snapshot
 * files under __snapshots__/my-teams-no-follow/ were written by this same test run
 * against the pre-change components and must not be regenerated to make it pass).
 * It also asserts no followed class, attribute, mark, picker group or style appears.
 *
 * Deliberately imports nothing from components/myTeams, so it ran unchanged against
 * the pre-change code.
 */
import fs from 'fs';
import path from 'path';
import React from 'react';
import { describe, it, expect, beforeEach } from 'vitest';
import { render, fireEvent, screen } from '@testing-library/react';
import { StandingsClient } from '@/components/StandingsClient';
import { VariantsClient } from '@/components/VariantsClient';
import { CapSheetClient } from '@/components/CapSheetClient';
import { CoachesClient } from '@/components/CoachesClient';
import { MatchupsClient } from '@/components/MatchupsClient';
import { PlayersClient } from '@/components/PlayersClient';
import { ClutchClient } from '@/components/ClutchClient';
import { PlayoffSeriesClient } from '@/components/PlayoffSeriesClient';

const DATA = path.resolve(__dirname, '../../public/data');
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const read = (f: string): any => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf-8'));
const snap = (name: string) => `./__snapshots__/my-teams-no-follow/${name}.html`;

function assertNoFollowedMarkup(html: string) {
  expect(html).not.toContain('fo-followed');
  expect(html).not.toContain('data-followed');
  expect(html).not.toContain('followed-mark');
  expect(html).not.toContain('followed-teams-group');
  expect(html).not.toContain('Your teams');
}

beforeEach(() => {
  window.localStorage.clear();
});

describe('My Teams: no followed teams means no change', () => {
  it('standings table', async () => {
    const { container } = render(<StandingsClient teams={read('projections_season_teams.json')} initialTab="table" />);
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('standings-table'));
  });

  it('standings box-whisker chart', async () => {
    const { container } = render(<StandingsClient teams={read('projections_season_teams.json')} initialTab="visualizer" />);
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('standings-visualizer'));
  });

  it('model variants divergence table', async () => {
    const { container } = render(
      <VariantsClient
        teams={read('projections_season_teams.json')}
        metadata={read('projections_models_metadata.json')}
        variantComparison={read('variant_comparison.json')}
      />,
    );
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('variants'));
  });

  it('payroll & cap team cards', async () => {
    const { container } = render(<CapSheetClient initialData={read('cba_cap_sheet.json')} />);
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('cap-sheet'));
  });

  it('coaching list, ATO scatter and coach picker', async () => {
    const { container } = render(<CoachesClient initialData={read('coaching_metrics.json')} />);
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('coaches-list'));
    fireEvent.click(screen.getByRole('button', { name: /ATO Tactical Scatter/ }));
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('coaches-scatter'));
  });

  it('matchups table', async () => {
    const { container } = render(<MatchupsClient data={read('matchups_slates.json')} />);
    fireEvent.click(screen.getByRole('button', { name: /^Table$/ }));
    assertNoFollowedMarkup(container.innerHTML);
    await expect(container.innerHTML).toMatchFileSnapshot(snap('matchups-table'));
  });

  it('team pickers: players, clutch, playoff simulator', async () => {
    const players = render(<PlayersClient players={read('projections_season_players.json')} />);
    const teamSelect = players.getAllByRole('combobox', { name: 'Team' })[0];
    assertNoFollowedMarkup(teamSelect.outerHTML);
    await expect(teamSelect.outerHTML).toMatchFileSnapshot(snap('picker-players'));
    players.unmount();

    const clutchRaw = read('clutch_leverage_metrics.json');
    const profiles = Array.isArray(clutchRaw) ? clutchRaw : clutchRaw.profiles ?? clutchRaw.players;
    const clutch = render(<ClutchClient initialProfiles={profiles} />);
    const clutchSelect = clutch.getAllByRole('combobox', { name: 'Team' })[0];
    assertNoFollowedMarkup(clutchSelect.outerHTML);
    await expect(clutchSelect.outerHTML).toMatchFileSnapshot(snap('picker-clutch'));
    clutch.unmount();

    const series = render(<PlayoffSeriesClient catalog={read('playoff_series_matchups.json')} />);
    for (const name of ['Team A', 'Team B']) {
      const sel = series.getByRole('combobox', { name });
      assertNoFollowedMarkup(sel.outerHTML);
      await expect(sel.outerHTML).toMatchFileSnapshot(snap(`picker-series-${name === 'Team A' ? 'a' : 'b'}`));
    }
  });
});
