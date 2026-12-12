'use client';

import React, { useState, useMemo, useEffect, useCallback } from 'react';
import { PlayerProjection, PlayerSpatialIndexEntry } from '@/lib/types';
import {
  Search,
  AlertTriangle,
  ArrowUpDown,
  Filter,
  Sparkles,
  UserCheck,
  Shield,
  Zap,
  ChevronRight,
  Compass,
  Crosshair,
  Download,
} from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { BASE_PATH } from '@/lib/basePath';
import { exportToCsv } from '@/lib/exportToCsv';
import { useTableScrollHint } from '@/lib/useTableScrollHint';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamOptions } from '@/components/myTeams/MlbMyTeams';
import type { StandardScoresBlock } from '@/components/fo-shared';
import { ScoreCell, useScoreView } from '@/components/fo-shared/ScoreViewContext';
import {
  isProjectionHeadlineOutlier,
  positionGroupsText,
  projectionScore,
  projectionStatFor,
} from '@/lib/standardScoreDisplay';

interface PlayersClientProps {
  players: PlayerProjection[];
}

export const PlayersClient: React.FC<PlayersClientProps> = ({ players: initialPlayers }) => {
  // Picking a player opens the shared player panel (front-office#285); its spray
  // chart / strike zone section replaces the old inline map row.
  const panel = usePlayerDetail();
  const activePlayerId = panel?.activeId ?? null;
  const openPlayer = (playerId: string) => panel?.openPlayer(playerId);

  // `initialPlayers` is just the first screen's worth of rows (see players/page.tsx,
  // issue #134). Upgrade to the full roster client-side once it's fetched, so search/
  // filter/sort work across all players without inlining the whole dataset into HTML.
  const [players, setPlayers] = useState<PlayerProjection[]>(initialPlayers);
  const [isLoadingFullRoster, setIsLoadingFullRoster] = useState(true);

  // Raw / Percentile / z-score (front-office#385). The raw view renders exactly as
  // before the switcher; the percentile and z views put the published position
  // percentile or z beside each ranked projected value, and count and filter
  // outliers on the headline stat's position z (wOBA for batters, xFIP for pitchers).
  const { view } = useScoreView();
  const scored = view !== 'raw';
  const [ssBlock, setSsBlock] = useState<StandardScoresBlock | null>(null);
  useEffect(() => {
    if (!scored || ssBlock) return;
    fetch(`${BASE_PATH}/data/projections_season_players.standard_scores.json`)
      .then((res) => {
        if (!res.ok) throw new Error('Failed to fetch projection standard scores');
        return res.json();
      })
      .then((data: { standard_scores?: StandardScoresBlock }) => setSsBlock(data.standard_scores ?? null))
      .catch((err) => console.warn('Could not load projection standard scores:', err));
  }, [scored, ssBlock]);
  const isOutlier = useCallback(
    (p: PlayerProjection) => (scored ? isProjectionHeadlineOutlier(p, ssBlock) : p.is_outlier),
    [scored, ssBlock],
  );
  /** A ranked column's cell in the percentile and z views; `raw` (today's cell) otherwise. */
  const scoreOr = (p: PlayerProjection, column: keyof PlayerProjection, raw: React.ReactNode) => {
    if (!scored) return raw;
    const s = projectionStatFor(p.player_type, column);
    if (!s) return raw;
    return (
      <ScoreCell
        {...projectionScore(p, ssBlock, s.key)}
        view={view as 'percentile' | 'z'}
        compactMarker
        testId={`players-${s.key}`}
      />
    );
  };

  useEffect(() => {
    fetch(`${BASE_PATH}/data/projections_season_players.json`)
      .then((res) => {
        if (!res.ok) throw new Error('Failed to fetch full player roster');
        return res.json();
      })
      .then((data: PlayerProjection[] | { players: PlayerProjection[] }) => {
        setPlayers(Array.isArray(data) ? data : data.players);
      })
      .catch((err) => console.warn('Could not load full player roster:', err))
      .finally(() => setIsLoadingFullRoster(false));
  }, []);

  const [activeGroup, setActiveGroup] = useState<'Batter' | 'Pitcher'>('Batter');
  const [searchTerm, setSearchTerm] = useState('');
  const [selectedTeam, setSelectedTeam] = useState<string>('All');
  const [pitcherRole, setPitcherRole] = useState<'All' | 'SP' | 'RP'>('All');
  const [onlyOutliers, setOnlyOutliers] = useState<boolean>(false);
  const [statMode, setStatMode] = useState<'pooled_rates' | 'marcel_totals'>('pooled_rates');
  const [sortBy, setSortBy] = useState<keyof PlayerProjection>('stat1_pooled');
  const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('desc');

  // Statcast-tracked flags for the name column (Issue #72); the maps load in the panel.
  const [spatialIndex, setSpatialIndex] = useState<Record<string, PlayerSpatialIndexEntry>>({});
  const { scrollRef: tableScrollRef, showScrollHint, onScroll: handleTableScroll } = useTableScrollHint<HTMLDivElement>();

  useEffect(() => {
    fetch(`${BASE_PATH}/data/spatial_index.json`)
      .then((res) => {
        if (!res.ok) throw new Error('Failed to fetch spatial index');
        return res.json();
      })
      .then((data: PlayerSpatialIndexEntry[]) => {
        const indexMap: Record<string, PlayerSpatialIndexEntry> = {};
        for (const item of data) {
          indexMap[item.player_id] = item;
        }
        setSpatialIndex(indexMap);
      })
      .catch((err) => console.warn('Could not load spatial index:', err));
  }, []);

  const batters = useMemo(() => players.filter((p) => p.player_type === 'Batter'), [players]);
  const pitchers = useMemo(() => players.filter((p) => p.player_type === 'Pitcher'), [players]);

  const teams = useMemo(() => {
    const set = new Set(players.map((p) => p.team).filter((t) => t && t !== 'MLB'));
    return Array.from(set).sort();
  }, [players]);

  const outlierCount = useMemo(() => {
    const pool = activeGroup === 'Batter' ? batters : pitchers;
    return pool.filter((p) => (scored ? isProjectionHeadlineOutlier(p, ssBlock) : p.is_outlier)).length;
  }, [activeGroup, batters, pitchers, scored, ssBlock]);

  const topBatter = useMemo(() => {
    return [...batters].sort((a, b) => b.composite_zscore - a.composite_zscore)[0];
  }, [batters]);

  const topPitcher = useMemo(() => {
    return [...pitchers]
      .filter((p) => p.position === 'SP')
      .sort((a, b) => a.stat1_pooled - b.stat1_pooled)[0];
  }, [pitchers]);

  const handleGroupSwitch = (group: 'Batter' | 'Pitcher') => {
    setActiveGroup(group);
    if (statMode === 'pooled_rates') {
      setSortBy('stat1_pooled');
      // For Batters wOBA: higher is better ('desc'). For Pitchers xFIP: lower is better ('asc').
      setSortOrder(group === 'Batter' ? 'desc' : 'asc');
    } else {
      setSortBy('count1_val');
      setSortOrder('desc');
    }
  };

  const filteredPlayers = useMemo(() => {
    const basePool = activeGroup === 'Batter' ? batters : pitchers;
    return basePool
      .filter((p) => {
        if (onlyOutliers && !isOutlier(p)) return false;
        if (selectedTeam !== 'All' && p.team !== selectedTeam) return false;
        if (activeGroup === 'Pitcher' && pitcherRole !== 'All' && p.position !== pitcherRole) {
          return false;
        }
        if (searchTerm.trim() !== '') {
          const term = searchTerm.toLowerCase();
          const matchName = p.player_name.toLowerCase().includes(term);
          const matchTeam = p.team.toLowerCase().includes(term);
          if (!matchName && !matchTeam) return false;
        }
        return true;
      })
      .sort((a, b) => {
        const valA = (a[sortBy] as number) ?? 0;
        const valB = (b[sortBy] as number) ?? 0;
        return sortOrder === 'desc' ? valB - valA : valA - valB;
      });
  }, [
    isOutlier,
    activeGroup,
    batters,
    pitchers,
    onlyOutliers,
    selectedTeam,
    pitcherRole,
    searchTerm,
    sortBy,
    sortOrder,
  ]);

  const handleExportCsv = () => {
    exportToCsv(
      filteredPlayers as unknown as Record<string, unknown>[],
      [
        { key: 'player_name', label: 'Player' },
        { key: 'team', label: 'Club' },
        { key: 'position', label: 'Position' },
        { key: 'proj_workload', label: activeGroup === 'Batter' ? 'Proj PA' : 'Proj IP' },
        { key: 'park_factor', label: 'Park Factor' },
        { key: 'stat1_raw', label: activeGroup === 'Batter' ? 'Raw wOBA' : 'Raw xFIP' },
        { key: 'stat1_pooled', label: activeGroup === 'Batter' ? 'Pooled wOBA' : 'Pooled xFIP' },
        { key: 'stat2_pooled', label: activeGroup === 'Batter' ? 'Pooled ISO' : 'Marcel ERA' },
        { key: 'k_pct_pooled', label: 'K%' },
        { key: 'bb_pct_pooled', label: 'BB%' },
        { key: 'composite_zscore', label: 'Z-Score' },
        { key: 'is_outlier', label: 'Outlier' },
      ],
      `${activeGroup.toLowerCase()}-projections`
    );
  };

  const handleSort = (field: keyof PlayerProjection) => {
    if (sortBy === field) {
      setSortOrder(sortOrder === 'asc' ? 'desc' : 'asc');
    } else {
      setSortBy(field);
      // Lower is better for Pitcher xFIP / ERA
      if (
        activeGroup === 'Pitcher' &&
        (field === 'stat1_pooled' || field === 'stat1_raw' || field === 'stat2_pooled')
      ) {
        setSortOrder('asc');
      } else {
        setSortOrder('desc');
      }
    }
  };

  return (
    <div className="space-y-6">
      {/* Top-Level Batter / Pitcher Group Toggle */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 bg-surface-raised/90 border border-slate-800 rounded-xl p-3 shadow-lg">
        <div className="inline-flex rounded-xl bg-surface p-1 border border-slate-800">
          <button
            type="button"
            onClick={() => handleGroupSwitch('Batter')}
            className={`flex items-center gap-2.5 px-5 py-2.5 rounded-lg text-sm font-bold transition-all ${
              activeGroup === 'Batter'
                ? 'bg-accent-600 text-fo-on-accent shadow-lg shadow-accent-600/30'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            <Zap className="w-4 h-4" />
            <span>MLB Batters</span>
            <span
              className={`text-xs font-mono px-2 py-0.5 rounded-full ${
                activeGroup === 'Batter'
                  ? 'border border-current text-fo-on-accent'
                  : 'bg-slate-800 text-slate-400'
              }`}
            >
              {batters.length} Hitters
            </span>
          </button>

          <button
            type="button"
            onClick={() => handleGroupSwitch('Pitcher')}
            className={`flex items-center gap-2.5 px-5 py-2.5 rounded-lg text-sm font-bold transition-all ${
              activeGroup === 'Pitcher'
                ? 'bg-accent-600 text-fo-on-accent shadow-lg shadow-accent-600/30'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            <Shield className="w-4 h-4" />
            <span>MLB Pitchers (SP & RP)</span>
            <span
              className={`text-xs font-mono px-2 py-0.5 rounded-full ${
                activeGroup === 'Pitcher'
                  ? 'border border-current text-fo-on-accent'
                  : 'bg-slate-800 text-slate-400'
              }`}
            >
              {pitchers.length} Arms
            </span>
          </button>
        </div>

        <div className="text-xs text-slate-400 px-2">
          {activeGroup === 'Batter' ? (
            <span>
              Showing <strong className="text-white">Empirical Bayes Pooled wOBA / ISO</strong> &{' '}
              <strong className="text-amber-400">Marcel 5/4/3 HR / OBP</strong> projections
            </span>
          ) : (
            <span>
              Showing <strong className="text-white">Empirical Bayes Pooled xFIP / K%</strong>,{' '}
              <strong className="text-sky-400">Starter rGS</strong> &{' '}
              <strong className="text-amber-400">Marcel ERA / SO</strong> projections
            </span>
          )}
        </div>
      </div>

      {/* Overview KPI Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-amber-500/10 text-amber-400 rounded-lg">
            <UserCheck className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">
              Active {activeGroup} Pool
            </div>
            <div className="text-2xl font-bold text-white">
              {activeGroup === 'Batter' ? `${batters.length} Hitters` : `${pitchers.length} Pitchers`}
            </div>
            <div className="text-xs text-slate-400">
              {activeGroup === 'Batter'
                ? 'Park-neutralized wOBA & ISO'
                : 'SP & RP xFIP, K% & rGS tracked'}
            </div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-rose-500/10 text-rose-400 rounded-lg">
            <AlertTriangle className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">
              Statistical Outliers (|z| ≥ 2.0)
            </div>
            <div className="text-2xl font-bold text-rose-400">{outlierCount} Players</div>
            <div className="text-xs text-slate-400">
              {scored
                ? `Projected ${activeGroup === 'Batter' ? 'wOBA' : 'xFIP'}, within the position group`
                : 'Post-shrinkage 95th-percentile tails'}
            </div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-indigo-500/10 text-indigo-400 rounded-lg">
            <Sparkles className="w-6 h-6" />
          </div>
          <div className="min-w-0">
            <div className="text-xs text-slate-400 uppercase font-semibold">
              {activeGroup === 'Batter' ? 'Top Pooled Batter' : 'Top Pooled Starter'}
            </div>
            <div className="text-base font-bold text-white truncate">
              {activeGroup === 'Batter'
                ? topBatter && (
                    <>
                      <PlayerName id={topBatter.player_id} name={topBatter.player_name} /> ({topBatter.team})
                    </>
                  )
                : topPitcher && (
                    <>
                      <PlayerName id={topPitcher.player_id} name={topPitcher.player_name} /> ({topPitcher.team})
                    </>
                  )}
            </div>
            <div className="text-xs text-slate-400 font-mono">
              {activeGroup === 'Batter'
                ? `.${Math.round((topBatter?.stat1_pooled ?? 0.32) * 1000)} wOBA • ${topBatter?.count1_val} Proj HR`
                : `${topPitcher?.stat1_pooled.toFixed(2)} xFIP • ${topPitcher?.k_pct_pooled.toFixed(1)}% K`}
            </div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-emerald-500/10 text-emerald-400 rounded-lg">
            <Filter className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Filter Matches</div>
            <div className="text-2xl font-bold text-emerald-400">
              {filteredPlayers.length} {activeGroup}s
            </div>
            <div className="text-xs text-slate-400">Matching active query criteria</div>
          </div>
        </div>
      </div>

      {/* Control Panel: Search, Filters, Stat Mode */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 flex flex-wrap items-center justify-between gap-4">
        <div className="flex flex-wrap items-center gap-3 flex-1 min-w-[280px]">
          {/* Search Input */}
          <div className="relative flex-1 min-w-[200px]">
            <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              placeholder={`Search ${activeGroup.toLowerCase()} name or club...`}
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
              className="w-full bg-surface border border-slate-800 text-sm text-slate-200 rounded-lg pl-9 pr-3 py-1.5 focus:outline-none focus:border-indigo-500"
            />
          </div>

          {/* Team filter */}
          <select aria-label="Filter by club"
            value={selectedTeam}
            onChange={(e) => setSelectedTeam(e.target.value)}
            className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500"
          >
            <option value="All">All 30 Clubs</option>
            {/* My Teams (front-office#316): followed clubs first; unchanged when none. */}
            <TeamOptions
              items={teams}
              teamOf={(t) => t}
              renderOption={(t) => (
                <option key={t} value={t}>
                  {t}
                </option>
              )}
            />
          </select>

          {/* Pitcher Role filter (shown whenPitchers tab is active) */}
          {activeGroup === 'Pitcher' && (
            <select aria-label="Pitcher role"
              value={pitcherRole}
              onChange={(e) => setPitcherRole(e.target.value as 'All' | 'SP' | 'RP')}
              className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500"
            >
              <option value="All">All Roles (SP + RP)</option>
              <option value="SP">Starting Pitchers (SP)</option>
              <option value="RP">Relief Pitchers (RP)</option>
            </select>
          )}

          {/* Outlier filter toggle */}
          <button
            onClick={() => setOnlyOutliers(!onlyOutliers)}
            className={`flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold border transition-all ${
              onlyOutliers
                ? 'bg-rose-500/20 text-rose-300 border-rose-500/40 shadow-sm'
                : 'bg-surface text-slate-400 border-slate-800 hover:text-white'
            }`}
          >
            <AlertTriangle className="w-3.5 h-3.5" />
            <span>Outliers Only (|z| ≥ 2.0)</span>
          </button>
        </div>

        {/* Empirical Bayes Pooled Rates vs Marcel Counting Totals Toggle */}
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={handleExportCsv}
            title="Export CSV"
            aria-label="Export table as CSV"
            data-export-exclude
            className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
          <span className="text-xs text-slate-400 font-medium">Projection Engine:</span>
          <div className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
            <button
              onClick={() => {
                setStatMode('pooled_rates');
                setSortBy('stat1_pooled');
                setSortOrder(activeGroup === 'Batter' ? 'desc' : 'asc');
              }}
              className={`px-3 py-1 text-xs font-semibold rounded-md transition-all ${
                statMode === 'pooled_rates'
                  ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              Empirical Bayes Rates
            </button>
            <button
              onClick={() => {
                setStatMode('marcel_totals');
                setSortBy('count1_val');
                setSortOrder('desc');
              }}
              className={`px-3 py-1 text-xs font-semibold rounded-md transition-all ${
                statMode === 'marcel_totals'
                  ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              Marcel Counting Totals
            </button>
          </div>
        </div>
      </div>

      {scored && (
        <p data-testid="players-score-note" className="text-[11px] text-slate-400">
          The small figure beside a projected value is its{' '}
          {view === 'z' ? 'z-score' : 'percentile'} among {positionGroupsText(activeGroup)}
          {ssBlock ? `, ${ssBlock.season}` : ''}, labelled projected. Open it for the{' '}
          {view === 'z' ? 'percentile' : 'z-score'}, the league line and the outlier note (|z| ≥ 2). Raw xFIP / wOBA and
          Bayes shrinkage are not ranked.{' '}
          <a href={`${BASE_PATH}/methodology/#percentiles`} className="text-sky-400 hover:text-sky-300 underline underline-offset-2">
            How percentiles work
          </a>
        </p>
      )}

      {/* Player Projections Table */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-xl relative">
        <div className="overflow-x-auto" ref={tableScrollRef} onScroll={handleTableScroll}>
          <table className="w-full text-left border-collapse">
            <thead>
              <tr className="border-b border-slate-800 bg-surface/90 text-[11px] font-bold uppercase tracking-wider text-slate-400">
                <th className="py-3.5 px-4 sticky left-0 z-20 bg-surface border-r border-slate-800">Player</th>
                <th className="py-3.5 px-3 text-center hidden sm:table-cell">Spatial Map</th>
                <th className="py-3.5 px-3">Club / Role</th>
                <th
                  aria-sort={sortBy === 'proj_workload' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                  tabIndex={0}
                  onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('proj_workload'); } }}
                  onClick={() => handleSort('proj_workload')}
                  className="py-3.5 px-3 text-right cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>{activeGroup === 'Batter' ? 'Proj PA' : 'Proj IP'}</span>
                    <ArrowUpDown className="w-3 h-3 opacity-50" />
                  </div>
                </th>
                <th
                  aria-sort={sortBy === 'park_factor' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                  tabIndex={0}
                  onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('park_factor'); } }}
                  onClick={() => handleSort('park_factor')}
                  className="py-3.5 px-3 text-right cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>Park Factor</span>
                    <ArrowUpDown className="w-3 h-3 opacity-50" />
                  </div>
                </th>

                {statMode === 'pooled_rates' ? (
                  <>
                    <th
                      aria-sort={sortBy === 'stat1_raw' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('stat1_raw'); } }}
                      onClick={() => handleSort('stat1_raw')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>{activeGroup === 'Batter' ? 'Raw wOBA' : 'Raw xFIP'}</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'stat1_pooled' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('stat1_pooled'); } }}
                      onClick={() => handleSort('stat1_pooled')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white text-indigo-300"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>{activeGroup === 'Batter' ? 'Pooled wOBA' : 'Pooled xFIP'}</span>
                        <ArrowUpDown className="w-3 h-3 opacity-70" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'stat2_pooled' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('stat2_pooled'); } }}
                      onClick={() => handleSort('stat2_pooled')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>{activeGroup === 'Batter' ? 'Pooled ISO' : 'Marcel ERA'}</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'k_pct_pooled' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('k_pct_pooled'); } }}
                      onClick={() => handleSort('k_pct_pooled')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>K% / BB%</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'stat1_shrinkage' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('stat1_shrinkage'); } }}
                      onClick={() => handleSort('stat1_shrinkage')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>Bayes Shrink</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                  </>
                ) : (
                  <>
                    <th
                      aria-sort={sortBy === 'count1_val' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('count1_val'); } }}
                      onClick={() => handleSort('count1_val')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white text-amber-300"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>{activeGroup === 'Batter' ? 'Proj HR' : 'Proj SO'}</span>
                        <ArrowUpDown className="w-3 h-3 opacity-70" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'count2_val' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('count2_val'); } }}
                      onClick={() => handleSort('count2_val')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>Proj BB</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'count3_val' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('count3_val'); } }}
                      onClick={() => handleSort('count3_val')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>{activeGroup === 'Batter' ? 'Proj SO' : 'Proj K/9'}</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'stat3_val' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('stat3_val'); } }}
                      onClick={() => handleSort('stat3_val')}
                      className="py-3.5 px-3 text-right cursor-pointer hover:text-white"
                    >
                      <div className="flex items-center justify-end gap-1">
                        <span>{activeGroup === 'Batter' ? 'Proj OBP' : 'Starter rGS'}</span>
                        <ArrowUpDown className="w-3 h-3 opacity-50" />
                      </div>
                    </th>
                    <th className="py-3.5 px-3 text-center">10th – 90th Quantile</th>
                  </>
                )}

                {!scored && (
                <th
                  aria-sort={sortBy === 'composite_zscore' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                  tabIndex={0}
                  onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('composite_zscore'); } }}
                  onClick={() => handleSort('composite_zscore')}
                  className="py-3.5 px-4 text-right cursor-pointer hover:text-white"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>Z-Score / Outlier</span>
                    <ArrowUpDown className="w-3 h-3 opacity-50" />
                  </div>
                </th>
                )}
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-sm">
              {filteredPlayers.slice(0, 150).map((p) => {
                const isExpanded = activePlayerId === p.player_id;
                return (
                  <React.Fragment key={p.player_id}>
                    <tr
                      data-testid="players-row"
                      data-player-id={p.player_id}
                      onClick={() => openPlayer(p.player_id)}
                      className={`hover:bg-slate-800/40 transition-colors cursor-pointer ${
                        isExpanded ? 'bg-indigo-950/25 border-l-2 border-indigo-500' : ''
                      }`}
                    >
                      <td
                        className={`py-3 px-4 sticky left-0 z-10 border-r border-slate-800 ${
                          isExpanded ? 'bg-indigo-950/25' : 'bg-surface-raised'
                        }`}
                      >
                        <div className="font-bold text-white flex items-center gap-1.5">
                          <PlayerName id={p.player_id} name={p.player_name} />
                          {spatialIndex[p.player_id]?.is_statcast_tracked && (
                            <span
                              className="w-1.5 h-1.5 rounded-full bg-emerald-400 shrink-0"
                              title="Verified Statcast Tracked"
                            />
                          )}
                        </div>
                        <div className="text-[11px] text-slate-400 font-mono">
                          Age {p.age} • Obs {p.observed_workload}{' '}
                          {p.player_type === 'Batter' ? 'PA' : 'IP'}
                        </div>
                      </td>
                      <td className="py-3 px-3 text-center hidden sm:table-cell">
                        <button
                          type="button"
                          aria-haspopup="dialog"
                          aria-label={`${p.player_type === 'Batter' ? 'Spray chart' : 'Strike zone'} for ${p.player_name}`}
                          onClick={(e) => {
                            e.stopPropagation();
                            openPlayer(p.player_id);
                          }}
                          className={`inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-xs font-mono font-medium transition-all ${
                            isExpanded
                              ? 'bg-indigo-600 text-fo-on-accent shadow-lg shadow-indigo-600/30 font-bold'
                              : 'bg-slate-800/80 hover:bg-slate-700 text-slate-300 hover:text-white border border-slate-700/60'
                          }`}
                          title={p.player_type === 'Batter' ? 'View Hit Spray Chart' : 'View Strike Zone Pitches'}
                        >
                          {p.player_type === 'Batter' ? (
                            <Compass className="w-3.5 h-3.5 text-emerald-400" />
                          ) : (
                            <Crosshair className="w-3.5 h-3.5 text-indigo-400" />
                          )}
                          <span>{p.player_type === 'Batter' ? 'Spray' : 'Zone'}</span>
                          <ChevronRight className="w-3.5 h-3.5 opacity-60" />
                        </button>
                      </td>
                      <td className="py-3 px-3">
                        <div className="flex items-center gap-2">
                          <TeamLogo team={p.team} size="xs" />
                          <span className="font-mono text-xs font-semibold text-slate-200">
                            <TeamLink team={p.team}>{p.team}</TeamLink>
                          </span>
                          <span
                            className={`text-[11px] sm:text-[10px] font-mono px-1.5 py-0.2 rounded ${
                              p.position === 'B'
                                ? 'bg-indigo-500/15 text-indigo-300'
                                : p.position === 'SP'
                                ? 'bg-emerald-500/15 text-emerald-300'
                                : 'bg-amber-500/15 text-amber-300'
                            }`}
                          >
                            {p.position}
                          </span>
                        </div>
                      </td>
                      <td className="py-3 px-3 text-right font-mono text-slate-200 hidden sm:table-cell">
                        {p.proj_workload}
                      </td>
                      <td className="py-3 px-3 text-right font-mono text-xs text-slate-400 hidden sm:table-cell">
                        {p.park_factor.toFixed(3)}
                      </td>

                      {statMode === 'pooled_rates' ? (
                        <>
                          <td className="py-3 px-3 text-right font-mono text-slate-400">
                            {p.player_type === 'Batter'
                              ? `.${Math.round(p.stat1_raw * 1000).toString().padStart(3, '0')}`
                              : p.stat1_raw.toFixed(2)}
                          </td>
                          <td className="py-3 px-3 text-right font-mono font-bold text-indigo-300 bg-indigo-950/20">
                            <div>
                              {scoreOr(
                                p,
                                'stat1_pooled',
                                p.player_type === 'Batter'
                                  ? `.${Math.round(p.stat1_pooled * 1000).toString().padStart(3, '0')}`
                                  : p.stat1_pooled.toFixed(2),
                              )}
                            </div>
                            <div className="text-[11px] sm:text-[10px] text-slate-400 font-normal">
                              [{p.stat1_p10.toFixed(p.player_type === 'Batter' ? 3 : 2)}–
                              {p.stat1_p90.toFixed(p.player_type === 'Batter' ? 3 : 2)}]
                            </div>
                          </td>
                          <td className="py-3 px-3 text-right font-mono text-slate-200">
                            {scoreOr(
                              p,
                              'stat2_pooled',
                              p.player_type === 'Batter'
                                ? `.${Math.round(p.stat2_pooled * 1000).toString().padStart(3, '0')}`
                                : p.stat2_pooled.toFixed(2),
                            )}
                          </td>
                          <td className="py-3 px-3 text-right font-mono text-xs text-slate-300">
                            <span>{scoreOr(p, 'k_pct_pooled', `${p.k_pct_pooled.toFixed(1)}%`)}</span>
                            <span className="text-slate-400 mx-1">/</span>
                            <span>{scoreOr(p, 'bb_pct_pooled', `${p.bb_pct_pooled.toFixed(1)}%`)}</span>
                          </td>
                          <td className="py-3 px-3 text-right font-mono text-xs text-amber-400">
                            {p.stat1_shrinkage.toFixed(1)}%
                          </td>
                        </>
                      ) : (
                        <>
                          <td className="py-3 px-3 text-right font-mono font-bold text-amber-300 bg-amber-950/15">
                            {scoreOr(p, 'count1_val', <>{p.count1_val} {p.count1_label}</>)}
                          </td>
                          <td className="py-3 px-3 text-right font-mono text-slate-200">
                            {scoreOr(p, 'count2_val', p.count2_val)}
                          </td>
                          <td className="py-3 px-3 text-right font-mono text-slate-200">
                            {scoreOr(p, 'count3_val', p.count3_val)}
                          </td>
                          <td className="py-3 px-3 text-right font-mono text-sky-300 font-semibold">
                            {scoreOr(
                              p,
                              'stat3_val',
                              p.player_type === 'Batter'
                                ? `.${Math.round(p.stat3_val * 1000).toString().padStart(3, '0')}`
                                : p.stat3_val.toFixed(1),
                            )}
                          </td>
                          <td className="py-3 px-3 text-center font-mono text-xs text-slate-300">
                            {p.count1_p10} – <strong className="text-white">{p.count1_p50}</strong> –{' '}
                            {p.count1_p90} {p.count1_label}
                          </td>
                        </>
                      )}

                      {!scored && (
                      <td className="py-3 px-4 text-right font-mono">
                        <div className="flex items-center justify-end gap-2">
                          <span
                            className={`text-xs font-bold ${
                              p.composite_zscore >= 1.5
                                ? 'text-emerald-400'
                                : p.composite_zscore <= -1.5
                                ? 'text-rose-400'
                                : 'text-slate-300'
                            }`}
                          >
                            {p.composite_zscore > 0
                              ? `+${p.composite_zscore.toFixed(2)}σ`
                              : `${p.composite_zscore.toFixed(2)}σ`}
                          </span>
                          {p.is_outlier && (
                            <span className="px-1.5 py-0.5 text-[11px] sm:text-[10px] rounded bg-rose-500/20 text-rose-300 border border-rose-500/30 font-bold">
                              OUTLIER
                            </span>
                          )}
                        </div>
                      </td>
                      )}
                    </tr>

                  </React.Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
        {showScrollHint && (
          <div
            className="pointer-events-none absolute top-0 right-0 bottom-0 w-10 bg-gradient-to-l from-surface-raised to-transparent transition-opacity"
            aria-hidden="true"
          />
        )}
        {isLoadingFullRoster && (
          // The text stays still at the muted text colour (4.5:1 in every theme);
          // only the dot pulses. Pulsing the whole status faded its text to about
          // 3:1 while the roster loaded (MLB-Analytics#269).
          <div role="status" aria-live="polite" className="p-3 bg-surface/80 border-t border-slate-800 text-center text-xs text-fo-muted font-mono">
            <span aria-hidden="true" className="mr-2 inline-block h-1.5 w-1.5 rounded-full bg-current align-middle motion-safe:animate-pulse" />
            Loading full {activeGroup === 'Batter' ? 'batter' : 'pitcher'} roster…
          </div>
        )}
        {!isLoadingFullRoster && filteredPlayers.length > 150 && (
          <div className="p-3 bg-surface/80 border-t border-slate-800 text-center text-xs text-slate-400 font-mono">
            Showing top 150 of {filteredPlayers.length} matching {activeGroup.toLowerCase()}s — use search or club filter to narrow further.
          </div>
        )}
      </div>
    </div>
  );
};
