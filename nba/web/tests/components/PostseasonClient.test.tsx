/** front-office#288: the Postseason page renders the real bracket and nothing invented. */
import { afterEach, describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import fixture from '../fixtures/postseason/in_progress.json';
import { PostseasonClient } from '@/components/postseason/PostseasonClient';
import type { PostseasonDataset } from '@/lib/postseason/types';

const data = fixture as unknown as PostseasonDataset;
// The policy's banned terms (CLAUDE.md), split with '·' so this guard itself passes a plain-text scan.
const BANNED = new RegExp(
  `\\b(${['b·et', 'b·ets', 'b·etting', 'w·ager', 'moneyl·ine', 'p·arlay', 'sportsb·ook', 'bookm·aker', 'v·ig', 'spr·eads?', 'g·ambling'].join('|')})\\b|over/·under`.replace(/·/g, ''),
  'i',
);
const notSet: PostseasonDataset = {
  ...data,
  status: 'not_set',
  play_in: { games: [] },
  rounds: data.rounds.map((r) => ({ ...r, series: [] })),
  prediction_log: [],
};

afterEach(() => vi.restoreAllMocks());

describe('PostseasonClient', () => {
  it('shows the not-set state, pointing at the Playoff Simulator, before the bracket exists', () => {
    render(<PostseasonClient data={notSet} />);
    const empty = screen.getByTestId('postseason-empty');
    expect(empty.textContent).toMatch(/2026-27 bracket is not set yet/);
    expect(within(empty).getByRole('link', { name: 'Playoff Simulator' }).getAttribute('href')).toBe('/playoffs');
    expect(screen.queryAllByTestId('postseason-series')).toHaveLength(0);
  });

  it('shows the not-set state when the file is missing', () => {
    render(<PostseasonClient data={null} />);
    expect(screen.getByTestId('postseason-empty')).toBeTruthy();
  });

  it('renders every series with its state, East before West', () => {
    render(<PostseasonClient data={data} />);
    const cards = screen.getAllByTestId('postseason-series');
    expect(cards.map((c) => c.getAttribute('data-state'))).toEqual(['complete', 'complete', 'in_progress', 'in_progress']);
    expect(screen.getByRole('heading', { name: 'First Round' })).toBeTruthy();
    expect(screen.getByTestId('postseason-next').textContent).toMatch(/Conference Semifinals/);
    expect(cards[0].textContent).toMatch(/BOS won 4-1/);
    expect(cards[2].textContent).toMatch(/OKC leads 2-1/);
  });

  it('shows the prediction beside the result and grades only predictions made before Game 1', () => {
    render(<PostseasonClient data={data} />);
    const cards = screen.getAllByTestId('postseason-series');
    expect(within(cards[0]).getByTestId('series-prediction').textContent).toMatch(/BOS in the series, 71%/);
    expect(cards[0].textContent).toMatch(/Called it: BOS won/);
    expect(cards[1].textContent).toMatch(/Missed: ORL won/);
    expect(cards[2].textContent).not.toMatch(/Called it|Missed/);
    expect(cards[3].textContent).toMatch(/No prediction was recorded before Game 1, so this series is not graded/);
    expect(screen.getByTestId('postseason-summary').textContent).toMatch(/1 of 2/);
  });

  it('lists the play-in games with their forecasts', () => {
    render(<PostseasonClient data={data} />);
    const games = screen.getAllByTestId('postseason-play-in');
    expect(games).toHaveLength(2);
    expect(games[0].textContent).toMatch(/Called it: MIA won/);
    expect(games[1].textContent).toMatch(/No pre-game forecast was recorded/);
  });

  it('uses no banned vocabulary', () => {
    // The guard itself works: it catches a banned word and leaves a word that only contains one alone.
    expect(BANNED.test(`a ${'b'}et here`)).toBe(true);
    expect(BANNED.test('alphabet')).toBe(false);
    const { container } = render(<PostseasonClient data={data} />);
    expect(container.textContent ?? '').not.toMatch(BANNED);
    const { container: empty } = render(<PostseasonClient data={notSet} />);
    expect(empty.textContent ?? '').not.toMatch(BANNED);
  });
});
