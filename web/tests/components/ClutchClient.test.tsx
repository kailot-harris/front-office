/**
 * /clutch board (NFL#80): sample minimum, honest count labels, season and
 * threshold stated on the page.
 */
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import ClutchClient from '../../components/ClutchClient';
import { PlayerPanelBody } from '../../components/playerDetail/PlayerPanel';
import { buildPlayerDetail, type PlayerPayloads } from '../../components/playerDetail/playerDetailData';
import type { ClutchProfile } from '../../lib/types';
import { clutch } from '../helpers/datasets';

/**
 * The Clutch page's inspector card moved into the player panel's Clutch section
 * (front-office#285); its content is checked there.
 */
function renderClutchPanel(rows: ClutchProfile[], id: string) {
  const payloads: PlayerPayloads = { dna: null, clutch: rows, qbProfiles: null, passing: null, leaders: null, seasonLines: null, qbRosters: null };
  const detail = buildPlayerDetail(id, payloads);
  if (!detail) throw new Error(`no detail for ${id}`);
  return render(<PlayerPanelBody detail={detail} />);
}

describe('ClutchClient', () => {
  const profiles = clutch();
  const min = profiles[0].minClutchAttempts;
  // A qualified QB with a fixed sample: early in a season the file has none.
  const qualified: ClutchProfile = {
    ...profiles[0],
    playerId: 'QB-FIXED',
    playerName: 'Fixed Qualified',
    provenance: 'REAL_CURRENT_SEASON',
    clutchAttempts: min + 20,
  };

  it('names both count columns and drops the old labels', () => {
    const { container } = render(<ClutchClient initialProfiles={profiles} />);
    const headers = Array.from(container.querySelectorAll('thead th')).map((th) => th.textContent?.trim());
    expect(headers).toContain('Clutch att');
    expect(headers).toContain('Clutch dropbacks');
    expect(headers).not.toContain('Att');
    expect(container.textContent).not.toContain('Total Drops');
    const panel = renderClutchPanel([qualified], qualified.playerId);
    expect(panel.getByTestId('player-section-clutch').textContent).toContain('Baseline dropbacks');
  });

  it('states the season, week and threshold from the data', () => {
    render(<ClutchClient initialProfiles={profiles} />);
    const window = screen.getByTestId('clutch-data-window');
    expect(window.textContent).toContain(`${profiles[0].season} season`);
    expect(window.textContent).toContain(`through week ${profiles[0].throughWeek}`);
    expect(window.textContent).toContain(`≥ ${min} clutch pass attempts`);
  });

  it('never ranks a low-sample QB, even in the All view sorted by fewest attempts', () => {
    const { container } = render(<ClutchClient initialProfiles={profiles} />);
    fireEvent.click(within(container).getByText(/^All \(/));
    const attHeader = within(container).getByText('Clutch att');
    fireEvent.click(attHeader); // sort by clutch attempts, descending
    fireEvent.click(attHeader); // then ascending: low samples must still sit below every qualified QB
    const rows = Array.from(container.querySelectorAll('tbody tr'));
    expect(rows).toHaveLength(profiles.length);
    const qualifiedCount = profiles.filter((p) => p.provenance === 'REAL_CURRENT_SEASON').length;
    rows.forEach((row, i) => {
      const rank = row.querySelector('td')?.textContent;
      expect(rank).toBe(i < qualifiedCount ? String(i + 1) : '—');
    });
  });

  it('labels the metric "4th Down Conversion %" and never "4th Down Aggressiveness"', () => {
    const { container } = render(<ClutchClient initialProfiles={profiles} />);
    expect(container.textContent).toContain('4th Conv %');
    expect(container.textContent).not.toContain('4th Down Aggressiveness');
    const panel = renderClutchPanel([qualified], qualified.playerId);
    const section = panel.getByTestId('player-section-clutch');
    expect(section.textContent).toContain('4th Down Conversion %');
    expect(section.textContent).not.toContain('4th Down Aggressiveness');
  });

  it('reads fourthDownConversionRate (including null as "—") and stays backward-compatible with fourthDownAggressiveness', () => {
    const base = qualified;
    const { fourthDownAggressiveness: _legacy, fourthDownConversionRate: _conv, ...baseWithoutLegacy } = base;
    const fixtures = [
      {
        ...baseWithoutLegacy,
        playerId: 'QB-NEW-HIGH',
        playerName: 'New Format High',
        clutchEpaDelta: 0.25,
        fourthDownConversionRate: 62.5,
      },
      {
        ...baseWithoutLegacy,
        playerId: 'QB-NEW-ZERO',
        playerName: 'New Format Zero',
        clutchEpaDelta: 0.1,
        fourthDownConversionRate: 0,
      },
      {
        ...baseWithoutLegacy,
        playerId: 'QB-NEW-NULL',
        playerName: 'New Format No4th',
        clutchEpaDelta: 0.05,
        fourthDownConversionRate: null,
      },
      {
        ...baseWithoutLegacy,
        playerId: 'QB-LEGACY',
        playerName: 'Legacy Format QB',
        clutchEpaDelta: 0.01,
        fourthDownAggressiveness: 75.0,
      },
    ];

    const { container } = render(<ClutchClient initialProfiles={fixtures} />);

    const rows = Array.from(container.querySelectorAll('tbody tr'));
    expect(rows.map((r) => r.querySelector('td:last-child')?.textContent)).toEqual([
      '62.5%',
      '0.0%',
      '—',
      '75.0%',
    ]);

    // The player panel's Clutch section shows the same values: "—" for null, never "0.0%" or "50.0%".
    const expected: Record<string, string> = { 'QB-NEW-HIGH': '62.5%', 'QB-NEW-ZERO': '0.0%', 'QB-NEW-NULL': '—', 'QB-LEGACY': '75.0%' };
    for (const [id, value] of Object.entries(expected)) {
      const panel = renderClutchPanel(fixtures, id);
      const label = within(panel.getByTestId('player-section-clutch')).getByText('4th Down Conversion %');
      expect(label.nextElementSibling?.textContent).toBe(value);
      panel.unmount();
    }

    // Sorting by 4th Conv % puts Legacy Format QB (75.0%) first descending, 0.0% first ascending,
    // and keeps null at bottom in both directions.
    fireEvent.click(within(container).getByText('4th Conv %'));
    const sortedDesc = Array.from(container.querySelectorAll('tbody tr')).map(
      (r) => r.querySelector('td:last-child')?.textContent
    );
    expect(sortedDesc).toEqual(['75.0%', '62.5%', '0.0%', '—']);

    fireEvent.click(within(container).getByText('4th Conv %'));
    const sortedAsc = Array.from(container.querySelectorAll('tbody tr')).map(
      (r) => r.querySelector('td:last-child')?.textContent
    );
    expect(sortedAsc).toEqual(['0.0%', '62.5%', '75.0%', '—']);
  });
});
