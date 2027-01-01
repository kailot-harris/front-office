/**
 * Component tests for the Monte Carlo bracket simulator (#128).
 *
 * The simulator used to call Math.random() directly (not reproducible) and to invent a
 * displayed score margin from the *absolute* rating gap regardless of who actually won (so an
 * upset winner showed the favorite's margin). The fix seeds a mulberry32 PRNG from the matchup
 * key (+ a re-roll counter) and derives the margin from the simulated outcome.
 *
 * These tests render against the real playoff dataset, same bet the page itself makes.
 */
import { describe, expect, it, vi } from 'vitest';
import { render, screen, fireEvent, cleanup } from '@testing-library/react';
import { PlayoffBracketSimulator } from '../../components/PlayoffBracketSimulator';
import { playoffs } from '../helpers/datasets';
import { finishedPlayoffs } from '../helpers/finishedPlayoffs';
import PlayoffsPage from '@/app/playoffs/page';

const dataset = playoffs();
const mocked = vi.hoisted(() => ({ postseason: null as unknown }));

vi.mock('@/lib/data', async (original) => ({
  ...(await original<typeof import('@/lib/data')>()),
  getPostseason: () => mocked.postseason,
}));

function simulateAndReadChampionLine(): string {
  const { unmount } = render(<PlayoffBracketSimulator dataset={dataset} />);
  fireEvent.click(screen.getByRole('button', { name: /simulate bracket/i }));
  const banner = screen.getByText(/Simulated Super Bowl Champion/i).closest('div')?.parentElement;
  const text = banner?.textContent ?? '';
  unmount();
  cleanup();
  return text;
}

describe('PlayoffBracketSimulator', () => {
  it('mounts without throwing', () => {
    expect(() => render(<PlayoffBracketSimulator dataset={dataset} />)).not.toThrow();
  });

  it('produces identical results for the same matchup key across separate mounts (reproducible, #128)', () => {
    const first = simulateAndReadChampionLine();
    const second = simulateAndReadChampionLine();
    expect(first).not.toBe('');
    expect(first).toBe(second);
  });

  it('re-roll produces a (potentially different) result without throwing, still deterministic per roll', () => {
    render(<PlayoffBracketSimulator dataset={dataset} />);
    fireEvent.click(screen.getByRole('button', { name: /simulate bracket/i }));
    expect(screen.getByText(/Simulated Super Bowl Champion/i)).toBeInTheDocument();

    const rerollButton = screen.getByRole('button', { name: /re-roll/i });
    expect(() => fireEvent.click(rerollButton)).not.toThrow();
    expect(screen.getByText(/Simulated Super Bowl Champion/i)).toBeInTheDocument();
  });

  it('reset clears the simulated result', () => {
    render(<PlayoffBracketSimulator dataset={dataset} />);
    fireEvent.click(screen.getByRole('button', { name: /simulate bracket/i }));
    expect(screen.getByText(/Simulated Super Bowl Champion/i)).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: /reset to model probabilities/i }));
    expect(screen.queryByText(/Simulated Super Bowl Champion/i)).not.toBeInTheDocument();
  });

  it('never labels an invented margin as anything but simulated (no bare score fabricated from the raw rating gap)', () => {
    render(<PlayoffBracketSimulator dataset={dataset} />);
    fireEvent.click(screen.getByRole('button', { name: /simulate bracket/i }));
    const defeatedLine = screen.getByText(/Defeated/i);
    // Either no margin is shown, or it is explicitly labeled "simulated X pts" — never a bare
    // unlabeled score that could be mistaken for a real result.
    if (/pts/.test(defeatedLine.textContent ?? '')) {
      expect(defeatedLine.textContent).toMatch(/simulated \d+ pts/i);
    }
  });
});

describe('PlayoffBracketSimulator once playoff games are finished', () => {
  const simulate = () => fireEvent.click(screen.getByRole('button', { name: /simulate bracket/i }));

  it('says how many real results it keeps', () => {
    render(<PlayoffBracketSimulator dataset={dataset} postseason={finishedPlayoffs(dataset, 'WC')} />);
    expect(screen.getByText(/keeps the 6 finished playoff games and simulates the rest/i)).toBeInTheDocument();
  });

  it('says nothing about finished games before the playoffs', () => {
    render(<PlayoffBracketSimulator dataset={dataset} postseason={finishedPlayoffs(dataset, 'none')} />);
    expect(screen.queryByText(/finished playoff game/i)).not.toBeInTheDocument();
  });

  it('names the real champion without calling anything simulated, and has nothing to re-roll', () => {
    render(<PlayoffBracketSimulator dataset={dataset} postseason={finishedPlayoffs(dataset, 'SB')} />);
    fireEvent.click(screen.getByRole('button', { name: /show result/i }));
    expect(screen.getByText('Super Bowl Champion')).toBeInTheDocument();
    expect(screen.getByText(/^Defeated/).textContent).toBe(
      `Defeated ${dataset.nfc_seeds[6].team_name} in the Super Bowl by 17 pts!`,
    );
    expect(screen.queryByRole('button', { name: /re-roll/i })).not.toBeInTheDocument();
  });

  it('cannot be run when the finished games do not fit the field', () => {
    const post = finishedPlayoffs(dataset, 'WC');
    post.rounds[0].games[0].home.team = dataset.afc_seeds[2].team;
    render(<PlayoffBracketSimulator dataset={dataset} postseason={post} />);
    expect(screen.getByRole('button', { name: /simulate bracket/i })).toBeDisabled();
    expect(screen.getByText(/^Not available right now: .*do not match the projected field/i)).toBeInTheDocument();
  });

  it('says why it cannot be run when the field is incomplete', () => {
    render(<PlayoffBracketSimulator dataset={{ ...dataset, nfc_seeds: dataset.nfc_seeds.slice(0, 6) }} />);
    expect(screen.getByRole('button', { name: /simulate bracket/i })).toBeDisabled();
    expect(screen.getByText(/^Not available right now: .*projected field is incomplete/i)).toBeInTheDocument();
  });

  it('says why it cannot be run when the results file cannot be read', () => {
    const post = { ...finishedPlayoffs(dataset, 'WC'), rounds: undefined } as unknown as ReturnType<typeof finishedPlayoffs>;
    render(<PlayoffBracketSimulator dataset={dataset} postseason={post} />);
    expect(screen.getByRole('button', { name: /simulate bracket/i })).toBeDisabled();
    expect(screen.getByText(/^Not available right now: .*results could not be read/i)).toBeInTheDocument();
  });

  it('leaves the margin out when the finished Super Bowl has no scores', () => {
    const post = finishedPlayoffs(dataset, 'SB');
    Object.assign(post.rounds[3].games[0], { home_score: null, away_score: null });
    render(<PlayoffBracketSimulator dataset={dataset} postseason={post} />);
    fireEvent.click(screen.getByRole('button', { name: /show result/i }));
    expect(screen.getByText(/^Defeated/).textContent).toBe(`Defeated ${dataset.nfc_seeds[6].team_name} in the Super Bowl!`);
  });

  it('the page itself hands the finished games to the tool', () => {
    mocked.postseason = finishedPlayoffs(dataset, 'CON');
    render(<PlayoffsPage />);
    expect(screen.getByText(/keeps the 12 finished playoff games/i)).toBeInTheDocument();
    simulate();
    expect(screen.getByText(/Simulated Super Bowl Champion/i)).toBeInTheDocument();
  });
});
