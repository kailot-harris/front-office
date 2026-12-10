import { Metadata } from 'next';
import { getMatchupsIndex, getMatchupsWeek, getPostseasonOpsData, getWorldSeriesData } from '@/lib/data';
import type { Matchup } from '@/lib/matchupTypes';
import { PostseasonOpsClient } from '@/components/PostseasonOpsClient';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/Glossary';
import { DataFreshness, payloadGeneratedAt } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';

export const metadata: Metadata = {
  title: 'Postseason',
  description:
    'The 12-team MLB postseason bracket: the World Series games and results, and simulated advancement chances by round (WC/DS/LCS/WS).',
};

export default function PostseasonPage() {
  const data = getPostseasonOpsData();
  const worldSeries = getWorldSeriesData();
  // The World Series games' own matchup rows (same game_pk), for the game panel: they add
  // the away probability, projection basis, graded result, round and week.
  const wsPks = new Set((worldSeries?.games ?? []).map((g) => g.game_pk));
  const worldSeriesMatchups: Matchup[] = [];
  if (wsPks.size > 0) {
    for (const slate of getMatchupsIndex().available_weeks) {
      for (const m of getMatchupsWeek(slate.week)) if (wsPks.has(m.game_pk)) worldSeriesMatchups.push(m);
    }
  }

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-sky-400">MLB</span> Postseason</span>
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(data)} source={DATA_SOURCES.postseason} />
            <p className="text-slate-400 text-sm mt-1">
              The 12-team bracket: World Series games and results, and advancement chances by round.{' '}
              <MethodologyLink href="/methodology/#postseason" />
            </p>
            <div className="max-w-xl mt-4">
              <HowToRead pageKey="postseason">
                Advancement odds compound round over round, so a team&apos;s World Series
                probability is always lower than its Wild Card win probability — it&apos;s the
                chance of winning every round in sequence. Seeds 1 and 2 skip the Wild Card
                Series; <GlossaryTerm term="HCA" /> goes to the higher seed.
              </HowToRead>
            </div>
          </div>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-sky-400 via-sky-500/40 to-transparent" />
      </div>

      <PostseasonOpsClient data={{ bracket: data.bracket }} worldSeries={worldSeries} worldSeriesMatchups={worldSeriesMatchups} />
    </div>
  );
}
