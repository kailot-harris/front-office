'use client';

/**
 * Game flow chart for an archived game (NBA_analytics#371). It plots the home team's
 * win probability as stored in the archive (plays[].homeWp, fixed when the game was
 * archived; never recomputed here). A game archived without win-probability inputs has
 * no stored values and is drawn as the score margin instead. Sport-neutral: the
 * caller passes one point per play (lib/flow/replay.ts flowPoints), the total game
 * length and the period boundaries. Plays after the replay index are drawn faint; a
 * cursor marks the current play. Click or drag on the chart to jump (onSeek gets the
 * index of the last play at or before that game time); arrow keys step one burst.
 */
import React, { useMemo, useRef } from 'react';
import { hasStoredWp, indexAtX, type FlowPoint } from '@/lib/flow/replay';

export interface FlowChartProps {
  points: readonly FlowPoint[];
  /** Total game length on the x axis (same unit as FlowPoint.x). */
  totalX: number;
  /** Period starts after the first, with labels for each period [start, label]. */
  periods: readonly { start: number; label: string }[];
  index: number;
  homeAbbr: string;
  awayAbbr: string;
  onSeek: (index: number) => void;
  onStep?: (dir: 1 | -1) => void;
}

const W = 600;
/**
 * The chart scales to the width of whatever holds it, so its height is set by
 * this aspect ratio alone. 600x150 keeps the play text that follows the chart
 * inside the past-game modal's first screen at the widths the modal actually
 * takes (it is capped at 78vh / 640px): at 200 the chart alone was ~280px on a
 * wide modal and pushed the play description below the fold. A ratio cannot
 * guarantee that on every viewport, but it costs the curve little -- win
 * probability is read along time, not height -- and buys ~70px back everywhere.
 */
const H = 150;
const PAD_L = 40;
const PAD_R = 8;
const PAD_T = 12;
const PAD_B = 22;

const signed = (n: number) => (n > 0 ? `+${n}` : `${n}`);

function stepPath(pts: readonly FlowPoint[], x: (v: number) => number, y: (p: FlowPoint) => number): string {
  let d = '';
  pts.forEach((p, i) => {
    d += i === 0 ? `M${x(p.x).toFixed(1)},${y(p).toFixed(1)}` : `H${x(p.x).toFixed(1)}V${y(p).toFixed(1)}`;
  });
  return d;
}

const pct = (v: number) => `${Math.round(v * 100)}%`;

export function FlowChart({ points, totalX, periods, index, homeAbbr, awayAbbr, onSeek, onStep }: FlowChartProps) {
  const dragging = useRef(false);
  const total = Math.max(1, totalX);
  const wpMode = useMemo(() => hasStoredWp(points), [points]);
  const yMax = useMemo(() => Math.ceil(Math.max(5, ...points.map((p) => Math.abs(p.margin))) / 5) * 5, [points]);
  const x = (v: number) => PAD_L + (Math.min(Math.max(0, v), total) / total) * (W - PAD_L - PAD_R);
  // Plot value in [-1, 1]: win probability 0..1 mapped around 50%, or margin over yMax.
  const val = (p: FlowPoint) => (wpMode ? 2 * (p.wp as number) - 1 : p.margin / yMax);
  const yv = (v: number) => PAD_T + ((1 - v) / 2) * (H - PAD_T - PAD_B);
  const y = (p: FlowPoint) => yv(val(p));
  const ticks = wpMode
    ? [
        { v: 1, label: '100%' },
        { v: 0, label: '50%' },
        { v: -1, label: '0%' },
      ]
    : [
        { v: 1, label: signed(yMax) },
        { v: 0, label: '0' },
        { v: -1, label: signed(-yMax) },
      ];
  const shown = points.slice(0, index + 1);
  const cur = points[Math.min(index, points.length - 1)];

  const seekFrom = (e: React.PointerEvent<SVGSVGElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    if (rect.width <= 0 || points.length === 0) return;
    const vx = ((e.clientX - rect.left) / rect.width) * W;
    const gx = ((vx - PAD_L) / (W - PAD_L - PAD_R)) * total;
    onSeek(indexAtX(points, gx));
  };

  return (
    <svg
      viewBox={`0 0 ${W} ${H}`}
      className="w-full touch-none select-none rounded-md bg-surface/40 focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent-400"
      role="img"
      tabIndex={0}
      aria-label={
        wpMode
          ? `${homeAbbr} win probability over game time${cur?.wp != null ? `, ${pct(cur.wp)} at the current play` : ''}. Click or drag to jump.`
          : `Score margin, ${homeAbbr} minus ${awayAbbr}, over game time. Click or drag to jump.`
      }
      data-testid="flow-chart"
      data-mode={wpMode ? 'wp' : 'margin'}
      onPointerDown={(e) => {
        dragging.current = true;
        e.currentTarget.setPointerCapture?.(e.pointerId);
        seekFrom(e);
      }}
      onPointerMove={(e) => {
        if (dragging.current) seekFrom(e);
      }}
      onPointerUp={() => {
        dragging.current = false;
      }}
      onPointerCancel={() => {
        dragging.current = false;
      }}
      onKeyDown={(e) => {
        if (!onStep) return;
        if (e.key === 'ArrowRight') {
          e.preventDefault();
          onStep(1);
        } else if (e.key === 'ArrowLeft') {
          e.preventDefault();
          onStep(-1);
        }
      }}
    >
      {ticks.map((t) => (
        <g key={t.v} aria-hidden="true">
          <line x1={PAD_L} x2={W - PAD_R} y1={yv(t.v)} y2={yv(t.v)} stroke="currentColor" className={t.v === 0 ? 'text-slate-500' : 'text-slate-800'} />
          <text x={PAD_L - 4} y={yv(t.v) + 3} textAnchor="end" fontSize={9} className="fill-slate-400">
            {t.label}
          </text>
        </g>
      ))}
      <text x={PAD_L + 4} y={PAD_T + 8} fontSize={10} className="fill-slate-300" aria-hidden="true">{wpMode ? `${homeAbbr} win probability` : `${homeAbbr} lead`}</text>
      <text x={PAD_L + 4} y={H - PAD_B - 4} fontSize={10} className="fill-slate-300" aria-hidden="true">{wpMode ? `below 50%: ${awayAbbr} more likely` : `${awayAbbr} lead`}</text>
      {periods.map((p, i) => {
        const end = i + 1 < periods.length ? periods[i + 1].start : total;
        return (
          <g key={p.label} aria-hidden="true" data-testid="flow-chart-period">
            {i > 0 && <line x1={x(p.start)} x2={x(p.start)} y1={PAD_T} y2={H - PAD_B} stroke="currentColor" strokeDasharray="3 3" className="text-slate-600" />}
            <text x={(x(p.start) + x(end)) / 2} y={H - 7} textAnchor="middle" fontSize={9} className="fill-slate-400">
              {p.label}
            </text>
          </g>
        );
      })}
      <path d={stepPath(points, x, y)} fill="none" stroke="currentColor" strokeWidth={1} className="text-slate-600" data-testid="flow-chart-full" />
      <path d={stepPath(shown, x, y)} fill="none" stroke="currentColor" strokeWidth={1.75} className="text-indigo-400" data-testid="flow-chart-line" />
      {cur && (
        <g aria-hidden="true" data-testid="flow-chart-cursor">
          <line x1={x(cur.x)} x2={x(cur.x)} y1={PAD_T} y2={H - PAD_B} stroke="currentColor" className="text-amber-300" />
          <circle cx={x(cur.x)} cy={y(cur)} r={3.5} fill="none" stroke="currentColor" strokeWidth={2} className="text-amber-300" />
        </g>
      )}
    </svg>
  );
}
