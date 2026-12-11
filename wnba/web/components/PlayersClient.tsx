'use client';

import React, { useState, useMemo, useRef, useCallback, useEffect } from 'react';
import { PlayerProjection } from '@/lib/types';
import { Search, AlertTriangle, ArrowUpDown, Diamond, Filter, Sparkles, UserCheck, Download } from 'lucide-react';
import {
  FO_PERCENTILE_CELL_CSS,
  FO_SS_TOOLTIP_CSS,
  OutlierMarker,
  formatStatValue,
  percentileOrdinal,
  showsOutlierMarker,
  standardScoreDisplay,
  type StandardScoreData,
  type StandardScoresBlock,
} from '@/components/fo-shared';
import {
  compareNullsLast,
  isProjectionPraOutlier,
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
} from '@/components/ScoreViewContext';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamOptions } from '@/components/myTeams/wnbaMyTeams';
import { exportToCsv } from '@/lib/exportToCsv';
import { sortableTh } from '@/lib/a11y';
import { PlayerName } from '@/components/playerDetail/PlayerName';

interface PlayersClientProps {
  players: PlayerProjection[];
  /**
   * ZS-1 block for the projections (projections_season_players.standard_scores.json,
   * front-office#384), read at build time. Without it the PRA column of the percentile
   * and z views shows the value only and no player is marked as an outlier there.
   */
  scores?: StandardScoresBlock | null;
}

/**
 * Sort keys: the file's numeric fields, plus `pra_view`, the PRA column of the percentile
 * view (PRA position percentile) and the z view (PRA position z), nulls last in both.
 * The raw view sorts its PRA z-score column on pra_zscore, as before.
 */
type SortKey = keyof PlayerProjection | 'pra_view';

/**
 * The PRA cell of the percentile and z views, deferred until its row is near the viewport
 * (ported from NBA_analytics#475). Rows far from the viewport show a static stand-in with
 * the same text, classes and outlier marker; a row swaps in the real cell, with its
 * tooltip button, once it comes within 800px of the viewport. Without
 * IntersectionObserver (tests, old browsers) every cell is live.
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
  // Raw / Percentile / z-score (ScoreViewSwitcher on the page; raw outside a provider).
  // The raw view renders exactly what it did before the switcher (front-office#384).
  const { view } = useScoreView();

  const teams = useMemo(() => {
    const set = new Set(players.map((p) => p.team));
    return Array.from(set).sort();
  }, [players]);

  // Outlier set follows the view. Raw: today's set (is_outlier, league z on projected
  // points, rebounds or assists). Percentile and z-score: projected PRA |z| >= 2 within
  // the player's position group (front-office#384, as NBA front-office#383).
  const outlierIds = useMemo(() => {
    return new Set(
      players.filter((p) => (view === 'raw' ? p.is_outlier : isProjectionPraOutlier(p, scores))),
    );
  }, [players, scores, view]);
  const outlierCount = outlierIds.size;
  const praHeaderLabel = positionHeaderLabel(scores?.season, 'projection');

  const topScorer = useMemo(() => {
    return [...players].sort((a, b) => b.proj_pts - a.proj_pts)[0];
  }, [players]);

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

  const handleSort = (field: SortKey) => {
    if (sortBy === field) {
      setSortOrder(sortOrder === 'asc' ? 'desc' : 'asc');
    } else {
      setSortBy(field);
      setSortOrder('desc');
    }
  };

  // Issue #118: at narrow (375px) viewports, 500-750px of this table was
  // off-screen with no signal that more columns existed. The scroll container
  // ref drives a right-edge fade that hides itself once the user has scrolled
  // to the end (or if the table never overflows in the first place).
  const scrollRef = useRef<HTMLDivElement>(null);
  const [canScrollRight, setCanScrollRight] = useState(false);

  const updateScrollState = useCallback(() => {
    const el = scrollRef.current;
    if (!el) return;
    setCanScrollRight(el.scrollWidth - el.clientWidth - el.scrollLeft > 4);
  }, []);

  useEffect(() => {
    updateScrollState();
    window.addEventListener('resize', updateScrollState);
    return () => window.removeEventListener('resize', updateScrollState);
  }, [updateScrollState, filteredPlayers]);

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
          ? []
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

  return (
    <div className="space-y-6">
      {/* Overview Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-amber-500/10 text-amber-400 rounded-lg">
            <UserCheck className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Active Roster Pool</div>
            <div className="text-2xl font-bold text-white">{players.length} Players</div>
            <div className="text-xs text-slate-400">15 WNBA Active Rosters</div>
          </div>
        </div>

        {view === 'raw' ? (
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
        ) : (
          <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
            <div className="p-3 bg-slate-500/10 text-slate-300 rounded-lg" aria-hidden="true">
              <Diamond className="w-6 h-6" />
            </div>
            <div>
              <div className="text-xs text-slate-400 uppercase font-semibold">Statistical Outliers (|z| ≥ 2)</div>
              <div className="text-2xl font-bold text-white" data-testid="players-outlier-count">{outlierCount} Players</div>
              <div className="text-xs text-slate-400">Projected PRA, against players at the same position</div>
            </div>
          </div>
        )}

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-indigo-500/10 text-indigo-400 rounded-lg">
            <Sparkles className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">Scoring Leader Projection</div>
            <div className="text-lg font-bold text-white">
              {topScorer ? `${topScorer.player_name} (${topScorer.proj_pts.toFixed(1)} PPG)` : '—'}
            </div>
            <div className="text-xs text-slate-400">
              {topScorer ? `${topScorer.proj_pts_total.toFixed(0)} Proj Total Pts • ${topScorer.proj_mpg.toFixed(1)} MPG` : '—'}
            </div>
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
          <select
            aria-label="Team"
            value={selectedTeam}
            onChange={(e) => setSelectedTeam(e.target.value)}
            className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500"
          >
            <option value="All">All Teams</option>
            <TeamOptions teams={teams} />
          </select>

          {/* Position filter */}
          <select
            aria-label="Position"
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
            <span>{view === 'raw' ? 'Outliers Only (|z| > 2.0)' : 'Outliers Only (|z| ≥ 2)'}</span>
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
            data-export-exclude
            className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      {/* Players Projections Table */}
      <div className="bg-surface-raised/70 border border-slate-800 rounded-xl overflow-hidden shadow-xl relative">
        <div ref={scrollRef} onScroll={updateScrollState} className="overflow-x-auto">
          {/* Percentile and z views: one copy of the shared cell styles for the deferred
              stand-ins (DeferredPraCell). The raw view mounts no cell or tooltip. */}
          {view !== 'raw' && (
            <style dangerouslySetInnerHTML={{ __html: FO_PERCENTILE_CELL_CSS + FO_SS_TOOLTIP_CSS }} />
          )}
          <table className="w-full text-left text-sm border-collapse">
            <thead>
              <tr className="bg-surface/80 border-b border-slate-800 text-slate-400 text-xs">
                <th className="py-3 px-4 w-12 text-center hidden sm:table-cell">Rank</th>
                <th className="py-3 px-4 sticky left-0 z-20 bg-surface border-r border-slate-700">Player</th>
                <th className="py-3 px-3 text-center">Team</th>
                <th className="py-3 px-3 text-center">Pos</th>
                <th
                  {...sortableTh(sortBy === 'proj_games', sortOrder === 'asc', () => handleSort('proj_games'))}
                  className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-center gap-1">
                    <span>Games</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  {...sortableTh(sortBy === 'proj_mpg', sortOrder === 'asc', () => handleSort('proj_mpg'))}
                  className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                >
                  <div className="flex items-center justify-center gap-1">
                    <span>MPG</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  {...sortableTh(sortBy === (statMode === 'per_game' ? 'proj_pts' : 'proj_pts_total'), sortOrder === 'asc', () => handleSort(statMode === 'per_game' ? 'proj_pts' : 'proj_pts_total'))}
                  className="py-3 px-4 text-right cursor-pointer hover:text-white"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>{statMode === 'per_game' ? 'PTS/G' : 'Total PTS'}</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  {...sortableTh(sortBy === (statMode === 'per_game' ? 'proj_reb' : 'proj_reb_total'), sortOrder === 'asc', () => handleSort(statMode === 'per_game' ? 'proj_reb' : 'proj_reb_total'))}
                  className="py-3 px-4 text-right cursor-pointer hover:text-white"
                >
                  <div className="flex items-center justify-end gap-1">
                    <span>{statMode === 'per_game' ? 'REB/G' : 'Total REB'}</span>
                    <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  {...sortableTh(sortBy === (statMode === 'per_game' ? 'proj_ast' : 'proj_ast_total'), sortOrder === 'asc', () => handleSort(statMode === 'per_game' ? 'proj_ast' : 'proj_ast_total'))}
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
                      {...sortableTh(sortBy === 'pra_zscore', sortOrder === 'asc', () => handleSort('pra_zscore'))}
                      className="py-3 px-3 text-center cursor-pointer hover:text-white hidden sm:table-cell"
                    >
                      <div className="flex items-center justify-center gap-1">
                        <span>PRA z-score</span>
                        <ArrowUpDown className="w-3 h-3" />
                      </div>
                    </th>
                    <th className="py-3 px-4 text-center">Status / Outlier</th>
                  </>
                ) : (
                  <th
                    {...sortableTh(sortBy === 'pra_view', sortOrder === 'asc', () => handleSort('pra_view'))}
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
                <th className="py-3 px-4 text-center hidden sm:table-cell">Uncertainty</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 font-sans">
              {filteredPlayers.map((player, idx) => {
                // Raw view: exactly as before (is_outlier, rose tint and pill). Percentile and
                // z views: the PRA cell carries the shared marker; no tint or pill.
                const isOutlier = view === 'raw' && player.is_outlier;
                const ptsDisplay =
                  statMode === 'per_game' ? player.proj_pts.toFixed(1) : player.proj_pts_total.toFixed(0);
                const rebDisplay =
                  statMode === 'per_game' ? player.proj_reb.toFixed(1) : player.proj_reb_total.toFixed(0);
                const astDisplay =
                  statMode === 'per_game' ? player.proj_ast.toFixed(1) : player.proj_ast_total.toFixed(0);

                const rowBg = isOutlier ? 'bg-rose-950/10' : '';
                const stickyRowBg = isOutlier ? 'bg-rose-950/40' : 'bg-surface-raised';

                return (
                  <tr
                    key={player.player_id}
                    className={`hover:bg-slate-800/40 transition-colors text-slate-200 group ${rowBg}`}
                  >
                    <td className="py-3 px-4 text-center text-xs font-mono text-slate-400 hidden sm:table-cell">
                      {idx + 1}
                    </td>
                    <td
                      className={`py-3 px-4 sticky left-0 z-10 border-r border-slate-800 group-hover:bg-slate-800/40 ${stickyRowBg}`}
                    >
                      <div className="font-semibold text-white flex items-center gap-2">
                        <PlayerName id={player.player_id} name={player.player_name} />
                        {isOutlier && (
                          <span
                            title="Statistical Outlier (|z| > 2.0)"
                            className="inline-flex items-center px-1.5 py-0.5 rounded text-[11px] sm:text-[10px] font-bold bg-rose-500/20 text-rose-300 border border-rose-500/30"
                          >
                            OUTLIER
                          </span>
                        )}
                      </div>
                      <div className="text-[11px] text-slate-400 font-mono">
                        p10–p90 PTS: {player.pts_p10.toFixed(1)} – {player.pts_p90.toFixed(1)}
                      </div>
                    </td>
                    <td className="py-3 px-3 text-center">
                      <div className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded bg-surface/80 border border-slate-800">
                        <TeamLink team={player.team}><TeamLogo team={player.team} size="xs" /></TeamLink>
                        <span className="font-mono font-bold text-xs text-amber-400"><TeamLink team={player.team}>{player.team}</TeamLink></span>
                      </div>
                    </td>
                    <td className="py-3 px-3 text-center text-xs font-semibold text-slate-300">
                      {player.position}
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
                        <td className="py-3 px-3 text-center font-mono text-xs hidden sm:table-cell">
                          <span
                            className={`font-semibold ${
                              player.pra_zscore > 2.0
                                ? 'text-rose-400'
                                : player.pra_zscore > 1.0
                                ? 'text-amber-400'
                                : player.pra_zscore < -1.0
                                ? 'text-slate-400'
                                : 'text-slate-300'
                            }`}
                          >
                            {player.pra_zscore > 0 ? `+${player.pra_zscore.toFixed(2)}` : player.pra_zscore.toFixed(2)}
                          </span>
                        </td>
                        <td className="py-3 px-4 text-center">
                          {isOutlier ? (
                            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-bold bg-rose-500/20 text-rose-300 border border-rose-500/30">
                              <AlertTriangle className="w-3 h-3" />
                              <span>|z| &gt; 2.0</span>
                            </span>
                          ) : (
                            <span className="text-xs text-slate-400">Normal</span>
                          )}
                        </td>
                      </>
                    ) : (
                      <td className="py-3 px-3 text-left font-mono text-xs" data-testid="players-pra-cell">
                        <DeferredPraCell key={view} data={projectionScore(player, scores, 'proj_pra')} testId="players-pra" view={view} />
                      </td>
                    )}
                    <td className="py-3 px-4 text-center text-xs text-slate-400 font-mono hidden sm:table-cell">
                      ±{player.pts_sd.toFixed(1)} PTS
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
        {canScrollRight && (
          <div
            aria-hidden="true"
            className="pointer-events-none absolute top-0 right-0 bottom-0 w-10 bg-gradient-to-l from-surface-raised via-surface-raised/70 to-transparent"
          />
        )}
      </div>
    </div>
  );
};
