'use client';

import React, { useState } from 'react';
import { PlayoffDataset, PlayoffSeed } from '@/lib/types';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, followedRow, useNflFollowed } from '@/components/myTeams/NflMyTeams';
import { Trophy, Swords, RotateCcw, Sparkles } from 'lucide-react';
import { num, percent } from '@/lib/format';
import { normalCdf } from '@/lib/math';
import modelDiagnostics from '@/public/data/model_diagnostics.json';

interface PlayoffBracketSimulatorProps {
  dataset: PlayoffDataset;
}

interface SimulatedGameResult {
  winner: PlayoffSeed;
  loser: PlayoffSeed;
  /** Simulated margin for the winner, derived from the simulated outcome itself (never the raw rating gap). */
  margin: number;
}

/**
 * mulberry32 — small, fast, deterministic PRNG. Seeded from the matchup key (plus a re-roll
 * counter) so selecting the same matchup/re-roll combination always reproduces identical results
 * (see #128: the previous implementation called Math.random() directly, so nothing was
 * reproducible, and it invented a displayed score margin from the *absolute* rating gap
 * regardless of which side actually won — an upset winner showed the favorite's margin).
 */
function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Deterministic 32-bit hash of a string, used to turn a matchup key into a PRNG seed. */
function hashStringToSeed(str: string): number {
  let h = 2166136261 >>> 0; // FNV-1a offset basis
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

export const PlayoffBracketSimulator: React.FC<PlayoffBracketSimulatorProps> = ({ dataset }) => {
  const [isSimulated, setIsSimulated] = useState(false);
  const [champion, setChampion] = useState<PlayoffSeed | null>(null);
  const [superBowlMatchup, setSuperBowlMatchup] = useState<{ afc: PlayoffSeed; nfc: PlayoffSeed } | null>(null);
  const [championMargin, setChampionMargin] = useState<number | null>(null);
  // Bumped on every "Re-roll" click so a fresh seed (still deterministic for that roll number)
  // produces a different, but still reproducible, outcome.
  const [rerollCount, setRerollCount] = useState(0);
  // My Teams (front-office#314): followed rows are marked once the stored list is read.
  const { isFollowed } = useNflFollowed();

  // Helper to simulate a matchup between team A and team B based on power ratings + home field.
  // `rng` is a seeded PRNG so the same matchup key + re-roll number always reproduces identical
  // results (acceptance criterion for #128).
  const simulateGame = (teamA: PlayoffSeed, teamB: PlayoffSeed, rng: () => number, isNeutral = false): SimulatedGameResult => {
    // Higher seed is teamA (home unless neutral)
    const hca = isNeutral ? 0 : 1.93;
    const diff = teamA.power_rating - teamB.power_rating + hca;
    // Win prob using normal CDF with model_diagnostics.margin_sigma
    const winProbA = normalCdf(diff / modelDiagnostics.margin_sigma);

    const rand = rng();
    const aWins = rand < winProbA;
    const winner = aWins ? teamA : teamB;
    const loser = aWins ? teamB : teamA;

    // Simulated margin depends on which side actually won, never on the absolute rating gap
    // alone — that was the #128 bug (an upset winner displayed the favorite's larger margin,
    // because the old code computed margin from Math.abs(diff) regardless of winner). When the
    // favored side wins, the margin scales with the model's edge; when the lower-rated side
    // upsets the favorite, the margin is a smaller, independent draw that never reuses the
    // favorite's edge-based figure.
    const favoriteWon = (aWins && diff >= 0) || (!aWins && diff < 0);
    const margin = favoriteWon
      ? Math.max(1, Math.round(Math.abs(diff) * 0.4 + rng() * 9))
      : Math.max(1, Math.round(rng() * 6) + 1);

    return { winner, loser, margin };
  };

  const handleSimulateBracket = (rollNumber: number) => {
    const seedKey = `${dataset.afc_seeds.map((s) => s.team).join(',')}|${dataset.nfc_seeds
      .map((s) => s.team)
      .join(',')}|roll:${rollNumber}`;
    const rng = mulberry32(hashStringToSeed(seedKey));
    // AFC Wild Card: 2 vs 7, 3 vs 6, 4 vs 5 (1 has Bye)
    const afc1 = dataset.afc_seeds[0];
    const afcWc1 = simulateGame(dataset.afc_seeds[1], dataset.afc_seeds[6], rng).winner;
    const afcWc2 = simulateGame(dataset.afc_seeds[2], dataset.afc_seeds[5], rng).winner;
    const afcWc3 = simulateGame(dataset.afc_seeds[3], dataset.afc_seeds[4], rng).winner;

    // Reseed AFC Divisional: lowest remaining plays #1
    const afcDivTeams = [afcWc1, afcWc2, afcWc3].sort((a, b) => b.seed - a.seed); // lowest seed first
    const lowestAfc = afcDivTeams[0];
    const otherAfc1 = afcDivTeams[1];
    const otherAfc2 = afcDivTeams[2];

    const afcDivWinner1 = simulateGame(afc1, lowestAfc, rng).winner;
    const afcDivWinner2 = simulateGame(
      otherAfc2.seed < otherAfc1.seed ? otherAfc2 : otherAfc1,
      otherAfc2.seed < otherAfc1.seed ? otherAfc1 : otherAfc2,
      rng
    ).winner;

    // AFC Championship
    const afcChamp = simulateGame(
      afcDivWinner1.seed < afcDivWinner2.seed ? afcDivWinner1 : afcDivWinner2,
      afcDivWinner1.seed < afcDivWinner2.seed ? afcDivWinner2 : afcDivWinner1,
      rng
    ).winner;

    // NFC Wild Card: 2 vs 7, 3 vs 6, 4 vs 5 (1 has Bye)
    const nfc1 = dataset.nfc_seeds[0];
    const nfcWc1 = simulateGame(dataset.nfc_seeds[1], dataset.nfc_seeds[6], rng).winner;
    const nfcWc2 = simulateGame(dataset.nfc_seeds[2], dataset.nfc_seeds[5], rng).winner;
    const nfcWc3 = simulateGame(dataset.nfc_seeds[3], dataset.nfc_seeds[4], rng).winner;

    // Reseed NFC Divisional
    const nfcDivTeams = [nfcWc1, nfcWc2, nfcWc3].sort((a, b) => b.seed - a.seed);
    const lowestNfc = nfcDivTeams[0];
    const otherNfc1 = nfcDivTeams[1];
    const otherNfc2 = nfcDivTeams[2];

    const nfcDivWinner1 = simulateGame(nfc1, lowestNfc, rng).winner;
    const nfcDivWinner2 = simulateGame(
      otherNfc2.seed < otherNfc1.seed ? otherNfc2 : otherNfc1,
      otherNfc2.seed < otherNfc1.seed ? otherNfc1 : otherNfc2,
      rng
    ).winner;

    // NFC Championship
    const nfcChamp = simulateGame(
      nfcDivWinner1.seed < nfcDivWinner2.seed ? nfcDivWinner1 : nfcDivWinner2,
      nfcDivWinner1.seed < nfcDivWinner2.seed ? nfcDivWinner2 : nfcDivWinner1,
      rng
    ).winner;

    setSuperBowlMatchup({ afc: afcChamp, nfc: nfcChamp });

    // Super Bowl (Neutral Site)
    const sbResult = simulateGame(afcChamp, nfcChamp, rng, true);
    setChampion(sbResult.winner);
    setChampionMargin(sbResult.margin);
    setIsSimulated(true);
    setRerollCount(rollNumber);
  };

  const handleReset = () => {
    setIsSimulated(false);
    setChampion(null);
    setSuperBowlMatchup(null);
    setChampionMargin(null);
  };

  const handleReroll = () => {
    handleSimulateBracket(rerollCount + 1);
  };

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
        </div>

        <div className="flex items-center gap-2.5">
          <button
            onClick={() => handleSimulateBracket(0)}
            className="cursor-pointer px-4 py-2 rounded-lg bg-fo-accent hover:bg-fo-accent/90 text-on-accent text-xs font-bold font-mono transition-all flex items-center gap-2 shadow-lg shadow-emerald-600/20 active:scale-95"
          >
            <Sparkles className="w-4 h-4" />
            <span>Simulate Bracket</span>
          </button>
          {isSimulated && (
            <>
              <button
                onClick={handleReroll}
                className="cursor-pointer min-w-[24px] min-h-[24px] px-3 py-2 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 hover:text-white text-xs font-bold font-mono transition-colors flex items-center gap-1.5"
                title="Re-roll: same matchups, new deterministic seed"
              >
                <Sparkles className="w-3.5 h-3.5" />
                <span>Re-roll</span>
              </button>
              <button
                onClick={handleReset}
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

      {/* Champion Banner Alert (if simulated) */}
      {isSimulated && champion && superBowlMatchup && (
        <div className="bg-gradient-to-r from-amber-600/20 via-emerald-600/20 to-indigo-600/20 border border-amber-500/40 rounded-xl p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-4 animate-in fade-in zoom-in-95 duration-200">
          <div className="flex items-center gap-3.5">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-amber-500/40 flex items-center justify-center p-1.5 shadow-lg shadow-amber-500/10">
              <TeamLogo team={champion.team} size="lg" />
            </div>
            <div>
              <span className="text-[11px] sm:text-[10px] font-mono uppercase text-amber-400 font-bold flex items-center gap-1">
                <Trophy className="w-3.5 h-3.5" /> Simulated Super Bowl Champion
              </span>
              <h3 className="text-lg font-black text-white"><TeamLink team={champion.team}>{champion.team_name}</TeamLink></h3>
              <p className="text-xs text-slate-300 font-mono">
                Defeated {superBowlMatchup.afc.team === champion.team ? superBowlMatchup.nfc.team_name : superBowlMatchup.afc.team_name} in the Super Bowl
                {championMargin != null && <> by a simulated {championMargin} pts</>}!
              </p>
            </div>
          </div>

          <div className="text-right font-mono text-xs text-slate-400">
            <span className="block text-slate-500 text-[11px] sm:text-[10px] uppercase">Model Probability</span>
            <span className="text-amber-400 font-bold text-sm">
              {percent(champion.super_bowl_win_prob, 1)} Super Bowl Equity
            </span>
          </div>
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
