'use client';

/**
 * "Game flow" tab body for the past-game modal (NBA_analytics#371). Loads
 * flow/<espn_game_id>.json only while the tab is open (useFlowArchive) and replays it.
 * A game with no archive file shows a plain message.
 */
import React, { useMemo } from 'react';
import { Info, Loader2 } from 'lucide-react';
import type { FlowArchive } from '@/lib/flow/archiveSchema';
import { flowPoints } from '@/lib/flow/replay';
import { nbaBurstEnds, nbaGameSec } from '@/lib/flow/nbaReplay';
import { formatClock, periodEndGameSec, periodLabel, periodStartGameSec } from '@/lib/live/liveClock';
import { REGULATION_PERIODS } from '@/lib/gameClock';
import { GameFlowReplay } from '@/components/flow/GameFlowReplay';
import { GameAwardsCard } from '@/components/flow/GameAwardsCard';
import { NbaFlowStats } from '@/components/flow/NbaFlowStats';
import { useFlowArchive } from '@/components/flow/useFlowArchive';

export const NO_REPLAY_MESSAGE = 'No replay archived for this game.';

export function NbaGameFlowReplay({ archive }: { archive: FlowArchive }) {
  const ends = useMemo(() => nbaBurstEnds(archive), [archive]);
  const points = useMemo(() => flowPoints(archive.plays, nbaGameSec), [archive]);
  const periodCount = Math.max(REGULATION_PERIODS, archive.periods);
  const periods = useMemo(
    () => Array.from({ length: periodCount }, (_, i) => ({ start: periodStartGameSec(i + 1), label: periodLabel(i + 1) })),
    [periodCount],
  );
  return (
    <GameFlowReplay
      archive={archive}
      ends={ends}
      points={points}
      totalX={periodEndGameSec(periodCount)}
      periods={periods}
      playLabel={(p) => `${periodLabel(p.period)} ${formatClock(p.clockSec)}`}
      renderStats={(index) => (
        <div className="space-y-3">
          <GameAwardsCard archive={archive} index={index} />
          <NbaFlowStats archive={archive} index={index} />
        </div>
      )}
    />
  );
}

export function GameFlowTab({ gameId }: { gameId: string }) {
  const state = useFlowArchive(gameId, true);
  if (state.status === 'ready') return <NbaGameFlowReplay archive={state.archive} />;
  if (state.status === 'missing') {
    return (
      <div className="py-12 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl" data-testid="flow-missing">
        <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
        <p className="text-sm font-semibold text-white">{NO_REPLAY_MESSAGE}</p>
      </div>
    );
  }
  if (state.status === 'error') {
    return (
      <div role="alert" className="py-12 px-4 text-center text-sm text-slate-200 bg-surface/50 border border-rose-500/30 rounded-xl">
        {`Replay could not be loaded: ${state.message}`}
      </div>
    );
  }
  return (
    <div role="status" className="py-16 flex flex-col items-center justify-center gap-3 text-slate-300">
      <Loader2 className="w-8 h-8 animate-spin text-accent-400" aria-hidden="true" />
      <p className="text-sm font-medium">Loading replay...</p>
    </div>
  );
}
