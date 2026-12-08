import React from 'react';
import { getMatchupsData } from '@/lib/data';
import { formatSeasonLabel } from '@/lib/season';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';

export const metadata = {
  title: 'Matchups Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA Matchups page is built: which games it covers, the two projection bases, how games are graded, and how live win probability works.',
};

export default function MatchupsMethodologyPage() {
  const dataset = getMatchupsData();
  const seasonLabel = formatSeasonLabel(dataset.season_label) ?? dataset.season_label;

  return (
    <MethodologyPage
      title="Matchups: methodology"
      generatedAt={payloadGeneratedAt(dataset)}
      source={DATA_SOURCES.matchups}
      backHref="/matchups/" backLabel="Back to Matchups">
      <MethodologySection id="coverage" title="Which games appear">
        <p>
          Every game of the {seasonLabel} season — and only that season — bucketed into
          weekly slates. Past weeks show the real final score next to the model&apos;s pre-game
          forecast and whether it graded out correct; the active week shows live projections; upcoming
          weeks show the pending projection with no score or result.
        </p>
        <p>
          Past weeks show the real final score next to the model&rsquo;s pre-game forecast, graded as
          correct or not. The active week&rsquo;s projections are generated right before tip-off and
          are the only numbers on this page scored for accuracy; upcoming weeks show a pending
          projection with no result yet. The projection basis note below tells you whether a given
          game&rsquo;s number came from the logged slate model or the separate 4-model ensemble —
          the two are never averaged together.
        </p>
      </MethodologySection>

      <MethodologySection id="projection-basis" title="Projection basis">
        <p className="font-mono text-xs">
          Projection basis: {dataset.games_logged_basis} game
          {dataset.games_logged_basis === 1 ? '' : 's'} carry the logged slate model&apos;s own
          pre-game projection — the only basis that is graded for accuracy —
          and {dataset.games_ensemble_basis ?? dataset.games_ratings_basis} are projected from
          the primary 4-model ensemble ({dataset.ratings_source}). The two come from unrelated
          inputs, are never averaged, and every game is labelled with the one that produced it.
        </p>
      </MethodologySection>

      <MethodologySection id="live" title="Live win probability">
        <p>
          Live win probability starts from the model&apos;s logged pre-game projection, updates with the score, possession, and time left,
          and applies R-fitted player-value adjustments for late scratches and official ruled-out injuries.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
