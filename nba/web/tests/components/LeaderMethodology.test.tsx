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
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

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

  // Needs a schema-2 file with windows; skipped while the committed file is schema 1.
  // PLAYER_LEADERS_FILE: run against another written file (e.g. a schema-2 build in a temp folder).
  const LEADERS_FILE = JSON.parse(
    fs.readFileSync(process.env.PLAYER_LEADERS_FILE ?? path.join(process.cwd(), 'public', 'data', 'player_leaders.json'), 'utf8'),
  ) as PlayerLeadersPayload;
  describe.skipIf(!LEADERS_FILE.windows || !LEADERS_FILE.methods.windows)('section 10: recent games (leaders windows)', () => {
    const leaders = LEADERS_FILE;
    const windowsData = {
      methods: leaders.methods.windows!,
      windows: leaders.windows!,
      cards: leaders.cards.map((c) => ({ key: c.key, label: c.label })),
    };
    const STATUS: Record<string, string> = { ranked: 'Ranked', early_read: 'Early read', hidden: 'Hidden', pending_335: 'Hidden' };

    it('renders a table of the six stats x three windows from the window cards', () => {
      render(<LeaderMethodology data={DATA} windows={windowsData} />);
      const section = screen.getByRole('region', { name: /Recent games/ });
      const table = within(section).getByTestId('windows-table');
      const keys = Object.keys(leaders.windows!.find((w) => w.cards)!.cards!);
      expect(keys).toHaveLength(6);
      expect(within(table).getAllByRole('row')).toHaveLength(keys.length + 1);
      for (const w of leaders.windows!) {
        expect(within(table).getByRole('columnheader', { name: new RegExp(`Last ${w.games} games`) })).toBeInTheDocument();
        for (const key of keys) {
          const c = w.cards![key];
          const cell = within(table).getByTestId(`windows-cell-${key}-${w.games}`);
          expect(cell).toHaveTextContent(STATUS[c.reliability_status!]);
          expect(cell).toHaveTextContent(c.reliability!.toFixed(2));
        }
      }
      const label = leaders.cards.find((c) => c.key === 'pts')!.label;
      expect(within(table).getByTestId('windows-row-pts')).toHaveTextContent(label);
    });

    it('says the windows describe games already played, with the rules from methods.windows', () => {
      render(<LeaderMethodology data={DATA} windows={windowsData} />);
      const section = screen.getByRole('region', { name: /Recent games/ });
      const mw = leaders.methods.windows!;
      expect(section).toHaveTextContent('games already played');
      expect(section).toHaveTextContent(mw.qualifying_text);
      expect(section).toHaveTextContent(mw.opens_text);
      expect(section).toHaveTextContent(`${mw.min_minutes_per_game}+ minutes a game`);
      expect(section).toHaveTextContent(`last ${mw.active_days} days`);
      expect(section).toHaveTextContent(`${mw.opens_after_league_games} league games`);
      expect(section).toHaveTextContent(mw.ranked_bar!.toFixed(2));
      expect(section).toHaveTextContent(mw.early_read_bar!.toFixed(2));
      const text = section.textContent ?? '';
      expect(text).not.toMatch(/predict/i);
      expect(text).not.toMatch(/\bhot\b/i);
      expect(text).not.toMatch(/trend/i);
    });

    it('a waiting window shows its opening count and no figures', () => {
      const waiting = { games: 5 as const, status: 'waiting' as const, league_games: 40, opens_after_league_games: 150, through_date: null };
      const data = { ...windowsData, windows: [waiting, ...windowsData.windows.filter((w) => w.games !== 5)] };
      render(<LeaderMethodology data={DATA} windows={data} />);
      const table = screen.getByTestId('windows-table');
      expect(within(table).getByTestId('windows-cell-pts-5')).toHaveTextContent('—');
      expect(within(table).getByTestId('windows-waiting-5')).toHaveTextContent('opens after 150 league games');
    });

    it('leaves section 10 out without window data', () => {
      render(<LeaderMethodology data={DATA} />);
      expect(screen.queryByRole('region', { name: /Recent games/ })).toBeNull();
    });
  });

  it('leaves section 9 out without the blocks', () => {
    render(<LeaderMethodology data={DATA} />);
    expect(screen.queryByRole('region', { name: /9\. Percentiles/ })).toBeNull();
  });
});
