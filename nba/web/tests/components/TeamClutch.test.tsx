/**
 * Team clutch exposure view and team-page section (front-office#326, MB-2).
 * Read from the published momentum_board.json: possessions beside every rate,
 * net rating drawn with its interval, "not distinguishable from even" when the
 * interval includes zero, and no rank on clutch net rating.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MomentumClient } from '@/components/MomentumClient';
import { NOT_DISTINGUISHABLE, TeamClutchSection, TeamClutchView } from '@/components/TeamClutch';
import type { MomentumPayload, TeamClutchBlock } from '@/lib/momentumTypes';

const DATA: MomentumPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'),
);
const TC = DATA.team_clutch as TeamClutchBlock;

const rowEl = (team: string) => document.querySelector<HTMLElement>(`tr[data-team="${team}"]`)!;

describe('TeamClutchView', () => {
  it('shows every team for the default (season) window, with the year-over-year column', () => {
    render(<TeamClutchView block={TC} methods={DATA.methods.team_clutch} />);
    expect(document.querySelectorAll('tbody tr[data-team]')).toHaveLength(30);
    expect(screen.getByRole('button', { name: 'Season' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByText('Clutch win % vs last season')).toBeInTheDocument();
  });

  it('puts the possession count beside every rate (exposure, record, net rating)', () => {
    render(<TeamClutchView block={TC} methods={DATA.methods.team_clutch} />);
    for (const r of TC.by_window.season.rows) {
      if (r.clutch_net_rtg === null) continue;
      const cells = within(rowEl(r.team)).getAllByTestId('clutch-poss');
      expect(cells.length, r.team).toBe(3);
      for (const c of cells) expect(c.textContent).toContain(`${r.clutch_possessions!.toFixed(1)} poss.`);
    }
  });

  it('draws net rating with its interval and reads intervals that include zero in words', () => {
    render(<TeamClutchView block={TC} methods={DATA.methods.team_clutch} />);
    for (const r of TC.by_window.season.rows) {
      if (r.clutch_net_rtg === null) continue;
      const cell = within(rowEl(r.team)).getByTestId('clutch-net-rtg');
      expect(within(cell).getByTestId('clutch-interval-bar')).toBeInTheDocument();
      const reading = within(cell).getByTestId('clutch-reading').textContent;
      if (r.clutch_net_rtg_low! <= 0 && r.clutch_net_rtg_high! >= 0) expect(reading).toBe(NOT_DISTINGUISHABLE);
      else expect(reading).not.toBe(NOT_DISTINGUISHABLE);
    }
  });

  it('never shows a rank in the net rating cell', () => {
    render(<TeamClutchView block={TC} methods={DATA.methods.team_clutch} />);
    for (const cell of screen.getAllByTestId('clutch-net-rtg')) expect(cell.textContent).not.toMatch(/\b\d+(st|nd|rd|th) of\b/);
  });

  it('switches windows and drops the year-over-year column outside the season window', async () => {
    const user = userEvent.setup();
    render(<TeamClutchView block={TC} methods={DATA.methods.team_clutch} />);
    await user.click(screen.getByRole('button', { name: 'Last 5 games' }));
    expect(screen.getByRole('button', { name: 'Last 5 games' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.queryByText('Clutch win % vs last season')).toBeNull();
    const r = TC.by_window['5'].rows[0];
    expect(within(rowEl(r.team)).getByText(`${r.clutch_games} of ${r.games_played} (${(r.clutch_exposure_rate! * 100).toFixed(1)}%)`)).toBeInTheDocument();
  });
});

describe('TeamClutchView wording', () => {
  it('uses no betting terms or code identifiers in visible text', () => {
    render(<TeamClutchView block={TC} methods={DATA.methods.team_clutch} />);
    const text = document.body.textContent ?? '';
    expect(text).not.toMatch(/(odds|spread|bet|bets|betting|wager|parlay|sportsbook|moneyline)|\.R|[a-z]+_[a-z_]+/i);
  });
});

describe('MomentumClient view switch', () => {
  it('opens the board by default and switches to the clutch view', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    expect(screen.getByRole('button', { name: 'Momentum board' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.queryByTestId('team-clutch-view')).toBeNull();
    await user.click(screen.getByRole('button', { name: 'Team clutch exposure' }));
    expect(screen.getByTestId('team-clutch-view')).toBeInTheDocument();
    expect(screen.queryByTestId('momentum-scroll')).toBeNull();
  });
});

describe('TeamClutchSection (team page)', () => {
  it('shows one row per window for the team, with the interval and the year-over-year line', () => {
    const team = TC.by_window.season.rows[0].team;
    render(<TeamClutchSection team={team} block={TC} methods={DATA.methods.team_clutch} />);
    const rows = screen.getAllByTestId('team-clutch-window');
    expect(rows.map((r) => r.dataset.window)).toEqual(TC.windows);
    expect(screen.getAllByTestId('clutch-interval-bar').length).toBeGreaterThan(0);
    expect(screen.getByTestId('team-clutch-yoy')).toBeInTheDocument();
  });

  it('renders nothing for a team with no rows', () => {
    const { container } = render(<TeamClutchSection team="XXX" block={TC} />);
    expect(container).toBeEmptyDOMElement();
  });
});
