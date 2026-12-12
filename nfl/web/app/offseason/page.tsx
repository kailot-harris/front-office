import React from 'react';
import { getOffseason } from '@/lib/data';
import { OffseasonClient } from '@/components/offseason/OffseasonClient';
import { HowToRead } from '@/components/HowToRead';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES } from '@/lib/dataStamp';

export const metadata = {
  title: 'NFL Offseason: Free Agents, Cap Commitments, Draft Order and Trades',
  description:
    "Pending NFL free agents, each team's cap commitments for next season, the next draft's first-round order and offseason trades, from OverTheCap contracts and nflverse data.",
};

export default function OffseasonPage() {
  const data = getOffseason();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-fo-accent">NFL</span> Offseason{data ? ` ${data.next_season}` : ''}
        </h1>
        <DataStamp generatedAt={data?.generated_at} source={DATA_SOURCES.offseason} />
        <p className="text-slate-400 text-sm mt-1 max-w-3xl">
          Who is about to hit free agency, what each team already owes against next season&apos;s cap, where each team
          picks in the first round of the draft and the trades made since the Super Bowl.
        </p>
      </div>

      <HowToRead pageKey="offseason">
        <p>
          <strong>Pending free agents</strong> are players whose current contract, as OverTheCap lists it, ends with
          this season. <strong>APY</strong> is the contract&apos;s average annual value, in millions of dollars.{' '}
          <strong>Cap commitments</strong> add up each team&apos;s next-season cap numbers for the contracts it holds
          today; cap space appears only once the league announces next season&apos;s cap. The{' '}
          <strong>draft order</strong> is worked out from final results, so it stays empty until the regular season is
          over. <strong>SOS</strong> is strength of schedule: the combined winning percentage of a team&apos;s
          opponents. Nothing on this page is estimated or filled in by hand.
        </p>
      </HowToRead>

      <OffseasonClient data={data} />
    </div>
  );
}
