import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { ClutchMethodology } from '@/components/ClutchMethodology';
import { ClutchProfile, CLUTCH_MIN_FGA } from '@/lib/clutchTypes';
import { MethodologySection } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { PageStandardScoresSection, readStandardScoresBlock } from '@/components/PageStandardScoresSection';
import { ClutchReliabilitySection, readClutchReliability } from '@/components/ClutchReliabilitySection';
import { CLUTCH_SCORE_STATS } from '@/lib/standardScoreDisplay';
import { SeasonWindow, splitSeasonPayload } from '@/lib/seasonWindow';

interface ClutchPayloadMeta {
  seasonWindow: SeasonWindow | null;
  minDefGames: number | null;
  medianTeamGames: number | null;
  qualifiedCount: number | null;
  playerCount: number | null;
}

async function getClutchMeta(): Promise<ClutchPayloadMeta> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'clutch_leverage_metrics.json');
    const raw = JSON.parse(await fs.readFile(filePath, 'utf8'));
    const { seasonWindow, profiles } = splitSeasonPayload<ClutchProfile>(raw);
    return {
      seasonWindow,
      qualifiedCount: profiles.filter((p) => p.qualified === true && p.clutchFga >= CLUTCH_MIN_FGA).length,
      playerCount: profiles.length,
      minDefGames: typeof raw.minDefGames === 'number' ? raw.minDefGames : null,
      medianTeamGames: typeof raw.medianTeamGames === 'number' ? raw.medianTeamGames : null,
    };
  } catch {
    return { seasonWindow: null, minDefGames: null, medianTeamGames: null, qualifiedCount: null, playerCount: null };
  }
}

export const metadata = {
  title: 'Clutch Methodology | NBA Quantitative Analytics',
  description:
    'How the clutch window, USCI, three-lens c-dWPA, and Empirical Bayes confidence intervals are calculated.',
};

export default async function ClutchMethodologyPage() {
  const { seasonWindow, minDefGames, medianTeamGames, qualifiedCount, playerCount } = await getClutchMeta();
  const standardScores = await readStandardScoresBlock('clutch_leverage_metrics.json');
  const reliability = await readClutchReliability();

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <ClutchMethodology
        seasonWindow={seasonWindow}
        minDefGames={minDefGames}
        medianTeamGames={medianTeamGames}
      />

      {/* Text moved here from the Clutch page in the 2026-12 copy audit. */}
      <div className="mt-10 space-y-8">
        <MethodologySection id="clutch-page-notes" title="Notes from the Clutch page">
          <p>
            Filtering non-competitive garbage time to evaluate unassisted isolation scoring (USCI), pressure True Shooting % deltas,
            turnover fragility under late-game blitzes, and clutch defensive stops (c-dWPA).
          </p>
          <p>
            Only possessions in the final 5 minutes of the 4th quarter (or overtime) with the score
            within 5 points count as clutch. <GlossaryTerm term="USCI" /> credits a player for shots
            they created themselves rather than ones a teammate set up, <GlossaryTerm term="c-dWPA" />{' '}
            does the same on the defensive end, and clutch <GlossaryTerm term="TS%" /> shows whether scoring
            efficiency holds up or falls off once the game tightens.
          </p>
          <p>
            Season:{' '}
            {seasonWindow
              ? `Observed ${seasonWindow.season} play-by-play through ${seasonWindow.throughDate}.`
              : 'Season window unavailable.'}{' '}
            Clutch means the 4th quarter or overtime, 5:00 or less on the
            clock, with the score within 5 points.
          </p>
          <p>
            Sample minimum: a player needs at least {CLUTCH_MIN_FGA} clutch field-goal attempts to get clutch
            rates, a rank and an archetype.
            {qualifiedCount != null && playerCount != null && ` ${qualifiedCount} of ${playerCount} players qualify.`}{' '}
            Players under the minimum are listed only in the &quot;All players&quot; view, unranked, with their
            attempt count.
          </p>
          <p>
            USCI is not a 0-100 scale: it is the unassisted share of clutch makes times clutch points per shot attempt, times 100, capped at 0-150.
          </p>
        </MethodologySection>
        <MethodologySection id="metric-cards" title="Metric cards">
          <p>
            <span className="text-slate-200 font-semibold">Unassisted FGM%:</span> Percentage of clutch baskets scored without a teammate assist, measuring pure late-game isolation engine capacity.
          </p>
          <p>
            <span className="text-slate-200 font-semibold">Turnover Fragility:</span> Shift in turnover rate in 4th-quarter clutch moments. Negative values indicate elite, ice-cold ball security.
          </p>
          <p>
            <span className="text-slate-200 font-semibold">Clutch dWPA:</span> Hybrid Empirical Bayes defensive &Delta;WP per clutch game (50% credited steals/blocks/DREBs/fouls + 50% 5-man on-court stops) with a 90%, 95% or 99% CI (selectable on the Clutch page).
          </p>
        </MethodologySection>
        <ClutchReliabilitySection
          study={reliability}
          group="Clutch"
          block={standardScores}
          note={
            <p>
              c-dWPA is measured here on the corrected figure. An earlier version of the published figure left out the sign of
              the score margin for the moment before each play, which made it wrong when the home team trailed.
            </p>
          }
        />
        <PageStandardScoresSection stats={CLUTCH_SCORE_STATS} block={standardScores} study={reliability} pageName="Clutch" />
      </div>
    </div>
  );
}
