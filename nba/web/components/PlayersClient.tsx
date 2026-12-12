'use client';

import React, { useState, useMemo, useRef, useCallback, useEffect } from 'react';
import { PlayerProjection, StandardScoresBlock } from '@/lib/types';
import { Search, ArrowUpDown, Diamond, Filter, Sparkles, UserCheck, Download } from 'lucide-react';
import {
  FO_PERCENTILE_CELL_CSS,
  FO_SS_TOOLTIP_CSS,
  OutlierMarker,
  formatStatValue,
  percentileOrdinal,
  showsOutlierMarker,
  standardScoreDisplay,
  type StandardScoreData,
} from '@/components/fo-shared';
import {
  compareNullsLast,
  isProjectionPraOutlier,
  rawOutlierMarker,
  positionHeaderLabel,
  praScoreSortValue,
  projectionScore,
} from '@/lib/standardScoreDisplay';
import {
  ScoreCell,
  ZScoreCellText,
  showsZ,
  useNearViewport,
  useScoreView,
  type ScoreView,
} from '@/components/fo-shared/ScoreViewContext';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { exportToCsv } from '@/lib/exportToCsv';
import { followedFirst, useFollowedNba } from '@/lib/myTeams';
import { useProgressiveRows } from '@/lib/useProgressiveRows';
import { ProgressiveSentinelRow } from '@/components/ProgressiveSentinelRow';

interface PlayersClientProps {
  players: PlayerProjection[];
  /**
   * ZS-1 block for the projections (projections_season_players.standard_scores.json,
   * front-office#383), read at build time. Without it the PRA column shows the value only
   * and no player is marked as an outlier.
   */
  scores?: StandardScoresBlock | null;
}

/**
 * Sort keys: the file's numeric fields, plus `pra_view`, the PRA column of the current
 * view: pra_zscore in the raw view (as before), the PRA position percentile in the
 * percentile view and the PRA position z in the z view (nulls last in both).
 */
type SortKey = keyof PlayerProjection | 'pra_view';

/**
 * The PRA cell of the percentile and z views, deferred until its row is near the viewport.
 *
 * Each shared PercentileCell carries its own <style> blocks and a tooltip; 330 of them on
 * first paint made /players about 1.5 MB heavier and its style recalculation several
 * seconds slower. Rows far from the viewport (and the prerendered HTML) show a static
 * stand-in with the same text, classes and outlier marker (styles once, at the table);
 * a row swaps in the real cell, with its tooltip button, once it comes within 800px of
 * the viewport. Without IntersectionObserver (tests, old browsers) every cell is live.
 */
function DeferredPraCell({ data, testId, view }: { data: StandardScoreData; testId: string; view: Exclude<ScoreView, 'raw'> }) {
  // Observe the row: the cell itself can sit outside the table's horizontal scroll box.
  const { ref, live } = useNearViewport<HTMLSpanElement>('800px 0px', (el) => el.closest('tr') ?? el);

  if (live) {
    return (
      <span ref={ref}>
        <ScoreCell {...data} view={view} testId={testId} />
      </span>
    );
  }
  let state = standardScoreDisplay(data);
  if (state === 'ranked' && view === 'z' && !showsZ(data)) state = 'value';
  return (
    <span ref={ref}>
      <span className="fo-ss-cell" data-state={state} data-view={view} data-testid={testId} data-deferred="true">
        {state === 'ranked' && view === 'z' ? (
          <ZScoreCellText data={data} testId={testId} />
        ) : (
          <>
            <span className="fo-ss-value">{formatStatValue(data.value, data.digits)}</span>
            {state === 'ranked' ? (
              <>
                {' '}
                <span className="fo-ss-ordinal" data-testid={`${testId}-ordinal`}>
                  {percentileOrdinal(data.percentile)} <span className="fo-ss-sr">percentile</span>
                </span>
                {data.basis === 'projection' ? <>{' '}<span className="fo-ss-projected">projected</span></> : null}
                {showsOutlierMarker(data) ? (
                  <>
                    {' '}
                    <OutlierMarker z={data.z} peerLabel={data.peerLabel} outlierAbsZ={data.outlierAbsZ} withStyles={false} />
                  </>
                ) : null}
              </>
            ) : null}
          </>
        )}
      </span>
    </span>
  );
}

export const PlayersClient: React.FC<PlayersClientProps> = ({ players, scores = null }) => {
  const [searchTerm, setSearchTerm] = useState('');
  const [selectedTeam, setSelectedTeam] = useState<string>('All');
  const [selectedPosition, setSelectedPosition] = useState<string>('All');
  const [onlyOutliers, setOnlyOutliers] = useState<boolean>(false);
  const [statMode, setStatMode] = useState<'per_game' | 'totals'>('per_game');
  const [sortBy, setSortBy] = useState<SortKey>('proj_pts');
  const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('desc');
  // The open player lives in the shared player panel (?player=<id>, front-office#285).
  const activePlayerId = usePlayerDetail()?.activeId ?? null;
  // Raw / Percentile / z-score (ScoreViewSwitcher on the page; raw outside a provider).
  const { view, pageStyles } = useScoreView();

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
  // My Teams (front-office#313): followed teams first in the team picker.
  const isFollowed = useFollowedNba();
  const pickerTeams = followedFirst(teams, (t) => t, isFollowed);

  // Outlier set follows the view (owner, 2026-12-10). Raw: today's set (is_outlier, league
  // z on projected points, rebounds, assists or their sum, front-office#422). Percentile and z-score: projected PRA
  // |z| >= 2 within the player's position group (front-office#383).
  const outlierIds = useMemo(() => {
    return new Set(
      players.filter((p) => (view === 'raw' ? p.is_outlier : isProjectionPraOutlier(p, scores))),
    );
  }, [players, scores, view]);
  const outlierCount = outlierIds.size;
  const praHeaderLabel = positionHeaderLabel(scores?.season, 'projection');

  const filteredPlayers = useMemo(() => {
    return players
      .filter((p) => {
        if (onlyOutliers && !outlierIds.has(p)) return false;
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
        if (sortBy === 'pra_view') {
          return compareNullsLast(praScoreSortValue(a, view), praScoreSortValue(b, view), sortOrder);
        }
        const valA = a[sortBy] as number;
        const valB = b[sortBy] as number;
        return sortOrder === 'desc' ? valB - valA : valA - valB;
      });
  }, [players, onlyOutliers, outlierIds, selectedTeam, selectedPosition, searchTerm, sortBy, sortOrder, view]);

  // Draw the table's rows progressively; 330 at once made /players slow to hydrate
  // (lib/useProgressiveRows.ts). Sorting, filtering, ranks and CSV use the full list.
  const progressive = useProgressiveRows(filteredPlayers.length);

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
        ...(view === 'raw'
          ? [{ key: 'pra_zscore', label: 'PRA z-score' }]
          : [
              { key: 'proj_pra', label: 'PRA/G' },
              view === 'z'
                ? { key: 'proj_pra_z_position', label: 'PRA z-score (position)' }
                : { key: 'proj_pra_percentile_position', label: 'PRA percentile (position)' },
            ]),
      ],
      'player-projections'
    );
  };

  const handleSort = (field: SortKey) => {
    if (sortBy === field) {
      setSortOrder(sortOrder === 'asc' ? 'desc' : 'asc');
    } else {
      setSortBy(field);
      setSortOrder('desc');
    }
  };

  // Sortable headers: aria-sort for assistive tech, and Enter/Space to sort from the keyboard.
  const ariaSortFor = (field: SortKey): 'ascending' | 'descending' | 'none' =>
    sortBy === field ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none';
  const sortKeyDown = (field: SortKey) => (e: React.KeyboardEvent) => {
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
          <div className="p-3 bg-slate-500/10 text-slate-300 rounded-lg" aria-hidden="true">
            <Diamond className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Statistical Outliers (|z| ≥ 2)</div>
            <div className="text-2xl font-bold text-white" data-testid="players-outlier-count">{outlierCount} Players</div>
            <div className="text-xs text-slate-400">
              {view === 'raw'
                ? 'Projected points, rebounds, assists or their sum, against all players'
                : 'Projected PRA, against players at the same position'}
            </div>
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
            {pickerTeams.map((t) => (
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
            type="button"
            aria-pressed={onlyOutliers}
            onClick={() => setOnlyOutliers(!onlyOutliers)}
            className={`flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold border transition-all ${
              onlyOutliers
                ? 'bg-accent-600 text-white border-transparent shadow-sm'
                : 'bg-surface text-slate-400 border-slate-800 hover:text-white'
            }`}
          >
            <span>Outliers Only (|z| ≥ 2)</span>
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
          {/* Percentile and z views: one copy of the shared cell styles for the deferred
              stand-ins (DeferredPraCell). The raw view mounts no cell or tooltip, and the
              marker CSS is on the page once (ScoreViewProvider). */}
          {view !== 'raw' && (
            <style dangerouslySetInnerHTML={{ __html: FO_PERCENTILE_CELL_CSS + FO_SS_TOOLTIP_CSS }} />
          )}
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
                {view === 'raw' ? (
                  <>
                    <th
                      onClick={() => handleSort('pra_view')}
                      aria-sort={ariaSortFor('pra_view')}
                      tabIndex={0}
                      onKeyDown={sortKeyDown('pra_view')}
                      data-testid="players-pra-zscore-header"
                      className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                    >
                      <div className="flex items-center justify-center gap-1">
                        <span>PRA z-score</span>
                        <ArrowUpDown className="w-3 h-3" />
                      </div>
                    </th>
                    <th className="py-3 px-4 text-center hidden sm:table-cell">Status / Outlier</th>
                  </>
                ) : (
                  <th
                    onClick={() => handleSort('pra_view')}
                    aria-sort={ariaSortFor('pra_view')}
                    tabIndex={0}
                    onKeyDown={sortKeyDown('pra_view')}
                    title={praHeaderLabel}
                    data-testid={view === 'z' ? 'players-pra-z-header' : 'players-pra-percentile-header'}
                    className="py-3 px-3 text-left cursor-pointer hover:text-white"
                  >
                    <div className="flex items-center gap-1">
                      <span>
                        PRA/G
                        <span className="block font-normal text-[11px]" aria-hidden="true">
                          {view === 'z' ? 'projected z-score vs position' : 'projected percentile vs position'}
                        </span>
                        <span className="sr-only">: {praHeaderLabel}</span>
                      </span>
                      <ArrowUpDown className="w-3 h-3" />
                    </div>
                  </th>
                )}
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 font-sans">
              {filteredPlayers.slice(0, progressive.count).map((player, idx) => {
                // player_id is null when the player is not matched to the roster
                // cache (#283); the row still needs a stable key.
                const rowKey = player.player_id ?? `${player.team}:${player.player_name}`;
                const isOpen = activePlayerId !== null && player.player_id === activePlayerId;
                const isOutlier = outlierIds.has(player);
                const pra = projectionScore(player, scores, 'proj_pra');
                // Raw view: the marker takes the old rose pill's place, on today's rule.
                const rawMarker = view === 'raw' ? rawOutlierMarker(player) : null;
                const marker = rawMarker ? (
                  <OutlierMarker z={rawMarker.z} peerLabel={rawMarker.peerLabel} outlierAbsZ={scores?.outlier_abs_z ?? 2} withStyles={!pageStyles} />
                ) : null;
                const ptsDisplay =
                  statMode === 'per_game' ? player.proj_pts.toFixed(1) : player.proj_pts_total.toFixed(0);
                const rebDisplay =
                  statMode === 'per_game' ? player.proj_reb.toFixed(1) : player.proj_reb_total.toFixed(0);
                const astDisplay =
                  statMode === 'per_game' ? player.proj_ast.toFixed(1) : player.proj_ast_total.toFixed(0);

                return (
                  <tr
                    key={rowKey}
                    className={`hover:bg-slate-800/40 transition-colors text-slate-200 ${
                      isOpen
                        ? 'bg-accent-950/30 border-l-4 border-accent-500'
                        : isOutlier && view === 'raw'
                        ? 'bg-rose-950/10'
                        : ''
                    }`}
                  >
                    <td className="py-3 px-4 text-center text-xs font-mono text-slate-500 hidden sm:table-cell">
                      {idx + 1}
                    </td>
                    <td className="py-3 px-4 sticky left-0 z-10 bg-surface-raised border-r border-slate-800">
                      <div className="font-semibold text-white flex items-center gap-2">
                        <PlayerName id={player.player_id} name={player.player_name} className="hover:text-indigo-300" />
                        {view === 'raw' && marker}
                      </div>
                      <div className="text-[11px] text-slate-400 font-mono">
                        p10-p90 PTS: {player.pts_p10.toFixed(1)} - {player.pts_p90.toFixed(1)}
                      </div>
                    </td>
                    <td className="py-3 px-3 text-center">
                      <div className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded bg-surface/80 border border-slate-800">
                        <TeamLogo team={player.team} size="xs" />
                        <TeamLink team={player.team} className="font-mono font-bold text-xs text-amber-400">{player.team}</TeamLink>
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
                    {view === 'raw' ? (
                      <>
                        <td className="py-3 px-3 text-center font-mono text-xs hidden sm:table-cell" data-testid="players-pra-zscore-cell">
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
                        <td className="py-3 px-4 text-center hidden sm:table-cell" data-testid="players-status-cell">
                          {marker ?? <span className="text-xs text-slate-500">Normal</span>}
                        </td>
                      </>
                    ) : (
                      <td className="py-3 px-3 text-left font-mono text-xs" data-testid="players-pra-cell">
                        <DeferredPraCell key={view} data={pra} testId="players-pra" view={view} />
                      </td>
                    )}
                  </tr>
                );
              })}
              {progressive.hasMore && (
                <ProgressiveSentinelRow
                  sentinelRef={progressive.sentinelRef}
                  colSpan={view === 'raw' ? 11 : 10}
                  remaining={progressive.remaining}
                  onShowAll={progressive.showAll}
                  noun="players"
                  testId="players-more-rows"
                />
              )}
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
