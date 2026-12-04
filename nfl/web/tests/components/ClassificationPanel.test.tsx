import React from 'react';
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { ClassificationPanel } from '@/components/ClassificationPanel';
import { findGlossaryEntry, GlossaryTerm } from '@/components/Glossary';
import type { ClassificationReport } from '@/lib/types';

const FIXTURE_REPORT: ClassificationReport = {
  games: 6,
  excluded: 1,
  matrix: { tp: 3, fp: 1, fn: 1, tn: 1 },
  metrics: {
    accuracy: 0.6667,
    precision: 0.75,
    recall: 0.75,
    specificity: 0.5,
    f1: 0.75,
    precisionAwayForecast: 0.5,
  },
  breakdowns: {
    confidence: [
      { label: '50-60%', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
      { label: '60-70%', games: 0, correct: 0, accuracy: null, smallSample: true },
      { label: '70-80%', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
      { label: '80%+', games: 2, correct: 2, accuracy: 1, smallSample: true },
    ],
    side: [
      { label: 'Home team forecast to win', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
      { label: 'Away team forecast to win', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
    ],
    team: [
      { label: 'C', games: 2, correct: 0, accuracy: 0, smallSample: true },
      { label: 'A', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
      { label: 'D', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
      { label: 'B', games: 2, correct: 2, accuracy: 1, smallSample: true },
    ],
    period: [
      { label: 'P1', games: 3, correct: 1, accuracy: 0.3333, smallSample: true },
      { label: 'P2', games: 3, correct: 3, accuracy: 1, smallSample: true },
    ],
  },
};

describe('ClassificationPanel', () => {
  it('renders confusion matrix headings, cells, metrics, excluded count, and breakdowns', () => {
    const { container } = render(
      <ClassificationPanel report={FIXTURE_REPORT} title="Genuine pre-game forecasts" />,
    );

    expect(screen.getByText('Genuine pre-game forecasts')).toBeInTheDocument();
    expect(screen.getAllByText(/6 games/).length).toBeGreaterThanOrEqual(2);
    expect(screen.getByText(/1 excluded/)).toBeInTheDocument();

    const matrixTable = container.querySelector('table[aria-label*="Confusion matrix"]');
    expect(matrixTable).not.toBeNull();
    expect(matrixTable!.textContent).toContain('Home team forecast to win');
    expect(matrixTable!.textContent).toContain('Away team forecast to win');
    expect(matrixTable!.textContent).toContain('Home team won');
    expect(matrixTable!.textContent).toContain('Away team won');

    const cells = Array.from(matrixTable!.querySelectorAll('tbody td')).map((td) => td.textContent);
    expect(cells.some((c) => c?.includes('3'))).toBe(true);
    expect(cells.filter((c) => c?.includes('1')).length).toBeGreaterThanOrEqual(3);

    expect(screen.getAllByText(/home wins/i).length).toBeGreaterThanOrEqual(1);
    expect(screen.getAllByText('75.0%').length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText('Each game counts for both teams.')).toBeInTheDocument();

    // Empty 60-70% band renders "not available"
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(1);

    // Every small row shows "small sample" (4 conf + 2 side + 4 team + 2 period = 12 rows)
    expect(screen.getAllByText('small sample').length).toBe(12);
  });

  it('renders "not available" for null metrics and omits "small sample" at 20+ games', () => {
    const oneSided: ClassificationReport = {
      games: 20,
      excluded: 0,
      matrix: { tp: 15, fp: 5, fn: 0, tn: 0 },
      metrics: {
        accuracy: 0.75,
        precision: 0.75,
        recall: 1,
        specificity: 0,
        f1: 0.8571,
        precisionAwayForecast: null,
      },
      breakdowns: {
        confidence: [
          { label: '50-60%', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: '60-70%', games: 0, correct: 0, accuracy: null, smallSample: true },
          { label: '70-80%', games: 0, correct: 0, accuracy: null, smallSample: true },
          { label: '80%+', games: 0, correct: 0, accuracy: null, smallSample: true },
        ],
        side: [
          { label: 'Home team forecast to win', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: 'Away team forecast to win', games: 0, correct: 0, accuracy: null, smallSample: true },
        ],
        team: [
          { label: 'KC', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: 'BUF', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
        ],
        period: [{ label: 'Week 1', games: 20, correct: 15, accuracy: 0.75, smallSample: false }],
      },
    };

    render(<ClassificationPanel report={oneSided} title="Genuine pre-game forecasts" />);
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(1);
    // Only the 4 empty rows (3 conf + 1 side) have smallSample: true; the 20-game rows do not
    expect(screen.getAllByText('small sample').length).toBe(4);
  });

  it('renders "not yet available" when report is undefined', () => {
    render(<ClassificationPanel report={undefined} title="Genuine pre-game forecasts" />);
    expect(screen.getByText('Genuine pre-game forecasts')).toBeInTheDocument();
    expect(screen.getByText(/not yet available/i)).toBeInTheDocument();
  });
});

describe('Classification glossary entries', () => {
  it.each(['precision', 'recall', 'specificity', 'F1', 'confusion matrix'])(
    'defines %s and opens popover on click',
    (term) => {
      const entry = findGlossaryEntry(term);
      expect(entry).toBeDefined();
      render(<GlossaryTerm term={term} />);
      const btn = screen.getByRole('button', { name: new RegExp(`Glossary: ${entry!.term}`, 'i') });
      fireEvent.click(btn);
      expect(screen.getByText(entry!.definition)).toBeInTheDocument();
    },
  );
});
