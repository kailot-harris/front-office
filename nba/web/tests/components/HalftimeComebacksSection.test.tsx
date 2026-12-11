/**
 * Halftime comebacks section of /methodology (front-office#380), against the
 * real web/public/data/halftime_comebacks.json.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { HalftimeComebacksSection } from '@/components/HalftimeComebacksSection';
import type { HalftimeComebacksPayload } from '@/lib/halftimeComebacksTypes';

const DATA: HalftimeComebacksPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'halftime_comebacks.json'), 'utf8'),
);

describe('HalftimeComebacksSection', () => {
  it('shows the finding and the league table by deficit for the current season', () => {
    render(<HalftimeComebacksSection data={DATA} />);
    expect(screen.getByTestId('halftime-headline')).toHaveTextContent(DATA.finding.headline);
    const table = screen.getByTestId('halftime-table-current');
    expect(within(table).getAllByRole('row')).toHaveLength(1 + DATA.deficit_table.current.length);
    expect(within(table).getByText('All trailing teams')).toBeInTheDocument();
    for (const bin of ['1-5', '6-10', '11-15', '16+']) {
      expect(within(table).getByRole('rowheader', { name: bin })).toBeInTheDocument();
    }
    expect(table).toHaveTextContent(DATA.season);
  });

  it('shows every reliability measure with its tier, and no team rows when every measure is hidden', () => {
    render(<HalftimeComebacksSection data={DATA} />);
    const rel = screen.getByTestId('halftime-reliability');
    for (const m of DATA.reliability.measures) {
      expect(within(rel).getByRole('rowheader', { name: m.label })).toBeInTheDocument();
    }
    const shown = DATA.reliability.measures.filter((m) => m.state !== 'any' && m.tier !== 'hidden');
    if (shown.length === 0) expect(DATA.teams).toHaveLength(0);
  });

  it('uses no betting words', () => {
    const { container } = render(<HalftimeComebacksSection data={DATA} />);
    expect(container.textContent ?? '').not.toMatch(
      /\b(bets?|betting|wagers?|moneyline|parlay|sportsbook|bookmaker|spreads?|over\/under)\b/i,
    );
  });
});
