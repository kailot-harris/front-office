'use client';

/**
 * Seven-lane run chart, left end to right end (front-office#339 lane chart, shared with #340).
 *
 * Presentation only: each caller says what a lane shows (figure, bar, footer) and how it is
 * tiered. Tier styling never relies on colour alone: ranked lanes have a solid border, early
 * reads a dashed border and greyed text, hidden (below the minimum) lanes a dotted border and
 * a text label. The diverging bar carries its direction by side and, above the comparison, a
 * hatch pattern; callers add a signed number and a ▲/▼ glyph.
 */
import React from 'react';

export type LaneTier = 'ranked' | 'early_read' | 'hidden';

export const HATCH = 'repeating-linear-gradient(45deg, transparent 0 3px, rgb(0 0 0 / 0.35) 3px 5px)';

/** Bar from a centre line: above (hatched) or below the comparison, scaled to `max`. */
export function DivergingBar({
  value,
  max,
  muted,
  orientation,
}: {
  value: number;
  max: number;
  muted: boolean;
  orientation: 'h' | 'v';
}) {
  const pctLen = Math.min(50, (Math.abs(value) / max) * 50);
  const above = value > 0;
  const colour = muted ? 'bg-slate-500' : above ? 'bg-amber-500' : 'bg-sky-500';
  const style: React.CSSProperties =
    orientation === 'h'
      ? { position: 'absolute', top: 0, bottom: 0, width: `${pctLen}%`, [above ? 'left' : 'right']: '50%' }
      : { position: 'absolute', left: 0, right: 0, height: `${pctLen}%`, [above ? 'bottom' : 'top']: '50%' };
  if (above) style.backgroundImage = HATCH;
  return <span aria-hidden="true" className={`${colour} rounded-sm`} style={style} data-direction={above ? 'above' : 'below'} />;
}

export function laneCellClasses(tier: LaneTier, selected: boolean): string {
  const base = 'relative flex flex-col items-center justify-center gap-0.5 p-2 text-center focus:outline-none focus-visible:ring-2 focus-visible:ring-indigo-400';
  const t =
    tier === 'ranked'
      ? 'bg-slate-900 border border-slate-600'
      : tier === 'early_read'
        ? 'bg-slate-900/60 border border-dashed border-slate-600 opacity-90'
        : 'bg-slate-950 border border-dotted border-slate-700';
  return `${base} ${t} ${selected ? 'ring-2 ring-indigo-400' : ''}`;
}

export interface LaneChartItem {
  id: string;
  label: string;
  tier: LaneTier;
  /** Native tooltip text. */
  title: string;
  /** Screen-reader sentence for the lane. */
  srText: string;
  /** The vertical bar (usually a DivergingBar), or null. */
  bar: React.ReactNode;
  figure: React.ReactNode;
  footer: React.ReactNode;
}

export interface LaneChartProps {
  order: readonly string[];
  items: LaneChartItem[];
  selectedId: string | null;
  onSelect: (id: string | null) => void;
  testId: string;
  laneTestId: string;
  ariaLabel?: string;
}

export function LaneChart({ order, items, selectedId, onSelect, testId, laneTestId, ariaLabel = 'Run lanes from left end to right end' }: LaneChartProps) {
  const byId = new Map(items.map((c) => [c.id, c]));
  return (
    <div className="rounded-lg border border-emerald-900/60 bg-emerald-950/20 p-2" data-testid={testId}>
      <div className="grid grid-cols-7 gap-1" role="group" aria-label={ariaLabel}>
        {order.map((id) => {
          const c = byId.get(id);
          if (!c) return <div key={id} />;
          const isSel = selectedId === id;
          return (
            <button
              key={id}
              type="button"
              className={`${laneCellClasses(c.tier, isSel)} min-h-[9rem] justify-between`}
              title={c.title}
              aria-pressed={isSel}
              data-testid={laneTestId}
              data-lane={id}
              data-tier={c.tier}
              onClick={() => onSelect(isSel ? null : id)}
            >
              <span className="text-[11px] leading-tight text-slate-400">{c.label}</span>
              <span className="sr-only">{c.srText}</span>
              <span className="relative block h-12 w-3" aria-hidden="true">
                <span className="absolute inset-x-0 top-1/2 h-px -translate-x-1 bg-slate-500" style={{ width: '1.25rem' }} />
                {c.bar}
              </span>
              {c.figure}
              <span className="flex flex-col items-center">{c.footer}</span>
            </button>
          );
        })}
      </div>
    </div>
  );
}

export default LaneChart;
