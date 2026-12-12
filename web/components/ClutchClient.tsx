'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { ClutchProfile, CLUTCH_MIN_FGA } from '@/lib/clutchTypes';
import { PressureResiliencePlot } from './PressureResiliencePlot';
import { formatSignedPct } from './ClutchDefensePanel';
import { Search, ChevronRight, ArrowUpDown } from 'lucide-react';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import type { SeasonWindow } from '@/lib/seasonWindow';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import { ScoreViewProvider, StaticScoreText, useScoreView } from '@/components/fo-shared/ScoreViewContext';
import { PageScoreControls } from '@/components/PageScoreControls';
import { CLUTCH_SCORE_STATS, findPageStat, pageStatScore } from '@/lib/standardScoreDisplay';

interface ClutchClientProps {
  initialProfiles: ClutchProfile[];
  /** Season label and last-game date read from the published JSON; null when the file is unreadable. */
  seasonWindow: SeasonWindow | null;
  /** Minimum clutch games for defensive c-dWPA qualification (defaults to 5). */
  minDefGames?: number;
  /** clutch_leverage_metrics.json's ZS-1 block (front-office#383); null shows raw values only. */
  standardScores?: StandardScoresBlock | null;
}

/**
 * True when a profile meets the clutch sample minimum (NBA#90). Checked on the
 * attempt count as well as the published flag, so a stale file can never let an
 * under-threshold player be ranked or labelled.
 */
const isQualified = (p: ClutchProfile) => p.qualified === true && p.clutchFga >= CLUTCH_MIN_FGA;

/** Lowest and highest USCI among qualified players, or null when none qualify. */
export function qualifiedUsciRange(
  profiles: ClutchProfile[]
): { min: number; max: number; above100: number } | null {
  const values = profiles
    .filter(isQualified)
    .map((p) => p.usciScore)
    .filter((v): v is number => v != null && Number.isFinite(v));
  if (values.length === 0) return null;
  return {
    min: Math.min(...values),
    max: Math.max(...values),
    above100: values.filter((v) => v > 100).length,
  };
}

/** The Clutch page mounts the shared player panel; picking a player opens it (front-office#285). */
// The score view (Raw / Percentile / z-score, front-office#383) wraps both, so the panel follows it.
export const ClutchClient: React.FC<ClutchClientProps> = (props) => (
  <ScoreViewProvider>
    <PlayerDetailProvider>
      <ClutchContent {...props} />
    </PlayerDetailProvider>
  </ScoreViewProvider>
);

// minDefGames stays a prop for the page; the panel reads the same value from the payload.
const ClutchContent: React.FC<ClutchClientProps> = ({ initialProfiles, seasonWindow, standardScores = null }) => {
  const { view: scoreView } = useScoreView();
  const [searchQuery, setSearchQuery] = useState('');
  const [sortKey, setSortKey] = useState<'usciScore' | 'clutchTsPct' | 'cDwpa' | 'clutchUsgPct'>('usciScore');
  const [sampleView, setSampleView] = useState<'QUALIFIED' | 'ALL'>('QUALIFIED');
  const [selectedArchetypeFilter, setSelectedArchetypeFilter] = useState<string>('ALL');

  const qualifiedCount = initialProfiles.filter(isQualified).length;
  const usciRange = qualifiedUsciRange(initialProfiles);
  const usciScaleText =
    'USCI is not a 0-100 scale: it is the unassisted share of clutch makes times clutch points per shot attempt, times 100, capped at 0-150.';
  const usciRangeText = usciRange
    ? `${usciScaleText} Among the ${qualifiedCount} qualified players it runs from ${usciRange.min} to ${usciRange.max}; ${usciRange.above100} ${usciRange.above100 === 1 ? 'is' : 'are'} above 100.`
    : `${usciScaleText} No player meets the sample minimum yet.`;

  // The selected player is the one open in the player panel (?player=<id>); its clutch card lives there.
  const panel = usePlayerDetail();
  const activeId = panel?.activeId ?? null;
  const selectedProfile = initialProfiles.find((p) => p.playerId === activeId) ?? null;
  const openPlayer = (p: ClutchProfile) => panel?.openPlayer(p.playerId);

  const filteredProfiles = initialProfiles
    .filter((p) => {
      const q = searchQuery.toLowerCase();
      const matchesSearch =
        p.playerName.toLowerCase().includes(q) ||
        p.team.toLowerCase().includes(q) ||
        (p.clutchArchetype ?? '').toLowerCase().includes(q);
      const matchesPos =
        selectedArchetypeFilter === 'ALL' ||
        (selectedArchetypeFilter === 'G' && p.position === 'G') ||
        (selectedArchetypeFilter === 'F' && p.position === 'F') ||
        (selectedArchetypeFilter === 'C' && p.position === 'C');
      const matchesSample = sampleView === 'ALL' || isQualified(p);
      return matchesSearch && matchesPos && matchesSample;
    })
    // Qualified players always sort ahead of unranked ones, whatever the metric;
    // unranked players follow, ordered by attempt count.
    .sort((a, b) => {
      const qa = isQualified(a) ? 1 : 0;
      const qb = isQualified(b) ? 1 : 0;
      if (qa !== qb) return qb - qa;
      if (!qa) return b.clutchFga - a.clutchFga;
      return ((b[sortKey] ?? -Infinity) as number) - ((a[sortKey] ?? -Infinity) as number);
    });

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 p-5 rounded-2xl bg-gradient-to-r from-zinc-900 via-rose-950/20 to-zinc-900 border border-rose-900/30">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="text-xs text-zinc-500 font-mono">Leverage Index (LI ≤ 5 pts, ≤ 5:00 4Q)</span>
            {seasonWindow && (
              <SeasonSourceBadge
                season={seasonWindow.season}
                kind="observed"
                label={`Games through ${seasonWindow.throughDate} · season`}
                title={`Computed from ${seasonWindow.season} games played through ${seasonWindow.throughDate}`}
              />
            )}
          </div>
          <h1 className="text-2xl font-bold tracking-tight text-zinc-100">
            Late-Game Shot Creation, Efficiency & Defensive Stops
          </h1>
          <DataFreshness generatedAt={seasonWindow?.generatedAt} source={DATA_SOURCES.clutch} className="mt-1" />
          <p className="text-sm text-zinc-400 max-w-2xl mt-1">
            Late-game performance in close games (last 5 minutes, within 5 points).
          </p>
          <p className="text-sm mt-2">
            <Link href="/clutch/methodology" className="font-medium text-indigo-400 hover:underline">
              How the clutch metrics work
            </Link>
          </p>
        </div>
      </div>

      <HowToReadDisclosure pageKey="clutch">
        <span data-testid="clutch-methodology">
          {qualifiedCount} of {initialProfiles.length} players have {CLUTCH_MIN_FGA}+ clutch shots and are
          ranked. USCI is not a 0–100 scale.
        </span>
      </HowToReadDisclosure>

      <PageScoreControls
        stats={CLUTCH_SCORE_STATS}
        block={standardScores}
        testId="clutch-score-controls"
        methodologyHref="/clutch/methodology/#standard-scores"
      />

      {/* Main Grid: Left Roster / Right Focus View */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Search & Leaderboard (4 cols) */}
        <div className="lg:col-span-4 space-y-4">
          <div className="p-4 rounded-xl bg-zinc-900/50 border border-zinc-800 space-y-3">
            <div className="relative">
              <Search className="w-4 h-4 absolute left-3 top-3 text-zinc-400" />
              <input
                type="text"
                placeholder="Search closer, team, archetype..."
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                className="w-full pl-9 pr-3 py-2 text-sm bg-zinc-950 border border-zinc-800 rounded-lg text-zinc-200 placeholder-zinc-500 focus:outline-none focus:border-rose-500 transition-colors"
              />
            </div>

            {/* Sample View Toggle */}
            <div className="flex items-center gap-1.5">
              {[
                { label: `Qualified (${CLUTCH_MIN_FGA}+ FGA)`, val: 'QUALIFIED' as const },
                { label: 'All players', val: 'ALL' as const },
              ].map((tab) => (
                <button
                  key={tab.val}
                  onClick={() => setSampleView(tab.val)}
                  className={`flex-1 py-1 text-xs font-semibold rounded-md transition-colors ${
                    sampleView === tab.val
                      ? 'bg-accent-600 text-white shadow-sm'
                      : 'bg-zinc-800/80 text-zinc-400 hover:text-zinc-200 hover:bg-zinc-800'
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            {/* Position Filter Buttons */}
            <div className="flex items-center gap-1.5">
              {[
                { label: 'All Roles', val: 'ALL' },
                { label: 'Guards (G)', val: 'G' },
                { label: 'Wings (F)', val: 'F' },
                { label: 'Bigs (C)', val: 'C' },
              ].map((tab) => (
                <button
                  key={tab.val}
                  onClick={() => setSelectedArchetypeFilter(tab.val)}
                  className={`flex-1 py-1 text-xs font-semibold rounded-md transition-colors ${
                    selectedArchetypeFilter === tab.val
                      ? 'bg-accent-600 text-white shadow-sm'
                      : 'bg-zinc-800/80 text-zinc-400 hover:text-zinc-200 hover:bg-zinc-800'
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            {/* Sort Metric Selector */}
            <div className="flex items-center justify-between text-xs text-zinc-400 pt-1">
              <span className="flex items-center gap-1">
                <ArrowUpDown className="w-3 h-3 text-rose-400" /> Sort metric:
              </span>
              <div role="tablist" aria-label="Sort key" className="flex gap-2">
                <button role="tab" aria-selected={sortKey === 'usciScore'}
                  onClick={() => setSortKey('usciScore')}
                  title={usciRangeText}
                  className={`underline-offset-2 ${sortKey === 'usciScore' ? 'text-rose-400 underline font-semibold' : 'hover:text-zinc-200'}`}
                >
                  USCI
                </button>
                <button role="tab" aria-selected={sortKey === 'clutchTsPct'}
                  onClick={() => setSortKey('clutchTsPct')}
                  className={`underline-offset-2 ${sortKey === 'clutchTsPct' ? 'text-rose-400 underline font-semibold' : 'hover:text-zinc-200'}`}
                >
                  Clutch TS%
                </button>
                <button role="tab" aria-selected={sortKey === 'cDwpa'}
                  onClick={() => setSortKey('cDwpa')}
                  className={`underline-offset-2 ${sortKey === 'cDwpa' ? 'text-rose-400 underline font-semibold' : 'hover:text-zinc-200'}`}
                >
                  c-dWPA
                </button>
              </div>
            </div>
          </div>

          {/* Player Scroll List */}
          <div className="rounded-xl border border-zinc-800 bg-zinc-900/30 overflow-hidden divide-y divide-zinc-800/60 max-h-[620px] overflow-y-auto">
            {filteredProfiles.slice(0, 50).map((profile) => {
              const isSelected = profile.playerId === activeId;
              return (
                <button
                  type="button"
                  key={profile.playerId}
                  onClick={() => openPlayer(profile)}
                  aria-haspopup="dialog"
                  data-player-open={profile.playerId}
                  className={`w-full text-left p-3 flex items-center justify-between transition-colors ${
                    isSelected
                      ? 'bg-rose-950/40 border-l-4 border-l-rose-500 text-zinc-100'
                      : 'hover:bg-zinc-800/40 text-zinc-300'
                  }`}
                >
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="text-[11px] font-mono text-zinc-500 w-7">
                        {isQualified(profile) && profile.clutchRank != null ? `#${profile.clutchRank}` : '–'}
                      </span>
                      <span className="font-semibold text-sm">{profile.playerName}</span>
                      <span className="text-[11px] sm:text-[10px] font-mono px-1.5 py-0.5 rounded bg-zinc-800 text-zinc-400">
                        {profile.team} · {profile.position}
                      </span>
                    </div>
                    <div className="text-xs text-zinc-400 truncate max-w-[210px] mt-0.5">
                      {isQualified(profile)
                        ? `${profile.clutchArchetype ?? ''} · ${profile.clutchFga} FGA`
                        : `Unranked · ${profile.clutchFga} of ${CLUTCH_MIN_FGA} clutch FGA`}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <div className="text-right">
                      <div className="text-xs font-bold text-rose-400">
                        <StaticScoreText
                          data={pageStatScore(profile, standardScores, findPageStat(CLUTCH_SCORE_STATS, sortKey)!, profile.position)}
                          view={scoreView}
                          testId="clutch-list-score"
                          valueText={
                            sortKey === 'usciScore'
                              ? (profile.usciScore != null ? `${profile.usciScore}` : 'N/A')
                              : sortKey === 'clutchTsPct'
                              ? (profile.clutchTsPct != null ? `${profile.clutchTsPct}%` : 'N/A')
                              : formatSignedPct(profile.cDwpa)
                          }
                        />
                      </div>
                      <div className="text-[11px] sm:text-[9px] text-zinc-500 uppercase">
                        {sortKey === 'usciScore' ? 'USCI' : sortKey === 'clutchTsPct' ? 'TS%' : 'c-dWPA'}
                      </div>
                    </div>
                    <ChevronRight className="w-4 h-4 text-zinc-500" />
                  </div>
                </button>
              );
            })}
          </div>
        </div>

        {/* Right Column: league scatter (8 cols). The selected player's clutch card is in the player panel. */}
        <div className="lg:col-span-8 space-y-5">
          {/* Pressure Resilience Scatter (TS% vs Turnover Fragility) */}
          <PressureResiliencePlot
            profiles={initialProfiles}
            selectedProfile={selectedProfile}
            onSelectProfile={openPlayer}
          />

        </div>
      </div>
    </div>
  );
};
