'use client';

/**
 * Play style skill radar, moved unchanged out of PlayerDnaClient.tsx (front-office#285) so the
 * player panel's play style section and the play style page's compare view draw the same chart.
 */
import React from 'react';
import type { PlayerDnaProfile } from '@/lib/types';

/**
 * SVG Radar Chart Component
 * Renders multi-dimensional skill polygons for 1 or 2 players simultaneously.
 */
export interface RadarChartProps {
  playerA: PlayerDnaProfile;
  playerB?: PlayerDnaProfile | null;
  size?: number;
}

export const RadarChart: React.FC<RadarChartProps> = ({ playerA, playerB, size = 320 }) => {
  const center = size / 2;
  const radius = size * 0.3;
  // Axis labels sit outside the ring. Widen the drawing box so the longest label
  // ("Touchdown efficiency", 20 chars) stays inside the SVG instead of spilling
  // past the card and off a phone screen.
  const padX = 80;
  const axes = playerA.radarAxes;
  const numAxes = axes.length;

  // Calculate coordinates on the radar grid
  const getCoords = (rawVal: number | null, index: number, total: number, rMax: number) => {
    const angle = -Math.PI / 2 + (index * 2 * Math.PI) / total;
    // A null dimension has no measurement; it is drawn at the centre and labelled n/a
    const val = rawVal ?? 0;
    const r = (Math.max(0, Math.min(100, val)) / 100) * rMax;
    return {
      x: center + r * Math.cos(angle),
      y: center + r * Math.sin(angle),
    };
  };

  // Label coordinates slightly outside the outer ring
  const getLabelCoords = (index: number, total: number) => {
    const angle = -Math.PI / 2 + (index * 2 * Math.PI) / total;
    const r = radius + 16;
    return {
      x: center + r * Math.cos(angle),
      y: center + r * Math.sin(angle),
      cos: Math.cos(angle),
    };
  };

  // Polygon points string for player A
  const pointsA = axes
    .map((axis, i) => {
      const { x, y } = getCoords(axis.value, i, numAxes, radius);
      return `${x},${y}`;
    })
    .join(' ');

  // Polygon points string for player B (if comparing)
  const pointsB = playerB
    ? axes
        .map((axisA, i) => {
          // Match by axis key if possible, else index
          const matchAxis = playerB.radarAxes.find((ax) => ax.axis === axisA.axis);
          const val = matchAxis ? matchAxis.value : playerB.radarAxes[i]?.value ?? null;
          const { x, y } = getCoords(val, i, numAxes, radius);
          return `${x},${y}`;
        })
        .join(' ')
    : '';

  const radarLabel = playerB
    ? `Play style skill radar chart comparing ${playerA.playerName} (${playerA.position}, ${playerA.team}) and ${playerB.playerName} (${playerB.position}, ${playerB.team}) across ${numAxes} empirical skill dimensions`
    : `Play style skill radar chart for ${playerA.playerName} (${playerA.position}, ${playerA.team}) across ${numAxes} empirical skill dimensions`;

  return (
    <div className="relative flex flex-col items-center justify-center p-4 bg-slate-950/80 rounded-2xl border border-slate-800/80 shadow-inner">
      <svg
        width={size + 2 * padX}
        height={size}
        role="img"
        aria-label={radarLabel}
        className="select-none max-w-full h-auto"
        viewBox={`${-padX} 0 ${size + 2 * padX} ${size}`}
      >
        {/* Concentric grid polygons (25%, 50%, 75%, 100%) */}
        {[0.25, 0.5, 0.75, 1.0].map((level) => {
          const ringPoints = Array.from({ length: numAxes })
            .map((_, i) => {
              const { x, y } = getCoords(level * 100, i, numAxes, radius);
              return `${x},${y}`;
            })
            .join(' ');
          return (
            <polygon
              key={level}
              points={ringPoints}
              fill="none"
              stroke="#1e293b"
              strokeWidth={level === 1.0 ? '1.5' : '1'}
              strokeDasharray={level === 1.0 ? 'none' : '3,3'}
            />
          );
        })}

        {/* Radial Axis Spokes */}
        {axes.map((_, i) => {
          const { x, y } = getCoords(100, i, numAxes, radius);
          return (
            <line
              key={i}
              x1={center}
              y1={center}
              x2={x}
              y2={y}
              stroke="#334155"
              strokeWidth="1"
              strokeDasharray="2,2"
            />
          );
        })}

        {/* Player B Comparison Polygon (Cyan) */}
        {playerB && (
          <g className="transition-all duration-300">
            <polygon
              points={pointsB}
              fill="rgba(6, 182, 212, 0.22)"
              stroke="#06b6d4"
              strokeWidth="2.5"
              className="drop-shadow-[0_0_8px_rgba(6,182,212,0.4)]"
            />
            {axes.map((axisA, i) => {
              const matchAxis = playerB.radarAxes.find((ax) => ax.axis === axisA.axis);
              const val = matchAxis ? matchAxis.value : playerB.radarAxes[i]?.value ?? null;
              const { x, y } = getCoords(val, i, numAxes, radius);
              if (val === null) return null;
              return (
                <circle
                  key={`b-${i}`}
                  cx={x}
                  cy={y}
                  r="4"
                  fill="#06b6d4"
                  stroke="#083344"
                  strokeWidth="1.5"
                />
              );
            })}
          </g>
        )}

        {/* Player A Primary Polygon (Emerald) */}
        <polygon
          points={pointsA}
          fill="rgba(16, 185, 129, 0.28)"
          stroke="#10b981"
          strokeWidth="2.5"
          className="drop-shadow-[0_0_12px_rgba(16,185,129,0.4)]"
        />
        {axes.map((axis, i) => {
          const { x, y } = getCoords(axis.value, i, numAxes, radius);
          if (axis.value === null) return null;
          return (
            <circle
              key={`a-${i}`}
              cx={x}
              cy={y}
              r="4.5"
              fill="#10b981"
              stroke="#064e3b"
              strokeWidth="2"
            />
          );
        })}

        {/* Axis Labels */}
        {axes.map((axis, i) => {
          const { x, y, cos } = getLabelCoords(i, numAxes);
          const anchor = cos > 0.25 ? 'start' : cos < -0.25 ? 'end' : 'middle';
          return (
            <text
              key={`label-${i}`}
              x={x}
              y={y - 2}
              textAnchor={anchor}
              className="text-[10.5px] font-mono font-medium fill-slate-300 pointer-events-none"
            >
              {axis.label}
              <tspan x={x} dy="12" className="fill-slate-400">
                {axis.value === null ? 'n/a' : axis.value.toFixed(0)}
              </tspan>
            </text>
          );
        })}
      </svg>

      {/* Legend */}
      <div className="flex items-center gap-5 mt-3 text-xs font-mono">
        <div className="flex items-center gap-1.5">
          <span className="w-3 h-3 rounded-full bg-emerald-500 shadow-[0_0_6px_#10b981]" />
          <span className="text-emerald-300 font-semibold">{playerA.playerName}</span>
        </div>
        {playerB && (
          <div className="flex items-center gap-1.5">
            <span className="w-3 h-3 rounded-full bg-cyan-400 shadow-[0_0_6px_#06b6d4]" />
            <span className="text-cyan-300 font-semibold">{playerB.playerName}</span>
          </div>
        )}
      </div>
    </div>
  );
};

export default RadarChart;
