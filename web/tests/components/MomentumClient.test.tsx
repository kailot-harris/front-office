/**
 * /momentum board client (#226). Reads the real momentum_board.json; fixtures
 * are deep copies of it with one field changed, used where today's data has no
 * example (no team currently carries last season's games, and every team has a
 * key-players value).
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MomentumClient, carriedLabel, sortRows } from '@/components/MomentumClient';
import type { MomentumPayload } from '@/lib/momentumTypes';

const DATA: MomentumPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'),
);
const clone = (): MomentumPayload => JSON.parse(JSON.stringify(DATA));
const D = String(DATA.default_window);
const windowLabel = (w: number | string) => DATA.boards[String(w)].label;

const teamRows = () => Array.from(document.querySelectorAll<HTMLElement>('tbody tr[data-team]'));
const teamOrder = () => teamRows().map((r) => r.dataset.team);
const rowFor = (team: string) => document.querySelector<HTMLElement>(`tr[data-team="${team}"]`)!;
const expand = async (user: ReturnType<typeof userEvent.setup>, team: string) => {
  await user.click(within(rowFor(team)).getByRole('button', { expanded: false }));
  return screen.getByTestId('momentum-detail');
};

describe('MomentumClient: header and not-a-forecast', () => {
  it('says the board is a description, not a forecast', () => {
    render(<MomentumClient data={DATA} />);
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Momentum Board');
    expect(screen.getByText('Which teams are trending up or down.', { exact: false })).toBeInTheDocument();
    const note = screen.getByTestId('momentum-not-forecast');
    expect(note).toHaveTextContent('not a forecast');
    expect(note).toHaveTextContent('beyond Elo');
  });

  it('links to the full methodology page', () => {
    render(<MomentumClient data={DATA} />);
    expect(screen.getByRole('link', { name: 'Full methodology and everything we tested' })).toHaveAttribute(
      'href',
      '/momentum/methodology',
    );
  });

  it('shows an unavailable message without data', () => {
    render(<MomentumClient data={null} />);
    expect(screen.getByText(/unavailable/)).toBeInTheDocument();
  });
});

describe('MomentumClient: windows', () => {
  it('opens on default_window with every team, ranked teams in rank order', () => {
    render(<MomentumClient data={DATA} />);
    expect(screen.getByRole('button', { name: windowLabel(D) })).toHaveAttribute('aria-pressed', 'true');
    expect(teamRows()).toHaveLength(DATA.boards[D].rows.length);
    const ranked = DATA.boards[D].rows.filter((r) => r.ranked).sort((a, b) => a.rank! - b.rank!);
    expect(teamOrder().slice(0, ranked.length)).toEqual(ranked.map((r) => r.team));
  });

  it('offers windows 3, 6 and 9 and labels the noisiest one', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    expect(DATA.windows).toEqual([3, 6, 9]);
    const noisiest = DATA.methods.windows.noisiest;
    expect(windowLabel(noisiest)).toMatch(/noisiest/);
    await user.click(screen.getByRole('button', { name: windowLabel(noisiest) }));
    expect(screen.getByRole('button', { name: windowLabel(noisiest) })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByTestId('momentum-noisiest')).toHaveTextContent(DATA.methods.windows.note);
    for (const w of DATA.windows.filter((x) => x !== noisiest)) {
      await user.click(screen.getByRole('button', { name: windowLabel(w) }));
      expect(screen.queryByTestId('momentum-noisiest')).toBeNull();
      expect(teamRows()).toHaveLength(DATA.boards[String(w)].rows.length);
    }
  });
});

describe('MomentumClient: carried games', () => {
  it('labels a row whose window includes last season, regressed to the mean', () => {
    const data = clone();
    // One carried row only, whatever today's board carries.
    for (const r of data.boards[D].rows) {
      r.carried_games = 0;
      r.current_season_games_in_window = r.games_in_window;
      r.carried_from_season = null;
    }
    const row = data.boards[D].rows[0];
    row.carried_games = 2;
    row.current_season_games_in_window = row.games_in_window - 2;
    row.carried_from_season = data.season - 1;
    data.boards[D].carried_team_count = 1;
    render(<MomentumClient data={data} />);
    const label = within(rowFor(row.team)).getByTestId('carried-label');
    expect(label).toHaveTextContent(`Includes 2 games from ${data.season - 1}, regressed to the mean`);
    expect(screen.getByTestId('momentum-carried-note')).toHaveTextContent('1 team');
    expect(screen.getAllByTestId('carried-label')).toHaveLength(1);
  });

  it('shows no carried label when carried_games is 0', () => {
    render(<MomentumClient data={DATA} />);
    const carried = DATA.boards[D].rows.filter((r) => r.carried_games > 0).length;
    expect(screen.queryAllByTestId('carried-label')).toHaveLength(carried);
    expect(carriedLabel({ ...DATA.boards[D].rows[0], carried_games: 0 }, 'mean_regress')).toBeNull();
  });
});

describe('MomentumClient: sorting', () => {
  it.each(DATA.sort_options.map((o) => o.key))('sorts by %s from the select', async (key) => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    await user.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), key);
    const opt = DATA.sort_options.find((o) => o.key === key)!;
    expect(teamOrder()).toEqual(sortRows(DATA.boards[D].rows, key, opt.descending).map((r) => r.team));
  });

  it('has a sortable opponent-adjusted margin column', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    const label = DATA.sort_options.find((o) => o.key === 'opponent_adjusted_margin')!.label;
    const header = screen.getByRole('columnheader', { name: new RegExp(label) });
    expect(header).toHaveAttribute('aria-sort', 'none');
    await user.click(within(header).getByRole('button', { name: new RegExp(`^${label}`) }));
    expect(header).toHaveAttribute('aria-sort', 'descending');
    const vals = teamOrder()
      .map((t) => DATA.boards[D].rows.find((r) => r.team === t)!)
      .filter((r) => r.ranked)
      .map((r) => r.sort_keys.opponent_adjusted_margin)
      .filter((v): v is number => v !== null);
    expect([...vals].sort((a, b) => b - a)).toEqual(vals);
    await user.click(within(header).getByRole('button', { name: new RegExp(`^${label}`) }));
    expect(header).toHaveAttribute('aria-sort', 'ascending');
  });

  it('puts unranked teams last', () => {
    const rows = sortRows(DATA.boards['3'].rows, 'combined_score', true);
    const firstUnranked = rows.findIndex((r) => !r.ranked);
    if (firstUnranked >= 0) expect(rows.slice(firstUnranked).every((r) => !r.ranked)).toBe(true);
  });
});

describe('MomentumClient: expanded row', () => {
  const team = DATA.boards[D].rows.find((r) => r.ranked)!.team;

  it('shows raw flag values with no significance badge', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    const detail = await expand(user, team);
    expect(within(detail).getByRole('heading', { name: 'Key numbers' })).toBeInTheDocument();
    expect(within(detail).getByRole('heading', { name: 'EPA splits' })).toBeInTheDocument();
    const row = DATA.boards[D].rows.find((r) => r.team === team)!;
    for (const f of row.flags.filter((x) => x.group !== 'availability')) {
      const card = within(detail).getByTestId(`flag-${f.key}`);
      const def = DATA.methods.flags.definitions.find((d) => d.key === f.key)!;
      expect(card).toHaveTextContent(def.label);
      expect(card).toHaveTextContent(f.value === null ? `Missing: ${f.null_reason}` : `Raw value${f.value}`);
    }
    expect(detail.textContent).not.toMatch(/Significant/);
    expect(detail.textContent).toContain(DATA.methods.flags.significance_hidden_reason);
  });

  // Both starting-QB cases are set on a clone: on a given night the team's real
  // value may be null (starting QB unknown for one of the window's games).
  const qbFlagOf = (data: MomentumPayload) =>
    data.boards[D].rows.find((r) => r.team === team)!.flags.find((f) => f.key === 'starting_qb_change')!;

  it('shows the starting-QB change as context only, with the current starter', async () => {
    const user = userEvent.setup();
    const data = clone();
    const flag = qbFlagOf(data);
    flag.value = 1;
    flag.null_reason = undefined;
    flag.detail = { current_starter: { id: 'fixture-qb', name: 'Fixture Starter' } };
    render(<MomentumClient data={data} />);
    const detail = await expand(user, team);
    const qb = within(detail).getByTestId('qb-change');
    expect(qb).toHaveTextContent('1 starting-QB change');
    expect(qb).toHaveTextContent('current starter Fixture Starter');
    expect(qb).toHaveTextContent('Context only');
  });

  it('draws no starting-QB note when the value is unknown, only the reason', async () => {
    const user = userEvent.setup();
    const data = clone();
    const flag = qbFlagOf(data);
    flag.value = null;
    flag.null_reason = "starting QB unknown for 1 of the window's games this season";
    flag.detail = undefined;
    render(<MomentumClient data={data} />);
    const detail = await expand(user, team);
    expect(within(detail).queryByTestId('qb-change')).toBeNull();
    const section = within(detail).getByRole('region', { name: 'Starting-QB change' });
    expect(section).toHaveTextContent(`Missing: ${flag.null_reason}`);
    expect(section).not.toHaveTextContent('Context only');
  });

  it('shows key players missing as a raw value, or its null reason', async () => {
    const user = userEvent.setup();
    const data = clone();
    const kpm = data.boards[D].rows.find((r) => r.team === team)!.flags.find((f) => f.key === 'key_players_missing')!;
    // Set both cases on the clone: on a given night the team's real value may be
    // null (snap counts for the latest games arrive after the pipeline runs).
    kpm.value = 2;
    kpm.null_reason = undefined;
    render(<MomentumClient data={data} />);
    let detail = await expand(user, team);
    expect(within(detail).getByTestId('key-players-missing')).toHaveTextContent('Raw value 2');
    document.body.innerHTML = '';

    kpm.value = null;
    kpm.null_reason = 'no injury report published for this window';
    render(<MomentumClient data={data} />);
    detail = await expand(user, team);
    expect(within(detail).getByTestId('key-players-missing')).toHaveTextContent(
      'Missing: no injury report published for this window',
    );
  });

  it('shows a missing value with its reason, never a filled number', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    await user.click(screen.getByRole('button', { name: windowLabel(3) }));
    // Only luck and context flags render as flag cards; the availability flags
    // (starting-QB change, key players missing) have their own sections, tested below.
    const isCard = (f: { group: string; value: unknown; null_reason?: string | null }) =>
      (f.group === 'luck' || f.group === 'context') && f.value === null && !!f.null_reason;
    const row = DATA.boards['3'].rows.find((r) => r.flags.some(isCard));
    if (!row) return;
    const flag = row.flags.find(isCard)!;
    const detail = await expand(user, row.team);
    expect(within(detail).getByTestId(`flag-${flag.key}`)).toHaveTextContent(`Missing: ${flag.null_reason}`);
  });

  it('shows a missing starting-QB change or key-players value with its reason in its own section', async () => {
    const user = userEvent.setup();
    const data = clone();
    const row = data.boards['3'].rows[0];
    const reasons: Record<string, string> = {
      starting_qb_change: 'starting QB unknown for 1 of the window\'s games this season',
      key_players_missing: 'snap counts not yet available for 1 of the window\'s 3 games this season',
    };
    for (const f of row.flags) {
      if (f.key in reasons) {
        f.value = null;
        f.null_reason = reasons[f.key];
      }
    }
    render(<MomentumClient data={data} />);
    await user.click(screen.getByRole('button', { name: windowLabel(3) }));
    const detail = await expand(user, row.team);
    expect(within(detail).getByRole('region', { name: 'Starting-QB change' })).toHaveTextContent(
      `Missing: ${reasons.starting_qb_change}`,
    );
    expect(within(detail).getByRole('region', { name: 'Key players missing' })).toHaveTextContent(
      `Missing: ${reasons.key_players_missing}`,
    );
  });
});

describe('MomentumClient: methods panel', () => {
  it('states the flat surface, the weights in use and why badges are hidden', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    await user.click(screen.getByRole('button', { name: 'How this is calculated' }));
    const panel = screen.getByTestId('methods-panel');
    expect(within(panel).getByTestId('flat-surface')).toHaveTextContent(DATA.methods.combined_score.flat_surface);
    expect(within(panel).getByTestId('badges-hidden')).toHaveTextContent(DATA.methods.flags.significance_hidden_reason);
    expect(panel).toHaveTextContent(DATA.methods.summary);
    const table = within(panel).getByTestId('weights-in-use');
    for (const w of DATA.windows) {
      const tr = within(table).getByRole('row', { name: new RegExp(`^${w} games`) });
      const weights = DATA.methods.combined_score.weights[String(w)];
      const cells = within(tr).getAllByRole('cell').map((c) => Number(c.textContent));
      expect(cells).toEqual([weights.form, weights.trend, weights.residual, weights.elo_change]);
    }
  });
});
