'use client';

/**
 * Game detail header: week, date, kickoff or FINAL, the preliminary box score note,
 * both teams with power ratings, and the score or projected margin. Team names and
 * logos link to the team pages. The panel's own heading (DetailPanel title) names the
 * game, so this header carries no heading of its own.
 */
import React from 'react';
import { Calendar, Clock } from 'lucide-react';
import type { MatchupGame } from '@/lib/types';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';

export interface GameHeaderProps {
  matchup: MatchupGame;
  weekLabel: string;
  isCompleted: boolean;
  isPreliminaryBox: boolean;
  awayPowerRating: number | null;
  homePowerRating: number | null;
  hasProjection: boolean;
  projMargin: number | null;
}

export const GameHeader: React.FC<GameHeaderProps> = ({
  matchup,
  weekLabel,
  isCompleted,
  isPreliminaryBox,
  awayPowerRating,
  homePowerRating,
  hasProjection,
  projMargin,
}) => {
  return (
    <div className="p-3 bg-slate-950/70 border border-slate-800 rounded-xl" data-testid="game-panel-header">
      {/* Subheader info: week, date, kickoff/final */}
      <div className="flex flex-wrap items-center gap-2 text-xs font-mono text-slate-400 mb-3">
        <span className="px-2 py-0.5 rounded bg-slate-800 text-slate-300 font-semibold border border-slate-700/60">
          {weekLabel}
        </span>
        <span className="text-slate-600">•</span>
        <span className="flex items-center gap-1 text-slate-300">
          <Calendar className="w-3.5 h-3.5 text-slate-500" />
          {matchup.weekday ? `${matchup.weekday.slice(0, 3)}, ` : ''}
          {matchup.gameday}
        </span>
        <span className="text-slate-600">•</span>
        {isCompleted ? (
          <span className="px-1.5 py-0.5 rounded bg-slate-800 text-emerald-400 font-bold border border-slate-700 tracking-wide text-[11px]">
            FINAL
          </span>
        ) : (
          <span className="flex items-center gap-1 text-slate-300">
            <Clock className="w-3.5 h-3.5 text-emerald-400" />
            {matchup.gametime ? `${matchup.gametime} ET` : 'TBD'}
          </span>
        )}
        {isPreliminaryBox && (
          <span
            data-testid="preliminary-box-note"
            className="px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30 text-xs font-sans"
          >
            Preliminary box score, finalized after the next data update
          </span>
        )}
      </div>

      {/* Teams Arena Banner */}
      <div className="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-2">
        {/* Away Team */}
        <div className="flex items-center gap-2 min-w-0">
          <TeamLink team={matchup.away_team} className="flex-shrink-0">
            <TeamLogo team={matchup.away_team} size="lg" />
          </TeamLink>
          <div className="min-w-0">
            <span className="text-[10px] font-mono text-slate-400 uppercase tracking-wider block">
              Away
            </span>
            <span className="text-sm font-bold text-white block truncate leading-tight">
              <TeamLink team={matchup.away_team}>{matchup.away_team_name}</TeamLink>
            </span>
            {awayPowerRating != null && (
              <span className="text-[11px] font-mono text-slate-400">
                Pwr:{' '}
                <strong className={awayPowerRating > 0 ? 'text-emerald-400' : 'text-slate-300'}>
                  {awayPowerRating > 0 ? `+${awayPowerRating.toFixed(1)}` : awayPowerRating.toFixed(1)}
                </strong>
              </span>
            )}
          </div>
        </div>

        {/* Center Score / Proj Margin */}
        <div className="flex flex-col items-center justify-center text-center px-1">
          {isCompleted ? (
            <>
              <div className="bg-slate-950 px-3 py-1 rounded-md border border-slate-800 text-sm font-mono font-black text-white shadow-inner whitespace-nowrap">
                <span
                  className={
                    matchup.away_score != null && matchup.home_score != null && matchup.away_score > matchup.home_score
                      ? 'text-emerald-400'
                      : 'text-slate-200'
                  }
                >
                  {matchup.away_score ?? '—'}
                </span>
                <span className="text-slate-600 mx-1.5">-</span>
                <span
                  className={
                    matchup.home_score != null && matchup.away_score != null && matchup.home_score > matchup.away_score
                      ? 'text-emerald-400'
                      : 'text-slate-200'
                  }
                >
                  {matchup.home_score ?? '—'}
                </span>
              </div>
              {hasProjection && projMargin != null && (
                <span className="text-[10px] font-mono text-slate-400 mt-1 whitespace-nowrap">
                  Proj Margin: {projMargin > 0 ? `+${projMargin.toFixed(1)}` : projMargin.toFixed(1)}
                </span>
              )}
            </>
          ) : hasProjection && projMargin != null ? (
            <>
              <span className="text-[10px] font-mono uppercase tracking-wider text-slate-500 font-semibold mb-0.5">
                Proj Margin
              </span>
              <div className="bg-slate-950 px-2.5 py-1 rounded-md border border-slate-800 text-sm font-mono font-black text-emerald-400 shadow-inner whitespace-nowrap">
                {projMargin > 0 ? `+${projMargin.toFixed(1)}` : projMargin.toFixed(1)}
              </div>
            </>
          ) : (
            <div className="flex flex-col items-center">
              <span className="text-[10px] font-mono uppercase tracking-wider text-slate-500 font-semibold mb-0.5">
                Matchup
              </span>
              <span className="text-[10px] font-mono text-slate-500 italic">No forecast recorded</span>
            </div>
          )}
        </div>

        {/* Home Team */}
        <div className="flex items-center justify-end gap-2 min-w-0 text-right">
          <div className="min-w-0">
            <span className="text-[10px] font-mono text-slate-400 uppercase tracking-wider block">
              Home
            </span>
            <span className="text-sm font-bold text-white block truncate leading-tight">
              <TeamLink team={matchup.home_team}>{matchup.home_team_name}</TeamLink>
            </span>
            {homePowerRating != null && (
              <span className="text-[11px] font-mono text-slate-400">
                Pwr:{' '}
                <strong className={homePowerRating > 0 ? 'text-emerald-400' : 'text-slate-300'}>
                  {homePowerRating > 0 ? `+${homePowerRating.toFixed(1)}` : homePowerRating.toFixed(1)}
                </strong>
              </span>
            )}
          </div>
          <TeamLink team={matchup.home_team} className="flex-shrink-0">
            <TeamLogo team={matchup.home_team} size="lg" />
          </TeamLink>
        </div>
      </div>
    </div>
  );
};
