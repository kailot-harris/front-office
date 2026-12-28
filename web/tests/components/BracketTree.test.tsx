/** NFL_analytics#507: the drawn bracket says what each slot is, in words, in every state. */
import { afterEach, describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { BracketTree } from '@/components/postseason/BracketTree';
import { PostseasonClient } from '@/components/postseason/PostseasonClient';
import { buildBracket } from '@/lib/postseason/bracket';
import type { LiveGame } from '@/lib/live/espnAdapter';
import { bracketSet, field, game, postseason } from '../helpers/bracketFixtures';

const BANNED = /\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambling)\b|over\/under/i;
const wcAll = (['AFC', 'NFC'] as const).flatMap((c) => [game('WC', c, 7, 2), game('WC', c, 6, 3), game('WC', c, 5, 4)]);
const slots = () => screen.getAllByTestId('bracket-slot');
const statuses = () => slots().map((s) => s.getAttribute('data-status'));

afterEach(() => vi.restoreAllMocks());

describe('not set: the projected field', () => {
  const show = () => render(<PostseasonClient data={postseason([])} projectedField={field()} eventIds={{}} />);
  it('replaces the empty message with the projected bracket, and lists no games', () => {
    show();
    expect(screen.queryByTestId('postseason-empty')).toBeNull();
    expect(screen.queryByTestId('postseason-summary')).toBeNull();
    expect(screen.queryAllByTestId('postseason-game')).toHaveLength(0);
    expect(screen.getByRole('heading', { name: 'Projected bracket' })).toBeTruthy();
    expect(slots()).toHaveLength(15);
    expect(statuses().filter((s) => s === 'projected')).toHaveLength(8);
  });
  it('labels projected slots with playoff probability and never a win probability', () => {
    show();
    for (const s of slots().filter((x) => x.getAttribute('data-status') === 'projected')) {
      expect(s.textContent).toMatch(/^Projected.*Playoff prob\./);
    }
    expect(screen.getByTestId('bracket').textContent).not.toMatch(/win prob/i);
    expect(screen.getByTestId('bracket-key').textContent).toBe('Projected from the standingsNot set yet');
  });
  it('explains ties, seed order, who is next out and how old the standings are', () => {
    show();
    const notes = screen.getByTestId('bracket-notes');
    expect(notes.textContent).toMatch(/Next out\. AFC: CLE 49%\. NFC: WAS 16%, GB 3%\./);
    expect(notes.textContent).toMatch(/MIN and SEA are both 10-5\. NFL tiebreakers put MIN ahead\./);
    expect(notes.textContent).toMatch(/DET \(11-3\) is behind NYG \(8-5-1\)/);
    expect(notes.textContent).toMatch(/Standings as of December 27, 4:25 AM ET\./);
    expect(within(notes).getByRole('link', { name: 'Open the Playoff Simulator' }).getAttribute('href')).toBe('/playoffs');
  });
  it('gives each round a named list and each club its full name', () => {
    show();
    expect(within(screen.getByRole('list', { name: 'AFC wild card round' })).getAllByRole('listitem')).toHaveLength(4);
    expect(within(screen.getByRole('list', { name: 'NFC divisional round' })).getAllByRole('listitem')).toHaveLength(2);
    expect(screen.getByRole('link', { name: 'Seattle Seahawks' })).toBeTruthy();
  });
  it('keeps the empty message when there is no projected field', () => {
    render(<PostseasonClient data={postseason([])} projectedField={{ ...field(), status: 'not_available', conferences: [] }} eventIds={{}} />);
    expect(screen.getByTestId('postseason-empty')).toBeTruthy();
    expect(screen.queryByTestId('bracket')).toBeNull();
  });
});

describe('scheduled and final games', () => {
  it('partly set: scheduled and projected slots carry different words', () => {
    render(<PostseasonClient data={postseason(wcAll.slice(0, 3))} projectedField={field()} eventIds={{}} />);
    const afc = within(screen.getByTestId('bracket-AFC')).getAllByTestId('bracket-slot');
    expect(afc.map((s) => s.getAttribute('data-status'))).toEqual(['scheduled', 'scheduled', 'scheduled', 'scheduled', 'open', 'open', 'open']);
    expect(afc[1].textContent).toMatch(/^Sat 4:30 PMWin prob\./);
    expect(afc[1].textContent).toMatch(/39%.*61%/);
    expect(afc[4].textContent).toMatch(/Buffalo Bills.*home.*hosts the lowest seed left/);
    expect(within(screen.getByTestId('bracket-NFC')).getAllByText('Projected')).toHaveLength(4);
    expect(screen.getByTestId('bracket-notes').textContent).not.toMatch(/AFC:/);
    // The list below holds only the scheduled games.
    expect(screen.getAllByTestId('postseason-game')).toHaveLength(3);
  });
  it('fully set: no projection, no notes, and the winner is marked in words', () => {
    const games = [game('WC', 'AFC', 7, 2, { winnerSeed: 7 }), ...wcAll.slice(1)];
    render(<PostseasonClient data={postseason(games)} projectedField={bracketSet()} eventIds={{}} />);
    expect(statuses()).not.toContain('projected');
    expect(screen.queryByTestId('bracket-notes')).toBeNull();
    const final = slots()[1];
    expect(final.getAttribute('data-status')).toBe('final');
    expect(final.textContent).toMatch(/New England Patriots8-6score ✓ Winner, 24/);
    expect(final.textContent?.match(/✓/g)).toHaveLength(1);
  });
  it('marks no winner on a final without one', () => {
    const odd = { ...game('WC', 'AFC', 7, 2, { winnerSeed: 7 }), winner: null, home_score: 20, away_score: 20 };
    render(<BracketTree bracket={buildBracket(postseason([odd, ...wcAll.slice(1)]), bracketSet())!} liveFor={() => undefined} />);
    expect(slots()[1].textContent).not.toMatch(/✓/);
  });
  it('shows a live score in the same slot, and no winner before the file says so', () => {
    const bracket = buildBracket(postseason(wcAll), bracketSet())!;
    const live = (state: 'in' | 'post') =>
      ({ state, detail: '4:12 - 3rd', home: { score: 14 }, away: { score: 10 } }) as unknown as LiveGame;
    const { unmount } = render(<BracketTree bracket={bracket} liveFor={() => live('in')} />);
    expect(slots()[1].textContent).toMatch(/^Live4:12 - 3rd.*10.*14/);
    unmount();
    render(<BracketTree bracket={bracket} liveFor={() => live('post')} />);
    expect(slots()[1].textContent).toMatch(/^FinalNot yet graded/);
    expect(slots()[1].textContent).not.toMatch(/✓/);
  });
  it('drops the reseeding line once the Divisional games are set', () => {
    const wc = wcAll.map((g) => ({ ...g, state: 'final' as const, winner: g.home.team, home_score: 20, away_score: 10 }));
    const div = [game('DIV', 'AFC', 4, 1), game('DIV', 'AFC', 3, 2)];
    render(<PostseasonClient data={postseason([...wc, ...div])} projectedField={bracketSet()} eventIds={{}} />);
    expect(screen.getByTestId('bracket-AFC').textContent).not.toMatch(/reseeded/);
    expect(screen.getByTestId('bracket-NFC').textContent).toMatch(/reseeded/);
  });
  it('uses no banned vocabulary in any state', () => {
    for (const [games, f] of [[[], field()], [wcAll.slice(0, 3), field()], [wcAll, bracketSet()]] as const) {
      const { container, unmount } = render(<PostseasonClient data={postseason([...games])} projectedField={f} eventIds={{}} />);
      expect(container.textContent ?? '').not.toMatch(BANNED);
      unmount();
    }
  });
});
