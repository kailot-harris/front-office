import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/Glossary';

export const metadata = {
  title: 'Matchups Methodology | NFL Front Office',
  description:
    'How the NFL Matchups page is built: the projection models behind each game and how live win probability works.',
};

export default function MatchupsMethodologyPage() {
  return (
    <MethodologyPage title="Matchups: methodology" backHref="/matchups/" backLabel="Back to Matchups">
      <MethodologySection id="models" title="Projection models">
        <p>
          Model-projected victory margins and win probabilities powered by Ridge regression,{' '}
          <GlossaryTerm term="Elo" className="text-slate-300" /> ratings, and situational fatigue adjustments (rest
          days, short weeks, and travel mileage).
        </p>
      </MethodologySection>

      <MethodologySection id="live" title="Live win probability">
        <p>
          With the situation-aware model shipped: live win probability starts from the model&apos;s pre-game
          projection (which already accounts for a backup quarterback starting) and updates with the score, the time
          left, down, distance, field position, possession and timeouts. When the feed has no down and distance
          (between plays or at a break), it uses the score and the time left only. It does not account for injuries
          during the game.
        </p>
        <p>
          Without it: live win probability starts from the model&apos;s pre-game projection (which already accounts
          for a backup quarterback starting) and updates with the score and the time left. It does not yet use down,
          distance, field position or who has the ball, and it does not account for injuries during the game.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
