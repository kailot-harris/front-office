import React from 'react';
import { Metadata } from 'next';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Coaches Methodology',
  description: 'What the WNBA Coaches page measures: after-timeout efficiency, challenge overturn rates and win lift.',
};

export default function CoachesMethodologyPage() {
  return (
    <MethodologyPage title="Coaches: methodology" backHref="/coaches/" backLabel="Back to Coaches">
      <MethodologySection id="metrics" title="What the page measures">
        <p>
          Evaluate all 15 WNBA head coaches across After-Timeout (ATO) play-by-play efficiency, coach&apos;s
          challenge overturn rates, and marginal system win lift.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
