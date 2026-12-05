import { describe, expect, it, beforeEach } from 'vitest';
import { render, screen, fireEvent, cleanup } from '@testing-library/react';
import React from 'react';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { ClassificationReport, VariantComparison } from '@/lib/types';
import { GLOSSARY } from '@/components/GlossaryTerm';
import { RetrospectiveClient } from '@/components/RetrospectiveClient';
import {
  NOT_AVAILABLE,
  VariantComparisonPanel,
  buildComparisonRows,
  buildSummaryLine,
  comparisonColumns,
  groupRowsByFamily,
  resolvePopulationId,
  resolveVariantId,
} from '@/components/VariantComparisonPanel';

const PROD_REPORT: ClassificationReport = {
  games: 6,
  excluded: 0,
  matrix: { tp: 3, fp: 1, fn: 1, tn: 1 },
  metrics: {
    accuracy: 0.6667,
    precision: 0.75,
    recall: 0.75,
    specificity: 0.5,
    f1: 0.75,
    precisionAwayForecast: 0.5,
  },
  breakdowns: { confidence: [], side: [], team: [], period: [] },
};

const VARIANT_REPORT: ClassificationReport = {
  games: 6,
  excluded: 0,
  matrix: { tp: 2, fp: 1, fn: 2, tn: 1 },
  metrics: {
    accuracy: 0.5,
    precision: 0.6667,
    recall: 0.5,
    specificity: 0.5,
    f1: null,
    precisionAwayForecast: 0.3333,
  },
  breakdowns: { confidence: [], side: [], team: [], period: [] },
};

const HOLDOUT_PROD_REPORT: ClassificationReport = {
  games: 4,
  excluded: 0,
  matrix: { tp: 2, fp: 0, fn: 1, tn: 1 },
  metrics: {
    accuracy: 0.75,
    precision: 1.0,
    recall: 0.6667,
    specificity: 1.0,
    f1: 0.8,
    precisionAwayForecast: 0.5,
  },
  breakdowns: { confidence: [], side: [], team: [], period: [] },
};

const FIXTURE: VariantComparison = {
  populations: [
    {
      id: 'loso_fixture',
      label: '2019-2026 seasons, leave-one-season-out',
      games: 6,
      note: null,
      variants: [
        {
          id: 'prod_loso',
          name: 'Production fixture',
          family: null,
          provenance: 'production',
          classification: PROD_REPORT,
          accuracyInterval: { low: 0.3, high: 0.9032 },
        },
        {
          id: 'rf_baseline',
          name: 'Random Forest baseline',
          family: 'Random Forest',
          provenance: 'research_backtest',
          classification: VARIANT_REPORT,
          accuracyInterval: { low: 0.1876, high: 0.8124 },
        },
        {
          id: 'track_a_missing',
          name: 'Track A missing',
          family: 'Rolling margin',
          provenance: 'research_backtest',
          classification: null,
          accuracyInterval: null,
        },
      ],
    },
    {
      id: 'holdout_fixture',
      label: '2026 season holdout',
      games: 4,
      note: 'Same-games holdout subset.',
      variants: [
        {
          id: 'prod_holdout',
          name: 'Production holdout fixture',
          family: null,
          provenance: 'production',
          classification: HOLDOUT_PROD_REPORT,
          accuracyInterval: { low: 0.3006, high: 0.9544 },
        },
        {
          id: 'logistic_regression_2026',
          name: 'Logistic regression',
          family: null,
          provenance: 'research_backtest',
          classification: HOLDOUT_PROD_REPORT,
          accuracyInterval: { low: 0.3006, high: 0.9544 },
        },
      ],
    },
  ],
  generatedAt: '2026-12-05T00:00:00Z',
  sources: ['fixture'],
};

function csvText(rows: Record<string, unknown>[], showAll: boolean): string[][] {
  const cols = comparisonColumns(showAll);
  return [cols.map((c) => c.label), ...rows.map((r) => cols.map((c) => String(r[c.key])))];
}

describe('VariantComparisonPanel', () => {
  beforeEach(() => {
    window.history.replaceState(null, '', '/variants');
    cleanup();
  });

  it('selects production by default and falls back to production for an unknown ?variant id', () => {
    expect(resolveVariantId(FIXTURE, null)).toBe('prod_loso');
    expect(resolveVariantId(FIXTURE, 'logistic_regression_2026')).toBe('logistic_regression_2026');
    expect(resolveVariantId(FIXTURE, 'unknown_id')).toBe('prod_loso');
    expect(resolvePopulationId(FIXTURE, 'logistic_regression_2026')).toBe('holdout_fixture');

    render(<VariantComparisonPanel comparison={FIXTURE} initialVariantId="unknown_id" />);
    expect(screen.getByText('Production fixture (2019-2026 seasons, leave-one-season-out)')).toBeTruthy();
  });

  it('switches populations via the population switch bar and updates the table and breakdown', () => {
    const { container } = render(<VariantComparisonPanel comparison={FIXTURE} />);
    const losoBtn = container.querySelector('[data-population-switch="loso_fixture"]') as HTMLButtonElement;
    const holdoutBtn = container.querySelector('[data-population-switch="holdout_fixture"]') as HTMLButtonElement;
    expect(losoBtn.getAttribute('aria-pressed')).toBe('true');
    expect(holdoutBtn.getAttribute('aria-pressed')).toBe('false');
    expect(container.querySelector('[data-variant-row="rf_baseline"]')).toBeTruthy();
    expect(container.querySelector('[data-variant-row="logistic_regression_2026"]')).toBeNull();

    fireEvent.click(holdoutBtn);
    expect(holdoutBtn.getAttribute('aria-pressed')).toBe('true');
    expect(losoBtn.getAttribute('aria-pressed')).toBe('false');
    expect(container.querySelector('[data-variant-row="logistic_regression_2026"]')).toBeTruthy();
    expect(container.querySelector('[data-variant-row="rf_baseline"]')).toBeNull();
    expect(screen.getByText('Production holdout fixture (2026 season holdout)')).toBeTruthy();
  });

  it('pins production first, sorts by accuracy, and renders "not available" for missing figures', () => {
    const rows = buildComparisonRows(FIXTURE.populations[0]);
    expect(rows.map((r) => r.id)).toEqual(['prod_loso', 'rf_baseline', 'track_a_missing']);
    expect(rows[0].gap).toBe('reference');
    expect(rows[1].gap).toBe('-16.7');
    expect(rows[2].games).toBe(NOT_AVAILABLE);
    expect(rows[2].accuracy).toBe(NOT_AVAILABLE);
    expect(rows[2].interval).toBe(NOT_AVAILABLE);
    expect(rows[1].f1).toBe(NOT_AVAILABLE);

    const { container } = render(<VariantComparisonPanel comparison={FIXTURE} />);
    expect(container.textContent).toContain(NOT_AVAILABLE);
    expect(container.textContent).toContain('small sample');
    expect(container.textContent).not.toContain('weak spot');
  });

  it('builds CSV text matching visible cells and groups families cleanly', () => {
    const pop = FIXTURE.populations[0];
    const rows = buildComparisonRows(pop) as unknown as Record<string, unknown>[];
    const short = csvText(rows, false);
    expect(short[0]).toEqual([
      'Population',
      'Variant',
      'Id',
      'Provenance',
      'Games',
      'Accuracy',
      '95% interval',
      'Gap to production (pp)',
    ]);
    expect(short[1]).toEqual([
      '2019-2026 seasons, leave-one-season-out',
      'Production fixture',
      'prod_loso',
      'production',
      '6',
      '66.7%',
      '30.0% to 90.3%',
      'reference',
    ]);
    const long = csvText(rows, true);
    expect(long[0].slice(-5)).toEqual(['Precision', 'Recall', 'Specificity', 'F1', 'Excluded']);

    const grouped = groupRowsByFamily(pop, buildComparisonRows(pop));
    expect(grouped.groups?.map((g) => g.label)).toEqual(['Random Forest', 'Rolling margin']);
    expect(buildSummaryLine(pop)).toBe(
      'On the same 6 games, production called 4 of 6 correctly (66.7%); the closest variant, Random Forest baseline, called 3 correctly (50.0%).',
    );
  });

  it('renders "not yet available" when comparison payload is null', () => {
    const { container } = render(<VariantComparisonPanel comparison={null} />);
    expect(container.textContent).toContain('not yet available');
  });

  it('defines glossary entries for provenance badges, Wilson interval, and same games without forbidden copy', () => {
    for (const term of ['production', 'research backtest', 'component signal', 'Wilson interval', 'same games']) {
      expect(GLOSSARY[term]?.definition.length ?? 0).toBeGreaterThan(10);
      expect(GLOSSARY[term]?.definition ?? '').not.toMatch(/playoff|title/i);
    }
  });

  it('renders the published variant_comparison.json payload across both populations cleanly', () => {
    const payload = JSON.parse(
      readFileSync(join(process.cwd(), 'public', 'data', 'variant_comparison.json'), 'utf-8'),
    ) as VariantComparison;
    expect(payload.populations).toHaveLength(2);
    expect(payload.populations[0].games).toBe(1902);
    expect(payload.populations[1].games).toBe(345);

    const { container } = render(<VariantComparisonPanel comparison={payload} />);
    expect(container.textContent).not.toMatch(/playoff|title/i);
    expect(container.querySelector('[data-variant-row="production_loso"]')).toBeTruthy();

    fireEvent.click(container.querySelector('[data-population-switch="holdout_2026"]') as HTMLButtonElement);
    expect(container.querySelector('[data-variant-row="logistic_regression_2026"]')).toBeTruthy();
  });

  it('RetrospectiveClient Model Variants tab links to /variants instead of listing NBA-style cards', () => {
    const { container } = render(<RetrospectiveClient teams={[]} bracketData={null} />);
    fireEvent.click(screen.getByRole('button', { name: /Model Variants/i }));
    const link = screen.getByRole('link', { name: /Compare variants/i });
    expect(link.getAttribute('href')).toBe('/variants');
    expect(container.textContent).not.toContain('Blend Weight:');
  });
});
