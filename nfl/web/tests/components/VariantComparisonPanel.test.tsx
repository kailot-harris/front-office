import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import type { ClassificationReport, VariantComparison } from '@/lib/types';
import { getVariantComparison } from '@/lib/data';
import { findGlossaryEntry } from '@/components/Glossary';
import {
  NOT_AVAILABLE,
  VariantComparisonPanel,
  buildComparisonRows,
  buildSummaryLine,
  comparisonColumns,
  groupRowsByFamily,
  resolveVariantId,
} from '@/components/VariantComparisonPanel';

// Hand-counted from tests/fixtures/variant_comparison_fixture.json (R side).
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

const FIXTURE: VariantComparison = {
  populations: [
    {
      id: 'fixture',
      label: 'Fixture population',
      games: 6,
      note: null,
      variants: [
        {
          id: 'prod',
          name: 'Production fixture',
          family: null,
          provenance: 'production',
          classification: PROD_REPORT,
          accuracyInterval: { low: 0.3, high: 0.9032 },
        },
        {
          id: 'variant_a',
          name: 'Variant A',
          family: null,
          provenance: 'component_signal',
          classification: VARIANT_REPORT,
          accuracyInterval: { low: 0.1876, high: 0.8124 },
        },
        {
          id: 'variant_missing',
          name: 'Variant missing',
          family: null,
          provenance: 'research_backtest',
          classification: null,
          accuracyInterval: null,
        },
      ],
    },
  ],
  generatedAt: '2026-12-04T00:00:00Z',
  sources: ['fixture'],
};

const FAMILY_FIXTURE: VariantComparison = {
  ...FIXTURE,
  populations: [
    {
      ...FIXTURE.populations[0],
      variants: FIXTURE.populations[0].variants.map((v) =>
        v.id === 'variant_a'
          ? { ...v, family: 'Family one' }
          : v.id === 'variant_missing'
            ? { ...v, family: 'Family two' }
            : v,
      ),
    },
  ],
};

function csvText(rows: Record<string, unknown>[], showAll: boolean): string[][] {
  const cols = comparisonColumns(showAll);
  return [cols.map((c) => c.label), ...rows.map((r) => cols.map((c) => String(r[c.key])))];
}

describe('VariantComparisonPanel', () => {
  it('selects production by default and falls back to production for an unknown ?variant id', () => {
    expect(resolveVariantId(FIXTURE, null)).toBe('prod');
    expect(resolveVariantId(FIXTURE, 'variant_a')).toBe('variant_a');
    expect(resolveVariantId(FIXTURE, 'no_such_variant')).toBe('prod');
    expect(resolveVariantId(null, 'variant_a')).toBeNull();

    const html = renderToStaticMarkup(
      createElement(VariantComparisonPanel, { comparison: FIXTURE, initialVariantId: 'no_such_variant' }),
    );
    expect(html).toContain('Production fixture (Fixture population)');
    expect(html).toMatch(/<option value="prod" selected="">/);
  });

  it('pins production first, sorts by accuracy, and puts missing accuracy last', () => {
    const rows = buildComparisonRows(FIXTURE.populations[0]);
    expect(rows.map((r) => r.id)).toEqual(['prod', 'variant_a', 'variant_missing']);
    expect(rows[0].gap).toBe('reference');
    expect(rows[1].gap).toBe('-16.7');
    expect(rows[1].interval).toBe('18.8% to 81.2%');
  });

  it('renders "not available" for missing figures, in the table and the CSV alike', () => {
    const rows = buildComparisonRows(FIXTURE.populations[0]);
    const missing = rows[2];
    for (const key of ['games', 'accuracy', 'interval', 'gap', 'precision', 'excluded'] as const) {
      expect(missing[key]).toBe(NOT_AVAILABLE);
    }
    expect(rows[1].f1).toBe(NOT_AVAILABLE);

    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: FIXTURE }));
    expect(html).toContain(NOT_AVAILABLE);
  });

  it('builds CSV text that matches the table cells, and adds metric columns with "Show all metrics"', () => {
    const rows = buildComparisonRows(FIXTURE.populations[0]) as unknown as Record<string, unknown>[];
    const short = csvText(rows, false);
    expect(short[0]).toEqual([
      'Population', 'Variant', 'Id', 'Provenance', 'Games', 'Accuracy', '95% interval', 'Gap to production (pp)',
    ]);
    expect(short[1]).toEqual([
      'Fixture population', 'Production fixture', 'prod', 'production', '6', '66.7%', '30.0% to 90.3%', 'reference',
    ]);
    const long = csvText(rows, true);
    expect(long[0].slice(-5)).toEqual(['Precision', 'Recall', 'Specificity', 'F1', 'Excluded']);
    expect(long[2].slice(-5)).toEqual(['66.7%', '50.0%', '50.0%', NOT_AVAILABLE, '0']);

    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: FIXTURE }));
    for (const cell of short[1].slice(1)) {
      expect(html).toContain(cell);
    }
  });

  it('mutes variants graded on fewer than 20 games as small sample', () => {
    const rows = buildComparisonRows(FIXTURE.populations[0]);
    expect(rows.every((r) => r.smallSample)).toBe(true);
    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: FIXTURE }));
    expect(html).toContain('small sample');
    expect(html).not.toContain('weak spot');
  });

  it('builds the summary line from payload figures only', () => {
    expect(buildSummaryLine(FIXTURE.populations[0])).toBe(
      'On the same 6 games, production called 4 of 6 correctly (66.7%); the closest variant, Variant A, called 3 correctly (50.0%).',
    );
  });

  it('renders "not yet available" without a payload', () => {
    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: null }));
    expect(html).toContain('not yet available');
  });

  it('renders the published NFL 18-variant payload grouped by family with + Phase 1 nested under base models', () => {
    const data = getVariantComparison();
    expect(data).not.toBeNull();
    const pop = data!.populations[0];
    const rows = buildComparisonRows(pop);
    expect(rows).toHaveLength(18);
    expect(rows[0].provenance).toBe('production');
    expect(rows[0].id).toBe('prod_ridge_elo_2model');
    expect(rows.some((r) => r.smallSample)).toBe(false);

    const grouped = groupRowsByFamily(pop, rows);
    expect(grouped.groups?.map((g) => g.family)).toEqual(['Baseline', 'Ridge', 'Elo', 'Kalman', 'Ensembles', 'GBM']);
    const eloRows = grouped.groups?.find((g) => g.family === 'Elo')?.rows.map((r) => r.id);
    expect(eloRows).toEqual(['elo_mov', 'elo_phase1_combined']);
    const kalmanRows = grouped.groups?.find((g) => g.family === 'Kalman')?.rows.map((r) => r.id);
    expect(kalmanRows).toEqual(['kalman_pure', 'kalman_phase1_combined']);

    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: data }));
    expect(html).toContain('data-nested-child="true"');
  });

  it('defines glossary entries for the provenance badges, Wilson interval and same games', () => {
    for (const term of ['production', 'research backtest', 'component signal', 'Wilson interval', 'same games']) {
      expect(findGlossaryEntry(term)?.definition.length ?? 0).toBeGreaterThan(10);
    }
  });

  it('does not group when the variants share one family', () => {
    const pop = FIXTURE.populations[0];
    const grouped = groupRowsByFamily(pop, buildComparisonRows(pop));
    expect(grouped.groups).toBeNull();
    expect(grouped.production.map((r) => r.id)).toEqual(['prod']);
    expect(grouped.others.map((r) => r.id)).toEqual(['variant_a', 'variant_missing']);
    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: FIXTURE }));
    expect(html).not.toContain('data-family-toggle');
  });

  it('groups by family with production pinned outside the groups, every family expanded at first', () => {
    const pop = FAMILY_FIXTURE.populations[0];
    const grouped = groupRowsByFamily(pop, buildComparisonRows(pop));
    expect(grouped.production.map((r) => r.id)).toEqual(['prod']);
    expect(grouped.groups?.map((g) => [g.label, g.rows.map((r) => r.id)])).toEqual([
      ['Family one', ['variant_a']],
      ['Family two', ['variant_missing']],
    ]);

    const html = renderToStaticMarkup(createElement(VariantComparisonPanel, { comparison: FAMILY_FIXTURE }));
    expect(html.match(/data-family-toggle="Family one"/g)).toHaveLength(2);
    expect(html.match(/aria-expanded="true"[^>]*data-family-toggle/g)).toHaveLength(4);
    expect(html).toContain('Family one (1)');
    expect(html).toContain('data-variant-row="variant_missing"');
    expect(html).toContain('data-variant-card="variant_missing"');
  });
});
