// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { WhyModelBlock } from '../../components/fo-shared/WhyModel';
import {
  factorSizeText,
  factorsReconcile,
  sortFactors,
  whyHeadline,
  whyInputProblems,
  type WhyModelInput,
} from '../../components/fo-shared/whyFactors';

/**
 * "Why the model said this" (WM-1, front-office#320). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */
afterEach(() => cleanup());

const input = (over: Partial<WhyModelInput> = {}): WhyModelInput => ({
  game_id: 'g1',
  generated_at: '2026-12-07T14:09:26Z',
  home_team: 'BOS',
  away_team: 'NYK',
  home_win_probability: 0.64,
  unit: 'points',
  factors: [
    { key: 'rest', label: 'Rest advantage', favors: 'home', size: 1.2, description: 'Boston had two days off.' },
    { key: 'form', label: 'Recent form', favors: 'away', size: 0.8, description: 'New York won six straight.' },
    { key: 'home', label: 'Home court', favors: 'home', size: 2.4 },
    { key: 'a', label: 'A', favors: 'home', size: 0.5 },
    { key: 'b', label: 'B', favors: 'away', size: 0.4 },
    { key: 'c', label: 'C', favors: 'away', size: 0.3 },
    { key: 'zero', label: 'Zero', favors: 'home', size: 0 },
  ],
  ...over,
});
const names: Record<string, string> = { BOS: 'Boston', NYK: 'New York' };
const teamName = (c: string) => names[c] ?? c;

describe('whyFactors.ts', () => {
  it('orders largest first and drops zero factors', () => {
    expect(sortFactors(input().factors).map((f) => f.key)).toEqual(['home', 'rest', 'form', 'a', 'b', 'c']);
  });

  it('writes the headline from the forecast and the biggest factor', () => {
    expect(whyHeadline(input(), teamName)).toBe(
      'The model gives Boston a 64% chance to win at home against New York. The biggest factor, home court, favors Boston.',
    );
    expect(whyHeadline(input({ home_win_probability: 0.3 }), teamName)).toMatch(/^The model gives New York a 70% chance to win at Boston\./);
    expect(whyHeadline(input({ home_win_probability: 0.15 }), teamName)).toMatch(/^The model gives New York an 85% chance/);
    expect(whyHeadline(input({ home_win_probability: 0.08 }), teamName)).toMatch(/^The model gives New York a 92% chance/);
  });

  it('says sizes in words for both units', () => {
    const f = { key: 'k', label: 'K', favors: 'away' as const, size: 0.2 };
    expect(factorSizeText({ ...f, size: 1 }, { unit: 'points', home_win_probability: 0.5 })).toBe('1.0 point');
    expect(factorSizeText(f, { unit: 'log_odds', base: 0, home_win_probability: 0.45 })).toBe('about 5.0 percentage points');
  });

  it('checks that base plus factors gives the forecast', () => {
    const lo: WhyModelInput = {
      ...input({ unit: 'log_odds', base: 0.2 }),
      factors: [
        { key: 'x', label: 'X', favors: 'home', size: 0.5 },
        { key: 'y', label: 'Y', favors: 'away', size: 0.1 },
      ],
      home_win_probability: 1 / (1 + Math.exp(-0.6)),
    };
    expect(factorsReconcile(lo)).toBe(true);
    expect(factorsReconcile({ ...lo, home_win_probability: 0.5 })).toBe(false);
    expect(factorsReconcile(input({ base: 0 }), { margin: 2.4 + 1.2 - 0.8 + 0.5 - 0.4 - 0.3 })).toBe(true);
    expect(factorsReconcile(input())).toBeNull();
  });

  it('flags a malformed input', () => {
    expect(whyInputProblems(input({ factors: sortFactors(input().factors) }))).toEqual([]);
    expect(whyInputProblems(input())).toContain('factors[2] is larger than the one before (largest first)');
    expect(whyInputProblems({ ...input(), unit: 'percent' })).toContain('unit must be points or log_odds');
  });
});

describe('WhyModelBlock', () => {
  it('shows the headline, the top factors and folds the rest behind Show all', () => {
    render(<WhyModelBlock input={input()} teamName={teamName} methodologyHref="/matchups/methodology" />);
    expect(screen.getByTestId('why-model-headline').textContent).toContain('64% chance');
    expect(screen.getAllByTestId('why-model-factor')).toHaveLength(5);
    expect(screen.getByText('Boston had two days off.')).toBeTruthy();
    const toggle = screen.getByTestId('why-model-toggle');
    expect(toggle.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(toggle);
    expect(screen.getAllByTestId('why-model-factor')).toHaveLength(6);
    expect(screen.getAllByTestId('why-model-factor')[2].textContent).toContain('toward New York');
  });

  it('links to the methodology page and shows the model run time', () => {
    render(<WhyModelBlock input={input()} methodologyHref="/matchups/methodology" />);
    expect(screen.getByTestId('why-model-methodology').getAttribute('href')).toContain('/matchups/methodology');
    expect(screen.getByTestId('why-model-generated').textContent).toContain('7 Dec 2026, 14:09 UTC');
  });

  it('says "No breakdown for this game" instead of an empty block', () => {
    render(<WhyModelBlock input={null} methodologyHref="/m" />);
    expect(screen.getByTestId('why-model-empty').textContent).toBe('No breakdown for this game.');
    expect(screen.queryByTestId('why-model')).toBeNull();
    cleanup();
    render(<WhyModelBlock input={input({ factors: [] })} methodologyHref="/m" />);
    expect(screen.getByTestId('why-model-empty')).toBeTruthy();
  });
});
