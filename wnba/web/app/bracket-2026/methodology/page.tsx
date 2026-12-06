import React from 'react';
import { Metadata } from 'next';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: '2026 Bracket Methodology',
  description: 'How each round of the 2026 WNBA playoff bracket was predicted: archived forecasts and after-the-fact reconstructions.',
};

export default function Bracket2026MethodologyPage() {
  return (
    <MethodologyPage title="2026 Bracket: methodology" backHref="/bracket-2026/" backLabel="Back to 2026 Bracket">
      <MethodologySection id="rounds" title="How each round was predicted">
        <p>
          Every 2026 postseason series, with the model&apos;s prediction beside the outcome, newest round first. The
          rounds are predicted on different bases and each card states its own: the Finals bracket row has no
          recorded forecast, and the Finals material below it is a walk-forward reconstruction; the Semifinals show
          the forecast as it stood on the day it was made and are not recomputed; Round 1 is reconstructed after the
          fact, because no Round 1 forecast was ever recorded.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
