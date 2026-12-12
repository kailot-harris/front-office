/**
 * Raw / Percentile / z-score switcher (front-office#383 on NBA, front-office#385 on MLB): a labelled native radio group,
 * raw by default, storage read only after mount (so the server HTML is always raw), and
 * the choice kept under fo:score-view. There is no launch date (SCORE_VIEW_LAUNCH is null,
 * owner 2026-12-11); the launch-gate tests pass an explicit date to check the mechanism.
 */
import React from 'react';
import { renderToString } from 'react-dom/server';
import { afterEach, describe, expect, it } from 'vitest';
import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  SCORE_VIEW_LAUNCH,
  SCORE_VIEW_STORAGE_KEY,
  ScoreViewProvider,
  scoreViewLaunched,
  parseScoreView,
  useScoreView,
  zText,
} from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';

function Probe() {
  const { view, pageStyles } = useScoreView();
  return <output data-testid="probe" data-page-styles={String(pageStyles)}>{view}</output>;
}

const tree = (
  <ScoreViewProvider launch={null}>
    <ScoreViewSwitcher />
    <Probe />
  </ScoreViewProvider>
);

afterEach(() => {
  cleanup();
  window.localStorage.clear();
});

describe('ScoreViewSwitcher', () => {
  it('is a fieldset with the legend "Show" and three labelled radios, Raw checked by default', () => {
    render(tree);
    const group = screen.getByRole('group', { name: 'Show' });
    const radios = within(group).getAllByRole('radio');
    expect(radios.map((r) => r.closest('label')?.textContent)).toEqual(['Raw', 'Percentile', 'z-score']);
    expect(within(group).getByRole('radio', { name: 'Raw' })).toBeChecked();
    expect(screen.getByTestId('probe')).toHaveTextContent('raw');
  });

  it('every option has a 24 x 24 minimum target and token colours only', () => {
    render(tree);
    for (const label of screen.getByTestId('score-view-switcher').querySelectorAll('label > span')) {
      expect(label.className).toMatch(/min-h-\[24px\]/);
      expect(label.className).toMatch(/min-w-\[24px\]/);
      // No raw palette colours: only fo-* tokens and the token-mapped accent fill.
      expect(label.className).not.toMatch(/(slate|zinc|gray|orange|rose|amber|indigo|white|black)-/);
    }
  });

  it('arrow keys move the selection and update the view and storage', async () => {
    const user = userEvent.setup();
    render(tree);
    const raw = screen.getByRole('radio', { name: 'Raw' });
    await user.click(raw);
    await user.keyboard('{ArrowRight}');
    expect(screen.getByRole('radio', { name: 'Percentile' })).toBeChecked();
    expect(screen.getByTestId('probe')).toHaveTextContent('percentile');
    expect(window.localStorage.getItem(SCORE_VIEW_STORAGE_KEY)).toBe('percentile');
    await user.keyboard('{ArrowRight}');
    expect(screen.getByTestId('probe')).toHaveTextContent('z');
    expect(window.localStorage.getItem(SCORE_VIEW_STORAGE_KEY)).toBe('z');
  });

  it('reads the stored view after mount', async () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'z');
    await act(async () => {
      render(tree);
    });
    expect(screen.getByRole('radio', { name: 'z-score' })).toBeChecked();
    expect(screen.getByTestId('probe')).toHaveTextContent('z');
  });

  it('ignores an unknown stored value', () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'zscore');
    render(tree);
    expect(screen.getByTestId('probe')).toHaveTextContent('raw');
  });

  it('the server render is always raw, whatever is stored', () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'percentile');
    const html = renderToString(tree);
    expect(html).toMatch(/<output[^>]*>raw<\/output>/);
    expect(html).toMatch(/checked="" value="raw"/);
  });

  it('outside a provider the view is raw and markers bring their own CSS', () => {
    render(<Probe />);
    expect(screen.getByTestId('probe')).toHaveTextContent('raw');
    expect(screen.getByTestId('probe')).toHaveAttribute('data-page-styles', 'false');
  });

  it('the provider renders the marker CSS once', () => {
    const { container } = render(tree);
    expect(container.querySelectorAll('style')).toHaveLength(1);
    expect(container.querySelector('style')!.innerHTML).toContain('.fo-outlier');
  });
});

describe('launch gate', () => {
  const gated = (launch: string) => (
    <ScoreViewProvider launch={launch}>
      <ScoreViewSwitcher />
      <Probe />
    </ScoreViewProvider>
  );

  it('there is no launch date: the views are live now', () => {
    expect(SCORE_VIEW_LAUNCH).toBeNull();
    expect(scoreViewLaunched(0)).toBe(true);
    const launch = '2026-12-16T00:00:00-05:00';
    expect(scoreViewLaunched(Date.parse('2026-12-15T23:59:59-05:00'), launch)).toBe(false);
    expect(scoreViewLaunched(Date.parse(launch), launch)).toBe(true);
    expect(scoreViewLaunched(0, null)).toBe(true);
  });

  it('before launch: no switcher, no style tag, and a stored view is ignored', () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'z');
    const { container } = render(gated('2999-01-01T00:00:00-05:00'));
    expect(screen.queryByTestId('score-view-switcher')).toBeNull();
    expect(container.querySelectorAll('style')).toHaveLength(0);
    expect(screen.getByTestId('probe')).toHaveTextContent('raw');
  });

  it('after launch: the switcher shows and the stored view applies', () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'z');
    render(gated('2000-01-01T00:00:00-05:00'));
    expect(screen.getByTestId('score-view-switcher')).toBeInTheDocument();
    expect(screen.getByTestId('probe')).toHaveTextContent('z');
  });

  it('with no launch date the server render has the switcher, in the raw view', () => {
    const html = renderToString(
      <ScoreViewProvider>
        <ScoreViewSwitcher />
        <Probe />
      </ScoreViewProvider>,
    );
    expect(html).toContain('score-view-switcher');
    expect(html).toContain('>raw<');
  });
});

describe('score view helpers', () => {
  it('parseScoreView accepts only raw, percentile and z', () => {
    expect(parseScoreView('raw')).toBe('raw');
    expect(parseScoreView('percentile')).toBe('percentile');
    expect(parseScoreView('z')).toBe('z');
    expect(parseScoreView('Z')).toBeNull();
    expect(parseScoreView(null)).toBeNull();
  });

  it('zText signs the z with a true minus and 2 decimals', () => {
    expect(zText(2.87)).toBe('z +2.87');
    expect(zText(-1.2)).toBe('z −1.20');
    expect(zText(0)).toBe('z 0.00');
    expect(zText(null)).toBeNull();
  });
});
