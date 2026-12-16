/**
 * Ranked pairings list (NBA_analytics#294, step 3) on the NYK estimates
 * fixture: rows with text values and bars, the zero line, the Strong badge,
 * the controls and their URL state (written with history.replaceState and
 * restored from the query, bad values falling back), and the missing file.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { RotationEstimatesList } from '@/components/rotations/RotationEstimatesList';
import { ROTATION_ESTIMATES_MISSING_MESSAGE } from '@/lib/rotationEstimates';
import type { RotationEstimatesFile } from '@/lib/types';
import nykEstimates from '../fixtures/rotations/nyk_estimates.json';

const { mockUseSearchParams } = vi.hoisted(() => ({
  mockUseSearchParams: vi.fn(() => new URLSearchParams()),
}));

vi.mock('next/navigation', () => ({
  usePathname: () => '/rotations/nyk',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: mockUseSearchParams,
}));

const file = nykEstimates as RotationEstimatesFile;
const rowsText = () =>
  screen.getAllByTestId('rotation-estimate-row').map((r) => within(r).getAllByRole('cell')[1].textContent);

describe('RotationEstimatesList', () => {
  let replace: ReturnType<typeof vi.spyOn>;
  beforeEach(() => {
    mockUseSearchParams.mockReturnValue(new URLSearchParams());
    replace = vi.spyOn(window.history, 'replaceState');
  });
  afterEach(() => {
    replace.mockRestore();
    window.history.replaceState(null, '', '/');
  });

  it('shows the default view: net rating, 250 minutes, ranked by estimated effect, with text values', () => {
    render(<RotationEstimatesList estimates={file} />);
    expect(screen.getByTestId('rotation-estimates-note')).toHaveTextContent('most bars cross zero');
    expect(screen.getByTestId('rotation-estimates-note')).toHaveTextContent('not by how sure we are');
    expect(screen.getByLabelText('Stat')).toHaveValue('net_rating');
    expect(screen.getByLabelText('Minutes together')).toHaveValue('250');
    expect(screen.getByLabelText('Sort by')).toHaveValue('effect');
    expect(screen.getByLabelText('Show')).toHaveValue('all');
    expect(screen.getByTestId('rotation-estimates-floor')).toHaveTextContent('fewer than 250 minutes together');

    const table = screen.getByRole('table');
    expect(within(table).getByRole('columnheader', { name: 'Minutes together' })).toBeInTheDocument();
    expect(rowsText()).toEqual(['Test Guard One and Test Guard Two', 'Test Wing Three and Test Center Five']);
    const [first, second] = screen.getAllByTestId('rotation-estimate-row');
    expect(within(first).getByTestId('rotation-estimate-effect')).toHaveTextContent('+6.2 (+1.4 to +11.0)');
    expect(within(first).getByTestId('rotation-estimate-read')).toHaveTextContent('clear of zero');
    expect(within(first).getByTestId('rotation-estimate-strong')).toHaveTextContent('Strong');
    expect(first).toHaveTextContent('641');
    expect(within(second).getByTestId('rotation-estimate-read')).toHaveTextContent('too early to tell');
    expect(within(second).queryByTestId('rotation-estimate-strong')).toBeNull();
    // Bars are decorative, with zero marked on the shared axis.
    const bar = within(first).getByTestId('rotation-estimate-bar');
    expect(bar).toHaveAttribute('aria-hidden', 'true');
    const z1 = within(first).getByTestId('rotation-estimate-zero').style.left;
    expect(within(second).getByTestId('rotation-estimate-zero').style.left).toBe(z1);
    expect(parseFloat(z1)).toBeGreaterThan(0);
    expect(replace).not.toHaveBeenCalled();
  });

  it('ranks lower-is-better stats best first and filters to clear of zero', async () => {
    window.history.replaceState(null, '', '/rotations/nyk');
    const user = userEvent.setup();
    render(<RotationEstimatesList estimates={file} />);
    await user.selectOptions(screen.getByLabelText('Show'), 'clear');
    expect(rowsText()).toEqual(['Test Guard One and Test Guard Two']);
    await user.selectOptions(screen.getByLabelText('Stat'), 'def_rating');
    expect(screen.getByTestId('rotation-estimates-floor')).toHaveTextContent('Lower defensive rating is better');
    expect(rowsText()).toEqual(['Test Wing Three and Test Forward Four']);
    expect(String(replace.mock.calls.at(-1)?.[2])).toBe('/rotations/nyk?show=clear&stat=def_rating');
  });

  it('writes the minutes and sort choices to the URL, keeping other params', async () => {
    window.history.replaceState(null, '', '/rotations/nyk?season=2026-27&on=1,2#explorer');
    const user = userEvent.setup();
    render(<RotationEstimatesList estimates={file} />);
    await user.selectOptions(screen.getByLabelText('Minutes together'), '450');
    expect(rowsText()).toEqual(['Test Guard One and Test Guard Two']);
    expect(screen.getByTestId('rotation-estimates-floor')).toHaveTextContent('fewer than 450 minutes');
    await user.selectOptions(screen.getByLabelText('Sort by'), 'minutes');
    expect(String(replace.mock.calls.at(-1)?.[2])).toBe(
      '/rotations/nyk?season=2026-27&on=1,2&min=450&sort=minutes#explorer',
    );
    await user.selectOptions(screen.getByLabelText('Minutes together'), '250');
    expect(String(replace.mock.calls.at(-1)?.[2])).toBe('/rotations/nyk?season=2026-27&on=1,2&sort=minutes#explorer');
  });

  it('keeps the deployed basePath when writing the URL', async () => {
    // usePathname() is mocked without the basePath, as Next returns it in production.
    window.history.replaceState(null, '', '/front-office/nba/rotations/nyk?season=2026-27');
    const user = userEvent.setup();
    render(<RotationEstimatesList estimates={file} />);
    await user.selectOptions(screen.getByLabelText('Sort by'), 'minutes');
    expect(String(replace.mock.calls.at(-1)?.[2])).toBe('/front-office/nba/rotations/nyk?season=2026-27&sort=minutes');
  });

  it('restores settings from the URL', () => {
    mockUseSearchParams.mockReturnValue(new URLSearchParams('stat=def_rating&min=100&sort=minutes&show=clear'));
    render(<RotationEstimatesList estimates={file} />);
    expect(screen.getByLabelText('Stat')).toHaveValue('def_rating');
    expect(screen.getByLabelText('Minutes together')).toHaveValue('100');
    expect(screen.getByLabelText('Sort by')).toHaveValue('minutes');
    expect(screen.getByLabelText('Show')).toHaveValue('clear');
    expect(rowsText()).toEqual(['Test Wing Three and Test Forward Four']);
  });

  it('falls back to the defaults for bad values', () => {
    mockUseSearchParams.mockReturnValue(new URLSearchParams('stat=bogus&min=300&sort=x&show=maybe'));
    render(<RotationEstimatesList estimates={file} />);
    expect(screen.getByLabelText('Stat')).toHaveValue('net_rating');
    expect(screen.getByLabelText('Minutes together')).toHaveValue('250');
    expect(screen.getByLabelText('Sort by')).toHaveValue('effect');
    expect(screen.getByLabelText('Show')).toHaveValue('all');
  });

  it('offers all 11 stats and the file\'s minutes options', () => {
    render(<RotationEstimatesList estimates={file} />);
    expect(within(screen.getByLabelText('Stat')).getAllByRole('option')).toHaveLength(11);
    expect(within(screen.getByLabelText('Minutes together')).getAllByRole('option').map((o) => o.textContent)).toEqual([
      '100',
      '250',
      '450+',
    ]);
  });

  it('says so when a stat has no rows', async () => {
    const user = userEvent.setup();
    render(<RotationEstimatesList estimates={file} />);
    await user.selectOptions(screen.getByLabelText('Stat'), 'oreb_rate');
    expect(screen.getByTestId('rotation-estimates-empty')).toBeInTheDocument();
    expect(screen.queryByRole('table')).toBeNull();
  });

  it('shows a short message when the file is missing', () => {
    render(<RotationEstimatesList estimates={null} />);
    expect(screen.getByTestId('rotation-estimates-missing')).toHaveTextContent(ROTATION_ESTIMATES_MISSING_MESSAGE);
    expect(screen.queryByRole('table')).toBeNull();
  });

  // NBA_analytics#536: names stay inline here so a pair "A and B" wraps at the spaces inside a
  // name, as before the 24 px target-size class; the target comes from padding on the inline box.
  it('keeps the player-name links inline (they wrap) while sizing the target with padding', () => {
    render(<RotationEstimatesList estimates={file} />);
    const names = screen.getAllByTestId('rotation-estimate-row')[0].querySelectorAll('[data-player-open]');
    expect(names.length).toBe(2);
    names.forEach((n) => {
      const cls = n.className.split(' ');
      expect(cls).toContain('py-1.5');
      expect(cls).not.toContain('inline-block');
      expect(cls).not.toContain('-my-1');
    });
  });
});
