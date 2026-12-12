// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen } from '@testing-library/react';
import { ModelReasonsBlock } from '../../components/fo-shared/ModelReasons';
import {
  formatReasonSize,
  modelReasonsHeadline,
  orderReasonFactors,
  signedFactor,
  type ModelReasons,
} from '../../components/fo-shared/reasonShape';

/**
 * "Why the model said this" block (front-office#320, WM-1). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */
afterEach(() => cleanup());

const factor = (key: string, home: number) => signedFactor(key, `Label ${key}`, home, `About ${key}.`);

const reasons = (over: Partial<ModelReasons> = {}): ModelReasons => ({
  game_id: 'g1',
  generated_at: '2026-12-11T07:35:41Z',
  home_team: 'BOS',
  away_team: 'NYK',
  home_win_probability: 0.64,
  unit: 'points',
  factors: orderReasonFactors([factor('a', 0.5), factor('b', -2.1), factor('c', 1.2), factor('d', 0.3), factor('e', -0.9), factor('f', 0.1)]),
  ...over,
});

describe('reason helpers', () => {
  it('signedFactor reads a home-perspective value and drops zero or missing values', () => {
    expect(signedFactor('k', 'L', 1.5, 'd')).toEqual({ key: 'k', label: 'L', favors: 'home', size: 1.5, description: 'd' });
    expect(signedFactor('k', 'L', -0.2, 'd')?.favors).toBe('away');
    expect(signedFactor('k', 'L', -0.2, 'd')?.size).toBe(0.2);
    expect(signedFactor('k', 'L', 0, 'd')).toBeNull();
    expect(signedFactor('k', 'L', null, 'd')).toBeNull();
    expect(signedFactor('k', 'L', Number.NaN, 'd')).toBeNull();
  });

  it('orders largest first, ties in file order', () => {
    const out = orderReasonFactors([factor('x', 1), factor('y', -3), null, factor('z', -1)]);
    expect(out.map((f) => f.key)).toEqual(['y', 'x', 'z']);
  });

  it('formats sizes by unit', () => {
    expect(formatReasonSize(1.234, 'points')).toBe('1.2 pts');
    expect(formatReasonSize(0.2439, 'log_odds')).toBe('0.24');
  });

  it('headline names the favored team, its chance and the biggest factor', () => {
    expect(modelReasonsHeadline(reasons())).toBe(
      'The model gave BOS a 64% chance to win. The biggest factor, Label b, favored NYK.',
    );
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.3, model_label: 'explainer model' }))).toMatch(
      /^The explainer model gave NYK a 70% chance to win\./,
    );
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.5 }))).toMatch(/^The model saw this game as a toss-up, about 50% each\./);
    // No probability recorded: the net push of the factors decides the lean.
    expect(modelReasonsHeadline(reasons({ home_win_probability: null }))).toMatch(/^The model leaned toward NYK\./);
  });
});

describe('ModelReasonsBlock', () => {
  it('shows the headline, the top 4 factors and folds the rest behind "Show all"', () => {
    render(<ModelReasonsBlock reasons={reasons()} methodologyHref="/methodology" />);
    expect(screen.getByRole('heading', { name: 'Why the model said this' })).toBeTruthy();
    expect(screen.getByTestId('model-reasons-headline').textContent).toContain('BOS a 64% chance');
    const top = screen.getByTestId('model-reasons-top').querySelectorAll('[data-testid="model-reasons-factor"]');
    expect([...top].map((li) => li.getAttribute('data-key'))).toEqual(['b', 'c', 'e', 'a']);
    const more = screen.getByTestId('model-reasons-more');
    expect(more.tagName.toLowerCase()).toBe('details');
    expect(more.querySelector('summary')?.textContent).toBe('Show all 6 factors');
    expect([...more.querySelectorAll('li')].map((li) => li.getAttribute('data-key'))).toEqual(['d', 'f']);
    // Each row names the team it favors in words, not by colour alone.
    expect(top[0].textContent).toContain('Favors NYK · 2.1 pts');
    expect(top[0].textContent).toContain('About b.');
  });

  it('draws bars from the middle, scaled to the largest factor', () => {
    render(<ModelReasonsBlock reasons={reasons()} methodologyHref="/methodology" />);
    const fills = screen.getByTestId('model-reasons').querySelectorAll<HTMLElement>('.fo-why-fill');
    expect(fills[0].getAttribute('data-favors')).toBe('away');
    expect(parseFloat(fills[0].style.width)).toBe(50);
    expect(fills[1].getAttribute('data-favors')).toBe('home');
    expect(parseFloat(fills[1].style.width)).toBeCloseTo((1.2 / 2.1) * 50, 1);
  });

  it('shows generated_at and links to the methodology page', () => {
    render(<ModelReasonsBlock reasons={reasons()} methodologyHref="/methodology" />);
    expect(screen.getByTestId('model-reasons-generated').textContent).toBe('Breakdown from 2026-12-11');
    expect(screen.getByTestId('model-reasons-methodology').getAttribute('href')).toContain('/methodology');
  });

  it('has no fold when there are 4 factors or fewer, and names the log-odds scale', () => {
    render(
      <ModelReasonsBlock
        reasons={reasons({ unit: 'log_odds', factors: reasons().factors.slice(0, 3) })}
        methodologyHref="/methodology"
      />,
    );
    expect(screen.queryByTestId('model-reasons-more')).toBeNull();
    expect(screen.getByTestId('model-reasons').textContent).toContain('log-odds');
  });

  it('says "No breakdown for this game" when there is no file or no factors', () => {
    for (const r of [null, reasons({ factors: [] })]) {
      render(<ModelReasonsBlock reasons={r} methodologyHref="/methodology" />);
      expect(screen.getByTestId('model-reasons-none').textContent).toBe('No breakdown for this game.');
      expect(screen.queryByTestId('model-reasons')).toBeNull();
      cleanup();
    }
  });

  it('uses teamName for every team mention', () => {
    const names: Record<string, string> = { BOS: 'Boston', NYK: 'New York' };
    render(<ModelReasonsBlock reasons={reasons()} methodologyHref="/m" teamName={(t) => names[t] ?? t} />);
    expect(screen.getByTestId('model-reasons-headline').textContent).toBe(
      'The model gave Boston a 64% chance to win. The biggest factor, Label b, favored New York.',
    );
  });
});
