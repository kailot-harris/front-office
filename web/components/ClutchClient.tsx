'use client';

import React, { useState, useMemo, useEffect } from 'react';
import { ClutchProfile } from '@/lib/types';
import { TeamLogo } from './TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import {
  Flame,
  Search,
  Award,
  Download,
  Zap,
  ArrowUpDown,
  ArrowUpRight,
  ArrowDownRight,
  CheckCircle2,
  Info,
} from 'lucide-react';
import { exportToCsv } from '@/lib/exportToCsv';
import { GlossaryTerm } from './Glossary';
import { HowToRead } from './HowToRead';
import { MethodologyLink } from './MethodologyNotes';
import { activateOnKey, ariaSort, tablistKeys } from '@/lib/a11y';
import { getArchetypeBadgeClass, getFourthDownConversionRate, isClutchQualified } from '@/components/playerDetail/clutchFormat';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { TeamOptions } from '@/components/myTeams/NflMyTeams';

interface ClutchClientProps {
  initialProfiles: ClutchProfile[];
}

type SortField =
  | 'clutchEpaDelta'
  | 'clutchEpa'
  | 'baselineEpa'
  | 'clutchSuccessRate'
  | 'clutchCpoe'
  | 'clutchAttempts'
  | 'clutchPlays'
  | 'turnoverFragility'
  | 'fourthDownConversionRate';

/** Below the builder's MIN_CLUTCH_PASS_ATTEMPTS a QB has no metrics, rank or archetype (NFL#80). */
const isQualified = (p: ClutchProfile) => isClutchQualified(p);

/** The page's one player panel (front-office#285): the player's Situational Profile lives there. */
export default function ClutchClient(props: ClutchClientProps) {
  return (
    <PlayerDetailProvider>
      <ClutchContent {...props} />
    </PlayerDetailProvider>
  );
}

function ClutchContent({ initialProfiles }: ClutchClientProps) {
  const panel = usePlayerDetail();
  // Build-wide facts, exported on every profile by build_clutch_dataset.R.
  const minClutchAttempts = initialProfiles[0]?.minClutchAttempts ?? null;
  const dataSeason = initialProfiles[0]?.season ?? null;
  const throughWeek = initialProfiles[0]?.throughWeek ?? null;
  const [search, setSearch] = useState('');
  const [selectedTeam, setSelectedTeam] = useState('ALL');
  const [sampleFilter, setSampleFilter] = useState<'qualified' | 'all'>('qualified');
  const [sortField, setSortField] = useState<SortField>('clutchEpaDelta');
  const [sortAsc, setSortAsc] = useState(false);
  const [selectedPlayerId, setSelectedPlayerId] = useState<string>(() => {
    const qualified = initialProfiles.filter(
      (p) => isQualified(p) && p.clutchEpaDelta !== null
    );
    const topCloser = qualified.sort((a, b) => (b.clutchEpaDelta ?? -99) - (a.clutchEpaDelta ?? -99))[0];
    return topCloser?.playerId || initialProfiles[0]?.playerId || '';
  });

  const [hoveredQbId, setHoveredQbId] = useState<string | null>(null);

  // The open player (?player=) is the highlighted QB on the scatter and in the table.
  const activeId = panel?.activeId ?? null;
  useEffect(() => {
    if (activeId && initialProfiles.some((p) => p.playerId === activeId)) setSelectedPlayerId(activeId);
  }, [activeId, initialProfiles]);
  const openQb = (id: string) => {
    setSelectedPlayerId(id);
    panel?.openPlayer(id);
  };

  // Teams list
  const teams = useMemo(() => {
    const set = new Set<string>();
    initialProfiles.forEach((p) => {
      if (p.team) set.add(p.team);
    });
    return ['ALL', ...Array.from(set).sort()];
  }, [initialProfiles]);

  // Qualified count
  const qualifiedCount = useMemo(() => {
    return initialProfiles.filter(isQualified).length;
  }, [initialProfiles]);

  // Filtered & Sorted profiles
  const filteredProfiles = useMemo(() => {
    return initialProfiles
      .filter((p) => {
        if (sampleFilter === 'qualified' && p.provenance !== 'REAL_CURRENT_SEASON') {
          return false;
        }
        if (selectedTeam !== 'ALL' && p.team !== selectedTeam) {
          return false;
        }
        if (search.trim()) {
          const q = search.toLowerCase();
          const matchName = p.playerName.toLowerCase().includes(q);
          const matchTeam = p.team.toLowerCase().includes(q);
          const matchArch = p.clutchArchetype.toLowerCase().includes(q);
          if (!matchName && !matchTeam && !matchArch) return false;
        }
        return true;
      })
      .sort((a, b) => {
        // Qualified QBs always rank above low-sample QBs, whatever the sort field or direction.
        const qa = isQualified(a);
        const qb = isQualified(b);
        if (qa !== qb) return qa ? -1 : 1;

        const valA =
          sortField === 'fourthDownConversionRate'
            ? getFourthDownConversionRate(a)
            : a[sortField];
        const valB =
          sortField === 'fourthDownConversionRate'
            ? getFourthDownConversionRate(b)
            : b[sortField];

        // Nulls always sort to bottom
        if (valA == null && valB == null) return 0;
        if (valA == null) return 1;
        if (valB == null) return -1;

        const diff = (valB as number) - (valA as number);
        return sortAsc ? -diff : diff;
      });
  }, [initialProfiles, sampleFilter, selectedTeam, search, sortField, sortAsc]);

  // Selected QB profile
  const selectedProfile = useMemo(() => {
    return (
      initialProfiles.find((p) => p.playerId === selectedPlayerId) ||
      filteredProfiles[0] ||
      initialProfiles[0]
    );
  }, [initialProfiles, filteredProfiles, selectedPlayerId]);

  // Top performers KPI calculations
  const kpiHighlights = useMemo(() => {
    const qualified = initialProfiles.filter(
      (p) => isQualified(p) && p.clutchEpaDelta !== null
    );
    if (qualified.length === 0) return null;

    const topDelta = [...qualified].sort((a, b) => (b.clutchEpaDelta ?? -99) - (a.clutchEpaDelta ?? -99))[0];
    const topCpoe = [...qualified].sort((a, b) => (b.clutchCpoe ?? -99) - (a.clutchCpoe ?? -99))[0];
    const bestBallSecurity = [...qualified].sort((a, b) => (a.turnoverFragility ?? 99) - (b.turnoverFragility ?? 99))[0];

    return { topDelta, topCpoe, bestBallSecurity };
  }, [initialProfiles]);

  const handleSort = (field: SortField) => {
    if (sortField === field) {
      setSortAsc(!sortAsc);
    } else {
      setSortField(field);
      setSortAsc(false);
    }
  };

  const handleExportCsv = () => {
    const exportRows = filteredProfiles.map((p) => ({
      ...p,
      fourthDownConversionRate: getFourthDownConversionRate(p),
    }));
    exportToCsv(
      exportRows as unknown as Record<string, unknown>[],
      [
        { key: 'playerName', label: 'Player Name' },
        { key: 'team', label: 'Team' },
        { key: 'position', label: 'Position' },
        { key: 'isStarter', label: 'Starter' },
        { key: 'clutchArchetype', label: 'Clutch Archetype' },
        { key: 'clutchAttempts', label: 'Clutch Pass Attempts' },
        { key: 'clutchPlays', label: 'Clutch Dropbacks' },
        { key: 'clutchEpa', label: 'Clutch EPA/Play' },
        { key: 'baselineEpa', label: 'Baseline EPA/Play' },
        { key: 'clutchEpaDelta', label: 'EPA Delta (Clutch - Baseline)' },
        { key: 'clutchSuccessRate', label: 'Clutch Success %' },
        { key: 'baselineSuccessRate', label: 'Baseline Success %' },
        { key: 'clutchCpoe', label: 'Clutch CPOE' },
        { key: 'turnoverFragility', label: 'Turnover Fragility %' },
        { key: 'fourthDownConversionRate', label: '4th Down Conversion %' },
        { key: 'provenance', label: 'Provenance' },
      ],
      'nfl_clutch_leverage_metrics'
    );
  };

  // Scatter plot parameters
  const scatterQbs = useMemo(() => {
    return initialProfiles.filter(
      (p) =>
        p.clutchEpa !== null &&
        p.baselineEpa !== null &&
        p.clutchEpaDelta !== null &&
        p.provenance === 'REAL_CURRENT_SEASON'
    );
  }, [initialProfiles]);

  const hoveredProfile = useMemo(() => {
    if (!hoveredQbId) return null;
    return initialProfiles.find((p) => p.playerId === hoveredQbId) ?? null;
  }, [initialProfiles, hoveredQbId]);

  const activeScatterProfile = hoveredProfile ?? selectedProfile ?? null;

  const scatterAriaLabel = useMemo(() => {
    const poolLabel =
      sampleFilter === 'qualified'
        ? `qualified pool (${scatterQbs.length} QBs)`
        : `all QBs view (${scatterQbs.length} qualified plotted)`;
    const teamScope = selectedTeam !== 'ALL' ? `, table filtered to ${selectedTeam}` : '';
    if (!activeScatterProfile) {
      return `Clutch EPA vs. baseline EPA scatter plot, ${poolLabel}${teamScope}`;
    }
    const isHovered = hoveredProfile?.playerId === activeScatterProfile.playerId;
    const selectionPrefix = isHovered ? 'Highlighted QB' : 'Selected QB';
    const metricsSummary =
      activeScatterProfile.clutchEpa !== null &&
      activeScatterProfile.baselineEpa !== null &&
      activeScatterProfile.clutchEpaDelta !== null
        ? `, clutch EPA ${activeScatterProfile.clutchEpa.toFixed(3)}, baseline EPA ${activeScatterProfile.baselineEpa.toFixed(3)}, delta ${activeScatterProfile.clutchEpaDelta >= 0 ? '+' : ''}${activeScatterProfile.clutchEpaDelta.toFixed(3)}`
        : ', below qualification threshold';
    return `Clutch EPA vs. baseline EPA scatter plot, ${poolLabel}${teamScope}. ${selectionPrefix}: ${activeScatterProfile.playerName} (${activeScatterProfile.team})${metricsSummary}`;
  }, [activeScatterProfile, hoveredProfile, sampleFilter, scatterQbs.length, selectedTeam]);

  const minEpa = -0.35;
  const maxEpa = 0.45;
  const toScatterX = (val: number) => 5 + ((val - minEpa) / (maxEpa - minEpa)) * 90;
  const toScatterY = (val: number) => 95 - ((val - minEpa) / (maxEpa - minEpa)) * 90;

  return (
    <div className="space-y-8 animate-fadeIn">
      {/* Hero Header */}
      <div className="bg-gradient-to-r from-surface-raised via-surface-raised to-emerald-950/20 border border-slate-800 rounded-2xl p-6 sm:p-8 shadow-2xl relative overflow-hidden">
        <div className="absolute top-0 right-0 -mt-10 -mr-10 w-64 h-64 bg-emerald-500/10 rounded-full blur-3xl pointer-events-none" />
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-6 relative z-10">
          <div className="space-y-2 max-w-3xl">
            <div className="flex items-center gap-3">
              <span className="p-2.5 rounded-xl bg-emerald-500/10 border border-emerald-500/20 text-emerald-400 shadow-inner">
                <Flame className="w-6 h-6" />
              </span>
            </div>
            <h1 className="text-2xl sm:text-3xl font-extrabold text-white tracking-tight">
              True Clutch Index & Pressure Resilience
            </h1>
            <p className="text-sm text-slate-400 leading-relaxed">
              Clutch: quarterback passing in close, late games.{' '}
              <MethodologyLink href="/methodology/#clutch" />
            </p>
            <p className="text-xs font-mono text-slate-400" data-testid="clutch-data-window">
              {dataSeason !== null ? `${dataSeason} season` : 'Season unknown'}
              {throughWeek !== null ? `, through week ${throughWeek}` : ''}
              {minClutchAttempts !== null
                ? ` · Ranked and labelled only with ≥ ${minClutchAttempts} clutch pass attempts`
                : ''}
            </p>
          </div>

          <button
            onClick={handleExportCsv}
            className="flex items-center gap-2 px-4 py-2.5 bg-surface border border-slate-700 hover:border-emerald-500/50 rounded-xl text-xs font-semibold text-slate-200 hover:text-white transition-all shadow-md self-start md:self-auto"
          >
            <Download className="w-4 h-4 text-emerald-400" />
            Export CSV ({filteredProfiles.length})
          </button>
        </div>
      </div>

      <HowToRead pageKey="clutch">
        <p>
          &quot;Clutch&quot; is defined narrowly here: plays in one-score games (within 8 points) during the 4th
          quarter or overtime, or any play in the final 5 minutes where win probability is between 10% and 90%
          (i.e. the game is genuinely in doubt). The <strong>Clutch Index</strong> compares a player&apos;s{' '}
          <GlossaryTerm term="EPA" className="text-slate-300" /> in those moments to their own baseline EPA in all
          other situations, so it measures a shift in performance under pressure, not just raw talent.
        </p>
      </HowToRead>

      {/* KPI Cards */}
      {kpiHighlights && (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          <div className="bg-surface-raised/80 border border-slate-800 p-5 rounded-xl shadow-lg relative overflow-hidden">
            <div className="flex items-center justify-between text-xs font-mono text-slate-400 mb-2">
              <span>Top Clutch Closer (EPA Δ)</span>
              <Award className="w-4 h-4 text-emerald-400" />
            </div>
            <div className="flex items-center gap-3">
              <TeamLink team={kpiHighlights.topDelta.team}><TeamLogo team={kpiHighlights.topDelta.team} size="md" /></TeamLink>
              <div>
                <div className="font-bold text-white text-base">
                  <PlayerName id={kpiHighlights.topDelta.playerId} name={kpiHighlights.topDelta.playerName} />
                </div>
                <div className="text-xs text-emerald-400 font-mono font-semibold flex items-center gap-1">
                  <ArrowUpRight className="w-3.5 h-3.5" />
                  +{(kpiHighlights.topDelta.clutchEpaDelta ?? 0).toFixed(3)} EPA/play
                </div>
              </div>
            </div>
          </div>

          <div className="bg-surface-raised/80 border border-slate-800 p-5 rounded-xl shadow-lg relative overflow-hidden">
            <div className="flex items-center justify-between text-xs font-mono text-slate-400 mb-2">
              <span>Clutch CPOE Leader</span>
              <Zap className="w-4 h-4 text-cyan-400" />
            </div>
            <div className="flex items-center gap-3">
              <TeamLink team={kpiHighlights.topCpoe.team}><TeamLogo team={kpiHighlights.topCpoe.team} size="md" /></TeamLink>
              <div>
                <div className="font-bold text-white text-base">
                  <PlayerName id={kpiHighlights.topCpoe.playerId} name={kpiHighlights.topCpoe.playerName} />
                </div>
                <div className="text-xs text-cyan-400 font-mono font-semibold flex items-center gap-1">
                  +{(kpiHighlights.topCpoe.clutchCpoe ?? 0).toFixed(1)}% over expected
                </div>
              </div>
            </div>
          </div>

          <div className="bg-surface-raised/80 border border-slate-800 p-5 rounded-xl shadow-lg relative overflow-hidden">
            <div className="flex items-center justify-between text-xs font-mono text-slate-400 mb-2">
              <span>Best Pressure Ball Security</span>
              <CheckCircle2 className="w-4 h-4 text-emerald-400" />
            </div>
            <div className="flex items-center gap-3">
              <TeamLink team={kpiHighlights.bestBallSecurity.team}><TeamLogo team={kpiHighlights.bestBallSecurity.team} size="md" /></TeamLink>
              <div>
                <div className="font-bold text-white text-base">
                  <PlayerName id={kpiHighlights.bestBallSecurity.playerId} name={kpiHighlights.bestBallSecurity.playerName} />
                </div>
                <div className="text-xs text-emerald-400 font-mono font-semibold flex items-center gap-1">
                  {(kpiHighlights.bestBallSecurity.turnoverFragility ?? 0).toFixed(1)}% TO fragility
                </div>
              </div>
            </div>
          </div>

          <div className="bg-surface-raised/80 border border-slate-800 p-5 rounded-xl shadow-lg relative overflow-hidden">
            <div className="flex items-center justify-between text-xs font-mono text-slate-400 mb-2">
              <span>Qualification Pool</span>
              <Info className="w-4 h-4 text-slate-400" />
            </div>
            <div className="space-y-1">
              <div className="font-bold text-white text-2xl font-mono">
                {qualifiedCount} <span className="text-xs font-normal text-slate-400">/ {initialProfiles.length} QBs</span>
              </div>
              <div className="text-xs text-slate-400">
                Threshold: ≥ {minClutchAttempts ?? '?'} clutch pass attempts (4Q/OT)
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Main Grid: Scatter Matrix (the selected QB opens in the player panel) */}
      <div className="grid grid-cols-1 gap-6">
        {/* Scatter Matrix (2 cols on large) */}
        <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-xl flex flex-col">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-4 border-b border-slate-800 gap-2 mb-4">
            <div>
              <h2 className="text-base font-semibold text-white flex items-center gap-2">
                Clutch EPA vs. Baseline Efficiency Matrix
                <span className="text-xs font-mono font-normal text-emerald-400 bg-emerald-950/60 border border-emerald-800/60 px-2 py-0.5 rounded-full">
                  4Q/OT Delta
                </span>
              </h2>
              <p className="text-xs text-slate-400">
                Points above the dashed diagonal indicate higher EPA in high-leverage late-game moments than regular baseline.
              </p>
            </div>

            <div className="flex items-center gap-3 text-xs font-mono">
              <span className="flex items-center gap-1 text-emerald-400">
                <span className="w-2.5 h-2.5 rounded-full bg-emerald-500" /> Ice in Veins
              </span>
              <span className="flex items-center gap-1 text-rose-400">
                <span className="w-2.5 h-2.5 rounded-full bg-rose-500" /> Fragile Under Pressure
              </span>
            </div>
          </div>

          {/* SVG Scatter Chart */}
          <div className="relative w-full h-80 sm:h-96 bg-surface/80 rounded-xl border border-slate-800/80 p-4">
            <svg
              role="img"
              aria-label={scatterAriaLabel}
              className="w-full h-full overflow-visible"
              viewBox="0 0 100 100"
              preserveAspectRatio="none"
            >
              {/* Grid Lines */}
              <line x1="5" y1="50" x2="95" y2="50" stroke="#334155" strokeWidth="0.4" strokeDasharray="1,1" />
              <line x1="50" y1="5" x2="50" y2="95" stroke="#334155" strokeWidth="0.4" strokeDasharray="1,1" />
              
              {/* Parity Diagonal Line (Clutch EPA == Baseline EPA) */}
              <line
                x1={toScatterX(minEpa)}
                y1={toScatterY(minEpa)}
                x2={toScatterX(maxEpa)}
                y2={toScatterY(maxEpa)}
                stroke="#64748b"
                strokeWidth="0.6"
                strokeDasharray="2,2"
              />

              {/* Data Points */}
              {scatterQbs.map((qb) => {
                const cx = toScatterX(qb.baselineEpa as number);
                const cy = toScatterY(qb.clutchEpa as number);
                const isPositive = (qb.clutchEpaDelta ?? 0) >= 0;
                const isSelected = qb.playerId === selectedProfile.playerId;
                const isHovered = qb.playerId === hoveredQbId;

                return (
                  <g
                    key={qb.playerId}
                    className="cursor-pointer transition-transform duration-150"
                    onClick={() => openQb(qb.playerId)}
                    onMouseEnter={() => setHoveredQbId(qb.playerId)}
                    onMouseLeave={() => setHoveredQbId(null)}
                  >
                    <circle
                      cx={cx}
                      cy={cy}
                      r={isSelected || isHovered ? 3.2 : 2.2}
                      className={`${
                        isPositive ? 'fill-emerald-400' : 'fill-rose-400'
                      } ${isSelected ? 'stroke-white stroke-[0.8]' : 'stroke-slate-900 stroke-[0.4]'}`}
                      opacity={isSelected || isHovered ? 1 : 0.85}
                    />
                    {(isSelected || isHovered) && (
                      <text
                        x={cx}
                        y={cy - 4}
                        textAnchor="middle"
                        className="text-[3.2px] font-mono fill-white font-bold"
                      >
                        {qb.playerName.split(' ').pop()} ({(qb.clutchEpaDelta ?? 0) > 0 ? '+' : ''}
                        {(qb.clutchEpaDelta ?? 0).toFixed(2)})
                      </text>
                    )}
                  </g>
                );
              })}
            </svg>

            {/* Axis Labels */}
            <div className="absolute bottom-2 left-6 text-[11px] sm:text-[10px] font-mono text-slate-500">
              ← Slower Baseline EPA (-0.35)
            </div>
            <div className="absolute bottom-2 right-6 text-[11px] sm:text-[10px] font-mono text-slate-500">
              Higher Baseline EPA (+0.45) →
            </div>
            <div className="absolute top-2 left-3 text-[11px] sm:text-[10px] font-mono text-emerald-400">
              ↑ Elite Clutch EPA (+0.45)
            </div>
            <div className="absolute bottom-6 left-3 text-[11px] sm:text-[10px] font-mono text-rose-400">
              ↓ Lower Clutch EPA (-0.35)
            </div>
          </div>
        </div>

      </div>

      {/* Leaderboard Table Card */}
      <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-xl space-y-4">
        {/* Controls Header */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 pb-3 border-b border-slate-800">
          <div className="flex items-center gap-2">
            <h2 className="text-lg font-bold text-white">High-Leverage Leaderboard</h2>
            <span className="text-xs font-mono text-slate-400">({filteredProfiles.length} quarterbacks)</span>
          </div>

          <div className="flex items-center gap-3 flex-wrap">
            {/* Search Input */}
            <div className="relative">
              <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="text"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Search QB, team, archetype..."
                className="pl-9 pr-3 py-1.5 bg-surface border border-slate-700 rounded-lg text-xs text-white placeholder-slate-500 focus:outline-none focus:border-emerald-500 w-48 sm:w-56"
              />
            </div>

            {/* Team Filter */}
            <select
              value={selectedTeam}
              onChange={(e) => setSelectedTeam(e.target.value)}
              aria-label="Filter leaderboard by team"
              className="px-3 py-1.5 bg-surface border border-slate-700 rounded-lg text-xs text-white focus:outline-none focus:border-emerald-500 font-mono"
            >
              {/* My Teams (front-office#314): followed teams first. */}
              <TeamOptions
                items={teams}
                teamOf={(t) => (t === 'ALL' ? null : t)}
                renderOption={(t) => (
                  <option key={t} value={t}>
                    {t === 'ALL' ? 'All Teams' : t}
                  </option>
                )}
              />
            </select>

            {/* Sample Toggle */}
            <div role="tablist" onKeyDown={tablistKeys} className="flex items-center gap-1 bg-surface border border-slate-800 p-0.5 rounded-lg text-xs font-mono">
              <button
                role="tab"
                aria-selected={sampleFilter === 'qualified'}
                onClick={() => setSampleFilter('qualified')}
                className={`px-2.5 py-1 rounded-md transition-all ${
                  sampleFilter === 'qualified'
                    ? 'bg-fo-accent text-on-accent font-bold shadow-sm'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                Qualified ({qualifiedCount})
              </button>
              <button
                role="tab"
                aria-selected={sampleFilter === 'all'}
                onClick={() => setSampleFilter('all')}
                className={`px-2.5 py-1 rounded-md transition-all ${
                  sampleFilter === 'all'
                    ? 'bg-fo-accent text-on-accent font-bold shadow-sm'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                All ({initialProfiles.length})
              </button>
            </div>
          </div>
        </div>

        {/* Table */}
        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs border-collapse">
            <thead>
              <tr className="border-b border-slate-800 text-slate-400 font-mono">
                <th className="py-2.5 px-3">#</th>
                <th className="py-2.5 px-3">Quarterback</th>
                <th className="py-2.5 px-3">Archetype</th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('clutchAttempts')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'clutchAttempts', sortAsc)}
                  title="Clutch pass attempts (passes, sacks and spikes). The qualification threshold counts these."
                >
                  <div className="flex items-center gap-1">
                    Clutch att <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('clutchPlays')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'clutchPlays', sortAsc)}
                  title="Clutch dropbacks credited to the QB (passes, sacks, and scrambles; spikes excluded). Clutch EPA and success rate are averaged over these."
                >
                  <div className="flex items-center gap-1">
                    Clutch dropbacks <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('clutchEpa')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'clutchEpa', sortAsc)}
                >
                  <div className="flex items-center gap-1">
                    Clutch EPA <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('baselineEpa')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'baselineEpa', sortAsc)}
                >
                  <div className="flex items-center gap-1">
                    Base EPA <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('clutchEpaDelta')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'clutchEpaDelta', sortAsc)}
                >
                  <div className="flex items-center gap-1 text-emerald-400 font-bold">
                    EPA Delta <ArrowUpDown className="w-3 h-3" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('clutchSuccessRate')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'clutchSuccessRate', sortAsc)}
                >
                  <div className="flex items-center gap-1">
                    Success % <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('clutchCpoe')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'clutchCpoe', sortAsc)}
                >
                  <div className="flex items-center gap-1">
                    CPOE <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('turnoverFragility')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'turnoverFragility', sortAsc)}
                >
                  <div className="flex items-center gap-1">
                    TO Fragility <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
                <th
                  className="py-2.5 px-3 cursor-pointer hover:text-white"
                  onClick={() => handleSort('fourthDownConversionRate')}

                  tabIndex={0}

                  onKeyDown={activateOnKey}

                  aria-sort={ariaSort(sortField === 'fourthDownConversionRate', sortAsc)}
                  title="4th Down Conversion % across the QB's 4th-down plays"
                >
                  <div className="flex items-center gap-1">
                    4th Conv % <ArrowUpDown className="w-3 h-3 text-slate-500" />
                  </div>
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 font-mono">
              {filteredProfiles.map((p, idx) => {
                const isSelected = p.playerId === selectedProfile.playerId;
                const fourthDownConvRate = getFourthDownConversionRate(p);
                return (
                  <tr
                    key={p.playerId}
                    className={`transition-colors ${
                      isSelected ? 'bg-emerald-950/20' : 'hover:bg-slate-800/40'
                    }`}
                  >
                    <td className="py-2.5 px-3 text-slate-500 font-mono">{isQualified(p) ? idx + 1 : '—'}</td>
                    <td className="py-2.5 px-3 font-sans">
                      <div className="flex items-center gap-2.5">
                        <TeamLink team={p.team}><TeamLogo team={p.team} size="sm" /></TeamLink>
                        <div>
                          <div className="font-bold text-white flex items-center gap-1.5">
                            <PlayerName id={p.playerId} name={p.playerName} />
                            {p.isStarter && (
                              <span className="text-[11px] sm:text-[9px] font-mono bg-emerald-950 text-emerald-400 border border-emerald-800 px-1 rounded">
                                QB1
                              </span>
                            )}
                          </div>
                          <div className="text-[11px] text-slate-400 font-mono">{p.team}</div>
                        </div>
                      </div>
                    </td>
                    <td className="py-2.5 px-3">
                      <span
                        className={`text-[11px] sm:text-[10px] font-semibold px-2 py-0.5 rounded border ${getArchetypeBadgeClass(
                          p.clutchArchetype
                        )}`}
                      >
                        {p.clutchArchetype}
                      </span>
                    </td>
                    <td className="py-2.5 px-3 text-slate-300">{p.clutchAttempts}</td>
                    <td className="py-2.5 px-3 text-slate-400">{p.clutchPlays}</td>
                    <td className="py-2.5 px-3">
                      {p.clutchEpa !== null ? (
                        <span className={p.clutchEpa >= 0 ? 'text-emerald-400' : 'text-rose-400'}>
                          {p.clutchEpa.toFixed(3)}
                        </span>
                      ) : (
                        <span className="text-slate-600">—</span>
                      )}
                    </td>
                    <td className="py-2.5 px-3 text-slate-400">
                      {p.baselineEpa !== null ? p.baselineEpa.toFixed(3) : '—'}
                    </td>
                    <td className="py-2.5 px-3 font-bold">
                      {p.clutchEpaDelta !== null ? (
                        <span
                          className={`flex items-center gap-0.5 ${
                            p.clutchEpaDelta >= 0 ? 'text-emerald-400' : 'text-rose-400'
                          }`}
                        >
                          {p.clutchEpaDelta >= 0 ? (
                            <ArrowUpRight className="w-3 h-3" />
                          ) : (
                            <ArrowDownRight className="w-3 h-3" />
                          )}
                          {p.clutchEpaDelta > 0 ? '+' : ''}
                          {p.clutchEpaDelta.toFixed(3)}
                        </span>
                      ) : (
                        <span className="text-slate-600">—</span>
                      )}
                    </td>
                    <td className="py-2.5 px-3 text-slate-300">
                      {p.clutchSuccessRate !== null ? `${p.clutchSuccessRate.toFixed(1)}%` : '—'}
                    </td>
                    <td className="py-2.5 px-3">
                      {p.clutchCpoe !== null ? (
                        <span className={p.clutchCpoe >= 0 ? 'text-cyan-400' : 'text-slate-400'}>
                          {p.clutchCpoe > 0 ? '+' : ''}
                          {p.clutchCpoe.toFixed(1)}%
                        </span>
                      ) : (
                        <span className="text-slate-600">—</span>
                      )}
                    </td>
                    <td className="py-2.5 px-3">
                      {p.turnoverFragility !== null ? (
                        <span className={p.turnoverFragility > 0 ? 'text-rose-400' : 'text-emerald-400'}>
                          {p.turnoverFragility > 0 ? '+' : ''}
                          {p.turnoverFragility.toFixed(1)}%
                        </span>
                      ) : (
                        <span className="text-slate-600">—</span>
                      )}
                    </td>
                    <td className="py-2.5 px-3 text-slate-300">
                      {fourthDownConvRate !== null ? `${fourthDownConvRate.toFixed(1)}%` : '—'}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}
