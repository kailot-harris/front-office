'use client';

/**
 * "Game flow" tab body for the past-game modal (NBA_analytics#371). Loads
 * flow/<espn_game_id>.json only while the tab is open (useFlowArchive) and replays it.
 * A game with no archive file shows a plain message.
 *
 * Sub-tabs: the replay, plus the live companion's Advanced, Key moments, Rotation and
 * Hot & cold views for the whole game, rebuilt from the same archive file
 * (lib/flow/nbaArchiveViews.ts).
 */
import React, { useMemo, useState } from 'react';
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
import { useSeasonLines } from '@/components/flow/useSeasonLines';
import { archiveViews } from '@/lib/flow/nbaArchiveViews';
import { AdvancedTab, HotColdTab, KeyMomentsView, RotationTab } from '@/components/live/GameDetail';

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

export const FLOW_SUB_TABS = [
  { id: 'replay', label: 'Replay' },
  { id: 'advanced', label: 'Advanced' },
  { id: 'moments', label: 'Key moments' },
  { id: 'rotation', label: 'Rotation' },
  { id: 'hotcold', label: 'Hot & cold' },
] as const;
export type FlowSubTab = (typeof FLOW_SUB_TABS)[number]['id'];

function SeasonHotCold({ archive, teams }: { archive: FlowArchive; teams: ReturnType<typeof archiveViews>['teams'] }) {
  const season = useSeasonLines(true);
  if (season.status === 'loading') return <div role="status" className="text-xs text-slate-400">Loading season lines...</div>;
  if (season.status === 'error') return <div role="alert" className="text-xs text-slate-300">Season lines could not be loaded.</div>;
  return <HotColdTab key={archive.gameId} teams={teams} season={season.lines} final />;
}

export function NbaArchiveDetail({ archive }: { archive: FlowArchive }) {
  const [tab, setTab] = useState<FlowSubTab>('replay');
  const views = useMemo(() => (tab === 'replay' ? null : archiveViews(archive)), [archive, tab]);
  const id = `flow-${archive.gameId}`;
  return (
    <div className="space-y-3">
      <div role="tablist" aria-label="Past game views" className="flex gap-1 overflow-x-auto border-b border-slate-800">
        {FLOW_SUB_TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            id={`${id}-tab-${t.id}`}
            aria-selected={tab === t.id}
            aria-controls={`${id}-panel`}
            onClick={() => setTab(t.id)}
            className={`px-3 py-1.5 text-xs font-mono -mb-px border-b-2 whitespace-nowrap ${tab === t.id ? 'border-orange-400 text-white' : 'border-transparent text-slate-400 hover:text-slate-200'}`}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`${id}-panel`} aria-labelledby={`${id}-tab-${tab}`}>
        {tab === 'replay' && <NbaGameFlowReplay archive={archive} />}
        {views && tab === 'advanced' && <AdvancedTab teams={views.teams} gameSec={views.endSec} />}
        {views && tab === 'moments' && (
          <KeyMomentsView km={views.moments} possessionAware={views.hasWp} homeAbbr={archive.home.abbr} awayAbbr={archive.away.abbr} final noWp={!views.hasWp} />
        )}
        {views && tab === 'rotation' && <RotationTab rotation={views.rotation} nowSec={views.endSec} period={views.lastPeriod} final />}
        {views && tab === 'hotcold' && <SeasonHotCold archive={archive} teams={views.teams} />}
      </div>
    </div>
  );
}

export function GameFlowTab({ gameId }: { gameId: string }) {
  const state = useFlowArchive(gameId, true);
  if (state.status === 'ready') return <NbaArchiveDetail archive={state.archive} />;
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
