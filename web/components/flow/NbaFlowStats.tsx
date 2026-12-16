'use client';

/**
 * Progressing NBA stat lines for the game-flow replay (NBA_analytics#371): player
 * counting stats rebuilt from plays[0..index] (lib/flow/nbaReplay.ts) with team totals.
 */
import React, { useMemo } from 'react';
import type { FlowArchive } from '@/lib/flow/nbaFlow';
import { nbaStatLinesAt } from '@/lib/flow/nbaReplay';
import { teamTotals } from '@/lib/live/boxStats';
import { PlayerName } from '@/components/playerDetail/PlayerName';

const COLS = [
  ['PTS', 'pts'],
  ['REB', 'reb'],
  ['AST', 'ast'],
  ['STL', 'stl'],
  ['BLK', 'blk'],
  ['TO', 'tov'],
  ['PF', 'pf'],
] as const;

export function NbaFlowStats({ archive, index }: { archive: FlowArchive; index: number }) {
  const teams = useMemo(() => nbaStatLinesAt(archive, index), [archive, index]);
  return (
    <div className="grid gap-3 md:grid-cols-2" data-testid="flow-stats">
      {teams.map((t) => {
        const tot = teamTotals(t);
        return (
          <div key={t.teamId} className="overflow-x-auto">
            <table className="w-full text-xs tabular-nums" data-testid={`flow-stats-${t.abbr}`}>
              <caption className="pb-1 text-left text-xs font-bold uppercase tracking-wider text-slate-300">{t.abbr}</caption>
              <thead>
                <tr className="text-slate-400">
                  <th scope="col" className="pr-2 text-left font-semibold">Player</th>
                  <th scope="col" className="px-1.5 text-right font-semibold">FG</th>
                  <th scope="col" className="px-1.5 text-right font-semibold">3PT</th>
                  <th scope="col" className="px-1.5 text-right font-semibold">FT</th>
                  {COLS.map(([label]) => (
                    <th key={label} scope="col" className="px-1.5 text-right font-semibold">{label}</th>
                  ))}
                </tr>
              </thead>
              <tbody className="text-slate-200">
                {t.players.map((p) => (
                  <tr key={p.id}>
                    <th scope="row" className="pr-2 text-left font-medium whitespace-nowrap"><PlayerName id={p.id} name={p.name} /></th>
                    <td className="px-1.5 text-right">{`${p.fgm}-${p.fga}`}</td>
                    <td className="px-1.5 text-right">{`${p.tpm}-${p.tpa}`}</td>
                    <td className="px-1.5 text-right">{`${p.ftm}-${p.fta}`}</td>
                    {COLS.map(([label, k]) => (
                      <td key={label} className="px-1.5 text-right">{p[k]}</td>
                    ))}
                  </tr>
                ))}
                <tr className="border-t border-slate-700 font-semibold">
                  <th scope="row" className="pr-2 text-left">Team</th>
                  <td className="px-1.5 text-right">{`${tot.fgm}-${tot.fga}`}</td>
                  <td className="px-1.5 text-right">{`${tot.tpm}-${tot.tpa}`}</td>
                  <td className="px-1.5 text-right">{`${tot.ftm}-${tot.fta}`}</td>
                  {COLS.map(([label, k]) => (
                    <td key={label} className="px-1.5 text-right">{tot[k]}</td>
                  ))}
                </tr>
              </tbody>
            </table>
          </div>
        );
      })}
    </div>
  );
}
