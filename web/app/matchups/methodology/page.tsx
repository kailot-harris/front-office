import React from 'react';
import { Metadata } from 'next';
import { getMatchupsData } from '@/lib/data';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Matchups Methodology',
  description:
    'Which WNBA games carry a graded pre-game prediction, and what the season-rating estimate on the other cards is.',
};

export default function MatchupsMethodologyPage() {
  const data = getMatchupsData();
  const s = data?.summary;

  return (
    <MethodologyPage title="Matchups: methodology" backHref="/matchups/" backLabel="Back to Matchups">
      <MethodologySection id="coverage" title="Prediction coverage">
        {s ? (
          <p>
            {s.graded_games} of {s.completed_games} played games carry a model prediction that was logged
            before tip-off. The other {s.played_without_logged_prediction} show their final score only — no
            prediction was recorded for them, so they are not counted as misses and the accuracy figure
            above does not cover them.
          </p>
        ) : (
          <p>The matchups dataset is not available yet.</p>
        )}
        <p>
          Games without a logged prediction display a rating-differential estimate instead, labelled as such
          on each card. It is a season-long net-rating difference plus a flat home-court constant, not the
          per-game model, and it is never graded.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
