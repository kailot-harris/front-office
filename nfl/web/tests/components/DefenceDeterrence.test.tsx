/**
 * Defence deterrence charts (front-office#339). The team below is a test fixture, not
 * published data. Checks the plain sentence, the non-colour-only diverging scale (sign,
 * glyph, bar side), the tiers (ranked shows a percentile, early read greyed and labelled with
 * its sample, hidden withholds the value), the z-score only in tooltip / detail, the limits,
 * and that /passing keeps the quarterback view as its default.
 */
import React from 'react';
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { DefenceDeterrencePanel } from '../../components/defence/DefenceDeterrencePanel';
import { PassingViews } from '../../components/defence/PassingViews';
import {
  PASS_CELL_ORDER,
  RUN_LANE_ORDER,
  figureSentence,
  type DeterrenceFigure,
  type DeterrencePayload,
  type DeterrenceTeam,
} from '../../lib/defenceDeterrence';

const fig = (o: Partial<DeterrenceFigure>): DeterrenceFigure => ({
  tier: 'hidden',
  sample: 40,
  value: null,
  observed: null,
  expected: null,
  lo: null,
  hi: null,
  percentile: null,
  z: null,
  rank: null,
  ranked_teams: null,
  ...o,
});
const ranked = (value: number) =>
  fig({ tier: 'ranked', sample: 400, value, observed: 10 + value, expected: 10, lo: value - 2, hi: value + 2, percentile: 12, z: -1.37, rank: 28, ranked_teams: 32 });
const early = (value: number) => fig({ tier: 'early_read', sample: 380, value, observed: 20 + value, expected: 20, lo: value - 3, hi: value + 3 });

const TEAM: DeterrenceTeam = {
  team: 'TST',
  team_name: 'Test Defense',
  games: 12,
  pass_plays: 400,
  run_plays: 280,
  pass_grid: PASS_CELL_ORDER.map((id) => {
    const [depth, direction] = id.split('_') as ['short' | 'deep', 'left' | 'middle' | 'right'];
    return {
      id,
      depth,
      direction,
      plays: 50,
      mean_air_yards: depth === 'deep' ? 24 : 4,
      deterrence: id === 'deep_middle' ? ranked(-3.2) : id === 'short_left' ? early(1.4) : fig({}),
      success_rate: fig({}),
      epa_per_play: fig({}),
    };
  }),
  run_lanes: RUN_LANE_ORDER.map((id) => ({
    id,
    plays: 40,
    deterrence: id === 'left_end' ? early(2.5) : fig({}),
    success_rate: fig({}),
    epa_per_play: fig({}),
  })),
};
const LIMITS = ['Cells and lanes come from charted direction and depth, not field coordinates.', 'No alignment data.'];

/** The same defence with the coarser groupings and pooled contest (front-office#358). */
const group = (ids: string[], det: (id: string) => DeterrenceFigure, sr: (id: string) => DeterrenceFigure = () => fig({})) =>
  ids.map((id) => ({ id, plays: 100, deterrence: det(id), success_rate: sr(id), epa_per_play: fig({}) }));
const TEAM_V: DeterrenceTeam = {
  ...TEAM,
  views: {
    pass_direction: group(['right', 'left', 'middle'], (id) => (id === 'middle' ? early(-2.1) : fig({}))),
    pass_depth: group(['short', 'deep'], () => fig({}), (id) => (id === 'short' ? ranked(-3.4) : fig({}))),
    run_direction: group(['left', 'middle', 'right'], (id) => (id === 'left' ? early(1.8) : fig({}))),
    run_inside_outside: group(['inside', 'outside'], () => fig({})),
  },
  pooled_contest: {
    pass: { plays: 400, success_rate: ranked(-2.6), epa_per_play: early(-0.04) },
    run: { plays: 280, success_rate: fig({ sample: 280 }), epa_per_play: fig({ sample: 280 }) },
  },
};
const DEFAULTS = {
  pass: { view: 'pass_depth' as const, majority_shown: false, shown_share: 0.33 },
  run: { view: 'run_direction' as const, majority_shown: false, shown_share: 0.22 },
};

const renderPanel = () =>
  render(<DefenceDeterrencePanel team={TEAM} season={2026} throughWeek={13} limits={LIMITS} />);

describe('DefenceDeterrencePanel', () => {
  it('draws a 3 x 2 pass grid and 7 run lanes', () => {
    renderPanel();
    expect(screen.getAllByTestId('deterrence-pass-cell')).toHaveLength(6);
    expect(screen.getAllByTestId('deterrence-run-lane')).toHaveLength(7);
  });

  it('writes the plain sentence from the largest ranked shift', () => {
    renderPanel();
    expect(screen.getByTestId('deterrence-pass-sentence').textContent).toBe(
      'Opponents threw deep middle 3.2 points less often against this defense than those offenses did against other defenses.',
    );
    expect(screen.getByTestId('deterrence-run-sentence').textContent).toMatch(/^Early read, 380 plays: Opponents ran at left end 2.5 points more often against this defense/);
  });

  it('carries direction by sign, glyph and bar side, not color alone', () => {
    renderPanel();
    const deep = screen.getAllByTestId('deterrence-pass-cell').find((c) => c.dataset.cell === 'deep_middle')!;
    expect(deep.textContent).toContain('▼');
    expect(deep.textContent).toContain('−3.2 pts');
    expect(deep.querySelector('[data-direction="below"]')).not.toBeNull();
    const left = screen.getAllByTestId('deterrence-pass-cell').find((c) => c.dataset.cell === 'short_left')!;
    expect(left.textContent).toContain('▲');
    expect(left.querySelector('[data-direction="above"]')).not.toBeNull();
  });

  it('applies the tiers: percentile when ranked, early read grayed and labeled, hidden withheld', () => {
    renderPanel();
    const cells = screen.getAllByTestId('deterrence-pass-cell');
    const deep = cells.find((c) => c.dataset.cell === 'deep_middle')!;
    expect(deep.dataset.tier).toBe('ranked');
    expect(deep.textContent).toContain('12th percentile');
    const left = cells.find((c) => c.dataset.cell === 'short_left')!;
    expect(left.dataset.tier).toBe('early_read');
    expect(left.textContent).toContain('Early read');
    expect(left.textContent).not.toMatch(/percentile/);
    expect(left.textContent).toContain('Early read, 380 plays');
    const hidden = cells.find((c) => c.dataset.cell === 'deep_left')!;
    expect(hidden.dataset.tier).toBe('hidden');
    expect(hidden.textContent).toContain('Not reliable yet');
    expect(hidden.textContent).toContain('No reliable read on deep left throws yet (40 plays).');
    expect(hidden.textContent).not.toMatch(/pts/);
  });

  it('keeps the z-score to the tooltip and the detail panel', () => {
    renderPanel();
    const panel = screen.getByTestId('deterrence-panel');
    expect(panel.textContent).not.toMatch(/z-score -1\.37|−1\.37|-1\.37/);
    const deep = screen.getAllByTestId('deterrence-pass-cell').find((c) => c.dataset.cell === 'deep_middle')!;
    expect(deep.getAttribute('title')).toContain('z-score -1.37');
    fireEvent.click(deep);
    const detail = screen.getByTestId('deterrence-detail');
    expect(detail.textContent).toContain('-1.37');
    expect(detail.textContent).toContain('−3.2 pts (−5.2 pts to −1.2 pts)');
  });

  it('switches figure and states the limits', () => {
    renderPanel();
    fireEvent.click(screen.getByTestId('deterrence-stat-success_rate'));
    expect(screen.getByTestId('deterrence-stat-success_rate').getAttribute('aria-pressed')).toBe('true');
    const limits = within(screen.getByTestId('deterrence-limits'));
    expect(limits.getByText(/not field coordinates/)).toBeTruthy();
  });

  it('uses no betting words and no causal wording', () => {
    renderPanel();
    const text = screen.getByTestId('deterrence-panel').textContent ?? '';
    expect(text).not.toMatch(/\b(bets?|betting|wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|spreads?|over\/under|gambling)\b/i);
    expect(text).not.toMatch(/\b(because|caused|forced|took away|shut down)\b/i);
  });
});

describe('DefenceDeterrencePanel coarser groupings (#358)', () => {
  const renderV = () =>
    render(<DefenceDeterrencePanel team={TEAM_V} season={2026} throughWeek={13} limits={LIMITS} defaults={DEFAULTS} />);

  it('opens each family on the published default grouping', () => {
    renderV();
    expect(screen.getByTestId('deterrence-view-pass_depth').getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByTestId('deterrence-view-run_direction').getAttribute('aria-pressed')).toBe('true');
    const charts = screen.getAllByTestId('deterrence-group-chart');
    expect(charts.map((c) => c.dataset.view)).toEqual(['pass_depth', 'run_direction']);
    expect(screen.queryAllByTestId('deterrence-pass-cell')).toHaveLength(0);
    expect(screen.queryAllByTestId('deterrence-run-lane')).toHaveLength(0);
  });

  it('draws the groups in field order and says when no grouping has a majority', () => {
    renderV();
    const run = screen.getAllByTestId('deterrence-group-chart')[1];
    expect(within(run).getAllByTestId('deterrence-group-cell').map((c) => c.dataset.cell)).toEqual(['left', 'middle', 'right']);
    expect(screen.getByTestId('deterrence-no-majority-pass').textContent).toMatch(/No grouping has most of its figures/);
    expect(screen.getByTestId('deterrence-run-sentence').textContent).toMatch(/^Early read, 380 plays: Opponents ran to the left 1.8 points more often against this defense/);
  });

  it('keeps the 6-cell grid and the 7 lanes as the detail view', () => {
    renderV();
    fireEvent.click(screen.getByTestId('deterrence-view-pass_grid'));
    fireEvent.click(screen.getByTestId('deterrence-view-run_lanes'));
    expect(screen.getAllByTestId('deterrence-pass-cell')).toHaveLength(6);
    expect(screen.getAllByTestId('deterrence-run-lane')).toHaveLength(7);
    expect(screen.queryByTestId('deterrence-no-majority-pass')).toBeNull();
  });

  it('shows a ranked group with its percentile and opens its detail', () => {
    renderV();
    fireEvent.click(screen.getByTestId('deterrence-stat-success_rate'));
    const short = screen.getAllByTestId('deterrence-group-cell').find((c) => c.dataset.cell === 'short')!;
    expect(short.dataset.tier).toBe('ranked');
    expect(short.textContent).toContain('12th percentile');
    fireEvent.click(short);
    expect(screen.getByTestId('deterrence-detail').textContent).toContain('Short passes against this defense (100 plays)');
  });

  it('shows contest pooled over all plays, and withholds it when hidden', () => {
    renderV();
    const pass = screen.getByTestId('deterrence-pooled-pass');
    expect(pass.textContent).toContain('All charted passes together (400 plays)');
    expect(pass.textContent).toContain('12th percentile');
    expect(pass.textContent).toContain(
      "Opponents' success rate on all charted throws was 2.6 points lower against this defense than those offenses' rate against other defenses.",
    );
    expect(screen.getByTestId('deterrence-pooled-run').textContent).toContain('No reliable read on contest over all runs yet.');
  });

  it('uses no betting words and no causal wording', () => {
    renderV();
    const text = screen.getByTestId('deterrence-panel').textContent ?? '';
    expect(text).not.toMatch(/(bets?|betting|wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|spreads?|over\/under|gambling)/i);
    expect(text).not.toMatch(/(because|caused|forced|took away|shut down)/i);
  });
});

describe('figureSentence', () => {
  it('words the coarser groups plainly', () => {
    expect(figureSentence('pass', 'deep', 'deterrence', early(-1.5))).toBe(
      'Early read, 380 plays: Opponents threw deep 1.5 points less often against this defense than those offenses did against other defenses.',
    );
    expect(figureSentence('pass', 'middle', 'success_rate', fig({ sample: 9 }))).toBe('No reliable read on throws over the middle yet (9 plays).');
    expect(figureSentence('run', 'outside', 'deterrence', ranked(2))).toBe(
      'Opponents ran outside 2.0 points more often against this defense than those offenses did against other defenses.',
    );
  });

  it('words contest figures against this defense', () => {
    expect(figureSentence('pass', 'deep_middle', 'success_rate', ranked(-4.1))).toBe(
      "Opponents' success rate on deep middle throws was 4.1 points lower against this defense than those offenses' rate against other defenses.",
    );
    expect(figureSentence('run', 'middle', 'epa_per_play', ranked(0.08))).toBe(
      'Opponents gained 0.08 EPA per play more on runs up the middle against this defense than those offenses did against other defenses.',
    );
    expect(figureSentence('run', 'right_end', 'deterrence', fig({ sample: 12 }))).toBe('No reliable read on runs at right end yet (12 plays).');
  });
});

describe('PassingViews', () => {
  const payload = {
    generated_at: '2026-12-09T06:00:00Z',
    season: 2026,
    through_week: 13,
    limits: LIMITS,
    teams: [TEAM],
  } as unknown as DeterrencePayload;

  it('keeps the quarterback throw maps as the default view', () => {
    render(<PassingViews qbView={<p data-testid="qb-view">QB maps</p>} deterrence={payload} />);
    expect(screen.getByTestId('qb-view')).toBeTruthy();
    expect(screen.queryByTestId('deterrence-view')).toBeNull();
    fireEvent.click(screen.getByTestId('passing-view-defence'));
    expect(screen.getByTestId('deterrence-view')).toBeTruthy();
    expect(screen.queryByTestId('qb-view')).toBeNull();
    expect(screen.getAllByTestId('deterrence-pass-cell')).toHaveLength(6);
  });

  it('says the view is unavailable without data', () => {
    render(<PassingViews qbView={<p>QB</p>} deterrence={null} />);
    fireEvent.click(screen.getByTestId('passing-view-defence'));
    expect(screen.getByTestId('deterrence-unavailable')).toBeTruthy();
  });
});
