'use client';

/**
 * Player Box Score tab: top performers, category and team filters, the sortable
 * player table, the EPA note and the injury designations table. The filter and
 * sort state lives in the parent (useBoxScoreState) so it survives tab switches.
 */
import React, { useCallback, useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, ArrowUpDown, Award, CheckCircle2 } from 'lucide-react';
import { computeNflTopPerformers } from '@/lib/nflTopPerformers';
import type { InjuryDesignationRow, NflBoxCategory, NflGameDetailPayload, NflPlayerBoxRow } from '@/lib/gameDetailTypes';
import type { MatchupGame } from '@/lib/types';
import { activateOnKey, ariaSort } from '@/lib/a11y';
import { isFiniteNum, type SortDirection } from './utils';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { DATA_SOURCES } from '@/lib/dataStamp';

export type BoxTeamFilter = 'both' | 'away' | 'home';

export interface BoxScoreState {
  boxCategory: NflBoxCategory;
  setBoxCategory: React.Dispatch<React.SetStateAction<NflBoxCategory>>;
  boxTeamFilter: BoxTeamFilter;
  setBoxTeamFilter: React.Dispatch<React.SetStateAction<BoxTeamFilter>>;
  sortKey: string | null;
  setSortKey: React.Dispatch<React.SetStateAction<string | null>>;
  sortDir: SortDirection;
  setSortDir: React.Dispatch<React.SetStateAction<SortDirection>>;
  /** Back to passing, both teams, unsorted (used when the game changes). */
  reset: () => void;
}

export function useBoxScoreState(): BoxScoreState {
  const [boxCategory, setBoxCategory] = useState<NflBoxCategory>('passing');
  const [boxTeamFilter, setBoxTeamFilter] = useState<BoxTeamFilter>('both');
  const [sortKey, setSortKey] = useState<string | null>(null);
  const [sortDir, setSortDir] = useState<SortDirection>('desc');
  const reset = useCallback(() => {
    setBoxCategory('passing');
    setBoxTeamFilter('both');
    setSortKey(null);
    setSortDir('desc');
  }, []);
  return {
    boxCategory,
    setBoxCategory,
    boxTeamFilter,
    setBoxTeamFilter,
    sortKey,
    setSortKey,
    sortDir,
    setSortDir,
    reset,
  };
}

export interface BoxScoreTabProps {
  matchup: MatchupGame;
  detail: NflGameDetailPayload;
  state: BoxScoreState;
}

export const BoxScoreTab: React.FC<BoxScoreTabProps> = ({ matchup, detail, state }) => {
  const {
    boxCategory,
    setBoxCategory,
    boxTeamFilter,
    setBoxTeamFilter,
    sortKey,
    setSortKey,
    sortDir,
    setSortDir,
  } = state;

  // Box score players
  const awayPlayers = useMemo(() => detail?.box_score?.away_players ?? [], [detail]);
  const homePlayers = useMemo(() => detail?.box_score?.home_players ?? [], [detail]);
  const topPerformers = useMemo(
    () => computeNflTopPerformers(awayPlayers, homePlayers),
    [awayPlayers, homePlayers],
  );

  const displayedPlayers = useMemo(() => {
    let pool: NflPlayerBoxRow[] = [];
    if (boxTeamFilter === 'both') {
      pool = [...awayPlayers, ...homePlayers];
    } else if (boxTeamFilter === 'away') {
      pool = awayPlayers;
    } else {
      pool = homePlayers;
    }

    // Filter by active category
    const filtered = pool.filter((p) => {
      if (p.categories && p.categories.includes(boxCategory)) return true;
      if (boxCategory === 'passing') return (p.attempts ?? 0) > 0 || (p.passing_yards ?? 0) > 0;
      if (boxCategory === 'rushing') return (p.carries ?? 0) > 0 || (p.rushing_yards ?? 0) > 0;
      if (boxCategory === 'receiving') return (p.targets ?? 0) > 0 || (p.receptions ?? 0) > 0;
      if (boxCategory === 'defense') {
        return (
          (p.def_tackles_solo ?? 0) > 0 ||
          (p.def_tackle_assists ?? 0) > 0 ||
          (p.def_sacks ?? 0) > 0 ||
          (p.def_interceptions ?? 0) > 0
        );
      }
      if (boxCategory === 'kicking') return (p.fg_att ?? 0) > 0 || (p.pat_att ?? 0) > 0;
      return false;
    });

    if (!sortKey) return filtered;

    return [...filtered].sort((a, b) => {
      const aVal = (a as unknown as Record<string, unknown>)[sortKey];
      const bVal = (b as unknown as Record<string, unknown>)[sortKey];
      const aNum = isFiniteNum(aVal) ? (aVal as number) : null;
      const bNum = isFiniteNum(bVal) ? (bVal as number) : null;

      if (aNum === null && bNum === null) return a.playerName.localeCompare(b.playerName);
      if (aNum === null) return 1;
      if (bNum === null) return -1;
      return sortDir === 'asc' ? aNum - bNum : bNum - aNum;
    });
  }, [awayPlayers, homePlayers, boxCategory, boxTeamFilter, sortKey, sortDir]);

  const injuryDesignations: InjuryDesignationRow[] = detail?.injury_designations ?? [];

  const handleSort = (key: string) => {
    if (sortKey === key) {
      setSortDir((prev) => (prev === 'asc' ? 'desc' : 'asc'));
    } else {
      setSortKey(key);
      setSortDir('desc');
    }
  };

  const renderSortIndicator = (key: string) => {
    if (sortKey !== key) {
      return <ArrowUpDown className="w-3 h-3 text-slate-500 inline ml-1" aria-hidden="true" />;
    }
    return sortDir === 'asc' ? (
      <ArrowUp className="w-3 h-3 text-emerald-400 inline ml-1" aria-hidden="true" />
    ) : (
      <ArrowDown className="w-3 h-3 text-emerald-400 inline ml-1" aria-hidden="true" />
    );
  };

  return (
    <div role="tabpanel" id="panel-box-score" aria-labelledby="tab-box-score" className="space-y-6">
      {/* Top Performers Strip (mirrors NBA Box Score top strip) */}
      {topPerformers.length > 0 && (
        <div className="space-y-2" data-testid="nfl-top-performers">
          <div className="flex items-center gap-1.5 text-xs font-mono uppercase tracking-wider text-slate-400">
            <Award className="w-3.5 h-3.5 text-amber-400" aria-hidden="true" />
            <span>Top Performers · Game Leaders</span>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-2.5">
            {topPerformers.map((tp) => (
              <div
                key={`${tp.category}-${tp.teamAbbr}-${tp.playerId}`}
                data-testid={`nfl-top-performer-${tp.category}`}
                className="bg-surface/60 border border-slate-800 rounded-xl px-3 py-2 flex items-center justify-between gap-2"
              >
                <div className="min-w-0">
                  <div className="text-[10px] font-mono uppercase tracking-wider text-slate-400">
                    {tp.label}
                  </div>
                  <div className="flex items-center gap-1.5 mt-0.5">
                    <span className="text-xs font-mono font-bold text-accent-400 shrink-0">
                      {tp.teamAbbr}
                    </span>
                    <span className="text-xs font-semibold text-white truncate">
                      <PlayerName id={tp.playerId} name={tp.playerName} />
                    </span>
                  </div>
                  <div className="text-xs font-mono text-slate-400 tabular-nums mt-0.5 truncate">
                    {tp.statLine}
                  </div>
                </div>
                <div className="text-right shrink-0">
                  <div className="text-[11px] font-mono text-slate-400">{tp.metricLabel}</div>
                  <div className="text-sm font-bold font-mono text-amber-400 tabular-nums">
                    {tp.metricValue}
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Category & Team Filters */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        {/* Category tabs */}
        <div className="flex flex-wrap items-center gap-1 bg-slate-950/60 p-1 rounded-xl border border-slate-800">
          {(['passing', 'rushing', 'receiving', 'defense', 'kicking'] as const).map((cat) => (
            <button
              key={cat}
              type="button"
              onClick={() => {
                setBoxCategory(cat);
                setSortKey(null);
              }}
              className={`px-2.5 py-1 rounded-lg text-xs font-medium capitalize transition-colors ${
                boxCategory === cat
                  ? 'bg-slate-800 text-emerald-400 font-semibold border border-slate-700'
                  : 'text-slate-400 hover:text-slate-200'
              }`}
            >
              {cat}
            </button>
          ))}
        </div>

        {/* Team Filter */}
        <div className="flex items-center gap-1 bg-slate-950/60 p-1 rounded-xl border border-slate-800 text-xs font-mono">
          <button
            type="button"
            onClick={() => setBoxTeamFilter('both')}
            className={`px-2 py-1 rounded-lg transition-colors ${
              boxTeamFilter === 'both' ? 'bg-slate-800 text-white font-bold' : 'text-slate-400'
            }`}
          >
            All
          </button>
          <button
            type="button"
            onClick={() => setBoxTeamFilter('away')}
            className={`px-2 py-1 rounded-lg transition-colors ${
              boxTeamFilter === 'away' ? 'bg-slate-800 text-emerald-400 font-bold' : 'text-slate-400'
            }`}
          >
            {matchup.away_team}
          </button>
          <button
            type="button"
            onClick={() => setBoxTeamFilter('home')}
            className={`px-2 py-1 rounded-lg transition-colors ${
              boxTeamFilter === 'home' ? 'bg-slate-800 text-emerald-400 font-bold' : 'text-slate-400'
            }`}
          >
            {matchup.home_team}
          </button>
        </div>
      </div>

      {/* Players Table */}
      <div className="border border-slate-800 rounded-xl overflow-x-auto bg-slate-950/40">
        <table className="w-full text-left text-xs whitespace-nowrap">
          <thead className="bg-slate-950/80 text-[11px] font-mono text-slate-400 border-b border-slate-800">
            <tr>
              <th scope="col" className="py-2 px-3">
                Player
              </th>
              <th scope="col" className="py-2 px-2 text-center">
                Pos
              </th>
              <th scope="col" className="py-2 px-2 text-center">
                Tm
              </th>
              <th scope="col" className="py-2 px-2 text-right">
                Snap%
              </th>

              {boxCategory === 'passing' && (
                <>
                  <th scope="col" className="py-2 px-2 text-right">
                    C/ATT
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('passing_yards')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'passing_yards', sortDir === 'asc')}
                  >
                    YDS{renderSortIndicator('passing_yards')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('passing_tds')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'passing_tds', sortDir === 'asc')}
                  >
                    TD{renderSortIndicator('passing_tds')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('passing_interceptions')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'passing_interceptions', sortDir === 'asc')}
                  >
                    INT{renderSortIndicator('passing_interceptions')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    SCK
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('passing_epa')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'passing_epa', sortDir === 'asc')}
                  >
                    EPA (nflreadr){renderSortIndicator('passing_epa')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    CPOE
                  </th>
                </>
              )}

              {boxCategory === 'rushing' && (
                <>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('carries')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'carries', sortDir === 'asc')}
                  >
                    CAR{renderSortIndicator('carries')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('rushing_yards')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'rushing_yards', sortDir === 'asc')}
                  >
                    YDS{renderSortIndicator('rushing_yards')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('rushing_tds')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'rushing_tds', sortDir === 'asc')}
                  >
                    TD{renderSortIndicator('rushing_tds')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    1stD
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    FUM
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('rushing_epa')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'rushing_epa', sortDir === 'asc')}
                  >
                    EPA (nflreadr){renderSortIndicator('rushing_epa')}
                  </th>
                </>
              )}

              {boxCategory === 'receiving' && (
                <>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('receptions')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'receptions', sortDir === 'asc')}
                  >
                    REC{renderSortIndicator('receptions')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('targets')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'targets', sortDir === 'asc')}
                  >
                    TGTS{renderSortIndicator('targets')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('receiving_yards')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'receiving_yards', sortDir === 'asc')}
                  >
                    YDS{renderSortIndicator('receiving_yards')}
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('receiving_tds')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'receiving_tds', sortDir === 'asc')}
                  >
                    TD{renderSortIndicator('receiving_tds')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    1stD
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    FUM
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('receiving_epa')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'receiving_epa', sortDir === 'asc')}
                  >
                    EPA (nflreadr){renderSortIndicator('receiving_epa')}
                  </th>
                </>
              )}

              {boxCategory === 'defense' && (
                <>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('def_tackles_solo')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'def_tackles_solo', sortDir === 'asc')}
                  >
                    SOLO{renderSortIndicator('def_tackles_solo')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    AST
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('def_sacks')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'def_sacks', sortDir === 'asc')}
                  >
                    SCK{renderSortIndicator('def_sacks')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    TFL
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    QBH
                  </th>
                  <th
                    scope="col"
                    className="py-2 px-2 text-right cursor-pointer hover:text-white"
                    onClick={() => handleSort('def_interceptions')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortKey === 'def_interceptions', sortDir === 'asc')}
                  >
                    INT{renderSortIndicator('def_interceptions')}
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    PD
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    FF
                  </th>
                </>
              )}

              {boxCategory === 'kicking' && (
                <>
                  <th scope="col" className="py-2 px-2 text-right">
                    FG (M/ATT)
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    FG%
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    LONG
                  </th>
                  <th scope="col" className="py-2 px-2 text-right">
                    PAT (M/ATT)
                  </th>
                </>
              )}
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/80 font-mono">
            {displayedPlayers.length > 0 ? (
              displayedPlayers.map((p) => (
                <tr key={p.playerId} className="hover:bg-slate-800/30">
                  <td className="py-2 px-3 font-sans font-medium text-white"><PlayerName id={p.playerId} name={p.playerName} /></td>
                  <td className="py-2 px-2 text-center text-slate-400">{p.position ?? '—'}</td>
                  <td className="py-2 px-2 text-center text-slate-400">{p.teamAbbr}</td>
                  <td className="py-2 px-2 text-right text-slate-400">
                    {p.snap_pct != null ? `${p.snap_pct}%` : '—'}
                  </td>

                  {boxCategory === 'passing' && (
                    <>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {p.completions ?? 0}/{p.attempts ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right font-bold text-white">
                        {p.passing_yards ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-emerald-400">{p.passing_tds ?? 0}</td>
                      <td className="py-2 px-2 text-right text-amber-400">
                        {p.passing_interceptions ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.sacks_suffered ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {isFiniteNum(p.passing_epa)
                          ? `${p.passing_epa > 0 ? '+' : ''}${p.passing_epa.toFixed(2)}`
                          : '—'}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {isFiniteNum(p.passing_cpoe) ? `${p.passing_cpoe.toFixed(1)}%` : '—'}
                      </td>
                    </>
                  )}

                  {boxCategory === 'rushing' && (
                    <>
                      <td className="py-2 px-2 text-right text-slate-300">{p.carries ?? 0}</td>
                      <td className="py-2 px-2 text-right font-bold text-white">
                        {p.rushing_yards ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-emerald-400">{p.rushing_tds ?? 0}</td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.rushing_first_downs ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-amber-400">
                        {p.rushing_fumbles ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {isFiniteNum(p.rushing_epa)
                          ? `${p.rushing_epa > 0 ? '+' : ''}${p.rushing_epa.toFixed(2)}`
                          : '—'}
                      </td>
                    </>
                  )}

                  {boxCategory === 'receiving' && (
                    <>
                      <td className="py-2 px-2 text-right font-bold text-white">
                        {p.receptions ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">{p.targets ?? 0}</td>
                      <td className="py-2 px-2 text-right font-bold text-white">
                        {p.receiving_yards ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-emerald-400">
                        {p.receiving_tds ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.receiving_first_downs ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-amber-400">
                        {p.receiving_fumbles ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {isFiniteNum(p.receiving_epa)
                          ? `${p.receiving_epa > 0 ? '+' : ''}${p.receiving_epa.toFixed(2)}`
                          : '—'}
                      </td>
                    </>
                  )}

                  {boxCategory === 'defense' && (
                    <>
                      <td className="py-2 px-2 text-right font-bold text-white">
                        {p.def_tackles_solo ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.def_tackle_assists ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-emerald-400">{p.def_sacks ?? 0}</td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {p.def_tackles_for_loss ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">{p.def_qb_hits ?? 0}</td>
                      <td className="py-2 px-2 text-right text-amber-400">
                        {p.def_interceptions ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.def_pass_defended ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.def_fumbles_forced ?? 0}
                      </td>
                    </>
                  )}

                  {boxCategory === 'kicking' && (
                    <>
                      <td className="py-2 px-2 text-right font-bold text-white">
                        {p.fg_made ?? 0}/{p.fg_att ?? 0}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {p.fg_att && p.fg_att > 0
                          ? `${(((p.fg_made ?? 0) / p.fg_att) * 100).toFixed(1)}%`
                          : '—'}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-400">
                        {p.fg_long != null ? p.fg_long : '—'}
                      </td>
                      <td className="py-2 px-2 text-right text-slate-300">
                        {p.pat_made ?? 0}/{p.pat_att ?? 0}
                      </td>
                    </>
                  )}
                </tr>
              ))
            ) : (
              <tr>
                <td colSpan={10} className="py-8 text-center text-slate-500 font-sans text-xs">
                  No {boxCategory} statistics recorded for this selection.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>

      {/* Footnote on EPA estimate */}
      <p className="text-[11px] text-slate-500 italic">
        Note: EPA is a model estimate published by nflreadr.
      </p>
      {/* Snap share comes from the snap-count table (NFL_analytics#450); shown only when a share is. */}
      {displayedPlayers.some((p) => p.snap_pct != null) && (
        <p data-testid="box-snap-source" className="text-[11px] text-slate-500">
          Snap%: {DATA_SOURCES.pfr} (snap counts).
        </p>
      )}

      {/* Injury Designations Table */}
      <div className="space-y-3 pt-3 border-t border-slate-800">
        <div className="flex items-center justify-between">
          <h3 className="text-xs font-mono font-bold uppercase tracking-wider text-slate-400">
            Injury report designations entering the game
          </h3>
          <span className="text-[11px] font-mono text-slate-500">Official pre-kickoff status</span>
        </div>

        {injuryDesignations.length > 0 ? (
          <div className="border border-slate-800 rounded-xl overflow-x-auto bg-slate-950/40">
            <table className="w-full text-left text-xs whitespace-nowrap">
              <thead className="bg-slate-950/80 text-[11px] font-mono text-slate-400 border-b border-slate-800">
                <tr>
                  <th scope="col" className="py-2 px-3">
                    Player
                  </th>
                  <th scope="col" className="py-2 px-2 text-center">
                    Pos
                  </th>
                  <th scope="col" className="py-2 px-3 text-center">
                    Designation
                  </th>
                  <th scope="col" className="py-2 px-3">
                    Injury
                  </th>
                  <th scope="col" className="py-2 px-3 text-right">
                    Game Status
                  </th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/80 font-mono">
                {injuryDesignations.map((inj, idx) => (
                  <tr key={`${inj.playerName}-${idx}`} className="hover:bg-slate-800/30">
                    <td className="py-2 px-3 font-sans font-medium text-white"><PlayerName id={inj.playerId} name={inj.playerName} /></td>
                    <td className="py-2 px-2 text-center text-slate-400">{inj.position ?? '—'}</td>
                    <td className="py-2 px-3 text-center">
                      <span
                        className={`px-2 py-0.5 rounded text-[10px] font-semibold uppercase ${
                          inj.designation === 'Out' || inj.designation === 'IR'
                            ? 'bg-rose-500/10 text-rose-400 border border-rose-500/20'
                            : inj.designation === 'Doubtful'
                            ? 'bg-amber-500/10 text-amber-400 border border-amber-500/20'
                            : 'bg-slate-800 text-slate-300 border border-slate-700'
                        }`}
                      >
                        {inj.designation}
                      </span>
                    </td>
                    <td className="py-2 px-3 text-slate-300 font-sans">{inj.body_part ?? '—'}</td>
                    <td className="py-2 px-3 text-right">
                      {inj.played ? (
                        <span className="inline-flex items-center gap-1 text-emerald-400 text-[11px] font-semibold">
                          <CheckCircle2 className="w-3.5 h-3.5" /> Played
                        </span>
                      ) : (
                        <span className="inline-flex items-center gap-1 text-slate-500 text-[11px]">
                          Did Not Play
                        </span>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="py-6 px-4 rounded-xl bg-slate-950/40 border border-slate-800 text-center text-xs text-slate-500">
            No injury designations recorded for this matchup.
          </div>
        )}
      </div>
    </div>
  );
};
