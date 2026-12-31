'use client';

/**
 * Sport-neutral game-flow chart for a replay: the whole game drawn faintly,
 * the part up to the replay index drawn solid, and a cursor. Click or drag on
 * the chart to jump; arrow keys step one burst.
 */
import React, { useRef } from 'react';
import { indexAtX } from '@/lib/flow/replay';

export interface FlowChartProps {
  /** x of each play (e.g. game seconds), in play order. */
  xs: readonly number[];
  /** y of each play in [0, 1] (0.5 is the even line); null draws nothing (playoff overtime, NFL_analytics#516). */
  ys: readonly (number | null)[];
  /** y before the first play. */
  y0: number;
  /** Replay index (-1 = before the first play). */
  index: number;
  /** Fixed axis length, so the chart does not rescale as the replay moves. */
  maxX: number;
  /** x positions of period dividers. */
  dividers: readonly number[];
  label: string;
  valueText: string;
  onSeek: (i: number) => void;
  onBack: () => void;
  onForward: () => void;
}

const W = 600;
const H = 140;

export function FlowChart({ xs, ys, y0, index, maxX, dividers, label, valueText, onSeek, onBack, onForward }: FlowChartProps) {
  const ref = useRef<SVGSVGElement | null>(null);
  const px = (x: number) => (x / maxX) * W;
  const py = (y: number) => (1 - y) * H;
  const path = (n: number) => {
    const pts = [`M0,${py(y0).toFixed(1)}`];
    for (let k = 0; k < n; k++) {
      const y = ys[k];
      if (y != null) pts.push(`L${px(xs[k]).toFixed(1)},${py(y).toFixed(1)}`);
    }
    return pts.join(' ');
  };
  const cursorX = index >= 0 ? px(xs[index]) : 0;
  const seekAt = (clientX: number) => {
    const r = ref.current?.getBoundingClientRect();
    if (!r || r.width <= 0) return;
    const x = ((clientX - r.left) / r.width) * maxX;
    onSeek(indexAtX(xs, x));
  };
  return (
    <svg
      ref={ref}
      viewBox={`0 0 ${W} ${H}`}
      className="w-full h-36 cursor-pointer touch-none select-none focus:outline-none focus:ring-2 focus:ring-emerald-500/50 rounded"
      role="slider"
      tabIndex={0}
      aria-label={label}
      aria-valuemin={-1}
      aria-valuemax={xs.length - 1}
      aria-valuenow={index}
      aria-valuetext={valueText}
      data-testid="flow-chart"
      onPointerDown={(e) => {
        e.currentTarget.setPointerCapture?.(e.pointerId);
        seekAt(e.clientX);
      }}
      onPointerMove={(e) => {
        if (e.buttons === 1) seekAt(e.clientX);
      }}
      onClick={(e) => seekAt(e.clientX)}
      onKeyDown={(e) => {
        if (e.key === 'ArrowLeft') {
          e.preventDefault();
          onBack();
        } else if (e.key === 'ArrowRight') {
          e.preventDefault();
          onForward();
        }
      }}
    >
      {dividers.map((d) => (
        <line key={d} x1={px(d)} x2={px(d)} y1={0} y2={H} stroke="currentColor" className="text-slate-800" />
      ))}
      <line x1={0} x2={W} y1={H / 2} y2={H / 2} stroke="currentColor" className="text-slate-700" strokeDasharray="3 3" />
      <path d={path(xs.length)} fill="none" stroke="currentColor" className="text-slate-600" strokeWidth={1} data-testid="flow-curve-whole" />
      <path d={path(index + 1)} fill="none" stroke="currentColor" className="text-emerald-400" strokeWidth={1.75} data-testid="flow-curve-replay" />
      <line x1={cursorX} x2={cursorX} y1={0} y2={H} stroke="currentColor" className="text-amber-300" strokeWidth={1} />
    </svg>
  );
}
