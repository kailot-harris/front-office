import React from 'react';
import { Metadata } from 'next';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Offseason Monitor Methodology',
  description: 'How the MLB Off-Season Pulse tracks roster moves, reported rumors and payroll commitments.',
};

export default function OffseasonMethodologyPage() {
  return (
    <MethodologyPage title="Off-Season Pulse: methodology" backHref="/offseason/" backLabel="Back to Off-Season Pulse">
      <MethodologySection id="engine" title="What the monitor tracks">
        <p>
          Deterministic weekly state diff tracking 40-man roster transactions, <GlossaryTerm term="CBT" /> payroll
          commitments, reported rumors with 28-day TTL decay, and 2027{' '}
          <GlossaryTerm term="Marcel Projection">Marcel</GlossaryTerm> baseline priors.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
