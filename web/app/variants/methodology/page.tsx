import React from 'react';
import { getVariantComparison } from '@/lib/data';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';

export const metadata = {
  title: 'Model Variants Methodology | NBA Quantitative Analytics',
  description:
    'The four models in the NBA forecast blend, and how each one is graded against the production forecast on the same games.',
};

export default function VariantsMethodologyPage() {
  const comparison = getVariantComparison();
  const populations = comparison?.populations ?? [];

  return (
    <MethodologyPage
      title="Model Variants: methodology"
      generatedAt={payloadGeneratedAt(comparison)}
      source={DATA_SOURCES.variants}
      backHref="/variants/" backLabel="Back to Model Variants">
      <MethodologySection id="models" title="The models">
        <p>
          Compare 1,000-season predictions across Production Bottom-Up <GlossaryTerm term="BPM" />,
          Possession-Level <GlossaryTerm term="RAPM" />, Shot Quality & Fatigue, and 16-D <GlossaryTerm term="embeddings" />.
        </p>
      </MethodologySection>

      <MethodologySection id="grading" title="How variants are graded">
        <p>
          Each variant is graded on the <GlossaryTerm term="same games" /> as
          the <GlossaryTerm term="production" /> forecast. Home team is the
          forecast winner when its probability is 50% or more.
        </p>
        {populations
          .filter((pop) => pop.note)
          .map((pop) => (
            <p key={pop.id}>
              <span className="text-slate-200 font-semibold">{pop.label}:</span> {pop.note}
            </p>
          ))}
      </MethodologySection>
    </MethodologyPage>
  );
}
