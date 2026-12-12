/**
 * Players hub score views (front-office#384, WNBA port of NBA_analytics#475), against the
 * published files: the projections table, the league leader cards and the player panel.
 *
 * - Raw (default): the page as before the switcher, except that the shared outlier marker
 *   replaces the rose OUTLIER pill and "|z| > 2.0" (owner, 2026-12-11, as NBA), on the same
 *   set (is_outlier). No percentile, z, early-read text or tooltip.
 * - Percentile / z-score: the published position percentile or z beside the value, the
 *   shared outlier marker on the per-position projected PRA rule, early reads greyed.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { PlayersClient } from '@/components/PlayersClient';
import { LeagueLeadersPanel } from '@/components/LeagueLeadersPanel';
import { PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import { SCORE_VIEW_LAUNCH, ScoreViewProvider, scoreViewLaunched, type ScoreView } from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';
import { buildPlayerDetail, PLAYER_PAYLOADS, type PlayerPayloads } from '@/components/playerDetail/playerDetailData';
import { isProjectionPraOutlier } from '@/lib/standardScoreDisplay';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { PlayerProjection } from '@/lib/types';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

const read = (file: string) => JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf8'));
const PLAYERS: PlayerProjection[] = read('projections_season_players.json');
const SCORES: StandardScoresBlock = read('projections_season_players.standard_scores.json').standard_scores;
const LEADERS: PlayerLeadersPayload = read('player_leaders.json');
const WILSON = PLAYERS.find((p) => p.player_name === "A'ja Wilson")!;

// The switcher test stores a view; a stored view wins over initialView after mount.
afterEach(() => window.localStorage.clear());

const inView = (view: ScoreView, ui: React.ReactElement) => (
  <ScoreViewProvider initialView={view} launch={null}>{ui}</ScoreViewProvider>
);

// 221 rows each render: allow more than the default 5 s on a busy machine.
describe('PlayersClient: raw view unchanged', { timeout: 30_000 }, () => {
  it('renders the same table with or without the provider and the block', () => {
    const plain = render(<PlayersClient players={PLAYERS} />);
    const before = plain.container.innerHTML;
    plain.unmount();
    const withScores = render(inView('raw', <PlayersClient players={PLAYERS} scores={SCORES} />));
    // The provider renders the marker CSS once instead of once per marker; without the
    // style tags the table is identical.
    const noStyles = (h: string) => h.replace(/<style>[\s\S]*?<\/style>/g, '');
    expect(noStyles(withScores.container.innerHTML)).toBe(noStyles(before));
  });

  it('shows the shared marker on today\'s outlier set, with the stat and league comparison in its label', () => {
    const { container } = render(inView('raw', <PlayersClient players={PLAYERS} scores={SCORES} />));
    const outliers = PLAYERS.filter((p) => p.is_outlier);
    expect(outliers.length).toBeGreaterThan(0);
    expect(screen.getByText('Statistical Outliers (|z| ≥ 2)')).toBeInTheDocument();
    expect(screen.getByTestId('players-outlier-count')).toHaveTextContent(`${outliers.length} Players`);
    expect(screen.getByText('Projected points, rebounds or assists, against all players')).toBeInTheDocument();
    // Name cell and status cell each carry the marker; the old pill and |z| > 2.0 text are gone.
    expect(screen.getAllByTestId('outlier-marker')).toHaveLength(outliers.length * 2);
    expect(screen.queryByText('OUTLIER')).toBeNull();
    expect(screen.queryByText(/\|z\| > 2\.0/)).toBeNull();
    const row = screen.getByText(outliers[0].player_name).closest('tr')!;
    const label = within(row).getAllByTestId('outlier-marker')[0].getAttribute('aria-label');
    expect(label).toMatch(/^Outlier: \d+\.\d standard deviations (above|below) other players league-wide in projected (points|rebounds|assists)$/);
    expect(screen.getByText('PRA z-score')).toBeInTheDocument();
    expect(screen.getByText('Status / Outlier')).toBeInTheDocument();
    expect(container.querySelector('.fo-ss-cell, [data-testid="players-pra-cell"]')).toBeNull();
  });
});

// 221 rows each render: allow more than the default 5 s on a busy machine.
describe('PlayersClient: percentile and z views', { timeout: 30_000 }, () => {
  it('percentile view: PRA column with the projected position percentile, per-position outliers', () => {
    render(inView('percentile', <PlayersClient players={PLAYERS} scores={SCORES} />));
    expect(screen.queryByText('Status / Outlier')).toBeNull();
    expect(screen.queryByText('OUTLIER')).toBeNull();
    expect(screen.getByTestId('players-pra-percentile-header')).toHaveAttribute(
      'title',
      'Projected percentile among players at the same position (G, F or C), 2026',
    );
    const expected = PLAYERS.filter((p) => isProjectionPraOutlier(p, SCORES)).length;
    expect(screen.getByTestId('players-outlier-count')).toHaveTextContent(`${expected} Players`);
    expect(screen.getAllByTestId('players-pra-cell')).toHaveLength(PLAYERS.length);
    const row = screen.getByText(WILSON.player_name).closest('tr')!;
    const cell = within(row).getByTestId('players-pra-cell');
    expect(cell).toHaveTextContent(WILSON.proj_pra!.toFixed(1));
    expect(cell).toHaveTextContent('98th');
    expect(cell).toHaveTextContent('projected');
    expect(cell.querySelector('.fo-outlier')).not.toBeNull();
  });

  it('z view: the position z beside the value, and the outlier filter uses the PRA rule', async () => {
    render(inView('z', <PlayersClient players={PLAYERS} scores={SCORES} />));
    const row = screen.getByText(WILSON.player_name).closest('tr')!;
    expect(within(row).getByTestId('players-pra-cell')).toHaveTextContent(`z +${WILSON.proj_pra_z_position!.toFixed(2)}`);
    await userEvent.click(screen.getByRole('button', { name: /Outliers Only/ }));
    const expected = PLAYERS.filter((p) => isProjectionPraOutlier(p, SCORES)).length;
    expect(screen.getAllByTestId('players-pra-cell')).toHaveLength(expected);
  });

  it('switching back to raw restores the old table', async () => {
    render(
      <ScoreViewProvider launch={null}>
        <ScoreViewSwitcher />
        <PlayersClient players={PLAYERS} scores={SCORES} />
      </ScoreViewProvider>,
    );
    await userEvent.click(screen.getByRole('radio', { name: 'Percentile' }));
    expect(screen.queryAllByTestId('players-status-cell')).toHaveLength(0);
    await userEvent.click(screen.getByRole('radio', { name: 'Raw' }));
    const marked = screen.getAllByTestId('players-status-cell').filter((c) => c.querySelector('.fo-outlier'));
    expect(marked.length).toBe(PLAYERS.filter((p) => p.is_outlier).length);
  });
});

describe('launch gate (SCORE_VIEW_LAUNCH)', { timeout: 30_000 }, () => {
  it('with a future launch date: no switcher, the raw page with per-marker styles, and a stored view is ignored', () => {
    window.localStorage.setItem('fo:score-view', 'percentile');
    const plain = render(<PlayersClient players={PLAYERS} />);
    const before = plain.container.innerHTML;
    plain.unmount();
    const { container } = render(
      <ScoreViewProvider launch="2999-01-01T00:00:00Z">
        <ScoreViewSwitcher />
        <PlayersClient players={PLAYERS} scores={SCORES} />
      </ScoreViewProvider>,
    );
    expect(screen.queryByTestId('score-view-switcher')).toBeNull();
    expect(container.innerHTML).toBe(before);
    expect(screen.getAllByTestId('outlier-marker')).toHaveLength(PLAYERS.filter((p) => p.is_outlier).length * 2);
  });

  it('there is no launch date: the views are live now', () => {
    expect(SCORE_VIEW_LAUNCH).toBeNull();
    expect(scoreViewLaunched(0)).toBe(true);
    const launch = '2026-12-16T00:00:00-05:00';
    expect(scoreViewLaunched(Date.parse('2026-12-15T23:59:59-05:00'), launch)).toBe(false);
    expect(scoreViewLaunched(Date.parse(launch), launch)).toBe(true);
    expect(scoreViewLaunched(0, null)).toBe(true);
  });
});

describe('LeagueLeadersPanel score views', () => {
  it('raw: identical to the panel without a provider', () => {
    const plain = render(<LeagueLeadersPanel data={LEADERS} />);
    const before = plain.container.innerHTML;
    plain.unmount();
    const raw = render(inView('raw', <LeagueLeadersPanel data={LEADERS} />));
    expect(raw.container.innerHTML.replace(/^<style>[\s\S]*?<\/style>/, '')).toBe(before);
    expect(screen.queryByTestId('leader-percentile-note')).toBeNull();
    expect(screen.queryAllByTestId('leader-early-read')).toHaveLength(0);
  });

  it('percentile: ranked cards show the position percentile, early reads are greyed', () => {
    render(inView('percentile', <LeagueLeadersPanel data={LEADERS} />));
    expect(screen.getByTestId('leader-percentile-note')).toHaveTextContent(
      'percentile among players at the same position (G, F or C), 2026',
    );
    const pts = screen.getByTestId('leader-card-pts');
    expect(pts).toHaveAttribute('data-score-status', 'ranked');
    expect(within(pts).getAllByTestId('leader-percentile')[0]).toHaveTextContent('98th');
    const fg = screen.getByTestId('leader-card-fg_pct');
    expect(fg).toHaveAttribute('data-score-status', 'early_read');
    expect(within(fg).getAllByTestId('leader-early-read').length).toBeGreaterThan(0);
    const hidden = screen.getByTestId('leader-card-fg3_pct');
    expect(hidden).toHaveAttribute('data-score-status', 'hidden');
    expect(within(hidden).queryAllByTestId(/leader-(percentile|z|early-read)$/)).toHaveLength(0);
  });

  it('z: the position z with the shared marker at |z| >= 2', () => {
    render(inView('z', <LeagueLeadersPanel data={LEADERS} />));
    const pts = screen.getByTestId('leader-card-pts');
    const top = LEADERS.cards.find((c) => c.key === 'pts')!.leaders.all[0];
    expect(within(pts).getAllByTestId('leader-z')[0]).toHaveTextContent(`z +${top.z_position!.toFixed(2)}`);
    expect(pts.querySelector('.fo-outlier')).not.toBeNull();
  });
});

describe('PlayerPanel rating section', () => {
  const payloads: PlayerPayloads = {
    projections: PLAYERS,
    dna: read(PLAYER_PAYLOADS.dna),
    clutch: read(PLAYER_PAYLOADS.clutch),
    defense: read(PLAYER_PAYLOADS.defense),
    shotsIndex: read(PLAYER_PAYLOADS.shotsIndex),
    projectionScores: SCORES,
  };
  const detail = buildPlayerDetail(WILSON.player_id, payloads)!;

  it('raw: the shared marker beside the projection and in the status line, no percentile table', () => {
    expect(WILSON.is_outlier).toBe(true);
    render(inView('raw', <PlayerPanelBody detail={detail} />));
    expect(screen.getAllByTestId('outlier-marker')).toHaveLength(2);
    expect(screen.getByTestId('player-panel-status').querySelector('.fo-outlier')).not.toBeNull();
    expect(screen.queryByText(/OUTLIER|\|z\| > 2\.0/)).toBeNull();
    expect(screen.queryByTestId('player-projection-percentiles')).toBeNull();
  });

  it('percentile: projected PTS, REB, AST and PRA with their position percentiles', () => {
    render(inView('percentile', <PlayerPanelBody detail={detail} />));
    const table = screen.getByTestId('player-projection-percentiles');
    expect(within(table).getAllByRole('row')).toHaveLength(5);
    expect(within(table).getByTestId('player-panel-proj_pra')).toHaveTextContent(WILSON.proj_pra!.toFixed(1));
    expect(screen.queryByTestId('player-panel-status')).toBeNull();
  });

  it('reads the projection block from the sidecar payload', () => {
    expect(detail.projectionScores?.stats.proj_pra.basis).toBe('projection');
  });
});
