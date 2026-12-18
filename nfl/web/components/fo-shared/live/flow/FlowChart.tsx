'use client';

/**
 * Game flow chart for an archived game (front-office#434, from NBA_analytics#371; epic #419).
 *
 * Plots the home team's win probability as stored in the archive (plays[].homeWp, fixed when
 * the game was archived; never recomputed here). A game archived without win-probability
 * inputs has no stored values and is drawn as the score margin instead. Sport-neutral: the
 * caller passes one point per play (replay.js flowPoints with its adapter's gameSec), the
 * total game length and the period marks. Plays after the replay index are drawn faint; a
 * cursor marks the current play. Click or drag to jump (onSeek gets the index of the last
 * play at or before that position); arrow keys step one burst.
 *
 * Styles use only the --fo-* design tokens, in a scoped <style> block.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import React, { useMemo, useRef } from 'react';
import { hasStoredWp, indexAtX, type FlowPoint } from './replay.js';
import { formatRunWpSummary, type UnansweredRun } from './runLabels.js';

export interface FlowPeriodMark {
  /** Position where the period starts, in the same unit as FlowPoint.x. */
  start: number;
  label: string;
}

export interface FlowChartProps {
  points: readonly FlowPoint[];
  /** Total game length on the x axis (same unit as FlowPoint.x). */
  totalX: number;
  /** Every period, first included, in order. */
  periods: readonly FlowPeriodMark[];
  index: number;
  homeAbbr: string;
  awayAbbr: string;
  onSeek: (index: number) => void;
  onStep?: (dir: 1 | -1) => void;
  /** Optional unanswered runs to shade as vertical bands (front-office#482). Omit to keep default chart. */
  runs?: readonly UnansweredRun[];
}

export const FLOW_CHART_CSS = `
.fo-flow-chart{display:block;width:100%;touch-action:none;user-select:none;border-radius:var(--fo-radius);
  background:var(--fo-surface);color:var(--fo-text-muted)}
.fo-flow-chart:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-accent);outline-offset:2px}
.fo-flow-chart .fo-flow-grid{stroke:var(--fo-border)}
.fo-flow-chart .fo-flow-mid{stroke:var(--fo-text-muted)}
.fo-flow-chart .fo-flow-period{stroke:var(--fo-border);stroke-dasharray:3 3}
.fo-flow-chart text{fill:var(--fo-text-muted)}
.fo-flow-chart .fo-flow-title{fill:var(--fo-text)}
.fo-flow-chart .fo-flow-full{fill:none;stroke:var(--fo-border);stroke-width:1}
.fo-flow-chart .fo-flow-line{fill:none;stroke:var(--fo-accent);stroke-width:1.75}
.fo-flow-chart .fo-flow-cursor{stroke:var(--fo-text);fill:none}
.fo-flow-chart .fo-flow-run-group{cursor:pointer}
.fo-flow-chart .fo-flow-run-band{opacity:.12;transition:opacity .12s}
.fo-flow-chart .fo-flow-run-band.fo-flow-run-big{opacity:.22}
.fo-flow-chart .fo-flow-run-group:hover .fo-flow-run-band{opacity:.34}
.fo-flow-chart .fo-flow-run-cap{opacity:.85}
.fo-flow-chart .fo-flow-run-home{fill:var(--fo-accent)}
.fo-flow-chart .fo-flow-run-away{fill:var(--fo-warning)}
@media (forced-colors:active){
  .fo-flow-chart .fo-flow-line{stroke:Highlight}
  .fo-flow-chart .fo-flow-cursor{stroke:CanvasText}
  .fo-flow-chart .fo-flow-run-cap{fill:Highlight}
  .fo-flow-chart text{fill:CanvasText}
}
`;

const W = 600;
/** Width to height 4:1 keeps the play text under the chart on the first screen of a detail panel. */
const H = 150;
const PAD_L = 40;
const PAD_R = 8;
const PAD_T = 12;
const PAD_B = 22;

const signed = (n: number) => (n > 0 ? `+${n}` : `${n}`);
const pct = (v: number) => `${Math.round(v * 100)}%`;

function stepPath(pts: readonly FlowPoint[], x: (v: number) => number, y: (p: FlowPoint) => number): string {
  let d = '';
  pts.forEach((p, i) => {
    d += i === 0 ? `M${x(p.x).toFixed(1)},${y(p).toFixed(1)}` : `H${x(p.x).toFixed(1)}V${y(p).toFixed(1)}`;
  });
  return d;
}

export function FlowChart({ points, totalX, periods, index, homeAbbr, awayAbbr, onSeek, onStep, runs }: FlowChartProps) {
  const dragging = useRef(false);
  const total = Math.max(1, totalX);
  const wpMode = useMemo(() => hasStoredWp(points), [points]);
  const yMax = useMemo(() => Math.ceil(Math.max(5, ...points.map((p) => Math.abs(p.margin))) / 5) * 5, [points]);
  const x = (v: number) => PAD_L + (Math.min(Math.max(0, v), total) / total) * (W - PAD_L - PAD_R);
  // Plot value in [-1, 1]: win probability 0..1 around 50%, or margin over yMax.
  const val = (p: FlowPoint) => (wpMode ? 2 * (p.wp as number) - 1 : p.margin / yMax);
  const yv = (v: number) => PAD_T + ((1 - v) / 2) * (H - PAD_T - PAD_B);
  const y = (p: FlowPoint) => yv(val(p));
  const ticks = wpMode
    ? [{ v: 1, label: '100%' }, { v: 0, label: '50%' }, { v: -1, label: '0%' }]
    : [{ v: 1, label: signed(yMax) }, { v: 0, label: '0' }, { v: -1, label: signed(-yMax) }];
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
    <>
      <style dangerouslySetInnerHTML={{ __html: FLOW_CHART_CSS }} />
      <svg
        viewBox={`0 0 ${W} ${H}`}
        className="fo-flow-chart"
        role="img"
        tabIndex={0}
        aria-label={
          wpMode
            ? `${homeAbbr} win probability over the game${cur?.wp != null ? `, ${pct(cur.wp)} at the current play` : ''}. Click or drag to jump.`
            : `Score margin, ${homeAbbr} minus ${awayAbbr}, over the game. Click or drag to jump.`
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
            <line x1={PAD_L} x2={W - PAD_R} y1={yv(t.v)} y2={yv(t.v)} className={t.v === 0 ? 'fo-flow-mid' : 'fo-flow-grid'} />
            <text x={PAD_L - 4} y={yv(t.v) + 3} textAnchor="end" fontSize={9}>{t.label}</text>
          </g>
        ))}
        <text x={PAD_L + 4} y={PAD_T + 8} fontSize={10} className="fo-flow-title" aria-hidden="true">
          {wpMode ? `${homeAbbr} win probability` : `${homeAbbr} lead`}
        </text>
        <text x={PAD_L + 4} y={H - PAD_B - 4} fontSize={10} className="fo-flow-title" aria-hidden="true">
          {wpMode ? `below 50%: ${awayAbbr} more likely` : `${awayAbbr} lead`}
        </text>
        {periods.map((p, i) => {
          const end = i + 1 < periods.length ? periods[i + 1].start : total;
          return (
            <g key={`${p.label}-${i}`} aria-hidden="true" data-testid="flow-chart-period">
              {i > 0 && <line x1={x(p.start)} x2={x(p.start)} y1={PAD_T} y2={H - PAD_B} className="fo-flow-period" />}
              <text x={(x(p.start) + x(end)) / 2} y={H - 7} textAnchor="middle" fontSize={9}>{p.label}</text>
            </g>
          );
        })}
        {runs && runs.length > 0 && runs.map((r, ri) => {
          const x1 = x(r.startX);
          const x2 = Math.min(W - PAD_R, Math.max(x1 + 4, x(r.endX)));
          const bandW = Math.max(4, x2 - x1);
          const teamCls = r.team === 'home' ? 'fo-flow-run-home' : 'fo-flow-run-away';
          const abbr = r.team === 'home' ? homeAbbr : awayAbbr;
          const wpSummary = formatRunWpSummary(r);
          return (
            <g
              key={`${r.team}-${r.startIdx}-${ri}`}
              className="fo-flow-run-group"
              data-testid="flow-chart-run-band"
              data-team={r.team}
              data-points={r.points}
              onPointerDown={(e) => {
                e.stopPropagation();
                onSeek(r.endIdx);
              }}
              onClick={(e) => e.stopPropagation()}
            >
              <title>{`${abbr} ${r.points}-0 run${wpSummary ? ` · WP ${wpSummary}` : ''}`}</title>
              <rect
                x={x1}
                y={PAD_T}
                width={bandW}
                height={H - PAD_T - PAD_B}
                rx={2}
                className={`fo-flow-run-band ${teamCls}${r.isBigSwing ? ' fo-flow-run-big' : ''}`}
              />
              <rect x={x1} y={PAD_T} width={bandW} height={3} className={`fo-flow-run-cap ${teamCls}`} />
            </g>
          );
        })}
        <path d={stepPath(points, x, y)} className="fo-flow-full" data-testid="flow-chart-full" />
        <path d={stepPath(shown, x, y)} className="fo-flow-line" data-testid="flow-chart-line" />
        {cur && (
          <g aria-hidden="true" data-testid="flow-chart-cursor">
            <line x1={x(cur.x)} x2={x(cur.x)} y1={PAD_T} y2={H - PAD_B} className="fo-flow-cursor" />
            <circle cx={x(cur.x)} cy={y(cur)} r={3.5} strokeWidth={2} className="fo-flow-cursor" />
          </g>
        )}
      </svg>
    </>
  );
}
