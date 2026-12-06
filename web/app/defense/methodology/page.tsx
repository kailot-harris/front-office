import React from 'react';
import { Metadata } from 'next';
import { DRAPM_POOLED_SEASON_LABEL } from '@/lib/defenseTypes';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Defense Methodology',
  description:
    'How the WNBA Defense page measures switch range, rim protection and defensive RAPM, and what the "est." marker means.',
};

export default function DefenseMethodologyPage() {
  return (
    <MethodologyPage title="Defense: methodology" backHref="/defense/" backLabel="Back to Defense">
      <MethodologySection id="scope" title="What the page measures">
        <p>
          Quantifying 1-through-5 switch entropy across all 15 WNBA rosters, rim contest field goal suppression, rim
          deterrence, and ridge-fitted defensive RAPM.
        </p>
      </MethodologySection>

      <MethodologySection id="drapm" title="Defensive RAPM and the “est.” marker">
        <p>
          Defensive RAPM comes from the ridge fit over {DRAPM_POOLED_SEASON_LABEL} seasons — a multi-season
          career-to-date rating, not a 2026-only one — where 0 is league average and higher is better defence. The{' '}
          <span className="text-amber-400 font-semibold">amber &ldquo;est.&rdquo;</span> players had no matching RAPM
          row, so they show a heuristic estimate from rebounds and assists instead; that estimate is not RAPM and is
          not comparable to the fitted values.
        </p>
      </MethodologySection>

      <MethodologySection id="scatter" title="Versatility vs. rim deterrence chart">
        <p>
          X: Shannon Entropy H<sub>vers</sub> (Switch Range) ⟵ Single Positional Anchor
          <br />
          Y: Rim DFG% Delta (Top = Elite Rim Fortress &amp; Suppression)
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
