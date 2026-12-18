import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { PlayersClient } from '@/components/PlayersClient';
import type { PlayerProjection, StandardScoresBlock } from '@/lib/types';
import { DATA_DIR, loadAllDatasets } from '../helpers/datasets';
import { ScoreViewProvider, SCORE_VIEW_STORAGE_KEY, type ScoreView } from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';

const { players } = loadAllDatasets();
const scores = (
  JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'projections_season_players.standard_scores.json'), 'utf-8')) as {
    standard_scores: StandardScoresBlock;
  }
).standard_scores;

/** The per-position PRA outliers, recounted from the file: |z rounded to 2 dp| >= 2. */
const expectedOutliers = players.filter(
  (p) =>
    typeof p.proj_pra_z_position === 'number' &&
    typeof p.proj_pra_percentile_position === 'number' &&
    Math.abs(Math.round(p.proj_pra_z_position * 100) / 100) >= scores.outlier_abs_z,
);

/** The table under the page's score-view provider; percentile view unless told otherwise. */
function renderPlayers(rows: PlayerProjection[] = players, view: ScoreView = 'percentile') {
  const { container } = render(
    <ScoreViewProvider initialView={view}>
      <ScoreViewSwitcher />
      <PlayersClient players={rows} scores={scores} />
    </ScoreViewProvider>,
  );
  const table = container.querySelector('table');
  if (!table) throw new Error('PlayersClient rendered without a <table>');
  return { container, table: table as HTMLTableElement };
}

/**
 * Luka Doncic and 19 other players, for tests that look at one player's row. Every live
 * PRA cell carries its own <style> blocks and tooltip, so all 330 rows take about 1 s per
 * render here and 10-19 s on the shared CI host, against the 15 s limit (front-office#444).
 */
const luka = players.find((p) => p.player_name === 'Luka Doncic')!;
const lukaRows = [luka, ...players.filter((p) => p !== luka).slice(0, 19)];

/**
 * Tests that check counts or text across every player still render all 330 rows. They
 * get more time than the default 15 s, because on the shared CI host one such render
 * took up to 19 s while other jobs ran (front-office#444). They are not skipped.
 */
const FULL_TABLE_TIMEOUT_MS = 45000;

describe('PlayersClient renders', () => {
  it('mounts on real dataset and displays player counts', () => {
    render(<PlayersClient players={players} />);
    expect(screen.getByText(/Active Rotation Pool/i)).toBeInTheDocument();
  });

  it('never prints NaN or undefined', () => {
    const { container } = renderPlayers();
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  }, FULL_TABLE_TIMEOUT_MS);

  it('filters by search input', () => {
    const { table } = renderPlayers(lukaRows);
    const searchInput = screen.getByPlaceholderText(/search player/i);
    fireEvent.change(searchInput, { target: { value: 'Doncic' } });
    expect(table.textContent).toContain('Luka Doncic');
  });

  it('filters by position', () => {
    const { table, container } = renderPlayers(lukaRows);
    // querySelectorAll, not getAllByRole: every PRA cell is a tooltip button now (330 rows).
    const posButtons = Array.from(container.querySelectorAll('button'));
    const guardBtn = posButtons.find((b) => b.textContent?.trim() === 'Guard (G)');
    if (guardBtn) {
      fireEvent.click(guardBtn);
      expect(table.textContent).toContain('G');
    }
  });

  it('toggles the outlier-only filter to the per-position PRA rule (|z| >= 2)', () => {
    const { table } = renderPlayers();
    expect(expectedOutliers.length).toBeGreaterThan(0);
    expect(screen.getByTestId('players-outlier-count')).toHaveTextContent(`${expectedOutliers.length} Players`);
    const outlierBtn = screen.getByText('Outliers Only (|z| ≥ 2)').closest('button')!;
    expect(outlierBtn).toHaveAttribute('aria-pressed', 'false');
    fireEvent.click(outlierBtn);
    expect(outlierBtn).toHaveAttribute('aria-pressed', 'true');
    const rows = table.querySelectorAll('tbody tr');
    expect(rows).toHaveLength(expectedOutliers.length);
    // Every remaining row carries the shared marker, named in words.
    for (const row of Array.from(rows)) {
      expect(within(row as HTMLElement).getByRole('img', { name: /^Outlier: \d\.\d standard deviations (above|below) other (guards|forwards|centers)$/ })).toBeInTheDocument();
    }
  }, FULL_TABLE_TIMEOUT_MS);

  it('shows the PRA value with its projected position percentile, not the old z-score or pill', () => {
    const { table } = renderPlayers(lukaRows);
    const header = screen.getByTestId('players-pra-percentile-header');
    expect(header).toHaveTextContent(`Projected percentile among players at the same position (G, F or C), ${scores.season}`);
    expect(table.textContent).not.toMatch(/OUTLIER|PRA z-score|\|z\| > 2\.0|Normal/);
    fireEvent.change(screen.getByPlaceholderText(/search player/i), { target: { value: 'Luka Doncic' } });
    const cell = within(table).getByTestId('players-pra');
    expect(cell).toHaveAttribute('data-state', 'ranked');
    expect(cell).toHaveTextContent(luka.proj_pra!.toFixed(1));
    expect(cell).toHaveTextContent('projected');
    const guardPeers = scores.stats.proj_pra.peer_groups.position?.G;
    expect(guardPeers).toBeGreaterThan(0);
    const tip = within(table).getByTestId('players-pra-tooltip');
    expect(tip).toHaveTextContent(
      new RegExp(`^.*\\(projected\\)Projected: higher than \\d+% of guards \\(${guardPeers} qualified, ${scores.season}\\)\\.`),
    );
    expect(tip).toHaveTextContent('(square-root scale)');
    expect(tip).toHaveTextContent('League: ');
  });

  it('keeps the raw PTS/REB/AST values formatted as before', () => {
    const { table } = renderPlayers(lukaRows);
    fireEvent.change(screen.getByPlaceholderText(/search player/i), { target: { value: 'Luka Doncic' } });
    const cells = Array.from(table.querySelectorAll('tbody tr')[0].querySelectorAll('td')).map((td) => td.textContent);
    expect(cells).toContain(luka.proj_pts.toFixed(1));
    expect(cells).toContain(luka.proj_reb.toFixed(1));
    expect(cells).toContain(luka.proj_ast.toFixed(1));
  });

  it('sorts by the PRA percentile with nulls last in both directions', () => {
    const rows: PlayerProjection[] = [
      { ...players[0], player_id: 'a', player_name: 'Null Player', proj_pra_percentile_position: null },
      { ...players[1], player_id: 'b', player_name: 'Low Player', proj_pra_percentile_position: 10 },
      { ...players[2], player_id: 'c', player_name: 'High Player', proj_pra_percentile_position: 90 },
    ];
    const { table } = renderPlayers(rows);
    const header = screen.getByTestId('players-pra-percentile-header');
    const order = () => Array.from(table.querySelectorAll('tbody tr')).map((r) => r.querySelector('td:nth-child(2) > div')?.textContent);
    fireEvent.click(header);
    expect(header).toHaveAttribute('aria-sort', 'descending');
    expect(order()).toEqual(['High Player', 'Low Player', 'Null Player']);
    fireEvent.click(header);
    expect(header).toHaveAttribute('aria-sort', 'ascending');
    expect(order()).toEqual(['Low Player', 'High Player', 'Null Player']);
  });

  it('raw view (default) has the columns, values and PRA z-score tint as before, with the marker instead of the pill', () => {
    const { table, container } = renderPlayers(lukaRows, 'raw');
    const headers = Array.from(table.querySelectorAll('thead th')).map((th) => th.textContent?.trim());
    expect(headers).toEqual(['Rank', 'Player', 'Team', 'Pos', 'Games', 'MPG', 'PTS/G', 'REB/G', 'AST/G', 'PRA z-score', 'Status / Outlier']);
    expect(container.querySelectorAll('[role="tooltip"]')).toHaveLength(0);
    expect(container.querySelectorAll('.fo-ss-cell')).toHaveLength(0);
    expect(table.textContent).not.toMatch(/OUTLIER|\|z\| > 2\.0/);
    fireEvent.change(screen.getByPlaceholderText(/search player/i), { target: { value: 'Luka Doncic' } });
    const zCell = within(table).getByTestId('players-pra-zscore-cell');
    expect(zCell).toHaveTextContent(`+${luka.pra_zscore.toFixed(2)}`);
    expect(zCell.querySelector('span')).toHaveClass('text-rose-400');
    const status = within(table).getByTestId('players-status-cell');
    expect(within(status).getByRole('img', { name: /^Outlier: \d\.\d standard deviations (above|below) other players league-wide in projected (points|rebounds|assists)$/ })).toBeInTheDocument();
    // The page-level marker CSS is the only <style>: no tooltip or cell styles in raw view.
    expect(container.querySelectorAll('style')).toHaveLength(1);
  });

  it('raw view: a non-outlier reads "Normal"; the count and filter keep the old is_outlier set', () => {
    const rawOutliers = players.filter((p) => p.is_outlier);
    expect(rawOutliers.length).not.toBe(expectedOutliers.length);
    const { table } = renderPlayers(players, 'raw');
    expect(screen.getByTestId('players-outlier-count')).toHaveTextContent(`${rawOutliers.length} Players`);
    fireEvent.click(screen.getByText('Outliers Only (|z| ≥ 2)').closest('button')!);
    expect(table.querySelectorAll('tbody tr')).toHaveLength(rawOutliers.length);
    fireEvent.click(screen.getByText('Outliers Only (|z| ≥ 2)').closest('button')!);
    const normal = players.find((p) => !p.is_outlier)!;
    fireEvent.change(screen.getByPlaceholderText(/search player/i), { target: { value: normal.player_name } });
    expect(within(table).getAllByTestId('players-status-cell')[0]).toHaveTextContent('Normal');
  }, FULL_TABLE_TIMEOUT_MS);

  it('percentile view: the count and filter use the per-position PRA rule', () => {
    const { table } = renderPlayers(players, 'percentile');
    expect(screen.getByTestId('players-outlier-count')).toHaveTextContent(`${expectedOutliers.length} Players`);
    fireEvent.click(screen.getByText('Outliers Only (|z| ≥ 2)').closest('button')!);
    expect(table.querySelectorAll('tbody tr')).toHaveLength(expectedOutliers.length);
  }, FULL_TABLE_TIMEOUT_MS);


  it('z view shows the raw PRA with its position z, the same tooltip and marker', () => {
    const { table } = renderPlayers(lukaRows, 'z');
    expect(screen.getByTestId('players-pra-z-header')).toHaveTextContent('projected z-score vs position');
    fireEvent.change(screen.getByPlaceholderText(/search player/i), { target: { value: 'Luka Doncic' } });
    const cell = within(table).getByTestId('players-pra');
    expect(cell).toHaveAttribute('data-view', 'z');
    expect(cell).toHaveTextContent(`${luka.proj_pra!.toFixed(1)} · z +${luka.proj_pra_z_position!.toFixed(2)}`);
    expect(within(cell).getByRole('img', { name: /^Outlier: .* other guards$/ })).toBeInTheDocument();
    expect(within(table).getByTestId('players-pra-tooltip')).toHaveTextContent(`z = +${luka.proj_pra_z_position!.toFixed(2)}`);
  });

  it('z view sorts the PRA column by the position z with nulls last', () => {
    const rows: PlayerProjection[] = [
      { ...players[0], player_id: 'a', player_name: 'Null Player', proj_pra_z_position: null },
      { ...players[1], player_id: 'b', player_name: 'Low Player', proj_pra_z_position: -1.5 },
      { ...players[2], player_id: 'c', player_name: 'High Player', proj_pra_z_position: 2.5 },
    ];
    const { table } = renderPlayers(rows, 'z');
    const header = screen.getByTestId('players-pra-z-header');
    const order = () => Array.from(table.querySelectorAll('tbody tr')).map((r) => r.querySelector('td:nth-child(2) > div')?.textContent);
    fireEvent.click(header);
    expect(order()).toEqual(['High Player', 'Low Player', 'Null Player']);
    fireEvent.click(header);
    expect(order()).toEqual(['Low Player', 'High Player', 'Null Player']);
  });

  it('the switcher changes the view and remembers it in localStorage', () => {
    window.localStorage.removeItem(SCORE_VIEW_STORAGE_KEY);
    // 20 rows, not all 330: this test checks the switcher and the column header,
    // and each view change re-renders every row. With the full table it took 9-11 s
    // of its 15 s limit on CI and timed out on a busy host (front-office#444).
    renderPlayers(players.slice(0, 20), 'raw');
    const group = screen.getByRole('group', { name: 'Show' });
    const raw = within(group).getByRole('radio', { name: 'Raw' });
    expect(raw).toBeChecked();
    fireEvent.click(within(group).getByRole('radio', { name: 'z-score' }));
    expect(window.localStorage.getItem(SCORE_VIEW_STORAGE_KEY)).toBe('z');
    expect(screen.getByTestId('players-pra-z-header')).toBeInTheDocument();
    fireEvent.click(within(group).getByRole('radio', { name: 'Percentile' }));
    expect(window.localStorage.getItem(SCORE_VIEW_STORAGE_KEY)).toBe('percentile');
    expect(screen.getByTestId('players-pra-percentile-header')).toBeInTheDocument();
    window.localStorage.removeItem(SCORE_VIEW_STORAGE_KEY);
  });

  it('without the block, the raw view still marks the old is_outlier set', () => {
    render(<PlayersClient players={players} />);
    const rawOutliers = players.filter((p) => p.is_outlier).length;
    expect(screen.getByTestId('players-outlier-count')).toHaveTextContent(`${rawOutliers} Players`);
  });
});
