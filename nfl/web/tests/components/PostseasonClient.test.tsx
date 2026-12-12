/** front-office#287: the Postseason page renders the real bracket and nothing invented. */
import { afterEach, describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import fixture from '../fixtures/postseason/in_progress.json';
import { PostseasonClient } from '@/components/postseason/PostseasonClient';
import type { PostseasonDataset } from '@/lib/postseason/types';

const data = fixture as unknown as PostseasonDataset;
const BANNED = /\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambling)\b|over\/under/i;

afterEach(() => vi.restoreAllMocks());

describe('PostseasonClient', () => {
  it('shows the empty state, pointing at the Playoff Simulator, before the bracket is set', () => {
    render(<PostseasonClient data={{ ...data, status: 'not_set', rounds: data.rounds.map((r) => ({ ...r, games: [] })) }} eventIds={{}} />);
    const empty = screen.getByTestId('postseason-empty');
    expect(empty.textContent).toMatch(/not set yet/);
    expect(within(empty).getByRole('link', { name: 'Playoff Simulator' }).getAttribute('href')).toBe('/playoffs');
    expect(screen.queryAllByTestId('postseason-game')).toHaveLength(0);
  });

  it('shows the empty state when the file is missing', () => {
    render(<PostseasonClient data={null} eventIds={{}} />);
    expect(screen.getByTestId('postseason-empty')).toBeTruthy();
  });

  it('renders every scheduled game with its state', () => {
    render(<PostseasonClient data={data} eventIds={{}} />);
    const cards = screen.getAllByTestId('postseason-game');
    expect(cards).toHaveLength(4);
    expect(cards.map((c) => c.getAttribute('data-state'))).toEqual(['final', 'final', 'final', 'scheduled']);
    expect(screen.getByRole('heading', { name: 'Wild Card' })).toBeTruthy();
    expect(screen.getByTestId('postseason-next').textContent).toMatch(/Divisional/);
  });

  it('grades pre-game forecasts and leaves a game without one ungraded', () => {
    render(<PostseasonClient data={data} eventIds={{}} />);
    const cards = screen.getAllByTestId('postseason-game');
    expect(cards[0].textContent).toMatch(/Called it: DEN won/);
    expect(cards[1].textContent).toMatch(/Missed: PIT won/);
    expect(cards[2].textContent).toMatch(/No pre-game forecast was recorded/);
    expect(cards[3].textContent).toMatch(/Current forecast \(updates until kickoff\)/);
    expect(cards[3].textContent).toMatch(/DET 61%/);
    expect(screen.getByTestId('postseason-summary').textContent).toMatch(/1 of 2/);
  });

  it('shows seeds and records', () => {
    render(<PostseasonClient data={data} eventIds={{}} />);
    const first = screen.getAllByTestId('postseason-game')[0];
    expect(first.textContent).toMatch(/7Kansas City Chiefs/);
    expect(first.textContent).toMatch(/13-4/);
  });

  it('uses no betting vocabulary', () => {
    const { container } = render(<PostseasonClient data={data} eventIds={{}} />);
    expect(container.textContent ?? '').not.toMatch(BANNED);
  });
});
