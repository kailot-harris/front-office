/**
 * Raw / Percentile / z-score switcher (front-office#383; WNBA port front-office#384): a labelled native radio group,
 * raw by default, storage read only after mount (so the server HTML is always raw), and
 * the choice kept under fo:score-view.
 */
import React from 'react';
import { renderToString } from 'react-dom/server';
import { afterEach, describe, expect, it } from 'vitest';
import { act, fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  SCORE_VIEW_STORAGE_KEY,
  ScoreViewProvider,
  parseScoreView,
  useScoreView,
  zText,
} from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';

function Probe() {
  const { view, pageStyles } = useScoreView();
  return <output data-testid="probe" data-page-styles={String(pageStyles)}>{view}</output>;
}

// The views are live (launch={null}); the launch gate has its own tests below.
const tree = (
  <ScoreViewProvider launch={null}>
    <ScoreViewSwitcher />
    <Probe />
  </ScoreViewProvider>
);

afterEach(() => window.localStorage.clear());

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

describe('with a future launch date', () => {
  const gated = (
    <ScoreViewProvider launch="2999-01-01T00:00:00Z">
      <ScoreViewSwitcher />
      <Probe />
    </ScoreViewProvider>
  );

  it('renders no switcher and no style tag, on the server and after mount', () => {
    expect(renderToString(gated)).not.toMatch(/fieldset|<style/);
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'z');
    const { container } = render(gated);
    expect(screen.queryByTestId('score-view-switcher')).toBeNull();
    expect(container.querySelectorAll('style')).toHaveLength(0);
    expect(screen.getByTestId('probe')).toHaveTextContent('raw');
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
