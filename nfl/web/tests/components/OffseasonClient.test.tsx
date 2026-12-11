/** front-office#292: the Offseason page renders real sections and honest empty states. */
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import fixture from '../fixtures/offseason/offseason.json';
import committed from '../../public/data/offseason.json';
import { OffseasonClient } from '@/components/offseason/OffseasonClient';
import type { OffseasonDataset } from '@/lib/offseason/types';

const data = fixture as unknown as OffseasonDataset;
const BANNED = /\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambling)\b|over\/under/i;

describe('OffseasonClient', () => {
  it('shows an empty state when the file is missing', () => {
    render(<OffseasonClient data={null} />);
    expect(screen.getByTestId('offseason-empty')).toBeTruthy();
  });

  it('lists the league-wide pending free agents', () => {
    render(<OffseasonClient data={data} />);
    const rows = within(screen.getByTestId('offseason-fa-league')).getAllByRole('row');
    expect(rows).toHaveLength(3);
    expect(rows[1].textContent).toMatch(/Synthetic Passer/);
    expect(rows[1].textContent).toMatch(/\$40\.0M/);
    expect(screen.getByTestId('offseason-summary').textContent).toMatch(/Pending free agents3/);
  });

  it('shows one team\'s pending free agents and its full count', () => {
    render(<OffseasonClient data={data} />);
    fireEvent.change(screen.getByLabelText('By team'), { target: { value: 'KC' } });
    expect(screen.getByTestId('offseason-fa-team-total').textContent).toMatch(/2 pending, \$45\.0M APY \(top 1 shown\)/);
    expect(within(screen.getByTestId('offseason-fa-team-table')).getAllByRole('row')).toHaveLength(2);
  });

  it('shows commitments, sorts the cap table, and holds back cap space until the cap is announced', () => {
    render(<OffseasonClient data={data} />);
    expect(screen.getByTestId('offseason-cap-pending').textContent).toMatch(/2027 salary cap has not been announced/);
    const table = screen.getByTestId('offseason-cap-table');
    const firstTeam = () => within(table).getAllByRole('row')[1].textContent;
    expect(firstTeam()).toMatch(/Kansas City Chiefs/);
    fireEvent.click(within(table).getByRole('button', { name: 'Players signed' }));
    expect(firstTeam()).toMatch(/Buffalo Bills/);
  });

  it('shows a partly set draft order with ties flagged', () => {
    render(<OffseasonClient data={data} />);
    const picks = within(screen.getByTestId('offseason-draft')).getAllByRole('listitem');
    expect(picks).toHaveLength(2);
    expect(picks[0].textContent).toMatch(/1Cleveland Browns3-14/);
    expect(picks[1].textContent).toMatch(/tie not yet broken/);
  });

  it('shows empty states before the draft order and trades exist', () => {
    const early = {
      ...data,
      phase: 'regular_season' as const,
      draft_order: { ...data.draft_order, status: 'not_set' as const, picks: [] },
      trades: { ...data.trades, window_start: null, latest_source_date: '2025-08-28', trades: [] },
    };
    render(<OffseasonClient data={early} />);
    expect(screen.getByTestId('offseason-draft-empty').textContent).toMatch(/regular season ends/);
    expect(screen.getByTestId('offseason-trades-empty').textContent).toMatch(/runs through 2025-08-28/);
    expect(screen.queryByTestId('offseason-trades')).toBeNull();
  });

  it('lists offseason trades', () => {
    render(<OffseasonClient data={data} />);
    expect(screen.getByTestId('offseason-trades').textContent).toMatch(/GB to DAL: 2027 1st-round pick \(#20\)/);
  });

  it('renders the committed file and uses no banned term', () => {
    const { container } = render(<OffseasonClient data={committed as unknown as OffseasonDataset} />);
    expect(screen.getByTestId('offseason-cap-table')).toBeTruthy();
    expect(container.textContent ?? '').not.toMatch(BANNED);
    const fx = render(<OffseasonClient data={data} />);
    expect(fx.container.textContent ?? '').not.toMatch(BANNED);
  });
});
