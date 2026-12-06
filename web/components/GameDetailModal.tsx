'use client';

import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  AlertCircle,
  Clock,
  Info,
  Loader2,
  RotateCcw,
  X,
} from 'lucide-react';
import type { GameExplainabilityPayload } from '@/lib/gameDetailTypes';
import { MatchupGame, ProjectionBasis } from '@/lib/matchupTypes';
import { TeamLogo } from '@/components/TeamLogo';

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

export interface GameDetailModalProps {
  matchup: MatchupGame | null;
  slateLabel?: string | null;
  onClose: () => void;
  returnFocusTo?: HTMLElement | null;
}


const BASIS_LABEL: Record<ProjectionBasis, { short: string; tone: string }> = {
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

const FOCUSABLE_SELECTOR = [
  'a[href]',
  'button:not([disabled])',
  'input:not([disabled]):not([type="hidden"])',
  'select:not([disabled])',
  'textarea:not([disabled])',
  '[tabindex]:not([tabindex="-1"])',
].join(', ');

function getFocusableElements(container: HTMLElement): HTMLElement[] {
  const candidates = Array.from(container.querySelectorAll<HTMLElement>(FOCUSABLE_SELECTOR));
  return candidates.filter((el) => {
    if (el.hasAttribute('disabled')) return false;
    if (el.closest('[hidden], [inert]')) return false;
    const style = window.getComputedStyle(el);
    return style.display !== 'none' && style.visibility !== 'hidden';
  });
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
 * Accessible modal displaying empirical game box score, efficiency & Four
 * Factors, play-style context splits, and top performers per MatchupGame.
 */
export const GameDetailModal: React.FC<GameDetailModalProps> = ({
  matchup,
  slateLabel,
  onClose,
  returnFocusTo,
}) => {
  const [activeSection, setActiveSection] = useState<DetailSectionTab>('box_score');
  const boxControls = useBoxScoreControls('away');
  const resetBox = boxControls.reset;

  const dialogRef = useRef<HTMLDivElement | null>(null);
  const closeButtonRef = useRef<HTMLButtonElement | null>(null);
  const openerRef = useRef<HTMLElement | null>(null);
  const restoredFocusRef = useRef<boolean>(false);
  const prevOpenRef = useRef<boolean>(false);

  const isOpen = matchup !== null;
  const gameId = matchup?.game_id ?? null;
  const hasGameDetail = matchup?.has_game_detail === true;
  // Attribution is never inline in the slate (issue #147). It is fetched on open from
  // games/<id>.json when the game has a detail file, else explainability/<id>.json.
  const hasExplainabilityFile = !hasGameDetail && matchup?.has_explainability === true;
  const fetchKind: 'detail' | 'explainability' | null = hasGameDetail
    ? 'detail'
    : hasExplainabilityFile
      ? 'explainability'
      : null;
  // Attribution fetched from explainability/<game_id>.json is keyed by game so a
  // previous game's payload can never render under the next game's header.
  const { detail, source, explFile, loading, error, retry } = useGameDetailFetch(gameId, fetchKind);
  const isPreliminaryBox = Boolean(source && source.endsWith('_preliminary'));

  const restoreOpenerFocus = useCallback(() => {
    if (restoredFocusRef.current) return;
    const target = returnFocusTo ?? openerRef.current;
    if (target && target.isConnected) {
      target.focus();
    }
    restoredFocusRef.current = true;
    openerRef.current = null;
  }, [returnFocusTo]);

  const handleClose = useCallback(() => {
    restoreOpenerFocus();
    onClose();
  }, [restoreOpenerFocus, onClose]);

  const handleRetry = useCallback(() => {
    closeButtonRef.current?.focus();
    retry();
  }, [retry]);

  // Reset per-game UI state when switching games or closing. A deep link with
  // ?section=flow (the landing page's Replay link) opens a completed game on its
  // Game flow tab; the param is read once and removed so a later game opens as usual.
  const matchupCompleted = matchup?.is_completed === true;
  useEffect(() => {
    const wantsFlow = gameId !== null && matchupCompleted && consumeFlowSectionParam();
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

  // Capture opener focus when opening and move focus inside the dialog;
  // restore focus if closed externally via `matchup={null}`.
  useEffect(() => {
    const wasOpen = prevOpenRef.current;
    prevOpenRef.current = isOpen;

    if (isOpen && !wasOpen) {
      restoredFocusRef.current = false;
      const activeEl = document.activeElement;
      if (returnFocusTo) {
        openerRef.current = returnFocusTo;
      } else if (
        activeEl instanceof HTMLElement &&
        (!dialogRef.current || !dialogRef.current.contains(activeEl))
      ) {
        openerRef.current = activeEl;
      }

      if (dialogRef.current && !dialogRef.current.contains(document.activeElement)) {
        if (closeButtonRef.current) {
          closeButtonRef.current.focus();
        } else {
          dialogRef.current.focus();
        }
      }
    } else if (isOpen && dialogRef.current && !dialogRef.current.contains(document.activeElement)) {
      if (closeButtonRef.current) {
        closeButtonRef.current.focus();
      } else {
        dialogRef.current.focus();
      }
    } else if (!isOpen && wasOpen) {
      restoreOpenerFocus();
    }
  }, [isOpen, returnFocusTo, restoreOpenerFocus]);

  // Trap Tab / Shift+Tab inside the dialog and handle Escape to close.
  useEffect(() => {
    if (!isOpen) return;

    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        handleClose();
        return;
      }

      if (e.key === 'Tab') {
        const dialogEl = dialogRef.current;
        if (!dialogEl) return;

        const focusables = getFocusableElements(dialogEl);
        if (focusables.length === 0) {
          e.preventDefault();
          dialogEl.focus();
          return;
        }

        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        const active = document.activeElement instanceof HTMLElement ? document.activeElement : null;

        if (e.shiftKey) {
          if (!active || !dialogEl.contains(active) || active === first || active === dialogEl) {
            e.preventDefault();
            last.focus();
          }
        } else if (!active || !dialogEl.contains(active) || active === last) {
          e.preventDefault();
          first.focus();
        }
      }
    };

    document.addEventListener('keydown', handleKeyDown);
    return () => {
      document.removeEventListener('keydown', handleKeyDown);
    };
  }, [isOpen, handleClose]);

  if (!matchup) return null;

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
  // before the fetch effect runs), so an opened card never shows a blank body.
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
  return (
    <div
      data-testid="game-detail-backdrop"
      onClick={(e) => {
        if (e.target === e.currentTarget) handleClose();
      }}
      className="fixed inset-0 z-50 flex items-center justify-center p-2 sm:p-4 bg-surface/85 backdrop-blur-md"
    >
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="game-detail-modal-title"
        tabIndex={-1}
        className={`relative w-full max-w-4xl ${
          showSectionTabs
            ? 'sm:h-[78vh] sm:max-h-[640px] max-h-[88vh]'
            : 'max-h-[80vh]'
        } bg-surface-raised border border-slate-800 rounded-2xl shadow-2xl overflow-hidden flex flex-col focus:outline-none`}
      >
        {/* Modal Header */}
        <div
          className={`relative px-4 sm:px-5 pt-3.5 ${
            showSectionTabs ? 'pb-0' : 'pb-3.5'
          } bg-surface/70 border-b border-slate-800 space-y-2.5`}
        >
          <div className="flex flex-wrap items-center justify-between gap-2">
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
                  Preliminary box score, finalized overnight
                </span>
              )}
            </div>

            <button
              ref={closeButtonRef}
              type="button"
              onClick={handleClose}
              aria-label="Close game detail modal"
              className="p-1.5 text-slate-400 hover:text-white hover:bg-slate-800 rounded-xl transition-colors focus:outline-none focus:ring-2 focus:ring-accent-400"
            >
              <X className="w-5 h-5" aria-hidden="true" />
            </button>
          </div>

          <div className="flex flex-col md:flex-row md:items-center justify-between gap-3">
            <div className="flex-1 flex flex-wrap items-center justify-between gap-3">
              {/* Away Team */}
              <div className="flex items-center gap-2.5 min-w-0">
                <TeamLogo team={awayAbbr} size="md" />
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <span className="text-xs font-mono uppercase text-slate-400">Away</span>
                    {awayIsWinner === true && (
                      <span className="text-xs font-mono font-semibold px-1.5 py-0.5 rounded bg-emerald-500/15 text-emerald-400 border border-emerald-500/30">
                        Winner
                      </span>
                    )}
                  </div>
                  <div
                    className={`text-sm sm:text-base font-bold truncate ${
                      awayIsWinner === true
                        ? 'text-white'
                        : isCompleted
                          ? 'text-slate-300'
                          : 'text-white'
                    }`}
                  >
                    {awayName} <span className="text-xs font-mono text-slate-400">({awayAbbr})</span>
                  </div>
                </div>
                <div
                  className={`text-xl sm:text-2xl font-black font-mono tabular-nums ml-2 ${
                    awayScore === null
                      ? 'text-slate-500'
                      : awayIsWinner === true
                        ? 'text-white'
                        : 'text-slate-400'
                  }`}
                >
                  {awayScore === null ? '–' : awayScore}
                </div>
              </div>

              <div className="text-center px-2">
                <h2
                  id="game-detail-modal-title"
                  className="text-sm sm:text-base font-bold text-slate-200 tracking-tight"
                >
                  {awayName} @ {homeName}
                </h2>
                <div className="text-xs font-mono text-slate-400 mt-0.5 flex flex-wrap items-center justify-center gap-1.5">
                  {modelAheadTeam && isFiniteNum(matchup.predicted_margin) ? (
                    <span>
                      Model had <strong className="text-accent-400">{modelAheadTeam}</strong> ahead
                      by {Math.abs(matchup.predicted_margin).toFixed(1)} pts
                      {isFiniteNum(modelAheadProb)
                        ? ` (${(modelAheadProb * 100).toFixed(1)}% win prob)`
                        : ''}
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
              </div>

              {/* Home Team */}
              <div className="flex items-center gap-2.5 min-w-0">
                <div
                  className={`text-xl sm:text-2xl font-black font-mono tabular-nums mr-2 ${
                    homeScore === null
                      ? 'text-slate-500'
                      : homeIsWinner === true
                        ? 'text-white'
                        : 'text-slate-400'
                  }`}
                >
                  {homeScore === null ? '–' : homeScore}
                </div>
                <div className="min-w-0 text-left md:text-right">
                  <div className="flex items-center md:justify-end gap-2">
                    {homeIsWinner === true && (
                      <span className="text-xs font-mono font-semibold px-1.5 py-0.5 rounded bg-emerald-500/15 text-emerald-400 border border-emerald-500/30">
                        Winner
                      </span>
                    )}
                    <span className="text-xs font-mono uppercase text-slate-400">Home</span>
                  </div>
                  <div
                    className={`text-sm sm:text-base font-bold truncate ${
                      homeIsWinner === true
                        ? 'text-white'
                        : isCompleted
                          ? 'text-slate-300'
                          : 'text-white'
                    }`}
                  >
                    {homeName} <span className="text-xs font-mono text-slate-400">({homeAbbr})</span>
                  </div>
                </div>
                <TeamLogo team={homeAbbr} size="md" />
              </div>
            </div>
          </div>

          {/* Section Tabs Bar */}
          {showSectionTabs && (
            <div
              role="tablist"
              aria-label="Game detail sections"
              className="flex items-center gap-1 pt-1 -mb-px overflow-x-auto"
            >
              {showDetailTabs && (
              <button
                type="button"
                role="tab"
                id="section-tab-box-score"
                aria-selected={activeSection === 'box_score'}
                aria-controls="section-panel-box-score"
                onClick={() => setActiveSection('box_score')}
                className={`px-3.5 py-2 text-xs font-bold uppercase tracking-wider border-b-2 transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-accent-400 ${
                  activeSection === 'box_score'
                    ? 'border-accent-400 text-accent-400 bg-accent-500/10 rounded-t-lg'
                    : 'border-transparent text-slate-400 hover:text-slate-200 hover:border-slate-700'
                }`}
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
                  className={`px-3.5 py-2 text-xs font-bold uppercase tracking-wider border-b-2 transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-accent-400 ${
                    activeSection === 'four_factors'
                      ? 'border-accent-400 text-accent-400 bg-accent-500/10 rounded-t-lg'
                      : 'border-transparent text-slate-400 hover:text-slate-200 hover:border-slate-700'
                  }`}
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
                  className={`px-3.5 py-2 text-xs font-bold uppercase tracking-wider border-b-2 transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-accent-400 ${
                    activeSection === 'context_splits'
                      ? 'border-accent-400 text-accent-400 bg-accent-500/10 rounded-t-lg'
                      : 'border-transparent text-slate-400 hover:text-slate-200 hover:border-slate-700'
                  }`}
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
                  className={`px-3.5 py-2 text-xs font-bold uppercase tracking-wider border-b-2 transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-accent-400 ${
                    activeSection === 'attribution'
                      ? 'border-accent-400 text-accent-400 bg-accent-500/10 rounded-t-lg'
                      : 'border-transparent text-slate-400 hover:text-slate-200 hover:border-slate-700'
                  }`}
                >
                  Attribution &amp; SHAP
                </button>
              )}
              {showFlowTab && (
                <button
                  type="button"
                  role="tab"
                  id="section-tab-game-flow"
                  aria-selected={activeSection === 'game_flow'}
                  aria-controls="section-panel-game-flow"
                  onClick={() => setActiveSection('game_flow')}
                  className={`px-3.5 py-2 text-xs font-bold uppercase tracking-wider border-b-2 transition-colors whitespace-nowrap focus:outline-none focus:ring-2 focus:ring-accent-400 ${
                    activeSection === 'game_flow'
                      ? 'border-accent-400 text-accent-400 bg-accent-500/10 rounded-t-lg'
                      : 'border-transparent text-slate-400 hover:text-slate-200 hover:border-slate-700'
                  }`}
                >
                  Game flow
                </button>
              )}
            </div>
          )}
        </div>

        {/* Modal Body */}
        <div className="flex-1 overflow-y-auto p-4 sm:p-5 space-y-4">
          {/* Missing-data state: no detail file and no attribution file, so no fetch is issued */}
          {!needsFetch && !flowOpen && (
            <div className="py-12 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl">
              <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
              <p className="text-sm font-semibold text-white max-w-md">{missingBoxMessage}</p>
            </div>
          )}

          {/* Loading state */}
          {isLoading && (
            <div
              role="status"
              className="py-16 flex flex-col items-center justify-center gap-3 text-slate-300"
            >
              <Loader2 className="w-8 h-8 animate-spin text-accent-400" aria-hidden="true" />
              <p className="text-sm font-medium">
                {fetchKind === 'detail'
                  ? 'Loading empirical box score and efficiency factors...'
                  : 'Loading attribution...'}
              </p>
            </div>
          )}

          {/* Fetch Error / 404 Retry state (game detail or attribution file) */}
          {needsFetch && !isLoading && error && !flowOpen && (
            <div
              role="alert"
              className="py-12 px-4 flex flex-col items-center justify-center text-center gap-4 bg-surface/50 border border-rose-500/30 rounded-xl"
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
            <div className="py-12 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl">
              <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
              <p className="text-sm font-semibold text-white max-w-md">{missingBoxMessage}</p>
            </div>
          )}

          {/* Missing Box Score tab panel when explainability enables tabs without box score */}
          {!isLoading && !error && !hasBoxScoreData && hasExplainability && activeSection === 'box_score' && (
            <div
              id="section-panel-box-score"
              role="tabpanel"
              aria-labelledby="section-tab-box-score"
              className="py-12 px-4 flex flex-col items-center justify-center text-center gap-3 bg-surface/50 border border-slate-800 rounded-xl"
            >
              <Info className="w-9 h-9 text-accent-400" aria-hidden="true" />
              <p className="text-sm font-semibold text-white max-w-md">{missingBoxMessage}</p>
            </div>
          )}

          {/* Empirical Phase 1 Detail */}
          {hasGameDetail && !isLoading && !error && detail && detail.box_score && (
            <>
              {/* Tab 1: Box Score + Top Performers */}
              {activeSection === 'box_score' && (
                <section
                  id="section-panel-box-score"
                  aria-labelledby="section-tab-box-score"
                  className="space-y-3.5"
                >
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

          {/* Tier 2b Explainability Tab: Attribution & SHAP */}
          {!isLoading &&
            !error &&
            hasExplainability &&
            explainability &&
            activeSection === 'attribution' && (
              <AttributionSection
                key={gameId ?? 'none'}
                explainability={explainability}
                awayAbbr={awayAbbr}
                homeAbbr={homeAbbr}
                isCompleted={isCompleted}
                hasBoxScoreData={hasBoxScoreData}
                missingBoxMessage={missingBoxMessage}
              />
            )}

          {/* Game flow replay (NBA_analytics#371), fetched only while this tab is open */}
          {flowOpen && gameId && (
            <section
              id="section-panel-game-flow"
              role="tabpanel"
              aria-labelledby="section-tab-game-flow"
            >
              <GameFlowTab key={gameId} gameId={gameId} />
            </section>
          )}
        </div>
      </div>
    </div>
  );
};
