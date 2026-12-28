import React from 'react';
import { getLiveEventIds, getPostseason, getPostseasonProjectedField } from '@/lib/data';
import { PostseasonClient } from '@/components/postseason/PostseasonClient';
import { HowToRead } from '@/components/HowToRead';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES } from '@/lib/dataStamp';

export const metadata = {
  title: 'NFL Postseason: Bracket, Forecasts and Results',
  description:
    "The NFL playoff bracket: the projected field until the league schedules games, then every postseason game, the model's forecast and whether it was right.",
};

export default function PostseasonPage() {
  const data = getPostseason();
  const projectedField = getPostseasonProjectedField();
  const eventIds = getLiveEventIds();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-fo-accent">NFL</span> Postseason{data ? ` ${data.season}` : ''}
        </h1>
        <DataStamp generatedAt={data?.generated_at} source={DATA_SOURCES.nflverse} />
        <p className="text-slate-400 text-sm mt-1 max-w-3xl">
          The playoff bracket. Until the league schedules a game, its slot shows the clubs the standings would put
          there. Scheduled games show the model&apos;s forecast, graded against the result after the final whistle.
        </p>
      </div>

      <HowToRead pageKey="postseason">
        <p>
          A <strong>projected</strong> slot holds the clubs that would play there if the season ended with the latest
          standings. Ties are broken by the NFL&rsquo;s rules, with a few three-way and last-resort steps simplified.{' '}
          <strong>Playoff probability</strong> is the share of simulated seasons in which the club makes the playoffs, not
          its chance of winning that game. A projected slot is replaced by the real game once the league schedules it, and it is never graded.
        </p>
        <p>
          A <strong>pre-game forecast</strong> is the home team&apos;s win probability the model recorded before
          kickoff, as published in the model&rsquo;s forecast ledger. Only those are graded here. A{' '}
          <strong>current forecast</strong> is the latest projection for a game that has not started, and it can still
          change. A game with no forecast recorded before kickoff is shown but not graded: nothing is filled in after
          the fact. The Super Bowl is at a neutral site. To try out results and see how the field changes, use
          the Playoff Simulator.
        </p>
      </HowToRead>

      <PostseasonClient data={data} projectedField={projectedField} eventIds={eventIds} />
    </div>
  );
}
