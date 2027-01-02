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
          career-to-date rating, not a 2026-only one — where 0 is league average and higher is better defense. The{' '}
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

      <MethodologySection id="reliability" title="How repeatable the figures are">
        <p>
          We split each player&rsquo;s games in half and compared the two halves, pooling 2019 and 2021&ndash;2025.
          Agreement of 0.7 or more earns a percentile and ranking; 0.5 to 0.7 is an early read; below 0.5 gets neither.
        </p>
        <p>
          <strong>Rim DFG% delta</strong> reached 0.5 only at 1,000 rim shots while the player is on the floor
          (agreement 0.51), and it falls below 0.5 in most of our checks. The <strong>versatility</strong> score
          reached 0.54 at 1,000 opponent shots with shooters matched to positions by name, then fell back below 0.5
          at larger samples. On January 1, 2027 we decided neither is steady enough to show as an early read.{' '}
          <strong>Rim deterrence</strong> and <strong>defensive RAPM</strong> stay below 0.5 at every sample size we
          could test. No figure on this page carries a percentile.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
