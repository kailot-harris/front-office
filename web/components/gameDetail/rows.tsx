'use client';

/** Table and card rows used by the Overview and Team comparison tabs of the NFL game detail. */
import React from 'react';
import type { NflEfficiencyFactorItem, NflTeamComparisonItem } from '@/lib/gameDetailTypes';
import { formatFactorValue, getFactorAdvantage, isFiniteNum } from './utils';

export interface FactorRowProps {
  item: NflEfficiencyFactorItem;
  awayAbbr: string;
  homeAbbr: string;
}

export const FactorRow: React.FC<FactorRowProps> = ({ item, awayAbbr, homeAbbr }) => {
  const advantage = getFactorAdvantage(item);
  const awayVal = isFiniteNum(item.away_value) ? Math.max(0, item.away_value) : 0;
  const homeVal = isFiniteNum(item.home_value) ? Math.max(0, item.home_value) : 0;
  const maxVal = Math.max(awayVal, homeVal);
  const scaleMax = maxVal > 0 ? maxVal * 1.15 : 1;
  const awayBarPct = isFiniteNum(item.away_value) ? Math.min(100, (awayVal / scaleMax) * 100) : 0;
  const homeBarPct = isFiniteNum(item.home_value) ? Math.min(100, (homeVal / scaleMax) * 100) : 0;

  return (
    <tr className="border-t border-slate-800/80 align-middle hover:bg-slate-800/20">
      <th scope="row" className="py-2.5 px-3 text-left font-normal">
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs font-semibold text-white">{item.label}</span>
          <span className="text-[10px] font-mono text-slate-400 px-1.5 py-0.5 rounded bg-slate-800/80 border border-slate-700/60 uppercase">
            {item.unit}
          </span>
        </div>
        {item.description && (
          <p className="text-[11px] text-slate-400 mt-0.5 leading-snug">{item.description}</p>
        )}
      </th>
      <td
        className={`py-2.5 px-3 text-right font-mono text-xs tabular-nums whitespace-nowrap ${
          advantage === 'away' ? 'text-emerald-400 font-bold' : 'text-slate-300'
        }`}
      >
        {formatFactorValue(item.away_value, item.unit)}
      </td>
      <td className="py-2.5 px-3 min-w-[130px] sm:min-w-[180px]" aria-hidden="true">
        <div className="flex items-center gap-1 h-3 mt-0.5">
          <div className="w-1/2 h-2 bg-slate-800 rounded-l-full overflow-hidden flex justify-end border border-slate-700/50 border-r-0">
            <div
              className={`h-full rounded-l-full transition-all ${
                advantage === 'away' ? 'bg-emerald-400' : 'bg-slate-600'
              }`}
              style={{ width: `${awayBarPct}%` }}
            />
          </div>
          <div className="w-px h-3.5 bg-slate-600 flex-shrink-0" />
          <div className="w-1/2 h-2 bg-slate-800 rounded-r-full overflow-hidden flex justify-start border border-slate-700/50 border-l-0">
            <div
              className={`h-full rounded-r-full transition-all ${
                advantage === 'home' ? 'bg-emerald-400' : 'bg-slate-600'
              }`}
              style={{ width: `${homeBarPct}%` }}
            />
          </div>
        </div>
        <div className="flex justify-between text-[10px] font-mono text-slate-500 mt-0.5">
          <span>{awayAbbr}</span>
          <span>{homeAbbr}</span>
        </div>
      </td>
      <td
        className={`py-2.5 px-3 text-left font-mono text-xs tabular-nums whitespace-nowrap ${
          advantage === 'home' ? 'text-emerald-400 font-bold' : 'text-slate-300'
        }`}
      >
        {formatFactorValue(item.home_value, item.unit)}
      </td>
    </tr>
  );
};

export interface TeamComparisonRowProps {
  item: NflTeamComparisonItem;
  awayAbbr: string;
  homeAbbr: string;
}

export const TeamComparisonRow: React.FC<TeamComparisonRowProps> = ({ item, awayAbbr, homeAbbr }) => {
  const awayNum = isFiniteNum(item.away_value) ? item.away_value : null;
  const homeNum = isFiniteNum(item.home_value) ? item.home_value : null;
  const isNumeric = awayNum !== null && homeNum !== null;
  const awayAdvantage = isNumeric && awayNum! > homeNum!;
  const homeAdvantage = isNumeric && homeNum! > awayNum!;

  const sumVal = isNumeric ? Math.max(1, Math.abs(awayNum!) + Math.abs(homeNum!)) : 1;
  const awayWidthPct = isNumeric ? Math.min(100, Math.max(5, (Math.abs(awayNum!) / sumVal) * 100)) : 50;
  const homeWidthPct = isNumeric ? Math.min(100, Math.max(5, (Math.abs(homeNum!) / sumVal) * 100)) : 50;

  return (
    <div className="bg-slate-950/40 border border-slate-800 rounded-xl p-3.5 space-y-2.5">
      <div className="flex items-center justify-between">
        <span className="text-xs font-semibold text-slate-200">{item.label}</span>
      </div>
      <div className="flex items-baseline justify-between font-mono tabular-nums">
        <div className="flex items-baseline gap-1.5">
          <span className="text-[11px] text-slate-500">{awayAbbr}</span>
          <span className={`text-sm font-bold ${awayAdvantage ? 'text-emerald-400' : 'text-white'}`}>
            {item.away_value != null ? String(item.away_value) : '—'}
          </span>
        </div>
        <div className="flex items-baseline gap-1.5">
          <span className={`text-sm font-bold ${homeAdvantage ? 'text-emerald-400' : 'text-white'}`}>
            {item.home_value != null ? String(item.home_value) : '—'}
          </span>
          <span className="text-[11px] text-slate-500">{homeAbbr}</span>
        </div>
      </div>
      {isNumeric && (
        <div className="w-full h-1.5 rounded-full bg-slate-800 overflow-hidden flex" aria-hidden="true">
          <div
            className={`h-full ${awayAdvantage ? 'bg-emerald-400' : 'bg-slate-600'}`}
            style={{ width: `${awayWidthPct}%` }}
          />
          <div
            className={`h-full ${homeAdvantage ? 'bg-emerald-400' : 'bg-slate-700'}`}
            style={{ width: `${homeWidthPct}%` }}
          />
        </div>
      )}
    </div>
  );
};
