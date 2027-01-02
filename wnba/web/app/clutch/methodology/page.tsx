import React from 'react';
import { Metadata } from 'next';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Clutch Methodology',
  description: 'How the WNBA Clutch page defines a clutch situation, where the data comes from, and the minimum sample for a rate.',
};

export default function ClutchMethodologyPage() {
  return (
    <MethodologyPage title="Clutch: methodology" backHref="/clutch/" backLabel="Back to Clutch">
      <MethodologySection id="scope" title="What the page measures">
        <p>
          Real play-by-play scoring volume, efficiency (Clutch FG%), points per attempt, and scoring plays during
          the final 5:00 of tight contests (&le; 5 pt margin). Low-sample players (&lt; 5 FGA) emit typed NA to
          maintain statistical integrity.
        </p>
      </MethodologySection>

      <MethodologySection id="definition" title="Real play-by-play tracking">
        <p>
          Clutch situations defined as 4th quarter or overtime, &le; 5:00 remaining, score margin &le; 5 points.
          Sourced from <code>cache/player_pbp_features.rds</code>. Players with &lt; 5 clutch FGA emit typed NA to
          prevent small-sample distortion.
        </p>
      </MethodologySection>

      <MethodologySection id="reliability" title="How repeatable the figures are">
        <p>
          We split each player&rsquo;s games in half and compared the two halves (2019 and 2021&ndash;2025). Agreement
          of 0.7 or more earns a percentile and ranking; 0.5 to 0.7 is an early read; below 0.5 gets neither.
        </p>
        <p>
          <strong>Clutch points</strong> per game is an early read from 14 games played: agreement is 0.52 there
          and never reaches 0.7. <strong>Clutch FG%</strong> and <strong>points per attempt</strong> stay below 0.5 at
          every sample size we could test, so we cannot tell a high or low figure here apart from chance swings. No
          figure on this page carries a percentile.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
