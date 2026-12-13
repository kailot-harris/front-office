'use client';

/**
 * NFL game detail content: header, tab list and tab bodies. No dialog, backdrop
 * or focus code: it renders inside the shared DetailPanel (GamePanel.tsx), which owns
 * the chrome, Esc, focus and the ?game= history. Fetches its own data
 * (useNflGameDetail) and owns the tab and box score state. The panel is 480px wide,
 * so the layout is one column; the tab row and wide tables scroll sideways.
 */
import React, { useEffect, useRef, useState } from 'react';
import { AlertCircle, Loader2 } from 'lucide-react';
import type { MatchupGame } from '@/lib/types';
import { AttributionTab } from './AttributionTab';
import { BoxScoreTab, useBoxScoreState } from './BoxScoreTab';
import { ComparisonTab } from './ComparisonTab';
import { FlowTab } from './FlowTab';
import { GameHeader } from './GameHeader';
import { OverviewTab } from './OverviewTab';
import { useNflGameDetail } from './useNflGameDetail';
import { consumeFlowSectionParam, type DetailTab } from './utils';
import { ModelReasonsBlock } from '@/components/fo-shared/ModelReasons';
import { nflModelReasons } from '@/lib/modelReasons';

/**
 * True when the URL asks for the "Why the model said this" block (?section=why, the landing
 * page's example link, front-office#320). Removes the param so it applies to this game only.
 */
function consumeWhySectionParam(): boolean {
  if (typeof window === 'undefined') return false;
  const url = new URL(window.location.href);
  if (url.searchParams.get('section') !== 'why') return false;
  url.searchParams.delete('section');
  window.history.replaceState(window.history.state, '', url.toString());
  return true;
}

/** How long a deep-linked tab is held at the top while content below it loads. */
const HOLD_TAB_MS = 5000;

/**
 * Scrolls `tab` to the top of its scroll container, then re-applies that each time `body` (the
 * tab bodies under the row) changes height, because the first scroll is clamped by the short
 * loading state. Stops at the first user input in the panel or after HOLD_TAB_MS, whichever
 * comes first, and calls `done` once. Returns cleanup.
 */
export function holdTabAtTop(tab: HTMLElement | null, body: HTMLElement | null, done: () => void): () => void {
  if (!tab) {
    done();
    return () => {};
  }
  const align = () => tab.scrollIntoView?.({ block: 'start', inline: 'nearest' });
  align();
  const scroller = tab.closest<HTMLElement>('.fo-detail-body');
  if (!scroller || !body || typeof ResizeObserver === 'undefined') {
    done();
    return () => {};
  }
  let stopped = false;
  const observer = new ResizeObserver(() => {
    if (!stopped) align();
  });
  const events = ['wheel', 'touchstart', 'pointerdown', 'keydown'] as const;
  const release = () => {
    stopped = true;
    observer.disconnect();
    events.forEach((e) => scroller.removeEventListener(e, stop));
    window.clearTimeout(timer);
  };
  const stop = () => {
    if (stopped) return;
    release();
    done();
  };
  const timer = window.setTimeout(stop, HOLD_TAB_MS);
  events.forEach((e) => scroller.addEventListener(e, stop, { passive: true }));
  observer.observe(body);
  return release;
}

export interface GameDetailContentProps {
  matchup: MatchupGame;
  /** nflverse game_id -> ESPN event id (nfl_team_crosswalk.json); the Game flow tab loads flow/<event id>.json. */
  eventIds?: Record<string, string>;
}

export const GameDetailContent: React.FC<GameDetailContentProps> = ({ matchup, eventIds }) => {
  const { detail, envelopeSource, generatedAt, loading, fetchError } = useNflGameDetail(matchup);
  const whyRef = useRef<HTMLDivElement | null>(null);
  const [scrollToWhy, setScrollToWhy] = useState(false);
  const flowTabRef = useRef<HTMLButtonElement | null>(null);
  const tabBodyRef = useRef<HTMLDivElement | null>(null);
  const [scrollToFlow, setScrollToFlow] = useState(false);
  const [activeTab, setActiveTab] = useState<DetailTab>(
    matchup && !matchup.is_completed ? 'attribution' : 'overview',
  );
  const boxState = useBoxScoreState();
  const resetBox = boxState.reset;
  const gameId = matchup.game_id;

  // Reset tab selection on game change. A deep link with ?section=flow (the landing
  // page's Replay link) opens a completed game on its Game flow tab. The param is
  // read once and removed so a later game opens on its usual tab.
  useEffect(() => {
    const wantsFlow = matchup?.is_completed === true && consumeFlowSectionParam();
    if (wantsFlow) setScrollToFlow(true);
    setActiveTab(
      matchup && !matchup.is_completed ? 'attribution' : wantsFlow ? 'flow' : 'overview',
    );
    resetBox();
  }, [gameId, matchup, resetBox]);

  useEffect(() => {
    setScrollToWhy(consumeWhySectionParam());
  }, [gameId]);

  // ?section=why: once the file is in, open the block's drawer and bring it into view inside the panel.
  useEffect(() => {
    if (!scrollToWhy || loading) return;
    const drawer = whyRef.current?.querySelector<HTMLDetailsElement>('#why-the-model > details');
    if (drawer) drawer.open = true;
    whyRef.current?.scrollIntoView?.({ block: 'start' });
    setScrollToWhy(false);
  }, [scrollToWhy, loading]);

  // ?section=flow: the reasons block sits above the tab row, so once the file is in and the
  // Game flow tab is selected, bring it to the top of the panel (its row's top) and, on the
  // narrow panel where the row scrolls sideways, into view along the row too. The replay below
  // the row is still "Loading replay..." at that moment, so the body is too short to scroll that
  // far and the browser stops early. Keep re-aligning as the tab bodies grow, until the user
  // takes over (wheel, touch, key or click in the panel) or the bounded window ends.
  useEffect(() => {
    if (!scrollToFlow || loading || activeTab !== 'flow') return;
    return holdTabAtTop(flowTabRef.current, tabBodyRef.current, () => setScrollToFlow(false));
  }, [scrollToFlow, loading, activeTab]);

  // Why the model said this (front-office#320): the shared block, from the points waterfall.
  const modelReasons = nflModelReasons({
    gameId,
    generatedAt,
    homeTeam: matchup.home_team,
    awayTeam: matchup.away_team,
    explainability: fetchError ? null : detail?.explainability,
  });

  // Derived state
  const isCompleted = matchup?.is_completed ?? detail?.is_completed ?? false;
  const isPreliminaryBox = Boolean(envelopeSource && envelopeSource.endsWith('_preliminary'));
  const hasBoxScore = (matchup?.has_box_score !== false) && (detail?.has_box_score !== false) && !fetchError;
  const flowEventId = matchup ? eventIds?.[matchup.game_id] ?? null : null;
  const weekLabel = detail?.week_label ?? (matchup?.week ? `Week ${matchup.week}` : 'Matchup');

  // Forecast data from detail or matchup
  const forecast = detail?.forecast ?? null;
  const hasProjection =
    (matchup?.has_projection && matchup?.projected_margin != null) ||
    (forecast?.projected_margin != null);

  const homePowerRating = forecast?.home_power_rating ?? matchup?.home_power_rating ?? null;
  const awayPowerRating = forecast?.away_power_rating ?? matchup?.away_power_rating ?? null;
  const projMargin = forecast?.projected_margin ?? matchup?.projected_margin ?? null;

  // Efficiency factors
  const efficiencyFactors = detail?.efficiency_factors ?? null;
  const teamStats = detail?.team_stats ?? null;
  const leaders = detail?.leaders ?? null;

  return (
    <>
      <GameHeader
        matchup={matchup}
        weekLabel={weekLabel}
        isCompleted={isCompleted}
        isPreliminaryBox={isPreliminaryBox}
        awayPowerRating={awayPowerRating}
        homePowerRating={homePowerRating}
        hasProjection={Boolean(hasProjection)}
        projMargin={projMargin}
      />

      {!loading && (
        <div ref={whyRef} className="mt-3" data-testid="game-panel-why">
          <ModelReasonsBlock reasons={modelReasons} methodologyHref="/methodology" />
        </div>
      )}

      {/* Tab Navigation */}
      <div className="mt-3 border-b border-slate-800 flex items-center gap-2 overflow-x-auto" data-testid="game-panel-tabs">
        <div role="tablist" aria-label="Game Detail Sections" className="flex gap-1 py-2">
          <button
            role="tab"
            id="tab-overview"
            aria-controls="panel-overview"
            aria-selected={activeTab === 'overview'}
            disabled={!isCompleted}
            aria-disabled={!isCompleted}
            onClick={() => isCompleted && setActiveTab('overview')}
            className={`px-3 py-1.5 rounded-lg text-xs font-medium transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-emerald-500/50 ${
              !isCompleted
                ? 'opacity-40 cursor-not-allowed text-slate-500'
                : activeTab === 'overview'
                ? 'bg-slate-800 text-white font-semibold border border-slate-700/70 shadow-sm'
                : 'text-slate-400 hover:text-slate-200 hover:bg-slate-800/40'
            }`}
          >
            Overview & Efficiency{' '}
            {!isCompleted && (
              <span className="text-[10px] ml-1 text-slate-500 font-mono">(Post-Game)</span>
            )}
          </button>
          <button
            role="tab"
            id="tab-comparison"
            aria-controls="panel-comparison"
            aria-selected={activeTab === 'comparison'}
            disabled={!isCompleted}
            aria-disabled={!isCompleted}
            onClick={() => isCompleted && setActiveTab('comparison')}
            className={`px-3 py-1.5 rounded-lg text-xs font-medium transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-emerald-500/50 ${
              !isCompleted
                ? 'opacity-40 cursor-not-allowed text-slate-500'
                : activeTab === 'comparison'
                ? 'bg-slate-800 text-white font-semibold border border-slate-700/70 shadow-sm'
                : 'text-slate-400 hover:text-slate-200 hover:bg-slate-800/40'
            }`}
          >
            Team Comparison{' '}
            {!isCompleted && (
              <span className="text-[10px] ml-1 text-slate-500 font-mono">(Post-Game)</span>
            )}
          </button>
          <button
            role="tab"
            id="tab-box-score"
            aria-controls="panel-box-score"
            aria-selected={activeTab === 'box_score'}
            disabled={!isCompleted}
            aria-disabled={!isCompleted}
            onClick={() => isCompleted && setActiveTab('box_score')}
            className={`px-3 py-1.5 rounded-lg text-xs font-medium transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-emerald-500/50 ${
              !isCompleted
                ? 'opacity-40 cursor-not-allowed text-slate-500'
                : activeTab === 'box_score'
                ? 'bg-slate-800 text-white font-semibold border border-slate-700/70 shadow-sm'
                : 'text-slate-400 hover:text-slate-200 hover:bg-slate-800/40'
            }`}
          >
            Player Box Score{' '}
            {!isCompleted && (
              <span className="text-[10px] ml-1 text-slate-500 font-mono">(Post-Game)</span>
            )}
          </button>
          <button
            role="tab"
            id="tab-flow"
            ref={flowTabRef}
            aria-controls="panel-flow"
            aria-selected={activeTab === 'flow'}
            disabled={!isCompleted}
            aria-disabled={!isCompleted}
            onClick={() => isCompleted && setActiveTab('flow')}
            className={`px-3 py-1.5 rounded-lg text-xs font-medium transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-emerald-500/50 ${
              !isCompleted
                ? 'opacity-40 cursor-not-allowed text-slate-500'
                : activeTab === 'flow'
                ? 'bg-slate-800 text-white font-semibold border border-slate-700/70 shadow-sm'
                : 'text-slate-400 hover:text-slate-200 hover:bg-slate-800/40'
            }`}
          >
            Game flow{' '}
            {!isCompleted && (
              <span className="text-[10px] ml-1 text-slate-500 font-mono">(Post-Game)</span>
            )}
          </button>
          <button
            role="tab"
            id="tab-attribution"
            aria-controls="panel-attribution"
            aria-selected={activeTab === 'attribution'}
            onClick={() => setActiveTab('attribution')}
            className={`px-3 py-1.5 rounded-lg text-xs font-medium transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-emerald-500/50 ${
              activeTab === 'attribution'
                ? 'bg-slate-800 text-white font-semibold border border-slate-700/70 shadow-sm'
                : 'text-slate-400 hover:text-slate-200 hover:bg-slate-800/40'
            }`}
          >
            Model Attribution
          </button>
        </div>
      </div>

      {/* Tab Content Panels */}
      <div ref={tabBodyRef} className="pt-4 space-y-6" aria-live="polite" aria-busy={loading}>
        {/* Game flow: its own archive file, independent of the game detail payload */}
        {activeTab === 'flow' && isCompleted && <FlowTab espnEventId={flowEventId} />}

        {activeTab !== 'flow' && loading && (
          <div className="py-12 flex flex-col items-center justify-center text-slate-400 gap-3">
            <Loader2 className="w-6 h-6 animate-spin text-emerald-400" />
            <span className="text-xs font-mono">Loading game details...</span>
          </div>
        )}

        {activeTab !== 'flow' && !loading && (!detail || fetchError) && (
          <div className="py-12 px-4 rounded-xl bg-slate-950/40 border border-slate-800 text-center space-y-3">
            <AlertCircle className="w-8 h-8 text-amber-400 mx-auto" />
            <div className="space-y-1">
              <p className="text-sm font-semibold text-slate-200">
                {isCompleted
                  ? 'Final. Box score is added on a later data refresh.'
                  : 'Game attribution is not yet available.'}
              </p>
              <p className="text-xs text-slate-400">
                {isCompleted
                  ? 'Data from nflreadr will populate automatically once finalized and ingested.'
                  : 'Attribution data will populate once weekly forecasts are logged.'}
              </p>
            </div>
          </div>
        )}

        {activeTab !== 'flow' && !loading && detail && !fetchError && (
          <>
            {/* Post-game fallback when viewing Tabs 1-3 without box score */}
            {activeTab !== 'attribution' && (!hasBoxScore || !detail.box_score) && (
              <div className="py-12 px-4 rounded-xl bg-slate-950/40 border border-slate-800 text-center space-y-3">
                <AlertCircle className="w-8 h-8 text-amber-400 mx-auto" />
                <div className="space-y-1">
                  <p className="text-sm font-semibold text-slate-200">
                    {isCompleted
                      ? 'Final. Box score is added on a later data refresh.'
                      : 'Box score is added on a later data refresh.'}
                  </p>
                  <p className="text-xs text-slate-400">
                    Data from nflreadr will populate automatically once finalized and ingested.
                  </p>
                </div>
              </div>
            )}
            {activeTab === 'overview' && hasBoxScore && (
              <OverviewTab matchup={matchup} leaders={leaders} efficiencyFactors={efficiencyFactors} />
            )}

            {activeTab === 'comparison' && hasBoxScore && <ComparisonTab matchup={matchup} teamStats={teamStats} />}

            {activeTab === 'box_score' && hasBoxScore && (
              <BoxScoreTab matchup={matchup} detail={detail} state={boxState} />
            )}

            {activeTab === 'attribution' && (
              <AttributionTab matchup={matchup} detail={detail} isCompleted={isCompleted} />
            )}
          </>
        )}
      </div>
    </>
  );
};
