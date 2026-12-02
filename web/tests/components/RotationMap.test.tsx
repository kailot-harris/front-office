/**
 * Rotation map and game selector (NBA_analytics#300): season view, game view
 * and the missing-data state. The test-only fixture is fed to the component
 * directly; app code never reads it. There is no component-level axe tool in
 * this repo, so accessibility is checked through roles and accessible names
 * here and with axe in tests/e2e/rotations.spec.ts.
 */
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { RotationMap, minuteLabel } from '@/components/rotations/RotationMap';
import { RotationTeamShell } from '@/components/rotations/RotationTeamShell';
import { ROTATION_DATA_MISSING_MESSAGE } from '@/lib/rotationsConfig';
import type { RotationMapFile } from '@/lib/types';
import nykMap from '../fixtures/rotations/nyk_map.json';

const map = nykMap as RotationMapFile;
const noOt: RotationMapFile = {
  ...map,
  players: map.players.map((p) => ({ ...p, ot_share: null })),
  games: map.games.filter((g) => g.periods === 4),
};

const headerCells = () => within(screen.getByTestId('rotation-map-table')).getAllByRole('columnheader');
const selector = () => screen.getByRole('combobox', { name: 'Show' });

describe('RotationMap season view', () => {
  it('has a row per player and 48 minute columns plus one OT column when the team played overtime', () => {
    render(<RotationMap map={map} />);
    expect(screen.getByTestId('rotation-map-table')).toHaveAttribute('data-view', 'season');
    expect(screen.getAllByTestId('rotation-map-row')).toHaveLength(map.players.length);
    // Player column + 48 minutes + OT.
    expect(headerCells()).toHaveLength(1 + 48 + 1);
    expect(screen.getByRole('columnheader', { name: /overtime, all periods/ })).toBeInTheDocument();
    for (const p of map.players) {
      expect(screen.getByRole('rowheader', { name: p.player_name })).toBeInTheDocument();
    }
  });

  it('omits the OT column when ot_share is null', () => {
    render(<RotationMap map={noOt} />);
    expect(headerCells()).toHaveLength(1 + 48);
    expect(screen.queryByRole('columnheader', { name: /overtime/ })).toBeNull();
    expect(screen.queryByRole('cell', { name: /overtime/ })).toBeNull();
  });

  it('labels each cell with player, minute and share as a percent', () => {
    render(<RotationMap map={map} />);
    expect(screen.getByRole('cell', { name: 'Test Forward Four, minute 7, on court in 83% of games' })).toBeInTheDocument();
    expect(screen.getByRole('cell', { name: 'Test Bench Six, minute 1, on court in 0% of games' })).toBeInTheDocument();
    expect(screen.getByRole('cell', { name: 'Test Guard One, overtime, on court for 100% of overtime minutes' })).toBeInTheDocument();
    // Every data cell has a label: 7 players x 49 columns.
    expect(screen.getAllByRole('cell', { name: /, (minute \d+|overtime), on court/ })).toHaveLength(7 * 49);
  });

  it('shows a legend with values and a caption describing the view', () => {
    render(<RotationMap map={map} />);
    const legend = screen.getByTestId('rotation-map-legend');
    expect(legend).toHaveTextContent('0%25%50%75%100%');
    expect(screen.getByText('Share of games on court')).toBeInTheDocument();
    expect(screen.getByTestId('rotation-map-table').querySelector('caption')).toHaveTextContent(/2026-27 season/);
    expect(screen.queryByTestId('rotation-map-margin')).toBeNull();
  });

  it('puts the grid in a keyboard-focusable labelled region', () => {
    render(<RotationMap map={map} />);
    const region = screen.getByRole('region', { name: 'NYK rotation map grid' });
    expect(region).toHaveAttribute('tabindex', '0');
  });
});

describe('RotationMap game view', () => {
  it('lists the season and every game in a labelled selector', () => {
    render(<RotationMap map={map} />);
    const options = within(selector()).getAllByRole('option').map((o) => o.textContent);
    expect(options).toEqual([
      'Season 2026-27 (2 games)',
      '2026-11-03 vs BOS (W +5)',
      '2026-11-07 at LAL (W +2)',
    ]);
  });

  it('switching games changes the cells and shows that game margin', () => {
    render(<RotationMap map={map} />);
    fireEvent.change(selector(), { target: { value: '900000001' } });
    expect(screen.getByTestId('rotation-map-table')).toHaveAttribute('data-view', 'game');
    expect(headerCells()).toHaveLength(1 + 48);
    expect(screen.getByRole('cell', { name: 'Test Forward Four, minute 8, on court for 0% of the minute' })).toBeInTheDocument();
    expect(screen.getByRole('cell', { name: 'Test Forward Four, minute 7, on court for 67% of the minute' })).toBeInTheDocument();
    const margin = screen.getByTestId('rotation-map-margin');
    expect(within(margin).getAllByRole('cell')).toHaveLength(48);
    expect(within(margin).getByRole('cell', { name: 'Margin after minute 48: +5' })).toBeInTheDocument();
    expect(screen.getByTestId('rotation-map-final')).toHaveTextContent('Final margin +5 (NYK minus BOS).');
    expect(screen.getByText('Share of the minute on court')).toBeInTheDocument();

    fireEvent.change(selector(), { target: { value: '900000002' } });
    // Overtime game: 53 minute columns, overtime minutes labelled per period.
    expect(headerCells()).toHaveLength(1 + 53);
    expect(screen.getByRole('cell', { name: 'Test Forward Four, minute 8, on court for 100% of the minute' })).toBeInTheDocument();
    expect(screen.getByRole('cell', { name: 'Test Bench Six, OT1 minute 1, on court for 0% of the minute' })).toBeInTheDocument();
    const margin2 = screen.getByTestId('rotation-map-margin');
    expect(within(margin2).getAllByRole('cell')).toHaveLength(53);
    expect(within(margin2).getByRole('cell', { name: 'Margin after OT1 minute 5: +2' })).toBeInTheDocument();
    expect(screen.getByTestId('rotation-map-final')).toHaveTextContent('Final margin +2 (NYK minus LAL).');

    fireEvent.change(selector(), { target: { value: 'season' } });
    expect(screen.getByTestId('rotation-map-table')).toHaveAttribute('data-view', 'season');
    expect(screen.queryByTestId('rotation-map-margin')).toBeNull();
  });

  it('labels overtime minutes by period', () => {
    expect(minuteLabel(48)).toBe('minute 48');
    expect(minuteLabel(49)).toBe('OT1 minute 1');
    expect(minuteLabel(54)).toBe('OT2 minute 1');
  });
});

describe('RotationMap missing data', () => {
  it('shows the not-published message and no grid or selector without a map file', () => {
    render(<RotationMap map={null} />);
    expect(screen.getByText(ROTATION_DATA_MISSING_MESSAGE)).toBeInTheDocument();
    expect(screen.queryByRole('table')).toBeNull();
    expect(screen.queryByRole('combobox')).toBeNull();
  });

  it('renders inside the map slot of the team page shell', () => {
    const { rerender } = render(<RotationTeamShell team="NYK" cards={null} map={null} />);
    const slot = screen.getByRole('region', { name: 'Rotation map' });
    expect(within(slot).getByText(ROTATION_DATA_MISSING_MESSAGE)).toBeInTheDocument();

    rerender(<RotationTeamShell team="NYK" cards={null} map={map} />);
    const filled = screen.getByRole('region', { name: 'Rotation map' });
    expect(within(filled).getByTestId('rotation-map-table')).toBeInTheDocument();
    expect(within(filled).queryByText(ROTATION_DATA_MISSING_MESSAGE)).toBeNull();
  });
});
