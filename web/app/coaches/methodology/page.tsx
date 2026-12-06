import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata = {
  title: 'Coaches Methodology | NBA Analytics',
  description: 'How the NBA coaches page compares win projections and counts after-timeout plays and challenges.',
};

export default function CoachesMethodologyPage() {
  return (
    <MethodologyPage title="Coaches: methodology" backHref="/coaches/" backLabel="Back to Coaches">
      <MethodologySection id="overview" title="What the page compares">
        <p>
          Comparing ensemble and roster-talent win projections alongside independent tactical indicators. The gap
          between the two projections is a model residual, not a measured coaching effect.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
