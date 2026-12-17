import React from 'react';
import { Metadata } from 'next';
import { getMatchupsIndex, getMatchupsWeek } from '@/lib/data';
import { MatchupsView } from '@/components/matchups/MatchupsView';

export const metadata: Metadata = {
  title: { absolute: 'Matchups & Elo Projections | MLB Analytics' },
  description:
    'Every game of the season grouped into weekly slates, with pre-game Elo win probabilities graded against results.',
};

export default function MatchupsPage() {
  const dataset = getMatchupsIndex();
  // Only the opening slate is inlined into the HTML; the rest load on demand.
  const initialMatchups = getMatchupsWeek(dataset.active_week);
  // game_pk -> week lookup for ?game= deep links (e.g. the team pages' schedule links):
  // only the ids are inlined, the rows still load per week on demand.
  const weekGames: Record<number, number[]> = {};
  for (const slate of dataset.available_weeks) {
    weekGames[slate.week] = getMatchupsWeek(slate.week).map((m) => m.game_pk);
  }

  return <MatchupsView dataset={dataset} initialMatchups={initialMatchups} weekGames={weekGames} />;
}
