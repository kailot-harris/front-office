/**
 * /players/leaders/methodology component unit test (NBA_analytics#258),
 * against the real web/public/data/leader_methodology.json.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { LeaderMethodology } from '@/components/LeaderMethodology';
import type { LeaderMethodologyPayload } from '@/lib/leaderMethodologyTypes';
import type { PlayerLeadersWithScores } from '@/lib/standardScoreDisplay';

const DATA: LeaderMethodologyPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'leader_methodology.json'), 'utf8'),
);

describe('LeaderMethodology', () => {
  it('renders all 4 reliability charts and all 21 minimum rows', () => {
    render(<LeaderMethodology data={DATA} />);
    expect(screen.getByRole('heading', { name: /League Leaders Methodology/ })).toBeInTheDocument();
    for (const group of ['counting', 'shooting', 'rates', 'rapm']) {
      expect(screen.getByTestId(`leader-chart-${group}`)).toBeInTheDocument();
    }
    for (const m of DATA.minimums) {
      expect(screen.getByTestId(`minimum-row-${m.key}`)).toBeInTheDocument();
    }
  });

  it('toggles between Split-half r and Spearman-Brown curves', async () => {
    render(<LeaderMethodology data={DATA} />);
    const group = screen.getByRole('group', { name: 'Reliability curve mode' });
    const sbBtn = within(group).getByRole('button', { name: /Spearman-Brown/ });
    await userEvent.click(sbBtn);
    expect(sbBtn).toHaveAttribute('aria-pressed', 'true');
  });

  it('shows the defensive section: charts, crossings, never-crosses, starting-estimate test, recommended minimums, pending', () => {
    const D = DATA.defensive;
    expect(D).toBeDefined();
    render(<LeaderMethodology data={DATA} />);
    for (const group of ['deterrence_player', 'contest_player', 'deterrence_team', 'contest_team', 'rim_proxy']) {
      expect(screen.getByTestId(`leader-chart-${group}`)).toBeInTheDocument();
    }
    for (const key of Object.keys(D!.stats)) {
      expect(screen.getByTestId(`defensive-row-${key}`)).toBeInTheDocument();
      expect(screen.getByTestId(`recommended-row-${key}`)).toBeInTheDocument();
    }
    for (const p of D!.prior_test) expect(screen.getByTestId(`prior-row-${p.key}`)).toBeInTheDocument();
    expect(screen.getByText(/Recommended minimums, pending owner confirmation/)).toBeInTheDocument();
    expect(screen.getByTestId('defensive-pending')).toHaveTextContent(/front-office#338/);
    expect(screen.getByTestId('defensive-pending')).toHaveTextContent(/front-office#343/);
    expect(screen.getByTestId('defensive-prior-test')).toHaveTextContent(/never displayed/);
    expect(screen.getByTestId('defensive-run')).toHaveTextContent(D!.run === 'full' ? /Full run/ : /Reduced run/);
  });

  it('defensive toggle switches its own curves', async () => {
    render(<LeaderMethodology data={DATA} />);
    const group = screen.getByRole('group', { name: 'Defensive reliability curve mode' });
    const sbBtn = within(group).getByRole('button', { name: /Spearman-Brown/ });
    await userEvent.click(sbBtn);
    expect(sbBtn).toHaveAttribute('aria-pressed', 'true');
  });

  it('states the owner chose the minimums and shows source provenance', () => {
    render(<LeaderMethodology data={DATA} />);
    expect(screen.getByText(/owner chose each minimum/i)).toBeInTheDocument();
    expect(screen.getByText(DATA.source_commit)).toBeInTheDocument();
  });

  it('section 9 lists every stat of the published blocks with status, z type and minimum', () => {
    const leaders = JSON.parse(
      fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'player_leaders.json'), 'utf8'),
    ) as PlayerLeadersWithScores;
    const projections = JSON.parse(
      fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'projections_season_players.standard_scores.json'), 'utf8'),
    ).standard_scores;
    const block = leaders.standard_scores!;
    render(
      <LeaderMethodology
        data={DATA}
        standardScores={{ leaders: { cards: leaders.cards, block }, projections }}
      />,
    );
    const section = screen.getByRole('region', { name: /9\. Percentiles, z-scores and outliers/ });
    expect(section).toHaveTextContent('mid-rank');
    for (const words of ['standard', 'square-root scale', 'log-odds scale', 'log scale', 'rank-based']) {
      expect(section).toHaveTextContent(words);
    }
    expect(section).toHaveTextContent('fewer than 10 qualified players');
    expect(section).toHaveTextContent('0.7');
    expect(section).toHaveTextContent('0.5');
    expect(section).toHaveTextContent(`|z| ≥ ${block.outlier_abs_z}`);
    expect(within(section).getByTestId('standard-scores-projections')).toHaveTextContent('labelled projected');
    const table = within(section).getByTestId('standard-scores-table');
    const keys = [...Object.keys(block.stats), ...Object.keys(projections.stats)];
    expect(within(table).getAllByRole('row')).toHaveLength(keys.length + 1);
    for (const key of keys) expect(within(table).getByTestId(`standard-score-row-${key}`)).toBeInTheDocument();
    const pts = within(table).getByTestId('standard-score-row-pts');
    expect(pts).toHaveTextContent(`Points per game${block.stats.pts.status === 'ranked' ? 'Ranked' : ''}`);
    expect(pts).toHaveTextContent(`${block.stats.pts.sample_minimum} games played`);
    expect(within(table).getByTestId('standard-score-row-proj_pra')).toHaveTextContent('No sample gate (projection)');
  });

  it('leaves section 9 out without the blocks', () => {
    render(<LeaderMethodology data={DATA} />);
    expect(screen.queryByRole('region', { name: /9\. Percentiles/ })).toBeNull();
  });
});
