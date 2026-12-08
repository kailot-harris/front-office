/**
 * /rotations/methodology content: sections in order, the stat and floor
 * tables from the shared constants, the fluke-rate wording and the "as of" line.
 */
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { RotationMethodology } from '@/components/rotations/RotationMethodology';
import { ROTATION_FLOOR_ROWS, ROTATION_METHODOLOGY as M } from '@/lib/rotationMethodology';
import {
  ROTATION_ESTIMATE_MINUTES_DEFAULT,
  ROTATION_ESTIMATE_MINUTES_OPTIONS,
  ROTATION_STAT_META,
} from '@/lib/rotationsConfig';

const SECTIONS = [
  'What this is',
  'The stats and their two groups',
  'What "adjusted" means',
  'Intervals',
  'The bar a card must clear',
  'The ranked pairings list',
  'Minute floors',
  'Raw vs adjusted, and why the explorer is raw',
  'Sample tiers in the explorer',
  'Data and refresh',
];

describe('RotationMethodology', () => {
  it('renders one h1 and the ten section headings in order', () => {
    render(<RotationMethodology generatedAt={null} />);
    expect(screen.getAllByRole('heading', { level: 1 })).toHaveLength(1);
    expect(screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent)).toEqual(SECTIONS);
  });

  it('shows no freshness line without an index file, and the updated line with one (#267)', () => {
    const { unmount } = render(<RotationMethodology generatedAt={null} />);
    expect(screen.queryByTestId('rotation-methodology-as-of')).toBeNull();
    unmount();
    render(<RotationMethodology generatedAt="2026-12-01T12:34:56Z" />);
    expect(screen.getByTestId('rotation-methodology-as-of')).toHaveTextContent(
      'Updated 2026-12-01 12:34 UTC · Source: ESPN play-by-play via hoopR',
    );
  });

  it('lists every stat with its group, and every floor with its reliability', () => {
    render(<RotationMethodology generatedAt={null} />);
    const statsTable = screen.getByRole('table', { name: /Rotation stats/ });
    expect(within(statsTable).getAllByRole('row')).toHaveLength(Object.keys(ROTATION_STAT_META).length + 1);
    expect(within(screen.getByTestId('stat-row-usage')).getByText('Style')).toBeInTheDocument();
    expect(within(screen.getByTestId('stat-row-net_rating')).getByText('Impact')).toBeInTheDocument();

    const floorsTable = screen.getByRole('table', { name: /Minimum shared minutes/ });
    expect(within(floorsTable).getAllByRole('columnheader')[0]).toHaveAttribute('scope', 'col');
    for (const r of ROTATION_FLOOR_ROWS) {
      const row = screen.getByTestId(`floor-row-${r.stat}`);
      expect(within(row).getByRole('rowheader')).toHaveAttribute('scope', 'row');
      expect(row).toHaveTextContent(r.floor.toLocaleString('en-US'));
      expect(row).toHaveTextContent(`(${r.band})`);
    }
    expect(screen.getByTestId('floor-row-ts_pct')).toHaveTextContent('0.247 (800+)');
    expect(screen.getByTestId('floor-row-usage')).toHaveTextContent('0.60 (200-300)');
  });

  it('states the bar and the fluke rate honestly', () => {
    const { container } = render(<RotationMethodology generatedAt={null} />);
    const text = container.textContent ?? '';
    expect(text).toContain('Benjamini-Hochberg correction at 10%');
    expect(text).toContain('limit flukes to about 1 in 10 of the findings that pass');
    expect(text).toContain(`${M.calibration.seeds} synthetic seasons`);
    expect(text).toContain('about 8% of teams, or 1 in 13, still showed a false card');
    expect(text).not.toMatch(/somewhat small|1 team in 5/);
    expect(text).toContain('treat a single card as a lead to look into, not proof');
    expect(text).toContain(`refitted ${M.bootstrapN.toLocaleString('en-US')} times`);
    expect(text).toContain(`at most ${M.maxCards} cards, and at most ${M.maxCardsPerPair} for any one pair`);
    expect(text).toMatch(/does not prove the pairing caused it/);
  });

  it('explains the ranked list: order, shrinkage, bar, minutes options from config and Strong at the configured q', () => {
    const { container } = render(<RotationMethodology generatedAt={null} />);
    const section = container.querySelector('#ranked');
    expect(section).not.toBeNull();
    const text = section?.textContent ?? '';
    expect(text).toContain('ranked by estimated effect, best for the team first');
    expect(text).toContain('defensive rating, turnover rate and opponent eFG%');
    expect(text).toContain('The order is not a statement of certainty');
    expect(text).toContain(`weight of ${M.ridgePriorMinutes} minutes of play at zero`);
    expect(text).toContain(`${M.intervalPercent}% bootstrap interval`);
    expect(text).toContain('Clear of zero:');
    expect(text).toContain('Too early to tell:');
    const opts = ROTATION_ESTIMATE_MINUTES_OPTIONS.map((m) => m.toLocaleString('en-US'));
    const joined = `${opts.slice(0, -1).join(', ')} and ${opts[opts.length - 1]}`;
    expect(text).toContain(`${ROTATION_ESTIMATE_MINUTES_OPTIONS.length} minutes-together options: ${joined} minutes`);
    expect(text).toContain(`pages open on ${ROTATION_ESTIMATE_MINUTES_DEFAULT}`);
    expect(text).toContain('each option is its own model fit');
    expect(text).toContain(`${M.fdrMethodName} correction at ${Math.round(M.fdrQ * 100)}% across that option`);
    expect(text).toContain('a badge in the list and the cards above it can disagree');
    expect(text).toContain('Why most early-season bars cross zero');
  });

  it('no longer mentions the removed drawer', () => {
    const { container } = render(<RotationMethodology generatedAt={null} />);
    const text = container.textContent ?? '';
    expect(text).not.toMatch(/close to qualifying|close to the minutes floor/i);
  });

  it('shows no internal issue numbers', () => {
    const { container } = render(<RotationMethodology generatedAt={null} />);
    const text = container.textContent ?? '';
    expect(text).not.toMatch(/#\d/);
  });
});
