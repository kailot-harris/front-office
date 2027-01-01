'use client';

import React, { useMemo, useState } from 'react';
import { PlayoffDataset } from '@/lib/types';
import type { PostseasonDataset } from '@/lib/postseason/types';
import { simulateBracket, type BracketResult } from '@/lib/postseason/simulateBracket';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, followedRow, useNflFollowed } from '@/components/myTeams/NflMyTeams';
import { Trophy, Swords, RotateCcw, Sparkles } from 'lucide-react';
import { num, percent } from '@/lib/format';

interface PlayoffBracketSimulatorProps {
  dataset: PlayoffDataset;
  /** The real bracket. Its finished games keep their results; the rest is simulated. */
  postseason?: PostseasonDataset | null;
}

/** Why the tool is turned off. */
const OFF_REASON: Record<Exclude<BracketResult['status'], 'ok'>, string> = {
  no_field: 'the projected field is incomplete.',
  unreadable: 'the playoff results could not be read.',
  mismatch: 'the finished playoff games do not match the projected field on this page.',
};

export const PlayoffBracketSimulator: React.FC<PlayoffBracketSimulatorProps> = ({ dataset, postseason }) => {
  // Null until the reader runs the bracket. Bumped on every "Re-roll" click so a fresh seed
  // (still deterministic for that roll number) produces a different, reproducible outcome.
  const [roll, setRoll] = useState<number | null>(null);
  // My Teams (front-office#314): followed rows are marked once the stored list is read.
  const { isFollowed } = useNflFollowed();

  const preview = useMemo(() => simulateBracket(dataset, postseason, roll ?? 0), [dataset, postseason, roll]);
  const run = preview.status === 'ok' ? preview : null;
  const shown = roll === null ? null : run;
  const champion = shown?.champion;
  const finishedGames = run?.finishedGames ?? 0;
  const isOver = run?.superBowlFinal ?? false;

  return (
    <div className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-lg space-y-6 p-4 sm:p-6">
      {/* Simulator Control Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 border-b border-slate-800 pb-4">
        <div>
          <h2 className="text-base font-bold text-white flex items-center gap-2">
            <Swords className="w-5 h-5 text-emerald-400" />
            <span>Monte Carlo Playoff Bracket Simulator</span>
          </h2>
          <p className="text-xs text-slate-400 mt-0.5">
            14-Team Reseeding Format (Seeds 1–7) • Official NFL Bracket Logic with Wild Card, Divisional, Conf Champ & Super Bowl.
          </p>
          {isOver ? (
            <p className="text-xs text-slate-300 mt-1">The playoffs are over, so there is nothing left to simulate.</p>
          ) : (
            finishedGames > 0 && (
              <p className="text-xs text-slate-300 mt-1">
                {`Keeps the ${finishedGames} finished playoff ${finishedGames === 1 ? 'game' : 'games'} and simulates the rest.`}
              </p>
            )
          )}
          {preview.status !== 'ok' && (
            <p className="text-xs text-slate-300 mt-1">{`Not available right now: ${OFF_REASON[preview.status]}`}</p>
          )}
        </div>

        <div className="flex items-center gap-2.5">
          <button
            onClick={() => setRoll(0)}
            disabled={!run}
            className="disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer px-4 py-2 rounded-lg bg-fo-accent hover:bg-fo-accent/90 text-on-accent text-xs font-bold font-mono transition-all flex items-center gap-2 shadow-lg shadow-emerald-600/20 active:scale-95"
          >
            <Sparkles className="w-4 h-4" />
            <span>{isOver ? 'Show Result' : 'Simulate Bracket'}</span>
          </button>
          {shown && (
            <>
              {!isOver && (
                <button
                  onClick={() => setRoll((n) => (n ?? 0) + 1)}
                  className="cursor-pointer min-w-[24px] min-h-[24px] px-3 py-2 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 hover:text-white text-xs font-bold font-mono transition-colors flex items-center gap-1.5"
                  title="Re-roll: same matchups, new deterministic seed"
                >
                  <Sparkles className="w-3.5 h-3.5" />
                  <span>Re-roll</span>
                </button>
              )}
              <button
                onClick={() => setRoll(null)}
                className="cursor-pointer min-w-[24px] min-h-[24px] p-2 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-400 hover:text-white text-xs font-mono transition-colors"
                title="Reset to Model Probabilities"
                aria-label="Reset to model probabilities"
              >
                <RotateCcw className="w-4 h-4" />
              </button>
            </>
          )}
        </div>
      </div>

      {/* Champion banner: the real champion once the Super Bowl is final, otherwise a simulated one */}
      {shown && champion && (
        <div className="bg-gradient-to-r from-amber-600/20 via-emerald-600/20 to-indigo-600/20 border border-amber-500/40 rounded-xl p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-4 animate-in fade-in zoom-in-95 duration-200">
          <div className="flex items-center gap-3.5">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-amber-500/40 flex items-center justify-center p-1.5 shadow-lg shadow-amber-500/10">
              <TeamLogo team={champion.team} size="lg" />
            </div>
            <div>
              <span className="text-[11px] sm:text-[10px] font-mono uppercase text-amber-400 font-bold flex items-center gap-1">
                <Trophy className="w-3.5 h-3.5" /> {isOver ? 'Super Bowl Champion' : 'Simulated Super Bowl Champion'}
              </span>
              <h3 className="text-lg font-black text-white"><TeamLink team={champion.team}>{champion.team_name}</TeamLink></h3>
              <p className="text-xs text-slate-300">
                {`Defeated ${(shown.afc.team === champion.team ? shown.nfc : shown.afc).team_name} in the Super Bowl${shown.margin === null ? '' : ` by ${isOver ? '' : 'a simulated '}${shown.margin} pts`}!`}
              </p>
            </div>
          </div>

          {!isOver && (
            <div className="text-right font-mono text-xs text-slate-400">
              <span className="block text-slate-500 text-[11px] sm:text-[10px] uppercase">Model Probability</span>
              <span className="text-amber-400 font-bold text-sm">
                {percent(champion.super_bowl_win_prob, 1)} Super Bowl Equity
              </span>
            </div>
          )}
        </div>
      )}

      {/* Bracket Tree Layout (Wild Card -> Divisional -> Conf Champ -> Super Bowl) */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* AFC Bracket */}
        <div className="space-y-3">
          <div className="flex items-center justify-between border-b border-red-500/30 pb-2">
            <span className="text-xs font-mono uppercase tracking-wider text-red-400 font-bold flex items-center gap-1.5">
              <span className="w-2 h-2 rounded-full bg-red-500" />
              AFC Postseason Field (Seeds 1–7)
            </span>
            <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">10,000 MC Trials</span>
          </div>

          <div className="space-y-2">
            {dataset.afc_seeds.map((s) => (
              <div
                key={s.team}
                {...followedRow(
                  isFollowed(s.team),
                  `p-2.5 rounded-lg border transition-all flex items-center justify-between ${
                    champion?.team === s.team
                      ? 'bg-amber-950/30 border-amber-500/50 shadow-md'
                      : 'bg-surface/50 border-slate-800 hover:border-slate-700'
                  }`,
                )}
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <span
                    className={`w-6 h-6 rounded-md flex items-center justify-center font-mono text-xs font-bold ${
                      s.seed === 1
                        ? 'bg-amber-500/20 text-amber-400 border border-amber-500/30'
                        : 'bg-slate-800 text-slate-300'
                    }`}
                  >
                    {s.seed}
                  </span>
                  <TeamLogo team={s.team} size="sm" />
                  <div className="min-w-0">
                    <div className="flex items-center gap-1.5">
                      <span className="font-bold text-xs text-white truncate"><TeamLink team={s.team}>{s.team_name}</TeamLink><FollowedTeamMark team={s.team} /></span>
                      {s.seed === 1 && (
                        <span className="text-[11px] sm:text-[9px] font-mono px-1 py-0.2 rounded bg-amber-500/20 text-amber-300 border border-amber-500/30 font-semibold">
                          1ST BYE
                        </span>
                      )}
                    </div>
                    <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">
                      {s.division} • Pwr: {typeof s.power_rating === 'number' && s.power_rating > 0 ? `+${num(s.power_rating)}` : num(s.power_rating)}
                    </span>
                  </div>
                </div>

                {/* Advancement Probabilities */}
                <div className="flex items-center gap-3 text-right font-mono text-[11px] flex-shrink-0">
                  <div>
                    <span className="text-[11px] sm:text-[9px] text-slate-500 block uppercase">Divisional</span>
                    <span className="font-semibold text-slate-300">
                      {percent(s.divisional_win_prob)}
                    </span>
                  </div>
                  <div>
                    <span className="text-[11px] sm:text-[9px] text-slate-500 block uppercase">Conf Champ</span>
                    <span className="font-semibold text-cyan-400">
                      {percent(s.conf_champ_win_prob)}
                    </span>
                  </div>
                  <div className="min-w-[48px]">
                    <span className="text-[11px] sm:text-[9px] text-slate-500 block uppercase">Super Bowl</span>
                    <span className="font-bold text-amber-400">
                      {percent(s.super_bowl_win_prob, 1)}
                    </span>
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* NFC Bracket */}
        <div className="space-y-3">
          <div className="flex items-center justify-between border-b border-blue-500/30 pb-2">
            <span className="text-xs font-mono uppercase tracking-wider text-blue-400 font-bold flex items-center gap-1.5">
              <span className="w-2 h-2 rounded-full bg-blue-500" />
              NFC Postseason Field (Seeds 1–7)
            </span>
            <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">10,000 MC Trials</span>
          </div>

          <div className="space-y-2">
            {dataset.nfc_seeds.map((s) => (
              <div
                key={s.team}
                {...followedRow(
                  isFollowed(s.team),
                  `p-2.5 rounded-lg border transition-all flex items-center justify-between ${
                    champion?.team === s.team
                      ? 'bg-amber-950/30 border-amber-500/50 shadow-md'
                      : 'bg-surface/50 border-slate-800 hover:border-slate-700'
                  }`,
                )}
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <span
                    className={`w-6 h-6 rounded-md flex items-center justify-center font-mono text-xs font-bold ${
                      s.seed === 1
                        ? 'bg-amber-500/20 text-amber-400 border border-amber-500/30'
                        : 'bg-slate-800 text-slate-300'
                    }`}
                  >
                    {s.seed}
                  </span>
                  <TeamLogo team={s.team} size="sm" />
                  <div className="min-w-0">
                    <div className="flex items-center gap-1.5">
                      <span className="font-bold text-xs text-white truncate"><TeamLink team={s.team}>{s.team_name}</TeamLink><FollowedTeamMark team={s.team} /></span>
                      {s.seed === 1 && (
                        <span className="text-[11px] sm:text-[9px] font-mono px-1 py-0.2 rounded bg-amber-500/20 text-amber-300 border border-amber-500/30 font-semibold">
                          1ST BYE
                        </span>
                      )}
                    </div>
                    <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">
                      {s.division} • Pwr: {typeof s.power_rating === 'number' && s.power_rating > 0 ? `+${num(s.power_rating)}` : num(s.power_rating)}
                    </span>
                  </div>
                </div>

                {/* Advancement Probabilities */}
                <div className="flex items-center gap-3 text-right font-mono text-[11px] flex-shrink-0">
                  <div>
                    <span className="text-[11px] sm:text-[9px] text-slate-500 block uppercase">Divisional</span>
                    <span className="font-semibold text-slate-300">
                      {percent(s.divisional_win_prob)}
                    </span>
                  </div>
                  <div>
                    <span className="text-[11px] sm:text-[9px] text-slate-500 block uppercase">Conf Champ</span>
                    <span className="font-semibold text-cyan-400">
                      {percent(s.conf_champ_win_prob)}
                    </span>
                  </div>
                  <div className="min-w-[48px]">
                    <span className="text-[11px] sm:text-[9px] text-slate-500 block uppercase">Super Bowl</span>
                    <span className="font-bold text-amber-400">
                      {percent(s.super_bowl_win_prob, 1)}
                    </span>
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
};
