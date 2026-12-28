import React from 'react';
import { describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { ChangeBoardClient } from '@/components/ChangeBoardClient';
import type { ChangeBoardPayload, ChangeRow, ChangeStatBoard, ChangeStatKey } from '@/lib/changeBoardTypes';

// CLAUDE.md "Betting-term policy" banned list plus the page-text words this page avoids.
const BANNED_RE = /\b(spreads?|wagers?|stakes?|bets?|betting|betting odds|odds-on|gambling|moneylines?|parlays?|sportsbooks?|bookmakers?|vig|vigorish|over\/under|american_odds|decimal_odds|fractional_odds|market_odds|implied_probability|because|breakout)\b/i;

const row = (id: string, name: string, over: Partial<ChangeRow>): ChangeRow => ({
  id, name, team: 'BOS', position: 'G', conference: 'East', rookie: false,
  earlier: 20.1, recent: 25.4, change: 5.3, min_earlier: 30.2, min_recent: 33.5,
  since: '2026-12-02', games_since: 12, ...over,
});
const board = (key: ChangeStatKey, label: string, unit: 'per36' | 'pct', over: Partial<ChangeStatBoard> = {}): ChangeStatBoard =>
  ({ key, label, unit, better: 'up', min_den: null, tested: 200, status: 'shown', past_listings: null, improved: [], slumped: [], ...over });
// The file holds only shown views: Points 9 and 18, Assists 5, 9 and 18, Free-throw % 18 only.
const DATA: ChangeBoardPayload = {
  schema_version: 2, season: '2026-27', generated_at: '2026-12-22T00:00:00Z', through_date: '2026-12-21', league_games: 435, date_display: 'date',
  rules: { min_minutes: 15, active_days: 14, earlier_min_games: 10, min_league_games: 150, q: 0.1, windows: [5, 9, 18] },
  windows: [
    { n: 5, stats: [board('ast', 'Assists', 'per36')] },
    { n: 9, stats: [board('pts', 'Points', 'per36'), board('ast', 'Assists', 'per36')] },
    {
      n: 18,
      stats: [
        board('pts', 'Points', 'per36', {
          tested: 80,
          improved: [
            row('1', 'Big Riser', {}),
            row('2', 'West Forward', { position: 'F', conference: 'West', team: 'LAL', change: 3.1 }),
            row('3', 'Young Rookie', { position: 'C', rookie: true, since: null, games_since: null, change: 2.2 }),
          ],
          slumped: [row('4', 'Cold Guard', { change: -4.2, recent: 16, earlier: 20.2, games_since: 1 })],
        }),
        board('ast', 'Assists', 'per36', { tested: 80 }),
        board('ft_pct', 'Free-throw %', 'pct', {
          min_den: 20,
          tested: 40,
          improved: [row('5', 'Line Shooter', { earlier: 71.2, recent: 84.6, change: 13.4 })],
        }),
      ],
    },
  ],
};
const names = (list: string) => within(screen.getByRole('region', { name: `${list} table` })).getAllByTestId('change-row').map((r) => within(r).getByRole('rowheader').querySelector('a')?.textContent);
const pick = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
// The page opens on All stats; the single-stat tests choose their stat first.
const renderStat = (data: ChangeBoardPayload, stat: ChangeStatKey = 'pts') => {
  const view = render(<ChangeBoardClient data={data} />);
  pick('Stat', stat);
  return view;
};

describe('ChangeBoardClient', () => {
  it('one stat: two lists and the columns', () => {
    renderStat(DATA);
    expect(names('Improved')).toEqual(['Big Riser', 'West Forward', 'Young Rookie']);
    expect(names('Slumped')).toEqual(['Cold Guard']);
    const table = screen.getByRole('region', { name: 'Improved table' });
    for (const h of ['Player', 'Team', 'Earlier /36', 'Recent /36', 'Change /36', 'Since (est.)', 'Min/game (earlier → recent)']) {
      expect(within(table).getByRole('columnheader', { name: h })).toBeInTheDocument();
    }
    const first = within(table).getAllByTestId('change-row')[0].textContent!;
    expect(first).toContain('20.1');
    expect(first).toContain('25.4');
    expect(first).toContain('+5.3');
    expect(first).toContain('30.2 → 33.5');
  });

  describe('All stats', () => {
    const early = { status: 'early_read' as const, past_listings: { real: 28, chance: 7 } };
    const NINE: ChangeBoardPayload = {
      ...DATA,
      windows: [
        { n: 5, stats: [board('ast', 'Assists', 'per36')] },
        {
          n: 9,
          stats: [
            board('pts', 'Points', 'per36'),
            board('reb', 'Rebounds', 'per36'),
            board('dreb', 'Defensive rebounds', 'per36', { ...early, tested: 190, improved: [row('6', 'Glass Eater', { change: 2.9 })] }),
            board('ast', 'Assists', 'per36', { tested: 195, improved: [row('7', 'Ball Mover', { change: 2.1 })], slumped: [row('4', 'Cold Guard', { change: -2.4 })] }),
            board('usg', 'Usage rate', 'pct', { tested: 200, improved: [row('7', 'Ball Mover', { change: 5.5, conference: 'West' })] }),
          ],
        },
        { n: 18, stats: [board('pts', 'Points', 'per36'), board('ast', 'Assists', 'per36')] },
      ],
    };
    const sections = () => screen.getAllByTestId('change-stat-section').map((x) => within(x).getByRole('heading', { level: 2 }).textContent);
    const opensOn = (windows: ChangeBoardPayload['windows']) => {
      render(<ChangeBoardClient data={{ ...DATA, windows }} />);
      const got = [(screen.getByLabelText('Games') as HTMLSelectElement).value, (screen.getByLabelText('Stat') as HTMLSelectElement).value];
      cleanup();
      return got;
    };

    it('is the first stat choice and the page opens on it, over the last 18 games', () => {
      expect(opensOn(DATA.windows)).toEqual(['18', 'all']);
      render(<ChangeBoardClient data={DATA} />);
      expect(within(screen.getByLabelText('Stat')).getAllByRole('option')[0]).toHaveTextContent('All stats');
      expect(names('Points: Improved')).toEqual(['Big Riser', 'West Forward', 'Young Rookie']);
      expect(names('Points: Slumped')).toEqual(['Cold Guard']);
      expect(names('Free-throw %: Improved')).toEqual(['Line Shooter']);
    });

    it('opens on another window when the last 18 games list nobody: shown views before early reads, then the longest', () => {
      const riser = [row('9', 'Only Riser', {})];
      const none = { n: 18, stats: [board('pts', 'Points', 'per36')] };
      const er = { n: 9, stats: [board('dreb', 'Defensive rebounds', 'per36', { ...early, improved: riser })] };
      const five = { n: 5, stats: [board('ast', 'Assists', 'per36', { slumped: riser })] };
      expect(opensOn(NINE.windows)).toEqual(['9', 'all']);
      expect(opensOn([five, er, none])).toEqual(['5', 'all']);
      expect(opensOn([er, none])).toEqual(['9', 'all']);
      // On purpose: 18 games wins even when only an early read lists someone there and a shorter window has shown movers.
      expect(opensOn([five, { n: 18, stats: er.stats }])).toEqual(['18', 'all']);
      expect(opensOn([{ n: 9, stats: none.stats }, none])).toEqual(['18', 'all']);
    });

    it('gives each stat with movers its own section, early reads last, with its own titles, columns and marks', () => {
      render(<ChangeBoardClient data={NINE} />);
      expect(sections()).toEqual(['Assists', 'Usage rate', 'Defensive rebounds early read']);
      expect(names('Assists: Improved')).toEqual(['Ball Mover']);
      expect(names('Assists: Slumped')).toEqual(['Cold Guard']);
      expect(names('Usage rate: Up')).toEqual(['Ball Mover']);
      expect(within(screen.getByRole('region', { name: 'Usage rate: Up table' })).getByRole('columnheader', { name: 'Change (pp)' })).toBeInTheDocument();
      expect(within(screen.getByRole('region', { name: 'Assists: Improved table' })).getByRole('columnheader', { name: 'Change /36' })).toBeInTheDocument();
      // An empty side is left out here (the single-stat view explains it).
      expect(screen.queryByRole('heading', { name: /^Down/ })).toBeNull();
      const glass = within(screen.getByRole('region', { name: 'Defensive rebounds: Improved table' }));
      expect(glass.getByTestId('change-value')).toHaveClass('text-slate-500');
      expect(glass.getByTestId('change-early-read-row')).toHaveTextContent('early read');
      expect(screen.getByTestId('change-early-read').textContent).toContain('listed 28 players on real games against 7');
    });

    it('names the stats with no movers, and apart from them the stats not shown for the window', () => {
      render(<ChangeBoardClient data={NINE} />);
      expect(screen.getByTestId('change-quiet').textContent).toBe('No changes larger than chance explains over the last 9 games: Points and Rebounds.');
      expect(screen.queryByTestId('change-all-not-shown')).toBeNull();
      pick('Games', '5');
      expect(screen.queryAllByTestId('change-stat-section')).toHaveLength(0);
      expect(screen.getByTestId('change-quiet').textContent).toBe('No changes larger than chance explains over the last 5 games: Assists.');
      expect(screen.getByTestId('change-all-not-shown').textContent).toBe(
        'Not shown over the last 5 games: Points, Rebounds, Defensive rebounds and Usage rate. In past seasons these views could not tell real changes from chance well enough.',
      );
    });

    it('marks an early read with no movers in the quiet line, and never calls a stat nobody was checked for unchanged', () => {
      const stats = [board('pts', 'Points', 'per36'), board('oreb', 'Offensive rebounds', 'per36', early), board('ast', 'Assists', 'per36', { tested: 0 })];
      render(<ChangeBoardClient data={{ ...DATA, windows: [{ n: 9, stats }] }} />);
      expect(screen.getByTestId('change-quiet').textContent).toBe('No changes larger than chance explains over the last 9 games: Points and Offensive rebounds (early read).');
      expect(screen.getByTestId('change-unchecked').textContent).toBe('No players could be checked over the last 9 games: Assists.');
      cleanup();
      render(<ChangeBoardClient data={{ ...DATA, windows: [{ n: 9, stats: [stats[2]] }] }} />);
      expect(screen.queryByTestId('change-quiet')).toBeNull();
    });

    it('counts a player listed in two stats once, and says how many were checked for each stat', () => {
      render(<ChangeBoardClient data={NINE} />);
      expect(screen.getByTestId('change-status').textContent).toBe('All stats, last 9 games: 3 players shown.');
      const summary = screen.getByTestId('change-summary').textContent!;
      expect(summary).toContain('3 players shown.');
      expect(summary).toContain('at least 19 games');
      expect(screen.getAllByTestId('change-checked').map((x) => x.textContent)).toEqual(['195 players checked.', '200 players checked.', '190 players checked.']);
      cleanup();
      render(<ChangeBoardClient data={DATA} />);
      expect(screen.getAllByTestId('change-checked')[1].textContent).toBe('40 players checked, each of whom attempted at least 20 free throws in each stretch.');
    });

    it('a filter that hides every row of a stat says so and never calls that stat unchanged', () => {
      render(<ChangeBoardClient data={NINE} />);
      pick('Conference', 'West');
      expect(names('Usage rate: Up')).toEqual(['Ball Mover']);
      expect(within(screen.getAllByTestId('change-stat-section')[0]).getAllByText('No players match these filters.')).toHaveLength(1);
      expect(screen.getByTestId('change-quiet').textContent).not.toContain('Assists');
      expect(screen.getByTestId('change-status').textContent).toBe('All stats, last 9 games: 1 player shown.');
    });

    it('uses no betting terms', () => {
      const { container } = render(<ChangeBoardClient data={NINE} />);
      expect(container.textContent).not.toMatch(BANNED_RE);
      pick('Games', '5');
      expect(container.textContent).not.toMatch(BANNED_RE);
    });
  });

  it('a pct board shows percent columns and says no "per minute" when its lists are empty', () => {
    renderStat(DATA);
    pick('Stat', 'ft_pct');
    const table = screen.getByRole('region', { name: 'Improved table' });
    for (const h of ['Earlier %', 'Recent %', 'Change (pp)']) expect(within(table).getByRole('columnheader', { name: h })).toBeInTheDocument();
    expect(within(table).queryByRole('columnheader', { name: /\/36/ })).toBeNull();
    expect(within(table).queryByRole('columnheader', { name: /pts/i })).toBeNull();
    const first = within(table).getAllByTestId('change-row')[0].textContent!;
    expect(first).toContain('71.2');
    expect(first).toContain('84.6');
    expect(first).toContain('+13.4');
    const empty = screen.getAllByRole('note').map((n) => n.textContent).join(' ');
    expect(empty).toContain("No player's free-throw % fell by more than chance explains over the last 18 games.");
    expect(empty).not.toContain('per minute');
    expect(screen.getByTestId('change-summary').textContent).toContain('attempted at least 20 free throws in each stretch');
  });

  it('a true-shooting board states its minimum in true-shooting attempts, not free throws', () => {
    const ts: ChangeBoardPayload = { ...DATA, windows: [{ n: 18, stats: [board('ts_pct', 'True shooting %', 'pct', { min_den: 40, tested: 30 })] }] };
    renderStat(ts, 'ts_pct');
    const summary = screen.getByTestId('change-summary').textContent!;
    expect(summary).toContain('had at least 20 true-shooting attempts (field-goal attempts plus 0.44 of free-throw attempts) in each stretch');
    expect(summary).not.toContain('free throws in each stretch');
  });

  it('a stat the file holds but not for the chosen window says so, names the shown windows and offers them', () => {
    renderStat(DATA);
    pick('Games', '5');
    // Points exists in the file, but not for the last 5 games.
    const note = screen.getByTestId('change-not-shown');
    expect(note.textContent).toContain("Points over the last 5 games isn't shown: in past seasons this view could not tell real changes from chance well enough.");
    expect(note.textContent).toContain('Shown for Points: last 9 and last 18 games.');
    expect(screen.queryAllByTestId('change-row')).toHaveLength(0);
    expect(screen.queryByTestId('change-summary')).toBeNull();
    expect(screen.getByTestId('change-status').textContent).toBe("Points over the last 5 games isn't shown.");
    fireEvent.click(screen.getByRole('button', { name: 'Show last 18 games' }));
    expect(screen.getByLabelText('Games')).toHaveValue('18');
    // The pressed button is gone, so focus moves to the Games menu and the live region announces the new view.
    expect(screen.getByLabelText('Games')).toHaveFocus();
    expect(screen.getByTestId('change-status').textContent).toBe('Points, last 18 games: 4 players shown.');
    expect(screen.queryByTestId('change-not-shown')).toBeNull();
    expect(names('Improved')).toHaveLength(3);
  });

  it('offers only the stats the file holds, once each, and the 5-game window', () => {
    renderStat(DATA);
    const stats = within(screen.getByLabelText('Stat')).getAllByRole('option').map((o) => o.textContent);
    expect(stats).toEqual(['All stats', 'Points', 'Assists', 'Free-throw %']);
    expect(within(screen.getByLabelText('Games')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Last 5', 'Last 9', 'Last 18']);
  });

  it('an early-read view is greyed, says "early read" and gives its past-season counts; a shown view is not', () => {
    const er: ChangeBoardPayload = {
      ...DATA,
      windows: [
        {
          n: 9,
          stats: [
            board('pts', 'Points', 'per36', { improved: [row('1', 'Big Riser', {})] }),
            board('dreb', 'Defensive rebounds', 'per36', {
              status: 'early_read',
              past_listings: { real: 17, chance: 4 },
              improved: [row('6', 'Glass Eater', { earlier: 6.1, recent: 9.0, change: 2.9 })],
            }),
          ],
        },
      ],
    };
    renderStat(er);
    expect(screen.queryByTestId('change-early-read')).toBeNull();
    expect(screen.queryAllByTestId('change-early-read-tag')).toHaveLength(0);
    expect(screen.getByTestId('change-value')).toHaveClass('font-semibold');
    expect(screen.getByTestId('change-value')).not.toHaveClass('text-slate-500');
    expect(screen.queryAllByTestId('change-early-read-row')).toHaveLength(0);
    pick('Stat', 'dreb');
    expect(screen.getByTestId('change-early-read').textContent).toBe(
      'Early read: in past seasons this view listed 17 players on real games against 4 when nothing was changing, close to the bar for showing it. ' +
        'Its values are greyed and marked “early read”: treat these changes as likely, not proven.',
    );
    expect(screen.getAllByTestId('change-early-read-tag').map((t) => t.textContent)).toEqual(['early read', 'early read']);
    // All three values are the faint grey and none is bold (a bold grey reads as plain text), and the row says so in words.
    const cells = within(screen.getByTestId('change-row')).getAllByRole('cell');
    for (const c of cells.slice(1, 4)) {
      expect(c).toHaveClass('text-slate-500');
      expect(c).not.toHaveClass('font-semibold');
    }
    expect(within(screen.getByTestId('change-value')).getByTestId('change-early-read-row')).toHaveTextContent('early read');
    expect(screen.getByTestId('change-status').textContent).toBe('Defensive rebounds, last 9 games (early read): 1 player shown.');
    expect(names('Improved')).toEqual(['Glass Eater']);
  });

  it('usage lists are titled Up and Down, with the same players; other stats keep Improved and Slumped', () => {
    const u: ChangeBoardPayload = {
      ...DATA,
      windows: [
        {
          n: 18,
          stats: [
            board('pts', 'Points', 'per36', { improved: [row('1', 'Big Riser', {})] }),
            board('usg', 'Usage rate', 'pct', {
              improved: [row('7', 'Ball Mover', { earlier: 22.0, recent: 27.5, change: 5.5 })],
              slumped: [row('8', 'Corner Spacer', { earlier: 19.0, recent: 15.0, change: -4.0 })],
            }),
          ],
        },
      ],
    };
    renderStat(u);
    expect(screen.getByRole('heading', { name: /^Improved/ })).toBeInTheDocument();
    pick('Stat', 'usg');
    expect(names('Up')).toEqual(['Ball Mover']);
    expect(names('Down')).toEqual(['Corner Spacer']);
    expect(screen.queryByRole('heading', { name: /^Improved/ })).toBeNull();
    expect(screen.queryByRole('heading', { name: /^Slumped/ })).toBeNull();
  });

  it('a file of schema 1 (no schema_version) shows the unavailable state, never rows', () => {
    const { schema_version: _drop, ...old } = DATA;
    void _drop;
    render(<ChangeBoardClient data={old as ChangeBoardPayload} />);
    expect(screen.getByRole('status').textContent).toContain('not available');
    expect(screen.queryAllByTestId('change-row')).toHaveLength(0);
  });

  it('falls back to the longest shown window when 18 is not in the file', () => {
    renderStat({ ...DATA, rules: { ...DATA.rules, windows: [5, 9] }, windows: DATA.windows.slice(0, 2) });
    expect(screen.getByLabelText('Games')).toHaveValue('9');
  });

  it('shows the estimated start date only, with games since, and a dash when none', () => {
    renderStat(DATA);
    const rows = within(screen.getByRole('region', { name: 'Improved table' })).getAllByTestId('change-row');
    expect(rows[0].textContent).toContain('Dec 2');
    expect(rows[0].textContent).toContain('12 games');
    expect(rows[0].textContent).not.toMatch(/\bto\b/);
    expect(rows[2].textContent).toContain('–');
    expect(within(screen.getByRole('region', { name: 'Slumped table' })).getByTestId('change-row').textContent).toContain('1 game');
    expect(within(screen.getByRole('region', { name: 'Slumped table' })).getByTestId('change-row').textContent).toContain('−4.2');
  });

  it('says plainly when both lists are empty (the spec sentence)', () => {
    renderStat(DATA);
    pick('Stat', 'ast');
    const notes = screen.getAllByRole('note').map((n) => n.textContent);
    expect(notes).toEqual(Array(2).fill("No player's assists per minute changed by more than chance explains over the last 18 games."));
    pick('Games', '9');
    expect(screen.getAllByRole('note')[0].textContent).toBe("No player's assists per minute changed by more than chance explains over the last 9 games.");
  });

  it('when only one list is empty, that list says rose or fell, never that nobody changed', () => {
    const only = (improved: ChangeRow[], slumped: ChangeRow[]): ChangeBoardPayload => ({
      ...DATA,
      windows: [DATA.windows[0], DATA.windows[1], { n: 18, stats: [{ ...DATA.windows[2].stats[0], improved, slumped }, ...DATA.windows[2].stats.slice(1)] }],
    });
    const notes = () => screen.getAllByRole('note').map((n) => n.textContent);
    renderStat(only(DATA.windows[2].stats[0].improved, []));
    expect(notes()).toEqual(["No player's points per minute fell by more than chance explains over the last 18 games."]);
    expect(names('Improved')).toHaveLength(3);
    cleanup();
    renderStat(only([], DATA.windows[2].stats[0].slumped));
    expect(notes()).toEqual(["No player's points per minute rose by more than chance explains over the last 18 games."]);
    expect(notes().join(' ')).not.toContain('changed');
  });

  it('says who was checked, with the games rule and the minutes rule for both stretches', () => {
    renderStat(DATA);
    const summary = screen.getByTestId('change-summary').textContent!;
    expect(summary).toContain('80 players were checked');
    expect(summary).toContain('at least 28 games');
    expect(summary).toContain('averaged 15 or more minutes a game both in their earlier games and in the last 18');
    expect(summary).toContain('played in the last 14 days');
    expect(summary).not.toContain('free throws');
    pick('Games', '9');
    expect(screen.getByTestId('change-summary').textContent).toContain('at least 19 games');
  });

  it('filters hide rows; a filtered-out list says so rather than claiming no change', () => {
    renderStat(DATA);
    pick('Position', 'F');
    expect(names('Improved')).toEqual(['West Forward']);
    expect(screen.getByText('No players match these filters.')).toBeInTheDocument();
    cleanup();
    renderStat(DATA);
    pick('Conference', 'East');
    expect(names('Improved')).toEqual(['Big Riser', 'Young Rookie']);
    pick('Players', 'rookies');
    expect(names('Improved')).toEqual(['Young Rookie']);
    expect(screen.getByTestId('change-summary').textContent).toContain('1 player shown');
  });

  it('stacks the lists on phones and puts them side by side on wide screens', () => {
    const { container } = renderStat(DATA);
    const grid = container.querySelector('[class~="grid-cols-1"][class~="2xl:grid-cols-2"]');
    expect(grid).not.toBeNull();
    expect(grid!.querySelectorAll('section')).toHaveLength(2);
  });

  it('before 150 league games: says when the board opens', () => {
    const waiting = { ...DATA, league_games: 42, through_date: null };
    render(<ChangeBoardClient data={waiting} />);
    expect(screen.getByRole('status').textContent).toContain('the board opens after 150 league games (42 played so far)');
    expect(screen.queryAllByTestId('change-row')).toHaveLength(0);
  });

  it('says so when the file is missing', () => {
    render(<ChangeBoardClient data={null} />);
    expect(screen.getByRole('status').textContent).toContain('not available');
  });

  it('uses no betting terms in the page text', () => {
    const { container } = renderStat(DATA);
    expect(container.textContent).not.toMatch(BANNED_RE);
    // The not-shown state and the pct columns carry their own text.
    pick('Games', '5');
    expect(screen.getByTestId('change-not-shown')).toBeInTheDocument();
    expect(container.textContent).not.toMatch(BANNED_RE);
    pick('Games', '18');
    for (const stat of ['ft_pct', 'usg']) {
      pick('Stat', stat);
      expect(container.textContent).not.toMatch(BANNED_RE);
    }
    expect('odds, playoff odds, log_odds, favorite, favorites, upset, upsets, juice').not.toMatch(BANNED_RE);
  });
});
