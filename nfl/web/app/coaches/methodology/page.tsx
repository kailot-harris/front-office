import React from 'react';
import { getCoachingProfiles } from '@/lib/data';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Coaches Methodology | NFL Front Office',
  description: 'Which head coach decision tendencies the NFL Coaches page measures, and where the data comes from.',
};

export default function CoachesMethodologyPage() {
  const data = getCoachingProfiles();

  return (
    <MethodologyPage title="Coaches: methodology" backHref="/coaches/" backLabel="Back to Coaches"
      generatedAt={generatedAtOf(data)}
      source={DATA_SOURCES.nflverseFtn}
    >
      <MethodologySection id="metrics" title="What is measured">
        <p>
          Measured {data.season} decision tendencies for each team&rsquo;s current head coach: 4th-down go rate, Pass
          Rate Over Expected (<GlossaryTerm term="PROE" className="text-slate-300" />), play-action rate, pace,
          challenges and timeouts. Every figure is computed from nflverse data on each daily build.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
