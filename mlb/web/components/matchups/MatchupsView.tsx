import React from 'react';
import type { Matchup, MatchupsIndex } from '@/lib/matchupTypes';
import { MatchupsClient } from '@/components/MatchupsClient';
import { HowToRead } from '@/components/HowToRead';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { DataFreshness, payloadGeneratedAt } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';

/**
 * The Matchups page body, from data passed in. app/matchups/page.tsx feeds it the published
 * payloads; the test-only live-cards fixture page feeds it a recorded slate, so the live-card
 * spec does not depend on which games the published data still has unplayed.
 */
export function MatchupsView({
  dataset,
  initialMatchups,
  weekGames,
}: {
  dataset: MatchupsIndex;
  initialMatchups: Matchup[];
  weekGames: Record<number, number[]>;
}) {
  const accuracyPct =
    dataset.overall_accuracy !== null ? `${(dataset.overall_accuracy * 100).toFixed(1)}%` : '—';

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      {/* Header Banner */}
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex items-center gap-2 mb-1">
              <span className="text-xs text-slate-400 font-mono">
                {dataset.available_weeks.length} weeks · {dataset.total_games} games
              </span>
            </div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-sky-400">MLB</span> Matchups</span>
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(dataset)} source={DATA_SOURCES.matchups} />
            <p className="text-slate-400 text-sm mt-1 max-w-3xl">
              This season&rsquo;s games by week: forecast before, result after.{' '}
              <MethodologyLink href="/matchups/methodology/" />
            </p>
            <div className="max-w-xl mt-4">
              <HowToRead pageKey="matchups">
                Each row is one real game. The win probability on a completed game comes from the current{' '}
                <GlossaryTerm term="Elo" /> model, replayed over the season in date order: each game uses only
                games played before it, and is then graded against what actually happened. It is not the number
                this site showed on the day, and it changes when the model is updated. Games that haven&apos;t
                been played yet show a forward-looking projection from each team&apos;s current rating.
              </HowToRead>
            </div>
          </div>

          {/* Context Chips */}
          <div className="flex items-center gap-2.5 text-xs font-mono flex-shrink-0">
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-400 block text-[11px] sm:text-[10px] uppercase">Active Slate</span>
              <span className="text-white font-bold">Week {dataset.active_week}</span>
            </div>
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-400 block text-[11px] sm:text-[10px] uppercase">Season Record</span>
              <span className="text-emerald-400 font-bold">
                {dataset.correct_picks} / {dataset.graded_games} ({accuracyPct})
              </span>
            </div>
          </div>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-sky-400 via-sky-500/40 to-transparent" />
      </div>

      <MatchupsClient index={dataset} initialMatchups={initialMatchups} weekGames={weekGames} />
    </div>
  );
}
