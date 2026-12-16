import React from 'react';
import { getDiagnostics } from '@/lib/data';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';

export const metadata = {
  title: 'Diagnostics Methodology | NBA Quantitative Analytics',
  description:
    'The historical backtest behind the NBA model diagnostics: how many games it covers, its accuracy and Brier score, shown for context only.',
};

export default function DiagnosticsMethodologyPage() {
  const diagnostics = getDiagnostics();
  const backtest = diagnostics.historicalBacktest;
  const rowCounts = diagnostics.rowCounts;

  return (
    <MethodologyPage
      title="Diagnostics: methodology"
      generatedAt={payloadGeneratedAt(diagnostics)}
      source={DATA_SOURCES.diagnostics}
      backHref="/diagnostics/" backLabel="Back to Diagnostics">
      <MethodologySection id="backtest" title="Historical backtest">
        {rowCounts && backtest ? (
          <p>
            Separately, a {rowCounts.seededHindsight.toLocaleString()}-game historical backtest
            covering the 2024-2025 and 2025-2026 seasons (hindsight-seeded from box scores) scored{' '}
            <span className="text-slate-200 font-semibold">{(backtest.overallAccuracy * 100).toFixed(1)}%</span>{' '}
            accuracy / <span className="text-slate-200 font-semibold">{backtest.brierScore.toFixed(4)}</span>{' '}
            Brier - shown for context only, never pooled into the headline numbers.
          </p>
        ) : null}
        {rowCounts && backtest ? null : <p>No historical backtest is available in the current data.</p>}
      </MethodologySection>
    </MethodologyPage>
  );
}
