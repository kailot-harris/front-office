import React from 'react';
import { describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { NbaFlowStats } from '@/components/flow/NbaFlowStats';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';
import type { FlowArchive, FlowPlay } from '@/lib/flow/nbaFlow';

type Who = [id: string, name: string, side: 'home' | 'away'];

function sub(order: number, who: Who[]): FlowPlay {
  return {
    order,
    period: 1,
    clockSec: 700,
    wallclock: null,
    homeScore: 0,
    awayScore: 0,
    side: 'home',
    type: 'Substitution',
    text: 'sub',
    scoring: false,
    athleteIds: who.map(([id]) => id),
    homeWp: null,
    nba: {
      points: 0,
      shooting: false,
      pointsAttempted: null,
      athleteNames: who.map(([, n]) => n),
      athleteSides: who.map(([, , s]) => s),
    },
  };
}

const archive: FlowArchive = {
  schemaVersion: 1,
  sport: 'nba',
  gameId: '401900002',
  season: 2027,
  date: '2026-12-04',
  generatedAt: '2026-12-05T12:00:00.000Z',
  status: 'final',
  home: { id: '1', abbr: 'HOM', name: 'Home', score: 100 },
  away: { id: '2', abbr: 'AWY', name: 'Away', score: 90 },
  periods: 4,
  wpInputs: { margin: null, sigma: null },
  plays: [sub(0, [['h1', 'Home Guard', 'home'], ['a1', 'Away Wing', 'away']])],
};

describe('NBA flow stat lines: player names (NBA_analytics#536)', () => {
  it('links each name to the player page with the athlete id when no panel host is mounted', () => {
    render(<NbaFlowStats archive={archive} index={0} />);
    const row = within(screen.getByTestId('flow-stats-HOM'));
    const link = row.getByRole('link', { name: 'Home Guard' });
    expect(link).toHaveAttribute('data-player-open', 'h1');
    expect(link.getAttribute('href')).toMatch(/\/players\/?\?player=h1$/);
    expect(within(screen.getByTestId('flow-stats-AWY')).getByRole('link', { name: 'Away Wing' })).toHaveAttribute('data-player-open', 'a1');
  });

  it('opens the player panel from the keyboard under a host, and keeps the name as the row header', async () => {
    const open = vi.fn();
    render(
      <PlayerDetailHost detail={{ target: null, open, close: () => {} }}>
        <NbaFlowStats archive={archive} index={0} />
      </PlayerDetailHost>,
    );
    const btn = screen.getByRole('button', { name: 'Home Guard' });
    expect(btn.closest('th')).toHaveAttribute('scope', 'row');
    btn.focus();
    await userEvent.keyboard('{Enter}');
    expect(open).toHaveBeenCalledWith({ kind: 'player', id: 'h1' });
  });

  it('leaves the team total row as plain text', () => {
    render(<NbaFlowStats archive={archive} index={0} />);
    expect(screen.getAllByText('Team')).toHaveLength(2);
    expect(screen.queryByRole('link', { name: 'Team' })).toBeNull();
  });
});
