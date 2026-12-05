'use client';

import React, { useState, useMemo, useCallback, useEffect, useRef } from 'react';
import { useSearchParams } from 'next/navigation';
import { MatchupsDataset, MatchupGame } from '@/lib/types';
import { MatchupCard, formatMatchupInspectLabel } from '@/components/MatchupCard';
import { GameDetailModal } from '@/components/GameDetailModal';
import { TeamLogo } from '@/components/TeamLogo';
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
  /** Passed to the game modal's Game flow tab (see GameDetailModalProps). */
  eventIds?: Record<string, string>;
}

function syncGameQueryParam(gameId: string | null): void {
  if (typeof window === 'undefined') return;
  const url = new URL(window.location.href);
  if (gameId) {
    url.searchParams.set('game', gameId);
  } else {
    url.searchParams.delete('game');
  }
  const search = url.searchParams.toString();
  const nextUrl = `${url.pathname}${search ? `?${search}` : ''}${url.hash}`;
  const currentUrl = `${window.location.pathname}${window.location.search}${window.location.hash}`;
  if (nextUrl !== currentUrl) {
    window.history.replaceState(window.history.state, '', nextUrl);
  }
}

export const MatchupsClient: React.FC<MatchupsClientProps> = ({ dataset, eventIds }) => {
  const [selectedWeek, setSelectedWeek] = useState<number>(dataset.active_week);
  const [selectedDay, setSelectedDay] = useState<string>('All');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [viewMode, setViewMode] = useState<'grid' | 'table'>('grid');

  const [selectedGame, setSelectedGame] = useState<MatchupGame | null>(null);
  const [returnFocusEl, setReturnFocusEl] = useState<HTMLElement | null>(null);
  const selectedGameIdRef = useRef<string | null>(null);
  selectedGameIdRef.current = selectedGame?.game_id ?? null;

  const searchParams = useSearchParams();
  const searchParamsGameId = searchParams?.get('game') || null;
  const prevSearchParamsGameIdRef = useRef<string | null | undefined>(undefined);

  const openGameFromQuery = useCallback(
    (targetGameId: string | null) => {
      if (!targetGameId) {
        if (selectedGameIdRef.current !== null) {
          selectedGameIdRef.current = null;
          setReturnFocusEl(null);
          setSelectedGame(null);
        }
        return;
      }

      if (selectedGameIdRef.current === targetGameId) {
        return;
      }

      const matched = dataset.matchups.find((m) => m.game_id === targetGameId) ?? null;
      if (matched) {
        selectedGameIdRef.current = matched.game_id;
        setSelectedWeek(matched.week);
        setReturnFocusEl(null);
        setSelectedGame(matched);
      }
    },
    [dataset.matchups],
  );

  useEffect(() => {
    const isInitialMount = prevSearchParamsGameIdRef.current === undefined;
    const searchParamChanged = prevSearchParamsGameIdRef.current !== searchParamsGameId;
    prevSearchParamsGameIdRef.current = searchParamsGameId;

    if (!isInitialMount && !searchParamChanged) {
      return;
    }

    const windowGameId =
      typeof window !== 'undefined'
        ? new URLSearchParams(window.location.search).get('game') || null
        : null;

    if (isInitialMount) {
      const initialGameId = searchParamsGameId ?? windowGameId;
      if (initialGameId) {
        openGameFromQuery(initialGameId);
      }
      return;
    }

    const nextGameId = searchParamsGameId ?? windowGameId;
    openGameFromQuery(nextGameId);
  }, [searchParamsGameId, openGameFromQuery]);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const handlePopState = () => {
      const popGameId = new URLSearchParams(window.location.search).get('game') || null;
      openGameFromQuery(popGameId);
    };
    window.addEventListener('popstate', handlePopState);
    return () => {
      window.removeEventListener('popstate', handlePopState);
    };
  }, [openGameFromQuery]);

  const handleSelectGame = useCallback((game: MatchupGame, triggerEl: HTMLElement | null) => {
    selectedGameIdRef.current = game.game_id;
    setReturnFocusEl(triggerEl);
    setSelectedGame(game);
    syncGameQueryParam(game.game_id);
  }, []);

  const handleCloseModal = useCallback(() => {
    selectedGameIdRef.current = null;
    setSelectedGame(null);
    setReturnFocusEl(null);
    syncGameQueryParam(null);
  }, []);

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
            const isSelected = selectedWeek === wk;
            const isActive = wk === dataset.active_week;
            const isPast = wk < dataset.active_week;
            return (
              <button
                role="tab"
                aria-selected={isSelected}
                key={wk}
                onClick={() => setSelectedWeek(wk)}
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
        </div>
      </div>

      {/* Week Highlights Bar */}
      {largestFavorite && closestGame && (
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
      {(slateClassification.games > 0 || slateClassification.excluded > 0) && (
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

      {/* Grid View */}
      {viewMode === 'grid' && (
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
      {viewMode === 'table' && (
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
                          <TeamLogo team={m.away_team} size="xs" />
                          <span className="font-bold text-white">{m.away_team}</span>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">
                            {m.away_power_rating != null ? (m.away_power_rating > 0 ? `+${m.away_power_rating.toFixed(1)}` : m.away_power_rating.toFixed(1)) : '—'}
                          </span>
                        </div>
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono text-slate-500">@</td>
                      <td className="py-2.5 px-3">
                        <div className="flex items-center gap-2">
                          <TeamLogo team={m.home_team} size="xs" />
                          <span className="font-bold text-white">{m.home_team}</span>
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

      {/* Game Detail Modal */}
      <GameDetailModal
        matchup={selectedGame}
        onClose={handleCloseModal}
        returnFocusTo={returnFocusEl}
        eventIds={eventIds}
      />
    </div>
  );
};
