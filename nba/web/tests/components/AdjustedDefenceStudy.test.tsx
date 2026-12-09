/**
 * Defense methodology: adjusted defence study section (front-office#338 DS-2),
 * against the real web/lib/adjustedDefenceStudy.json the study writes.
 */
import React from 'react';
import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import { AdjustedDefenceStudySection, type AdjustedDefenceStudy } from '@/components/AdjustedDefenceStudySection';
import raw from '@/lib/adjustedDefenceStudy.json';

const DATA = raw as unknown as AdjustedDefenceStudy;

describe('AdjustedDefenceStudySection', () => {
  it('renders one row per adjusted measure (5 zones x deterrence and contest)', () => {
    render(<AdjustedDefenceStudySection />);
    expect(DATA.measures).toHaveLength(10);
    for (const m of DATA.measures) {
      expect(screen.getByTestId(`adjusted-row-${m.key}`)).toBeInTheDocument();
    }
  });

  it('states the finding from the verdict in the data', () => {
    render(<AdjustedDefenceStudySection />);
    const v = screen.getByTestId('adjusted-defence-verdict');
    if (DATA.verdict.ship_adjusted_view) expect(v).toHaveTextContent(/reaches the 0\.7/);
    else expect(v).toHaveTextContent(/no adjusted measure reaches the 0\.7 split-half bar/);
  });

  it('lists the inseparable pairs with their count', () => {
    render(<AdjustedDefenceStudySection />);
    const box = screen.getByTestId('adjusted-defence-inseparable');
    expect(box).toHaveTextContent(`${DATA.inseparable.n_pairs.toLocaleString('en-US')} pairs`);
  });

  it('uses non-causal wording and no betting terms', () => {
    const { container } = render(<AdjustedDefenceStudySection />);
    const text = container.textContent ?? '';
    expect(text).toMatch(/while he was on the floor|against this defence/);
    expect(text).not.toMatch(/\b(caused by|prevents|suppresses|forces)\b/i);
    expect(text).not.toMatch(/\b(bets?|betting|wager|stake|moneyline|parlay|spreads?|sportsbook|over\/under)\b/i);
  });
});
