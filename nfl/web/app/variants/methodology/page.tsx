import React from 'react';
import { getVariantComparison } from '@/lib/data';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Model Variants Methodology | NFL Front Office',
  description:
    'The two models in the NFL forecast blend, and how each candidate model is graded against the production forecast on the same games.',
};

export default function VariantsMethodologyPage() {
  const comparison = getVariantComparison();
  const populations = comparison?.populations ?? [];

  return (
    <MethodologyPage title="Model Variants: methodology" backHref="/variants/" backLabel="Back to Model Variants"
      generatedAt={generatedAtOf(comparison)}
      source={DATA_SOURCES.nflverse}
    >
      <MethodologySection id="models" title="The models">
        <p>
          The NFL Analytics platform merges two distinct, purely endogenous modeling philosophies into a single,
          robust meta-predictor to maximize out-of-sample log-likelihood and minimize{' '}
          <GlossaryTerm term="Brier Score" className="text-slate-300" /> error. Every published prediction is built
          only from on-field game results.
        </p>
      </MethodologySection>

      <MethodologySection id="grading" title="How variants are graded">
        <p>
          Each variant is graded on the <GlossaryTerm term="same games" /> as the{' '}
          <GlossaryTerm term="production" /> forecast. Home team is the forecast winner when its probability is 50%
          or more.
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
