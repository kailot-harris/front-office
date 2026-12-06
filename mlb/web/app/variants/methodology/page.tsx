import React from 'react';
import { Metadata } from 'next';
import { getVariantComparison } from '@/lib/data';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Model Variants Methodology',
  description:
    'The four models in the MLB forecast blend, and how each one is graded against the production forecast on the same games.',
};

export default function VariantsMethodologyPage() {
  const comparison = getVariantComparison();
  const populations = comparison?.populations ?? [];

  return (
    <MethodologyPage title="Model Variants: methodology" backHref="/variants/" backLabel="Back to Model Variants">
      <MethodologySection id="models" title="The models">
        <p>
          Compare 162-game Monte Carlo projections across 4-Factor Starting-Pitcher <GlossaryTerm term="Elo" />,
          Hierarchical <GlossaryTerm term="Empirical Bayes" /> Talent, <GlossaryTerm term="Pythagenpat" />{' '}
          Run-Expectation, and <GlossaryTerm term="Marcel Projection">Marcel</GlossaryTerm>/Bullpen Fatigue.
        </p>
      </MethodologySection>

      <MethodologySection id="grading" title="How variants are graded">
        <p>
          Each variant is graded on the <GlossaryTerm term="same games">same games</GlossaryTerm> as the{' '}
          <GlossaryTerm term="production">production</GlossaryTerm> forecast. Home team is the forecast winner when
          its probability is 50% or more.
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
