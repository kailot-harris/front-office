'use client';

import React, { useState } from 'react';
import type { ClassificationReport, ClassificationRow } from '@/lib/types';
import { GlossaryTerm } from '@/components/Glossary';

interface ClassificationPanelProps {
  report?: ClassificationReport;
  title: string;
}

function formatRate(value: number | null): string {
  if (value === null || !Number.isFinite(value)) return 'not available';
  return `${(value * 100).toFixed(1)}%`;
}

/** Teams shown before "Show all teams" in the by-team breakdown. */
export const TEAM_ROWS_SHOWN = 10;

/**
 * Highest accuracy first; ties by more games, then by name. Rows with no
 * accuracy go last. Returns a new array.
 */
export function sortByAccuracyDesc(rows: ClassificationRow[]): ClassificationRow[] {
  return [...rows].sort((a, b) => {
    const aa = a.accuracy ?? -1;
    const ba = b.accuracy ?? -1;
    if (aa !== ba) return ba - aa;
    if (a.games !== b.games) return b.games - a.games;
    return a.label.localeCompare(b.label);
  });
}

function BreakdownTable({
  heading,
  rows,
  note,
  limit,
  itemNoun = 'rows',
}: {
  heading: string;
  rows: ClassificationRow[];
  note?: string;
  /** When set and exceeded, only this many rows show until expanded. */
  limit?: number;
  itemNoun?: string;
}) {
  const [expanded, setExpanded] = useState(false);
  const collapsible = limit !== undefined && rows.length > limit;
  const visibleRows = collapsible && !expanded ? rows.slice(0, limit) : rows;
  return (
    <div className="bg-surface p-4 rounded-xl border border-slate-800 space-y-2">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h4 className="text-sm font-semibold text-white">{heading}</h4>
        {note && <span className="text-xs text-slate-400">{note}</span>}
      </div>
      {rows.length === 0 ? (
        <p className="text-xs text-slate-400">No graded games in this breakdown yet.</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full text-xs text-left">
            <thead>
              <tr className="border-b border-slate-800 text-slate-400">
                <th className="py-2 pr-3 font-medium">Group</th>
                <th className="py-2 px-2 text-right font-medium">Games</th>
                <th className="py-2 px-2 text-right font-medium">Correct</th>
                <th className="py-2 pl-2 text-right font-medium">Accuracy</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-900">
              {visibleRows.map((row) => (
                <tr
                  key={row.label}
                  className={row.smallSample ? 'text-slate-400' : 'text-slate-200'}
                >
                  <td className="py-2 pr-3 font-medium">
                    <span>{row.label}</span>
                    {row.smallSample && (
                      <span className="ml-2 inline-block px-1.5 py-0.5 rounded bg-slate-800/80 text-slate-400 text-[10px] font-normal">
                        small sample
                      </span>
                    )}
                  </td>
                  <td className="py-2 px-2 text-right font-mono">{row.games}</td>
                  <td className="py-2 px-2 text-right font-mono">{row.correct}</td>
                  <td className="py-2 pl-2 text-right font-mono">
                    {formatRate(row.accuracy)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {collapsible && (
            <button
              type="button"
              onClick={() => setExpanded((v) => !v)}
              aria-expanded={expanded}
              data-breakdown-toggle={heading}
              className="mt-2 inline-flex items-center min-h-[24px] text-xs font-semibold text-sky-400 hover:text-sky-300"
            >
              {expanded ? `Show top ${limit} only` : `Show all ${rows.length} ${itemNoun}`}
            </button>
          )}
        </div>
      )}
    </div>
  );
}

export const ClassificationPanel: React.FC<ClassificationPanelProps> = ({
  report,
  title,
}) => {
  if (!report) {
    return (
      <section className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-2">
        <h3 className="text-lg font-bold text-white">{title}</h3>
        <p className="text-sm text-slate-400">
          Classification diagnostics are not yet available for this payload.
        </p>
      </section>
    );
  }

  const { games, excluded, matrix, metrics, breakdowns } = report;
  const homeForecastGames = matrix.tp + matrix.fp;
  const awayForecastGames = matrix.tn + matrix.fn;
  const homeWonGames = matrix.tp + matrix.fn;
  const awayWonGames = matrix.tn + matrix.fp;

  const metricCards = [
    {
      key: 'precision',
      term: 'precision',
      label: 'Precision (home wins)',
      value: metrics.precision,
      gamesCount: homeForecastGames,
      meaning: 'Share of home-win forecasts where the home team won.',
    },
    {
      key: 'recall',
      term: 'recall',
      label: 'Recall (sensitivity)',
      value: metrics.recall,
      gamesCount: homeWonGames,
      meaning: 'Share of actual home wins that were forecast as home wins.',
    },
    {
      key: 'specificity',
      term: 'specificity',
      label: 'Specificity (selectivity)',
      value: metrics.specificity,
      gamesCount: awayWonGames,
      meaning: 'Share of actual away wins that were forecast as away wins.',
    },
    {
      key: 'f1',
      term: 'F1',
      label: 'F1 (home wins)',
      value: metrics.f1,
      gamesCount: games,
      meaning: 'Harmonic mean of precision and recall for home-win forecasts.',
    },
    {
      key: 'precisionAwayForecast',
      term: null,
      label: 'Precision (away team forecast to win)',
      value: metrics.precisionAwayForecast,
      gamesCount: awayForecastGames,
      meaning: 'Share of away-win forecasts where the away team won.',
    },
  ];

  return (
    <section className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-6">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <div>
          <h3 className="text-lg font-bold text-white">{title}</h3>
          <p className="text-xs text-slate-400 mt-1">
            Positive class: <span className="text-slate-200 font-medium">home wins</span> (predicted
            winner is home when home win probability &ge; 50%).
          </p>
        </div>
        <div className="text-xs font-mono text-slate-300">
          <span>{games.toLocaleString()} games</span>
          <span className="text-slate-500"> · </span>
          <span>{excluded.toLocaleString()} excluded</span>
        </div>
      </div>

      {/* Confusion Matrix + Metrics */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6 items-start">
        <div className="bg-surface p-4 rounded-xl border border-slate-800 space-y-3">
          <div className="flex items-center justify-between gap-2">
            <h4 className="text-sm font-semibold text-white">
              <GlossaryTerm term="confusion matrix">Confusion matrix</GlossaryTerm>
            </h4>
            <span className="text-xs font-mono text-slate-400">
              {games.toLocaleString()} graded
            </span>
          </div>
          <div className="overflow-x-auto">
            <table
              className="w-full text-xs text-center border-collapse"
              aria-label={`Confusion matrix for ${title}`}
            >
              <thead>
                <tr className="border-b border-slate-800 text-slate-400">
                  <th className="py-2 px-2 text-left font-medium">Forecast \ Outcome</th>
                  <th className="py-2 px-3 font-medium">Home team won</th>
                  <th className="py-2 px-3 font-medium">Away team won</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800">
                <tr>
                  <th scope="row" className="py-3 px-2 text-left font-medium text-slate-200">
                    Home team forecast to win
                  </th>
                  <td className="py-3 px-3 font-mono text-emerald-300 bg-emerald-500/5">
                    <span className="block text-base font-bold">{matrix.tp}</span>
                    <span className="text-[10px] text-slate-400">True positive</span>
                  </td>
                  <td className="py-3 px-3 font-mono text-slate-200">
                    <span className="block text-base font-bold">{matrix.fp}</span>
                    <span className="text-[10px] text-slate-400">False positive</span>
                  </td>
                </tr>
                <tr>
                  <th scope="row" className="py-3 px-2 text-left font-medium text-slate-200">
                    Away team forecast to win
                  </th>
                  <td className="py-3 px-3 font-mono text-slate-200">
                    <span className="block text-base font-bold">{matrix.fn}</span>
                    <span className="text-[10px] text-slate-400">False negative</span>
                  </td>
                  <td className="py-3 px-3 font-mono text-emerald-300 bg-emerald-500/5">
                    <span className="block text-base font-bold">{matrix.tn}</span>
                    <span className="text-[10px] text-slate-400">True negative</span>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          {metricCards.map((m) => (
            <div
              key={m.key}
              className="bg-surface p-3.5 rounded-xl border border-slate-800 space-y-1"
            >
              <div className="flex items-baseline justify-between gap-2 text-xs text-slate-400">
                <span className="font-medium text-slate-300">
                  {m.term ? <GlossaryTerm term={m.term}>{m.label}</GlossaryTerm> : m.label}
                </span>
                <span className="font-mono text-[11px]">{m.gamesCount} games</span>
              </div>
              <div className="text-xl font-bold font-mono text-white">
                {formatRate(m.value)}
              </div>
              <p className="text-[11px] text-slate-400 leading-snug">{m.meaning}</p>
            </div>
          ))}
        </div>
      </div>

      {/* Breakdown tables */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <BreakdownTable heading="By forecast confidence" rows={breakdowns.confidence} />
        <BreakdownTable heading="By forecast side" rows={breakdowns.side} />
        <BreakdownTable
          heading="By team"
          rows={sortByAccuracyDesc(breakdowns.team)}
          note={`Each game counts for both teams. Highest accuracy first; top ${TEAM_ROWS_SHOWN} shown.`}
          limit={TEAM_ROWS_SHOWN}
          itemNoun="teams"
        />
        <BreakdownTable heading="By time period" rows={breakdowns.period} />
      </div>
    </section>
  );
};
