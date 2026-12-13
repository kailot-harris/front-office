// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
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
      'The model gave BOS a 64.0% chance to win. The biggest factor, Label b, favored NYK.',
    );
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.3, model_label: 'explainer model' }))).toMatch(
      /^The explainer model gave NYK a 70.0% chance to win\./,
    );
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.5 }))).toMatch(/^The model saw this game as a toss-up, 50% each\./);
    // One decimal, as the panel headers print it (NBA header: 70.6%).
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.2944 }))).toMatch(/^The model gave NYK a 70.6% chance to win\./);
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.4996 }))).toMatch(/toss-up/);
    expect(modelReasonsHeadline(reasons({ home_win_probability: 0.497 }))).toMatch(/^The model gave NYK a 50.3% chance/);
    // No probability recorded: the net push of the factors decides the lean.
    expect(modelReasonsHeadline(reasons({ home_win_probability: null }))).toMatch(/^The model leaned toward NYK\./);
  });
});

describe('ModelReasonsBlock', () => {
  it('shows the headline, the top 4 factors and folds the rest behind "Show all"', () => {
    render(<ModelReasonsBlock reasons={reasons()} methodologyHref="/methodology" />);
    expect(screen.getByRole('heading', { name: 'Why the model said this' })).toBeTruthy();
    expect(screen.getByTestId('model-reasons-headline').textContent).toContain('BOS a 64.0% chance');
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

  it('is a drawer: closed to its title line until the reader opens it', () => {
    render(<ModelReasonsBlock reasons={reasons()} methodologyHref="/methodology" />);
    const drawer = screen.getByTestId('model-reasons-drawer') as HTMLDetailsElement;
    const summary = drawer.querySelector(':scope > summary') as HTMLElement;
    // A native <details>: the browser exposes open or closed to assistive technology and
    // toggles it on Enter and Space, so there is no aria-expanded to keep in step.
    expect(drawer.tagName).toBe('DETAILS');
    expect(drawer.open).toBe(false);
    expect(screen.getByTestId('model-reasons-headline')).not.toBeVisible();
    expect(summary.textContent).toContain('Why the model said this');
    expect(screen.getByTestId('model-reasons-hint').textContent).toBe(
      `${reasons().factors[0].label} · ${reasons().factors[0].size.toFixed(1)} pts`,
    );

    fireEvent.click(summary);
    expect(drawer.open).toBe(true);
    expect(screen.getByTestId('model-reasons-headline')).toBeVisible();
    expect(screen.getByTestId('model-reasons-methodology')).toBeVisible();

    fireEvent.click(summary);
    expect(drawer.open).toBe(false);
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
      'The model gave Boston a 64.0% chance to win. The biggest factor, Label b, favored New York.',
    );
  });

  it('shows a second model as its own labelled section with its own number', () => {
    const second = {
      title: 'A second model',
      intro: 'A separate model, not the forecast above.',
      home_win_probability: 0.35,
      unit: 'log_odds' as const,
      factors: orderReasonFactors([factor('s1', -0.4), factor('s2', 0.1), factor('s3', 0.2), factor('s4', -0.05), factor('s5', 0.3)]),
      model_label: 'explainer model',
    };
    render(<ModelReasonsBlock reasons={reasons({ second })} methodologyHref="/m" />);
    // First section unchanged.
    expect(screen.getByTestId('model-reasons-headline').textContent).toMatch(/^The model gave BOS a 64.0% chance/);
    expect(screen.getByTestId('model-reasons-top').querySelectorAll('li')).toHaveLength(4);
    const sec = screen.getByTestId('model-reasons-second');
    expect(sec.getAttribute('data-unit')).toBe('log_odds');
    expect(screen.getByRole('heading', { level: 4, name: 'A second model' })).toBeTruthy();
    expect(screen.getByTestId('model-reasons-second-intro').textContent).toBe('A separate model, not the forecast above.');
    expect(screen.getByTestId('model-reasons-second-headline').textContent).toBe(
      'The explainer model gave NYK a 65.0% chance to win. The biggest factor, Label s1, favored NYK.',
    );
    expect([...screen.getByTestId('model-reasons-second-top').querySelectorAll('li')].map((li) => li.getAttribute('data-key'))).toEqual(['s1', 's5', 's3', 's2']);
    expect(screen.getByTestId('model-reasons-second-more').querySelector('summary')?.textContent).toBe('Show all 5 factors');
    // Each section names its own scale.
    expect(screen.getByTestId('model-reasons').textContent).toContain('points of predicted winning margin');
    expect(sec.textContent).toContain('log-odds');
    expect(screen.queryByTestId('model-reasons-missing')).toBeNull();
  });

  it('shows the second section alone, with a note, when the first has no factors', () => {
    const second = {
      title: 'A second model',
      intro: 'Separate.',
      home_win_probability: 0.6,
      unit: 'log_odds' as const,
      factors: orderReasonFactors([factor('s1', 0.4)]),
    };
    render(<ModelReasonsBlock reasons={reasons({ factors: [], second, missing_note: 'Main breakdown not stored.' })} methodologyHref="/m" />);
    expect(screen.getByTestId('model-reasons-missing').textContent).toBe('Main breakdown not stored.');
    expect(screen.queryByTestId('model-reasons-headline')).toBeNull();
    expect(screen.getByTestId('model-reasons-second-headline').textContent).toMatch(/^The model gave BOS a 60.0% chance/);
    cleanup();
    render(<ModelReasonsBlock reasons={reasons({ factors: [], second })} methodologyHref="/m" />);
    expect(screen.getByTestId('model-reasons-missing').textContent).toBe('The main forecast’s breakdown isn’t available for this game.');
    cleanup();
    // An empty second section counts as nothing.
    render(<ModelReasonsBlock reasons={reasons({ factors: [], second: { ...second, factors: [] } })} methodologyHref="/m" />);
    expect(screen.getByTestId('model-reasons-none')).toBeTruthy();
  });
});
