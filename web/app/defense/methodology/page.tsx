import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { AdjustedDefenceStudySection } from '@/components/AdjustedDefenceStudySection';

export const metadata = {
  title: 'Defense Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA defense page measures switching range, screen navigation and rim protection.',
};

export default function DefenseMethodologyPage() {
  return (
    <MethodologyPage title="Defense: methodology" backHref="/defense/" backLabel="Back to Defense">
      <MethodologySection id="overview" title="What the page measures">
        <p>
          Quantifying defensive assignment difficulty, 1-through-5 switch entropy, point-of-attack screen
          navigation, and expected field goal suppression at the rim.
        </p>
      </MethodologySection>
      <MethodologySection id="metric-cards" title="Metric cards">
        <p>
          <span className="text-slate-200 font-semibold">Rim Deterrence Index:</span> Measures how drastically
          opponents abandon paint attacks when this defender is active on court vs on bench.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Screen Navigation:</span> Rates avoidance of
          screen-contact stalls, direct drive recovery, and blow-by prevention on initial ball containment.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">
            Shannon Entropy (H<sub>v</sub>):
          </span>{' '}
          A score of 100 indicates perfect 20% parity defending all 5 positions without team defensive
          rotation compromises.
        </p>
      </MethodologySection>
      <MethodologySection id="scatter" title="Versatility scatter axes">
        <p>
          X: Shannon Entropy H<sub>vers</sub> (Switch Range) ⟵ Single Positional Anchor. Y: Rim DFG% Delta
          (Top = Elite Rim Fortress &amp; Suppression).
        </p>
      </MethodologySection>
      <MethodologySection id="adjusted-defence-study" title="Adjusted deterrence and contest: study result">
        <AdjustedDefenceStudySection />
      </MethodologySection>
    </MethodologyPage>
  );
}
