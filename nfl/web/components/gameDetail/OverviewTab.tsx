'use client';

/** Overview & Efficiency tab: category leaders and the efficiency factors table. */
import React from 'react';
import type { NflEfficiencyFactorItem, NflGameDetailPayload } from '@/lib/gameDetailTypes';
import type { MatchupGame } from '@/lib/types';
import { FactorRow } from './rows';
import { PlayerName } from '@/components/playerDetail/PlayerName';

export interface OverviewTabProps {
  matchup: MatchupGame;
  leaders: NflGameDetailPayload['leaders'];
  efficiencyFactors: NflEfficiencyFactorItem[] | null;
}

export const OverviewTab: React.FC<OverviewTabProps> = ({ matchup, leaders, efficiencyFactors }) => {
  return (
    <div role="tabpanel" id="panel-overview" aria-labelledby="tab-overview" className="space-y-6">
      {/* Category Leaders */}
      {leaders && leaders.length > 0 && (
        <div className="space-y-3">
          <h3 className="text-xs font-mono font-bold uppercase tracking-wider text-slate-400">
            Category Leaders
          </h3>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
            {leaders.map((ldr, idx) => (
              <div
                key={`${ldr.teamAbbr}-${ldr.category}-${idx}`}
                className="bg-slate-950/60 border border-slate-800 rounded-xl p-3 space-y-1.5"
              >
                <div className="flex items-center justify-between text-[11px] font-mono text-slate-400">
                  <span className="uppercase font-semibold text-emerald-400">
                    {ldr.category}
                  </span>
                  <span className="px-1.5 py-0.5 rounded bg-slate-800 border border-slate-700/60 text-slate-300">
                    {ldr.teamAbbr}
                  </span>
                </div>
                <div className="font-bold text-white text-sm truncate"><PlayerName id={ldr.playerId} name={ldr.playerName} /></div>
                <div className="text-xs font-mono text-slate-300 truncate">{ldr.stat_line}</div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Efficiency Factors Table */}
      <div className="space-y-3">
        <div className="flex items-center justify-between">
          <h3 className="text-xs font-mono font-bold uppercase tracking-wider text-slate-400">
            Efficiency Factors
          </h3>
          <span className="text-[11px] font-mono text-slate-500">nflreadr play-by-play metrics</span>
        </div>

        {efficiencyFactors && efficiencyFactors.length > 0 ? (
          <div className="border border-slate-800 rounded-xl overflow-x-auto bg-slate-950/40">
            <table className="w-full text-left text-xs">
              <thead className="bg-slate-950/80 text-[11px] font-mono text-slate-400 border-b border-slate-800">
                <tr>
                  <th scope="col" className="py-2 px-3">
                    Factor
                  </th>
                  <th scope="col" className="py-2 px-3 text-right">
                    {matchup.away_team}
                  </th>
                  <th scope="col" className="py-2 px-3 text-center">
                    Comparison
                  </th>
                  <th scope="col" className="py-2 px-3 text-left">
                    {matchup.home_team}
                  </th>
                </tr>
              </thead>
              <tbody>
                {efficiencyFactors.map((item) => (
                  <FactorRow
                    key={item.key}
                    item={item}
                    awayAbbr={matchup.away_team}
                    homeAbbr={matchup.home_team}
                  />
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="py-6 px-4 rounded-xl bg-slate-950/40 border border-slate-800 text-center text-xs text-slate-400">
            Efficiency factors will appear once play-by-play calculations complete.
          </div>
        )}
      </div>
    </div>
  );
};
