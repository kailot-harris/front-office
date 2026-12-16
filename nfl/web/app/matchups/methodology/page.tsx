import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/Glossary';
import { getLiveWpModel } from '@/lib/data';

export const metadata = {
  title: 'Matchups Methodology',
  description:
    'How the NFL Matchups page is built: the projection models behind each game and how live win probability works.',
};

export default function MatchupsMethodologyPage() {
  // The situation-aware live model is used only when live_wp_model.json is present and shipped.
  const situationAware = getLiveWpModel() !== null;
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
        {situationAware ? (
          <p>
            Live win probability starts from the model&apos;s pre-game projection (which already accounts for a backup
            quarterback starting) and updates with the score, the time left, down, distance, field position,
            possession and timeouts. When the feed has no down and distance (between plays or at a break), it uses the
            score and the time left only. It does not account for injuries during the game.
          </p>
        ) : (
          <p>
            Live win probability starts from the model&apos;s pre-game projection (which already accounts for a backup
            quarterback starting) and updates with the score and the time left. It does not yet use down, distance,
            field position or who has the ball, and it does not account for injuries during the game.
          </p>
        )}
        <p>
          If an input the model needs is missing from the live feed, the card shows no number rather than a guess.
          The small line beside the number is what your browser recorded at each scoreboard update over the last
          10 minutes, from this same model. It is kept only for this browser tab, so it starts again in a new tab and
          shows &ldquo;collecting&hellip;&rdquo; until it has three updates.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
