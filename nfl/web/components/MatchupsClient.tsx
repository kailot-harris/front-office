'use client';

import React, { useState, useMemo, useCallback, useEffect } from 'react';
import { MatchupsDataset, MatchupGame } from '@/lib/types';
import { MatchupCard, formatMatchupInspectLabel } from '@/components/MatchupCard';
import { GameDetailPanel } from '@/components/gameDetail/GamePanel';
import { PlayoffGamePanel } from '@/components/gameDetail/PlayoffGamePanel';
import { PostseasonGameCard } from '@/components/postseason/PostseasonGameCard';
import { useLiveScoreboard } from '@/components/live/useLiveFeed';
import { currentRound, isNeutralSite } from '@/lib/live/playoffGames';
import { liveTrackedIds } from '@/lib/postseason/view';
import type { PostseasonDataset } from '@/lib/postseason/types';
import { useDetailQuery } from '@/components/fo-shared/DetailPanel';
import { useMatchupsDetail } from '@/components/live/LivePanelContext';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import {
  Calendar,
  Swords,
  Search,
  Grid,
  Table as TableIcon,
  Zap,
  Shield,
  CheckCircle2,
  Download,
} from 'lucide-react';
import { exportToCsv } from '@/lib/exportToCsv';
import { classifySlate } from '@/lib/classifySlate';
import { GlossaryTerm } from './Glossary';
import { tablistKeys } from '@/lib/a11y';

interface MatchupsClientProps {
  dataset: MatchupsDataset;
  /** Passed to the game panel's Game flow tab (see GameDetailPanelProps). */
  eventIds?: Record<string, string>;
  /** postseason.json: adds the playoff rounds after the last week (NFL_analytics#516). Regular-season figures never read it. */
  postseason?: PostseasonDataset | null;
}

const NO_EVENT_IDS: Record<string, string> = {};

export const MatchupsClient: React.FC<MatchupsClientProps> = ({ dataset, eventIds, postseason }) => {
  const [selectedWeek, setSelectedWeek] = useState<number>(dataset.active_week);
  // Playoff rounds with games. A picked round replaces the week view; null shows the picked week.
  const rounds = useMemo(() => (postseason?.rounds ?? []).filter((r) => r.games.length > 0), [postseason]);
  const activeRound = currentRound(postseason)?.code ?? null;
  const [selectedRound, setSelectedRound] = useState<string | null>(activeRound);
  const shownRound = rounds.find((r) => r.code === selectedRound) ?? null;
  const [selectedDay, setSelectedDay] = useState<string>('All');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [viewMode, setViewMode] = useState<'grid' | 'table'>('grid');

  const [returnFocusEl, setReturnFocusEl] = useState<HTMLElement | null>(null);

  // The open game lives in ?game=<id> (shared detail panel, front-office#283): a card or
  // row pushes it, Esc / close / Back remove it, and a deep link opens it on load.
  // On /matchups the page-level provider owns the query, so the Live today tiles and the
  // cards drive one panel; without it (tests, other pages) this component keeps its own.
  const ownDetail = useDetailQuery();
  const shared = useMatchupsDetail();
  const { target: detailTarget, open: openDetail, close: closeDetail } = shared?.detail ?? ownDetail;
  const liveDetail = shared?.liveDetail ?? null;
  const selectedGame = useMemo(
    () =>
      detailTarget?.kind === 'game'
        ? (dataset.matchups.find((m) => m.game_id === detailTarget.id) ?? null)
        : null,
    [dataset.matchups, detailTarget],
  );

  const playoffRound = useMemo(
    () =>
      detailTarget?.kind === 'game' && !selectedGame
        ? (rounds.find((r) => r.games.some((g) => g.game_id === detailTarget.id)) ?? null)
        : null,
    [rounds, detailTarget, selectedGame],
  );
  const playoffGame = playoffRound?.games.find((g) => g.game_id === detailTarget?.id) ?? null;
  const playoffRoundCode = playoffRound?.code ?? null;

  // A game opened from the URL jumps the week ribbon to that game's week.
  const selectedGameId = selectedGame?.game_id ?? null;
  const selectedGameWeek = selectedGame?.week ?? null;
  useEffect(() => {
    if (selectedGameId !== null && selectedGameWeek !== null) {
      setSelectedWeek(selectedGameWeek);
      setSelectedRound(null);
    }
  }, [selectedGameId, selectedGameWeek]);
  useEffect(() => {
    if (playoffRoundCode !== null) setSelectedRound(playoffRoundCode);
  }, [playoffRoundCode]);

  // Closing (by any route) forgets the opener so a later deep link does not refocus it.
  useEffect(() => {
    if (selectedGameId === null && playoffRoundCode === null) setReturnFocusEl(null);
  }, [selectedGameId, playoffRoundCode]);

  // Live scores on the playoff cards. Today is decided after mount (the page is prerendered).
  const [now, setNow] = useState<number | null>(null);
  useEffect(() => {
    if (!shownRound) return;
    setNow(Date.now());
    const t = setInterval(() => setNow(Date.now()), 5 * 60_000);
    return () => clearInterval(t);
  }, [shownRound]);
  const ids = eventIds ?? NO_EVENT_IDS;
  const trackedIds = shownRound && postseason && now !== null ? liveTrackedIds(postseason, ids, now) : [];
  const playoffFeed = useLiveScoreboard(trackedIds, trackedIds.length > 0);

  const handleSelectGame = useCallback(
    (game: MatchupGame, triggerEl: HTMLElement | null) => {
      setReturnFocusEl(triggerEl);
      openDetail({ kind: 'game', id: game.game_id });
    },
    [openDetail],
  );

  // Filter matchups by selected week, day, and search query
  const weekMatchups = useMemo(() => {
    return dataset.matchups.filter((m) => m.week === selectedWeek);
  }, [dataset.matchups, selectedWeek]);

  const filteredMatchups = useMemo(() => {
    return weekMatchups.filter((m) => {
      if (selectedDay !== 'All' && m.weekday !== selectedDay) return false;
      if (searchQuery.trim().length > 0) {
        const q = searchQuery.toLowerCase();
        const matchHome = m.home_team_name.toLowerCase().includes(q) || m.home_team.toLowerCase().includes(q);
        const matchAway = m.away_team_name.toLowerCase().includes(q) || m.away_team.toLowerCase().includes(q);
        if (!matchHome && !matchAway) return false;
      }
      return true;
    });
  }, [weekMatchups, selectedDay, searchQuery]);

  // Unique weekdays in the current week
  const daysInWeek = useMemo(() => {
    const set = new Set(weekMatchups.map((m) => m.weekday).filter((w): w is string => Boolean(w)));
    return ['All', ...Array.from(set)];
  }, [weekMatchups]);

  // Model prediction accuracy stats for completed/graded games
  const gradedStats = useMemo(() => {
    const graded = weekMatchups.filter((m) => m.prediction_correct !== null && m.prediction_correct !== undefined);
    if (graded.length === 0) return null;
    const correctCount = graded.filter((m) => m.prediction_correct).length;
    const accuracy = ((correctCount / graded.length) * 100).toFixed(1);
    return {
      total: graded.length,
      correct: correctCount,
      accuracy,
    };
  }, [weekMatchups]);

  const slateClassification = useMemo(() => classifySlate(weekMatchups), [weekMatchups]);

  const fmtSlateMetric = (value: number | null) =>
    value === null ? 'not available' : `${(value * 100).toFixed(1)}%`;

  // Key stats highlights
  const largestFavorite = useMemo(() => {
    const projected = weekMatchups.filter(
      (m) => m.has_projection && m.projected_margin != null
    );
    if (projected.length === 0) return null;
    return [...projected].sort(
      (a, b) => Math.abs(b.projected_margin!) - Math.abs(a.projected_margin!)
    )[0];
  }, [weekMatchups]);

  const closestGame = useMemo(() => {
    const projected = weekMatchups.filter(
      (m) => m.has_projection && m.projected_margin != null
    );
    if (projected.length === 0) return null;
    return [...projected].sort(
      (a, b) => Math.abs(a.projected_margin!) - Math.abs(b.projected_margin!)
    )[0];
  }, [weekMatchups]);

  const biggestRestMismatch = useMemo(() => {
    const withRest = weekMatchups.filter((m) => m.rest_diff !== null);
    if (withRest.length === 0) return null;
    return [...withRest].sort((a, b) => Math.abs(b.rest_diff!) - Math.abs(a.rest_diff!))[0];
  }, [weekMatchups]);

  const handleExportCsv = () => {
    exportToCsv(
      filteredMatchups as unknown as Record<string, unknown>[],
      [
        { key: 'gameday', label: 'Date' },
        { key: 'weekday', label: 'Weekday' },
        { key: 'away_team', label: 'Away Team' },
        { key: 'home_team', label: 'Home Team' },
        { key: 'projected_margin', label: 'Projected Margin' },
        { key: 'away_score', label: 'Away Score' },
        { key: 'home_score', label: 'Home Score' },
        { key: 'prediction_correct', label: 'Model Correct' },
        { key: 'away_win_prob', label: 'Away Win %' },
        { key: 'home_win_prob', label: 'Home Win %' },
        { key: 'rest_diff', label: 'Rest Differential' },
      ],
      `nfl-matchups-week-${selectedWeek}`
    );
  };

  return (
    <div className="space-y-6">
      {/* Week Selector Ribbon */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-3 flex items-center justify-between gap-3 overflow-x-auto">
        <div className="flex items-center gap-2 flex-shrink-0">
          <Calendar className="w-4 h-4 text-emerald-400" />
          <span className="text-xs font-mono font-bold uppercase text-slate-300">Select Slate:</span>
        </div>

        <div role="tablist" onKeyDown={tablistKeys} className="flex items-center gap-1.5 flex-nowrap">
          {dataset.available_weeks.map((wk) => {
            const isSelected = shownRound === null && selectedWeek === wk;
            const isActive = wk === dataset.active_week && activeRound === null;
            const isPast = wk < dataset.active_week || (wk === dataset.active_week && activeRound !== null);
            return (
              <button
                role="tab"
                aria-selected={isSelected}
                key={wk}
                onClick={() => {
                  setSelectedWeek(wk);
                  setSelectedRound(null);
                }}
                className={`cursor-pointer px-3 py-1.5 rounded-lg text-xs font-mono font-semibold transition-all whitespace-nowrap flex items-center gap-1.5 ${
                  isSelected
                    ? 'bg-fo-accent text-on-accent shadow-md shadow-accent-600/30 font-bold'
                    : isPast
                    ? 'bg-surface text-slate-400 hover:text-white hover:bg-slate-800 border border-slate-800/80'
                    : isActive
                    ? 'bg-surface-raised text-accent-400 border border-accent-500/40 hover:bg-slate-800'
                    : 'bg-surface text-slate-400 hover:text-white hover:bg-slate-800 border border-slate-800'
                }`}
              >
                <span>Week {wk}</span>
                {isActive && <span className="text-on-accent text-[11px] sm:text-[10px]">★ Active</span>}
                {isPast && <span className="text-[11px] sm:text-[10px] text-slate-500 font-normal">Final</span>}
              </button>
            );
          })}
          {rounds.map((round) => {
            const isSelected = shownRound?.code === round.code;
            const isFinal = round.games.every((g) => g.state === 'final');
            return (
              <button
                role="tab"
                aria-selected={isSelected}
                key={round.code}
                onClick={() => setSelectedRound(round.code)}
                className={`cursor-pointer px-3 py-1.5 rounded-lg text-xs font-mono font-semibold transition-all whitespace-nowrap flex items-center gap-1.5 ${
                  isSelected
                    ? 'bg-fo-accent text-on-accent shadow-md shadow-accent-600/30 font-bold'
                    : isFinal
                    ? 'bg-surface text-slate-400 hover:text-white hover:bg-slate-800 border border-slate-800/80'
                    : 'bg-surface-raised text-accent-400 border border-accent-500/40 hover:bg-slate-800'
                }`}
              >
                <span>{round.label}</span>
                {isFinal ? (
                  <span className={`text-[11px] sm:text-[10px] font-normal ${isSelected ? 'text-on-accent' : 'text-slate-500'}`}>Final</span>
                ) : (
                  round.code === activeRound && <span className="text-[11px] sm:text-[10px]">★ Active</span>
                )}
              </button>
            );
          })}
        </div>
      </div>

      {shownRound && (
        <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
          {shownRound.games.map((g) => (
            <PostseasonGameCard
              key={g.game_id}
              game={g}
              live={playoffFeed.games[ids[g.game_id]]}
              neutralSite={isNeutralSite(g, shownRound.code)}
              onOpen={(game, trigger) => {
                setReturnFocusEl(trigger);
                openDetail({ kind: 'game', id: game.game_id });
              }}
            />
          ))}
        </ul>
      )}

      {/* Week Highlights Bar */}
      {!shownRound && largestFavorite && closestGame && (
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
          {gradedStats ? (
            <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
              <div className="w-10 h-10 rounded-lg bg-emerald-500/10 border border-emerald-500/20 flex items-center justify-center flex-shrink-0">
                <CheckCircle2 className="w-5 h-5 text-emerald-400" />
              </div>
              <div className="min-w-0">
                <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                  Model Prediction Record
                </span>
                <span className="text-sm font-bold text-emerald-400 block truncate">
                  {gradedStats.correct} / {gradedStats.total} Correct ({gradedStats.accuracy}%)
                </span>
                <span className="text-[11px] font-mono text-slate-400">
                  Out-of-sample graded games
                </span>
              </div>
            </div>
          ) : (
            <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
              <div className="w-10 h-10 rounded-lg bg-amber-500/10 border border-amber-500/20 flex items-center justify-center flex-shrink-0">
                <Shield className="w-5 h-5 text-amber-400" />
              </div>
              <div className="min-w-0">
                <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                  Rest Differential
                </span>
                <span className="text-sm font-bold text-white block truncate">
                  {biggestRestMismatch && biggestRestMismatch.rest_diff !== null && biggestRestMismatch.rest_diff !== 0
                    ? biggestRestMismatch.rest_diff > 0
                      ? `${biggestRestMismatch.home_team} +${biggestRestMismatch.rest_diff}d Rest`
                      : `${biggestRestMismatch.away_team} +${Math.abs(biggestRestMismatch.rest_diff)}d Rest`
                    : 'Balanced Slates'}
                </span>
                <span className="text-[11px] font-mono text-slate-400">
                  {biggestRestMismatch ? `${biggestRestMismatch.away_team} @ ${biggestRestMismatch.home_team}` : ''}
                </span>
              </div>
            </div>
          )}

          {/* Largest Projected Favorite */}
          <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-emerald-500/10 border border-emerald-500/20 flex items-center justify-center flex-shrink-0">
              <Zap className="w-5 h-5 text-emerald-400" />
            </div>
            <div className="min-w-0">
              <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                Largest Favorite
              </span>
              <span className="text-sm font-bold text-white block truncate">
                {largestFavorite.projected_margin! > 0
                  ? `${largestFavorite.home_team} (+${largestFavorite.projected_margin!.toFixed(1)})`
                  : `${largestFavorite.away_team} (+${Math.abs(largestFavorite.projected_margin!).toFixed(1)})`}
              </span>
              <span className="text-[11px] font-mono text-slate-400">
                vs {largestFavorite.projected_margin! > 0 ? largestFavorite.away_team : largestFavorite.home_team}
              </span>
            </div>
          </div>

          {/* Closest Matchup */}
          <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-cyan-500/10 border border-cyan-500/20 flex items-center justify-center flex-shrink-0">
              <Swords className="w-5 h-5 text-cyan-400" />
            </div>
            <div className="min-w-0">
              <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                Closest Projection
              </span>
              <span className="text-sm font-bold text-white block truncate">
                {closestGame.away_team} @ {closestGame.home_team}
              </span>
              <span className="text-[11px] font-mono text-cyan-400">
                Margin: {Math.abs(closestGame.projected_margin!).toFixed(1)} pts
              </span>
            </div>
          </div>
        </div>
      )}

      {/* Slate classification summary (graded non-tie games) */}
      {!shownRound && (slateClassification.games > 0 || slateClassification.excluded > 0) && (
        <div
          className="bg-surface-raised/60 border border-slate-800 rounded-xl px-4 py-3 text-xs flex flex-wrap items-center justify-between gap-x-6 gap-y-2"
          data-testid="slate-classification-summary"
        >
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
            <span className="font-mono uppercase text-[11px] font-semibold text-slate-300">
              Slate classification (home wins)
            </span>
            <span className="font-mono text-slate-400">
              {slateClassification.games} games
              {slateClassification.excluded > 0 ? ` · ${slateClassification.excluded} excluded` : ''}
            </span>
            {slateClassification.games < 20 && (
              <span className="px-1.5 py-0.5 rounded bg-slate-800/80 text-slate-400 text-[10px]">
                small sample
              </span>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 font-mono text-slate-300">
            <span>
              TP {slateClassification.matrix.tp} · FP {slateClassification.matrix.fp} · FN{' '}
              {slateClassification.matrix.fn} · TN {slateClassification.matrix.tn}
            </span>
            <span>
              <GlossaryTerm term="Precision" />:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.precision)}</strong>
            </span>
            <span>
              <GlossaryTerm term="Recall" />:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.recall)}</strong>
            </span>
            <span>
              <GlossaryTerm term="Specificity" />:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.specificity)}</strong>
            </span>
            <span>
              <GlossaryTerm term="F1" />:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.f1)}</strong>
            </span>
          </div>
        </div>
      )}

      {/* Filter and View Mode Toolbar */}
      {!shownRound && (
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-3 flex flex-col md:flex-row md:items-center justify-between gap-3">
        {/* Day Pills */}
        <div className="flex items-center gap-1.5 overflow-x-auto">
          {daysInWeek.map((day) => (
            <button
              key={day}
              onClick={() => setSelectedDay(day)}
              className={`cursor-pointer px-2.5 py-1 rounded-md text-xs font-mono font-medium transition-all ${
                selectedDay === day
                  ? 'bg-slate-800 text-white border border-slate-700 shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              {day}
            </button>
          ))}
        </div>

        {/* Right Search & Grid/Table Toggle */}
        <div className="flex items-center gap-2.5">
          <div className="relative">
            <Search className="w-3.5 h-3.5 absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-500" />
            <input
              type="text"
              placeholder="Filter team..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              className="bg-surface border border-slate-800 rounded-lg pl-8 pr-3 py-1.5 text-xs text-white placeholder-slate-500 focus:outline-none focus:border-emerald-500/50 w-36 sm:w-44"
            />
          </div>

          <div role="tablist" onKeyDown={tablistKeys} className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
            <button
              role="tab"
              aria-selected={viewMode === 'grid'}
              onClick={() => setViewMode('grid')}
              className={`p-1.5 rounded-md text-xs transition-colors ${
                viewMode === 'grid' ? 'bg-fo-accent text-on-accent' : 'text-slate-400 hover:text-white'
              }`}
              title="Card Grid View"
            >
              <Grid className="w-4 h-4" />
            </button>
            <button
              role="tab"
              aria-selected={viewMode === 'table'}
              onClick={() => setViewMode('table')}
              className={`p-1.5 rounded-md text-xs transition-colors ${
                viewMode === 'table' ? 'bg-fo-accent text-on-accent' : 'text-slate-400 hover:text-white'
              }`}
              title="Compact Table View"
            >
              <TableIcon className="w-4 h-4" />
            </button>
          </div>
        </div>
      </div>
      )}

      {/* Grid View */}
      {!shownRound && viewMode === 'grid' && (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
          {filteredMatchups.map((matchup) => (
            <MatchupCard
              key={matchup.game_id}
              matchup={matchup}
              onSelect={handleSelectGame}
            />
          ))}
        </div>
      )}

      {/* Compact Table View */}
      {!shownRound && viewMode === 'table' && (
        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-lg">
          <div className="flex items-center justify-end px-3 py-2 border-b border-slate-800">
            <button
              type="button"
              onClick={handleExportCsv}
              title="Export CSV"
              aria-label="Export matchups table as CSV"
              data-export-exclude
              className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
            >
              <Download className="w-3.5 h-3.5" />
            </button>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-surface/90 text-[11px] font-mono uppercase tracking-wider text-slate-400 border-b border-slate-800">
                <tr>
                  <th className="py-3 px-3">Date</th>
                  <th className="py-3 px-3">Away Team</th>
                  <th className="py-3 px-3 text-center">@</th>
                  <th className="py-3 px-3">Home Team</th>
                  <th className="py-3 px-3 text-center">Projected Margin</th>
                  <th className="py-3 px-3 text-center">Actual Score</th>
                  <th className="py-3 px-3 text-center">Model Result</th>
                  <th className="py-3 px-3 text-right">Away Win %</th>
                  <th className="py-3 px-3 text-right">Home Win %</th>
                  <th className="py-3 px-3 text-center">Rest Adv</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60 font-sans">
                {filteredMatchups.map((m) => {
                  const hasProj = m.has_projection !== false && m.projected_margin != null;
                  const isHomeFav = hasProj ? m.projected_margin! > 0 : false;
                  const favTeam = hasProj ? (isHomeFav ? m.home_team : m.away_team) : null;
                  const margin = hasProj ? Math.abs(m.projected_margin!).toFixed(1) : null;
                  const isInteractive = Boolean(m.is_completed || hasProj);

                  return (
                    <tr
                      key={m.game_id}
                      tabIndex={isInteractive ? 0 : undefined}
                      aria-label={isInteractive ? formatMatchupInspectLabel(m) : undefined}
                      onClick={isInteractive ? (e) => handleSelectGame(m, e.currentTarget) : undefined}
                      onKeyDown={isInteractive ? (e) => {
                        // Keys on a team link inside the row follow the link.
                        if (e.target !== e.currentTarget) return;
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.preventDefault();
                          handleSelectGame(m, e.currentTarget);
                        }
                      } : undefined}
                      className={`transition-colors ${
                        isInteractive
                          ? 'cursor-pointer hover:bg-slate-800/60 focus:outline-none focus:ring-2 focus:ring-inset focus:ring-emerald-400'
                          : 'hover:bg-slate-800/40'
                      }`}
                    >
                      <td className="py-2.5 px-3 font-mono text-slate-300 whitespace-nowrap">
                        {m.weekday && <span className="text-slate-400">{m.weekday.slice(0, 3)} </span>}{m.gameday}
                      </td>
                      <td className="py-2.5 px-3">
                        <div className="flex items-center gap-2">
                          <TeamLink team={m.away_team} title={m.away_team_name}>
                            <TeamLogo team={m.away_team} size="xs" />
                          </TeamLink>
                          <TeamLink team={m.away_team} title={m.away_team_name} className="font-bold text-white">
                            {m.away_team}
                          </TeamLink>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">
                            {m.away_power_rating != null ? (m.away_power_rating > 0 ? `+${m.away_power_rating.toFixed(1)}` : m.away_power_rating.toFixed(1)) : '—'}
                          </span>
                        </div>
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono text-slate-500">@</td>
                      <td className="py-2.5 px-3">
                        <div className="flex items-center gap-2">
                          <TeamLink team={m.home_team} title={m.home_team_name}>
                            <TeamLogo team={m.home_team} size="xs" />
                          </TeamLink>
                          <TeamLink team={m.home_team} title={m.home_team_name} className="font-bold text-white">
                            {m.home_team}
                          </TeamLink>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">
                            {m.home_power_rating != null ? (m.home_power_rating > 0 ? `+${m.home_power_rating.toFixed(1)}` : m.home_power_rating.toFixed(1)) : '—'}
                          </span>
                        </div>
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono font-bold text-emerald-400">
                        {hasProj ? `${favTeam} +${margin}` : <span className="text-slate-500 font-normal">No forecast</span>}
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono">
                        {m.is_completed ? (
                          <span className="font-bold text-white bg-surface px-2 py-0.5 rounded border border-slate-800">
                            {m.away_score} - {m.home_score}
                          </span>
                        ) : (
                          <span className="text-slate-600">—</span>
                        )}
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono text-xs">
                        {m.is_completed ? (
                          m.prediction_correct === true ? (
                            <span className="text-emerald-400 font-bold px-1.5 py-0.5 rounded bg-emerald-500/10 border border-emerald-500/20 text-[11px] sm:text-[10px]">
                              ✓ Correct
                            </span>
                          ) : m.prediction_correct === false ? (
                            <span className="text-amber-400 font-bold px-1.5 py-0.5 rounded bg-amber-500/10 border border-amber-500/20 text-[11px] sm:text-[10px]">
                              ✗ Upset
                            </span>
                          ) : (
                            <span className="text-slate-500 font-bold">Final</span>
                          )
                        ) : (
                          <span className="text-slate-600">—</span>
                        )}
                      </td>
                      <td className="py-2.5 px-3 text-right font-mono font-bold">
                        {hasProj && m.away_win_prob != null ? (
                          <span className={!isHomeFav ? 'text-emerald-400' : 'text-slate-400'}>
                            {(m.away_win_prob * 100).toFixed(1)}%
                          </span>
                        ) : (
                          <span className="text-slate-600">—</span>
                        )}
                      </td>
                      <td className="py-2.5 px-3 text-right font-mono font-bold">
                        {hasProj && m.home_win_prob != null ? (
                          <span className={isHomeFav ? 'text-emerald-400' : 'text-slate-400'}>
                            {(m.home_win_prob * 100).toFixed(1)}%
                          </span>
                        ) : (
                          <span className="text-slate-600">—</span>
                        )}
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono text-xs">
                        {m.rest_diff === null ? (
                          <span className="text-slate-500 italic" title={m.rest_travel_unavailable_reason ?? undefined}>not available</span>
                        ) : m.rest_diff !== 0 ? (
                          <span className={m.rest_diff > 0 ? 'text-emerald-400' : 'text-amber-400'}>
                            {m.rest_diff > 0 ? `${m.home_team} +${m.rest_diff}d` : `${m.away_team} +${Math.abs(m.rest_diff)}d`}
                          </span>
                        ) : (
                          <span className="text-slate-500">Even</span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* Game detail panel. display:contents keeps the fixed panel out of space-y-6,
          whose sibling margin would otherwise push it down from the top of the viewport. */}
      <div className="contents">
        <GameDetailPanel
          matchup={selectedGame}
          onClose={closeDetail}
          returnFocusTo={returnFocusEl}
          eventIds={eventIds}
          live={liveDetail}
        />
        <PlayoffGamePanel
          game={playoffGame}
          round={playoffRound}
          onClose={closeDetail}
          returnFocusTo={returnFocusEl}
          eventIds={ids}
          live={liveDetail}
        />
      </div>
    </div>
  );
};
