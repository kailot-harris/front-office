import { getPostseason } from '@/lib/data';
import { PostseasonClient } from '@/components/postseason/PostseasonClient';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';

export const metadata = {
  title: 'NBA Postseason: Bracket, Series Predictions and Results',
  description:
    "The real NBA play-in and playoff bracket: every series' state, the model's prediction recorded before Game 1 and, once the series is over, whether it was right.",
};

export default function PostseasonPage() {
  const data = getPostseason();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-fo-accent">NBA</span> Postseason{data ? ` ${data.season_label}` : ''}
        </h1>
        <DataFreshness generatedAt={payloadGeneratedAt(data)} source={DATA_SOURCES.postseason} className="mt-1" />
        <p className="text-slate-400 text-sm mt-1 max-w-3xl">
          The real play-in and playoff bracket, round by round. Each series shows the model&apos;s prediction from before
          Game 1; when the series ends, that prediction is graded against the result.
        </p>
      </div>

      <HowToReadDisclosure pageKey="postseason">
        A <strong>series prediction</strong> is the Playoff Simulator&apos;s best-of-7 simulation for the two teams, with
        home court to the team hosting Game 1. It is recorded once, before Game 1 tips off, and never recomputed: a
        series whose Game 1 started before a prediction was recorded is shown but not graded. A play-in game is graded on
        the pre-game forecast logged before tip-off in the model&apos;s forecast ledger. Live scores update during games
        but are never graded. For what-if matchups, use the Playoff Simulator.
      </HowToReadDisclosure>

      <PostseasonClient data={data} />
    </div>
  );
}
