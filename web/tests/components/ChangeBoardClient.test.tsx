import React from 'react';
import { describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { ChangeBoardClient } from '@/components/ChangeBoardClient';
import type { ChangeBoardPayload, ChangeRow } from '@/lib/changeBoardTypes';

// CLAUDE.md "Betting-term policy" banned list plus the page-text words this page avoids.
const BANNED_RE = /\b(spreads?|wagers?|stakes?|bets?|betting|betting odds|odds-on|gambling|moneylines?|parlays?|sportsbooks?|bookmakers?|vig|vigorish|over\/under|american_odds|decimal_odds|fractional_odds|market_odds|implied_probability|because|breakout)\b/i;

const row = (id: string, name: string, over: Partial<ChangeRow>): ChangeRow => ({
  id, name, team: 'BOS', position: 'G', conference: 'East', rookie: false,
  earlier36: 20.1, recent36: 25.4, change36: 5.3, min_earlier: 30.2, min_recent: 33.5,
  since: '2026-12-02', games_since: 12, ...over,
});
const STATS = [
  { key: 'pra' as const, label: 'Pts + reb + ast' },
  { key: 'pts' as const, label: 'Points' },
];
const DATA: ChangeBoardPayload = {
  season: '2026-27', generated_at: '2026-12-22T00:00:00Z', through_date: '2026-12-21', league_games: 435, date_display: 'date',
  rules: { min_minutes: 15, active_days: 14, earlier_min_games: 10, min_league_games: 150, q: 0.1, windows: [9, 18] },
  windows: [
    { n: 9, stats: STATS.map((s) => ({ ...s, tested: 200, improved: [], slumped: [] })) },
    {
      n: 18,
      stats: [
        {
          ...STATS[0], tested: 80,
          improved: [
            row('1', 'Big Riser', {}),
            row('2', 'West Forward', { position: 'F', conference: 'West', team: 'LAL', change36: 3.1 }),
            row('3', 'Young Rookie', { position: 'C', rookie: true, since: null, games_since: null, change36: 2.2 }),
          ],
          slumped: [row('4', 'Cold Guard', { change36: -4.2, recent36: 16, earlier36: 20.2, games_since: 1 })],
        },
        { ...STATS[1], tested: 80, improved: [], slumped: [] },
      ],
    },
  ],
};
const names = (list: string) => within(screen.getByRole('region', { name: `${list} table` })).getAllByTestId('change-row').map((r) => within(r).getByRole('rowheader').querySelector('a')?.textContent);
const pick = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });

describe('ChangeBoardClient', () => {
  it('opens on 18 games and pts + reb + ast, with two lists and the columns', () => {
    render(<ChangeBoardClient data={DATA} />);
    expect(screen.getByLabelText('Games')).toHaveValue('18');
    expect(screen.getByLabelText('Stat')).toHaveValue('pra');
    expect(names('Improved')).toEqual(['Big Riser', 'West Forward', 'Young Rookie']);
    expect(names('Slumped')).toEqual(['Cold Guard']);
    const table = screen.getByRole('region', { name: 'Improved table' });
    for (const h of ['Player', 'Team', 'Earlier /36', 'Recent /36', 'Change /36', 'Since (est.)', 'Min/game (earlier → recent)']) {
      expect(within(table).getByRole('columnheader', { name: h })).toBeInTheDocument();
    }
    const first = within(table).getAllByTestId('change-row')[0].textContent!;
    expect(first).toContain('20.1');
    expect(first).toContain('25.4');
    expect(first).toContain('+5.3');
    expect(first).toContain('30.2 → 33.5');
  });

  it('shows the estimated start date only, with games since, and a dash when none', () => {
    render(<ChangeBoardClient data={DATA} />);
    const rows = within(screen.getByRole('region', { name: 'Improved table' })).getAllByTestId('change-row');
    expect(rows[0].textContent).toContain('Dec 2');
    expect(rows[0].textContent).toContain('12 games');
    expect(rows[0].textContent).not.toMatch(/\bto\b/);
    expect(rows[2].textContent).toContain('–');
    expect(within(screen.getByRole('region', { name: 'Slumped table' })).getByTestId('change-row').textContent).toContain('1 game');
    expect(within(screen.getByRole('region', { name: 'Slumped table' })).getByTestId('change-row').textContent).toContain('−4.2');
  });

  it('says plainly when both lists are empty (the spec sentence)', () => {
    render(<ChangeBoardClient data={DATA} />);
    pick('Stat', 'pts');
    const notes = screen.getAllByRole('note').map((n) => n.textContent);
    expect(notes).toEqual(Array(2).fill("No player's points per minute changed by more than chance explains over the last 18 games."));
    pick('Games', '9');
    expect(screen.getAllByRole('note')[0].textContent).toBe("No player's points per minute changed by more than chance explains over the last 9 games.");
  });

  it('when only one list is empty, that list says rose or fell, never that nobody changed', () => {
    const only = (improved: ChangeRow[], slumped: ChangeRow[]): ChangeBoardPayload => ({
      ...DATA,
      windows: [DATA.windows[0], { n: 18, stats: [{ ...DATA.windows[1].stats[0], improved, slumped }, DATA.windows[1].stats[1]] }],
    });
    const notes = () => screen.getAllByRole('note').map((n) => n.textContent);
    render(<ChangeBoardClient data={only(DATA.windows[1].stats[0].improved, [])} />);
    expect(notes()).toEqual(["No player's pts + reb + ast per minute fell by more than chance explains over the last 18 games."]);
    expect(names('Improved')).toHaveLength(3);
    cleanup();
    render(<ChangeBoardClient data={only([], DATA.windows[1].stats[0].slumped)} />);
    expect(notes()).toEqual(["No player's pts + reb + ast per minute rose by more than chance explains over the last 18 games."]);
    expect(notes().join(' ')).not.toContain('changed');
  });

  it('says who was checked, with the games rule and the minutes rule for both stretches', () => {
    render(<ChangeBoardClient data={DATA} />);
    const summary = screen.getByTestId('change-summary').textContent!;
    expect(summary).toContain('80 players were checked');
    expect(summary).toContain('at least 28 games');
    expect(summary).toContain('averaged 15 or more minutes a game both in their earlier games and in the last 18');
    expect(summary).toContain('played in the last 14 days');
    pick('Games', '9');
    expect(screen.getByTestId('change-summary').textContent).toContain('at least 19 games');
  });

  it('filters hide rows; a filtered-out list says so rather than claiming no change', () => {
    render(<ChangeBoardClient data={DATA} />);
    pick('Position', 'F');
    expect(names('Improved')).toEqual(['West Forward']);
    expect(screen.getByText('No players match these filters.')).toBeInTheDocument();
    cleanup();
    render(<ChangeBoardClient data={DATA} />);
    pick('Conference', 'East');
    expect(names('Improved')).toEqual(['Big Riser', 'Young Rookie']);
    pick('Players', 'rookies');
    expect(names('Improved')).toEqual(['Young Rookie']);
    expect(screen.getByTestId('change-summary').textContent).toContain('1 player shown');
  });

  it('stacks the lists on phones and puts them side by side on wide screens', () => {
    const { container } = render(<ChangeBoardClient data={DATA} />);
    const grid = container.querySelector('[class~="grid-cols-1"][class~="2xl:grid-cols-2"]');
    expect(grid).not.toBeNull();
    expect(grid!.querySelectorAll('section')).toHaveLength(2);
  });

  it('before 150 league games: says when the board opens', () => {
    const waiting = { ...DATA, league_games: 42, through_date: null };
    render(<ChangeBoardClient data={waiting} />);
    expect(screen.getByRole('status').textContent).toContain('the board opens after 150 league games (42 played so far)');
    expect(screen.queryAllByTestId('change-row')).toHaveLength(0);
  });

  it('says so when the file is missing', () => {
    render(<ChangeBoardClient data={null} />);
    expect(screen.getByRole('status').textContent).toContain('not available');
  });

  it('uses no betting terms in the page text', () => {
    const { container } = render(<ChangeBoardClient data={DATA} />);
    expect(container.textContent).not.toMatch(BANNED_RE);
    expect('odds, playoff odds, log_odds, favorite, favorites, upset, upsets, juice').not.toMatch(BANNED_RE);
  });
});
