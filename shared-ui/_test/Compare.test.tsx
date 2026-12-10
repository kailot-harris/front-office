// @vitest-environment jsdom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import {
  checkPlayerCompare,
  compareHref,
  compareOptions,
  followedFirst,
  playerCompareRows,
  playerCompareSummary,
  readCompareIds,
  searchEntryId,
  teamCompareSummary,
  type ComparePlayer,
  type CompareTeam,
} from '../../components/fo-shared/compareStats';
import { ComparePlayersView, CompareTeamsView, CompareLink } from '../../components/fo-shared/Compare';

/**
 * Compare (CT-1, front-office#319). SYNCED FILE: source front-office/shared-ui/_test/,
 * copied by front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
afterEach(() => {
  cleanup();
  window.history.replaceState(null, '', '/');
});

const score = (key: string, value: number | null) => ({ key, label: key.toUpperCase(), value });
const player = (id: string, over: Partial<ComparePlayer> = {}): ComparePlayer => ({
  id,
  name: `Player ${id}`,
  team: 'AAA',
  position: 'G',
  overallRating: 60,
  archetype: 'Shooter',
  group: null,
  skills: [score('s1', 50), score('s2', 60), score('s3', 70)],
  categories: [score('c1', 50), score('c2', 50), score('c3', 50)],
  ranks: [],
  ...over,
});
const team = (id: string, over: Partial<CompareTeam> = {}): CompareTeam => ({
  id,
  name: `Team ${id}`,
  rating: { label: 'Elo rating', value: 1500, format: 'decimal1' },
  record: { wins: 5, losses: 5 },
  measures: [
    { key: 'pf', label: 'Points for', value: 100, format: 'decimal1', higherIsBetter: true },
    { key: 'pa', label: 'Points against', value: 100, format: 'decimal1', higherIsBetter: false },
  ],
  ...over,
});
const noIndex = () => Promise.resolve(null);

describe('compare.ts', () => {
  it('reads and writes ?a=&b=', () => {
    expect(readCompareIds('?a=1&b=2')).toEqual({ a: '1', b: '2' });
    expect(readCompareIds('?a=&b=%20')).toEqual({ a: null, b: null });
    expect(compareHref('/compare-players', '1', '2')).toBe('/compare-players?a=1&b=2');
    expect(compareHref('/compare-teams', 'BOS')).toBe('/compare-teams?a=BOS');
    expect(compareHref('/compare-teams')).toBe('/compare-teams');
  });

  it('compares batters with batters only, and says so', () => {
    const r = checkPlayerCompare(player('B_1', { group: 'Batter' }), player('P_2', { group: 'Pitcher' }));
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.reason).toBe('different-group');
      expect(r.message).toContain('batters with batters');
    }
  });

  it('refuses two players with no shared skills or categories', () => {
    const qb = player('1', { position: 'QB', skills: [score('deep', 50)], categories: [score('deep', 50)] });
    const wr = player('2', { position: 'WR', skills: [score('sep', 50)], categories: [score('sep', 50)] });
    const r = checkPlayerCompare(qb, wr);
    expect(r).toMatchObject({ ok: false, reason: 'nothing-shared' });
  });

  it('builds the summary line from the numbers', () => {
    const a = player('1', { overallRating: 71.06, categories: [score('c1', 90), score('c2', 40), score('c3', 40)] });
    const b = player('2', { overallRating: 64, categories: [score('c1', 50), score('c2', 60), score('c3', 60)] });
    const r = checkPlayerCompare(a, b);
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(playerCompareSummary(a, b, r.sharedCategories)).toBe(
        'Player 1 rates higher overall (71.1 to 64.0); Player 2 leads in 2 of 3 categories.',
      );
      const rows = playerCompareRows(a, b, r);
      expect(rows.find((x) => x.measure === 'C1')).toMatchObject({ a: '90.0', b: '50.0' });
    }
  });

  it('team summary uses record and each measure direction', () => {
    const a = team('AAA', { record: { wins: 8, losses: 2 }, measures: [
      { key: 'pf', label: 'Points for', value: 110, format: 'decimal1', higherIsBetter: true },
      { key: 'pa', label: 'Points against', value: 105, format: 'decimal1', higherIsBetter: false },
    ] });
    const b = team('BBB', { record: { wins: 6, losses: 4 }, measures: [
      { key: 'pf', label: 'Points for', value: 100, format: 'decimal1', higherIsBetter: true },
      { key: 'pa', label: 'Points against', value: 95, format: 'decimal1', higherIsBetter: false },
    ] });
    expect(teamCompareSummary(a, b)).toBe('Team AAA have the better record (8-2 to 6-4); they split the 2 measures.');
  });

  it('maps search-index entries to ids, limited to one sport and the page data', () => {
    expect(searchEntryId({ s: 'nba', k: 'pl', l: 'X', u: 'nba/players/?player=123' })).toBe('123');
    expect(searchEntryId({ s: 'nba', k: 'tm', l: 'X', u: 'nba/teams/BOS/' })).toBe('BOS');
    const index = {
      e: [
        { s: 'nba', k: 'pl' as const, l: 'Known', x: 'BOS · G', u: 'nba/players/?player=1' },
        { s: 'wnba', k: 'pl' as const, l: 'Other sport', u: 'wnba/players/?player=2' },
        { s: 'nba', k: 'pl' as const, l: 'No data', u: 'nba/players/?player=9' },
      ],
    };
    const fallback = [{ id: '1', label: 'P1' }, { id: '2', label: 'P2' }];
    expect(compareOptions(index, 'nba', 'pl', fallback)).toEqual([{ id: '1', label: 'Known', detail: 'BOS · G' }]);
    expect(compareOptions(null, 'nba', 'pl', fallback)).toEqual(fallback);
    expect(followedFirst([{ id: 'A' }, { id: 'B' }, { id: 'C' }], ['C', 'B']).map((o) => o.id)).toEqual(['C', 'B', 'A']);
  });
});

describe('ComparePlayersView', () => {
  beforeEach(() => window.localStorage.clear());

  it('reproduces a comparison from ?a=&b=', async () => {
    window.history.replaceState(null, '', '/compare-players?a=1&b=2');
    const players = [player('1', { overallRating: 70, ranks: [{ key: 'pts', label: 'Points', rank: 3 }] }), player('2')];
    await act(async () => {
      render(<ComparePlayersView sport="nba" players={players} loadIndex={noIndex} />);
    });
    expect(screen.getByTestId('compare-summary').textContent).toContain('Player 1 rates higher overall (70.0 to 60.0)');
    expect(screen.getByTestId('compare-skill-shapes')).toBeTruthy();
    expect(screen.getByTestId('compare-shape-a')).toBeTruthy();
    expect(screen.getByTestId('compare-categories').querySelectorAll('li').length).toBe(3);
    expect(screen.getByTestId('compare-ranks').textContent).toContain('#3');
  });

  it('shows a message, not empty charts, for batter vs pitcher', async () => {
    window.history.replaceState(null, '', '/compare-players?a=B_1&b=P_2');
    const players = [player('B_1', { group: 'Batter' }), player('P_2', { group: 'Pitcher' })];
    await act(async () => {
      render(<ComparePlayersView sport="mlb" players={players} loadIndex={noIndex} />);
    });
    expect(screen.getByTestId('compare-incompatible').getAttribute('data-reason')).toBe('different-group');
    expect(screen.queryByTestId('compare-skill-shapes')).toBeNull();
    expect(screen.queryByTestId('compare-categories')).toBeNull();
  });

  it('picking a player pushes ?a= to history and offers only the same group for B', async () => {
    window.history.replaceState(null, '', '/compare-players');
    const players = [player('B_1', { group: 'Batter' }), player('B_2', { group: 'Batter' }), player('P_3', { group: 'Pitcher' })];
    await act(async () => {
      render(<ComparePlayersView sport="mlb" players={players} loadIndex={noIndex} />);
    });
    const before = window.history.length;
    const first = screen.getAllByTestId('compare-option-a').find((b) => b.getAttribute('data-id') === 'B_1')!;
    await act(async () => {
      fireEvent.click(first);
    });
    expect(window.location.search).toBe('?a=B_1');
    expect(window.history.length).toBe(before + 1);
    const bIds = screen.getAllByTestId('compare-option-b').map((b) => b.getAttribute('data-id'));
    expect(bIds).toEqual(['B_2']);
  });

  it('exports CSV through the sport helper', async () => {
    window.history.replaceState(null, '', '/compare-players?a=1&b=2');
    const calls: unknown[][] = [];
    await act(async () => {
      render(
        <ComparePlayersView
          sport="nba"
          players={[player('1'), player('2')]}
          loadIndex={noIndex}
          exportCsv={(...args) => calls.push(args)}
        />,
      );
    });
    fireEvent.click(screen.getByTestId('compare-export-csv'));
    expect(calls.length).toBe(1);
    expect(String(calls[0][2])).toBe('compare_nba-vs-player-1-vs-player-2');
  });
});

describe('CompareTeamsView', () => {
  it('reproduces a team comparison from ?a=&b=, followed teams first in the picker', async () => {
    window.localStorage.setItem('fo-teams', JSON.stringify({ v: 1, teams: [{ sport: 'nfl', team: 'CCC' }] }));
    window.history.replaceState(null, '', '/compare-teams?a=AAA&b=BBB');
    await act(async () => {
      render(
        <CompareTeamsView sport="nfl" teams={[team('AAA'), team('BBB'), team('CCC')]} loadIndex={noIndex} />,
      );
    });
    expect(screen.getByTestId('compare-summary').textContent).toContain('same record');
    expect(screen.getByTestId('compare-measures').querySelectorAll('tbody tr').length).toBe(2);
    fireEvent.click(screen.getAllByRole('button', { name: /change first team/i })[0]);
    expect(screen.getAllByTestId('compare-option-a')[0].getAttribute('data-id')).toBe('CCC');
  });
});

describe('CompareLink', () => {
  it('links into Compare with the sides filled', () => {
    render(<CompareLink path="/compare-players" a="1" b="2" label="Compare Player 1 with Player 2" />);
    const link = screen.getByTestId('compare-link');
    expect(link.getAttribute('href')).toContain('/compare-players?a=1&b=2');
    expect(link.getAttribute('aria-label')).toBe('Compare Player 1 with Player 2');
  });
});
