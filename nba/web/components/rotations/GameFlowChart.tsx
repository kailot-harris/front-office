'use client';

/**
 * Game flow chart for the rotation game panel (NBA_analytics#294, Part 2):
 * score margin over elapsed game time from the page team's side, a zero line,
 * period boundaries and a short summary (largest leads, lead changes, times
 * tied, linescore). Drawn in plain SVG; the project has no chart library.
 *
 * Linked timeline: `markerSec` (seconds from tip-off) is shared with the
 * rotation map. Hovering the chart or pressing the arrow keys while it has
 * focus moves the marker; the score at the marker is also read out in an
 * aria-live line. The marker is a line, a ring and text, not colour alone.
 */
import React, { useId, useMemo } from 'react';
import type { GameFlowPayload } from '@/lib/gameDetailTypes';
import { clockLabel, gameLengthSec, periodName, periodStartSec, scoreAt, teamMargin } from '@/lib/gameClock';

export interface GameFlowChartProps {
  flow: GameFlowPayload;
  /** Page team code, e.g. "CHI". */
  team: string;
  opponent: string;
  isHome: boolean;
  /** Marker position in seconds from tip-off, or null for no marker. */
  markerSec: number | null;
  onMarkerChange: (sec: number | null) => void;
}

const W = 600;
const H = 220;
const PAD_L = 44;
const PAD_R = 8;
const PAD_T = 14;
const PAD_B = 24;
const STEP_SEC = 60;

const signed = (n: number): string => (n > 0 ? `+${n}` : `${n}`);

export function GameFlowChart({ flow, team, opponent, isHome, markerSec, onMarkerChange }: GameFlowChartProps) {
  const ids = useId();
  const periods = flow.linescore.periods.length;
  const total = gameLengthSec(periods);
  const points = flow.timeline;

  const { yMax, path } = useMemo(() => {
    const margins = points.map((p) => teamMargin(p.margin, isHome));
    const maxAbs = Math.max(5, ...margins.map((m) => Math.abs(m)));
    const yMaxV = Math.ceil(maxAbs / 5) * 5;
    const x = (s: number) => PAD_L + (s / total) * (W - PAD_L - PAD_R);
    const y = (m: number) => PAD_T + ((yMaxV - m) / (2 * yMaxV)) * (H - PAD_T - PAD_B);
    // Step line: the margin holds until the next scoring play.
    let d = '';
    points.forEach((p, i) => {
      const m = teamMargin(p.margin, isHome);
      if (i === 0) d += `M${x(p.elapsed_sec).toFixed(1)},${y(m).toFixed(1)}`;
      else d += `H${x(p.elapsed_sec).toFixed(1)}V${y(m).toFixed(1)}`;
    });
    if (points.length) d += `H${x(total).toFixed(1)}`;
    return { yMax: yMaxV, path: d };
  }, [points, isHome, total]);

  const x = (s: number) => PAD_L + (s / total) * (W - PAD_L - PAD_R);
  const y = (m: number) => PAD_T + ((yMax - m) / (2 * yMax)) * (H - PAD_T - PAD_B);

  const marker = markerSec === null ? null : Math.min(Math.max(0, markerSec), total);
  const atMarker = marker === null ? null : scoreAt(points, marker);
  const teamScore = (pt: { home_score: number; away_score: number }) => (isHome ? pt.home_score : pt.away_score);
  const oppScore = (pt: { home_score: number; away_score: number }) => (isHome ? pt.away_score : pt.home_score);
  const markerText =
    marker === null || atMarker === null
      ? ''
      : `${clockLabel(marker)}: ${team} ${teamScore(atMarker)}, ${opponent} ${oppScore(atMarker)} (${team} ${signed(teamMargin(atMarker.margin, isHome))})`;

  const secFromEvent = (e: React.MouseEvent<SVGSVGElement>): number | null => {
    const rect = e.currentTarget.getBoundingClientRect();
    if (rect.width <= 0) return null;
    const vx = ((e.clientX - rect.left) / rect.width) * W;
    const s = ((vx - PAD_L) / (W - PAD_L - PAD_R)) * total;
    return Math.min(Math.max(0, s), total);
  };

  const onKeyDown = (e: React.KeyboardEvent<SVGSVGElement>) => {
    const cur = marker ?? 0;
    let next: number | null = null;
    if (e.key === 'ArrowRight' || e.key === 'ArrowUp') next = marker === null ? STEP_SEC : Math.min(total, Math.floor(cur / STEP_SEC) * STEP_SEC + STEP_SEC);
    else if (e.key === 'ArrowLeft' || e.key === 'ArrowDown') next = Math.max(STEP_SEC, Math.ceil(cur / STEP_SEC) * STEP_SEC - STEP_SEC);
    else if (e.key === 'Home') next = STEP_SEC;
    else if (e.key === 'End') next = total;
    else if (e.key === 'Escape') {
      e.preventDefault();
      onMarkerChange(null);
      return;
    }
    if (next !== null) {
      e.preventDefault();
      onMarkerChange(next);
    }
  };

  const teamLead = isHome ? flow.largest_lead_home : flow.largest_lead_away;
  const oppLead = isHome ? flow.largest_lead_away : flow.largest_lead_home;
  const teamPts = isHome ? flow.linescore.home_period_pts : flow.linescore.away_period_pts;
  const oppPts = isHome ? flow.linescore.away_period_pts : flow.linescore.home_period_pts;
  const sum = (a: number[]) => a.reduce((s, v) => s + v, 0);
  const yTicks = [yMax, yMax / 2, 0, -yMax / 2, -yMax];

  return (
    <div className="space-y-3" data-testid="game-flow">
      <p id={`${ids}-desc`} className="text-xs text-slate-400">
        {`Score margin over game time from ${team}'s side: above the zero line ${team} leads, below it ${opponent} leads. Hover the chart, or focus it and use the arrow keys, to mark a moment on the rotation map.`}
      </p>
      <svg
        viewBox={`0 0 ${W} ${H}`}
        className="w-full rounded-md bg-surface/40 focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent"
        role="img"
        tabIndex={0}
        aria-label={`Game flow, ${team} margin against ${opponent} over game time`}
        aria-describedby={`${ids}-desc ${ids}-live`}
        data-testid="game-flow-chart"
        onMouseMove={(e) => {
          const s = secFromEvent(e);
          if (s !== null) onMarkerChange(s);
        }}
        onMouseLeave={() => onMarkerChange(null)}
        onBlur={() => onMarkerChange(null)}
        onKeyDown={onKeyDown}
      >
        {yTicks.map((t) => (
          <g key={t} aria-hidden="true">
            <line x1={PAD_L} x2={W - PAD_R} y1={y(t)} y2={y(t)} stroke="currentColor" className={t === 0 ? 'text-slate-400' : 'text-slate-800'} strokeWidth={t === 0 ? 1.5 : 1} data-testid={t === 0 ? 'game-flow-zero' : undefined} />
            <text x={PAD_L - 4} y={y(t) + 3} textAnchor="end" className="fill-slate-400" fontSize={9}>
              {t === 0 ? '0' : signed(t)}
            </text>
          </g>
        ))}
        <text x={PAD_L + 4} y={PAD_T + 8} className="fill-slate-300" fontSize={10} aria-hidden="true">{`${team} lead`}</text>
        <text x={PAD_L + 4} y={H - PAD_B - 4} className="fill-slate-300" fontSize={10} aria-hidden="true">{`${opponent} lead`}</text>
        {Array.from({ length: periods }, (_, i) => i + 1).map((p) => (
          <g key={p} aria-hidden="true" data-testid="game-flow-period">
            {p > 1 && (
              <line x1={x(periodStartSec(p))} x2={x(periodStartSec(p))} y1={PAD_T} y2={H - PAD_B} stroke="currentColor" className="text-slate-600" strokeDasharray="3 3" />
            )}
            <text x={(x(periodStartSec(p)) + x(periodStartSec(p + 1))) / 2} y={H - 8} textAnchor="middle" className="fill-slate-400" fontSize={9}>
              {periodName(p)}
            </text>
          </g>
        ))}
        <path d={path} fill="none" stroke="currentColor" className="text-indigo-400" strokeWidth={1.75} data-testid="game-flow-line" />
        {marker !== null && (
          <g data-testid="game-flow-marker" aria-hidden="true">
            <line x1={x(marker)} x2={x(marker)} y1={PAD_T} y2={H - PAD_B} stroke="currentColor" className="text-amber-300" strokeWidth={1} />
            {atMarker && (
              <>
                <circle cx={x(marker)} cy={y(teamMargin(atMarker.margin, isHome))} r={4} fill="none" stroke="currentColor" strokeWidth={2} className="text-amber-300" />
                <text x={Math.min(x(marker) + 6, W - 90)} y={PAD_T + 20} fontSize={10} className="fill-slate-100">
                  {`${team} ${teamScore(atMarker)}-${oppScore(atMarker)} ${opponent}`}
                </text>
              </>
            )}
          </g>
        )}
      </svg>
      <p id={`${ids}-live`} aria-live="polite" className="min-h-4 text-xs text-slate-200" data-testid="game-flow-live">
        {markerText}
      </p>
      <ul className="grid grid-cols-2 gap-x-4 gap-y-1 text-xs text-slate-300 sm:grid-cols-4" data-testid="game-flow-summary">
        <li>{`Largest ${team} lead: ${teamLead}`}</li>
        <li>{`Largest ${opponent} lead: ${oppLead}`}</li>
        <li>{`Lead changes: ${flow.lead_changes}`}</li>
        <li>{`Times tied: ${flow.times_tied}`}</li>
      </ul>
      <div className="overflow-x-auto">
        <table className="text-xs tabular-nums" data-testid="game-flow-linescore">
          <caption className="sr-only">Points by period</caption>
          <thead>
            <tr className="text-slate-400">
              <th scope="col" className="pr-3 text-left font-semibold">Team</th>
              {flow.linescore.periods.map((p) => (
                <th key={p} scope="col" className="px-2 text-right font-semibold">{/^\d+$/.test(p) ? `Q${p}` : p}</th>
              ))}
              <th scope="col" className="px-2 text-right font-semibold">Total</th>
            </tr>
          </thead>
          <tbody className="text-slate-200">
            {[
              [team, teamPts],
              [opponent, oppPts],
            ].map(([name, pts]) => (
              <tr key={name as string}>
                <th scope="row" className="pr-3 text-left font-medium">{name as string}</th>
                {(pts as number[]).map((v, i) => (
                  <td key={i} className="px-2 text-right">{v}</td>
                ))}
                <td className="px-2 text-right font-semibold">{sum(pts as number[])}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
