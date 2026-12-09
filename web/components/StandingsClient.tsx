'use client';

import React, { useState, useMemo, useEffect } from 'react';
import { NflActualTeamRecord, StandingsDataset, TeamStanding } from '@/lib/types';
import {
  Trophy,
  Filter,
  ArrowUpDown,
  ArrowUp,
  ArrowDown,
  Award,
  BarChart2,
  Table as TableIcon,
  Grid,
  Zap,
  TrendingUp,
  TrendingDown,
  Search,
  Download,
  Flame,
  Snowflake,
  Activity,
} from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { WinDistributionBoxWhisker } from '@/components/WinDistributionBoxWhisker';
import { FollowedTeamMark, NflFollowedStyles, followedRow, useNflFollowed } from '@/components/myTeams/NflMyTeams';
import { exportToCsv } from '@/lib/exportToCsv';
import { activateOnKey, ariaSort, tablistKeys } from '@/lib/a11y';

interface StandingsClientProps {
  dataset: StandingsDataset;
  actualRecords?: Record<string, NflActualTeamRecord>;
  initialTab?: 'visualizer' | 'table' | 'divisions';
}

export type StandingsSortField =
  | 'rank'
  | 'team'
  | 'division'
  | 'projected_wins'
  | 'point_diff'
  | 'power_rating'
  | 'net_epa_roll'
  | 'playoff_prob'
  | 'division_title_prob'
  | 'super_bowl_prob'
  | 'actual_record'
  | 'actual_win_pct'
  | 'points_for'
  | 'points_against'
  | 'current_pace'
  | 'performance_delta';

export interface EnrichedNflTeam extends TeamStanding {
  actual: NflActualTeamRecord;
  actual_gp: number;
  actual_win_pct: number;
  current_pace: number;
  performance_delta: number;
  actual_pt_diff: number;
}

export const StandingsClient: React.FC<StandingsClientProps> = ({
  dataset,
  actualRecords = {},
  initialTab = 'visualizer',
}) => {
  const [activeTab, setActiveTab] = useState<'visualizer' | 'table' | 'divisions'>(initialTab);
  const [selectedConference, setSelectedConference] = useState<'All' | 'AFC' | 'NFC'>('All');
  const [selectedDivision, setSelectedDivision] = useState<string>('All');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [tableMode, setTableMode] = useState<'projections' | 'reality'>('projections');
  const [sortBy, setSortBy] = useState<StandingsSortField>('projected_wins');
  const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('desc');

  const teams = dataset.teams;
  // My Teams (front-office#314): followed rows are marked once the stored list is read.
  const { isFollowed } = useNflFollowed();

  useEffect(() => {
    if (typeof window !== 'undefined') {
      const params = new URLSearchParams(window.location.search);
      const tabParam = params.get('view') || params.get('tab');
      if (tabParam === 'table' || tabParam === 'visualizer' || tabParam === 'divisions') {
        setActiveTab(tabParam);
      }
      const modeParam = params.get('mode');
      if (modeParam === 'reality' || modeParam === 'projections') {
        setTableMode(modeParam);
      }
    }
  }, []);

  const handleTabChange = (tab: 'visualizer' | 'table' | 'divisions') => {
    setActiveTab(tab);
    if (typeof window !== 'undefined') {
      const url = new URL(window.location.href);
      url.searchParams.set('view', tab);
      url.searchParams.delete('tab');
      window.history.replaceState(null, '', url.toString());
    }
  };

  const handleModeChange = (mode: 'projections' | 'reality') => {
    setTableMode(mode);
    if (mode === 'reality') {
      setSortBy('performance_delta');
      setSortOrder('desc');
    } else {
      setSortBy('projected_wins');
      setSortOrder('desc');
    }
    if (typeof window !== 'undefined') {
      const url = new URL(window.location.href);
      url.searchParams.set('mode', mode);
      window.history.replaceState(null, '', url.toString());
    }
  };

  const divisions = useMemo(() => {
    const set = new Set(teams.map((t) => t.division));
    return Array.from(set).sort();
  }, [teams]);

  // Enrich teams with actual record and win pace (17 games)
  const enrichedTeams: EnrichedNflTeam[] = useMemo(() => {
    return teams.map((team) => {
      const actual = actualRecords[team.team] ?? {
        wins: 0,
        losses: 0,
        ties: 0,
        pointsFor: Number.isFinite(team.points_for) ? team.points_for : 0,
        pointsAgainst: Number.isFinite(team.points_against) ? team.points_against : 0,
      };
      const actual_gp = actual.wins + actual.losses + actual.ties;
      const actual_win_pct = actual_gp > 0 ? (actual.wins + 0.5 * actual.ties) / actual_gp : 0;
      const current_pace = actual_gp > 0 && Number.isFinite(actual_win_pct) ? actual_win_pct * 17 : 0;
      const projectedWins = typeof team.projected_wins === 'number' && Number.isFinite(team.projected_wins) ? team.projected_wins : null;
      const performance_delta = projectedWins !== null && Number.isFinite(current_pace - projectedWins)
        ? current_pace - projectedWins
        : 0;
      const actual_pt_diff = Number.isFinite(actual.pointsFor - actual.pointsAgainst)
        ? actual.pointsFor - actual.pointsAgainst
        : 0;

      return {
        ...team,
        actual,
        actual_gp,
        actual_win_pct,
        current_pace,
        performance_delta,
        actual_pt_diff,
      };
    });
  }, [teams, actualRecords]);

  // Overperformer & Underperformer callouts
  const topOverperformers = useMemo(() => {
    return [...enrichedTeams]
      .filter((t) => t.actual_gp > 0)
      .sort((a, b) => b.performance_delta - a.performance_delta)
      .slice(0, 3);
  }, [enrichedTeams]);

  const topUnderperformers = useMemo(() => {
    return [...enrichedTeams]
      .filter((t) => t.actual_gp > 0)
      .sort((a, b) => a.performance_delta - b.performance_delta)
      .slice(0, 3);
  }, [enrichedTeams]);

  const filteredTeams = useMemo(() => {
    return enrichedTeams
      .filter((t) => {
        if (selectedConference !== 'All' && t.conference !== selectedConference) return false;
        if (selectedDivision !== 'All' && t.division !== selectedDivision) return false;
        if (searchQuery.trim().length > 0) {
          const q = searchQuery.toLowerCase();
          const matchName = t.team_name.toLowerCase().includes(q);
          const matchAbbr = t.team.toLowerCase().includes(q);
          const matchDiv = t.division.toLowerCase().includes(q);
          if (!matchName && !matchAbbr && !matchDiv) return false;
        }
        return true;
      })
      .sort((a, b) => {
        let cmp = 0;
        if (sortBy === 'team') {
          cmp = a.team_name.localeCompare(b.team_name);
        } else if (sortBy === 'division') {
          cmp = a.division.localeCompare(b.division) || (b.projected_wins ?? -1) - (a.projected_wins ?? -1);
        } else if (sortBy === 'rank') {
          cmp = a.rank - b.rank;
        } else if (sortBy === 'actual_record') {
          const diffA = a.actual.wins - a.actual.losses;
          const diffB = b.actual.wins - b.actual.losses;
          cmp = diffA - diffB;
        } else if (sortBy === 'actual_win_pct') {
          cmp = a.actual_win_pct - b.actual_win_pct;
        } else if (sortBy === 'points_for') {
          cmp = a.actual.pointsFor - b.actual.pointsFor;
        } else if (sortBy === 'points_against') {
          cmp = a.actual.pointsAgainst - b.actual.pointsAgainst;
        } else if (sortBy === 'current_pace') {
          cmp = a.current_pace - b.current_pace;
        } else if (sortBy === 'performance_delta') {
          cmp = a.performance_delta - b.performance_delta;
        } else {
          const valA = (a[sortBy as keyof TeamStanding] as number) ?? 0;
          const valB = (b[sortBy as keyof TeamStanding] as number) ?? 0;
          cmp = valA - valB;
        }
        return sortOrder === 'desc' ? -cmp : cmp;
      });
  }, [enrichedTeams, selectedConference, selectedDivision, searchQuery, sortBy, sortOrder]);

  const handleSort = (field: StandingsSortField) => {
    if (sortBy === field) {
      setSortOrder(sortOrder === 'asc' ? 'desc' : 'asc');
    } else {
      setSortBy(field);
      if (field === 'team' || field === 'division' || field === 'rank') {
        setSortOrder('asc');
      } else {
        setSortOrder('desc');
      }
    }
  };

  const renderSortIndicator = (field: StandingsSortField) => {
    if (sortBy !== field) {
      return <ArrowUpDown className="w-3.5 h-3.5 text-slate-500 opacity-40 group-hover:opacity-100 transition-opacity" />;
    }
    return sortOrder === 'asc' ? (
      <ArrowUp className="w-3.5 h-3.5 text-emerald-400 font-bold" />
    ) : (
      <ArrowDown className="w-3.5 h-3.5 text-emerald-400 font-bold" />
    );
  };

  // Highlights
  const topSbFavorite = useMemo(() => [...teams].sort((a, b) => b.super_bowl_prob - a.super_bowl_prob)[0], [teams]);
  const topPowerTeam = useMemo(() => [...teams].sort((a, b) => b.power_rating - a.power_rating)[0], [teams]);
  const topPointDiffTeam = useMemo(() => [...teams].sort((a, b) => b.point_diff - a.point_diff)[0], [teams]);
  const topPlayoffLock = useMemo(() => [...teams].sort((a, b) => (b.playoff_prob ?? -1) - (a.playoff_prob ?? -1))[0], [teams]);

  const handleExportCsv = () => {
    if (tableMode === 'reality') {
      exportToCsv(
        filteredTeams.map((t) => ({
          rank: t.rank,
          team: t.team,
          team_name: t.team_name,
          division: t.division,
          conference: t.conference,
          actual_record: `${t.actual.wins}-${t.actual.losses}-${t.actual.ties}`,
          actual_win_pct: (t.actual_win_pct * 100).toFixed(1) + '%',
          points_for: t.actual.pointsFor,
          points_against: t.actual.pointsAgainst,
          point_diff: t.actual_pt_diff > 0 ? `+${t.actual_pt_diff}` : `${t.actual_pt_diff}`,
          projected_wins: t.projected_wins !== null && Number.isFinite(t.projected_wins) ? t.projected_wins.toFixed(1) : 'not available',
          current_pace_17g: t.current_pace.toFixed(1),
          performance_delta: (t.performance_delta > 0 ? '+' : '') + t.performance_delta.toFixed(1),
        })),
        [
          { key: 'rank', label: 'Rank' },
          { key: 'team', label: 'Code' },
          { key: 'team_name', label: 'Team' },
          { key: 'division', label: 'Division' },
          { key: 'conference', label: 'Conference' },
          { key: 'actual_record', label: 'Record (W-L-T)' },
          { key: 'actual_win_pct', label: 'Win %' },
          { key: 'points_for', label: 'PF' },
          { key: 'points_against', label: 'PA' },
          { key: 'point_diff', label: 'Point Diff' },
          { key: 'projected_wins', label: 'Preseason Proj (17G)' },
          { key: 'current_pace_17g', label: 'Current Pace (17G)' },
          { key: 'performance_delta', label: 'Performance Delta' },
        ],
        'nfl-projections-vs-reality'
      );
    } else {
      exportToCsv(
        filteredTeams as unknown as Record<string, unknown>[],
        [
          { key: 'rank', label: 'Rank' },
          { key: 'team_name', label: 'Team' },
          { key: 'division', label: 'Division' },
          { key: 'power_rating', label: 'Power Rating' },
          { key: 'net_epa_roll', label: 'Net EPA/Play' },
          { key: 'point_diff', label: 'Point Diff' },
          { key: 'projected_wins', label: 'Projected Wins' },
          { key: 'wins_p10', label: 'Wins P10' },
          { key: 'wins_p90', label: 'Wins P90' },
          { key: 'playoff_prob', label: 'Playoff %' },
          { key: 'division_title_prob', label: 'Division Title %' },
          { key: 'super_bowl_prob', label: 'Super Bowl %' },
        ],
        'nfl-standings'
      );
    }
  };

  return (
    <div className="space-y-6">
      <NflFollowedStyles />
      {/* Top Stat Highlights */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        {/* Super Bowl Favorite */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5 shadow-sm">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topSbFavorite?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-amber-500/20 text-amber-400 rounded-md border border-amber-500/30 shadow">
              <Trophy className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono">Super Bowl Favorite</div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topSbFavorite?.team}>{topSbFavorite?.team_name ?? '—'}</TeamLink></span>
              <span className="text-xs font-semibold text-amber-400 flex-shrink-0 font-mono">
                {topSbFavorite ? `${(topSbFavorite.super_bowl_prob * 100).toFixed(1)}%` : '—'}
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              {topSbFavorite && topSbFavorite.projected_wins !== null ? `${topSbFavorite.projected_wins.toFixed(1)} proj wins` : '—'}
            </div>
          </div>
        </div>

        {/* Highest Power Rating */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5 shadow-sm">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topPowerTeam?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-emerald-500/20 text-emerald-400 rounded-md border border-emerald-500/30 shadow">
              <Zap className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono">#1 Power Rating</div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topPowerTeam?.team}>{topPowerTeam?.team_name ?? '—'}</TeamLink></span>
              <span className="text-xs font-semibold text-emerald-400 flex-shrink-0 font-mono">
                {topPowerTeam ? `+${topPowerTeam.power_rating.toFixed(2)} pts` : '—'}
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              {topPowerTeam ? `Net EPA: +${topPowerTeam.net_epa_roll.toFixed(3)}/play` : '—'}
            </div>
          </div>
        </div>

        {/* Best Point Differential */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5 shadow-sm">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topPointDiffTeam?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-cyan-500/20 text-cyan-400 rounded-md border border-cyan-500/30 shadow">
              <TrendingUp className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono">Top Point Differential</div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topPointDiffTeam?.team}>{topPointDiffTeam?.team_name ?? '—'}</TeamLink></span>
              <span className="text-xs font-semibold text-cyan-400 flex-shrink-0 font-mono">
                {topPointDiffTeam ? `+${topPointDiffTeam.point_diff} pts` : '—'}
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              {topPointDiffTeam ? `${topPointDiffTeam.points_for} PF / ${topPointDiffTeam.points_against} PA` : '—'}
            </div>
          </div>
        </div>

        {/* Playoff Lock */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5 shadow-sm">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topPlayoffLock?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-purple-500/20 text-purple-400 rounded-md border border-purple-500/30 shadow">
              <Award className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono">Playoff Equity Leader</div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topPlayoffLock?.team}>{topPlayoffLock?.team_name ?? '—'}</TeamLink></span>
              <span className="text-xs font-semibold text-purple-400 flex-shrink-0 font-mono">
                {topPlayoffLock && topPlayoffLock.playoff_prob !== null ? `${(topPlayoffLock.playoff_prob * 100).toFixed(1)}%` : '—'}
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              {topPlayoffLock ? `Bye: ${(topPlayoffLock.first_round_bye_prob * 100).toFixed(0)}%` : '—'}
            </div>
          </div>
        </div>
      </div>

      {/* League Overperformer & Underperformer Callouts */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
        {/* Outperformers Podium */}
        <div className="bg-gradient-to-br from-emerald-950/30 via-surface-raised/80 to-surface-raised/60 border border-emerald-500/30 rounded-2xl p-4 shadow-lg">
          <div className="flex items-center justify-between mb-3 border-b border-emerald-500/20 pb-2">
            <div className="flex items-center gap-2">
              <div className="p-1.5 rounded-lg bg-emerald-500/20 text-emerald-400">
                <Flame className="w-4 h-4" />
              </div>
              <h3 className="text-xs font-bold font-mono uppercase tracking-wider text-emerald-300">
                League Overperformers (Actual Pace vs Preseason Model)
              </h3>
            </div>
            <span className="text-[11px] sm:text-[10px] font-mono px-2 py-0.5 rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/20">
              Win Pace Delta &gt; 0
            </span>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
            {topOverperformers.map((t, idx) => (
              <div
                key={t.team}
                className="bg-surface/70 border border-slate-800/90 rounded-xl p-3 flex flex-col justify-between hover:border-emerald-500/40 transition-colors shadow-sm"
              >
                <div className="flex items-center gap-2 mb-2">
                  <span className="text-[11px] sm:text-[10px] font-mono font-bold text-slate-500 w-3">#{idx + 1}</span>
                  <TeamLogo team={t.team} size="sm" />
                  <div className="min-w-0">
                    <span className="font-bold text-xs text-white block truncate"><TeamLink team={t.team}>{t.team_name}</TeamLink></span>
                    <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                      {t.actual.wins}-{t.actual.losses}{t.actual.ties > 0 ? `-${t.actual.ties}` : ''} ({(t.actual_win_pct * 100).toFixed(0)}%)
                    </span>
                  </div>
                </div>
                <div className="pt-1.5 border-t border-slate-800/80 flex items-center justify-between font-mono text-xs">
                  <span className="text-[11px] sm:text-[10px] text-slate-400">Pace: {t.current_pace.toFixed(1)}W</span>
                  <span className="font-bold text-emerald-400 flex items-center gap-0.5">
                    <TrendingUp className="w-3 h-3" />
                    +{t.performance_delta.toFixed(1)}
                  </span>
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Underperformers Podium */}
        <div className="bg-gradient-to-br from-rose-950/30 via-surface-raised/80 to-surface-raised/60 border border-rose-500/30 rounded-2xl p-4 shadow-lg">
          <div className="flex items-center justify-between mb-3 border-b border-rose-500/20 pb-2">
            <div className="flex items-center gap-2">
              <div className="p-1.5 rounded-lg bg-rose-500/20 text-rose-400">
                <Snowflake className="w-4 h-4" />
              </div>
              <h3 className="text-xs font-bold font-mono uppercase tracking-wider text-rose-300">
                League Underperformers (Actual Pace vs Preseason Model)
              </h3>
            </div>
            <span className="text-[11px] sm:text-[10px] font-mono px-2 py-0.5 rounded bg-rose-500/10 text-rose-400 border border-rose-500/20">
              Win Pace Delta &lt; 0
            </span>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
            {topUnderperformers.map((t, idx) => (
              <div
                key={t.team}
                className="bg-surface/70 border border-slate-800/90 rounded-xl p-3 flex flex-col justify-between hover:border-rose-500/40 transition-colors shadow-sm"
              >
                <div className="flex items-center gap-2 mb-2">
                  <span className="text-[11px] sm:text-[10px] font-mono font-bold text-slate-500 w-3">#{idx + 1}</span>
                  <TeamLogo team={t.team} size="sm" />
                  <div className="min-w-0">
                    <span className="font-bold text-xs text-white block truncate"><TeamLink team={t.team}>{t.team_name}</TeamLink></span>
                    <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                      {t.actual.wins}-{t.actual.losses}{t.actual.ties > 0 ? `-${t.actual.ties}` : ''} ({(t.actual_win_pct * 100).toFixed(0)}%)
                    </span>
                  </div>
                </div>
                <div className="pt-1.5 border-t border-slate-800/80 flex items-center justify-between font-mono text-xs">
                  <span className="text-[11px] sm:text-[10px] text-slate-400">Pace: {t.current_pace.toFixed(1)}W</span>
                  <span className="font-bold text-rose-400 flex items-center gap-0.5">
                    <TrendingDown className="w-3 h-3" />
                    {t.performance_delta.toFixed(1)}
                  </span>
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Navigation View Switcher & Filters Bar */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-3.5 flex flex-col md:flex-row md:items-center justify-between gap-4">
        {/* View Switcher Tabs */}
        <div
          className="flex flex-wrap sm:inline-flex rounded-xl bg-surface p-1.5 border border-slate-800/80 shadow-inner relative z-20 w-full sm:w-auto gap-1 sm:gap-0"
          role="tablist"
        >
          <button
            type="button"
            role="tab"
            id="tab-btn-visualizer"
            aria-selected={activeTab === 'visualizer'}
            onClick={() => handleTabChange('visualizer')}
            className={`cursor-pointer select-none touch-manipulation flex-1 sm:flex-initial flex items-center justify-center gap-2.5 px-4 sm:px-5 py-2.5 rounded-lg text-xs sm:text-sm font-bold transition-all relative z-20 ${
              activeTab === 'visualizer'
                ? 'bg-fo-accent text-on-accent shadow-lg shadow-accent-600/40 ring-1 ring-accent-400/50'
                : 'text-slate-400 hover:text-white hover:bg-surface-raised'
            }`}
          >
            <BarChart2 className="w-4 h-4 pointer-events-none" />
            <span className="pointer-events-none">Distribution Visualizer</span>
          </button>
          <button
            type="button"
            role="tab"
            id="tab-btn-table"
            aria-selected={activeTab === 'table'}
            onClick={() => handleTabChange('table')}
            className={`cursor-pointer select-none touch-manipulation flex-1 sm:flex-initial flex items-center justify-center gap-2.5 px-4 sm:px-5 py-2.5 rounded-lg text-xs sm:text-sm font-bold transition-all relative z-20 ${
              activeTab === 'table'
                ? 'bg-fo-accent text-on-accent shadow-lg shadow-accent-600/40 ring-1 ring-accent-400/50'
                : 'text-slate-400 hover:text-white hover:bg-surface-raised'
            }`}
          >
            <TableIcon className="w-4 h-4 pointer-events-none" />
            <span className="pointer-events-none">Full 32 Table</span>
          </button>
          <button
            type="button"
            role="tab"
            id="tab-btn-divisions"
            aria-selected={activeTab === 'divisions'}
            onClick={() => handleTabChange('divisions')}
            className={`cursor-pointer select-none touch-manipulation flex-1 sm:flex-initial flex items-center justify-center gap-2.5 px-4 sm:px-5 py-2.5 rounded-lg text-xs sm:text-sm font-bold transition-all relative z-20 ${
              activeTab === 'divisions'
                ? 'bg-fo-accent text-on-accent shadow-lg shadow-accent-600/40 ring-1 ring-accent-400/50'
                : 'text-slate-400 hover:text-white hover:bg-surface-raised'
            }`}
          >
            <Grid className="w-4 h-4 pointer-events-none" />
            <span className="pointer-events-none">8 Divisions</span>
          </button>
        </div>

        {/* Global Model Projections vs Projections vs. Reality Pill */}
        <div role="tablist" onKeyDown={tablistKeys} className="inline-flex rounded-lg bg-surface p-1 border border-slate-800 self-start md:self-auto">
          <button
            role="tab"
            aria-selected={tableMode === 'projections'}
            type="button"
            onClick={() => handleModeChange('projections')}
            className={`cursor-pointer select-none px-3 py-1.5 text-xs font-semibold rounded-md transition-all ${
              tableMode === 'projections'
                ? 'bg-fo-accent text-on-accent shadow-sm'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            Model Projections
          </button>
          <button
            role="tab"
            aria-selected={tableMode === 'reality'}
            type="button"
            onClick={() => handleModeChange('reality')}
            className={`cursor-pointer select-none px-3 py-1.5 text-xs font-semibold rounded-md transition-all flex items-center gap-1.5 ${
              tableMode === 'reality'
                ? 'bg-fo-accent text-on-accent shadow-sm'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            <Activity className="w-3.5 h-3.5 text-emerald-400" />
            <span>Projections vs. Reality</span>
          </button>
        </div>

        {/* Filter Controls */}
        <div className="flex flex-wrap items-center gap-2.5">
          {/* Search box */}
          <div className="relative">
            <Search className="w-3.5 h-3.5 absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-500" />
            <input
              type="text"
              placeholder="Search franchise..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              className="bg-surface border border-slate-800 rounded-lg pl-8 pr-3 py-1.5 text-xs text-white placeholder-slate-500 focus:outline-none focus:border-emerald-500/50 w-40 sm:w-48"
            />
          </div>

          {/* Conference filter */}
          <div role="tablist" onKeyDown={tablistKeys} className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
            {(['All', 'AFC', 'NFC'] as const).map((conf) => (
              <button
                role="tab"
                aria-selected={selectedConference === conf}
                key={conf}
                onClick={() => setSelectedConference(conf)}
                className={`cursor-pointer select-none px-2.5 py-1 text-xs font-semibold rounded-md transition-all ${
                  selectedConference === conf
                    ? 'bg-fo-accent text-on-accent shadow-sm'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                {conf}
              </button>
            ))}
          </div>

          {/* Division dropdown */}
          <div className="flex items-center gap-1.5">
            <Filter className="w-3.5 h-3.5 text-slate-500" />
            <select
              aria-label="Filter by division"
              value={selectedDivision}
              onChange={(e) => setSelectedDivision(e.target.value)}
              className="bg-surface border border-slate-800 text-slate-300 rounded-lg px-2.5 py-1.5 text-xs focus:outline-none focus:border-emerald-500/50"
            >
              <option value="All">All Divisions</option>
              {divisions.map((div) => (
                <option key={div} value={div}>
                  {div}
                </option>
              ))}
            </select>
          </div>
        </div>
      </div>

      {/* Tab 1: Visualizer */}
      {activeTab === 'visualizer' && (
        <div className="space-y-6">
          <WinDistributionBoxWhisker teams={teams} />

          {/* Franchise Cards Grid */}
          <div className="space-y-3">
            <div className="flex items-center justify-between">
              <h3 className="text-sm font-bold text-white uppercase tracking-wider font-mono">
                Franchise Power Ranks & Win Projections ({filteredTeams.length} Teams)
              </h3>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
              {filteredTeams.map((team) => (
                <div
                  key={team.team}
                  {...followedRow(isFollowed(team.team), 'bg-surface-raised/70 border border-slate-800 rounded-xl p-4 space-y-3 hover:border-emerald-500/40 transition-all shadow-sm')}
                >
                  <div className="flex items-center justify-between border-b border-slate-800/80 pb-2.5">
                    <div className="flex items-center gap-2.5 min-w-0">
                      <TeamLogo team={team.team} size="md" />
                      <div className="min-w-0">
                        <span className="font-bold text-sm text-white block truncate"><TeamLink team={team.team}>{team.team_name}</TeamLink><FollowedTeamMark team={team.team} /></span>
                        <span className="text-[11px] sm:text-[10px] text-slate-400 font-mono">
                          {team.division} • Rank #{team.rank}
                        </span>
                      </div>
                    </div>
                    <span
                      className={`text-[11px] font-mono font-bold px-2 py-0.5 rounded ${
                        team.power_rating > 0
                          ? 'bg-emerald-500/10 text-emerald-400 border border-emerald-500/20'
                          : 'bg-red-500/10 text-red-400 border border-red-500/20'
                      }`}
                    >
                      {(team.power_rating ?? 0) > 0 ? `+${(team.power_rating ?? 0).toFixed(1)}` : (team.power_rating ?? 0).toFixed(1)}
                    </span>
                  </div>

                  <div className="grid grid-cols-2 gap-2 text-xs font-mono">
                    <div className="bg-surface/60 p-2 rounded-lg border border-slate-800/60">
                      <span className="text-[11px] sm:text-[10px] text-slate-500 block uppercase">Proj Wins</span>
                      <span className="text-white font-bold text-sm" title={team.projected_wins_unavailable_reason ?? undefined}>
                        {team.projected_wins !== null ? `${team.projected_wins.toFixed(1)}W` : 'not available'}
                      </span>
                      <span className="text-[11px] sm:text-[10px] text-slate-500 block">
                        ({team.wins_p10.toFixed(0)} - {team.wins_p90.toFixed(0)})
                      </span>
                    </div>
                    <div className="bg-surface/60 p-2 rounded-lg border border-slate-800/60">
                      <span className="text-[11px] sm:text-[10px] text-slate-500 block uppercase">Playoff Prob</span>
                      <span
                        className={`font-bold text-sm ${
                          (team.playoff_prob ?? 0) >= 0.7
                            ? 'text-emerald-400'
                            : (team.playoff_prob ?? 0) >= 0.4
                            ? 'text-cyan-400'
                            : 'text-amber-400'
                        }`}
                        title={team.playoff_prob_unavailable_reason ?? undefined}
                      >
                        {team.playoff_prob !== null ? `${(team.playoff_prob * 100).toFixed(0)}%` : 'not available'}
                      </span>
                      <span className="text-[11px] sm:text-[10px] text-slate-500 block">
                        Div: {(team.division_title_prob * 100).toFixed(0)}%
                      </span>
                    </div>
                  </div>

                  <div className="flex items-center justify-between text-[11px] font-mono text-slate-400 border-t border-slate-800/80 pt-2">
                    <span>
                      Net EPA:{' '}
                      <strong className={team.net_epa_roll > 0 ? 'text-emerald-400' : 'text-red-400'}>
                        {team.net_epa_roll > 0 ? `+${team.net_epa_roll.toFixed(3)}` : team.net_epa_roll.toFixed(3)}
                      </strong>
                    </span>
                    <span>
                      Point Diff: <strong className="text-slate-200">{team.point_diff > 0 ? `+${team.point_diff}` : team.point_diff}</strong>
                    </span>
                  </div>
                </div>
              ))}
            </div>
          </div>
        </div>
      )}

      {/* Tab 2: Full 32 Table */}
      {activeTab === 'table' && (
        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-lg">
          {/* Sub-view View Switcher info bar & CSV Export */}
          <div className="flex flex-wrap items-center justify-between px-4 py-3 border-b border-slate-800 gap-3">
            <div className="flex items-center gap-2">
              <span className="text-xs font-semibold text-slate-200">
                {tableMode === 'reality' ? 'Projections vs. Reality Table' : 'Model Projections Table'}
              </span>
              <span className="text-slate-600">•</span>
              <span className="text-xs text-slate-400 font-mono">
                {tableMode === 'reality' ? '17-Game Pace Benchmarking' : 'Monte Carlo 1,000 Sim Outcomes'}
              </span>
            </div>

            <div className="flex items-center gap-3">
              <button
                type="button"
                onClick={handleExportCsv}
                title="Export CSV"
                aria-label="Export standings table as CSV"
                data-export-exclude
                className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
              >
                <Download className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-surface/90 text-[11px] font-mono uppercase tracking-wider text-slate-400 border-b border-slate-800">
                <tr>
                  <th
                    onClick={() => handleSort('rank')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortBy === 'rank', sortOrder === 'asc')}
                    className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white"
                  >
                    <div className="flex items-center gap-1.5">
                      <span>#</span>
                      {renderSortIndicator('rank')}
                    </div>
                  </th>
                  <th
                    onClick={() => handleSort('team')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortBy === 'team', sortOrder === 'asc')}
                    className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white"
                  >
                    <div className="flex items-center gap-1.5">
                      <span>Franchise</span>
                      {renderSortIndicator('team')}
                    </div>
                  </th>
                  <th
                    onClick={() => handleSort('division')}

                    tabIndex={0}

                    onKeyDown={activateOnKey}

                    aria-sort={ariaSort(sortBy === 'division', sortOrder === 'asc')}
                    className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white"
                  >
                    <div className="flex items-center gap-1.5">
                      <span>Division</span>
                      {renderSortIndicator('division')}
                    </div>
                  </th>

                  {tableMode === 'reality' ? (
                    /* Projections vs. Reality Comparison Columns */
                    <>
                      <th
                        onClick={() => handleSort('actual_record')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'actual_record', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-center"
                      >
                        <div className="flex items-center justify-center gap-1.5">
                          <span>Actual Record (W-L-T)</span>
                          {renderSortIndicator('actual_record')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('actual_win_pct')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'actual_win_pct', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Win %</span>
                          {renderSortIndicator('actual_win_pct')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('points_for')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'points_for', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>PF</span>
                          {renderSortIndicator('points_for')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('points_against')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'points_against', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>PA</span>
                          {renderSortIndicator('points_against')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('point_diff')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'point_diff', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Point Diff</span>
                          {renderSortIndicator('point_diff')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('projected_wins')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'projected_wins', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Preseason Proj (17G)</span>
                          {renderSortIndicator('projected_wins')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('current_pace')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'current_pace', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Current Win Pace</span>
                          {renderSortIndicator('current_pace')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('performance_delta')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'performance_delta', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Performance Delta</span>
                          {renderSortIndicator('performance_delta')}
                        </div>
                      </th>
                    </>
                  ) : (
                    /* Default Model Output Columns */
                    <>
                      <th
                        onClick={() => handleSort('power_rating')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'power_rating', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Power Rating</span>
                          {renderSortIndicator('power_rating')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('net_epa_roll')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'net_epa_roll', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Net EPA/Play</span>
                          {renderSortIndicator('net_epa_roll')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('point_diff')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'point_diff', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Point Diff</span>
                          {renderSortIndicator('point_diff')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('projected_wins')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'projected_wins', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Proj Wins</span>
                          {renderSortIndicator('projected_wins')}
                        </div>
                      </th>
                      <th className="py-3.5 px-3 font-semibold text-center">
                        <span>p10 - p90 Range</span>
                      </th>
                      <th
                        onClick={() => handleSort('playoff_prob')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'playoff_prob', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Playoff %</span>
                          {renderSortIndicator('playoff_prob')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('division_title_prob')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'division_title_prob', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Div Title %</span>
                          {renderSortIndicator('division_title_prob')}
                        </div>
                      </th>
                      <th
                        onClick={() => handleSort('super_bowl_prob')}

                        tabIndex={0}

                        onKeyDown={activateOnKey}

                        aria-sort={ariaSort(sortBy === 'super_bowl_prob', sortOrder === 'asc')}
                        className="cursor-pointer py-3.5 px-3 font-semibold hover:text-white text-right"
                      >
                        <div className="flex items-center justify-end gap-1.5">
                          <span>Super Bowl %</span>
                          {renderSortIndicator('super_bowl_prob')}
                        </div>
                      </th>
                    </>
                  )}
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60 font-sans">
                {filteredTeams.map((team, idx) => (
                  <tr
                    key={team.team}
                    {...followedRow(isFollowed(team.team), 'hover:bg-slate-800/40 transition-colors group')}
                  >
                    <td className="py-3 px-3 font-mono text-slate-500 font-bold text-center">
                      {idx + 1}
                    </td>
                    <td className="py-3 px-3">
                      <div className="flex items-center gap-2.5">
                        <TeamLogo team={team.team} size="sm" />
                        <div>
                          <span className="font-bold text-white group-hover:text-emerald-400 transition-colors block">
                            <TeamLink team={team.team}>{team.team_name}</TeamLink>
                            <FollowedTeamMark team={team.team} />
                          </span>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">
                            {team.team}
                          </span>
                        </div>
                      </div>
                    </td>
                    <td className="py-3 px-3 font-mono text-slate-400">
                      {team.division}
                    </td>

                    {tableMode === 'reality' ? (
                      /* Reality vs Projections Row Data */
                      <>
                        <td className="py-3 px-3 text-center font-mono font-bold text-white">
                          {team.actual.wins}-{team.actual.losses}-{team.actual.ties}
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-medium text-slate-300">
                          {(team.actual_win_pct * 100).toFixed(1)}%
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-slate-300">
                          {team.actual.pointsFor}
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-slate-400">
                          {team.actual.pointsAgainst}
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-bold">
                          <span
                            className={
                              team.actual_pt_diff > 0
                                ? 'text-cyan-400'
                                : team.actual_pt_diff < 0
                                ? 'text-amber-400'
                                : 'text-slate-400'
                            }
                          >
                            {team.actual_pt_diff > 0 ? `+${team.actual_pt_diff}` : team.actual_pt_diff}
                          </span>
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-semibold text-slate-300" title={team.projected_wins_unavailable_reason ?? undefined}>
                          {team.projected_wins !== null ? `${team.projected_wins.toFixed(1)}W` : 'not available'}
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-bold text-white text-sm">
                          {team.current_pace.toFixed(1)}W
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-bold">
                          <span
                            className={`inline-flex items-center gap-1 px-2 py-0.5 rounded text-xs font-mono font-bold ${
                              team.performance_delta > 0
                                ? 'bg-emerald-500/20 text-emerald-300 border border-emerald-500/30'
                                : team.performance_delta < 0
                                ? 'bg-rose-500/20 text-rose-300 border border-rose-500/30'
                                : 'bg-slate-800 text-slate-400'
                            }`}
                          >
                            {team.performance_delta > 0 ? (
                              <TrendingUp className="w-3 h-3 text-emerald-400" />
                            ) : team.performance_delta < 0 ? (
                              <TrendingDown className="w-3 h-3 text-rose-400" />
                            ) : null}
                            {team.performance_delta > 0
                              ? `+${team.performance_delta.toFixed(1)}`
                              : team.performance_delta.toFixed(1)}
                          </span>
                        </td>
                      </>
                    ) : (
                      /* Standard Projections Row Data */
                      <>
                        <td className="py-3 px-3 text-right font-mono font-bold">
                          <span className={(team.power_rating ?? 0) > 0 ? 'text-emerald-400' : 'text-red-400'}>
                            {(team.power_rating ?? 0) > 0 ? `+${(team.power_rating ?? 0).toFixed(2)}` : (team.power_rating ?? 0).toFixed(2)}
                          </span>
                        </td>
                        <td className="py-3 px-3 text-right font-mono">
                          <span className={team.net_epa_roll > 0 ? 'text-emerald-400' : 'text-red-400'}>
                            {team.net_epa_roll > 0 ? `+${team.net_epa_roll.toFixed(3)}` : team.net_epa_roll.toFixed(3)}
                          </span>
                        </td>
                        <td className="py-3 px-3 text-right font-mono">
                          <span className={team.point_diff > 0 ? 'text-cyan-400' : team.point_diff < 0 ? 'text-amber-400' : 'text-slate-400'}>
                            {team.point_diff > 0 ? `+${team.point_diff}` : team.point_diff}
                          </span>
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-bold text-white text-sm" title={team.projected_wins_unavailable_reason ?? undefined}>
                          {team.projected_wins !== null ? team.projected_wins.toFixed(1) : 'not available'}
                        </td>
                        <td className="py-3 px-3 text-center font-mono text-slate-400 text-[11px]">
                          {team.wins_p10.toFixed(0)} - {team.wins_p90.toFixed(0)} W
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-bold">
                          <span
                            className={
                              (team.playoff_prob ?? 0) >= 0.70
                                ? 'text-emerald-400'
                                : (team.playoff_prob ?? 0) >= 0.40
                                ? 'text-cyan-400'
                                : 'text-amber-400'
                            }
                            title={team.playoff_prob_unavailable_reason ?? undefined}
                          >
                            {team.playoff_prob !== null ? `${(team.playoff_prob * 100).toFixed(1)}%` : 'not available'}
                          </span>
                        </td>
                        <td className="py-3 px-3 text-right font-mono text-slate-300">
                          {(team.division_title_prob * 100).toFixed(1)}%
                        </td>
                        <td className="py-3 px-3 text-right font-mono font-bold text-amber-400">
                          {(team.super_bowl_prob * 100).toFixed(1)}%
                        </td>
                      </>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* Tab 3: 8 Divisions View */}
      {activeTab === 'divisions' && (
        <div className="space-y-6">
          <div className="flex items-center justify-between text-xs text-slate-400 font-mono px-1">
            <span>
              {tableMode === 'reality'
                ? 'Sorted by Actual Win % • Benchmarked against 17-Game Pace'
                : 'Sorted by Monte Carlo Projected Wins'}
            </span>
            <span>8 Divisions • 32 Franchises</span>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
            {divisions.map((divName) => {
              const divTeams = enrichedTeams
                .filter((t) => t.division === divName)
                .sort((a, b) => {
                  if (tableMode === 'reality') {
                    // Sort by actual win pct descending, then current pace
                    return (
                      b.actual_win_pct - a.actual_win_pct ||
                      b.current_pace - a.current_pace ||
                      b.actual_pt_diff - a.actual_pt_diff
                    );
                  }
                  return (b.projected_wins ?? -1) - (a.projected_wins ?? -1);
                });
              const isAfc = divName.startsWith('AFC');

              return (
                <div
                  key={divName}
                  className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-md flex flex-col justify-between"
                >
                  <div className="p-3 bg-surface/80 border-b border-slate-800 flex items-center justify-between">
                    <span className="font-bold text-xs text-white font-mono flex items-center gap-1.5">
                      <span className={`w-2 h-2 rounded-full ${isAfc ? 'bg-red-500' : 'bg-blue-500'}`} />
                      {divName}
                    </span>
                    <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">4 Teams</span>
                  </div>

                  <div className="p-2 space-y-1.5 divide-y divide-slate-800/40">
                    {divTeams.map((team, idx) => (
                      <div
                        key={team.team}
                        {...followedRow(isFollowed(team.team), 'pt-1.5 first:pt-0 flex items-center justify-between hover:bg-slate-800/40 p-1.5 rounded-lg transition-colors')}
                      >
                        <div className="flex items-center gap-2 min-w-0">
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-500 font-bold w-3">
                            {idx + 1}
                          </span>
                          <TeamLogo team={team.team} size="sm" />
                          <div className="min-w-0">
                            <span className="font-semibold text-xs text-white block truncate">
                              <TeamLink team={team.team}>{team.team_name}</TeamLink>
                              <FollowedTeamMark team={team.team} />
                            </span>
                            {tableMode === 'reality' ? (
                              <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                                {team.actual.wins}-{team.actual.losses}-{team.actual.ties} • Diff:{' '}
                                <strong
                                  className={
                                    team.actual_pt_diff > 0
                                      ? 'text-cyan-400'
                                      : team.actual_pt_diff < 0
                                      ? 'text-amber-400'
                                      : 'text-slate-400'
                                  }
                                >
                                  {team.actual_pt_diff > 0 ? `+${team.actual_pt_diff}` : team.actual_pt_diff}
                                </strong>
                              </span>
                            ) : (
                              <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                                PO: {team.playoff_prob !== null ? `${(team.playoff_prob * 100).toFixed(0)}%` : 'not available'} • Div: {(team.division_title_prob * 100).toFixed(0)}%
                              </span>
                            )}
                          </div>
                        </div>

                        <div className="text-right flex-shrink-0">
                          {tableMode === 'reality' ? (
                            <>
                              <span className="text-xs font-mono font-bold text-white block">
                                {team.current_pace.toFixed(1)}W pace
                              </span>
                              <span
                                className={`inline-flex items-center gap-0.5 text-[11px] sm:text-[10px] font-mono font-bold ${
                                  team.performance_delta > 0
                                    ? 'text-emerald-400'
                                    : team.performance_delta < 0
                                    ? 'text-rose-400'
                                    : 'text-slate-400'
                                }`}
                              >
                                {team.performance_delta > 0 ? (
                                  <TrendingUp className="w-2.5 h-2.5" />
                                ) : team.performance_delta < 0 ? (
                                  <TrendingDown className="w-2.5 h-2.5" />
                                ) : null}
                                {team.performance_delta > 0
                                  ? `+${team.performance_delta.toFixed(1)}W`
                                  : `${team.performance_delta.toFixed(1)}W`}
                              </span>
                            </>
                          ) : (
                            <>
                              <span className="text-xs font-mono font-bold text-white block" title={team.projected_wins_unavailable_reason ?? undefined}>
                                {team.projected_wins !== null ? `${team.projected_wins.toFixed(1)}W` : 'not available'}
                              </span>
                              <span
                                className={`text-[11px] sm:text-[10px] font-mono ${
                                  team.power_rating > 0 ? 'text-emerald-400' : 'text-red-400'
                                }`}
                              >
                                {(team.power_rating ?? 0) > 0 ? `+${(team.power_rating ?? 0).toFixed(1)}` : (team.power_rating ?? 0).toFixed(1)}
                              </span>
                            </>
                          )}
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
};
