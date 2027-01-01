import React from 'react';
import Link from 'next/link';
import { getPlayoffPicture, getPostseason } from '@/lib/data';
import { PlayoffsClient } from '@/components/PlayoffsClient';
import { GlossaryTerm } from '@/components/Glossary';
import { HowToRead } from '@/components/HowToRead';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'NFL Playoff Simulator: Projected 14-Team Field',
  description:
    '14-team provisional NFL playoff field (Seeds 1–7), official tiebreaker resolution, bubble contenders, and 10,000-trial Monte Carlo bracket simulation from Wild Card through the Super Bowl.',
};

export default function PlayoffsPage() {
  const dataset = getPlayoffPicture();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      {/* Header Banner */}
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex items-center gap-2 mb-1">
              <span className="text-xs text-slate-400 font-mono">14 Seeds (7 AFC / 7 NFC)</span>
            </div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-emerald-400">NFL</span> Playoff Simulator</span>
            </h1>
            <DataStamp generatedAt={generatedAtOf(dataset)} source={DATA_SOURCES.nflverse} />
            <p className="text-slate-400 text-sm mt-1 max-w-3xl">
              Provisional 14-team postseason field resolved via real NFL tiebreakers (head-to-head, division, common games, conference, SOV, and SOS). Includes round-by-round <GlossaryTerm term="Monte Carlo Simulation" className="text-slate-300" /> advancement equity and single-trial simulation.
            </p>
            <p className="text-slate-400 text-sm mt-1 max-w-3xl">
              This page projects the field. The real bracket, with each game&apos;s forecast and result, is on the{' '}
              <Link href="/postseason" className="font-semibold text-fo-accent underline underline-offset-2">
                Postseason
              </Link>{' '}
              page.
            </p>
          </div>

          {/* Quick Context Chips */}
          <div className="flex items-center gap-2.5 text-xs font-mono">
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">Simulations</span>
              <span className="text-white font-bold">{dataset.n_simulations.toLocaleString()} Trials</span>
            </div>
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">Seeding Format</span>
              <span className="text-amber-400 font-bold">14 Teams (4 Div + 3 WC)</span>
            </div>
          </div>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent" />
      </div>

      <HowToRead pageKey="playoffs">
        <p>
          Seeding is decided by the <strong>same tiebreaker order the NFL actually uses</strong>: head-to-head
          record, division record, common games, conference record, then <strong>SOV</strong> (Strength of
          Victory, the combined record of teams you&apos;ve beaten) and <strong>SOS</strong> (Strength of Schedule,
          the combined record of everyone you&apos;ve played). The bracket odds come from a{' '}
          <GlossaryTerm term="Monte Carlo Simulation" className="text-slate-300" /> that replays the remaining
          schedule and every playoff round thousands of times, so a team&apos;s Super Bowl odds reflect both its
          seed and its projected strength in each potential matchup, not just its current record.
        </p>
      </HowToRead>

      {/* Main Interactive Client */}
      <PlayoffsClient dataset={dataset} postseason={getPostseason()} />
    </div>
  );
}
