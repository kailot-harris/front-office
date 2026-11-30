'use client';

import React, { useState, useMemo, useRef, useCallback, useEffect } from 'react';
import { PlayerProjection } from '@/lib/types';
import { Search, AlertTriangle, ArrowUpDown, Filter, Sparkles, UserCheck, Crosshair, ChevronUp, Download } from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { InlinePlayerShotCard } from '@/components/InlinePlayerShotCard';
import { exportToCsv } from '@/lib/exportToCsv';

interface PlayersClientProps {
  players: PlayerProjection[];
}

export const PlayersClient: React.FC<PlayersClientProps> = ({ players }) => {
  const [searchTerm, setSearchTerm] = useState('');
  const [selectedTeam, setSelectedTeam] = useState<string>('All');
  const [selectedPosition, setSelectedPosition] = useState<string>('All');
  const [onlyOutliers, setOnlyOutliers] = useState<boolean>(false);
  const [statMode, setStatMode] = useState<'per_game' | 'totals'>('per_game');
  const [sortBy, setSortBy] = useState<keyof PlayerProjection>('proj_pts');
  const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('desc');
  const [expandedPlayerId, setExpandedPlayerId] = useState<string | null>(null);

  // #118: at narrow viewports most of this table's 12 columns are off-screen
  // with nothing to signal that. The first (Player) column is pinned via
  // `sticky left-0`, and this scroll-fade hint on the right edge disappears
  // once the container is scrolled to its end so it never looks "stuck".
  const scrollContainerRef = useRef<HTMLDivElement>(null);
  const [showScrollHint, setShowScrollHint] = useState(true);

  const updateScrollHint = useCallback(() => {
    const el = scrollContainerRef.current;
    if (!el) return;
    const atEnd = el.scrollLeft + el.clientWidth >= el.scrollWidth - 4;
    setShowScrollHint(el.scrollWidth > el.clientWidth && !atEnd);
  }, []);

  const teams = useMemo(() => {
    const set = new Set(players.map((p) => p.team));
    return Array.from(set).sort();
  }, [players]);

  const outlierCount = useMemo(() => {
    return players.filter((p) => p.is_outlier).length;
  }, [players]);

  const filteredPlayers = useMemo(() => {
    return players
      .filter((p) => {
        if (onlyOutliers && !p.is_outlier) return false;
        if (selectedTeam !== 'All' && p.team !== selectedTeam) return false;
        if (selectedPosition !== 'All' && p.position !== selectedPosition) return false;
        if (searchTerm.trim() !== '') {
          const term = searchTerm.toLowerCase();
          const matchName = p.player_name.toLowerCase().includes(term);
          const matchTeam = p.team.toLowerCase().includes(term);
          if (!matchName && !matchTeam) return false;
        }
        return true;
      })
      .sort((a, b) => {
        const valA = a[sortBy] as number;
        const valB = b[sortBy] as number;
        return sortOrder === 'desc' ? valB - valA : valA - valB;
      });
  }, [players, onlyOutliers, selectedTeam, selectedPosition, searchTerm, sortBy, sortOrder]);

  useEffect(() => {
    updateScrollHint();
  }, [updateScrollHint, filteredPlayers.length, statMode]);

  const handleExportCsv = () => {
    exportToCsv(
      filteredPlayers as unknown as Record<string, unknown>[],
      [
        { key: 'player_name', label: 'Player' },
        { key: 'team', label: 'Team' },
        { key: 'position', label: 'Pos' },
        { key: 'proj_games', label: 'Games' },
        { key: 'proj_mpg', label: 'MPG' },
        { key: statMode === 'per_game' ? 'proj_pts' : 'proj_pts_total', label: statMode === 'per_game' ? 'PTS/G' : 'Total PTS' },
        { key: statMode === 'per_game' ? 'proj_reb' : 'proj_reb_total', label: statMode === 'per_game' ? 'REB/G' : 'Total REB' },
        { key: statMode === 'per_game' ? 'proj_ast' : 'proj_ast_total', label: statMode === 'per_game' ? 'AST/G' : 'Total AST' },
        { key: 'pra_zscore', label: 'PRA z-score' },
      ],
      'player-projections'
    );
  };

  const handleSort = (field: keyof PlayerProjection) => {
    if (sortBy === field) {
      setSortOrder(sortOrder === 'asc' ? 'desc' : 'asc');
    } else {
      setSortBy(field);
      setSortOrder('desc');
    }
  };

  // Sortable headers: aria-sort for assistive tech, and Enter/Space to sort from the keyboard.
  const ariaSortFor = (field: keyof PlayerProjection): 'ascending' | 'descending' | 'none' =>
    sortBy === field ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none';
  const sortKeyDown = (field: keyof PlayerProjection) => (e: React.KeyboardEvent) => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      handleSort(field);
    }
  };

  return (
    <div className="space-y-6">
      {/* Overview Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-amber-500/10 text-amber-400 rounded-lg">
            <UserCheck className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Active Rotation Pool</div>
            <div className="text-2xl font-bold text-white">330 Players</div>
            <div className="text-xs text-slate-400">11 Rotation Players × 30 Teams</div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-rose-500/10 text-rose-400 rounded-lg">
            <AlertTriangle className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Statistical Outliers (|z| &gt; 2.0)</div>
            <div className="text-2xl font-bold text-rose-400">{outlierCount} Players</div>
            <div className="text-xs text-slate-400">Extreme 95th-percentile tails</div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-indigo-500/10 text-indigo-400 rounded-lg">
            <Sparkles className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Scoring Leader Projection</div>
            <div className="text-lg font-bold text-white">Luka Doncic (33.1 PPG)</div>
            <div className="text-xs text-slate-400">2,263 Proj Total Pts • 35.4 MPG</div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-emerald-500/10 text-emerald-400 rounded-lg">
            <Filter className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Filter Matches</div>
            <div className="text-2xl font-bold text-emerald-400">{filteredPlayers.length} Players</div>
            <div className="text-xs text-slate-400">Matching active criteria</div>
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
              placeholder="Search player name or team..."
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
              className="w-full bg-surface border border-slate-800 text-sm text-slate-200 rounded-lg pl-9 pr-3 py-1.5 focus:outline-none focus:border-indigo-500"
            />
          </div>

          {/* Team filter */}
          <select aria-label="Select team"
            value={selectedTeam}
            onChange={(e) => setSelectedTeam(e.target.value)}
            className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500"
          >
            <option value="All">All Teams</option>
            {teams.map((t) => (
              <option key={t} value={t}>
                {t}
              </option>
            ))}
          </select>

          {/* Position filter */}
          <select aria-label="Select position"
            value={selectedPosition}
            onChange={(e) => setSelectedPosition(e.target.value)}
            className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500"
          >
            <option value="All">All Positions</option>
            <option value="G">Guard (G)</option>
            <option value="F">Forward (F)</option>
            <option value="C">Center (C)</option>
          </select>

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
            <span>Outliers Only (|z| &gt; 2.0)</span>
          </button>
        </div>

        {/* Per-Game vs Totals Toggle */}
        <div className="flex items-center gap-2">
          <span className="text-xs text-slate-400 font-medium">Stat Mode:</span>
          <div className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
            <button
              onClick={() => {
                setStatMode('per_game');
                if (sortBy === 'proj_pts_total') setSortBy('proj_pts');
                if (sortBy === 'proj_reb_total') setSortBy('proj_reb');
                if (sortBy === 'proj_ast_total') setSortBy('proj_ast');
              }}
              className={`px-3 py-1 text-xs font-semibold rounded-md transition-all ${
                statMode === 'per_game'
                  ? 'bg-accent-600 text-white shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              Per Game
            </button>
            <button
              onClick={() => {
                setStatMode('totals');
                if (sortBy === 'proj_pts') setSortBy('proj_pts_total');
                if (sortBy === 'proj_reb') setSortBy('proj_reb_total');
                if (sortBy === 'proj_ast') setSortBy('proj_ast_total');
              }}
              className={`px-3 py-1 text-xs font-semibold rounded-md transition-all ${
                statMode === 'totals'
                  ? 'bg-accent-600 text-white shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              Season Totals
            </button>
          </div>
          <button
            type="button"
            onClick={handleExportCsv}
            title="Export CSV"
            aria-label="Export players table as CSV"
            className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      {/* Players Projections Table */}
      <div className="bg-surface-raised/70 border border-slate-800 rounded-xl overflow-hidden shadow-xl relative">
        <div
          ref={scrollContainerRef}
          onScroll={updateScrollHint}
          className="overflow-x-auto"
        >
          <table className="w-full text-left text-sm border-collapse">
            <thead>
              <tr className="bg-surface/80 border-b border-slate-800 text-slate-400 text-xs">
                <th className="py-3 px-4 w-12 text-center hidden sm:table-cell">Rank</th>
                <th className="py-3 px-4 sticky left-0 z-10 bg-surface border-r border-slate-800">Player</th>
                <th className="py-3 px-3 text-center">Team</th>
                <th className="py-3 px-3 text-center hidden sm:table-cell">Pos</th>
                <th
                  onClick={() => handleSort('proj_games')}
                  aria-sort={ariaSortFor('proj_games')}
                  tabIndex={0}
                  onKeyDown={sortKeyDown('proj_games')}
                  className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-center gap-1">
                    <span>Games</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  onClick={() => handleSort('proj_mpg')}
                  aria-sort={ariaSortFor('proj_mpg')}
                  tabIndex={0}
                  onKeyDown={sortKeyDown('proj_mpg')}
                  className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-center gap-1">
                    <span>MPG</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  onClick={() =>
                    handleSort(statMode === 'per_game' ? 'proj_pts' : 'proj_pts_total')
                  }
                  className="py-3 px-4 text-right cursor-pointer hover:text-white"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>{statMode === 'per_game' ? 'PTS/G' : 'Total PTS'}</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  onClick={() =>
                    handleSort(statMode === 'per_game' ? 'proj_reb' : 'proj_reb_total')
                  }
                  className="py-3 px-4 text-right cursor-pointer hover:text-white"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>{statMode === 'per_game' ? 'REB/G' : 'Total REB'}</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  onClick={() =>
                    handleSort(statMode === 'per_game' ? 'proj_ast' : 'proj_ast_total')
                  }
                  className="py-3 px-4 text-right cursor-pointer hover:text-white"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>{statMode === 'per_game' ? 'AST/G' : 'Total AST'}</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  onClick={() => handleSort('pra_zscore')}
                  aria-sort={ariaSortFor('pra_zscore')}
                  tabIndex={0}
                  onKeyDown={sortKeyDown('pra_zscore')}
                  className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-center gap-1">
                    <span>PRA z-score</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th className="py-3 px-4 text-center hidden sm:table-cell">Status / Outlier</th>
                <th className="py-3 px-4 text-center">Shot Telemetry</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 font-sans">
              {filteredPlayers.flatMap((player, idx) => {
                const isOutlier = player.is_outlier;
                // player_id is null when the player is not matched to the roster
                // cache (#283); the row still needs a stable key.
                const rowKey = player.player_id ?? `${player.team}:${player.player_name}`;
                const isExpanded = expandedPlayerId === rowKey;
                const ptsDisplay =
                  statMode === 'per_game' ? player.proj_pts.toFixed(1) : player.proj_pts_total.toFixed(0);
                const rebDisplay =
                  statMode === 'per_game' ? player.proj_reb.toFixed(1) : player.proj_reb_total.toFixed(0);
                const astDisplay =
                  statMode === 'per_game' ? player.proj_ast.toFixed(1) : player.proj_ast_total.toFixed(0);

                const playerRow = (
                  <tr
                    key={rowKey}
                    className={`hover:bg-slate-800/40 transition-colors text-slate-200 ${
                      isExpanded
                        ? 'bg-accent-950/30 border-l-4 border-accent-500'
                        : isOutlier
                        ? 'bg-rose-950/10'
                        : ''
                    }`}
                  >
                    <td className="py-3 px-4 text-center text-xs font-mono text-slate-500 hidden sm:table-cell">
                      {idx + 1}
                    </td>
                    <td
                      className="py-3 px-4 cursor-pointer group sticky left-0 z-10 bg-surface-raised border-r border-slate-800"
                      onClick={() =>
                        setExpandedPlayerId((prev) => (prev === rowKey ? null : rowKey))
                      }
                    >
                      <div className="font-semibold text-white group-hover:text-indigo-300 transition-colors flex items-center gap-2">
                        <span>{player.player_name}</span>
                        {isOutlier && (
                          <span
                            title="Statistical Outlier (|z| > 2.0)"
                            className="inline-flex items-center px-1.5 py-0.5 rounded text-[11px] sm:text-[10px] font-bold bg-rose-500/20 text-rose-300 border border-rose-500/30"
                          >
                            OUTLIER
                          </span>
                        )}
                        <span className="text-[11px] sm:text-[10px] text-slate-500 opacity-0 group-hover:opacity-100 transition-opacity">
                          (click to {isExpanded ? 'close' : 'view'} shots)
                        </span>
                      </div>
                      <div className="text-[11px] text-slate-400 font-mono">
                        p10-p90 PTS: {player.pts_p10.toFixed(1)} - {player.pts_p90.toFixed(1)}
                      </div>
                    </td>
                    <td className="py-3 px-3 text-center">
                      <div className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded bg-surface/80 border border-slate-800">
                        <TeamLogo team={player.team} size="xs" />
                        <span className="font-mono font-bold text-xs text-amber-400">{player.team}</span>
                      </div>
                    </td>
                    <td className="py-3 px-3 text-center text-xs font-semibold text-slate-300 hidden sm:table-cell">
                      {player.position ?? (
                        <span className="text-slate-500 italic font-normal" title="Position not available: player not matched to the roster cache">
                          not available
                        </span>
                      )}
                    </td>
                    <td className="py-3 px-3 text-center font-mono text-xs text-slate-300 hidden sm:table-cell">
                      {player.proj_games.toFixed(1)}
                    </td>
                    <td className="py-3 px-3 text-center font-mono text-xs text-slate-300 hidden sm:table-cell">
                      {player.proj_mpg.toFixed(1)}
                    </td>
                    <td className="py-3 px-4 text-right font-mono font-bold text-white text-sm">
                      {ptsDisplay}
                    </td>
                    <td className="py-3 px-4 text-right font-mono font-medium text-slate-300 text-sm">
                      {rebDisplay}
                    </td>
                    <td className="py-3 px-4 text-right font-mono font-medium text-slate-300 text-sm">
                      {astDisplay}
                    </td>
                    <td className="py-3 px-3 text-center font-mono text-xs hidden sm:table-cell">
                      <span
                        className={`font-semibold ${
                          player.pra_zscore > 2.0
                            ? 'text-rose-400'
                            : player.pra_zscore > 1.0
                            ? 'text-amber-400'
                            : player.pra_zscore < -1.0
                            ? 'text-slate-500'
                            : 'text-slate-300'
                        }`}
                      >
                        {player.pra_zscore > 0 ? `+${player.pra_zscore.toFixed(2)}` : player.pra_zscore.toFixed(2)}
                      </span>
                    </td>
                    <td className="py-3 px-4 text-center hidden sm:table-cell">
                      {isOutlier ? (
                        <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-bold bg-rose-500/20 text-rose-300 border border-rose-500/30">
                          <AlertTriangle className="w-3 h-3" />
                          <span>|z| &gt; 2.0</span>
                        </span>
                      ) : (
                        <span className="text-xs text-slate-500">Normal</span>
                      )}
                    </td>
                    <td className="py-3 px-4 text-center">
                      <button
                        type="button"
                        onClick={(e) => {
                          e.preventDefault();
                          e.stopPropagation();
                          setExpandedPlayerId((prev) => (prev === rowKey ? null : rowKey));
                        }}
                        className={`inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-xs font-semibold transition-all shadow-sm ${
                          isExpanded
                            ? 'bg-accent-600 text-white shadow-accent-600/30'
                            : 'bg-accent-600/20 text-indigo-300 border border-accent-500/30 hover:bg-accent-600 hover:text-white'
                        }`}
                      >
                        {isExpanded ? (
                          <>
                            <ChevronUp className="w-3.5 h-3.5" />
                            <span>Close</span>
                          </>
                        ) : (
                          <>
                            <Crosshair className="w-3.5 h-3.5 text-indigo-400" />
                            <span>Hot Zones</span>
                          </>
                        )}
                      </button>
                    </td>
                  </tr>
                );

                if (!isExpanded) {
                  return [playerRow];
                }

                const expandedRow = (
                  <tr key={`${rowKey}-expanded`} className="bg-surface/80 border-b border-indigo-500/40">
                    <td colSpan={12} className="p-3 sm:p-5">
                      {player.player_id ? (
                        <InlinePlayerShotCard
                          playerId={player.player_id}
                          playerName={player.player_name}
                          playerTeam={player.team}
                          onClose={() => setExpandedPlayerId(null)}
                        />
                      ) : (
                        <p className="text-xs text-slate-400">
                          Shot data not available: {player.player_name} is not matched to the roster cache, so there is no player id.
                        </p>
                      )}
                    </td>
                  </tr>
                );

                return [playerRow, expandedRow];
              })}
            </tbody>
          </table>
        </div>
        {showScrollHint && (
          <div
            aria-hidden="true"
            className="pointer-events-none absolute top-0 right-0 bottom-0 w-10 bg-gradient-to-l from-surface-raised to-transparent sm:hidden"
          />
        )}
      </div>
    </div>
  );
};
