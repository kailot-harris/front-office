'use client';

/** Team Comparison tab: one card per team statistic. */
import React from 'react';
import type { NflTeamComparisonItem } from '@/lib/gameDetailTypes';
import type { MatchupGame } from '@/lib/types';
import { TeamComparisonRow } from './rows';

export interface ComparisonTabProps {
  matchup: MatchupGame;
  teamStats: NflTeamComparisonItem[] | null;
}

export const ComparisonTab: React.FC<ComparisonTabProps> = ({ matchup, teamStats }) => {
  return (
    <div role="tabpanel" id="panel-comparison" aria-labelledby="tab-comparison" className="space-y-4">
      <div className="flex items-center justify-between">
        <h3 className="text-xs font-mono font-bold uppercase tracking-wider text-slate-400">
          Team Statistics Comparison
        </h3>
        <span className="text-[11px] font-mono text-slate-500">
          {matchup.away_team} vs {matchup.home_team}
        </span>
      </div>

      {teamStats && teamStats.length > 0 ? (
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          {teamStats.map((item) => (
            <TeamComparisonRow
              key={item.stat_key}
              item={item}
              awayAbbr={matchup.away_team}
              homeAbbr={matchup.home_team}
            />
          ))}
        </div>
      ) : (
        <div className="py-8 px-4 rounded-xl bg-slate-950/40 border border-slate-800 text-center text-xs text-slate-400">
          Team statistics are added on a later data refresh.
        </div>
      )}
    </div>
  );
};
