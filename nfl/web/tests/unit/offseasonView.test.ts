/** front-office#292: pure helpers behind the Offseason page. */
import { describe, expect, it } from 'vitest';
import fixture from '../fixtures/offseason/offseason.json';
import type { OffseasonDataset } from '@/lib/offseason/types';
import { draftOrderNote, money, ordinal, pct3, sortCapTeams, teamsWithFreeAgents, tradeItemLabel, tradesNote } from '@/lib/offseason/view';

const data = fixture as unknown as OffseasonDataset;

describe('offseason view helpers', () => {
  it('formats money in millions and a missing value as a dash', () => {
    expect(money(55)).toBe('$55.0M');
    expect(money(12.25)).toBe('$12.3M');
    expect(money(-4)).toBe('-$4.0M');
    expect(money(null)).toBe('-');
  });

  it('formats rates and ordinals', () => {
    expect(pct3(0.5)).toBe('.500');
    expect(['1', '2', '3', '4', '11', '12', '21'].map((n) => ordinal(Number(n)))).toEqual(['1st', '2nd', '3rd', '4th', '11th', '12th', '21st']);
  });

  it('sorts the cap table largest first, ties by team', () => {
    expect(sortCapTeams(data.cap.teams, 'committed').map((t) => t.team)).toEqual(['KC', 'BUF', 'CLE']);
    expect(sortCapTeams(data.cap.teams, 'pending_fa_count').map((t) => t.team)).toEqual(['KC', 'CLE', 'BUF']);
  });

  it('lists only teams with a pending free agent', () => {
    expect(teamsWithFreeAgents(data)).toEqual(['CLE', 'KC']);
  });

  it('labels trade items', () => {
    const [player, first, second] = data.trades.trades[0].items;
    expect(tradeItemLabel(player)).toBe('Synthetic Receiver');
    expect(tradeItemLabel(first)).toBe('2027 1st-round pick (#20)');
    expect(tradeItemLabel(second)).toBe('2028 2nd-round pick (conditional)');
  });

  it('explains an unset draft order by phase', () => {
    const notSet = { ...data, phase: 'regular_season' as const, draft_order: { ...data.draft_order, status: 'not_set' as const, picks: [] } };
    expect(draftOrderNote(notSet)).toMatch(/once the 2026 regular season ends/);
    expect(draftOrderNote({ ...notSet, phase: 'postseason' })).toMatch(/every playoff team is on the schedule/);
    expect(draftOrderNote(data)).toMatch(/fill in as each playoff round finishes/);
    expect(draftOrderNote({ ...data, draft_order: { ...data.draft_order, status: 'complete' } })).toBeNull();
  });

  it('explains an empty trades list', () => {
    expect(tradesNote(data)).toBeNull();
    const before = { ...data, trades: { ...data.trades, window_start: null, trades: [] } };
    expect(tradesNote(before)).toMatch(/once the 2026 season's Super Bowl has been played/);
    expect(tradesNote({ ...data, trades: { ...data.trades, trades: [] } })).toMatch(/No trade dated after 2027-02-07/);
    expect(tradesNote({ ...data, trades: { ...data.trades, available: false } })).toMatch(/could not be read/);
  });
});
