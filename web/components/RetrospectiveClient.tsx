'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { Trophy, Activity, ArrowRight } from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { HowToRead } from '@/components/HowToRead';
import { TeamProjection } from '@/lib/types';
import { PlayoffBracketSeason, BracketSeries } from '@/lib/playoffTypes';

interface RetrospectiveClientProps {
  teams: TeamProjection[];
  bracketData?: (PlayoffBracketSeason & { champion?: string }) | null;
  /** Freshness/source line rendered under the h1 (front-office#267). */
  dataStamp?: React.ReactNode;
}

/** Seed for a team, only where a bracket prediction carries one. */
function suppliedSeed(series: BracketSeries[], abbr: string): number | null {
  for (const s of series) {
    const f = s.prediction?.forecast;
    if (!f) continue;
    if (f.teamHighAbbr === abbr && f.seedHigh != null) return f.seedHigh;
    if (f.teamLowAbbr === abbr && f.seedLow != null) return f.seedLow;
  }
  return null;
}

// NOTE (2026-11-02, WNBA_analytics#128): this component used to render a
// "Roster Cap Efficiency" / payroll-per-win tab sourced from
// cba_cap_sheet.json's totalPayroll2026/cbaTier/hardCapCrunchIndex fields.
// Those fields were generated from unseeded runif() draws with no real WNBA
// contract/salary data behind them and have been removed end-to-end (see
// build_cba_cap_dataset.R's provenance comment). The tab and its `capSheet`
// prop were removed rather than fed real-but-partial data, since no real
// payroll figure exists to replace them with.
export const RetrospectiveClient: React.FC<RetrospectiveClientProps> = ({
  teams,
  bracketData,
  dataStamp,
}) => {
  const [activeTab, setActiveTab] = useState<'champions' | 'variants'>('champions');

  // Find Finals Series & Champion
  const allSeries = bracketData?.series ?? [];
  const finalsSeries = allSeries.find((s) => s.round === 'Finals');
  const championAbbr =
    bracketData?.champion || (finalsSeries?.seriesComplete ? finalsSeries.winner : null);
  const championName = championAbbr
    ? finalsSeries?.winner === championAbbr
      ? finalsSeries.winnerName
      : teams.find((t) => t.team === championAbbr)?.team_name || championAbbr
    : null;

  // Finals participants, series winner (or current leader) first
  const finalists = finalsSeries
    ? [
        { abbr: finalsSeries.teamA, name: finalsSeries.teamNameA, wins: finalsSeries.winsA },
        { abbr: finalsSeries.teamB, name: finalsSeries.teamNameB, wins: finalsSeries.winsB },
      ].sort((a, b) => Number(b.abbr === finalsSeries.winner) - Number(a.abbr === finalsSeries.winner))
    : [];

  const headline = championName
    ? `${championName} Crowned 2026 WNBA Champions`
    : finalsSeries
      ? `${finalsSeries.teamNameA} vs. ${finalsSeries.teamNameB}`
      : 'Finals result not available';

  return (
    <div className="space-y-6">
      {/* Retrospective Header */}
      <div className="relative pb-6 border-b border-slate-800">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex items-center gap-2">
              <span className="text-[11px] font-mono uppercase tracking-wider font-semibold px-2 py-0.5 rounded bg-amber-500/10 text-amber-300 border border-amber-500/20">
                Season Retrospective
              </span>
              <span className="text-xs text-slate-400">2026 Campaign Summary</span>
            </div>
            <h1 className="text-3xl font-black tracking-tight text-white mt-1">
              2026 WNBA Analytics Season Retrospective
            </h1>
            {dataStamp}
            <p className="text-slate-400 text-sm mt-1">
              Championship result and model variant descriptions for the 2026 season.
            </p>
            <div className="mt-2">
              <HowToRead pageKey="retrospective">
                The Championship Summary tab shows the Finals result and series score, with each
                finalist&apos;s seed and projected wins where the published data supplies them. The
                Model Variants tab links to the graded per-game variant comparison. Measured
                calibration, including <GlossaryTerm termKey="brierScore" />, is on the{' '}
                <Link href="/diagnostics" className="underline">
                  Diagnostics
                </Link>{' '}
                page.
              </HowToRead>
            </div>
          </div>
          <div className="flex items-center gap-3">
            <Link
              href="/bracket-2026"
              className="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-semibold rounded-lg bg-surface-raised hover:bg-slate-800 text-slate-200 border border-slate-800 transition-colors"
            >
              Playoff Bracket &rarr;
            </Link>
            <Link
              href="/offseason"
              className="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-semibold rounded-lg bg-accent-500/20 hover:bg-accent-500/30 text-accent-300 border border-accent-500/40 transition-colors"
            >
              Offseason Dynamics &rarr;
            </Link>
          </div>
        </div>
      </div>

      {/* Navigation Tabs */}
      <div className="flex items-center gap-2 border-b border-slate-800 pb-2">
        <button
          onClick={() => setActiveTab('champions')}
          className={`flex items-center gap-2 px-3.5 py-2 rounded-lg text-xs font-semibold transition-all ${
            activeTab === 'champions'
              ? 'bg-amber-500/20 text-amber-300 border border-amber-500/40'
              : 'text-slate-400 hover:text-white hover:bg-slate-800/60'
          }`}
        >
          <Trophy className="w-4 h-4" />
          Championship Summary
        </button>
        <button
          onClick={() => setActiveTab('variants')}
          className={`flex items-center gap-2 px-3.5 py-2 rounded-lg text-xs font-semibold transition-all ${
            activeTab === 'variants'
              ? 'bg-sky-500/20 text-sky-300 border border-sky-500/40'
              : 'text-slate-400 hover:text-white hover:bg-slate-800/60'
          }`}
        >
          <Activity className="w-4 h-4" />
          Model Variants
        </button>
      </div>

      {/* Tab: Champions */}
      {activeTab === 'champions' && (
        <div className="space-y-6">
          <div className="p-6 rounded-xl border border-amber-500/30 bg-gradient-to-br from-slate-900 via-amber-950/20 to-slate-900">
            <div className="flex flex-col md:flex-row items-start md:items-center justify-between gap-6">
              <div className="flex items-center gap-4">
                <div className="p-2.5 rounded-xl bg-amber-500/10 border border-amber-500/20">
                  {championAbbr ? (
                    <TeamLink team={championAbbr}><TeamLogo team={championAbbr} size="lg" /></TeamLink>
                  ) : (
                    <Trophy className="w-10 h-10 text-amber-400" />
                  )}
                </div>
                <div>
                  {(championAbbr || finalsSeries) && (
                    <div className="flex items-center gap-2">
                      <span className="text-[11px] font-mono uppercase tracking-wider font-semibold px-2 py-0.5 rounded bg-amber-500/20 text-amber-300 border border-amber-500/30">
                        {championAbbr ? '2026 WNBA Champions' : 'Finals in progress'}
                      </span>
                      {finalsSeries && (
                        <span className="text-xs text-slate-400">
                          Finals: {finalsSeries.gamesPlayed}{' '}
                          {finalsSeries.gamesPlayed === 1 ? 'game' : 'games'} played
                        </span>
                      )}
                    </div>
                  )}
                  <h2 className="text-2xl font-bold text-white tracking-tight mt-1">{headline}</h2>
                </div>
              </div>
              {finalsSeries && (
                <div className="bg-surface-raised border border-slate-800 rounded-xl p-4 flex gap-6 text-center">
                  <div>
                    <span className="text-slate-400 text-xs block">Finals Matchup</span>
                    <span className="text-amber-400 font-mono font-bold text-lg">
                      {finalsSeries.teamA} vs {finalsSeries.teamB}
                    </span>
                  </div>
                  <div className="border-l border-slate-800 pl-6">
                    <span className="text-slate-400 text-xs block">Series Score</span>
                    <span className="text-white font-mono font-bold text-lg">
                      {finalsSeries.winsA} — {finalsSeries.winsB}
                    </span>
                  </div>
                  <div className="border-l border-slate-800 pl-6">
                    <span className="text-slate-400 text-xs block">Games Played</span>
                    <span className="text-sky-400 font-mono font-bold text-lg">{finalsSeries.gamesPlayed}</span>
                  </div>
                </div>
              )}
            </div>
          </div>

          {/* Finals Breakdown Grid */}
          {finalists.length > 0 && (
            <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
              {finalists.map((f) => {
                const projection = teams.find((t) => t.team === f.abbr);
                const seed = suppliedSeed(allSeries, f.abbr);
                const details = [
                  projection ? `${projection.conference} Conference` : null,
                  projection?.proj_wins != null ? `${projection.proj_wins.toFixed(1)} projected wins` : null,
                ].filter(Boolean);
                return (
                  <div key={f.abbr} className="p-5 rounded-xl border border-slate-800 bg-surface-raised/40 space-y-3">
                    <div className="flex items-center justify-between gap-3">
                      <div className="flex items-center gap-3">
                        <TeamLink team={f.abbr}><TeamLogo team={f.abbr} size="md" /></TeamLink>
                        <div>
                          <h3 className="text-base font-bold text-white"><TeamLink team={f.abbr}>{f.name}</TeamLink></h3>
                          {details.length > 0 && (
                            <span className="text-xs text-slate-400">{details.join(' · ')}</span>
                          )}
                        </div>
                      </div>
                      {seed != null && (
                        <span className="text-xs font-mono font-bold px-2 py-0.5 rounded bg-sky-500/10 text-sky-400 border border-sky-500/20 shrink-0">
                          Seed #{seed}
                        </span>
                      )}
                    </div>
                    <p className="text-xs text-slate-300">
                      Finals series wins: <span className="font-mono font-bold text-white">{f.wins}</span>
                    </p>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      )}

      {/* Tab: Model Variants */}
      {activeTab === 'variants' && (
        <div className="rounded-xl border border-slate-800 bg-surface-raised/40 px-6 py-5 flex flex-wrap items-center justify-between gap-4">
          <div className="space-y-1 max-w-2xl">
            <h3 className="font-bold text-white text-base">Model Variants</h3>
            <p className="text-xs text-slate-400 leading-relaxed">
              Every model variant is graded on the same games as the production rolling-margin
              formula across both evaluation sets (the 2019–2026 leave-one-season-out calibration
              population and the 2026 season holdout).
            </p>
          </div>
          <Link
            href="/variants"
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-lg text-sm font-semibold bg-sky-500/15 hover:bg-sky-500/25 text-sky-300 border border-sky-500/30 transition-colors"
          >
            Compare variants <ArrowRight className="w-4 h-4" aria-hidden="true" />
          </Link>
        </div>
      )}
    </div>
  );
};
