'use client';

/**
 * Game detail content for the shared detail panel (front-office#282, spec decisions 6
 * and 7). It replaces the old full-screen game modal: same header (teams, logos, scores, winner,
 * date and slate, model projection with its basis chip), the same loading, error and
 * retry states, and the same tabs (box score, Four Factors, context splits, attribution
 * and SHAP, Game flow). The dialog chrome, focus trap, Esc and history handling now live
 * in the shared DetailPanel; this file renders the content only.
 *
 * The panel is 480px wide on desktop, so everything here is one column whatever the
 * viewport. Shared sections use sm:/md:/lg: grid classes sized for full-width pages;
 * PANEL_REFLOW_CSS folds them back to one column inside the panel only.
 */
import React, { useCallback, useEffect, useRef, useState } from 'react';
import { AlertCircle, Clock, Info, Loader2, RotateCcw } from 'lucide-react';
import type { GameExplainabilityPayload } from '@/lib/gameDetailTypes';
import type { MatchupGame, ProjectionBasis } from '@/lib/matchupTypes';
import { TeamLogo } from '@/components/TeamLogo';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import {
  AttributionSection,
  BoxScoreView,
  ContextSplitsSection,
  EfficiencySection,
  isFiniteNum,
  missingBoxMessageFor,
  useBoxScoreControls,
  type DetailSectionTab,
} from '@/components/gameDetail/GameDetailSections';
import { useGameDetailFetch } from '@/components/gameDetail/useGameDetailFetch';
import { GameFlowTab } from '@/components/flow/GameFlowTab';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { ModelReasonsBlock } from '@/components/fo-shared/ModelReasons';
import { nbaModelReasons } from '@/lib/modelReasons';

export const BASIS_LABEL: Record<ProjectionBasis, { short: string; tone: string }> = {
  logged_model_margin: {
    short: 'Logged model',
    tone: 'bg-accent-500/10 text-accent-400 border-accent-500/30',
  },
  margin_from_logged_win_prob: {
    short: 'Logged model',
    tone: 'bg-accent-500/10 text-accent-400 border-accent-500/30',
  },
  primary_ensemble: {
    short: 'Primary ensemble',
    tone: 'bg-emerald-500/10 text-emerald-300 border-emerald-500/30',
  },
  team_rating_differential: {
    short: 'Team ratings',
    tone: 'bg-sky-500/10 text-sky-300 border-sky-500/30',
  },
};

/** Multi-column breakpoint grids from the shared sections become one column in the panel. */
const ONE_COL = 'grid-template-columns:repeat(1,minmax(0,1fr))';
const PANEL_REFLOW_CSS = `
.fo-game-panel .sm\\:grid-cols-2,.fo-game-panel .sm\\:grid-cols-3,.fo-game-panel .sm\\:grid-cols-12,
.fo-game-panel .md\\:grid-cols-2,.fo-game-panel .lg\\:grid-cols-2,.fo-game-panel .lg\\:grid-cols-3,
.fo-game-panel .lg\\:grid-cols-4{${ONE_COL}}
.fo-game-panel .sm\\:col-span-2,.fo-game-panel .sm\\:col-span-5{grid-column:auto}
`;

/** "Away @ Home": the panel's title and accessible name. */
export function gamePanelTitle(matchup: MatchupGame): string {
  return `${matchup.away_team_name} @ ${matchup.home_team_name}`;
}

/**
 * True when the URL asks for the Game flow tab (?section=flow). Removes the param so it
 * applies only to the game the link opened.
 */
function consumeFlowSectionParam(): boolean {
  if (typeof window === 'undefined') return false;
  const url = new URL(window.location.href);
  if (url.searchParams.get('section') !== 'flow') return false;
  url.searchParams.delete('section');
  window.history.replaceState(window.history.state, '', url.toString());
  return true;
}

/**
 * True when the URL asks for the "Why the model said this" block (?section=why, the landing
 * page's example link, front-office#320). Removes the param, like consumeFlowSectionParam.
 */
function consumeWhySectionParam(): boolean {
  if (typeof window === 'undefined') return false;
  const url = new URL(window.location.href);
  if (url.searchParams.get('section') !== 'why') return false;
  url.searchParams.delete('section');
  window.history.replaceState(window.history.state, '', url.toString());
  return true;
}

const tabClass = (active: boolean) =>
  `px-3 py-2 text-xs font-bold uppercase tracking-wider border-b-2 transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-accent-400 ${
    active
      ? 'border-accent-400 text-accent-400 bg-accent-500/10 rounded-t-lg'
      : 'border-transparent text-slate-400 hover:text-slate-200 hover:border-slate-700'
  }`;

/** How long a deep-linked tab is held at the top while content below it loads. */
const HOLD_TAB_MS = 5000;

/**
 * Scrolls `tab` to the top of its scroll container, then re-applies that each time the
 * section it controls changes height (the replay arrives, then its chart draws), because the
 * first scroll is clamped by the short loading state. Stops at the first user input in the
 * panel or after HOLD_TAB_MS, whichever comes first, and calls `done` once. Returns cleanup.
 */
export function holdTabAtTop(tab: HTMLElement | null, root: HTMLElement | null, done: () => void): () => void {
  if (!tab) {
    done();
    return () => {};
  }
  const align = () => tab.scrollIntoView?.({ block: 'start', inline: 'nearest' });
  align();
  const scroller = tab.closest<HTMLElement>('.fo-detail-body') ?? root;
  const panel = root?.querySelector<HTMLElement>('#section-panel-game-flow') ?? null;
  if (!scroller || !panel || typeof ResizeObserver === 'undefined') {
    done();
    return () => {};
  }
  let stopped = false;
  const observer = new ResizeObserver(() => {
    if (!stopped) align();
  });
  const events = ['wheel', 'touchstart', 'pointerdown', 'keydown'] as const;
  const stop = () => {
    if (stopped) return;
    stopped = true;
    observer.disconnect();
    events.forEach((e) => scroller.removeEventListener(e, stop));
    window.clearTimeout(timer);
    done();
  };
  const timer = window.setTimeout(stop, HOLD_TAB_MS);
  events.forEach((e) => scroller.addEventListener(e, stop, { passive: true }));
  observer.observe(panel);
  return () => {
    stopped = true;
    observer.disconnect();
    events.forEach((e) => scroller.removeEventListener(e, stop));
    window.clearTimeout(timer);
  };
}

export interface GamePanelProps {
  matchup: MatchupGame;
  slateLabel?: string | null;
}

/**
 * Empirical box score, efficiency & Four Factors, play-style context splits, model
 * attribution and the Game flow replay for one MatchupGame. Content only.
 */
export const GamePanel: React.FC<GamePanelProps> = ({ matchup, slateLabel }) => {
  const [activeSection, setActiveSection] = useState<DetailSectionTab>('box_score');
  const boxControls = useBoxScoreControls('away');
  const resetBox = boxControls.reset;
  const rootRef = useRef<HTMLDivElement | null>(null);

  const gameId = matchup.game_id;
  const hasGameDetail = matchup.has_game_detail === true;
  // Attribution is never inline in the slate (issue #147). It is fetched on open from
  // games/<id>.json when the game has a detail file, else explainability/<id>.json.
  const hasExplainabilityFile = !hasGameDetail && matchup.has_explainability === true;
  const fetchKind: 'detail' | 'explainability' | null = hasGameDetail
    ? 'detail'
    : hasExplainabilityFile
      ? 'explainability'
      : null;
  // Attribution fetched from explainability/<game_id>.json is keyed by game so a
  // previous game's payload can never render under the next game's header.
  const { detail, generatedAt, source, explFile, loading, error, retry } = useGameDetailFetch(gameId, fetchKind);
  const [scrollToWhy, setScrollToWhy] = useState(false);
  const [scrollToFlow, setScrollToFlow] = useState(false);
  const flowTabRef = useRef<HTMLButtonElement | null>(null);
  useEffect(() => {
    setScrollToWhy(consumeWhySectionParam());
  }, [gameId]);
  const isPreliminaryBox = Boolean(source && source.endsWith('_preliminary'));

  // The retry button disappears while the file reloads; keep focus inside the panel.
  const handleRetry = useCallback(() => {
    const dialog = rootRef.current?.closest('[role="dialog"]');
    const close = dialog?.querySelector<HTMLElement>('[data-testid="detail-panel-close"]');
    (close ?? (dialog instanceof HTMLElement ? dialog : null))?.focus();
    retry();
  }, [retry]);

  // Reset per-game UI state when switching games. A deep link with ?section=flow (the
  // landing page's Replay link, the diagnostics residual bars) opens a completed game on
  // its Game flow tab; the param is read once and removed so a later game opens as usual.
  const matchupCompleted = matchup.is_completed === true;
  useEffect(() => {
    const wantsFlow = matchupCompleted && consumeFlowSectionParam();
    setScrollToFlow(wantsFlow);
    setActiveSection(wantsFlow ? 'game_flow' : hasExplainabilityFile ? 'attribution' : 'box_score');
    resetBox('away');
  }, [gameId, matchupCompleted, hasExplainabilityFile, resetBox]);

  // If a detail file arrives without box_score while explainability is present,
  // default cleanly into Attribution & SHAP instead of leaving an empty box view.
  useEffect(() => {
    if (hasGameDetail && !loading && !error && detail && !detail.box_score) {
      if (detail.explainability) {
        setActiveSection('attribution');
      }
    }
  }, [hasGameDetail, loading, error, detail]);

  const awayAbbr = detail?.away_team.teamAbbr ?? matchup.away_team;
  const homeAbbr = detail?.home_team.teamAbbr ?? matchup.home_team;
  const awayName = detail?.away_team.teamName ?? matchup.away_team_name;
  const homeName = detail?.home_team.teamName ?? matchup.home_team_name;
  const awayScore = detail?.away_team.score ?? matchup.away_score;
  const homeScore = detail?.home_team.score ?? matchup.home_score;
  const isCompleted = detail?.is_completed ?? matchup.is_completed;
  const gameDate = detail?.game_date ?? matchup.game_date;
  const weekday = detail?.weekday ?? matchup.weekday;
  const resolvedSlateLabel = detail?.slate_label ?? slateLabel ?? `Week ${matchup.slate}`;

  const awayIsWinner =
    detail?.away_team.is_winner ??
    (matchup.actual_winner !== null ? matchup.actual_winner === matchup.away_team : null);
  const homeIsWinner =
    detail?.home_team.is_winner ??
    (matchup.actual_winner !== null ? matchup.actual_winner === matchup.home_team : null);

  const winnerAbbr = awayIsWinner ? awayAbbr : homeIsWinner ? homeAbbr : matchup.actual_winner;

  const modelAheadTeam =
    matchup.predicted_winner ??
    (matchup.predicted_margin !== null
      ? matchup.predicted_margin >= 0
        ? matchup.home_team
        : matchup.away_team
      : null);

  const modelAheadProb =
    modelAheadTeam === matchup.home_team
      ? matchup.predicted_home_win_prob
      : modelAheadTeam === matchup.away_team
        ? matchup.predicted_away_win_prob
        : null;

  const basisInfo = matchup.projection_basis ? BASIS_LABEL[matchup.projection_basis] : null;
  const explainability: GameExplainabilityPayload | null =
    fetchKind === 'detail'
      ? (detail?.explainability ?? null)
      : fetchKind === 'explainability' && explFile?.gameId === gameId
        ? explFile.data
        : null;
  const hasExplainability = explainability !== null;
  const needsFetch = fetchKind !== null;
  // Loading until the fetched file is in hand (this also covers the first render,
  // before the fetch effect runs), so an opened game never shows a blank body.
  const fetchedReady =
    fetchKind === 'detail' ? detail !== null : fetchKind === 'explainability' ? hasExplainability : true;
  const isLoading = needsFetch && !error && (loading || !fetchedReady);
  const hasBoxScoreData = Boolean(hasGameDetail && !isLoading && !error && detail && detail.box_score);
  const showDetailTabs = Boolean(hasBoxScoreData || (!isLoading && !error && hasExplainability));
  // Every finished game gets the Game flow tab (NBA_analytics#371); its file is fetched
  // only when the tab is opened, and a game without one says so in the tab.
  const showFlowTab = Boolean(isCompleted && gameId && !isLoading);
  const showSectionTabs = showDetailTabs || showFlowTab;
  const flowOpen = showFlowTab && activeSection === 'game_flow';
  const hasEfficiencyFactors = Boolean(
    hasBoxScoreData && detail?.efficiency_factors && detail.efficiency_factors.length > 0,
  );
  const hasContextSplits = Boolean(
    hasBoxScoreData && detail?.context_splits && detail.context_splits.length > 0,
  );
  const missingBoxMessage = missingBoxMessageFor(isCompleted);
  const modelReasons = nbaModelReasons({
    gameId,
    generatedAt,
    homeTeam: matchup.home_team,
    awayTeam: matchup.away_team,
    explainability,
  });

  // ?section=why: once the file is in, open the block's drawer and bring it into view inside the panel.
  useEffect(() => {
    if (!scrollToWhy || isLoading) return;
    const why = rootRef.current?.querySelector<HTMLElement>('#why-the-model');
    const drawer = why?.querySelector<HTMLDetailsElement>(':scope > details');
    if (drawer) drawer.open = true;
    why?.scrollIntoView?.({ block: 'start' });
    setScrollToWhy(false);
  }, [scrollToWhy, isLoading]);

  // ?section=flow: the reasons block sits above the tab strip, so once the Game flow tab is
  // rendered, bring it to the top of the panel (its top is the strip's top) and, on a narrow
  // panel where the strip scrolls sideways, into view along the strip too. The replay below
  // the strip is still "Loading replay..." at that moment, so the body is too short to scroll
  // that far and the browser stops early. Keep re-aligning as the tab's section grows, until
  // the user takes over (wheel, touch, key or click in the panel) or the replay has settled.
  useEffect(() => {
    if (!scrollToFlow || !showFlowTab) return;
    return holdTabAtTop(flowTabRef.current, rootRef.current, () => setScrollToFlow(false));
  }, [scrollToFlow, showFlowTab]);

  const teamRow = (
    side: 'Away' | 'Home',
    abbr: string,
    name: string,
    score: number | null,
    isWinner: boolean | null,
  ) => (
    <div className="flex items-center gap-2.5 min-w-0" data-testid={`game-panel-${side.toLowerCase()}`}>
      <TeamLogo team={abbr} size="md" />
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-2">
          <span className="text-xs font-mono uppercase text-slate-400">{side}</span>
          {isWinner === true && (
            <span className="text-xs font-mono font-semibold px-1.5 py-0.5 rounded bg-emerald-500/15 text-emerald-400 border border-emerald-500/30">
              Winner
            </span>
          )}
        </div>
        <div
          className={`text-base font-bold truncate ${
            isWinner === true ? 'text-white' : isCompleted ? 'text-slate-300' : 'text-white'
          }`}
        >
          {name} <span className="text-xs font-mono text-slate-400">({abbr})</span>
        </div>
      </div>
      <div
        className={`text-2xl font-black font-mono tabular-nums ${
          score === null ? 'text-slate-500' : isWinner === true ? 'text-white' : 'text-slate-400'
        }`}
      >
        {score === null ? '–' : score}
      </div>
    </div>
  );

  return (
    <div ref={rootRef} className="fo-game-panel space-y-4" data-testid="game-panel">
      <style>{PANEL_REFLOW_CSS}</style>

      {/* Header: date, slate, status and basis chips */}
      <div className="flex flex-wrap items-center gap-2 text-xs font-mono">
        <span className="text-slate-300 font-semibold">
          {weekday} · {gameDate}
        </span>
        <span className="text-slate-500">·</span>
        <span className="text-slate-400">{resolvedSlateLabel}</span>
        {isCompleted ? (
          <span className="px-2 py-0.5 rounded-full bg-slate-800 text-slate-200 border border-slate-700 uppercase">
            Final
          </span>
        ) : (
          <span className="px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-400 border border-amber-500/20 inline-flex items-center gap-1 uppercase">
            <Clock className="w-3 h-3" aria-hidden="true" />
            <span>Scheduled</span>
          </span>
        )}
        {basisInfo && (
          <span
            data-testid="projection-basis-chip"
            className={`px-2 py-0.5 rounded-full border text-xs font-mono ${basisInfo.tone}`}
          >
            {basisInfo.short}
          </span>
        )}
        {isPreliminaryBox && (
          <span
            data-testid="preliminary-box-note"
            className="px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30 text-xs font-sans"
          >
            Preliminary box score, finalized after the next data update
          </span>
        )}
      </div>

      {/* ESPN's live score, or its final before the published data has it (front-office#351). */}
      {!matchupCompleted && (
        <LiveResultStrip
          testId="game-panel-live"
          games={[
            {
              game_id: matchup.game_id,
              game_date: matchup.game_date,
              home_team: matchup.home_team,
              away_team: matchup.away_team,
              predicted_winner: matchup.predicted_winner,
            },
          ]}
        />
      )}

      {/* Teams, scores and winner, stacked */}
      <div className="space-y-2.5 bg-surface/50 border border-slate-800 rounded-xl p-3">
        {teamRow('Away', awayAbbr, awayName, awayScore, awayIsWinner)}
        {teamRow('Home', homeAbbr, homeName, homeScore, homeIsWinner)}
      </div>

      {/* Model projection and result */}
      <div
        className="text-xs font-mono text-slate-400 flex flex-wrap items-center gap-1.5"
        data-testid="game-panel-projection"
      >
        {modelAheadTeam && isFiniteNum(matchup.predicted_margin) ? (
          <span>
            Model had <strong className="text-accent-400">{modelAheadTeam}</strong> ahead
            by {Math.abs(matchup.predicted_margin).toFixed(1)} pts
            {isFiniteNum(modelAheadProb) ? ` (${(modelAheadProb * 100).toFixed(1)}% win prob)` : ''}
          </span>
        ) : (
          <span>No pre-game projection recorded</span>
        )}
        {isCompleted && winnerAbbr && (
          <span>
            · <strong className="text-white">{winnerAbbr}</strong> won
          </span>
        )}
        {isCompleted && matchup.prediction_correct !== null && (
          <span
            className={`px-1.5 py-0.5 rounded border text-xs font-semibold ${
              matchup.prediction_correct
                ? 'bg-accent-500/10 text-accent-400 border-accent-500/30'
                : 'bg-amber-500/10 text-amber-400 border-amber-500/30'
            }`}
          >
            {matchup.prediction_correct ? 'Correct' : 'Upset'}
          </span>
        )}
      </div>

      {/* Why the model said this (front-office#320): the shared block: the main forecast's points first, then the explainer model's SHAP factors */}
      {!isLoading && <ModelReasonsBlock reasons={modelReasons} methodologyHref="/methodology" />}

      {/* Section tabs: one row that scrolls sideways */}
      {showSectionTabs && (
        <div
          role="tablist"
          aria-label="Game detail sections"
          className="flex items-center gap-1 border-b border-slate-800 overflow-x-auto"
        >
          {showDetailTabs && (
            <button
              type="button"
              role="tab"
              id="section-tab-box-score"
              aria-selected={activeSection === 'box_score'}
              aria-controls="section-panel-box-score"
              onClick={() => setActiveSection('box_score')}
              className={tabClass(activeSection === 'box_score')}
            >
              Box Score
            </button>
          )}
          {hasEfficiencyFactors && (
            <button
              type="button"
              role="tab"
              id="section-tab-four-factors"
              aria-selected={activeSection === 'four_factors'}
              aria-controls="section-panel-four-factors"
              onClick={() => setActiveSection('four_factors')}
              className={tabClass(activeSection === 'four_factors')}
            >
              Four Factors
            </button>
          )}
          {hasContextSplits && (
            <button
              type="button"
              role="tab"
              id="section-tab-context-splits"
              aria-selected={activeSection === 'context_splits'}
              aria-controls="section-panel-context-splits"
              onClick={() => setActiveSection('context_splits')}
              className={tabClass(activeSection === 'context_splits')}
            >
              Context Splits
            </button>
          )}
          {hasExplainability && (
            <button
              type="button"
              role="tab"
              id="section-tab-attribution"
              aria-selected={activeSection === 'attribution'}
              aria-controls="section-panel-attribution"
              onClick={() => setActiveSection('attribution')}
              className={tabClass(activeSection === 'attribution')}
            >
              Attribution &amp; SHAP
            </button>
          )}
          {showFlowTab && (
            <button
              type="button"
              role="tab"
              id="section-tab-game-flow"
              ref={flowTabRef}
              aria-selected={activeSection === 'game_flow'}
              aria-controls="section-panel-game-flow"
              onClick={() => setActiveSection('game_flow')}
              className={tabClass(activeSection === 'game_flow')}
            >
              Game flow
            </button>
          )}
        </div>
      )}

      {/* Missing-data state: no detail file and no attribution file, so no fetch is issued */}
      {!needsFetch && !flowOpen && (
        <div className="py-10 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl">
          <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
          <p className="text-sm font-semibold text-white">{missingBoxMessage}</p>
        </div>
      )}

      {/* Loading state */}
      {isLoading && (
        <div role="status" className="py-14 flex flex-col items-center justify-center gap-3 text-slate-300">
          <Loader2 className="w-8 h-8 animate-spin text-accent-400" aria-hidden="true" />
          <p className="text-sm font-medium">
            {fetchKind === 'detail'
              ? 'Loading empirical box score and efficiency factors...'
              : 'Loading attribution...'}
          </p>
        </div>
      )}

      {/* Fetch error / 404 retry state (game detail or attribution file) */}
      {needsFetch && !isLoading && error && !flowOpen && (
        <div
          role="alert"
          className="py-10 px-4 flex flex-col items-center justify-center text-center gap-4 bg-surface/50 border border-rose-500/30 rounded-xl"
        >
          <AlertCircle className="w-9 h-9 text-rose-400" aria-hidden="true" />
          <div className="space-y-1">
            <p className="text-sm font-semibold text-white">{error}</p>
            <p className="text-xs text-slate-400">
              {fetchKind === 'detail' ? 'Game detail file' : 'Attribution file'} could not be
              retrieved for {awayAbbr} @ {homeAbbr}.
            </p>
          </div>
          <button
            type="button"
            onClick={handleRetry}
            className="inline-flex items-center gap-2 px-4 py-2 rounded-lg bg-accent-600 hover:bg-accent-500 text-white text-xs font-semibold transition-colors focus:outline-none focus:ring-2 focus:ring-accent-400"
          >
            <RotateCcw className="w-3.5 h-3.5" aria-hidden="true" />
            <span>Retry</span>
          </button>
        </div>
      )}

      {/* Defensive fallback when detail file loaded without box_score or explainability */}
      {hasGameDetail && !isLoading && !error && detail && !detail.box_score && !hasExplainability && !flowOpen && (
        <div className="py-10 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl">
          <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
          <p className="text-sm font-semibold text-white">{missingBoxMessage}</p>
        </div>
      )}

      {/* Missing Box Score tab panel when explainability enables tabs without box score */}
      {!isLoading && !error && !hasBoxScoreData && hasExplainability && activeSection === 'box_score' && (
        <div
          id="section-panel-box-score"
          role="tabpanel"
          aria-labelledby="section-tab-box-score"
          className="py-10 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl"
        >
          <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
          <p className="text-sm font-semibold text-white">{missingBoxMessage}</p>
        </div>
      )}

      {/* Empirical Phase 1 detail */}
      {hasGameDetail && !isLoading && !error && detail && detail.box_score && (
        <>
          {/* Tab 1: Box Score + Top Performers (tables scroll sideways inside the panel) */}
          {activeSection === 'box_score' && (
            <section id="section-panel-box-score" aria-labelledby="section-tab-box-score" className="space-y-3.5">
              <BoxScoreView
                boxScore={detail.box_score}
                awayAbbr={awayAbbr}
                homeAbbr={homeAbbr}
                awayName={awayName}
                homeName={homeName}
                controls={boxControls}
              />
            </section>
          )}

          {/* Tab 2: Efficiency & Four Factors */}
          {activeSection === 'four_factors' && hasEfficiencyFactors && detail.efficiency_factors && (
            <section
              id="section-panel-four-factors"
              role="tabpanel"
              aria-labelledby="section-tab-four-factors"
              className="space-y-3"
            >
              <EfficiencySection
                items={detail.efficiency_factors}
                awayAbbr={awayAbbr}
                homeAbbr={homeAbbr}
                awayName={awayName}
                homeName={homeName}
              />
            </section>
          )}

          {/* Tab 3: Play-Style & Context Splits */}
          {activeSection === 'context_splits' && hasContextSplits && detail.context_splits && (
            <section
              id="section-panel-context-splits"
              role="tabpanel"
              aria-labelledby="section-tab-context-splits"
              className="space-y-3"
            >
              <ContextSplitsSection items={detail.context_splits} awayAbbr={awayAbbr} homeAbbr={homeAbbr} />
            </section>
          )}
        </>
      )}

      {/* Tier 2b explainability tab: Attribution & SHAP */}
      {!isLoading && !error && hasExplainability && explainability && activeSection === 'attribution' && (
        <AttributionSection
          key={gameId}
          explainability={explainability}
          awayAbbr={awayAbbr}
          homeAbbr={homeAbbr}
          isCompleted={isCompleted}
          hasBoxScoreData={hasBoxScoreData}
          missingBoxMessage={missingBoxMessage}
        />
      )}

      {/* Game flow replay (NBA_analytics#371), fetched only while this tab is open */}
      {flowOpen && (
        <section id="section-panel-game-flow" role="tabpanel" aria-labelledby="section-tab-game-flow">
          <GameFlowTab key={gameId} gameId={gameId} />
        </section>
      )}
    </div>
  );
};

export interface GameDetailPanelProps {
  /** null means closed. */
  matchup: MatchupGame | null;
  slateLabel?: string | null;
  /** Must remove ?game= (useDetailQuery().close). */
  onClose: () => void;
  returnFocusTo?: HTMLElement | null;
}

/** A game in the shared detail panel: DetailPanel chrome around GamePanel content. */
export const GameDetailPanel: React.FC<GameDetailPanelProps> = ({
  matchup,
  slateLabel,
  onClose,
  returnFocusTo,
}) => (
  <DetailPanel
    target={matchup ? { kind: 'game', id: matchup.game_id } : null}
    title={matchup ? gamePanelTitle(matchup) : ''}
    onClose={onClose}
    returnFocusTo={returnFocusTo}
  >
    {matchup && <GamePanel key={matchup.game_id} matchup={matchup} slateLabel={slateLabel} />}
  </DetailPanel>
);
