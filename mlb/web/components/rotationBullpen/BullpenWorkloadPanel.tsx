'use client';

/**
 * Season-end bullpen workload by club (moved here from the Postseason page, front-office#290).
 * Reads bullpen_status from projections_postseason_ops.json (mlb_bullpen_fatigue.R).
 */
import React, { useMemo, useState } from 'react';
import { Download, Flame } from 'lucide-react';
import type { BullpenStatusRow } from '@/lib/types';
import { TeamLogo } from '@/components/TeamLogo';
import { exportToCsv } from '@/lib/exportToCsv';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, MlbFollowedStyles, followedRow, useMlbFollowed } from '@/components/myTeams/MlbMyTeams';

export const BullpenWorkloadPanel: React.FC<{ rows: BullpenStatusRow[] }> = ({ rows }) => {
  const { isFollowed } = useMlbFollowed();
  const [bullpenLeague, setBullpenLeague] = useState<'All' | 'AL' | 'NL'>('All');
  const filteredBullpen = useMemo(
    () => rows.filter((b) => (bullpenLeague === 'All' ? true : b.league === bullpenLeague)),
    [rows, bullpenLeague]
  );

  const handleExportBullpen = () => {
    exportToCsv(
      filteredBullpen as unknown as Record<string, unknown>[],
      [
        { key: 'full_name', label: 'Club' },
        { key: 'division', label: 'Division' },
        { key: 'proj_wins', label: 'Proj Wins' },
        { key: 'active_relievers', label: 'High-Lev Arms' },
        { key: 'relievers_fatigued', label: 'Fatigued Relievers' },
        { key: 'b2b_relievers_count', label: 'Back-to-Back Arms' },
        { key: 'avg_bullpen_fatigue', label: 'Avg Fatigue Index' },
        { key: 'bullpen_vulnerability', label: 'Vulnerability Score' },
        { key: 'vulnerability_grade', label: 'Workload Status' },
      ],
      'bullpen-workload-fatigue'
    );
  };

  return (
    <>
      <MlbFollowedStyles />
      <div className="space-y-4">
        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 flex flex-wrap items-center justify-between gap-4">
          <div>
            <h3 className="text-base font-bold text-white flex items-center gap-2">
              <Flame className="w-5 h-5 text-amber-400" />
              <span>30-Club Relief Pitcher Workload & Bullpen Vulnerability</span>
            </h3>
            <p className="text-xs text-slate-400 mt-0.5">
              Tracks cumulative 3-day pitch counts, back-to-back appearances, and high-leverage reliever exhaustion penalties.
            </p>
          </div>

          <button
            type="button"
            onClick={handleExportBullpen}
            title="Export CSV"
            aria-label="Export table as CSV"
            data-export-exclude
            className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
          <div className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
            {(['All', 'AL', 'NL'] as const).map((lg) => (
              <button
                key={lg}
                onClick={() => setBullpenLeague(lg)}
                className={`px-3 py-1 text-xs font-semibold rounded-md transition-all ${
                  bullpenLeague === lg
                    ? 'bg-accent-600 text-fo-on-accent shadow-sm'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                {lg === 'All' ? 'All 30 Bullpens' : `${lg} League`}
              </button>
            ))}
          </div>
        </div>

        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-xl">
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse">
              <thead>
                <tr className="border-b border-slate-800 bg-surface/90 text-[11px] font-bold uppercase tracking-wider text-slate-400">
                  <th className="py-3.5 px-4">Club</th>
                  <th className="py-3.5 px-3">Division</th>
                  <th className="py-3.5 px-3 text-right">High-Lev Arms</th>
                  <th className="py-3.5 px-3 text-right">Back-to-Back (B2B)</th>
                  <th className="py-3.5 px-3 text-right">Avg Fatigue Index</th>
                  <th className="py-3.5 px-3 text-right">Vulnerability Score</th>
                  <th className="py-3.5 px-4 text-right">Workload Status</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60 text-sm">
                {filteredBullpen.map((bp) => (
                  <tr key={bp.team} {...followedRow(isFollowed(bp.team), 'hover:bg-slate-800/40 transition-colors')}>
                    <td className="py-3 px-4">
                      <div className="flex items-center gap-2.5">
                        <TeamLogo team={bp.team} size="sm" />
                        <div>
                          <span className="font-bold text-white"><TeamLink team={bp.team}>{bp.full_name}</TeamLink><FollowedTeamMark team={bp.team} /></span>
                          <span className="text-[11px] sm:text-[10px] font-mono text-slate-400 ml-1.5">
                            ({bp.proj_wins.toFixed(1)}W)
                          </span>
                        </div>
                      </div>
                    </td>
                    <td className="py-3 px-3 font-mono text-xs text-slate-400">
                      {bp.division}
                    </td>
                    <td className="py-3 px-3 text-right font-mono text-slate-200">
                      {bp.active_relievers} Tracked ({bp.relievers_fatigued} Fatigued)
                    </td>
                    <td className="py-3 px-3 text-right font-mono text-slate-200">
                      {bp.b2b_relievers_count} Arms
                    </td>
                    <td className="py-3 px-3 text-right font-mono text-amber-300">
                      {bp.avg_bullpen_fatigue.toFixed(1)} / 100
                    </td>
                    <td className="py-3 px-3 text-right font-mono font-bold text-white">
                      {bp.bullpen_vulnerability.toFixed(1)}
                    </td>
                    <td className="py-3 px-4 text-right">
                      <span
                        className={`text-xs font-mono font-bold px-2.5 py-0.5 rounded-full border ${
                          bp.vulnerability_grade === 'High Vulnerability'
                            ? 'bg-rose-500/15 text-rose-300 border-rose-500/30'
                            : bp.vulnerability_grade === 'Elevated Workload'
                            ? 'bg-amber-500/15 text-amber-300 border-amber-500/30'
                            : 'bg-emerald-500/15 text-emerald-300 border-emerald-500/30'
                        }`}
                      >
                        {bp.vulnerability_grade}
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </>
  );
};
