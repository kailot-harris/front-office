import React from 'react';
import { Metadata } from 'next';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Offseason Monitor Methodology',
  description: 'How the WNBA Offseason Monitor tracks roster moves, reported rumors and cap pressure.',
};

export default function OffseasonMethodologyPage() {
  return (
    <MethodologyPage title="Offseason Monitor: methodology" backHref="/offseason/" backLabel="Back to Offseason Monitor">
      <MethodologySection id="engine" title="What the monitor tracks">
        <p>
          Deterministic state-diff intelligence engine tracking official roster mutations, reported beat linkage, CBA
          hard cap pressure, and baseline Bayesian priors.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
