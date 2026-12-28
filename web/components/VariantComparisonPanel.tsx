'use client';

import React, { useEffect, useMemo, useState } from 'react';
import { ChevronDown, ChevronRight, Download } from 'lucide-react';
import type {
  VariantComparison,
  VariantComparisonEntry,
  VariantPopulation,
  VariantProvenance,
} from '@/lib/types';
import { ClassificationPanel } from '@/components/ClassificationPanel';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { InlineDrawer, MethodologyLink } from '@/components/MethodologyNotes';
import { exportToCsv, type CsvColumn } from '@/lib/exportToCsv';

/**
 * Plan C variant comparison (shared design across the four sport repos).
 *
 * Every figure comes from variant_comparison.json. Missing values read
 * "not available"; nothing is typed in or estimated here.
 */

export const NOT_AVAILABLE = 'not available';
export const SMALL_SAMPLE_GAMES = 20;

const PROVENANCE_LABEL: Record<VariantProvenance, string> = {
  production: 'production',
  research_backtest: 'research backtest',
  component_signal: 'component signal',
};

const PROVENANCE_CLASS: Record<VariantProvenance, string> = {
  production: 'bg-sky-500/10 text-sky-300 border-sky-500/30',
  research_backtest: 'bg-amber-500/10 text-amber-300 border-amber-500/30',
  component_signal: 'bg-violet-500/10 text-violet-300 border-violet-500/30',
};

type SortKey = 'accuracy' | 'name' | 'games';

export function formatPct(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return NOT_AVAILABLE;
  return `${(value * 100).toFixed(1)}%`;
}

function accuracyOf(v: VariantComparisonEntry): number | null {
  const a = v.classification?.metrics.accuracy;
  return a === null || a === undefined || !Number.isFinite(a) ? null : a;
}

export function productionOf(population: VariantPopulation): VariantComparisonEntry | undefined {
  return population.variants.find((v) => v.provenance === 'production');
}

/** Production pinned first; the rest by the chosen key (accuracy high to low by default). */
export function orderVariants(
  variants: VariantComparisonEntry[],
  sortKey: SortKey = 'accuracy',
): VariantComparisonEntry[] {
  const prod = variants.filter((v) => v.provenance === 'production');
  const rest = variants.filter((v) => v.provenance !== 'production');
  const sorted = [...rest].sort((a, b) => {
    if (sortKey === 'name') return a.name.localeCompare(b.name);
    if (sortKey === 'games') return (b.classification?.games ?? -1) - (a.classification?.games ?? -1);
    const aa = accuracyOf(a);
    const bb = accuracyOf(b);
    if (aa === null && bb === null) return a.name.localeCompare(b.name);
    if (aa === null) return 1;
    if (bb === null) return -1;
    return bb - aa;
  });
  return [...prod, ...sorted];
}

/** Gap to production accuracy in percentage points, or null when either is missing. */
export function gapToProductionPp(
  entry: VariantComparisonEntry,
  production: VariantComparisonEntry | undefined,
): number | null {
  if (!production) return null;
  const a = accuracyOf(entry);
  const p = accuracyOf(production);
  if (a === null || p === null) return null;
  return Number(((a - p) * 100).toFixed(1));
}

function formatGap(entry: VariantComparisonEntry, production: VariantComparisonEntry | undefined): string {
  if (entry.provenance === 'production') return 'reference';
  const gap = gapToProductionPp(entry, production);
  if (gap === null) return NOT_AVAILABLE;
  return `${gap > 0 ? '+' : ''}${gap.toFixed(1)}`;
}

function formatInterval(entry: VariantComparisonEntry): string {
  const iv = entry.accuracyInterval;
  if (!iv) return NOT_AVAILABLE;
  return `${formatPct(iv.low)} to ${formatPct(iv.high)}`;
}

/**
 * Resolve the selected variant: the requested id when some population has
 * it, otherwise the first population's production row.
 */
export function resolveVariantId(
  comparison: VariantComparison | null | undefined,
  requested: string | null | undefined,
): string | null {
  const pops = comparison?.populations ?? [];
  if (requested) {
    for (const pop of pops) {
      if (pop.variants.some((v) => v.id === requested)) return requested;
    }
  }
  const first = pops[0];
  if (!first) return null;
  return (productionOf(first) ?? first.variants[0])?.id ?? null;
}

/** Resolve which population owns a given variant id, defaulting to the first population. */
export function resolvePopulationId(
  comparison: VariantComparison | null | undefined,
  variantId: string | null | undefined,
): string | null {
  const pops = comparison?.populations ?? [];
  if (variantId) {
    for (const pop of pops) {
      if (pop.variants.some((v) => v.id === variantId)) return pop.id;
    }
  }
  return pops[0]?.id ?? null;
}

export interface ComparisonRow {
  population: string;
  variant: string;
  id: string;
  provenance: string;
  games: string;
  accuracy: string;
  interval: string;
  gap: string;
  precision: string;
  recall: string;
  specificity: string;
  f1: string;
  excluded: string;
  smallSample: boolean;
}

export const DEFAULT_COLUMNS: CsvColumn[] = [
  { key: 'population', label: 'Population' },
  { key: 'variant', label: 'Variant' },
  { key: 'id', label: 'Id' },
  { key: 'provenance', label: 'Provenance' },
  { key: 'games', label: 'Games' },
  { key: 'accuracy', label: 'Accuracy' },
  { key: 'interval', label: '95% interval' },
  { key: 'gap', label: 'Gap to production (pp)' },
];

export const ALL_METRIC_COLUMNS: CsvColumn[] = [
  { key: 'precision', label: 'Precision' },
  { key: 'recall', label: 'Recall' },
  { key: 'specificity', label: 'Specificity' },
  { key: 'f1', label: 'F1' },
  { key: 'excluded', label: 'Excluded' },
];

export function comparisonColumns(showAll: boolean): CsvColumn[] {
  return showAll ? [...DEFAULT_COLUMNS, ...ALL_METRIC_COLUMNS] : DEFAULT_COLUMNS;
}

/** The visible table as display strings; the same rows feed the CSV download. */
export function buildComparisonRows(
  population: VariantPopulation,
  sortKey: SortKey = 'accuracy',
): ComparisonRow[] {
  const production = productionOf(population);
  return orderVariants(population.variants, sortKey).map((v) => {
    const c = v.classification;
    const games = c?.games;
    return {
      population: population.label,
      variant: v.name,
      id: v.id,
      provenance: PROVENANCE_LABEL[v.provenance] ?? v.provenance,
      games: games === undefined || games === null ? NOT_AVAILABLE : String(games),
      accuracy: formatPct(c?.metrics.accuracy),
      interval: formatInterval(v),
      gap: formatGap(v, production),
      precision: formatPct(c?.metrics.precision),
      recall: formatPct(c?.metrics.recall),
      specificity: formatPct(c?.metrics.specificity),
      f1: formatPct(c?.metrics.f1),
      excluded: c ? String(c.excluded) : NOT_AVAILABLE,
      smallSample: games === undefined || games === null || games < SMALL_SAMPLE_GAMES,
    };
  });
}

/** One sentence built only from payload figures. */
export function buildSummaryLine(population: VariantPopulation): string {
  const production = productionOf(population);
  const others = orderVariants(population.variants).filter((v) => v.provenance !== 'production');
  const correct = (v: VariantComparisonEntry | undefined) =>
    v?.classification ? String(v.classification.matrix.tp + v.classification.matrix.tn) : NOT_AVAILABLE;
  const games = production?.classification ? String(production.classification.games) : NOT_AVAILABLE;
  const prodText = production
    ? `the blend called ${correct(production)} right (${formatPct(production.classification?.metrics.accuracy)})`
    : `the blend is ${NOT_AVAILABLE}`;
  const closest = others[0];
  if (!closest) {
    return `On these ${games} games, ${prodText}; no other model is graded yet.`;
  }
  return `On the same ${games} games, ${prodText}; ${closest.name} called ${correct(closest)} (${formatPct(closest.classification?.metrics.accuracy)}).`;
}

/**
 * Short drawer line for a population's grading window. The full grading note
 * (written by the R pipeline) is shown on /variants/methodology instead of on
 * the main page.
 */
export function gradingWindowLine(population: Pick<VariantPopulation, 'label' | 'note'>): string {
  const since = population.note?.match(/logged from (\d{4}-\d{2}-\d{2})/)?.[1];
  if (since) return `Graded on games since ${since} that have a logged breakdown by model.`;
  const firstSentence = population.note?.match(/^.*?\.(?=\s|$)/)?.[0];
  if (firstSentence && firstSentence.length <= 140) return firstSentence;
  return population.label ? `Graded on: ${population.label}.` : 'Graded on the same games for every model.';
}

export interface FamilyGroup {
  /** Grouping key; '' when the payload's family is null. */
  family: string;
  label: string;
  rows: ComparisonRow[];
}

/**
 * Splits rows into the pinned production rows and, when the non-production
 * variants span more than one family, one group per family (first-seen
 * order in the payload). `groups` is null when there is nothing to group.
 */
export function groupRowsByFamily(
  population: VariantPopulation,
  rows: ComparisonRow[],
): { production: ComparisonRow[]; others: ComparisonRow[]; groups: FamilyGroup[] | null } {
  const byId = new Map(population.variants.map((v) => [v.id, v]));
  const production = rows.filter((r) => byId.get(r.id)?.provenance === 'production');
  const others = rows.filter((r) => byId.get(r.id)?.provenance !== 'production');
  const families = Array.from(
    new Set(population.variants.filter((v) => v.provenance !== 'production').map((v) => v.family ?? '')),
  );
  if (families.length <= 1) return { production, others, groups: null };
  const groups = families.map((family) => ({
    family,
    label: family || 'Other',
    rows: others.filter((r) => (byId.get(r.id)?.family ?? '') === family),
  }));
  return { production, others, groups };
}

function FamilyToggle({
  group,
  collapsed,
  onToggle,
  className = '',
}: {
  group: FamilyGroup;
  collapsed: boolean;
  onToggle: () => void;
  className?: string;
}) {
  const Icon = collapsed ? ChevronRight : ChevronDown;
  return (
    <button
      type="button"
      onClick={onToggle}
      aria-expanded={!collapsed}
      data-family-toggle={group.family || 'none'}
      className={`inline-flex items-center gap-1 min-h-[24px] text-[0.6875rem] uppercase tracking-wide text-slate-400 hover:text-white ${className}`}
    >
      <Icon className="w-3.5 h-3.5" aria-hidden="true" />
      {group.label} ({group.rows.length})
    </button>
  );
}

function ProvenanceBadge({ provenance }: { provenance: VariantProvenance }) {
  const label = PROVENANCE_LABEL[provenance] ?? provenance;
  return (
    <span
      className={`inline-block px-1.5 py-0.5 rounded border text-[0.625rem] font-semibold uppercase tracking-wide ${PROVENANCE_CLASS[provenance] ?? 'bg-slate-800 text-slate-300 border-slate-700'}`}
    >
      <GlossaryTerm term={label} label={label} />
    </span>
  );
}

function PopulationTable({
  population,
  selectedId,
  onSelect,
  showAll,
}: {
  population: VariantPopulation;
  selectedId: string | null;
  onSelect: (id: string) => void;
  showAll: boolean;
}) {
  const [sortKey, setSortKey] = useState<SortKey>('accuracy');
  const rows = buildComparisonRows(population, sortKey);
  const byId = new Map(population.variants.map((v) => [v.id, v]));
  const metricColumns = showAll ? ALL_METRIC_COLUMNS : [];
  const { production: prodRows, others: otherRows, groups } = groupRowsByFamily(population, rows);
  const [collapsed, setCollapsed] = useState<Set<string>>(() => new Set());
  const toggleFamily = (family: string) =>
    setCollapsed((prev) => {
      const next = new Set(prev);
      if (next.has(family)) next.delete(family);
      else next.add(family);
      return next;
    });

  const sortHeader = (key: SortKey, label: string, align: 'left' | 'right') => (
    <button
      type="button"
      onClick={() => setSortKey(key)}
      className={`inline-flex items-center min-h-[24px] min-w-[24px] font-medium hover:text-white ${sortKey === key ? 'text-white' : ''} ${align === 'right' ? 'ml-auto' : ''}`}
      aria-pressed={sortKey === key}
    >
      {label}
    </button>
  );

  const renderRow = (row: ComparisonRow) => {
    const entry = byId.get(row.id)!;
    const selected = row.id === selectedId;
    const muted = row.smallSample ? 'text-slate-400' : 'text-slate-200';
    return (
      <tr
        key={row.id}
        onClick={() => onSelect(row.id)}
        className={`cursor-pointer ${muted} ${selected ? 'bg-sky-500/10' : 'hover:bg-slate-800/40'}`}
        aria-selected={selected}
        data-variant-row={row.id}
      >
        <td className="py-2 pr-3">
          <div className="font-medium">{row.variant}</div>
          <div className="text-[0.625rem] font-mono text-slate-400">{row.id}</div>
          {row.smallSample && (
            <span className="inline-block mt-0.5 px-1.5 py-0.5 rounded bg-slate-800/80 text-slate-400 text-[0.625rem]">
              small sample
            </span>
          )}
        </td>
        <td className="py-2 px-2"><ProvenanceBadge provenance={entry.provenance} /></td>
        <td className="py-2 px-2 text-right font-mono">{row.games}</td>
        <td className="py-2 px-2 text-right font-mono">
          <div>{row.accuracy}</div>
          <div className="text-[0.625rem] text-slate-400">{row.interval}</div>
        </td>
        <td className="py-2 px-2 text-right font-mono">{row.gap}</td>
        {metricColumns.map((col) => (
          <td key={col.key} className="py-2 px-2 text-right font-mono">
            {String(row[col.key as keyof ComparisonRow])}
          </td>
        ))}
      </tr>
    );
  };

  const renderCard = (row: ComparisonRow) => {
    const entry = byId.get(row.id)!;
    const selected = row.id === selectedId;
    return (
      <div
        key={row.id}
        data-variant-card={row.id}
        className={`w-full text-left rounded-lg border p-3 space-y-1 ${selected ? 'border-sky-500/60 bg-sky-500/10' : 'border-slate-800 bg-surface'} ${row.smallSample ? 'text-slate-400' : 'text-slate-200'}`}
      >
        <div className="flex items-start justify-between gap-2">
          <div>
            <div className="text-sm font-medium">{row.variant}</div>
            <div className="text-[0.625rem] font-mono text-slate-400">{row.id}</div>
          </div>
          <ProvenanceBadge provenance={entry.provenance} />
        </div>
        <div className="grid grid-cols-3 gap-2 text-xs font-mono">
          <div><div className="text-[0.625rem] text-slate-400 font-sans">Games</div>{row.games}</div>
          <div><div className="text-[0.625rem] text-slate-400 font-sans">Accuracy</div>{row.accuracy}</div>
          <div><div className="text-[0.625rem] text-slate-400 font-sans">Gap (pp)</div>{row.gap}</div>
        </div>
        <div className="text-[0.625rem] text-slate-400">95% interval: {row.interval}</div>
        {showAll && (
          <div className="grid grid-cols-3 gap-2 text-[0.6875rem] font-mono pt-1">
            {ALL_METRIC_COLUMNS.map((col) => (
              <div key={col.key}>
                <div className="text-[0.625rem] text-slate-400 font-sans">{col.label}</div>
                {String(row[col.key as keyof ComparisonRow])}
              </div>
            ))}
          </div>
        )}
        {row.smallSample && <div className="text-[0.625rem]">small sample</div>}
        <button
          type="button"
          onClick={() => onSelect(row.id)}
          aria-pressed={selected}
          className="mt-1 min-h-[24px] text-xs font-semibold text-sky-400 hover:text-sky-300"
        >
          {selected ? 'Breakdown shown below' : 'Show breakdown'}
        </button>
      </div>
    );
  };

  const colCount = 5 + metricColumns.length;

  return (
    <>
      {/* Desktop table */}
      <div className="hidden md:block overflow-x-auto">
        <table className="w-full text-xs text-left">
          <thead>
            <tr className="border-b border-slate-800 text-slate-400">
              <th className="py-2 pr-3">{sortHeader('name', 'Variant', 'left')}</th>
              <th className="py-2 px-2 font-medium">Provenance</th>
              <th className="py-2 px-2 text-right">{sortHeader('games', 'Games', 'right')}</th>
              <th className="py-2 px-2 text-right">
                {sortHeader('accuracy', 'Accuracy', 'right')}
                <div className="text-[0.625rem] font-normal">
                  95% <GlossaryTerm term="Wilson interval" />
                </div>
              </th>
              <th className="py-2 px-2 text-right font-medium">Gap to production (pp)</th>
              {metricColumns.map((col) => (
                <th key={col.key} className="py-2 px-2 text-right font-medium">{col.label}</th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-900">
            {prodRows.map(renderRow)}
            {groups
              ? groups.map((group) => {
                  const isCollapsed = collapsed.has(group.family);
                  return (
                    <React.Fragment key={group.family || 'none'}>
                      <tr>
                        <td colSpan={colCount} className="pt-3 pb-1">
                          <FamilyToggle
                            group={group}
                            collapsed={isCollapsed}
                            onToggle={() => toggleFamily(group.family)}
                          />
                        </td>
                      </tr>
                      {!isCollapsed && group.rows.map(renderRow)}
                    </React.Fragment>
                  );
                })
              : otherRows.map(renderRow)}
          </tbody>
        </table>
      </div>

      {/* Mobile cards */}
      <div className="md:hidden space-y-2">
        {prodRows.map((row) => renderCard(row))}
        {groups
          ? groups.map((group) => {
              const isCollapsed = collapsed.has(group.family);
              return (
                <div key={group.family || 'none'} className="space-y-2">
                  <FamilyToggle
                    group={group}
                    collapsed={isCollapsed}
                    onToggle={() => toggleFamily(group.family)}
                    className="pt-2"
                  />
                  {!isCollapsed && group.rows.map((row) => renderCard(row))}
                </div>
              );
            })
          : otherRows.map((row) => renderCard(row))}
      </div>
    </>
  );
}

interface VariantComparisonPanelProps {
  comparison: VariantComparison | null;
  /** Used for tests and server rendering; in the browser `?variant=` wins. */
  initialVariantId?: string | null;
}

export const VariantComparisonPanel: React.FC<VariantComparisonPanelProps> = ({
  comparison,
  initialVariantId = null,
}) => {
  const [selectedId, setSelectedId] = useState<string | null>(() =>
    resolveVariantId(comparison, initialVariantId),
  );
  const [activePopId, setActivePopId] = useState<string | null>(() =>
    resolvePopulationId(comparison, resolveVariantId(comparison, initialVariantId)),
  );
  const [showAll, setShowAll] = useState(false);

  // Static export: read the deep link after mount instead of useSearchParams.
  useEffect(() => {
    const requested = new URLSearchParams(window.location.search).get('variant');
    if (requested) {
      const resolved = resolveVariantId(comparison, requested);
      setSelectedId(resolved);
      setActivePopId(resolvePopulationId(comparison, resolved));
    }
  }, [comparison]);

  const select = (id: string) => {
    const resolved = resolveVariantId(comparison, id);
    setSelectedId(resolved);
    setActivePopId(resolvePopulationId(comparison, resolved));
    if (typeof window !== 'undefined' && resolved) {
      const url = new URL(window.location.href);
      url.searchParams.set('variant', resolved);
      window.history.replaceState(null, '', url.toString());
    }
  };

  const switchPopulation = (pop: VariantPopulation) => {
    setActivePopId(pop.id);
    const nextProd = productionOf(pop) ?? pop.variants[0];
    if (nextProd) {
      setSelectedId(nextProd.id);
      if (typeof window !== 'undefined') {
        const url = new URL(window.location.href);
        url.searchParams.set('variant', nextProd.id);
        window.history.replaceState(null, '', url.toString());
      }
    }
  };

  const populations = useMemo(() => comparison?.populations ?? [], [comparison]);
  const activePop = useMemo(
    () => populations.find((p) => p.id === activePopId) ?? populations[0] ?? null,
    [populations, activePopId],
  );

  const selected = useMemo(() => {
    for (const pop of populations) {
      const v = pop.variants.find((x) => x.id === selectedId);
      if (v) return { pop, v };
    }
    return null;
  }, [populations, selectedId]);

  if (!comparison || populations.length === 0 || !activePop) {
    return (
      <section className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-2">
        <h2 className="text-lg font-bold text-white">Variant comparison</h2>
        <p className="text-sm text-slate-400">
          Graded variant comparison is not yet available.
        </p>
      </section>
    );
  }

  const downloadCsv = () => {
    const rows = populations.flatMap((p) => buildComparisonRows(p));
    exportToCsv(
      rows as unknown as Record<string, unknown>[],
      comparisonColumns(showAll),
      'wnba_variant_comparison',
    );
  };

  return (
    <section
      className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 sm:p-6 space-y-5"
      data-testid="variant-comparison"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="space-y-1">
          <h2 className="text-lg font-bold text-white">Variant comparison</h2>
          <p className="text-xs text-slate-400 max-w-2xl">
            Each model in the blend, graded on the same games.{' '}
            <MethodologyLink href="/variants/methodology/#grading">How grading works →</MethodologyLink>
          </p>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => setShowAll((s) => !s)}
            aria-pressed={showAll}
            className="min-h-[24px] text-xs px-3 py-1.5 rounded-md border border-slate-700 text-slate-200 hover:bg-slate-800"
          >
            {showAll ? 'Show fewer metrics' : 'Show all metrics'}
          </button>
          <button
            type="button"
            onClick={downloadCsv}
            className="inline-flex items-center gap-1.5 min-h-[24px] text-xs px-3 py-1.5 rounded-md border border-slate-700 text-slate-200 hover:bg-slate-800"
          >
            <Download className="w-3.5 h-3.5" aria-hidden="true" />
            Download CSV
          </button>
        </div>
      </div>

      {populations.length > 1 && (
        <div
          className="flex flex-wrap items-center gap-2 border-b border-slate-800 pb-3"
          role="group"
          aria-label="Evaluation population"
        >
          {populations.map((pop) => {
            const isActive = pop.id === activePop.id;
            return (
              <button
                key={pop.id}
                type="button"
                onClick={() => switchPopulation(pop)}
                aria-pressed={isActive}
                data-population-switch={pop.id}
                className={`min-h-[24px] px-3 py-1.5 rounded-lg text-xs font-semibold border transition-colors ${
                  isActive
                    ? 'bg-sky-500/20 text-white border-sky-500/50'
                    : 'bg-surface text-slate-300 border-slate-800 hover:text-white hover:bg-slate-800/60'
                }`}
              >
                {pop.label} ({pop.games.toLocaleString()} games)
              </button>
            );
          })}
        </div>
      )}

      <div key={activePop.id} className="space-y-3">
        <div className="space-y-1">
          <h3 className="text-sm font-semibold text-white">{activePop.label}</h3>
          <p className="text-sm text-slate-300" data-testid="variant-summary">
            {buildSummaryLine(activePop)}
          </p>
          <InlineDrawer>{gradingWindowLine(activePop)}</InlineDrawer>
        </div>
        <PopulationTable
          key={activePop.id}
          population={activePop}
          selectedId={selectedId}
          onSelect={select}
          showAll={showAll}
        />
      </div>

      <div className="space-y-3 pt-2 border-t border-slate-800">
        <label className="flex flex-wrap items-center gap-2 text-xs text-slate-300 pt-3">
          <span>Breakdown for</span>
          <select
            value={selectedId ?? ''}
            onChange={(e) => select(e.target.value)}
            className="bg-surface border border-slate-700 rounded-md px-2 py-1 text-slate-100"
          >
            {populations.map((pop) => (
              <optgroup key={pop.id} label={pop.label}>
                {orderVariants(pop.variants).map((v) => (
                  <option key={v.id} value={v.id}>{v.name}</option>
                ))}
              </optgroup>
            ))}
          </select>
        </label>
        <ClassificationPanel
          report={selected?.v.classification ?? undefined}
          title={selected ? `${selected.v.name} (${selected.pop.label})` : 'Variant breakdown'}
        />
      </div>
    </section>
  );
};
