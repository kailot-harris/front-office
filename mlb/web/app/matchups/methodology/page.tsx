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
          a pre-game win probability from the current <GlossaryTerm term="Elo" /> model, replayed over the season:
          the model runs through the games in date order, and each game&apos;s probability uses only games played
          before it. Games without a result carry a forward projection from current team{' '}
          <GlossaryTerm term="Elo" />.
        </p>
      </MethodologySection>
      <MethodologySection id="replay" title="Model update, 16 December 2026">
        <p>
          A replay is the current model run again over games that have already been played. On 16 December 2026 the
          2026 season was replayed with an updated <GlossaryTerm term="Elo" /> model. Home field went from 14.9 to 20
          Elo points and the starting-pitcher weight from 4.7 to 3.5. Each team now starts a season with half of its
          distance from average at the end of the last one, instead of every team restarting at 1500, so the replay
          starts in 2022. A starter&apos;s opening form now comes from his last three seasons.
        </p>
        <p>
          The new settings were chosen using seasons up to 2025. The 2026 results were one of eight test seasons used
          to check them before they shipped.
        </p>
        <p>
          The percentages on past games changed with the update, and 352 games moved between a correct and a wrong
          pick. They are not the numbers this site showed before each game, and the site kept no record of those for
          the 2026 regular season.
        </p>
        <p>
          The forecast ledger keeps an earlier replay unchanged: it was made on 8 December 2026 with the previous
          settings and is labelled as a backtest. Each team page&apos;s &ldquo;Model vs reality&rdquo; section is
          built from it, so a game&apos;s percentage there can differ from the one here. The pipeline is set up to add
          each forecast to the ledger when it is published, before the game, so genuine pre-game forecasts start with
          the next games it publishes.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
