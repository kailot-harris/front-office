'use client';

/**
 * Game panel beside the rotation map (NBA_analytics#294, Part 2). Opens when one
 * game is chosen in the map's picker and fetches only that game's detail file.
 * Tabs (ARIA tabs pattern): Game flow (default), Box score, Efficiency, Context
 * and Model. Box score, Efficiency, Context and Model reuse the matchup modal's
 * section components and fetch hook. A missing file or failed fetch shows a
 * short message and Retry; the map is unaffected.
 */
import React, { useCallback, useEffect, useId, useMemo, useRef, useState } from 'react';
import type { RotationMapGame } from '@/lib/types';
import { GAME_PANEL_TABS, type GamePanelTab } from '@/lib/rotationGameUrl';
import {
  AttributionSection,
  BoxScoreView,
  ContextSplitsSection,
  EfficiencySection,
  missingBoxMessageFor,
  useBoxScoreControls,
} from '@/components/gameDetail/GameDetailSections';
import { useGameDetailFetch } from '@/components/gameDetail/useGameDetailFetch';
import { GameFlowChart } from '@/components/rotations/GameFlowChart';
import { loadFlowArchive, type FlowArchiveState } from '@/components/fo-shared/live/flow/useFlowArchive';
import { parseNbaArchive, type FlowArchive } from '@/lib/flow/nbaFlow';
import { archiveToGameFlow } from '@/lib/flow/archiveToGameFlow';
import { BASE_PATH } from '@/lib/basePath';

export const GAME_FLOW_UNAVAILABLE = "Game flow isn't available for this game.";

const TAB_LABEL: Record<GamePanelTab, string> = {
  flow: 'Game flow',
  box: 'Box score',
  efficiency: 'Efficiency',
  context: 'Context',
  model: 'Model',
};

const archiveCache = new Map<string, FlowArchive>();

/** Forget saved archives (tests; a page load starts empty anyway). */
export const clearFlowArchiveCache = () => archiveCache.clear();

/**
 * The saved flow archive (flow/<game_id>.json) for one game: fetched once per game and
 * kept for the session. A 404 is `missing` (no archive), a failed fetch is `error`
 * with a retry; neither is reported as "not available".
 */
function useFlowArchiveFor(gameId: string): { state: FlowArchiveState<FlowArchive>; retry: () => void } {
  const [attempt, setAttempt] = useState(0);
  const [loaded, setLoaded] = useState<{ key: string; value: FlowArchiveState<FlowArchive> } | null>(null);
  const key = `${gameId}:${attempt}`;
  useEffect(() => {
    if (archiveCache.has(gameId)) return;
    let cancelled = false;
    loadFlowArchive<FlowArchive>(BASE_PATH, gameId, fetch, parseNbaArchive).then((value) => {
      if (value.status === 'ready') archiveCache.set(gameId, value.archive);
      if (!cancelled) setLoaded({ key, value });
    });
    return () => {
      cancelled = true;
    };
  }, [gameId, key]);
  const cached = archiveCache.get(gameId);
  const state: FlowArchiveState<FlowArchive> = cached
    ? { status: 'ready', archive: cached }
    : loaded && loaded.key === key
      ? loaded.value
      : { status: 'loading' };
  const retry = useCallback(() => {
    setAttempt((n) => n + 1);
  }, []);
  return { state, retry };
}

export interface RotationGamePanelProps {
  /** Page team code, e.g. "CHI". */
  team: string;
  game: RotationMapGame;
  /** ISO-8601 timestamp when the rotation map was generated. */
  mapGeneratedAt?: string;
  tab: GamePanelTab;
  onTabChange: (tab: GamePanelTab) => void;
  /** Shared clock marker in seconds from tip-off. */
  markerSec: number | null;
  onMarkerChange: (sec: number | null) => void;
  onPlayerHover: (playerId: string | null) => void;
  /** Reports whether the game flow chart can be linked to the map. */
  onFlowAvailable: (available: boolean) => void;
}

const note = 'rounded-lg border border-slate-800 bg-surface/50 px-3 py-4 text-sm text-slate-300';

export function RotationGamePanel({
  team,
  game,
  mapGeneratedAt,
  tab,
  onTabChange,
  markerSec,
  onMarkerChange,
  onPlayerHover,
  onFlowAvailable,
}: RotationGamePanelProps) {
  const ids = useId();
  const prefix = `rgp${ids.replace(/[^a-zA-Z0-9]/g, '')}-`;
  const { detail, generatedAt: detailGeneratedAt, loading, error, retry } = useGameDetailFetch(game.game_id, 'detail', { reportMissing: false });
  const boxControls = useBoxScoreControls(game.is_home ? 'home' : 'away');
  const tabRefs = useRef<Record<string, HTMLButtonElement | null>>({});

  const { state: archiveState, retry: retryArchive } = useFlowArchiveFor(game.game_id);
  const archiveFlow = useMemo(() => (archiveState.status === 'ready' ? archiveToGameFlow(archiveState.archive) : null), [archiveState]);
  // The saved archive is the source; the detail file's game_flow is the fallback when there is none.
  const flow = archiveFlow ?? (archiveState.status === 'ready' ? null : detail?.game_flow ?? null);
  const flowAvailable = Boolean(flow);
  useEffect(() => {
    onFlowAvailable(flowAvailable);
  }, [flowAvailable, onFlowAvailable]);

  const onTabKey = (e: React.KeyboardEvent<HTMLButtonElement>) => {
    const i = GAME_PANEL_TABS.indexOf(tab);
    let next: number | null = null;
    if (e.key === 'ArrowRight') next = (i + 1) % GAME_PANEL_TABS.length;
    else if (e.key === 'ArrowLeft') next = (i - 1 + GAME_PANEL_TABS.length) % GAME_PANEL_TABS.length;
    else if (e.key === 'Home') next = 0;
    else if (e.key === 'End') next = GAME_PANEL_TABS.length - 1;
    if (next === null) return;
    e.preventDefault();
    const t = GAME_PANEL_TABS[next];
    onTabChange(t);
    tabRefs.current[t]?.focus();
  };

  const opponent = game.opponent;
  const flowTab = tab === 'flow';
  const isLoading = !flowTab && !error && (loading || detail === null);
  const away = detail?.away_team;
  const home = detail?.home_team;
  const awayAbbr = away?.teamAbbr ?? (game.is_home ? opponent : team);
  const homeAbbr = home?.teamAbbr ?? (game.is_home ? team : opponent);
  const awayName = away?.teamName ?? awayAbbr;
  const homeName = home?.teamName ?? homeAbbr;
  const teamScore = game.is_home ? home?.score : away?.score;
  const oppScore = game.is_home ? away?.score : home?.score;
  const isCompleted = detail?.is_completed ?? true;
  const missingBoxMessage = missingBoxMessageFor(isCompleted);
  const resolvedDetailGeneratedAt =
    detailGeneratedAt ??
    (detail && 'generated_at' in detail && typeof (detail as { generated_at?: unknown }).generated_at === 'string'
      ? (detail as { generated_at: string }).generated_at
      : null);
  const detailTs = resolvedDetailGeneratedAt ? Date.parse(resolvedDetailGeneratedAt) : NaN;
  const mapTs = mapGeneratedAt ? Date.parse(mapGeneratedAt) : NaN;
  const showMapTrailNote = Number.isFinite(detailTs) && Number.isFinite(mapTs) && detailTs > mapTs;

  const renderFlow = () => {
    if (flow) {
      return (
          <GameFlowChart
            flow={flow}
            team={team}
            opponent={opponent}
            isHome={game.is_home}
            markerSec={markerSec}
            onMarkerChange={onMarkerChange}
          />
      );
    }
    const errorBox = (msg: string, onRetry: () => void) => (
      <div role="alert" className="space-y-2 rounded-lg border border-rose-500/30 bg-surface/50 px-3 py-4 text-sm" data-testid="rotation-game-panel-error">
        <p className="text-slate-200">{msg}</p>
        <button
          type="button"
          onClick={onRetry}
          className="rounded-md bg-accent-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-accent-500 focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent"
        >
          Retry
        </button>
      </div>
    );
    if (archiveState.status === 'loading' || archiveState.status === 'idle') {
      return (
        <p role="status" className="text-sm text-slate-400">
          Loading game flow.
        </p>
      );
    }
    // No archive (or it failed): the detail file may still carry a flow; its own load decides what is honest to say.
    if (error) return errorBox(`Couldn't load this game's detail (${error.replace(/\.$/, '')}). The rotation map still works.`, retry);
    if (detail === null) {
      return (
        <p role="status" className="text-sm text-slate-400">
          Loading game flow.
        </p>
      );
    }
    if (archiveState.status === 'error') {
      return errorBox(`Couldn't load this game's flow (${archiveState.message.replace(/\.$/, '')}). The rotation map still works.`, retryArchive);
    }
    return (
      <p className={note} data-testid="game-flow-unavailable">
        {GAME_FLOW_UNAVAILABLE}
      </p>
    );
  };

  const renderBody = () => {
    if (!detail) return null;
    switch (tab) {
      case 'box':
        return detail.box_score ? (
          <div className="space-y-3.5">
            <BoxScoreView
              boxScore={detail.box_score}
              awayAbbr={awayAbbr}
              homeAbbr={homeAbbr}
              awayName={awayName}
              homeName={homeName}
              controls={boxControls}
              teamOrder={game.is_home ? ['home', 'away'] : ['away', 'home']}
              idPrefix={prefix}
              onPlayerHover={onPlayerHover}
            />
          </div>
        ) : (
          <p className={note}>{missingBoxMessage}</p>
        );
      case 'efficiency':
        return detail.efficiency_factors && detail.efficiency_factors.length > 0 ? (
          <EfficiencySection
            items={detail.efficiency_factors}
            awayAbbr={awayAbbr}
            homeAbbr={homeAbbr}
            awayName={awayName}
            homeName={homeName}
          />
        ) : (
          <p className={note}>Efficiency figures aren&apos;t available for this game.</p>
        );
      case 'context':
        return detail.context_splits && detail.context_splits.length > 0 ? (
          <ContextSplitsSection items={detail.context_splits} awayAbbr={awayAbbr} homeAbbr={homeAbbr} />
        ) : (
          <p className={note}>Context splits aren&apos;t available for this game.</p>
        );
      case 'model':
        return detail.explainability ? (
          <AttributionSection
            explainability={detail.explainability}
            awayAbbr={awayAbbr}
            homeAbbr={homeAbbr}
            isCompleted={isCompleted}
            hasBoxScoreData={Boolean(detail.box_score)}
            missingBoxMessage={missingBoxMessage}
            asTabPanel={false}
          />
        ) : (
          <p className={note}>No model attribution is recorded for this game.</p>
        );
    }
  };

  return (
    <section
      aria-label={`Game panel: ${team} ${game.is_home ? 'vs' : 'at'} ${opponent}, ${game.game_date}`}
      className="min-w-0 space-y-3 rounded-lg border border-slate-800 bg-surface-raised/80 p-3"
      data-testid="rotation-game-panel"
    >
      <header className="flex flex-wrap items-baseline justify-between gap-2">
        <h3 className="text-sm font-semibold text-slate-100">
          {`${game.game_date} ${game.is_home ? 'vs' : 'at'} ${opponent}`}
        </h3>
        {teamScore != null && oppScore != null && (
          <p className="text-sm tabular-nums text-slate-200" data-testid="rotation-game-panel-score">
            {`Final: ${team} ${teamScore}, ${opponent} ${oppScore}`}
          </p>
        )}
      </header>

      {showMapTrailNote && (
        <p className="text-xs text-slate-400" data-testid="rotation-map-trail-note">
          The rotation map updates in the 09:00 run.
        </p>
      )}

      <div role="tablist" aria-label="Game panel sections" className="flex flex-wrap gap-1 border-b border-slate-800">
        {GAME_PANEL_TABS.map((t) => (
          <button
            key={t}
            ref={(el) => {
              tabRefs.current[t] = el;
            }}
            type="button"
            role="tab"
            id={`${prefix}tab-${t}`}
            aria-selected={tab === t}
            aria-controls={`${prefix}panel`}
            tabIndex={tab === t ? 0 : -1}
            onClick={() => onTabChange(t)}
            onKeyDown={onTabKey}
            className={`-mb-px border-b-2 px-2.5 py-1.5 text-xs font-semibold focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent ${
              tab === t ? 'border-accent-400 text-accent-400 underline underline-offset-4' : 'border-transparent text-slate-400 hover:text-slate-200'
            }`}
          >
            {TAB_LABEL[t]}
          </button>
        ))}
      </div>

      <div id={`${prefix}panel`} role="tabpanel" aria-labelledby={`${prefix}tab-${tab}`} tabIndex={0} className="min-w-0 space-y-3">
        {isLoading && (
          <p role="status" className="text-sm text-slate-400">
            Loading game detail.
          </p>
        )}
        {flowTab && renderFlow()}
        {!flowTab && error && (
          <div role="alert" className="space-y-2 rounded-lg border border-rose-500/30 bg-surface/50 px-3 py-4 text-sm" data-testid="rotation-game-panel-error">
            <p className="text-slate-200">{`Couldn't load this game's detail (${error.replace(/\.$/, '')}). The rotation map still works.`}</p>
            <button
              type="button"
              onClick={retry}
              className="rounded-md bg-accent-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-accent-500 focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent"
            >
              Retry
            </button>
          </div>
        )}
        {!flowTab && !isLoading && !error && renderBody()}
      </div>
    </section>
  );
}
