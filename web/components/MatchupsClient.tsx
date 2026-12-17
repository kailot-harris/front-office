'use client';

import React, { useState, useMemo, useEffect, useRef, useCallback } from 'react';
import { Matchup, MatchupsIndex, SlateStatus } from '@/lib/matchupTypes';
import { MatchupCard } from '@/components/MatchupCard';
import { TeamLogo } from '@/components/TeamLogo';
import { BASE_PATH } from '@/lib/basePath';
import {
  Calendar,
  Search,
  Grid,
  Table as TableIcon,
  CheckCircle2,
  XCircle,
  Clock,
  Radio,
  Target,
  Loader2,
  AlertTriangle,
} from 'lucide-react';
import { onTabListKeyDown } from '@/lib/tabKeys';
import { classifySlate } from '@/lib/classifySlate';
import { GlossaryTerm } from '@/components/Glossary';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, MlbFollowedStyles, followedRow, useMlbFollowed } from '@/components/myTeams/MlbMyTeams';
import { useDetailQuery } from '@/components/fo-shared/DetailPanel';
import {
  GameDetailPanel,
  gameViewFromMatchup,
  type GameLookupState,
} from '@/components/gameDetail/GamePanel';
import { LiveResultStrip, type LiveResultGame } from '@/components/live/LiveResultStrip';
import { pregameHomeWp } from '@/lib/live/liveWpModel';
import { committedPick } from '@/lib/live/cardState';
import { isoDate, scoreboardDates } from '@/lib/live/espnAdapter';

interface MatchupsClientProps {
  index: MatchupsIndex;
  /** Rows for index.active_week, inlined by the server component. */
  initialMatchups: Matchup[];
  /**
   * game_pk list per week, built from the week files at build time, so a deep link
   * (?game=<game_pk>) can load the right slate without fetching every week.
   */
  weekGames?: Record<number, number[]>;
}

const weekUrl = (week: number): string =>
  `${BASE_PATH}/data/matchups/week-${String(week).padStart(2, '0')}.json`;

const STATUS_COPY: Record<SlateStatus, string> = {
  past: 'Completed slate — graded against the pre-game model',
  active: 'Most recent slate with results',
  future: 'Upcoming slate — projections pending',
};

const pct = (p: number): string => `${(p * 100).toFixed(1)}%`;

export const MatchupsClient: React.FC<MatchupsClientProps> = ({ index, initialMatchups, weekGames }) => {
  const [selectedWeek, setSelectedWeek] = useState<number>(index.active_week);
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [viewMode, setViewMode] = useState<'grid' | 'table'>('grid');
  // My Teams (front-office#316): followed MLB teams; none on the server and first paint.
  const { isFollowed } = useMlbFollowed();

  // Slates fetched so far, keyed by week. Seeded with the one the server
  // inlined, so the opening view needs no request.
  const [slates, setSlates] = useState<Record<number, Matchup[]>>({
    [index.active_week]: initialMatchups,
  });
  const [loadError, setLoadError] = useState<number | null>(null);
  // Weeks with a request in flight, so a double-click doesn't fire two fetches.
  const inFlight = useRef<Set<number>>(new Set());

  const loaded = slates[selectedWeek];
  const isLoading = loaded === undefined && loadError !== selectedWeek;

  useEffect(() => {
    if (slates[selectedWeek] !== undefined) return;
    if (inFlight.current.has(selectedWeek)) return;

    const week = selectedWeek;
    const controller = new AbortController();
    inFlight.current.add(week);
    setLoadError((prev) => (prev === week ? null : prev));

    fetch(weekUrl(week), { signal: controller.signal })
      .then((res) => {
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        return res.json() as Promise<Matchup[]>;
      })
      .then((rows) => {
        setSlates((prev) => ({ ...prev, [week]: rows }));
      })
      .catch((err: unknown) => {
        // An abort is this effect being cleaned up, not a failed load.
        if (err instanceof DOMException && err.name === 'AbortError') return;
        setLoadError(week);
      })
      .finally(() => {
        inFlight.current.delete(week);
      });

    return () => controller.abort();
  }, [selectedWeek, slates]);

  // Today's slate(s) for the live Today strip (front-office#351). Today is decided after mount
  // (the page is prerendered on the build date); before 06:00 ET last night counts too.
  const [todayDates, setTodayDates] = useState<string[]>([]);
  useEffect(() => setTodayDates(scoreboardDates(new Date()).map(isoDate)), []);
  const todayWeeks = useMemo(
    () =>
      index.available_weeks
        .filter((w) => todayDates.some((d) => d >= w.start_date && d <= w.end_date))
        .map((w) => w.week),
    [index.available_weeks, todayDates]
  );

  // Load today's slate when it is not the one on screen (the selected week loads above).
  // One try per visit: a failure leaves the strip empty and the ribbon loads the week on demand.
  const todayTried = useRef<Set<number>>(new Set());
  useEffect(() => {
    for (const week of todayWeeks) {
      if (week === selectedWeek || slates[week] !== undefined || inFlight.current.has(week)) continue;
      if (todayTried.current.has(week)) continue;
      todayTried.current.add(week);
      inFlight.current.add(week);
      fetch(weekUrl(week))
        .then((res) => {
          if (!res.ok) throw new Error(`HTTP ${res.status}`);
          return res.json() as Promise<Matchup[]>;
        })
        .then((rows) => setSlates((prev) => (prev[week] !== undefined ? prev : { ...prev, [week]: rows })))
        // The strip just stays empty. A new slates object re-runs the selected-week loader in
        // case that week was picked while this request was in flight.
        .catch(() => setSlates((prev) => ({ ...prev })))
        .finally(() => inFlight.current.delete(week));
    }
  }, [todayWeeks, selectedWeek, slates]);

  // Today's games the published data has not finished. Season totals never read live data.
  const liveGames = useMemo<LiveResultGame[]>(
    () =>
      todayWeeks
        .flatMap((w) => slates[w] ?? [])
        .filter((m) => !m.is_completed && todayDates.includes(m.game_date))
        .map((m) => ({
          game_id: String(m.game_pk),
          game_date: m.game_date,
          home_team: m.home_team,
          away_team: m.away_team,
          predicted_winner: committedPick(m),
          status_detail: m.status_detail,
          pregame_home_wp: pregameHomeWp(m),
          postseason: m.game_type != null && m.game_type !== 'R',
        })),
    [todayWeeks, todayDates, slates]
  );

  // The open game lives in ?game=<game_pk> (shared detail panel, front-office#284): a
  // card or row pushes it, Esc / close / Back remove it, and a deep link opens it on load.
  const { target: detailTarget, open: openDetail, close: closeDetail } = useDetailQuery();
  const [returnFocusEl, setReturnFocusEl] = useState<HTMLElement | null>(null);
  const detailGameId = detailTarget?.kind === 'game' ? detailTarget.id : null;

  const weekOfGame = useMemo(() => {
    const map = new Map<string, number>();
    for (const [week, pks] of Object.entries(weekGames ?? {})) {
      for (const pk of pks) map.set(String(pk), Number(week));
    }
    return map;
  }, [weekGames]);

  // The week holding the open game: the loaded slates first, then the build-time index.
  const detailWeek = useMemo(() => {
    if (detailGameId === null) return null;
    for (const [week, rows] of Object.entries(slates)) {
      if (rows.some((m) => String(m.game_pk) === detailGameId)) return Number(week);
    }
    return weekOfGame.get(detailGameId) ?? null;
  }, [detailGameId, slates, weekOfGame]);

  // A game opened from the URL moves the slate ribbon to that game's week (which loads it).
  useEffect(() => {
    if (detailWeek !== null) setSelectedWeek(detailWeek);
  }, [detailWeek]);

  // Closing (by any route) forgets the opener so a later deep link does not refocus it.
  useEffect(() => {
    if (detailGameId === null) setReturnFocusEl(null);
  }, [detailGameId]);

  const detailMatchup = useMemo(() => {
    if (detailGameId === null || detailWeek === null) return null;
    return slates[detailWeek]?.find((m) => String(m.game_pk) === detailGameId) ?? null;
  }, [detailGameId, detailWeek, slates]);

  const detailState: GameLookupState = detailMatchup
    ? 'ready'
    : detailWeek === null
    ? 'missing'
    : loadError === detailWeek
    ? 'error'
    : slates[detailWeek] === undefined
    ? 'loading'
    : 'missing';

  const detailSlateLabel = useMemo(
    () =>
      detailMatchup
        ? (index.available_weeks.find((w) => w.week === detailMatchup.week)?.label ?? null)
        : null,
    [detailMatchup, index.available_weeks]
  );

  const handleSelectGame = useCallback(
    (m: Matchup, trigger: HTMLElement | null) => {
      setReturnFocusEl(trigger);
      openDetail({ kind: 'game', id: String(m.game_pk) });
    },
    [openDetail]
  );

  const selectedSlate = useMemo(
    () => index.available_weeks.find((w) => w.week === selectedWeek) ?? null,
    [index.available_weeks, selectedWeek]
  );

  const weekMatchups = useMemo(() => loaded ?? [], [loaded]);

  const filteredMatchups = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (q.length === 0) return weekMatchups;
    return weekMatchups.filter(
      (m) =>
        m.home_team_name.toLowerCase().includes(q) ||
        m.away_team_name.toLowerCase().includes(q) ||
        m.home_team.toLowerCase().includes(q) ||
        m.away_team.toLowerCase().includes(q)
    );
  }, [weekMatchups, searchQuery]);

  // Per-slate model record, over the games carrying a gradeable pre-game forecast.
  // Taken from the index rather than counted off the rows, so it is right
  // before the slate arrives and doesn't flicker while one is loading.
  const gradedStats = useMemo(() => {
    if (!selectedSlate || selectedSlate.graded_count === 0) return null;
    const { graded_count: total, correct_count: correct } = selectedSlate;
    return {
      total,
      correct,
      accuracy: ((correct / total) * 100).toFixed(1),
    };
  }, [selectedSlate]);

  const slateClassification = useMemo(
    () => (loaded ? classifySlate(loaded) : null),
    [loaded]
  );

  const fmtSlateMetric = (value: number | null) =>
    value === null ? 'not available' : `${(value * 100).toFixed(1)}%`;

  // Before the rows arrive the slate's own game count is the honest answer:
  // an ungraded slate is one where nothing has been played and graded yet.
  const pendingCount = useMemo(
    () => (loaded ? loaded.filter((m) => !m.is_completed).length : (selectedSlate?.game_count ?? 0)),
    [loaded, selectedSlate]
  );

  const biggestMismatch = useMemo(() => {
    if (weekMatchups.length === 0) return null;
    return [...weekMatchups].sort(
      (a, b) => Math.abs(b.home_win_prob - 0.5) - Math.abs(a.home_win_prob - 0.5)
    )[0];
  }, [weekMatchups]);

  const slateStatus: SlateStatus = selectedSlate?.status ?? 'future';

  return (
    <div className="space-y-6">
      <MlbFollowedStyles />
      {/* Today's games with ESPN's live score, or its final before the published data has it
          (front-office#351). The season record above changes only through the published data. */}
      <LiveResultStrip games={liveGames} testId="matchups-live" showScheduled title="Today" />
      {/* Slate Ribbon */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-3 space-y-2">
        <div className="flex items-center gap-2">
          <Calendar className="w-4 h-4 text-accent-400" />
          <span className="text-xs font-mono font-bold uppercase text-slate-300">Select Slate</span>
          <span className="text-[11px] font-mono text-slate-400">
            {index.available_weeks.length} weeks · {index.total_games} games
          </span>
        </div>

        <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
          {index.available_weeks.map((wk) => {
            const isSelected = selectedWeek === wk.week;
            return (
              <button
                key={wk.week}
                type="button"
                onClick={() => setSelectedWeek(wk.week)}
                title={`${wk.label} — ${STATUS_COPY[wk.status]}`}
                className={`cursor-pointer px-3 py-1.5 rounded-lg text-xs font-mono font-semibold transition-all whitespace-nowrap flex items-center gap-1.5 border ${
                  isSelected
                    ? 'bg-accent-600 text-fo-on-accent border-accent-500 shadow-md shadow-accent-600/30 font-bold'
                    : wk.status === 'active'
                    ? 'bg-surface-raised text-accent-400 border-accent-500/40 hover:bg-slate-800'
                    : 'bg-surface text-slate-400 border-slate-800 hover:text-white hover:bg-slate-800'
                }`}
              >
                <span>Wk {wk.week}</span>
                {wk.status === 'active' && <span className="text-amber-400 text-[11px] sm:text-[10px]">★</span>}
                {wk.status === 'future' && !isSelected && (
                  <span className="text-[11px] sm:text-[10px] text-slate-400 font-normal">·</span>
                )}
              </button>
            );
          })}
        </div>
      </div>

      {/* Slate Summary — the past / active / future branch */}
      {selectedSlate && (
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
          {/* Slate identity */}
          <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
            <div
              className={`w-10 h-10 rounded-lg flex items-center justify-center flex-shrink-0 border ${
                slateStatus === 'active'
                  ? 'bg-accent-500/10 border-accent-500/20'
                  : slateStatus === 'future'
                  ? 'bg-slate-500/10 border-slate-500/20'
                  : 'bg-emerald-500/10 border-emerald-500/20'
              }`}
            >
              {slateStatus === 'active' ? (
                <Radio className="w-5 h-5 text-accent-400" />
              ) : slateStatus === 'future' ? (
                <Clock className="w-5 h-5 text-slate-400" />
              ) : (
                <CheckCircle2 className="w-5 h-5 text-emerald-400" />
              )}
            </div>
            <div className="min-w-0">
              <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                Week {selectedSlate.week} · {slateStatus}
              </span>
              <span className="text-sm font-bold text-white block truncate">
                {selectedSlate.label}
              </span>
              <span className="text-[11px] font-mono text-slate-400">
                {selectedSlate.game_count} games
              </span>
            </div>
          </div>

          {/* Model record for graded slates, pending notice otherwise */}
          {gradedStats ? (
            <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
              <div className="w-10 h-10 rounded-lg bg-emerald-500/10 border border-emerald-500/20 flex items-center justify-center flex-shrink-0">
                <Target className="w-5 h-5 text-emerald-400" />
              </div>
              <div className="min-w-0">
                <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                  Model Record
                </span>
                <span className="text-sm font-bold text-emerald-400 block truncate">
                  {gradedStats.correct} / {gradedStats.total} correct ({gradedStats.accuracy}%)
                </span>
                <span className="text-[11px] font-mono text-slate-400">
                  Current model, replayed game by game
                </span>
              </div>
            </div>
          ) : (
            <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
              <div className="w-10 h-10 rounded-lg bg-slate-500/10 border border-slate-500/20 flex items-center justify-center flex-shrink-0">
                <Clock className="w-5 h-5 text-slate-400" />
              </div>
              <div className="min-w-0">
                <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                  Model Record
                </span>
                <span className="text-sm font-bold text-slate-300 block truncate">Pending</span>
                <span className="text-[11px] font-mono text-slate-400">
                  {pendingCount} game{pendingCount === 1 ? '' : 's'} awaiting results
                </span>
              </div>
            </div>
          )}

          {/* Strongest projected edge */}
          {biggestMismatch && (
            <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-3.5 flex items-center gap-3">
              <div className="w-10 h-10 rounded-lg bg-amber-500/10 border border-amber-500/20 flex items-center justify-center flex-shrink-0">
                <Target className="w-5 h-5 text-amber-400" />
              </div>
              <div className="min-w-0">
                <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-400 block font-semibold">
                  Largest Edge
                </span>
                <span className="text-sm font-bold text-white block truncate">
                  {biggestMismatch.home_win_prob > 0.5
                    ? biggestMismatch.home_team
                    : biggestMismatch.away_team}{' '}
                  {pct(Math.max(biggestMismatch.home_win_prob, biggestMismatch.away_win_prob))}
                </span>
                <span className="text-[11px] font-mono text-slate-400 truncate block">
                  {biggestMismatch.away_team} @ {biggestMismatch.home_team}
                </span>
              </div>
            </div>
          )}
        </div>
      )}

      {/* Slate classification summary (computed from loaded rows only) */}
      {slateClassification && (slateClassification.games > 0 || slateClassification.excluded > 0) && (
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
              <GlossaryTerm term="precision">Precision</GlossaryTerm>:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.precision)}</strong>
            </span>
            <span>
              <GlossaryTerm term="recall">Recall</GlossaryTerm>:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.recall)}</strong>
            </span>
            <span>
              <GlossaryTerm term="specificity">Specificity</GlossaryTerm>:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.specificity)}</strong>
            </span>
            <span>
              <GlossaryTerm term="F1">F1</GlossaryTerm>:{' '}
              <strong className="text-white">{fmtSlateMetric(slateClassification.metrics.f1)}</strong>
            </span>
          </div>
        </div>
      )}

      {/* Toolbar */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-3 flex flex-col md:flex-row md:items-center justify-between gap-3">
        <span className="text-xs font-mono text-slate-400">
          Showing {filteredMatchups.length} of {weekMatchups.length} games
        </span>

        <div className="flex items-center gap-2.5">
          <div className="relative">
            <Search className="w-3.5 h-3.5 absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-400" />
            <input
              type="text"
              placeholder="Filter team..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              className="bg-surface border border-slate-800 rounded-lg pl-8 pr-3 py-1.5 text-xs text-white placeholder-slate-500 focus:outline-none focus:border-accent-500/50 w-36 sm:w-44"
            />
          </div>

          <div role="tablist" onKeyDown={onTabListKeyDown} className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
            <button
              type="button"
              onClick={() => setViewMode('grid')}
              role="tab"
              aria-selected={viewMode === 'grid'}
              className={`p-1.5 rounded-md transition-colors ${
                viewMode === 'grid' ? 'bg-accent-600 text-fo-on-accent' : 'text-slate-400 hover:text-white'
              }`}
              title="Card view"
              aria-label="Card view"
            >
              <Grid className="w-4 h-4" />
            </button>
            <button
              type="button"
              onClick={() => setViewMode('table')}
              role="tab"
              aria-selected={viewMode === 'table'}
              className={`p-1.5 rounded-md transition-colors ${
                viewMode === 'table' ? 'bg-accent-600 text-fo-on-accent' : 'text-slate-400 hover:text-white'
              }`}
              title="Table view"
              aria-label="Table view"
            >
              <TableIcon className="w-4 h-4" />
            </button>
          </div>
        </div>
      </div>

      {isLoading && (
        <div role="status" aria-live="polite" className="bg-surface-raised/70 border border-slate-800 rounded-xl p-8 flex items-center justify-center gap-2.5 text-sm text-slate-400 font-mono">
          <Loader2 className="w-4 h-4 animate-spin text-accent-400" />
          <span>Loading week {selectedWeek}…</span>
        </div>
      )}

      {loadError === selectedWeek && (
        <div role="alert" className="bg-surface-raised/70 border border-amber-500/30 rounded-xl p-8 text-center space-y-3">
          <div className="flex items-center justify-center gap-2.5 text-sm text-amber-400 font-mono">
            <AlertTriangle className="w-4 h-4" />
            <span>Could not load week {selectedWeek}.</span>
          </div>
          <button
            type="button"
            onClick={() => setLoadError(null)}
            className="cursor-pointer text-xs font-mono font-semibold px-3 py-1.5 rounded-lg bg-surface border border-slate-800 text-slate-300 hover:text-white hover:bg-slate-800 transition-colors"
          >
            Retry
          </button>
        </div>
      )}

      {!isLoading && loadError !== selectedWeek && filteredMatchups.length === 0 && (
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-8 text-center text-sm text-slate-400 font-mono">
          No games match this filter for week {selectedWeek}.
        </div>
      )}

      {/* Card Grid */}
      {viewMode === 'grid' && filteredMatchups.length > 0 && (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
          {filteredMatchups.map((m) => (
            <MatchupCard key={m.game_pk} matchup={m} onSelect={handleSelectGame} />
          ))}
        </div>
      )}

      {/* Table */}
      {viewMode === 'table' && filteredMatchups.length > 0 && (
        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-lg">
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-surface/90 text-[11px] font-mono uppercase tracking-wider text-slate-400 border-b border-slate-800">
                <tr>
                  <th className="py-3 px-3">Date</th>
                  <th className="py-3 px-3">Away</th>
                  <th className="py-3 px-3 text-center">@</th>
                  <th className="py-3 px-3">Home</th>
                  <th className="py-3 px-3 text-center">Score</th>
                  <th className="py-3 px-3 text-right">Away Win %</th>
                  <th className="py-3 px-3 text-right">Home Win %</th>
                  <th className="py-3 px-3 text-center">Model</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60">
                {filteredMatchups.map((m) => {
                  const isHomeFavored = m.home_win_prob > 0.5;
                  return (
                    <tr
                      key={m.game_pk}
                      {...followedRow(
                        isFollowed(m.away_team) || isFollowed(m.home_team),
                        'hover:bg-slate-800/40 transition-colors cursor-pointer',
                      )}
                      data-testid="matchup-row"
                      data-game-pk={m.game_pk}
                      onClick={(e) =>
                        handleSelectGame(
                          m,
                          e.currentTarget.querySelector<HTMLElement>('[data-testid="matchup-row-open"]')
                        )
                      }
                    >
                      <td className="py-2.5 px-3 font-mono text-slate-300 whitespace-nowrap">
                        {/* The row's keyboard opener; the visible date is its name. */}
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            handleSelectGame(m, e.currentTarget);
                          }}
                          aria-label={`${m.game_date}: ${m.away_team_name} at ${m.home_team_name}, game details`}
                          className="inline-flex items-center min-h-[24px] underline decoration-dotted underline-offset-2 hover:text-white focus:outline-none focus-visible:ring-2 focus-visible:ring-accent-400 rounded"
                          data-testid="matchup-row-open"
                        >
                          {m.game_date}
                        </button>
                      </td>
                      <td className="py-2.5 px-3">
                        <div className="flex items-center gap-2">
                          <TeamLogo team={m.away_team} size="xs" />
                          <span className="font-bold text-white whitespace-nowrap">
                            <TeamLink team={m.away_team}>{m.away_team}</TeamLink>
                            <FollowedTeamMark team={m.away_team} />
                          </span>
                        </div>
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono text-slate-400">@</td>
                      <td className="py-2.5 px-3">
                        <div className="flex items-center gap-2">
                          <TeamLogo team={m.home_team} size="xs" />
                          <span className="font-bold text-white whitespace-nowrap">
                            <TeamLink team={m.home_team}>{m.home_team}</TeamLink>
                            <FollowedTeamMark team={m.home_team} />
                          </span>
                        </div>
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono">
                        {m.is_completed ? (
                          <span className="font-bold text-white bg-surface px-2 py-0.5 rounded border border-slate-800 whitespace-nowrap">
                            {m.away_score} - {m.home_score}
                          </span>
                        ) : (
                          <span className="text-slate-600">—</span>
                        )}
                      </td>
                      <td className="py-2.5 px-3 text-right font-mono font-bold">
                        <span className={!isHomeFavored ? 'text-accent-400' : 'text-slate-400'}>
                          {pct(m.away_win_prob)}
                        </span>
                      </td>
                      <td className="py-2.5 px-3 text-right font-mono font-bold">
                        <span className={isHomeFavored ? 'text-accent-400' : 'text-slate-400'}>
                          {pct(m.home_win_prob)}
                        </span>
                      </td>
                      <td className="py-2.5 px-3 text-center font-mono">
                        {m.prediction_correct === true ? (
                          <span className="text-emerald-400 font-bold px-1.5 py-0.5 rounded bg-emerald-500/10 border border-emerald-500/20 text-[11px] sm:text-[10px] inline-flex items-center gap-1">
                            <CheckCircle2 className="w-2.5 h-2.5" /> Correct
                          </span>
                        ) : m.prediction_correct === false ? (
                          <span className="text-amber-400 font-bold px-1.5 py-0.5 rounded bg-amber-500/10 border border-amber-500/20 text-[11px] sm:text-[10px] inline-flex items-center gap-1">
                            <XCircle className="w-2.5 h-2.5" /> Upset
                          </span>
                        ) : (
                          <span className="text-slate-600">—</span>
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

      {/* display:contents keeps the fixed panel out of space-y-6, whose sibling margin
          would otherwise push it down from the top of the viewport. */}
      <div className="contents">
        <GameDetailPanel
          gameId={detailGameId}
          game={detailMatchup ? gameViewFromMatchup(detailMatchup) : null}
          state={detailState}
          slateLabel={detailSlateLabel}
          onClose={closeDetail}
          onRetry={() => setLoadError(null)}
          returnFocusTo={returnFocusEl}
        />
      </div>
    </div>
  );
};
