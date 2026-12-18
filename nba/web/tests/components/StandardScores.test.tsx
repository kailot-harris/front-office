// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen, fireEvent } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { PercentileCell } from '../../components/fo-shared/PercentileCell';
import { StandardScoreTooltip } from '../../components/fo-shared/StandardScoreTooltip';
import { OutlierMarker, FO_OUTLIER_CSS } from '../../components/fo-shared/OutlierMarker';
import { FO_PERCENTILE_CELL_CSS } from '../../components/fo-shared/PercentileCell';
import { FO_SS_TOOLTIP_CSS } from '../../components/fo-shared/StandardScoreTooltip';
import * as foShared from '../../components/fo-shared';
import {
  formatZ,
  isStandardScoreOutlier,
  ordinalSuffix,
  outlierLabel,
  percentileHeaderLabel,
  percentileOrdinal,
  readStandardScore,
  standardScoreDisplay,
  standardScoreLines,
  zTypeWords,
  type StandardScoreData,
  type StandardScoresBlock,
} from '../../components/fo-shared/standardScores';

/**
 * Percentile cell, tooltip and outlier marker (ZS-2.1, front-office#382). SYNCED FILE:
 * source front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */
afterEach(() => cleanup());

const ranked: StandardScoreData = {
  value: 27.4,
  unit: 'points per game',
  percentile: 91.6,
  z: 1.84,
  zType: 'sqrt',
  peerLabel: 'guards',
  peerCount: 151,
  season: '2026-27',
  sample: 1611,
  sampleUnit: 'minutes',
  sampleMinimum: 1000,
  status: 'ranked',
  basis: 'observed',
  lowerIsBetter: false,
  outlierAbsZ: 2,
  leaguePercentile: 88.2,
  leagueZ: 1.21,
};

describe('standardScores helpers', () => {
  it('ordinal suffixes, including 11th to 13th and 21st', () => {
    const got = [1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 92, 101, 111, 112].map((n) => `${n}${ordinalSuffix(n)}`);
    expect(got).toEqual(['1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '23rd', '92nd', '101st', '111th', '112th']);
  });

  it('percentile ordinal is a whole number from 1st to 99th, never flipped', () => {
    expect(percentileOrdinal(91.6)).toBe('92nd');
    expect(percentileOrdinal(8.4)).toBe('8th');
    expect(percentileOrdinal(0.4)).toBe('1st');
    expect(percentileOrdinal(99.7)).toBe('99th');
    expect(percentileOrdinal(null)).toBeNull();
  });

  it('z types in words', () => {
    expect(zTypeWords('plain')).toBe('standard');
    expect(zTypeWords('log')).toBe('log scale');
    expect(zTypeWords('sqrt')).toBe('square-root scale');
    expect(zTypeWords('logit')).toBe('log-odds scale');
    expect(zTypeWords('normal_score')).toBe('rank-based');
  });

  it('outlier test is |round(z, 2)| >= threshold, both sides, inclusive', () => {
    expect(isStandardScoreOutlier(2)).toBe(true);
    expect(isStandardScoreOutlier(-2)).toBe(true);
    expect(isStandardScoreOutlier(1.996)).toBe(true);
    expect(isStandardScoreOutlier(-1.996)).toBe(true);
    expect(isStandardScoreOutlier(1.994)).toBe(false);
    expect(isStandardScoreOutlier(1.99)).toBe(false);
    expect(isStandardScoreOutlier(2.4, 2.5)).toBe(false);
    expect(isStandardScoreOutlier(null)).toBe(false);
  });

  it('formats z with a sign and labels outliers in words', () => {
    expect(formatZ(1.84)).toBe('+1.84');
    expect(formatZ(-1.2)).toBe('−1.20');
    expect(formatZ(0)).toBe('0.00');
    expect(outlierLabel(2.31, 'guards')).toBe('Outlier: 2.3 standard deviations above other guards');
    expect(outlierLabel(-2.05, 'centers')).toBe('Outlier: 2.1 standard deviations below other centers');
    expect(percentileHeaderLabel('guards', '2026-27')).toBe('Percentile among guards, 2026-27');
    expect(percentileHeaderLabel('guards', '2026-27', 'projection')).toBe('Projected percentile among guards, 2026-27');
  });

  it('display state follows status', () => {
    expect(standardScoreDisplay({ status: 'ranked', percentile: 50 })).toBe('ranked');
    expect(standardScoreDisplay({ status: 'ranked', percentile: null })).toBe('value');
    expect(standardScoreDisplay({ status: 'early_read', percentile: null })).toBe('early_read');
    expect(standardScoreDisplay({ status: 'hidden', percentile: 50 })).toBe('value');
    expect(standardScoreDisplay({ status: 'pending_335', percentile: null })).toBe('value');
    expect(standardScoreDisplay({ status: null, percentile: 50 })).toBe('value');
  });

  it('tooltip lines come in the order of convention 4.2', () => {
    const lines = standardScoreLines({ ...ranked, z: 2.31 });
    expect(lines).toEqual([
      '27.4 points per game',
      'Higher than 92% of guards (151 qualified, 2026-27).',
      'z = +2.31 (square-root scale)',
      'Sample: 1,611 minutes; minimum 1,000 (from the reliability study)',
      'League: 88th, z = +1.21',
      'Outlier: 2.3 standard deviations above other guards (outlier means |z| ≥ 2).',
    ]);
  });

  it('lower-is-better is said in words; projections are labelled', () => {
    const low = standardScoreLines({ ...ranked, percentile: 8.4, lowerIsBetter: true });
    expect(low[1]).toMatch(/^Higher than 8% of guards/);
    expect(low[1]).toMatch(/Lower is better for this stat/);
    const proj = standardScoreLines({ ...ranked, basis: 'projection', sample: null, sampleMinimum: null });
    expect(proj[0]).toBe('27.4 points per game (projected)');
    expect(proj[1]).toMatch(/^Projected: higher than 92% of guards/);
    expect(proj).toContain('A projection from the model, so no sample minimum applies.');
  });

  const block: StandardScoresBlock = {
    convention_version: 1,
    season: '2026-27',
    outlier_abs_z: 2,
    stats: {
      proj_pts: {
        z_type: 'sqrt', lower_is_better: false, peer_groups: { league: 312, position: { G: 151 } },
        sample_unit: 'games', sample_minimum: null, split_half_agreement: null, status: 'ranked', basis: 'projection',
      },
      clutchTsPct: {
        z_type: 'logit', lower_is_better: false, peer_groups: { league: 120 },
        sample_unit: 'FGA', sample_minimum: 50, split_half_agreement: 0.62, status: 'early_read',
      },
      ortg: {
        z_type: 'plain', lower_is_better: false, peer_groups: { league: 30 },
        sample_unit: 'possessions', sample_minimum: 500, split_half_agreement: 0.8, status: 'ranked',
      },
    },
  };

  it('reads snake_case rows with the position group as headline', () => {
    const row = { proj_pts: 27.4, proj_pts_percentile_position: 91.6, proj_pts_z_position: 1.84, proj_pts_percentile_league: 88.2, proj_pts_z_league: 1.21 };
    const d = readStandardScore(row, { standard_scores: block }, 'proj_pts', { position: 'G', peerLabel: 'guards' });
    expect(d).toMatchObject({
      value: 27.4, percentile: 91.6, z: 1.84, zType: 'sqrt', peerCount: 151, season: '2026-27',
      status: 'ranked', basis: 'projection', leaguePercentile: 88.2, leagueZ: 1.21, outlierAbsZ: 2,
    });
  });

  it('reads camelCase rows and nested value objects', () => {
    const camel = readStandardScore({ clutchTsPct: 61.2, clutchTsPctPercentileLeague: null, clutchTsPctZLeague: null }, block, 'clutchTsPct', { sample: 31 });
    expect(camel).toMatchObject({ value: 61.2, percentile: null, z: null, status: 'early_read', basis: 'observed', peerCount: 120, sample: 31, sampleMinimum: 50, sampleUnit: 'FGA' });
    const nested = readStandardScore({ ratings: { ortg: { value: 118.3, percentile_league: 96.7, z_league: 2.05 } } }, block, 'ortg', { path: 'ratings.ortg' });
    expect(nested).toMatchObject({ value: 118.3, percentile: 96.7, z: 2.05, peerCount: 30, leaguePercentile: null });
    const missing = readStandardScore({ pts: 10 }, block, 'pts');
    expect(missing.status).toBeNull();
    expect(standardScoreDisplay(missing)).toBe('value');
  });
});

describe('PercentileCell', () => {
  it('shows the value and the ordinal; the peer label stays out of the cell', () => {
    render(<PercentileCell {...ranked} />);
    const cell = screen.getByTestId('percentile-cell');
    expect(cell.getAttribute('data-state')).toBe('ranked');
    expect(screen.getByTestId('percentile-cell-ordinal').textContent).toBe('92nd percentile');
    const button = screen.getByRole('button', { name: /27\.4\s+92nd percentile/ });
    expect(button.textContent).not.toMatch(/guards/);
    expect(screen.queryByTestId('outlier-marker')).toBeNull();
  });

  it('never flips a lower-is-better percentile', () => {
    render(<PercentileCell {...ranked} percentile={8.4} lowerIsBetter />);
    expect(screen.getByTestId('percentile-cell-ordinal').textContent).toBe('8th percentile');
  });

  it('labels a projected percentile', () => {
    render(<PercentileCell {...ranked} basis="projection" />);
    expect(screen.getByRole('button').textContent).toMatch(/92nd percentile\s*projected/);
  });

  it('adds the outlier marker at |z| >= 2, with the words in the button name', () => {
    render(<PercentileCell {...ranked} z={2.31} compactMarker />);
    const marker = screen.getByRole('img', { name: 'Outlier: 2.3 standard deviations above other guards' });
    expect(marker.getAttribute('data-compact')).toBe('true');
    expect(screen.getByRole('button', { name: /Outlier: 2\.3 standard deviations above other guards/ })).toBeTruthy();
  });

  it('early read: muted value, "early read", sample; no percentile, z or marker', async () => {
    const user = userEvent.setup();
    render(<PercentileCell {...ranked} status="early_read" percentile={null} z={2.5} sample={640} />);
    const cell = screen.getByTestId('percentile-cell');
    expect(cell.getAttribute('data-state')).toBe('early_read');
    expect(screen.getByTestId('percentile-cell-early').textContent).toBe('early read (640 minutes)');
    expect(screen.queryByTestId('percentile-cell-ordinal')).toBeNull();
    expect(screen.queryByTestId('outlier-marker')).toBeNull();
    await user.tab();
    const tip = screen.getByRole('tooltip');
    expect(tip.textContent).toMatch(/Not ranked yet: this stat needs more minutes to be stable \(640 of the 1,000 minimum\)/);
    expect(tip.textContent).not.toMatch(/z =|Higher than/);
  });

  it('early read above the sample minimum gives the reliability reason', () => {
    render(<PercentileCell {...ranked} status="early_read" percentile={null} z={null} sample={1611} />);
    fireEvent.focus(screen.getByRole('button'));
    expect(screen.getByRole('tooltip').textContent).toMatch(/reliability between 0\.5 and 0\.7/);
  });

  it.each(['hidden', 'pending_335'] as const)('%s: value only, no button, percentile, z or marker', (status) => {
    render(<PercentileCell {...ranked} status={status} z={2.5} />);
    expect(screen.getByTestId('percentile-cell').textContent).toBe('27.4');
    expect(screen.queryByRole('button')).toBeNull();
    expect(screen.queryByTestId('outlier-marker')).toBeNull();
  });
});

describe('StandardScoreTooltip', () => {
  it('opens on keyboard focus and closes on Escape and blur', async () => {
    const user = userEvent.setup();
    render(
      <>
        <StandardScoreTooltip {...ranked} />
        <button type="button">next</button>
      </>,
    );
    const button = screen.getByRole('button', { name: 'About this figure' });
    const tip = screen.getByTestId('standard-score-tooltip');
    expect(tip.getAttribute('role')).toBe('tooltip');
    expect(button.getAttribute('aria-describedby')).toBe(tip.id);
    expect(button.getAttribute('aria-expanded')).toBe('false');
    expect(tip.hidden).toBe(true);

    await user.tab();
    expect(button).toHaveFocus();
    expect(button.getAttribute('aria-expanded')).toBe('true');
    expect(tip.hidden).toBe(false);

    await user.keyboard('{Escape}');
    expect(button.getAttribute('aria-expanded')).toBe('false');
    expect(tip.hidden).toBe(true);

    await user.click(button);
    expect(button.getAttribute('aria-expanded')).toBe('true');
    await user.tab();
    expect(screen.getByRole('button', { name: 'next' })).toHaveFocus();
    expect(button.getAttribute('aria-expanded')).toBe('false');
  });

  it('opens on hover and on tap', async () => {
    const user = userEvent.setup();
    render(<StandardScoreTooltip {...ranked} />);
    const button = screen.getByRole('button');
    await user.hover(button);
    expect(button.getAttribute('aria-expanded')).toBe('true');
    await user.unhover(button);
    expect(button.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(button);
    expect(button.getAttribute('aria-expanded')).toBe('true');
  });

  it('lists the lines in order, with the league line and outlier sentence', () => {
    render(<StandardScoreTooltip {...ranked} z={-2.2} zType="log" />);
    const items = screen.getByRole('tooltip', { hidden: true }).querySelectorAll('[data-line]');
    const text = Array.from(items).map((el) => el.textContent);
    expect(text[0]).toBe('27.4 points per game');
    expect(text[1]).toMatch(/^Higher than 92% of guards \(151 qualified, 2026-27\)/);
    expect(text[2]).toBe('z = −2.20 (log scale)');
    expect(text[3]).toMatch(/^Sample: 1,611 minutes; minimum 1,000/);
    expect(text[4]).toBe('League: 88th, z = +1.21');
    expect(text[5]).toMatch(/^Outlier: 2\.2 standard deviations below other guards/);
  });

  it('opens leftward and caps width within viewport margins on narrow screens (#449)', () => {
    const origWidth = window.innerWidth;
    try {
      Object.defineProperty(window, 'innerWidth', { configurable: true, value: 390 });
      render(<StandardScoreTooltip {...ranked} />);
      const button = screen.getByRole('button');
      const tip = screen.getByRole('tooltip', { hidden: true });
      button.getBoundingClientRect = () => ({ left: 350, right: 374, top: 100, bottom: 124, width: 24, height: 24, x: 350, y: 100, toJSON: () => ({}) });
      tip.getBoundingClientRect = () => ({ left: 0, right: 352, top: 0, bottom: 80, width: 352, height: 80, x: 0, y: 0, toJSON: () => ({}) });
      fireEvent.click(button);
      expect(tip.dataset.align).toBe('left');
      expect(tip.style.left).toBe('22px');
      expect(tip.style.maxWidth).toBe('352px');
      cleanup();

      Object.defineProperty(window, 'innerWidth', { configurable: true, value: 360 });
      render(<StandardScoreTooltip {...ranked} />);
      const b360 = screen.getByRole('button');
      const t360 = screen.getByRole('tooltip', { hidden: true });
      b360.getBoundingClientRect = () => ({ left: 320, right: 344, top: 100, bottom: 124, width: 24, height: 24, x: 320, y: 100, toJSON: () => ({}) });
      t360.getBoundingClientRect = () => ({ left: 0, right: 336, top: 0, bottom: 80, width: 336, height: 80, x: 0, y: 0, toJSON: () => ({}) });
      fireEvent.click(b360);
      expect(t360.dataset.align).toBe('left');
      expect(t360.style.left).toBe('12px');
      expect(t360.style.maxWidth).toBe('336px');
      cleanup();

      Object.defineProperty(window, 'innerWidth', { configurable: true, value: 768 });
      render(<StandardScoreTooltip {...ranked} />);
      const b768 = screen.getByRole('button');
      const t768 = screen.getByRole('tooltip', { hidden: true });
      b768.getBoundingClientRect = () => ({ left: 20, right: 44, top: 100, bottom: 124, width: 24, height: 24, x: 20, y: 100, toJSON: () => ({}) });
      t768.getBoundingClientRect = () => ({ left: 0, right: 352, top: 0, bottom: 80, width: 352, height: 80, x: 0, y: 0, toJSON: () => ({}) });
      fireEvent.click(b768);
      expect(t768.dataset.align).toBe('right');
      expect(t768.style.left).toBe('20px');
    } finally {
      Object.defineProperty(window, 'innerWidth', { configurable: true, value: origWidth });
    }
  });
});

describe('OutlierMarker', () => {
  it('shows the diamond, the arrow and the word "Outlier"; nothing below the threshold', () => {
    const { rerender } = render(<OutlierMarker z={2.31} peerLabel="guards" />);
    const marker = screen.getByRole('img', { name: 'Outlier: 2.3 standard deviations above other guards' });
    expect(marker.textContent).toBe('↑Outlier');
    expect(marker.querySelector('svg path')?.getAttribute('fill')).toBe('none');
    expect(marker.getAttribute('data-direction')).toBe('above');
    rerender(<OutlierMarker z={-2} peerLabel="guards" compact />);
    const down = screen.getByRole('img', { name: 'Outlier: 2.0 standard deviations below other guards' });
    expect(down.textContent).toBe('↓');
    rerender(<OutlierMarker z={1.99} peerLabel="guards" />);
    expect(screen.queryByTestId('outlier-marker')).toBeNull();
  });

  it('styles use --fo-* tokens only and cover print and forced colours', () => {
    for (const css of [FO_OUTLIER_CSS, FO_SS_TOOLTIP_CSS, FO_PERCENTILE_CELL_CSS]) {
      expect(css).not.toMatch(/#[0-9a-f]{3,8}\b|rgba?\(/i);
      expect(css).toMatch(/var\(--fo-/);
    }
    expect(FO_OUTLIER_CSS).toMatch(/@media \(forced-colors: active\)/);
    expect(FO_OUTLIER_CSS).toMatch(/@media print/);
  });

  it('is exported from the fo-shared index', () => {
    expect(typeof foShared.PercentileCell).toBe('function');
    expect(typeof foShared.StandardScoreTooltip).toBe('function');
    expect(typeof foShared.OutlierMarker).toBe('function');
    expect(typeof foShared.readStandardScore).toBe('function');
  });
});

describe('StandardScoreTooltip markup (#382 review)', () => {
  it('uses only phrasing elements, so it can sit inside a <p>', () => {
    render(<p><StandardScoreTooltip value={27.4} unit="pts" percentile={92.3} z={1.4} zType="plain" status="ranked" peerLabel="guards" peerCount={120} season="2026-27" /></p>);
    const tip = screen.getByRole('tooltip', { hidden: true });
    expect(tip.tagName).toBe('SPAN');
    expect(tip.querySelectorAll('ul, li, div, p').length).toBe(0);
  });
  it('gives the trigger button a 24px minimum target height', () => {
    expect(FO_SS_TOOLTIP_CSS).toMatch(/\.fo-ss-tip-button\{[^}]*min-height:24px/);
  });
});

describe('standardScoreMethodRow and the moved helpers', () => {
  const meta = (over: Partial<foShared.StandardScoreStatMeta> = {}): foShared.StandardScoreStatMeta => ({
    z_type: 'plain',
    lower_is_better: false,
    peer_groups: { league: 312 },
    sample_unit: 'games_played',
    sample_minimum: 1200,
    split_half_agreement: 0.784,
    status: 'ranked',
    ...over,
  });
  it('writes the same row on every sport', () => {
    expect(foShared.standardScoreMethodRow('pts', 'Points', meta(), 'leaders')).toEqual({
      key: 'pts',
      label: 'Points',
      source: 'leaders',
      status: 'ranked',
      statusText: 'Ranked',
      zType: foShared.zTypeWords('plain'),
      minimumText: '1,200 games played',
      splitHalf: '0.78',
      leagueCount: 312,
    });
  });
  it('uses the unit label when given, and the status words for each status', () => {
    expect(foShared.standardScoreMethodRow('k', 'K', meta(), 'x', 'plate appearances').minimumText).toBe('1,200 plate appearances');
    const hidden = foShared.standardScoreMethodRow('d', 'D', meta({ status: 'hidden', sample_minimum: null, split_half_agreement: null }), 'x');
    expect(hidden).toMatchObject({ statusText: 'Hidden: below 0.5 split-half agreement', minimumText: 'None reached', splitHalf: '—' });
    const pending = foShared.standardScoreMethodRow('p', 'P', meta({ status: 'pending_335', sample_minimum: null }), 'x');
    expect(pending).toMatchObject({ statusText: 'Pending: no reliability curve yet', minimumText: 'Not set yet' });
  });
  it('labels projection stats and gives them no sample gate', () => {
    const row = foShared.standardScoreMethodRow('proj_pts', 'Projected points', meta({ basis: 'projection' }), 'projections');
    expect(row).toMatchObject({ statusText: 'Ranked, labelled projected', minimumText: 'No sample gate (projection)' });
  });
  it('sorts nulls last and reads a card status', () => {
    expect([3, null, 1, 2].sort((a, b) => foShared.compareNullsLast(a, b, 'desc'))).toEqual([3, 2, 1, null]);
    expect([3, null, 1].sort((a, b) => foShared.compareNullsLast(a, b, 'asc'))).toEqual([1, 3, null]);
    expect(foShared.leaderCardStatus('pts', { stats: { pts: meta({ status: 'early_read' }) } } as unknown as foShared.StandardScoresBlock)).toBe('early_read');
    expect(foShared.leaderCardStatus('pts', null)).toBeNull();
  });
});
