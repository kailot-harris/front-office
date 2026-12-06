import React from 'react';
import { Metadata } from 'next';
import { getMatchupsIndex } from '@/lib/data';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';

export const metadata: Metadata = {
  title: 'Matchups Methodology',
  description: 'How MLB matchups are grouped into weeks and how each pre-game win probability is graded.',
};

export default function MatchupsMethodologyPage() {
  const dataset = getMatchupsIndex();

  return (
    <MethodologyPage title="Matchups: methodology" backHref="/matchups/" backLabel="Back to Matchups">
      <MethodologySection id="grading" title="Weekly slates and grading">
        <p>
          Every {dataset.season} game grouped into Monday-anchored weekly slates. Completed games are graded against
          the <GlossaryTerm term="Elo" /> engine&apos;s walk-forward pre-game win probability — the number the model
          produced before the game, never a hindsight recomputation. Games without a result carry a forward
          projection from current team <GlossaryTerm term="Elo" />.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
