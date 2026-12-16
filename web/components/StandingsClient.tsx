'use client';

import React, { useState, useMemo, useEffect } from 'react';
import { TeamProjection, ModelMetadata, ActualTeamRecord } from '@/lib/types';
import { enrichTeamsWithActuals } from '@/lib/standings';
import {
  Trophy,
  TrendingUp,
  TrendingDown,
  Filter,
  ArrowUpDown,
  ArrowUp,
  ArrowDown,
  ShieldAlert,
  Award,
  BarChart2,
  Table,
  ArrowRight,
  Download,
  Film,
  Activity,
  Flame,
  Snowflake,
} from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { PlayoffContendersBoxWhisker } from '@/components/PlayoffContendersBoxWhisker';
import { exportToCsv } from '@/lib/exportToCsv';
import type { VisualMediaItem } from '@/lib/visualMedia';
import { BASE_PATH } from '@/lib/basePath';
import { useTableScrollHint } from '@/lib/useTableScrollHint';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, MlbFollowedStyles, followedRow, useMlbFollowed } from '@/components/myTeams/MlbMyTeams';

interface StandingsClientProps {
  teams: TeamProjection[];
  metadata?: ModelMetadata;
  /** GIF items from visual_media_index.json (loaded by the server page). */
  mediaItems: VisualMediaItem[];
  actualRecords?: Record<string, ActualTeamRecord>;
  initialTab?: 'visualizer' | 'table' | 'gallery';
  initialTableMode?: 'projections' | 'reality';
}

export type StandingsSortField =
  | 'rank'
  | 'team'
  | 'league'
  | 'division'
  | 'ensemble_mean_wins'
  | 'win_pct'
  | 'elo_rating'
  | 'luck_wins'
  | 'percentile_range'
  | 'ensemble_playoff_prob'
  | 'ensemble_title_prob'
  | 'actual_record'
  | 'actual_win_pct'
  | 'actual_run_diff'
  | 'current_pace'
  | 'performance_delta';

export const StandingsClient: React.FC<StandingsClientProps> = ({
  teams,
  mediaItems,
  actualRecords = {},
  initialTab = 'visualizer',
  initialTableMode = 'projections',
}) => {
  const [activeTab, setActiveTab] = useState<'visualizer' | 'table' | 'gallery'>(initialTab);
  // My Teams (front-office#316): followed MLB teams; none on the server and first paint.
  const { isFollowed } = useMlbFollowed();
  const [tableMode, setTableMode] = useState<'projections' | 'reality'>(initialTableMode);
  const [selectedLeague, setSelectedLeague] = useState<'All' | 'AL' | 'NL'>('All');
  const [selectedDivision, setSelectedDivision] = useState<string>('All');
  const [selectedGifId, setSelectedGifId] = useState<string>(mediaItems[0]?.id ?? '');
  const [sortBy, setSortBy] = useState<StandingsSortField>(
    initialTableMode === 'reality' ? 'performance_delta' : 'ensemble_mean_wins'
  );
  const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('desc');
  const { scrollRef: tableScrollRef, showScrollHint, onScroll: handleTableScroll } = useTableScrollHint<HTMLDivElement>();

  useEffect(() => {
    if (typeof window !== 'undefined') {
      const params = new URLSearchParams(window.location.search);
      const tabParam = params.get('view') || params.get('tab');
      if (tabParam === 'table' || tabParam === 'visualizer' || tabParam === 'gallery') {
        setActiveTab(tabParam);
      }
      const modeParam = params.get('mode');
      if (modeParam === 'reality' || modeParam === 'projections') {
        setTableMode(modeParam);
        setSortBy(modeParam === 'reality' ? 'performance_delta' : 'ensemble_mean_wins');
        setSortOrder('desc');
        if (modeParam === 'reality' && !tabParam) {
          setActiveTab('table');
        }
      }
    }
  }, []);

  const handleTabChange = (tab: 'visualizer' | 'table' | 'gallery') => {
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
      setActiveTab('table');
      setSortBy('performance_delta');
      setSortOrder('desc');
    } else {
      setSortBy('ensemble_mean_wins');
      setSortOrder('desc');
    }
    if (typeof window !== 'undefined') {
      const url = new URL(window.location.href);
      url.searchParams.set('mode', mode);
      if (mode === 'reality') {
        url.searchParams.set('view', 'table');
      }
      window.history.replaceState(null, '', url.toString());
    }
  };

  const divisions = useMemo(() => {
    const set = new Set(teams.map((t) => t.division));
    return Array.from(set).sort();
  }, [teams]);

  const enrichedTeams = useMemo(
    () => enrichTeamsWithActuals(teams, actualRecords),
    [teams, actualRecords]
  );

  const hasActualGames = useMemo(
    () => enrichedTeams.some((t) => t.actual_gp > 0),
    [enrichedTeams]
  );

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
        if (selectedLeague !== 'All' && t.league !== selectedLeague) return false;
        if (selectedDivision !== 'All' && t.division !== selectedDivision) return false;
        return true;
      })
      .sort((a, b) => {
        let cmp = 0;
        if (sortBy === 'team') {
          cmp = a.team_name.localeCompare(b.team_name);
        } else if (sortBy === 'league') {
          cmp = a.league.localeCompare(b.league) || b.ensemble_mean_wins - a.ensemble_mean_wins;
        } else if (sortBy === 'division') {
          cmp = a.division.localeCompare(b.division) || b.ensemble_mean_wins - a.ensemble_mean_wins;
        } else if (sortBy === 'rank') {
          cmp = (a.rank ?? 0) - (b.rank ?? 0);
        } else if (sortBy === 'percentile_range') {
          const rangeA = a.ensemble_p90 - a.ensemble_p10;
          const rangeB = b.ensemble_p90 - b.ensemble_p10;
          cmp = rangeA - rangeB;
        } else if (sortBy === 'actual_record') {
          cmp = (a.actual.wins - a.actual.losses) - (b.actual.wins - b.actual.losses) || a.actual_win_pct - b.actual_win_pct;
        } else if (sortBy === 'actual_win_pct') {
          cmp = a.actual_win_pct - b.actual_win_pct;
        } else if (sortBy === 'actual_run_diff') {
          cmp = a.actual_run_diff - b.actual_run_diff;
        } else if (sortBy === 'current_pace') {
          cmp = a.current_pace - b.current_pace;
        } else if (sortBy === 'performance_delta') {
          cmp = a.performance_delta - b.performance_delta;
        } else {
          const valA = (a[sortBy as keyof TeamProjection] as number) ?? 0;
          const valB = (b[sortBy as keyof TeamProjection] as number) ?? 0;
          cmp = valA - valB;
        }
        return sortOrder === 'desc' ? -cmp : cmp;
      });
  }, [enrichedTeams, selectedLeague, selectedDivision, sortBy, sortOrder]);

  const handleSort = (field: StandingsSortField) => {
    if (sortBy === field) {
      setSortOrder(sortOrder === 'asc' ? 'desc' : 'asc');
    } else {
      setSortBy(field);
      if (field === 'team' || field === 'league' || field === 'division' || field === 'rank') {
        setSortOrder('asc');
      } else {
        setSortOrder('desc');
      }
    }
  };

  const renderSortIndicator = (field: StandingsSortField) => {
    if (sortBy !== field) {
      return (
        <ArrowUpDown className="w-3.5 h-3.5 text-slate-400 opacity-40 group-hover:opacity-100 transition-opacity" />
      );
    }
    return sortOrder === 'asc' ? (
      <ArrowUp className="w-3.5 h-3.5 text-indigo-400 font-bold" />
    ) : (
      <ArrowDown className="w-3.5 h-3.5 text-indigo-400 font-bold" />
    );
  };

  const handleExportCsv = () => {
    if (tableMode === 'reality') {
      exportToCsv(
        filteredTeams.map((t) => ({
          team: t.team,
          full_name: t.full_name,
          league: t.league,
          division: t.division,
          actual_record: `${t.actual.wins}-${t.actual.losses}`,
          actual_win_pct: `.${Math.round(t.actual_win_pct * 1000).toString().padStart(3, '0')}`,
          run_diff: t.actual_run_diff > 0 ? `+${t.actual_run_diff}` : `${t.actual_run_diff}`,
          projected_wins: t.projected_wins.toFixed(1),
          current_pace_162g: t.current_pace.toFixed(1),
          performance_delta: (t.performance_delta > 0 ? '+' : '') + t.performance_delta.toFixed(1),
        })),
        [
          { key: 'team', label: 'Team' },
          { key: 'full_name', label: 'Franchise' },
          { key: 'league', label: 'League' },
          { key: 'division', label: 'Division' },
          { key: 'actual_record', label: 'Actual Record' },
          { key: 'actual_win_pct', label: 'Win %' },
          { key: 'run_diff', label: 'Run Diff' },
          { key: 'projected_wins', label: 'Projected Wins (162G)' },
          { key: 'current_pace_162g', label: '162G Win Pace' },
          { key: 'performance_delta', label: 'Performance Delta' },
        ],
        'mlb-standings-vs-projections'
      );
      return;
    }

    exportToCsv(
      filteredTeams as unknown as Record<string, unknown>[],
      [
        { key: 'rank', label: 'Rank' },
        { key: 'full_name', label: 'Franchise' },
        { key: 'division', label: 'Division' },
        { key: 'ensemble_mean_wins', label: 'Proj Wins' },
        { key: 'proj_losses', label: 'Proj Losses' },
        { key: 'win_pct', label: 'Win %' },
        { key: 'elo_rating', label: 'Elo' },
        { key: 'luck_wins', label: 'Pythag Luck' },
        { key: 'ensemble_p10', label: 'P10 Wins' },
        { key: 'ensemble_p50', label: 'P50 Wins' },
        { key: 'ensemble_p90', label: 'P90 Wins' },
        { key: 'ensemble_playoff_prob', label: 'Playoff %' },
        { key: 'ensemble_title_prob', label: 'World Series %' },
      ],
      'mlb-standings'
    );
  };

  const topTitleFavorite = [...teams].sort(
    (a, b) => b.ensemble_title_prob - a.ensemble_title_prob
  )[0];
  const topWinProjected = [...teams].sort(
    (a, b) => b.ensemble_mean_wins - a.ensemble_mean_wins
  )[0];
  const mostVolatileTeam = [...teams].sort(
    (a, b) => b.ensemble_sd_wins - a.ensemble_sd_wins
  )[0];

  return (
    <div className="space-y-6">
      <MlbFollowedStyles />
      {/* Top Stat Highlights */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topTitleFavorite?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-amber-500/20 text-amber-400 rounded-md border border-amber-500/30 shadow">
              <Trophy className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-xs text-slate-400 uppercase font-semibold">
              World Series Favorite
            </div>
            <div className="text-lg font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topTitleFavorite?.team}>{topTitleFavorite?.team_name}</TeamLink></span>
              <span className="text-xs font-semibold text-amber-400 flex-shrink-0">
                {(topTitleFavorite?.ensemble_title_prob * 100).toFixed(1)}%
              </span>
            </div>
            <div className="text-xs text-slate-400">
              {topTitleFavorite?.ensemble_mean_wins.toFixed(1)}W • Pennant{' '}
              {(topTitleFavorite?.win_pennant_prob * 100).toFixed(1)}%
            </div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topWinProjected?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-emerald-500/20 text-emerald-400 rounded-md border border-emerald-500/30 shadow">
              <TrendingUp className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-xs text-slate-400 uppercase font-semibold">
              Top Projected Club
            </div>
            <div className="text-lg font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topWinProjected?.team}>{topWinProjected?.team_name}</TeamLink></span>
              <span className="text-xs font-semibold text-emerald-400 flex-shrink-0">
                {topWinProjected?.ensemble_mean_wins.toFixed(1)}W
              </span>
            </div>
            <div className="text-xs text-slate-400">
              Win Pct .{Math.round((topWinProjected?.win_pct ?? 0.5) * 1000)} • Elo{' '}
              {topWinProjected?.elo_rating.toFixed(0)}
            </div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-4">
          <div className="p-3 bg-indigo-500/10 text-indigo-400 rounded-lg flex-shrink-0">
            <Award className="w-6 h-6" />
          </div>
          <div>
            <div className="text-xs text-slate-400 uppercase font-semibold">
              Monte Carlo Engine
            </div>
            <div className="text-xl font-bold text-white">10K Bracket / 1K Season</div>
            <div className="text-xs text-slate-400">2,430 Games / Season (4 Variants)</div>
          </div>
        </div>

        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={mostVolatileTeam?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-rose-500/20 text-rose-400 rounded-md border border-rose-500/30 shadow">
              <ShieldAlert className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-xs text-slate-400 uppercase font-semibold">
              Highest Season Variance
            </div>
            <div className="text-lg font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={mostVolatileTeam?.team}>{mostVolatileTeam?.team_name}</TeamLink></span>
              <span className="text-xs font-semibold text-rose-400 flex-shrink-0">
                ±{mostVolatileTeam?.ensemble_sd_wins.toFixed(1)} SD
              </span>
            </div>
            <div className="text-xs text-slate-400">
              Range: {mostVolatileTeam?.ensemble_p10.toFixed(0)} –{' '}
              {mostVolatileTeam?.ensemble_p90.toFixed(0)} wins
            </div>
          </div>
        </div>
      </div>

      {/* View Switcher: Playoff Contenders Snapshot vs Full League Standings Table */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3 border-b border-slate-800 pb-3">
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
                ? 'bg-accent-600 text-fo-on-accent shadow-lg shadow-accent-600/40 ring-1 ring-accent-400/50'
                : 'text-slate-400 hover:text-white hover:bg-surface-raised'
            }`}
          >
            <BarChart2 className="w-4 h-4 pointer-events-none" />
            <span className="pointer-events-none">Postseason Contenders (Box-Whisker)</span>
            <span
              className={`text-[11px] sm:text-[10px] px-2 py-0.5 rounded font-mono pointer-events-none ${
                activeTab === 'visualizer'
                  ? 'border border-current text-fo-on-accent font-bold'
                  : 'bg-slate-800 text-slate-400'
              }`}
            >
              Visualizer
            </span>
          </button>

          <button
            type="button"
            role="tab"
            id="tab-btn-gallery"
            aria-selected={activeTab === 'gallery'}
            onClick={() => handleTabChange('gallery')}
            className={`cursor-pointer select-none touch-manipulation flex-1 sm:flex-initial flex items-center justify-center gap-2.5 px-4 sm:px-5 py-2.5 rounded-lg text-xs sm:text-sm font-bold transition-all relative z-20 ${
              activeTab === 'gallery'
                ? 'bg-accent-600 text-fo-on-accent shadow-lg shadow-accent-600/40 ring-1 ring-accent-400/50'
                : 'text-slate-400 hover:text-white hover:bg-surface-raised'
            }`}
          >
            <Film className="w-4 h-4 pointer-events-none" />
            <span className="pointer-events-none">Animated GIF Races & Postseason</span>
            <span
              className={`text-[11px] sm:text-[10px] px-2 py-0.5 rounded font-mono pointer-events-none ${
                activeTab === 'gallery' ? 'border border-current text-fo-on-accent font-bold' : 'bg-slate-800 text-slate-400'
              }`}
            >
              20 GIFs
            </span>
          </button>

          <button
            type="button"
            role="tab"
            id="tab-btn-table"
            aria-selected={activeTab === 'table'}
            onClick={() => handleTabChange('table')}
            className={`cursor-pointer select-none touch-manipulation flex-1 sm:flex-initial flex items-center justify-center gap-2.5 px-4 sm:px-5 py-2.5 rounded-lg text-xs sm:text-sm font-bold transition-all relative z-20 ${
              activeTab === 'table'
                ? 'bg-accent-600 text-fo-on-accent shadow-lg shadow-accent-600/40 ring-1 ring-accent-400/50'
                : 'text-slate-400 hover:text-white hover:bg-surface-raised'
            }`}
          >
            <Table className="w-4 h-4 pointer-events-none" />
            <span className="pointer-events-none">Full MLB Standings (30 Clubs)</span>
            <span
              className={`text-[11px] sm:text-[10px] px-2 py-0.5 rounded font-mono pointer-events-none ${
                activeTab === 'table' ? 'border border-current text-fo-on-accent font-bold' : 'bg-slate-800 text-slate-400'
              }`}
            >
              Full Table
            </span>
          </button>
        </div>

        <div className="flex flex-wrap items-center justify-between lg:justify-end gap-3">
          {/* Projections vs. Actual View Toggle */}
          <div
            className="inline-flex rounded-lg bg-surface p-1 border border-slate-800"
            role="group"
            aria-label="Standings table mode"
          >
            <button
              type="button"
              onClick={() => handleModeChange('projections')}
              aria-pressed={tableMode === 'projections'}
              className={`cursor-pointer select-none px-3 py-1.5 text-xs font-semibold rounded-md transition-all ${
                tableMode === 'projections'
                  ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              Model Projections
            </button>
            <button
              type="button"
              onClick={() => handleModeChange('reality')}
              aria-pressed={tableMode === 'reality'}
              className={`cursor-pointer select-none px-3 py-1.5 text-xs font-semibold rounded-md transition-all flex items-center gap-1.5 ${
                tableMode === 'reality'
                  ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              <Activity className="w-3.5 h-3.5 text-emerald-400" />
              <span>Projections vs. Actual</span>
            </button>
          </div>

          {activeTab === 'visualizer' && (
            <button
              type="button"
              onClick={() => handleTabChange('table')}
              className="text-xs text-indigo-400 hover:text-indigo-300 font-semibold flex items-center gap-1"
            >
              <span>Explore all 30 franchises</span>
              <ArrowRight className="w-3.5 h-3.5" />
            </button>
          )}
        </div>
      </div>

      {/* Tab 3: Animated GIF Visual Media Dropdown & Player */}
      {activeTab === 'gallery' && (
        <div className="space-y-6">
          <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 sm:p-5 flex flex-col md:flex-row md:items-center justify-between gap-4">
            <div className="space-y-1">
              <div className="flex items-center gap-2">
                <span className="text-[11px] font-mono font-bold uppercase tracking-wider px-2 py-0.5 rounded bg-sky-500/20 text-sky-300 border border-sky-500/30">
                  2026 Year-End Media
                </span>
                <span className="text-xs text-slate-400">{mediaItems.length} Full-Length Animated Loops</span>
              </div>
              <h3 className="text-base font-bold text-white">Select Visualizer Animation</h3>
              <p className="text-xs text-slate-400 max-w-xl">
                Choose from regular season division races, October postseason paths, macro momentum trends, and sabermetric scatters.
              </p>
            </div>

            <div className="w-full md:w-96 flex-shrink-0">
              <label htmlFor="landing-gif-dropdown" className="block text-[11px] font-mono uppercase font-bold text-slate-400 mb-1.5">
                Animation Dropdown Selector
              </label>
              <select
                id="landing-gif-dropdown"
                value={selectedGifId}
                onChange={(e) => setSelectedGifId(e.target.value)}
                className="w-full bg-slate-900 border border-sky-500/40 text-white font-semibold text-xs sm:text-sm rounded-lg px-3 py-2.5 focus:outline-none focus:ring-2 focus:ring-sky-500 shadow-lg cursor-pointer"
              >
                <optgroup label="Standings & Team Parity">
                  {mediaItems.filter((m) => m.phase === 1).map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.title}
                    </option>
                  ))}
                </optgroup>
                <optgroup label="Postseason & World Series">
                  {mediaItems.filter((m) => m.phase === 2).map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.title}
                    </option>
                  ))}
                </optgroup>
                <optgroup label="Season Trends">
                  {mediaItems.filter((m) => m.phase === 3).map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.title}
                    </option>
                  ))}
                </optgroup>
                <optgroup label="Sabermetrics & Player Tracking">
                  {mediaItems.filter((m) => m.phase === 4).map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.title}
                    </option>
                  ))}
                </optgroup>
                <optgroup label="Season Recap">
                  {mediaItems.filter((m) => m.phase === 5).map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.title}
                    </option>
                  ))}
                </optgroup>
              </select>
            </div>
          </div>

          {/* Player Container */}
          {(() => {
            const currentItem = mediaItems.find((m) => m.id === selectedGifId) || mediaItems[0];
            if (!currentItem) return null;
            return (
              <div className="rounded-2xl border border-slate-800 bg-slate-900/60 p-4 sm:p-6 space-y-4 shadow-xl">
                <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 border-b border-slate-800/80 pb-4">
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="text-[11px] sm:text-[10px] font-mono uppercase font-bold px-2 py-0.5 rounded bg-sky-500/20 text-sky-300 border border-sky-500/30">
                        {currentItem.categoryLabel}
                      </span>
                    </div>
                    <h4 className="text-lg sm:text-xl font-bold text-white mt-1">{currentItem.title}</h4>
                    <p className="text-xs sm:text-sm text-slate-300/90 mt-0.5 max-w-2xl">
                      {currentItem.description}
                    </p>
                  </div>
                  <div className="flex items-center gap-2 self-start sm:self-center">
                    <a
                      href={`${BASE_PATH}/media/${currentItem.filename}`}
                      download={currentItem.filename}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-semibold rounded-lg bg-sky-500/20 hover:bg-sky-500/30 text-sky-200 border border-sky-500/40 transition-colors"
                    >
                      <Download className="w-3.5 h-3.5" />
                      Download GIF
                    </a>
                  </div>
                </div>

                <div className="relative aspect-[16/9.5] w-full max-w-5xl mx-auto rounded-xl overflow-hidden bg-slate-950 border border-slate-800/80 flex items-center justify-center shadow-2xl">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img
                    src={`${BASE_PATH}/media/${currentItem.filename}`}
                    alt={currentItem.title}
                    className="w-full h-full object-contain"
                  />
                </div>
              </div>
            );
          })()}
        </div>
      )}

      {/* Tab 1: Box-Whisker Visualizer */}
      {activeTab === 'visualizer' && <PlayoffContendersBoxWhisker teams={teams} />}

      {/* Tab 2: Full Standings Table */}
      {activeTab === 'table' && (
        <div className="space-y-4">
          {tableMode === 'reality' && hasActualGames && (
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {/* Overperformers Podium */}
              <div className="bg-gradient-to-br from-emerald-950/30 via-surface-raised/80 to-surface-raised/60 border border-emerald-500/30 rounded-2xl p-4 shadow-lg">
                <div className="flex items-center justify-between mb-3 border-b border-emerald-500/20 pb-2">
                  <div className="flex items-center gap-2">
                    <div className="p-1.5 rounded-lg bg-emerald-500/20 text-emerald-400">
                      <Flame className="w-4 h-4" />
                    </div>
                    <h3 className="text-xs font-bold font-mono tracking-wide text-emerald-300">
                      League Overperformers (vs Projections)
                    </h3>
                  </div>
                  <span className="text-[11px] sm:text-[10px] font-mono px-2 py-0.5 rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/20">
                    162G Pace Delta &gt; 0
                  </span>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                  {topOverperformers.map((t, idx) => (
                    <div
                      key={t.team}
                      {...followedRow(
                        isFollowed(t.team),
                        'bg-surface/70 border border-slate-800/90 rounded-xl p-3 flex flex-col justify-between hover:border-emerald-500/40 transition-colors shadow-sm',
                      )}
                    >
                      <div className="flex items-center gap-2 mb-2">
                        <span className="text-[11px] sm:text-[10px] font-mono font-bold text-slate-400 w-3">#{idx + 1}</span>
                        <TeamLogo team={t.team} size="sm" />
                        <div className="min-w-0">
                          <span className="font-bold text-xs text-white block truncate"><TeamLink team={t.team}>{t.team_name}</TeamLink><FollowedTeamMark team={t.team} /></span>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                            {t.actual.wins}-{t.actual.losses} (.{Math.round(t.actual_win_pct * 1000).toString().padStart(3, '0')})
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
                    <h3 className="text-xs font-bold font-mono tracking-wide text-rose-300">
                      League Underperformers (vs Projections)
                    </h3>
                  </div>
                  <span className="text-[11px] sm:text-[10px] font-mono px-2 py-0.5 rounded bg-rose-500/10 text-rose-400 border border-rose-500/20">
                    162G Pace Delta &lt; 0
                  </span>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                  {topUnderperformers.map((t, idx) => (
                    <div
                      key={t.team}
                      {...followedRow(
                        isFollowed(t.team),
                        'bg-surface/70 border border-slate-800/90 rounded-xl p-3 flex flex-col justify-between hover:border-rose-500/40 transition-colors shadow-sm',
                      )}
                    >
                      <div className="flex items-center gap-2 mb-2">
                        <span className="text-[11px] sm:text-[10px] font-mono font-bold text-slate-400 w-3">#{idx + 1}</span>
                        <TeamLogo team={t.team} size="sm" />
                        <div className="min-w-0">
                          <span className="font-bold text-xs text-white block truncate"><TeamLink team={t.team}>{t.team_name}</TeamLink><FollowedTeamMark team={t.team} /></span>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                            {t.actual.wins}-{t.actual.losses} (.{Math.round(t.actual_win_pct * 1000).toString().padStart(3, '0')})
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
          )}

          {/* Filter & Sort Controls */}
          <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 flex flex-wrap items-center justify-between gap-4">
            <div className="flex flex-wrap items-center gap-3">
              <div className="flex items-center gap-2 text-xs text-slate-400">
                <Filter className="w-4 h-4 text-indigo-400" />
                <span className="font-semibold uppercase">League:</span>
              </div>
              <div className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
                {(['All', 'AL', 'NL'] as const).map((lg) => (
                  <button
                    key={lg}
                    type="button"
                    onClick={() => {
                      setSelectedLeague(lg);
                      setSelectedDivision('All');
                    }}
                    className={`px-3 py-1 min-h-[24px] min-w-[24px] flex items-center justify-center text-xs font-semibold rounded-md transition-all ${
                      selectedLeague === lg
                        ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                        : 'text-slate-400 hover:text-white'
                    }`}
                  >
                    {lg === 'All' ? 'All MLB' : lg}
                  </button>
                ))}
              </div>

              <select aria-label="Filter by division"
                value={selectedDivision}
                onChange={(e) => setSelectedDivision(e.target.value)}
                className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-1.5 focus:outline-none focus:border-indigo-500"
              >
                <option value="All">All 6 Divisions</option>
                {divisions.map((d) => (
                  <option key={d} value={d}>
                    {d}
                  </option>
                ))}
              </select>

              {tableMode === 'reality' && (
                <div className="flex items-center gap-2">
                  <span className="text-xs font-semibold uppercase text-slate-400">Sort:</span>
                  <div className="inline-flex rounded-lg bg-surface p-1 border border-slate-800" role="group" aria-label="Sort projections vs actual">
                    {([
                      { field: 'performance_delta', label: 'Delta' },
                      { field: 'actual_win_pct', label: 'Win %' },
                      { field: 'actual_run_diff', label: 'Run Diff' },
                    ] as const).map(({ field, label }) => (
                      <button
                        key={field}
                        type="button"
                        onClick={() => handleSort(field)}
                        aria-pressed={sortBy === field}
                        className={`px-2.5 py-1 min-h-[24px] text-xs font-semibold rounded-md transition-all ${
                          sortBy === field
                            ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                            : 'text-slate-400 hover:text-white'
                        }`}
                      >
                        {label}
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>

            <div className="flex items-center gap-3">
              <div className="text-xs text-slate-400 font-mono">
                Showing <span className="text-white font-bold">{filteredTeams.length}</span> of 30 MLB
                Franchises
              </div>
              <button
                type="button"
                onClick={handleExportCsv}
                title="Export CSV"
                aria-label="Export table as CSV"
                data-export-exclude
                className="p-1.5 min-h-[24px] min-w-[24px] flex items-center justify-center rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
              >
                <Download className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>

          {/* Main Standings Table */}
          <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-xl relative">
            <div className="overflow-x-auto" ref={tableScrollRef} onScroll={handleTableScroll}>
              <table className="w-full text-left border-collapse">
                <thead>
                  <tr className="border-b border-slate-800 bg-surface/80 text-[11px] font-bold uppercase tracking-wider text-slate-400">
                    <th
                      aria-sort={sortBy === 'rank' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('rank'); } }}
                      onClick={() => handleSort('rank')}
                      className="py-3.5 px-3 cursor-pointer hover:text-white group select-none hidden sm:table-cell"
                    >
                      <div className="flex items-center gap-1">
                        <span>Rk</span>
                        {renderSortIndicator('rank')}
                      </div>
                    </th>
                    <th
                      aria-sort={sortBy === 'team' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('team'); } }}
                      onClick={() => handleSort('team')}
                      className="py-3.5 px-4 cursor-pointer hover:text-white group select-none sticky left-0 z-20 bg-surface border-r border-slate-800"
                    >
                      <div className="flex items-center gap-1">
                        <span>Franchise</span>
                        {renderSortIndicator('team')}
                      </div>
                    </th>
                    {tableMode === 'reality' && (
                      <th
                        aria-sort={sortBy === 'league' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                        tabIndex={0}
                        onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('league'); } }}
                        onClick={() => handleSort('league')}
                        className="py-3.5 px-3 text-center cursor-pointer hover:text-white group select-none hidden sm:table-cell"
                      >
                        <div className="flex items-center justify-center gap-1">
                          <span>League</span>
                          {renderSortIndicator('league')}
                        </div>
                      </th>
                    )}
                    <th
                      aria-sort={sortBy === 'division' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                      tabIndex={0}
                      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('division'); } }}
                      onClick={() => handleSort('division')}
                      className="py-3.5 px-3 cursor-pointer hover:text-white group select-none hidden sm:table-cell"
                    >
                      <div className="flex items-center gap-1">
                        <span>Div</span>
                        {renderSortIndicator('division')}
                      </div>
                    </th>
                    {tableMode === 'reality' ? (
                      <>
                        <th
                          aria-sort={sortBy === 'actual_record' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('actual_record'); } }}
                          onClick={() => handleSort('actual_record')}
                          className="py-3.5 px-3 text-center cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-center gap-1">
                            <span>Actual Record (W-L)</span>
                            {renderSortIndicator('actual_record')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'actual_win_pct' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('actual_win_pct'); } }}
                          onClick={() => handleSort('actual_win_pct')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Win %</span>
                            {renderSortIndicator('actual_win_pct')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'actual_run_diff' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('actual_run_diff'); } }}
                          onClick={() => handleSort('actual_run_diff')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Run Diff</span>
                            {renderSortIndicator('actual_run_diff')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'ensemble_mean_wins' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('ensemble_mean_wins'); } }}
                          onClick={() => handleSort('ensemble_mean_wins')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Projected Wins (162G)</span>
                            {renderSortIndicator('ensemble_mean_wins')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'current_pace' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('current_pace'); } }}
                          onClick={() => handleSort('current_pace')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>162G Win Pace</span>
                            {renderSortIndicator('current_pace')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'performance_delta' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('performance_delta'); } }}
                          onClick={() => handleSort('performance_delta')}
                          className="py-3.5 px-4 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Performance Delta</span>
                            {renderSortIndicator('performance_delta')}
                          </div>
                        </th>
                      </>
                    ) : (
                      <>
                        <th
                          aria-sort={sortBy === 'ensemble_mean_wins' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('ensemble_mean_wins'); } }}
                          onClick={() => handleSort('ensemble_mean_wins')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Proj W-L</span>
                            {renderSortIndicator('ensemble_mean_wins')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'win_pct' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('win_pct'); } }}
                          onClick={() => handleSort('win_pct')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Win%</span>
                            {renderSortIndicator('win_pct')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'elo_rating' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('elo_rating'); } }}
                          onClick={() => handleSort('elo_rating')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none hidden sm:table-cell"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Elo (rGS)</span>
                            {renderSortIndicator('elo_rating')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'luck_wins' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('luck_wins'); } }}
                          onClick={() => handleSort('luck_wins')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none hidden sm:table-cell"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Pythag Luck</span>
                            {renderSortIndicator('luck_wins')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'percentile_range' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('percentile_range'); } }}
                          onClick={() => handleSort('percentile_range')}
                          className="py-3.5 px-4 text-center cursor-pointer hover:text-white group select-none min-w-[170px] hidden sm:table-cell"
                        >
                          <div className="flex items-center justify-center gap-1">
                            <span>10th – 90th Pct Range</span>
                            {renderSortIndicator('percentile_range')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'ensemble_playoff_prob' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('ensemble_playoff_prob'); } }}
                          onClick={() => handleSort('ensemble_playoff_prob')}
                          className="py-3.5 px-3 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>Playoff %</span>
                            {renderSortIndicator('ensemble_playoff_prob')}
                          </div>
                        </th>
                        <th
                          aria-sort={sortBy === 'ensemble_title_prob' ? (sortOrder === 'asc' ? 'ascending' : 'descending') : 'none'}
                          tabIndex={0}
                          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); handleSort('ensemble_title_prob'); } }}
                          onClick={() => handleSort('ensemble_title_prob')}
                          className="py-3.5 px-4 text-right cursor-pointer hover:text-white group select-none"
                        >
                          <div className="flex items-center justify-end gap-1">
                            <span>World Series %</span>
                            {renderSortIndicator('ensemble_title_prob')}
                          </div>
                        </th>
                      </>
                    )}
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-800/60 text-sm">
                  {filteredTeams.map((team, idx) => {
                    const minBar = 55;
                    const maxBar = 112;
                    const span = maxBar - minBar;
                    const leftPct = Math.max(0, Math.min(100, ((team.ensemble_p10 - minBar) / span) * 100));
                    const widthPct = Math.max(
                      4,
                      Math.min(100 - leftPct, ((team.ensemble_p90 - team.ensemble_p10) / span) * 100)
                    );
                    const medianPct = Math.max(
                      0,
                      Math.min(100, ((team.ensemble_p50 - minBar) / span) * 100)
                    );

                    return (
                      <tr
                        key={team.team}
                        {...followedRow(isFollowed(team.team), 'hover:bg-slate-800/40 transition-colors')}
                      >
                        <td className="py-3 px-3 font-mono text-xs text-slate-400 hidden sm:table-cell">
                          #{tableMode === 'reality' ? idx + 1 : team.rank}
                        </td>
                        <td className="py-3 px-4 sticky left-0 z-10 bg-surface-raised border-r border-slate-800">
                          <div className="flex items-center gap-3">
                            <TeamLogo team={team.team} size="md" />
                            <div>
                              <div className="font-bold text-white flex items-center gap-1.5">
                                <span><TeamLink team={team.team}>{team.full_name}</TeamLink><FollowedTeamMark team={team.team} /></span>
                                <span className="text-[11px] sm:text-[10px] font-mono text-slate-400">
                                  ({team.team})
                                </span>
                              </div>
                              <div className="text-[11px] text-slate-400 font-mono">
                                {tableMode === 'reality'
                                  ? `${team.actual_gp} GP • RF ${team.actual.runsFor} / RA ${team.actual.runsAgainst}`
                                  : `wOBA ${team.team_woba_pooled.toFixed(3)} • xFIP ${team.team_xfip_pooled.toFixed(2)}`}
                              </div>
                            </div>
                          </div>
                        </td>
                        {tableMode === 'reality' && (
                          <td className="py-3 px-3 text-center hidden sm:table-cell">
                            <span
                              className={`text-xs font-mono font-semibold px-2 py-0.5 rounded border ${
                                team.league === 'AL'
                                  ? 'bg-sky-500/10 text-sky-300 border-sky-500/20'
                                  : 'bg-amber-500/10 text-amber-300 border-amber-500/20'
                              }`}
                            >
                              {team.league}
                            </span>
                          </td>
                        )}
                        <td className="py-3 px-3 hidden sm:table-cell">
                          <span
                            className={`text-xs font-mono px-2 py-0.5 rounded border ${
                              team.league === 'AL'
                                ? 'bg-sky-500/10 text-sky-300 border-sky-500/20'
                                : 'bg-amber-500/10 text-amber-300 border-amber-500/20'
                            }`}
                          >
                            {team.division}
                          </span>
                        </td>
                        {tableMode === 'reality' ? (
                          <>
                            <td className="py-3 px-3 text-center font-mono font-bold text-white">
                              {team.actual.wins}-{team.actual.losses}
                            </td>
                            <td className="py-3 px-3 text-right font-mono text-slate-300">
                              {team.actual_win_pct === 1
                                ? '1.000'
                                : `.${Math.round(team.actual_win_pct * 1000).toString().padStart(3, '0')}`}
                            </td>
                            <td className="py-3 px-3 text-right font-mono font-bold">
                              <span
                                className={
                                  team.actual_run_diff > 0
                                    ? 'text-emerald-400'
                                    : team.actual_run_diff < 0
                                    ? 'text-rose-400'
                                    : 'text-slate-400'
                                }
                              >
                                {team.actual_run_diff > 0 ? `+${team.actual_run_diff}` : team.actual_run_diff}
                              </span>
                            </td>
                            <td className="py-3 px-3 text-right font-mono font-semibold text-slate-300">
                              {team.projected_wins.toFixed(1)}W
                            </td>
                            <td className="py-3 px-3 text-right font-mono font-bold text-white">
                              {team.current_pace.toFixed(1)}W
                            </td>
                            <td className="py-3 px-4 text-right font-mono font-bold">
                              <span
                                className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-mono font-bold ${
                                  team.performance_delta > 0
                                    ? 'bg-emerald-500/20 text-emerald-300 border border-emerald-500/30'
                                    : team.performance_delta < 0
                                    ? 'bg-rose-500/20 text-rose-300 border border-rose-500/30'
                                    : 'bg-slate-800 text-slate-400'
                                }`}
                              >
                                {team.performance_delta > 0 ? (
                                  <TrendingUp className="w-3.5 h-3.5 text-emerald-400" />
                                ) : team.performance_delta < 0 ? (
                                  <TrendingDown className="w-3.5 h-3.5 text-rose-400" />
                                ) : null}
                                {team.performance_delta > 0
                                  ? `+${team.performance_delta.toFixed(1)}`
                                  : team.performance_delta.toFixed(1)}
                              </span>
                            </td>
                          </>
                        ) : (
                          <>
                            <td className="py-3 px-3 text-right font-mono">
                              <span className="font-bold text-white">
                                {team.ensemble_mean_wins.toFixed(1)}
                              </span>
                              <span className="text-slate-400">
                                –{team.proj_losses.toFixed(1)}
                              </span>
                            </td>
                            <td className="py-3 px-3 text-right font-mono text-slate-300">
                              .{Math.round(team.win_pct * 1000).toString().padStart(3, '0')}
                            </td>
                            <td className="py-3 px-3 text-right font-mono hidden sm:table-cell">
                              <div className="text-white font-semibold">
                                {team.elo_rating.toFixed(0)}
                              </div>
                              <div className="text-[11px] sm:text-[10px] text-slate-400">
                                rGS {team.team_rgs.toFixed(1)}
                              </div>
                            </td>
                            <td className="py-3 px-3 text-right font-mono text-xs hidden sm:table-cell">
                              <span
                                className={
                                  team.luck_wins > 1.5
                                    ? 'text-amber-400 font-semibold'
                                    : team.luck_wins < -1.5
                                    ? 'text-emerald-400 font-semibold'
                                    : 'text-slate-400'
                                }
                              >
                                {team.luck_wins > 0 ? `+${team.luck_wins.toFixed(1)}` : team.luck_wins.toFixed(1)}W
                              </span>
                            </td>
                            <td className="py-3 px-4 hidden sm:table-cell">
                              <div className="flex flex-col gap-1">
                                <div className="relative h-2 bg-surface rounded-full overflow-hidden border border-slate-800">
                                  <div
                                    className="absolute top-0 bottom-0 bg-indigo-500/50 rounded-full"
                                    style={{ left: `${leftPct}%`, width: `${widthPct}%` }}
                                  />
                                  <div
                                    className="absolute top-0 bottom-0 w-1 bg-amber-400 rounded-full -translate-x-1/2"
                                    style={{ left: `${medianPct}%` }}
                                  />
                                </div>
                                <div className="flex justify-between text-[11px] sm:text-[10px] font-mono text-slate-400">
                                  <span>p10: {team.ensemble_p10.toFixed(0)}W</span>
                                  <span className="text-amber-400 font-semibold">
                                    p50: {team.ensemble_p50.toFixed(0)}W
                                  </span>
                                  <span>p90: {team.ensemble_p90.toFixed(0)}W</span>
                                </div>
                              </div>
                            </td>
                            <td className="py-3 px-3 text-right font-mono">
                              <span
                                className={`px-2 py-0.5 rounded text-xs font-bold ${
                                  team.ensemble_playoff_prob >= 0.8
                                    ? 'bg-emerald-500/15 text-emerald-400'
                                    : team.ensemble_playoff_prob >= 0.35
                                    ? 'bg-indigo-500/15 text-indigo-300'
                                    : 'text-slate-400'
                                }`}
                              >
                                {(team.ensemble_playoff_prob * 100).toFixed(1)}%
                              </span>
                            </td>
                            <td className="py-3 px-4 text-right font-mono">
                              <span
                                className={`px-2 py-0.5 rounded text-xs font-bold ${
                                  team.ensemble_title_prob >= 0.1
                                    ? 'bg-amber-500/20 text-amber-300 border border-amber-500/30'
                                    : team.ensemble_title_prob >= 0.03
                                    ? 'text-slate-200'
                                    : 'text-slate-400'
                                }`}
                              >
                                {(team.ensemble_title_prob * 100).toFixed(1)}%
                              </span>
                            </td>
                          </>
                        )}
                      </tr>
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
          </div>
        </div>
      )}
    </div>
  );
};
