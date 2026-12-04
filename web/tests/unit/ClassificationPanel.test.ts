import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';
import type { ClassificationReport } from '@/lib/types';
import { GLOSSARY_TERMS, GlossaryTerm } from '@/components/Glossary';
import {
  getCbtPayrollOverview,
  getDiagnostics,
  getMatchupsIndex,
  getMatchupsWeek,
  getMetadata,
  getPostseasonOpsData,
  getTeamsData,
} from '@/lib/data';

let mockRetroTab: string | null = null;
let mockSelectedWeek: number | null = null;

vi.mock('react', async (importOriginal) => {
  const actual = await importOriginal<typeof import('react')>();
  const useState = ((init: unknown) => {
    if (init === 'champions' && mockRetroTab !== null) {
      return [mockRetroTab, () => {}];
    }
    if (typeof init === 'number' && mockSelectedWeek !== null) {
      return [mockSelectedWeek, () => {}];
    }
    return actual.useState(init);
  }) as typeof actual.useState;
  return { ...actual, default: { ...actual, useState }, useState };
});

const { ClassificationPanel } = await import('@/components/ClassificationPanel');
const { DiagnosticsClient } = await import('@/components/DiagnosticsClient');
const { RetrospectiveClient } = await import('@/components/RetrospectiveClient');
const { MatchupsClient } = await import('@/components/MatchupsClient');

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

describe('ClassificationPanel (react-dom/server)', () => {
  it('renders confusion matrix headings, 3/1/1/1 cells, 75.0%, home wins, 6 games, 1 excluded, and breakdowns', () => {
    const html = renderToStaticMarkup(
      createElement(ClassificationPanel, {
        report: FIXTURE_REPORT,
        title: 'Walk-forward backtest',
      }),
    );

    expect(html).toContain('Walk-forward backtest');
    expect(html).toContain('Home team forecast to win');
    expect(html).toContain('Away team forecast to win');
    expect(html).toContain('Home team won');
    expect(html).toContain('Away team won');

    expect(html).toContain('>3</span>');
    expect(html).toContain('>1</span>');

    expect(html).toContain('home wins');
    expect(html).toContain('75.0%');
    expect(html).toContain('6 games');
    expect(html).toContain('1 excluded');
    expect(html).toContain('Each game counts for both teams.');
    expect(html).toContain('not available');

    const smallMatches = html.match(/small sample/g) ?? [];
    expect(smallMatches).toHaveLength(12);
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
          { label: 'MIL', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: 'TB', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
        ],
        period: [{ label: 'Apr 2026', games: 20, correct: 15, accuracy: 0.75, smallSample: false }],
      },
    };

    const html = renderToStaticMarkup(
      createElement(ClassificationPanel, {
        report: oneSided,
        title: 'Walk-forward backtest',
      }),
    );
    expect(html).toContain('not available');
    expect(html.match(/small sample/g) ?? []).toHaveLength(4);
  });

  it('renders "not yet available" when report is undefined', () => {
    const html = renderToStaticMarkup(
      createElement(ClassificationPanel, {
        report: undefined,
        title: 'Walk-forward backtest',
      }),
    );
    expect(html).toContain('Walk-forward backtest');
    expect(html.toLowerCase()).toContain('not yet available');
  });
});

describe('Classification glossary entries', () => {
  it.each(['precision', 'recall', 'specificity', 'F1', 'confusion matrix'])(
    'defines %s in GLOSSARY_TERMS and renders GlossaryTerm',
    (term) => {
      expect(GLOSSARY_TERMS[term]).toBeTruthy();
      const html = renderToStaticMarkup(
        createElement(GlossaryTerm, { term }, term),
      );
      expect(html).toContain(`Definition of ${term}`);
    },
  );
});

describe('/diagnostics, /retrospective, and /matchups wiring', () => {
  it('renders ClassificationPanel in DiagnosticsClient and RetrospectiveClient calibration tab', () => {
    const diagnostics = { ...getDiagnostics(), classification: FIXTURE_REPORT };
    const metadata = getMetadata();

    const diagHtml = renderToStaticMarkup(
      createElement(DiagnosticsClient, { diagnostics, metadata }),
    );
    expect(diagHtml).toContain('Walk-forward backtest');
    expect(diagHtml).toContain('Confusion matrix');

    mockRetroTab = 'calibration';
    try {
      const retroHtml = renderToStaticMarkup(
        createElement(RetrospectiveClient, {
          teams: getTeamsData(),
          diagnostics,
          postseasonOps: getPostseasonOpsData(),
          cbtSheet: getCbtPayrollOverview(),
        }),
      );
      expect(retroHtml).toContain('Walk-forward backtest');
      expect(retroHtml).toContain('Confusion matrix');
    } finally {
      mockRetroTab = null;
    }
  });

  it('renders slate classification summary in MatchupsClient when loaded, and hides it until loaded', () => {
    const index = getMatchupsIndex();
    const initialMatchups = getMatchupsWeek(index.active_week);

    const loadedHtml = renderToStaticMarkup(
      createElement(MatchupsClient, { index, initialMatchups }),
    );
    expect(loadedHtml).toContain('data-testid="slate-classification-summary"');
    expect(loadedHtml).toContain('Slate classification (home wins)');

    // Select a week whose rows have not loaded yet -> slates[selectedWeek] is undefined
    const unloadedWeek = index.available_weeks.find((w) => w.week !== index.active_week)!.week;
    mockSelectedWeek = unloadedWeek;
    try {
      const unloadedHtml = renderToStaticMarkup(
        createElement(MatchupsClient, { index, initialMatchups }),
      );
      expect(unloadedHtml).not.toContain('data-testid="slate-classification-summary"');
    } finally {
      mockSelectedWeek = null;
    }
  });
});
