// @vitest-environment jsdom
/**
 * Game awards card (components/flow/GameAwardsCard.tsx): stays hidden until the
 * second half, then names the leaders as of the current play and the final
 * winners at the end, and says so when the game stored no win probability.
 * Lives under tests/unit/ (node project), so it sets the jsdom environment
 * itself and uses createElement (.ts file), as gameFlowTab.test.ts does.
 */
import '@testing-library/jest-dom/vitest';
import { createElement } from 'react';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { AWARD_LABELS, GameAwardsCard, NO_WINNER_MESSAGE } from '@/components/flow/GameAwardsCard';
import { AWARDS_UNAVAILABLE_MESSAGE, computeGameAwards, type GameAwards, type PlayersOnPlay, type TeamSide } from '@/lib/flow/awards';
import type { FlowArchive, FlowPlay } from '@/lib/flow/archiveSchema';

afterEach(cleanup);

function play(order: number, period: number, homeWp: number | null, side: TeamSide | null, athleteIds: string[]): FlowPlay {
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
    athleteIds,
    homeWp,
  };
}

function archiveOf(plays: FlowPlay[], homeScore = 27, awayScore = 20): FlowArchive {
  const hasWp = plays.some((p) => p.homeWp != null);
  return {
    schemaVersion: 1,
    sport: 'nfl',
    gameId: '401700001',
    season: 2026,
    date: '2026-12-04',
    generatedAt: '2026-12-05T12:00:00.000Z',
    status: 'final',
    home: { id: '1', abbr: 'HOM', name: 'Home', score: homeScore },
    away: { id: '2', abbr: 'AWY', name: 'Away', score: awayScore },
    periods: 4,
    wpInputs: hasWp ? { margin: 2.5, sigma: 13 } : { margin: null, sigma: null },
    plays,
  };
}

const SIDES: Record<string, TeamSide> = { qb: 'home', lb: 'away' };
const NAMES: Record<string, string> = { qb: 'Home Passer', lb: 'Away Rusher' };
const playersOn: PlayersOnPlay = (p) =>
  p.athleteIds.flatMap((id) => (SIDES[id] ? [{ id, name: NAMES[id], side: SIDES[id] }] : []));

/** Home gains in the third quarter; the away rusher takes some back in the fourth. */
const PLAYS = [
  play(0, 1, 0.5, 'home', []),
  play(1, 2, 0.5, 'home', []),
  play(2, 3, 0.62, 'home', ['qb']),
  play(3, 4, 0.56, 'home', ['qb', 'lb']),
];

const awardsAt = (archive: FlowArchive, index: number): GameAwards => computeGameAwards(archive, playersOn, index);

const renderCard = (archive: FlowArchive, index: number, awards?: GameAwards) =>
  render(createElement(GameAwardsCard, { archive, index, awards }));

describe('Game awards card', () => {
  it('is hidden through the first half', () => {
    const archive = archiveOf(PLAYS);
    const { container } = renderCard(archive, 1, awardsAt(archive, 1));

    expect(container).toBeEmptyDOMElement();
    expect(screen.queryByTestId('flow-awards')).toBeNull();
  });

  it('names the leaders as of the current play once the second half starts', () => {
    const archive = archiveOf(PLAYS);
    renderCard(archive, 2, awardsAt(archive, 2));

    expect(screen.getByTestId('flow-awards')).toBeInTheDocument();
    expect(screen.getByTestId('flow-awards-asof')).toHaveTextContent('As of the current play');

    const offensive = screen.getByTestId('flow-award-offensive');
    expect(offensive).toHaveTextContent(AWARD_LABELS.offensive);
    expect(offensive).toHaveTextContent('Home Passer');
    // +0.12 of win probability, written in percentage points.
    expect(offensive).toHaveTextContent('+12.0 pp');
  });

  it('shows the final winners at the end of the replay', () => {
    const archive = archiveOf(PLAYS);
    const last = archive.plays.length - 1;
    renderCard(archive, last, awardsAt(archive, last));

    expect(screen.getByTestId('flow-awards-asof')).toHaveTextContent('Final');
    // The away rusher gained on defense, but the awards name winning-team players.
    expect(screen.getByTestId('flow-award-offensive')).toHaveTextContent('Home Passer');
    expect(screen.getByTestId('flow-award-defensive')).not.toHaveTextContent('Away Rusher');
    expect(screen.getByTestId('flow-award-impact')).toHaveTextContent('Home Passer');
  });

  it('shows the message when the game stored no win probability', () => {
    const archive = archiveOf([
      play(0, 3, null, 'home', ['qb']),
      play(1, 4, null, 'home', ['qb']),
    ]);
    renderCard(archive, 1, awardsAt(archive, 1));

    expect(screen.getByTestId('flow-awards-unavailable')).toHaveTextContent(AWARDS_UNAVAILABLE_MESSAGE);
    expect(screen.queryByTestId('flow-award-offensive')).toBeNull();
  });

  it('explains a level final score instead of naming winning-team awards', () => {
    // The NFL regular season allows a tie, so this is a real archived outcome.
    const archive = archiveOf(PLAYS, 20, 20);
    const last = archive.plays.length - 1;
    renderCard(archive, last, awardsAt(archive, last));

    expect(screen.getByTestId('flow-award-offensive')).toHaveTextContent(NO_WINNER_MESSAGE);
    expect(screen.getByTestId('flow-award-impact')).not.toHaveTextContent(NO_WINNER_MESSAGE);
  });

  it('reports the awards as unavailable when no play records its participants', () => {
    // These plays carry no `nfl` block, so the NFL resolver places nobody and
    // nothing is named. The card does not guess a player's team.
    const archive = archiveOf(PLAYS);
    renderCard(archive, archive.plays.length - 1);

    expect(screen.getByTestId('flow-awards-unavailable')).toHaveTextContent(AWARDS_UNAVAILABLE_MESSAGE);
  });

  describe('player names (NFL_analytics#427)', () => {
    const last = PLAYS.length - 1;
    const renderWith = (map: ReadonlyMap<string, string> | null) => {
      const archive = archiveOf(PLAYS);
      render(createElement(GameAwardsCard, { archive, index: last, awards: awardsAt(archive, last), gsisByEspn: map }));
    };

    it('links a name that has a GSIS id, using that id (not the ESPN id)', () => {
      renderWith(new Map([['qb', '00-0033873']]));
      const name = screen.getAllByText('Home Passer')[0];
      expect(name.closest('[data-player-open]')).toHaveAttribute('data-player-open', '00-0033873');
      expect(name.closest('a')).toHaveAttribute('href', expect.stringContaining('player=00-0033873'));
    });

    it('renders a name with no match as plain text', () => {
      renderWith(new Map([['someone-else', '00-0000001']]));
      const name = screen.getAllByText('Home Passer')[0];
      expect(name.closest('[data-player-open]')).toBeNull();
      expect(name.tagName).toBe('SPAN');
    });

    it('renders plain text while the lookup has not loaded', () => {
      renderWith(null);
      expect(screen.getByTestId('flow-awards').querySelector('[data-player-open]')).toBeNull();
      expect(screen.getByTestId('flow-award-offensive')).toHaveTextContent('Home Passer');
    });
  });
});
