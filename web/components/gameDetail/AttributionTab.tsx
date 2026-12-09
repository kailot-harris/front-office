'use client';

/** Model Attribution tab: points waterfall, secondary TreeSHAP model and entering baselines (with the divergence note). */
import React from 'react';
import { Info } from 'lucide-react';
import type { NflGameDetailPayload } from '@/lib/gameDetailTypes';
import type { MatchupGame } from '@/lib/types';
import { EnteringBaselinesCard, PointsWaterfallCard, SecondaryShapCard } from './cards';

export interface AttributionTabProps {
  matchup: MatchupGame;
  detail: NflGameDetailPayload | null;
  isCompleted: boolean;
}

export const AttributionTab: React.FC<AttributionTabProps> = ({ matchup, detail, isCompleted }) => {
  return (
    <div
      role="tabpanel"
      id="panel-attribution"
      aria-labelledby="tab-attribution"
      className="space-y-6"
    >
      {detail?.explainability ? (
        <>
          <PointsWaterfallCard
            waterfall={detail.explainability.waterfall}
            homeAbbr={matchup.home_team}
            awayAbbr={matchup.away_team}
            projectionBasis={detail.explainability.projection_basis}
          />
          {detail.explainability.secondary_model && (
            <SecondaryShapCard
              secondaryModel={detail.explainability.secondary_model}
              homeAbbr={matchup.home_team}
              awayAbbr={matchup.away_team}
            />
          )}
          {detail.explainability.entering_baselines &&
            detail.explainability.entering_baselines.length > 0 && (
              <EnteringBaselinesCard
                baselines={detail.explainability.entering_baselines}
                divergenceNote={detail.explainability.divergence_note}
                homeAbbr={matchup.home_team}
                awayAbbr={matchup.away_team}
                isCompleted={isCompleted}
              />
            )}
        </>
      ) : (
        <div className="py-12 px-4 rounded-xl bg-slate-950/40 border border-slate-800 text-center space-y-2">
          <Info className="w-8 h-8 text-slate-400 mx-auto" />
          <p className="text-sm font-semibold text-slate-200">
            No model attribution recorded
          </p>
          <p className="text-xs text-slate-400">
            Attribution decomposition and secondary explanations will be generated once forecast ratings are logged.
          </p>
        </div>
      )}
    </div>
  );
};
