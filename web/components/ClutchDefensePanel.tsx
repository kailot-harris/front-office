'use client';

import React from 'react';
import { Shield } from 'lucide-react';
import {
  ClutchDwpaLens,
  ClutchProfile,
  ConfidenceLevel,
  computeClutchCiBounds,
} from '@/lib/clutchTypes';

export interface ClutchDefensePanelProps {
  profile: ClutchProfile;
  confidenceLevel: ConfidenceLevel;
  onConfidenceLevelChange: (level: ConfidenceLevel) => void;
  minDefGames: number;
}

const CONFIDENCE_LEVELS: readonly ConfidenceLevel[] = [90, 95, 99];

export function formatSignedPct(value: number | null | undefined, decimals = 2): string {
  if (value == null || !Number.isFinite(value)) return 'N/A';
  const fixed = value.toFixed(decimals);
  return value > 0 ? `+${fixed}%` : `${fixed}%`;
}

function LensCard({
  title,
  subtitle,
  lens,
  confidenceLevel,
  minDefGames,
  clutchGames,
}: {
  title: string;
  subtitle: string;
  lens: ClutchDwpaLens | undefined;
  confidenceLevel: ConfidenceLevel;
  minDefGames: number;
  clutchGames: number;
}) {
  const bounds = computeClutchCiBounds(lens, confidenceLevel);
  const scaleMax = 12; // +/- 12 pp display range for the CI bar
  const toPctPos = (v: number) => Math.max(0, Math.min(100, ((v + scaleMax) / (2 * scaleMax)) * 100));

  return (
    <div className="p-3.5 rounded-xl bg-zinc-950/70 border border-zinc-800/90 space-y-2">
      <div className="flex items-baseline justify-between gap-2">
        <div className="text-xs font-semibold text-zinc-200">{title}</div>
        {bounds ? (
          <div className={`text-sm font-bold font-mono ${bounds.est >= 0 ? 'text-emerald-400' : 'text-rose-400'}`}>
            {formatSignedPct(bounds.est)}
          </div>
        ) : (
          <div className="text-xs font-mono text-zinc-500">N/A</div>
        )}
      </div>
      <p className="text-[11px] text-zinc-400 leading-snug">{subtitle}</p>

      {bounds ? (
        <>
          <div className="relative h-2.5 rounded-full bg-zinc-900 border border-zinc-800 overflow-hidden">
            {/* Zero reference line */}
            <div className="absolute top-0 bottom-0 left-1/2 w-px bg-zinc-600 z-10" />
            {/* Confidence interval span */}
            <div
              className="absolute top-0.5 bottom-0.5 rounded-full bg-emerald-500/35 border border-emerald-400/50"
              style={{
                left: `${toPctPos(bounds.low)}%`,
                width: `${Math.max(2, toPctPos(bounds.high) - toPctPos(bounds.low))}%`,
              }}
            />
            {/* Point estimate dot */}
            <div
              className="absolute top-0 bottom-0 w-1.5 -ml-0.5 rounded-full bg-emerald-300 z-20"
              style={{ left: `${toPctPos(bounds.est)}%` }}
            />
          </div>
          <div className="flex items-center justify-between text-[11px] font-mono text-zinc-400">
            <span>&plusmn;{bounds.moe.toFixed(2)}% ({confidenceLevel}% CI)</span>
            <span>[{formatSignedPct(bounds.low)}, {formatSignedPct(bounds.high)}]</span>
          </div>
        </>
      ) : (
        <div className="text-[11px] text-zinc-500 pt-1">
          Requires {minDefGames} clutch games ({clutchGames} played)
        </div>
      )}
    </div>
  );
}

export const ClutchDefensePanel: React.FC<ClutchDefensePanelProps> = ({
  profile,
  confidenceLevel,
  onConfidenceLevelChange,
  minDefGames,
}) => {
  const clutchGames = profile.clutchGames ?? 0;

  return (
    <div
      data-testid="clutch-defense-panel"
      className="p-4 rounded-2xl bg-zinc-900/60 border border-zinc-800/90 space-y-3"
    >
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
        <div>
          <h3 className="text-sm font-semibold text-zinc-100 flex items-center gap-1.5">
            <Shield className="w-4 h-4 text-emerald-400" />
            Three-Lens Defensive WPA (c-dWPA)
          </h3>
          <p className="text-xs text-zinc-400 mt-0.5">
            {clutchGames} clutch games (floor: {minDefGames}) &middot; Empirical Bayes per-game &Delta;WP with clustered {confidenceLevel}% CI
          </p>
        </div>
        <div className="flex items-center gap-1.5" role="group" aria-label="Confidence level">
          <span className="text-[11px] text-zinc-400 mr-1">CI:</span>
          {CONFIDENCE_LEVELS.map((lvl) => (
            <button
              key={lvl}
              type="button"
              onClick={() => onConfidenceLevelChange(lvl)}
              aria-pressed={confidenceLevel === lvl}
              className={`px-2 py-1 text-xs font-semibold rounded-md transition-colors ${
                confidenceLevel === lvl
                  ? 'bg-emerald-800 text-white'
                  : 'bg-zinc-800/80 text-zinc-400 hover:text-zinc-200 hover:bg-zinc-800'
              }`}
            >
              {lvl}%
            </button>
          ))}
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
        <LensCard
          title="Hybrid (50/50)"
          subtitle="50% credited event + 50% 5-man on-court share"
          lens={profile.cDwpaHybrid}
          confidenceLevel={confidenceLevel}
          minDefGames={minDefGames}
          clutchGames={clutchGames}
        />
        <LensCard
          title="Event-Credited"
          subtitle="Steals, blocks, defensive rebounds & fouls"
          lens={profile.cDwpaEvent}
          confidenceLevel={confidenceLevel}
          minDefGames={minDefGames}
          clutchGames={clutchGames}
        />
        <LensCard
          title="On-Court (5-Man)"
          subtitle="1/5th team defensive ΔWP while on floor"
          lens={profile.cDwpaOnCourt}
          confidenceLevel={confidenceLevel}
          minDefGames={minDefGames}
          clutchGames={clutchGames}
        />
      </div>
    </div>
  );
};
