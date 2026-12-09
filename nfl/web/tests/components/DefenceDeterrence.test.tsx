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
  team_name: 'Test Defence',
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
      'Opponents threw deep middle 3.2 points less often against this defence than those offences did against other defences.',
    );
    expect(screen.getByTestId('deterrence-run-sentence').textContent).toMatch(/^Early read, 380 plays: Opponents ran at left end 2.5 points more often against this defence/);
  });

  it('carries direction by sign, glyph and bar side, not colour alone', () => {
    renderPanel();
    const deep = screen.getAllByTestId('deterrence-pass-cell').find((c) => c.dataset.cell === 'deep_middle')!;
    expect(deep.textContent).toContain('▼');
    expect(deep.textContent).toContain('−3.2 pts');
    expect(deep.querySelector('[data-direction="below"]')).not.toBeNull();
    const left = screen.getAllByTestId('deterrence-pass-cell').find((c) => c.dataset.cell === 'short_left')!;
    expect(left.textContent).toContain('▲');
    expect(left.querySelector('[data-direction="above"]')).not.toBeNull();
  });

  it('applies the tiers: percentile when ranked, early read greyed and labelled, hidden withheld', () => {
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

describe('figureSentence', () => {
  it('words contest figures against this defence', () => {
    expect(figureSentence('pass', 'deep_middle', 'success_rate', ranked(-4.1))).toBe(
      "Opponents' success rate on deep middle throws was 4.1 points lower against this defence than those offences' rate against other defences.",
    );
    expect(figureSentence('run', 'middle', 'epa_per_play', ranked(0.08))).toBe(
      'Opponents gained 0.08 EPA per play more on runs up the middle against this defence than those offences did against other defences.',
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
