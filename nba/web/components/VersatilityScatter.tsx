'use client';

import React, { useRef } from 'react';
import { Download } from 'lucide-react';
import { DefensiveProfile, NOT_ENOUGH_DATA_TEXT, gatedDefenseValue } from '@/lib/defenseTypes';
import { exportSvgAsPng } from '@/lib/exportSvgAsPng';

interface VersatilityScatterProps {
  profiles: DefensiveProfile[];
  /** The player open in the player panel, or null. */
  selectedProfile: DefensiveProfile | null;
  onSelectProfile: (profile: DefensiveProfile) => void;
}

type Plottable = DefensiveProfile & { versatilityScore: number; rimDeterrenceIndex: number };
/**
 * Plotted only when both values are shown: the rim shift must pass the reliability rule
 * (ranked or early read). Hidden values are never plotted (front-office#336).
 */
const hasPoint = (p: DefensiveProfile): p is Plottable =>
  p.versatilityScore != null && gatedDefenseValue(p, 'rimDeterrenceIndex').status !== 'hidden';
const fmtShift = (v: number) => `${v > 0 ? '+' : ''}${v.toFixed(1)} pp`;

export const VersatilityScatter: React.FC<VersatilityScatterProps> = ({
  profiles,
  selectedProfile,
  onSelectProfile,
}) => {
  const width = 500;
  const height = 300;
  const padding = 40;

  // X-axis: Positional Versatility H_vers (45 to 100)
  // Y-axis: rim shot share shift, percentage points (on floor minus off floor),
  // -12 at the top to +12 at the bottom: a smaller opponent rim share sits higher.
  const xMin = 45;
  const xMax = 100;
  const yMin = 12;
  const yMax = -12;

  const scaleX = (val: number) => padding + ((val - xMin) / (xMax - xMin)) * (width - 2 * padding);
  const scaleY = (val: number) => padding + ((val - yMax) / (yMin - yMax)) * (height - 2 * padding);

  const containerRef = useRef<HTMLDivElement | null>(null);

  const handleExportPng = () => {
    if (containerRef.current) {
      exportSvgAsPng(containerRef.current, 'versatility-scatter');
    }
  };

  const plottedProfiles = profiles.filter(hasPoint);
  // Smallest honest state (front-office#336): while no player's rim shift passes the
  // reliability rule, the scatter has no y values to plot, so it says so instead.
  const yHidden = plottedProfiles.length === 0;

  return (
    <div ref={containerRef} className="flex flex-col p-4 bg-zinc-950/60 rounded-xl border border-zinc-800/80">
      <div className="flex items-center justify-between mb-2">
        <div>
          <h4 className="text-xs font-semibold text-zinc-300 uppercase tracking-wider">
            Versatility vs. rim shot share
          </h4>
          <p className="text-[11px] text-zinc-500">
            X: switch range (positions guarded) · Y: share of opponent shots at the rim while on the floor
            minus off the floor (percentage points)
          </p>
        </div>
        <div className="text-right flex items-center gap-2">
          <span className="text-[11px] sm:text-[10px] font-mono bg-zinc-900 border border-zinc-800 text-sky-400 px-2 py-0.5 rounded">
            N = {plottedProfiles.length} Defenders
          </span>
          {!yHidden && (
          <button
            type="button"
            onClick={handleExportPng}
            title="Export PNG"
            aria-label="Export chart as PNG"
            data-export-exclude
            className="p-1.5 rounded-lg border border-zinc-800 text-zinc-400 hover:text-white hover:border-zinc-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
          )}
        </div>
      </div>

      {yHidden ? (
        <div
          className="p-6 text-center text-sm text-zinc-400 border border-dashed border-zinc-800 rounded-lg"
          data-testid="versatility-scatter-hidden"
        >
          <p className="font-semibold text-zinc-300">{NOT_ENOUGH_DATA_TEXT}</p>
          <p className="mt-1 text-xs text-zinc-500">
            The rim shot share shift is not yet stable enough to show for any player, so there is nothing to plot on
            this axis. Players appear here once their number passes the reliability rule.
          </p>
        </div>
      ) : (
      <div className="relative w-full overflow-hidden flex justify-center">
        <svg
          viewBox={`0 0 ${width} ${height}`}
          className="w-full max-w-[500px] h-auto overflow-visible"
          role="img"
          aria-label={`Defensive versatility vs. rim deterrence scatter plot (${plottedProfiles.length} defenders, ${selectedProfile ? `selected: ${selectedProfile.playerName}, ${selectedProfile.team}` : 'none selected'})`}
        >
          {/* Guidelines: no shift (0 pp) and high switch range */}
          <line className="stroke-zinc-800"
            x1={padding}
            y1={scaleY(0)}
            x2={width - padding}
            y2={scaleY(0)}
            strokeWidth="1"
            strokeDasharray="3,3"
          />
          <line className="stroke-zinc-800"
            x1={scaleX(75)}
            y1={padding}
            x2={scaleX(75)}
            y2={height - padding}
            strokeWidth="1"
            strokeDasharray="3,3"
          />

          {/* Axis notes */}
          <text x={padding + 8} y={padding + 14} textAnchor="start" className="text-[11px] sm:text-[9px] fill-zinc-500 font-semibold uppercase">
            Smaller rim share while on the floor
          </text>
          <text x={padding + 8} y={height - padding - 8} textAnchor="start" className="text-[11px] sm:text-[9px] fill-zinc-500 font-semibold uppercase">
            Larger rim share while on the floor
          </text>

          {/* Points */}
          {plottedProfiles.map((p) => {
            const isSelected = p.playerId === selectedProfile?.playerId;
            const cx = scaleX(p.versatilityScore);
            const cy = scaleY(Math.max(yMax, Math.min(yMin, p.rimDeterrenceIndex)));
            const early = p.rimDeterrenceIndexStatus === 'early_read';
            const fillColor = p.position === 'G' ? '#38bdf8' : p.position === 'F' ? '#34d399' : '#fbbf24';

            return (
              <circle
                key={p.playerId}
                cx={cx}
                cy={cy}
                r={isSelected ? 6 : 3}
                fill={isSelected ? '#f43f5e' : early ? '#71717a' : fillColor}
                stroke={isSelected ? '#fff' : 'none'}
                strokeWidth={isSelected ? 2 : 0}
                opacity={isSelected ? 1.0 : 0.45}
                className="cursor-pointer transition-all hover:opacity-100"
                onClick={() => onSelectProfile(p)}
              >
                <title>{`${p.playerName} (${p.team}) - ${p.defensiveRole} (H_vers: ${p.versatilityScore}, rim share shift: ${fmtShift(p.rimDeterrenceIndex)}${early ? `, early read, ${p.rimDeterrenceIndexSample} opponent shots on the floor` : ''})`}</title>
              </circle>
            );
          })}

          {/* Selected Pin */}
          {selectedProfile && hasPoint(selectedProfile) && (
          <g transform={`translate(${scaleX(selectedProfile.versatilityScore)}, ${scaleY(Math.max(yMax, Math.min(yMin, selectedProfile.rimDeterrenceIndex)))})`}>
            <circle r="8" fill="none" stroke="#f43f5e" strokeWidth="1.5" className="animate-ping" opacity="0.6" />
            <text
              y="-12"
              textAnchor="middle"
              className="text-[11px] sm:text-[10px] font-bold fill-rose-400 select-none pointer-events-none drop-shadow-md"
            >
              {selectedProfile.playerName} ({fmtShift(selectedProfile.rimDeterrenceIndex)})
            </text>
          </g>
          )}
        </svg>
      </div>
      )}

      <div className="flex items-center justify-center gap-6 mt-2 pt-2 border-t border-zinc-900 text-[11px] text-zinc-400">
        <div className="flex items-center gap-1.5">
          <span className="w-2.5 h-2.5 rounded-full bg-sky-400 inline-block" /> Guard (G)
        </div>
        <div className="flex items-center gap-1.5">
          <span className="w-2.5 h-2.5 rounded-full bg-emerald-400 inline-block" /> Forward (F)
        </div>
        <div className="flex items-center gap-1.5">
          <span className="w-2.5 h-2.5 rounded-full bg-amber-400 inline-block" /> Center (C)
        </div>
        <div className="flex items-center gap-1.5">
          <span className="w-2.5 h-2.5 rounded-full bg-rose-500 inline-block" /> Selected
        </div>
      </div>
    </div>
  );
};
