/**
 * Season Win Probability Added section on /players (front-office#400), against the real
 * player_wpa.json plus a copy with a published sample minimum: the owner's reliability
 * rule (no player rows without a minimum), the withheld note with this season's
 * split-half agreement, the team table that adds up, and no betting words.
 */
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { WpaSeasonSection } from '../../components/wpa/WpaSeasonSection';
import { WPA_DISPLAY_BARS, formatWins, rankedWpaRows, wpaTeamRows, type PlayerWpaFile } from '../../lib/wpaTypes';
import { PLAYER_WPA_FILE, REPO_WEB_ROOT, loadRaw } from '../helpers/datasets';

const DATA = loadRaw(PLAYER_WPA_FILE) as PlayerWpaFile;

describe('WpaSeasonSection', () => {
  it('withholds player values while the file publishes no sample minimum, and says why', () => {
    const data: PlayerWpaFile = { ...DATA, reliability: { ...DATA.reliability, sample_minimum: null } };
    render(<WpaSeasonSection data={data} />);
    const note = screen.getByTestId('wpa-withheld');
    expect(note).toHaveTextContent('Player values are withheld for now.');
    expect(note).toHaveTextContent(String(WPA_DISPLAY_BARS.ranked));
    expect(note).toHaveTextContent(String(WPA_DISPLAY_BARS.early_read));
    const r = data.reliability.split_half_agreement;
    expect(screen.getByTestId('wpa-agreement')).toHaveTextContent(r === null ? 'N/A' : r.toFixed(2));
    expect(screen.queryByTestId('wpa-table')).toBeNull();
    expect(screen.queryAllByTestId('wpa-row')).toHaveLength(0);
  });

  it('renders the real file under the rule: no player row unless a minimum is published', () => {
    render(<WpaSeasonSection data={DATA} />);
    expect(screen.getByRole('heading', { name: `Win probability added, ${DATA.season}` })).toBeInTheDocument();
    expect(screen.queryAllByTestId('wpa-row')).toHaveLength(rankedWpaRows(DATA).length);
    expect(screen.queryByTestId('wpa-withheld') !== null).toBe(DATA.reliability.sample_minimum === null);
  });

  it('shows one team row per team, highest season change first, parts adding up', () => {
    render(<WpaSeasonSection data={DATA} />);
    const rows = screen.getAllByTestId('wpa-team-row');
    const expected = wpaTeamRows(DATA);
    expect(rows).toHaveLength(DATA.teams.length);
    expected.forEach((t, i) => {
      const cells = within(rows[i]).getAllByRole('cell').map((c) => c.textContent);
      expect(cells[0]).toBe(t.team);
      expect(cells[2]).toBe(formatWins(t.wp_change));
      expect(Math.abs(t.credited + t.unattributed - t.wp_change)).toBeLessThan(1e-9);
    });
    for (let i = 1; i < expected.length; i++) expect(expected[i - 1].wp_change).toBeGreaterThanOrEqual(expected[i].wp_change);
  });

  it('ranks players at or above a published minimum, by total, and filters by team', async () => {
    const min = 50;
    // Fixed players on both sides of the minimum: in week 1 nobody in the file has reached it.
    const player = (name: string, team: string, sample: number, total: number) => ({
      ...DATA.players[0],
      player_id: name,
      player_name: name,
      team,
      sample_count: sample,
      wpa_total: total,
    });
    const players = [
      player('Below Minimum', 'KC', min - 1, 9),
      player('At Minimum', 'KC', min, 0.4),
      player('Over Minimum', 'BUF', min + 30, 1.2),
      player('Second Chief', 'KC', min + 5, 0.1),
    ];
    const data: PlayerWpaFile = { ...DATA, players, reliability: { ...DATA.reliability, sample_minimum: min } };
    const eligible = players.filter((p) => (p.sample_count ?? 0) >= min);
    render(<WpaSeasonSection data={data} />);
    expect(screen.queryByTestId('wpa-withheld')).toBeNull();
    const rows = screen.getAllByTestId('wpa-row');
    expect(rows).toHaveLength(eligible.length);
    const top = [...eligible].sort((a, b) => b.wpa_total - a.wpa_total)[0];
    expect(rows[0]).toHaveTextContent(top.player_name);
    expect(rows[0]).toHaveTextContent(formatWins(top.wpa_total));

    const team = top.team;
    await userEvent.selectOptions(screen.getByLabelText('Filter win probability added by team'), team);
    const filtered = screen.getAllByTestId('wpa-row');
    expect(filtered).toHaveLength(eligible.filter((p) => p.team === team).length);
    for (const r of filtered) expect(within(r).getAllByRole('cell')[2]).toHaveTextContent(team);
  });

  it('shows an unavailable note when the file cannot be read', () => {
    render(<WpaSeasonSection data={null} />);
    expect(screen.getByTestId('wpa-season')).toHaveTextContent('could not be read');
  });

  it('keeps the display bars equal to config.R', () => {
    const config = fs.readFileSync(path.join(REPO_WEB_ROOT, '..', 'config.R'), 'utf-8');
    const bar = (name: string) => Number(new RegExp(`^${name}\\s*<-\\s*([0-9.]+)`, 'm').exec(config)?.[1]);
    expect(bar('WPA_RELIABILITY_RANKED')).toBe(WPA_DISPLAY_BARS.ranked);
    expect(bar('WPA_RELIABILITY_EARLY_READ')).toBe(WPA_DISPLAY_BARS.early_read);
  });

  it('uses no betting words', () => {
    const { container } = render(<WpaSeasonSection data={{ ...DATA, reliability: { ...DATA.reliability, sample_minimum: 50 } }} />);
    const text = (container.textContent ?? '').toLowerCase();
    for (const w of ['bet', 'bets', 'betting', 'wager', 'moneyline', 'parlay', 'sportsbook', 'bookmaker', 'vig', 'vigorish', 'spread', 'spreads', 'gambling', 'over/under']) {
      expect(text).not.toMatch(new RegExp(`(^|[^a-z])${w.replace('/', '\\/')}([^a-z]|$)`));
    }
  });
});
