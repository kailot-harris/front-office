'use client';

import React, { useRef } from 'react';
import { DefensiveProfile } from '@/lib/defenseTypes';
import { Download } from 'lucide-react';
import { exportSvgAsPng } from '@/lib/exportSvgAsPng';

interface VersatilityScatterProps {
  profiles: DefensiveProfile[];
  /** The open player (panel), or null when none is open. */
  selectedProfile: DefensiveProfile | null;
  onSelectProfile: (profile: DefensiveProfile) => void;
}

export const VersatilityScatter: React.FC<VersatilityScatterProps> = ({
  profiles,
  selectedProfile,
  onSelectProfile,
}) => {
  const width = 500;
  const height = 300;
  const padding = 40;

  // X-axis: Positional Versatility H_vers (40 to 100)
  // Y-axis: Rim DFG Delta (-16 to +4) -> Lower is better / more elite rim protection
  const xMin = 45;
  const xMax = 100;
  const yMin = 3;   // worst
  const yMax = -16; // best

  // Inverted Y so elite rim protection is at the top:
  const scaleX = (val: number) => padding + ((val - xMin) / (xMax - xMin)) * (width - 2 * padding);
  const scaleY = (val: number) => padding + ((val - yMax) / (yMin - yMax)) * (height - 2 * padding);

  const containerRef = useRef<HTMLDivElement | null>(null);

  const handleExportPng = () => {
    if (containerRef.current) {
      exportSvgAsPng(containerRef.current, 'versatility-scatter');
    }
  };

  return (
    <div ref={containerRef} className="flex flex-col p-4 bg-surface/60 rounded-xl border border-slate-800/80">
      <div className="flex items-center justify-between mb-2">
        <div>
          <h4 className="text-xs font-semibold text-slate-300 uppercase tracking-wider">
            Versatility vs. Rim Deterrence Residual
          </h4>
          <p className="text-[0.6875rem] text-slate-400">
            X: switch range (positions guarded) · Y: rim protection (opponent FG% change)
          </p>
        </div>
        <div className="flex items-center gap-2">
          <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono bg-surface-raised border border-slate-800 text-indigo-400 px-2 py-0.5 rounded">
            N = {profiles.length} Defenders
          </span>
          <button
            type="button"
            onClick={handleExportPng}
            title="Export PNG"
            aria-label="Export chart as PNG"
            data-export-exclude
            className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      <div className="relative w-full overflow-hidden flex justify-center">
        <svg
          viewBox={`0 0 ${width} ${height}`}
          className="w-full max-w-[500px] h-auto overflow-visible select-none"
          role="img"
          aria-label={`Defensive versatility vs rim deterrence scatter plot for ${profiles.length} ${profiles.length === 1 ? 'defender' : 'defenders'}, ${selectedProfile ? `highlighting ${selectedProfile.playerName} (${selectedProfile.team})` : 'none selected'}`}
        >
          {/* Quadrant Guidelines */}
          <line
            x1={padding}
            y1={scaleY(-5.0)}
            x2={width - padding}
            y2={scaleY(-5.0)}
            stroke="#334155"
            strokeDasharray="3 3"
          />
          <line
            x1={scaleX(75)}
            y1={padding}
            x2={scaleX(75)}
            y2={height - padding}
            stroke="#334155"
            strokeDasharray="3 3"
          />

          {/* Quadrant Labels */}
          <text
            x={width - padding - 8}
            y={padding + 16}
            textAnchor="end"
            className="fill-indigo-400 text-[0.6875rem] sm:text-[0.625rem] font-bold tracking-tight opacity-70"
          >
            Universal Disruptors (High Switch + Rim)
          </text>
          <text
            x={padding + 8}
            y={padding + 16}
            textAnchor="start"
            className="fill-emerald-400 text-[0.6875rem] sm:text-[0.625rem] font-bold tracking-tight opacity-70"
          >
            Traditional Anchors (Elite Paint Wall)
          </text>
          <text
            x={width - padding - 8}
            y={height - padding - 8}
            textAnchor="end"
            className="fill-amber-400 text-[0.6875rem] sm:text-[0.625rem] font-bold tracking-tight opacity-70"
          >
            Switchable Perimeter Guards
          </text>

          {/* Axis Lines */}
          <line x1={padding} y1={height - padding} x2={width - padding} y2={height - padding} stroke="#475569" />
          <line x1={padding} y1={padding} x2={padding} y2={height - padding} stroke="#475569" />

          {/* Dots */}
          {profiles.map((p) => {
            const cx = scaleX(p.versatilityScore);
            const cy = scaleY(p.rimDfgDelta);
            const isSelected = p.playerId === selectedProfile?.playerId;

            let dotColor = '#64748b';
            if (p.defensiveRole.includes('Anchor') || p.defensiveRole.includes('Fortress')) dotColor = 'rgb(var(--c-emerald-500))';
            else if (p.defensiveRole.includes('Eraser') || p.defensiveRole.includes('Switch')) dotColor = '#6366f1';
            else if (p.defensiveRole.includes('Stopper')) dotColor = '#f59e0b';

            return (
              <g
                key={p.playerId}
                className="cursor-pointer transition-all duration-150"
                onClick={() => onSelectProfile(p)}
              >
                {isSelected && (
                  <circle
                    cx={cx}
                    cy={cy}
                    r={12}
                    fill="none"
                    stroke="#818cf8"
                    strokeWidth={2}
                    className="animate-pulse"
                  />
                )}
                <circle
                  cx={cx}
                  cy={cy}
                  r={isSelected ? 6 : 4}
                  fill={isSelected ? '#ffffff' : dotColor}
                  style={isSelected ? undefined : { fill: dotColor }}
                  stroke={isSelected ? '#4f46e5' : '#0f172a'}
                  strokeWidth={1.5}
                  opacity={isSelected ? 1 : 0.85}
                />
              </g>
            );
          })}
        </svg>
      </div>

      <div className="flex items-center justify-between mt-2 pt-2 border-t border-slate-800/80 text-[0.6875rem] text-slate-400">
        {selectedProfile ? (
          <>
            <span>Selected: <strong className="text-white">{selectedProfile.playerName}</strong> ({selectedProfile.team})</span>
            <span className="font-mono text-indigo-400">H_vers: {selectedProfile.versatilityScore} | Rim Δ: {selectedProfile.rimDfgDelta}%</span>
          </>
        ) : (
          <span>Click a dot to open that defender&apos;s profile.</span>
        )}
      </div>
    </div>
  );
};
