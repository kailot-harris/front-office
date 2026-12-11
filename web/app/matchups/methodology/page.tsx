import React from 'react';
import { getMatchupsData } from '@/lib/data';
import { formatSeasonLabel } from '@/lib/season';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { ensembleFacts } from '@/lib/ensembleFacts';

export const metadata = {
  title: 'Matchups Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA Matchups page is built: which games it covers, the two projection bases, how the ensemble projects a game, and how live win probability works.',
};

export default function MatchupsMethodologyPage() {
  const dataset = getMatchupsData();
  const seasonLabel = formatSeasonLabel(dataset.season_label) ?? dataset.season_label;
  const ensembleGames = dataset.games_ensemble_basis ?? dataset.games_ratings_basis;
  const facts = ensembleFacts(dataset.ratings_source);

  return (
    <MethodologyPage
      title="Matchups: methodology"
      generatedAt={payloadGeneratedAt(dataset)}
      source={DATA_SOURCES.matchups}
      backHref="/matchups/" backLabel="Back to Matchups">
      <MethodologySection id="coverage" title="Which games appear">
        <p>
          Every game of the {seasonLabel} season, and only that season, grouped into weekly slates.
          Past weeks show the final score next to the model&rsquo;s pre-game forecast and whether it
          was correct. The active week&rsquo;s projections are made right before tip-off, and they are
          the only numbers on this page scored for accuracy. Upcoming weeks show a pending projection
          with no result yet. The projection basis below says which model produced each game&rsquo;s
          number.
        </p>
      </MethodologySection>

      <MethodologySection id="projection-basis" title="Projection basis">
        <p>
          {dataset.games_logged_basis} game{dataset.games_logged_basis === 1 ? ' uses' : 's use'} the logged
          slate model&rsquo;s own pre-game projection, which is the only one graded for accuracy. The
          other {ensembleGames} use the 4-model ensemble (see{' '}
          <a href="#ensemble-method" className="underline underline-offset-2">how the ensemble projects a game</a>).
          The two are never averaged, and every game is labeled with its source.
        </p>
      </MethodologySection>

      <MethodologySection id="ensemble-method" title="How the ensemble projects a game">
        {facts ? (
          <p>
            The ensemble blends four team ratings: {facts.bpmPct}% box plus-minus (BPM),{' '}
            {facts.rapmPct}% regularized adjusted plus-minus (RAPM), {facts.shotQualityPct}% shot
            quality and fatigue, and {facts.embeddingsPct}% embeddings. A game&rsquo;s expected margin
            is the difference between the two teams&rsquo; blended ratings, plus {facts.hcaPoints}{' '}
            points for the home team, plus each side&rsquo;s schedule drag from rest, back-to-backs,
            travel distance, time-zone shifts and the altitude in Denver and Utah. A normal curve turns
            that margin into a win probability. Its spread is {facts.sigmaPoints} points, widened when
            the four models disagree about either team, so an uncertain game sits closer to 50%.
            Nothing is simulated per game, and there is no injury adjustment.
          </p>
        ) : null}
        <p>The exact formula, as the build records it:</p>
        <pre className="whitespace-pre-wrap rounded bg-slate-900/80 px-3 py-2 text-xs">
          <code data-testid="ensemble-formula">{dataset.ratings_source}</code>
        </pre>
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
