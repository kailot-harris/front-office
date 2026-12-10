import React from 'react';
import { getLiveEventIds, getPostseason } from '@/lib/data';
import { PostseasonClient } from '@/components/postseason/PostseasonClient';
import { HowToRead } from '@/components/HowToRead';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES } from '@/lib/dataStamp';

export const metadata = {
  title: 'NFL Postseason: Bracket, Forecasts and Results',
  description:
    "The real NFL playoff bracket: every scheduled postseason game, its state, the model's forecast and, once it is final, whether the forecast was right.",
};

export default function PostseasonPage() {
  const data = getPostseason();
  const eventIds = getLiveEventIds();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-fo-accent">NFL</span> Postseason{data ? ` ${data.season}` : ''}
        </h1>
        <DataStamp generatedAt={data?.generated_at} source={DATA_SOURCES.nflverse} />
        <p className="text-slate-400 text-sm mt-1 max-w-3xl">
          The real playoff bracket, round by round. Each game shows the model&apos;s forecast; after the final whistle,
          the pre-game forecast is graded against the result.
        </p>
      </div>

      <HowToRead pageKey="postseason">
        <p>
          A <strong>pre-game forecast</strong> is the home team&apos;s win probability the model recorded before
          kickoff, as published in the model&rsquo;s forecast ledger. Only those are graded here. A{' '}
          <strong>current forecast</strong> is the latest projection for a game that has not started, and it can still
          change. A game with no forecast recorded before kickoff is shown but not graded: nothing is filled in after
          the fact. The Super Bowl is at a neutral site. For what-if projections of the field, use the Playoff
          Simulator.
        </p>
      </HowToRead>

      <PostseasonClient data={data} eventIds={eventIds} />
    </div>
  );
}
