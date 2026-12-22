import React from 'react';
import { describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { HotPlayersClient } from '@/components/HotPlayersClient';
import type { HotPlayer, HotPlayersPayload } from '@/lib/hotPlayersTypes';

const player = (id: string, name: string, over: Partial<HotPlayer>, pts: (number | null)[]): HotPlayer => ({
  player_id: id, player: name, team: 'BOS', position: 'G', conference: 'East', rookie: false, minutes: 30,
  last_game: '2026-12-20', earlier_games: 12, stats: { pts, stl: [1.2, 1.1, null, null, null, null, null] }, ...over,
});
const players = [
  player('1', 'Star Steady', {}, [30, 30, 3, 3, 0, 99, 1]),
  player('2', 'New Riser', { position: 'F', conference: 'West', team: 'LAL' }, [25, 12, 2.1, 0.1, 2, 90, 2]),
  player('3', 'Cold Shooter', { rookie: true, earlier_games: 4, position: 'C' }, [8, null, -0.75, null, null, 20, 3]),
  player('4', 'Unknown Status', { rookie: null }, [7, 9, -0.9, -0.6, -0.3, 10, 4]),
];
const DATA: HotPlayersPayload = {
  schema_version: 1, generated_at: '2026-12-21T00:00:00Z', season: '2026-27', through_date: '2026-12-20', default_window: 9, default_stat: 'pts',
  league_games: 300, rules: { min_minutes: 15, active_days: 14, usual_min_games: 10, min_league_games: 150 },
  stats: [{ key: 'pts', label: 'Points', scale: 'plain' }, { key: 'stl', label: 'Steals', scale: 'plain' }],
  stat_fields: ['avg', 'usual_avg', 'z', 'usual_z', 'diff', 'percentile', 'rank'],
  windows: [
    { games: 5, player_count: 4, stats: [{ key: 'pts', status: 'ranked', reliability: 0.8, diff_status: 'ranked', diff_reliability: 0.75 }, { key: 'stl', status: 'hidden', reliability: 0.4, diff_status: 'hidden', diff_reliability: null }] },
    { games: 9, player_count: 4, stats: [{ key: 'pts', status: 'ranked', reliability: 0.9, diff_status: 'early_read', diff_reliability: 0.55 }, { key: 'stl', status: 'early_read', reliability: 0.55, diff_status: 'hidden', diff_reliability: null }] },
  ],
  boards: [{ games: 5, players }, { games: 9, players }],
};
const names = () => screen.getAllByTestId('hot-player-row').map((r) => within(r).getByRole('rowheader').querySelector('a')?.textContent);
const pick = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });

describe('HotPlayersClient', () => {
  it('ranks by z-score now, with the usual level beside it', () => {
    render(<HotPlayersClient data={DATA} />);
    expect(names()).toEqual(['Star Steady', 'New Riser', 'Cold Shooter', 'Unknown Status']);
    const riser = screen.getAllByTestId('hot-player-row')[1];
    expect(riser.textContent).toContain('+2.10');
    expect(riser.textContent).toContain('+0.10');
    expect(riser.textContent).toContain('usually 12.0');
  });

  it('difference: greyed and unsortable at early read, absent when hidden', () => {
    render(<HotPlayersClient data={DATA} />);
    expect(screen.getByRole('columnheader', { name: 'Difference' })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Difference' })).toBeNull();
    cleanup();
    const hidden = { ...DATA, windows: DATA.windows.map((w) => ({ ...w, stats: w.stats.map((s) => ({ ...s, diff_status: 'hidden' as const })) })) };
    render(<HotPlayersClient data={hidden} />);
    expect(screen.queryByRole('columnheader', { name: 'Difference' })).toBeNull();
  });

  it('a difference sort falls back to the z-score where the difference does not sort', () => {
    render(<HotPlayersClient data={DATA} />);
    pick('Games', '5');
    fireEvent.click(screen.getByRole('button', { name: 'Difference' }));
    expect(names()[0]).toBe('New Riser');
    pick('Games', '9');
    expect(names()).toEqual(['Star Steady', 'New Riser', 'Cold Shooter', 'Unknown Status']);
    expect(screen.getByRole('columnheader', { name: 'Z-score now' })).toHaveAttribute('aria-sort', 'descending');
  });

  it('sorts by difference and keeps blanks last in both directions', () => {
    render(<HotPlayersClient data={DATA} />);
    pick('Games', '5');
    const button = () => screen.getByRole('button', { name: 'Difference' });
    fireEvent.click(button());
    expect(names()[0]).toBe('New Riser');
    expect(names()[3]).toBe('Cold Shooter');
    fireEvent.click(button());
    expect(names()[0]).toBe('Unknown Status');
    expect(names()[3]).toBe('Cold Shooter');
  });

  it('filters hide rows without changing rank or score', () => {
    render(<HotPlayersClient data={DATA} />);
    pick('Position', 'F');
    expect(names()).toEqual(['New Riser']);
    expect(screen.getByTestId('hot-player-row').textContent).toMatch(/^2/);
    expect(screen.getByTestId('hot-player-row').textContent).toContain('+2.10');
    pick('Conference', 'East');
    expect(screen.getByText('No players match these filters.')).toBeInTheDocument();
  });

  it('lists only known rookies, with a blank usual', () => {
    render(<HotPlayersClient data={DATA} />);
    pick('Players', 'rookies');
    expect(names()).toEqual(['Cold Shooter']);
    expect(screen.getByText('no usual yet')).toBeInTheDocument();
  });

  it('early read: by name, no scores, not sortable by value', () => {
    render(<HotPlayersClient data={DATA} />);
    pick('Stat', 'stl');
    expect(screen.getByRole('note').textContent).toContain('Early read');
    expect(names()[0]).toBe('Cold Shooter');
    expect(screen.queryByRole('button', { name: 'Z-score now' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Average' })).toBeNull();
  });

  it('hidden: says why and shows no rows', () => {
    render(<HotPlayersClient data={DATA} />);
    pick('Stat', 'stl');
    pick('Games', '5');
    expect(screen.getByRole('note').textContent).toContain('Steals over 5 games');
    expect(screen.queryAllByTestId('hot-player-row')).toHaveLength(0);
  });

  it('early in a season: opens on the longest window with players and explains an empty one', () => {
    const early = { ...DATA, windows: [DATA.windows[0], { ...DATA.windows[1], player_count: 0 }], boards: [DATA.boards[0], { games: 9, players: [] }] };
    render(<HotPlayersClient data={early} />);
    expect(screen.getByLabelText('Games')).toHaveValue('5');
    expect(names()[0]).toBe('Star Steady');
    pick('Games', '9');
    expect(screen.getByRole('note').textContent).toContain('Not enough players have played 9 games');
    expect(screen.queryByTestId('hot-players-summary')).toBeNull();
  });

  it('says so when no rookie is known yet', () => {
    const unknown = players.map((p) => ({ ...p, rookie: null }));
    render(<HotPlayersClient data={{ ...DATA, boards: [{ games: 5, players: unknown }, { games: 9, players: unknown }] }} />);
    pick('Players', 'rookies');
    expect(screen.getByText(/rookies are not listed yet/)).toBeInTheDocument();
  });

  it('before 150 league games: says when the board opens', () => {
    const waiting = { ...DATA, league_games: 42, windows: DATA.windows.map((w) => ({ ...w, player_count: 0 })), boards: DATA.boards.map((b) => ({ ...b, players: [] })) };
    render(<HotPlayersClient data={waiting} />);
    expect(screen.getByRole('status').textContent).toContain('opens after 150 league games (42 played so far)');
  });

  it('says so when the file is missing or empty', () => {
    const { rerender } = render(<HotPlayersClient data={null} />);
    expect(screen.getByRole('status').textContent).toContain('not available');
    rerender(<HotPlayersClient data={{ ...DATA, boards: [{ games: 9, players: [] }] }} />);
    expect(screen.getByRole('status').textContent).toContain('enough games');
  });
});
