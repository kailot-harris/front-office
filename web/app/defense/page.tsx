import React from 'react';
import { getDefensePageData } from '@/lib/data';
import { DefenseClient } from '@/components/defense/DefenseClient';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { HowToRead } from '@/components/HowToRead';
import { DataStamp } from '@/components/DataStamp';
import { MethodologyLink } from '@/components/MethodologyNotes';

export const metadata = {
  title: 'NFL Defense: Leaders, Coverage and Team Defense',
  description:
    'Defensive leaders, corner and safety coverage figures against their position norms, team defensive EPA, and where opponents threw and ran against each defense.',
};

export default function DefensePage() {
  const data = getDefensePageData();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-fo-accent">NFL</span> Defense
        </h1>
        <DataStamp
          generatedAt={data?.generated_at}
          source="nflverse (play-by-play, snap counts, player stats), Pro Football Reference charting"
        />
        <p className="text-slate-400 text-sm mt-1 max-w-3xl">
          Defense: pass rush and takeaways, coverage by corners and safeties, and what opponents did against each
          defense. <MethodologyLink href="/defense/methodology/" />
        </p>
      </div>

      <HowToRead pageKey="defense">
        <p>
          <strong>Defenders</strong> starts with the defensive leader boards (sacks, pressures, tackles for loss,
          interceptions). Below them, pick a corner or safety to see how often passes went his way while he was on the
          field and how those passes went, each against the norm for his position. A figure is ranked only when his
          sample is large enough to be stable; smaller samples show as an early read or are withheld.{' '}
          <strong>Teams</strong> shows each defense&apos;s EPA and success rate allowed (lower is better), then where
          opponents threw and ran against a chosen defense compared with what the same offenses did elsewhere.
        </p>
      </HowToRead>

      {/* One player panel for the page: leader names open it in place. */}
      <PlayerDetailProvider>
        <DefenseClient data={data} />
      </PlayerDetailProvider>
    </div>
  );
}
