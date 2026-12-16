import React from 'react';
import { describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';
import { GameAwardsCard, AWARD_LABELS, NO_WINNER_MESSAGE } from '@/components/flow/GameAwardsCard';
import { AWARDS_UNAVAILABLE_MESSAGE } from '@/lib/flow/awards';
import type { FlowArchive, FlowPlay } from '@/lib/flow/nbaFlow';
import type { GameAwards } from '@/lib/flow/awards';

type Who = [id: string, name: string, side: 'home' | 'away' | null];

function play(order: number, period: number, homeWp: number | null, side: 'home' | 'away' | null, who: Who[]): FlowPlay {
  return {
    order,
    period,
    clockSec: 300,
    wallclock: null,
    homeScore: 0,
    awayScore: 0,
    side,
    type: 'test',
    text: 'test play',
    scoring: false,
    athleteIds: who.map(([id]) => id),
    homeWp,
    nba: {
      points: 0,
      shooting: false,
      pointsAttempted: null,
      athleteNames: who.map(([, name]) => name),
      athleteSides: who.map(([, , s]) => s),
    },
  };
}

/**
 * Four plays: one per period. Home scores in the third, the away team's defender
 * takes win probability back in the fourth, and home still wins the game.
 */
function archiveOf(plays: FlowPlay[], homeScore = 110, awayScore = 100): FlowArchive {
  const hasWp = plays.some((p) => p.homeWp != null);
  return {
    schemaVersion: 1,
    sport: 'nba',
    gameId: '401900001',
    season: 2027,
    date: '2026-12-04',
    generatedAt: '2026-12-05T12:00:00.000Z',
    status: 'final',
    home: { id: '1', abbr: 'HOM', name: 'Home', score: homeScore },
    away: { id: '2', abbr: 'AWY', name: 'Away', score: awayScore },
    periods: 4,
    wpInputs: hasWp ? { margin: 2.5, sigma: 12 } : { margin: null, sigma: null },
    plays,
  };
}

const withWp = () =>
  archiveOf([
    play(0, 1, 0.5, 'home', []),
    play(1, 2, 0.5, 'home', []),
    play(2, 3, 0.62, 'home', [['a', 'Home Scorer', 'home']]),
    play(3, 4, 0.56, 'home', [
      ['a', 'Home Scorer', 'home'],
      ['d', 'Away Stopper', 'away'],
    ]),
  ]);

describe('Game awards card', () => {
  it('is hidden through the first half', () => {
    const archive = withWp();
    const { container } = render(<GameAwardsCard archive={archive} index={1} />);

    expect(container).toBeEmptyDOMElement();
    expect(screen.queryByTestId('flow-awards')).toBeNull();
  });

  it('names the leaders as of the current play once the second half starts', () => {
    const archive = withWp();
    render(<GameAwardsCard archive={archive} index={2} />);

    expect(screen.getByTestId('flow-awards')).toBeInTheDocument();
    expect(screen.getByTestId('flow-awards-asof')).toHaveTextContent('As of the current play');

    const offensive = screen.getByTestId('flow-award-offensive');
    expect(offensive).toHaveTextContent(AWARD_LABELS.offensive);
    expect(offensive).toHaveTextContent('Home Scorer');
    // +0.12 of win probability, written in percentage points.
    expect(offensive).toHaveTextContent('+12.0 pp');
  });

  it('shows the final winners at the end of the replay, including a defensive award', () => {
    const archive = withWp();
    render(<GameAwardsCard archive={archive} index={archive.plays.length - 1} />);

    expect(screen.getByTestId('flow-awards-asof')).toHaveTextContent('Final');
    // The away stopper gained on defense, but the awards name winning-team players.
    expect(screen.getByTestId('flow-award-offensive')).toHaveTextContent('Home Scorer');
    expect(screen.getByTestId('flow-award-impact')).toHaveTextContent('Home Scorer');
    expect(screen.getByTestId('flow-award-defensive')).toHaveTextContent(AWARD_LABELS.defensive);
    expect(screen.getByTestId('flow-award-defensive')).not.toHaveTextContent('Away Stopper');
  });

  it('shows the message when the game stored no win probability', () => {
    const archive = archiveOf([
      play(0, 3, null, 'home', [['a', 'Home Scorer', 'home']]),
      play(1, 4, null, 'home', [['a', 'Home Scorer', 'home']]),
    ]);
    render(<GameAwardsCard archive={archive} index={1} />);

    expect(screen.getByTestId('flow-awards-unavailable')).toHaveTextContent(AWARDS_UNAVAILABLE_MESSAGE);
    expect(screen.queryByTestId('flow-award-offensive')).toBeNull();
  });

  it('explains a level final score instead of naming winning-team awards', () => {
    const archive = archiveOf(withWp().plays, 100, 100);
    render(<GameAwardsCard archive={archive} index={archive.plays.length - 1} />);

    expect(screen.getByTestId('flow-award-offensive')).toHaveTextContent(NO_WINNER_MESSAGE);
    expect(screen.getByTestId('flow-award-impact')).not.toHaveTextContent(NO_WINNER_MESSAGE);
  });
});

describe('Game awards card: player names (NBA_analytics#536)', () => {
  it('links each name to the player page with the athlete id when no panel host is mounted', () => {
    const archive = withWp();
    render(<GameAwardsCard archive={archive} index={archive.plays.length - 1} />);
    const link = within(screen.getByTestId('flow-award-offensive')).getByRole('link', { name: 'Home Scorer' });
    expect(link).toHaveAttribute('data-player-open', 'a');
    expect(link.getAttribute('href')).toMatch(/\/players\/?\?player=a$/);
  });

  it('opens the player panel from the keyboard under a host', async () => {
    const open = vi.fn();
    const archive = withWp();
    render(
      <PlayerDetailHost detail={{ target: null, open, close: () => {} }}>
        <GameAwardsCard archive={archive} index={archive.plays.length - 1} />
      </PlayerDetailHost>,
    );
    const btn = within(screen.getByTestId('flow-award-impact')).getByRole('button', { name: 'Home Scorer' });
    btn.focus();
    expect(btn).toHaveFocus();
    await userEvent.keyboard('{Enter}');
    expect(open).toHaveBeenCalledWith({ kind: 'player', id: 'a' });
    await userEvent.keyboard(' ');
    expect(open).toHaveBeenCalledTimes(2);
  });

  it('shows plain text for a leader with no id', () => {
    const archive = withWp();
    const awards: GameAwards = {
      available: true,
      winningSide: 'home',
      offensive: { value: 0.1, players: [{ id: '', name: 'Unmatched Player', side: 'home', offense: 0.1, defense: 0, net: 0.1 }] },
      defensive: null,
      impact: null,
    };
    render(<GameAwardsCard archive={archive} index={archive.plays.length - 1} awards={awards} />);
    expect(screen.getByText('Unmatched Player')).toBeInTheDocument();
    expect(screen.queryByRole('link')).toBeNull();
    expect(screen.queryByRole('button')).toBeNull();
  });
});
