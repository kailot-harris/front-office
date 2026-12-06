import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata = {
  title: 'Diagnostics Methodology | NFL Front Office',
  description: 'How the NFL Diagnostics page counts evaluation checkpoints across the weekly game slates.',
};

export default function DiagnosticsMethodologyPage() {
  return (
    <MethodologyPage title="Diagnostics: methodology" backHref="/diagnostics/" backLabel="Back to Diagnostics">
      <MethodologySection id="cadence" title="Evaluation cycle cadence">
        <p>
          Checkpoints trigger sequentially as game slates conclude. Multi-game jumps (+13 to +14 games) capture the
          bulk Sunday afternoon windows, while single-game increments (+1) record standalone primetime games (Thursday
          Night Football, Sunday Night Football, and Monday Night Football).
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
