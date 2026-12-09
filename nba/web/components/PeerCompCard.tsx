'use client';

import React from 'react';
import { PeerComp } from '@/lib/playerDnaTypes';
import { Sparkles } from 'lucide-react';

interface PeerCompCardProps {
  twin: PeerComp;
  rank: number;
  /** Opens this peer in the player panel; omit to show the name as text. */
  onOpenPlayer?: (id: string) => void;
}

export const PeerCompCard: React.FC<PeerCompCardProps> = ({ twin, rank, onOpenPlayer }) => {
  const getBadgeColor = (pct: number) => {
    if (pct >= 90) return 'bg-emerald-950/80 text-emerald-400 border-emerald-800';
    if (pct >= 80) return 'bg-sky-950/80 text-sky-400 border-sky-800';
    if (pct >= 70) return 'bg-amber-950/80 text-amber-400 border-amber-800';
    return 'bg-zinc-900 text-zinc-400 border-zinc-800';
  };

  return (
    <div className="flex items-center justify-between gap-3 p-3.5 bg-zinc-900/60 rounded-xl border border-zinc-800/80 hover:border-zinc-700/80 transition-colors">
      <div className="flex items-center gap-3 min-w-0">
        <div className="flex-none flex items-center justify-center w-7 h-7 rounded-lg bg-zinc-800 text-zinc-300 font-bold text-xs">
          #{rank}
        </div>
        <div>
          <div className="flex items-center gap-2">
            {onOpenPlayer && twin.playerId ? (
              <button
                type="button"
                className="font-semibold text-sm text-zinc-100 text-left hover:underline underline-offset-2"
                data-player-open={twin.playerId}
                onClick={() => onOpenPlayer(twin.playerId)}
              >
                {twin.compName}
              </button>
            ) : (
              <span className="font-semibold text-sm text-zinc-100">{twin.compName}</span>
            )}
            <span className="text-[11px] sm:text-[10px] uppercase tracking-wider px-1.5 py-0.5 rounded bg-zinc-800 text-zinc-400 font-medium">
              {twin.position}
            </span>
          </div>
          <div className="text-xs text-zinc-400 flex items-center gap-1.5 mt-0.5">
            <Sparkles className="w-3 h-3 text-sky-400" />
            <span>{twin.archetype}</span>
          </div>
          <div className="text-[11px] text-zinc-500 mt-0.5">
            {twin.keySharedTrait}
          </div>
        </div>
      </div>

      <div className="flex flex-col items-end gap-1 flex-none">
        <div className={`px-2.5 py-1 rounded-md text-xs font-bold border ${getBadgeColor(twin.similarityPct)}`}>
          {twin.similarityPct.toFixed(1)}% Match
        </div>
        <div className="w-20 bg-zinc-800 rounded-full h-1.5 overflow-hidden">
          <div
            className="bg-sky-500 h-full rounded-full"
            style={{ width: `${Math.max(0, Math.min(100, twin.similarityPct))}%` }}
          />
        </div>
      </div>
    </div>
  );
};
