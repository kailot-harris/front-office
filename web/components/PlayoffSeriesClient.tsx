'use client';

import React, { useState, useMemo, useEffect } from 'react';
import {
  PlayoffMatchupsCatalog,
  PlayoffSeriesMatchupResult,
  TeamPlayoffProfile,
  GameOutcomeProb,
  TacticalEdge,
} from '@/lib/playoffTypes';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamOptions } from '@/components/myTeams/wnbaMyTeams';
import { SeriesProbRing } from '@/components/SeriesProbRing';
import { TacticalMismatchRadar } from '@/components/TacticalMismatchRadar';
import {
  Trophy,
  Swords,
  ArrowRightLeft,
  ShieldCheck,
  History,
  ChevronRight,
  ChevronDown,
  Download,
  AlertTriangle,
  Dices,
} from 'lucide-react';
import { exportToCsv } from '@/lib/exportToCsv';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { PlayerName } from '@/components/playerDetail/PlayerName';

interface PlayoffSeriesClientProps {
  catalog: PlayoffMatchupsCatalog;
  /** Freshness/source line rendered under the h1 (front-office#267). */
  dataStamp?: React.ReactNode;
}

type SeriesFormat = 'bo3' | 'bo5' | 'bo7';

interface FormatConfig {
  winThreshold: number;
  homeFlags: boolean[];
  label: string;
  roundName: string;
}

const FORMAT_CONFIGS: Record<SeriesFormat, FormatConfig> = {
  bo3: {
    winThreshold: 2,
    homeFlags: [true, false, true],
    label: 'Best-of-3 (1-1-1)',
    roundName: 'First Round',
  },
  bo5: {
    winThreshold: 3,
    homeFlags: [true, true, false, false, true],
    label: 'Best-of-5 (2-2-1)',
    roundName: 'Semifinals',
  },
  bo7: {
    winThreshold: 4,
    homeFlags: [true, true, false, false, true, false, true],
    label: 'Best-of-7 (2-2-1-1-1)',
    roundName: 'WNBA Finals',
  },
};

// Issue #128: this simulator used to call Math.random() directly, so the
// same matchup produced a different series outcome on every render/click —
// results couldn't be reproduced or shared. mulberry32 is a standard
// ~10-line seeded PRNG: given the same 32-bit seed it always produces the
// same deterministic stream of [0, 1) values.
export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Deterministic 32-bit string hash (FNV-1a) used to turn a human-readable
// matchup key (team IDs + series length + reroll count) into a numeric seed.
export function hashSeedString(str: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < str.length; i++) {
    hash ^= str.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return hash >>> 0;
}

// Builds the deterministic seed for a given matchup. Both team IDs, the
// series length (format) and hcaTeam are included so that swapping home
// court or format produces an independently reproducible — but different —
// stream, while `rerollNonce` is the only thing a user can advance on demand
// via the "re-roll" control to get a fresh outcome for the same matchup.
export function matchupSeedKey(
  teamAAbbr: string | undefined,
  teamBAbbr: string | undefined,
  hcaTeam: string,
  format: SeriesFormat,
  rerollNonce = 0
): string {
  return `${teamAAbbr ?? ''}|${teamBAbbr ?? ''}|${hcaTeam}|${format}|${rerollNonce}`;
}

// Client-side Monte Carlo simulator for arbitrary pairings & formats
export function simulateClientSeries(
  teamA: TeamPlayoffProfile,
  teamB: TeamPlayoffProfile,
  hcaTeam: string,
  format: SeriesFormat = 'bo7',
  nSims = 10000,
  rerollNonce = 0
): PlayoffSeriesMatchupResult {
  // Issue #111: a missing/non-numeric playoffNetRtg makes every probability
  // NaN downstream, and since `Math.random() < NaN` is always false, the
  // simulator used to silently report the opponent winning 100% of series
  // instead of flagging missing data. Validate both inputs before running
  // any simulation and return a clearly flagged "insufficient data" result —
  // never a probability — when either rating is not a finite number.
  if (!Number.isFinite(teamA?.playoffNetRtg) || !Number.isFinite(teamB?.playoffNetRtg)) {
    const fmt = FORMAT_CONFIGS[format];
    return {
      teamA: teamA?.teamAbbr,
      teamB: teamB?.teamAbbr,
      hcaTeam,
      format,
      winThreshold: fmt.winThreshold,
      ratingDiffRaw: NaN,
      tacticalMismatchAdjustment: NaN,
      netRatingMargin: NaN,
      winProbA: NaN,
      winProbB: NaN,
      avgGames: NaN,
      sweepProb: NaN,
      gameDistributions: [],
      tacticalEdges: [],
      insufficientData: true,
      insufficientDataReason:
        'Missing or invalid playoff net rating for one or both teams — simulation not run.',
    };
  }

  const rawDiff = teamA.playoffNetRtg - teamB.playoffNetRtg;
  let mismatchDelta = 0;
  const edges: TacticalEdge[] = [];

  // 1. Pull-up vs Drop
  // Thresholds recalibrated for the real-data 0-100 min-max scale (see playoffTypes.ts /
  // export_web_json.R): >=66 is roughly top-tertile real self-created-jumper frequency,
  // >=58 is moderately above league-median real dRAPM-derived vulnerability.
  if (teamA.tacticalRatings.perimeterCreation >= 66 && teamB.tacticalRatings.dropVulnerability >= 58) {
    const pts = Number(((teamB.tacticalRatings.dropVulnerability - 50) * 0.03).toFixed(1));
    mismatchDelta += pts;
    edges.push({
      title: 'Pull-Up 3PT vs Drop Coverage Exploitation',
      advantageTeam: teamA.teamAbbr,
      description: `${teamA.teamAbbr}'s perimeter creators exploit ${teamB.teamAbbr}'s drop coverage.`,
      deltaMargin: pts,
    });
  } else if (teamB.tacticalRatings.perimeterCreation >= 66 && teamA.tacticalRatings.dropVulnerability >= 58) {
    const pts = Number(((teamA.tacticalRatings.dropVulnerability - 50) * 0.03).toFixed(1));
    mismatchDelta -= pts;
    edges.push({
      title: 'Pull-Up 3PT vs Drop Coverage Exploitation',
      advantageTeam: teamB.teamAbbr,
      description: `${teamB.teamAbbr}'s perimeter creators exploit ${teamA.teamAbbr}'s drop coverage.`,
      deltaMargin: pts,
    });
  }

  // 2. Interior Dominance
  const glassDiff = (teamA.tacticalRatings.interiorDominance - teamB.tacticalRatings.interiorDominance) * 0.025;
  if (Math.abs(glassDiff) >= 0.4) {
    const adv = glassDiff > 0 ? teamA.teamAbbr : teamB.teamAbbr;
    mismatchDelta += glassDiff;
    edges.push({
      title: 'Interior Rim & Glass Control',
      advantageTeam: adv,
      description: `${adv} commands a physical interior presence on second-chance opportunities.`,
      deltaMargin: Number(Math.abs(glassDiff).toFixed(1)),
    });
  }

  // Switchability edge removed (issue #131): no real tracking/possession data this
  // repo ingests captures cross-matchup switch rate, so the field itself was deleted
  // per the audit decision rule rather than kept as a fabricated/synthetic input.

  const netMargin = Number((rawDiff + mismatchDelta).toFixed(2));
  const hcaPts = 2.4; // WNBA_HCA
  const hcaIsA = hcaTeam === teamA.teamAbbr;
  const sigma = 14.0; // WNBA_MARGIN_SIGMA

  const fmt = FORMAT_CONFIGS[format];
  const { winThreshold, homeFlags } = fmt;

  // Normal CDF approximation
  const normalCdf = (z: number) => {
    const b1 = 0.31938153;
    const b2 = -0.356563782;
    const b3 = 1.781477937;
    const b4 = -1.821255978;
    const b5 = 1.330274429;
    const p = 0.2316419;
    const c2 = 0.39894228;
    if (z >= 0.0) {
      const t = 1.0 / (1.0 + p * z);
      return 1.0 - c2 * Math.exp((-z * z) / 2.0) * t * (t * (t * (t * (t * b5 + b4) + b3) + b2) + b1);
    } else {
      const t = 1.0 / (1.0 - p * z);
      return c2 * Math.exp((-z * z) / 2.0) * t * (t * (t * (t * (t * b5 + b4) + b3) + b2) + b1);
    }
  };

  const pAHome = normalCdf((netMargin + hcaPts) / sigma);
  const pAAway = normalCdf((netMargin - hcaPts) / sigma);

  // Seeded from the matchup key (team IDs + series length + hcaTeam +
  // rerollNonce) rather than Math.random(): the same matchup selection
  // always replays the same series outcomes until "re-roll" advances the
  // nonce.
  const seed = hashSeedString(matchupSeedKey(teamA.teamAbbr, teamB.teamAbbr, hcaTeam, format, rerollNonce));
  const rng = mulberry32(seed);

  let aWins = 0;
  const gameCounts: Record<string, number> = {};
  let totalGames = 0;

  for (let s = 0; s < nSims; s++) {
    let wA = 0;
    let wB = 0;
    let g = 0;

    while (wA < winThreshold && wB < winThreshold) {
      const isHcaHome = homeFlags[g] ?? true;
      const isAHome = hcaIsA ? isHcaHome : !isHcaHome;
      const probA = isAHome ? pAHome : pAAway;

      if (rng() < probA) {
        wA++;
      } else {
        wB++;
      }
      g++;
    }

    const seriesLen = wA + wB;
    totalGames += seriesLen;

    if (wA === winThreshold) {
      aWins++;
      const k = `A_${seriesLen}`;
      gameCounts[k] = (gameCounts[k] || 0) + 1;
    } else {
      const k = `B_${seriesLen}`;
      gameCounts[k] = (gameCounts[k] || 0) + 1;
    }
  }

  const winProbA = Number((aWins / nSims).toFixed(4));
  const winProbB = Number((1 - winProbA).toFixed(4));

  const distList: GameOutcomeProb[] = [];
  const minGames = winThreshold;
  const maxGames = winThreshold * 2 - 1;

  for (let g = minGames; g <= maxGames; g++) {
    const cntA = gameCounts[`A_${g}`] || 0;
    distList.push({
      games: g,
      winner: teamA.teamAbbr,
      probPct: Number(((cntA / nSims) * 100).toFixed(1)),
    });
  }

  for (let g = minGames; g <= maxGames; g++) {
    const cntB = gameCounts[`B_${g}`] || 0;
    distList.push({
      games: g,
      winner: teamB.teamAbbr,
      probPct: Number(((cntB / nSims) * 100).toFixed(1)),
    });
  }

  const sweepCount = (gameCounts[`A_${winThreshold}`] || 0) + (gameCounts[`B_${winThreshold}`] || 0);

  return {
    teamA: teamA.teamAbbr,
    teamB: teamB.teamAbbr,
    hcaTeam,
    format,
    winThreshold,
    ratingDiffRaw: Number(rawDiff.toFixed(2)),
    tacticalMismatchAdjustment: Number(mismatchDelta.toFixed(2)),
    netRatingMargin: netMargin,
    winProbA,
    winProbB,
    avgGames: Number((totalGames / nSims).toFixed(2)),
    sweepProb: Number(((sweepCount / nSims) * 100).toFixed(1)),
    gameDistributions: distList,
    tacticalEdges: edges,
  };
}

export const PlayoffSeriesClient: React.FC<PlayoffSeriesClientProps> = ({ catalog, dataStamp }) => {
  const teamKeys = useMemo(() => Object.keys(catalog.teams || {}), [catalog.teams]);

  // Tab State: 'simulator' | 'historical'
  const [activeTab, setActiveTab] = useState<'simulator' | 'historical'>('simulator');

  // Matchup Selection
  const [teamACode, setTeamACode] = useState<string>(teamKeys.includes('NY') ? 'NY' : teamKeys[0] || 'NY');
  const [teamBCode, setTeamBCode] = useState<string>(teamKeys.includes('MIN') ? 'MIN' : teamKeys[1] || 'MIN');
  const [hcaTeam, setHcaTeam] = useState<string>(teamACode);
  const [format, setFormat] = useState<SeriesFormat>('bo7');

  // Issue #128: re-roll nonce feeds the seeded PRNG above. It resets to 0
  // whenever the matchup selection itself changes (so a freshly-selected
  // matchup is reproducible on its own), and only advances when the user
  // explicitly clicks "Re-roll".
  const [rerollNonce, setRerollNonce] = useState(0);
  useEffect(() => {
    setRerollNonce(0);
  }, [teamACode, teamBCode, hcaTeam, format]);

  // Historical Bracket Year
  const bracketYears = useMemo(() => Object.keys(catalog.historicalBrackets || {}).sort().reverse(), [catalog.historicalBrackets]);
  const [selectedYear, setSelectedYear] = useState<string>(bracketYears[0] || '2025');
  const [expandedSeries, setExpandedSeries] = useState<Record<number, boolean>>({});

  const teamA = catalog.teams[teamACode];
  const teamB = catalog.teams[teamBCode];

  // Prefer the deterministic seeded R Monte Carlo from catalog.sampleMatchups
  // whenever the selected (teamA, teamB, hcaTeam, format) matches a pre-computed
  // marquee pairing; fall back to client-side Monte Carlo for custom pairings.
  const result = useMemo(() => {
    if (!teamA || !teamB) return null;
    const precomputed = catalog.sampleMatchups?.find(
      (m) =>
        m.teamA === teamACode &&
        m.teamB === teamBCode &&
        m.hcaTeam === hcaTeam &&
        m.format === format
    );
    if (precomputed) return precomputed;
    return simulateClientSeries(teamA, teamB, hcaTeam, format, 10000, rerollNonce);
  }, [catalog.sampleMatchups, teamA, teamB, teamACode, teamBCode, hcaTeam, format, rerollNonce]);

  const handleSwap = () => {
    const oldA = teamACode;
    setTeamACode(teamBCode);
    setTeamBCode(oldA);
    setHcaTeam(teamBCode);
  };

  const handleReroll = () => setRerollNonce((n) => n + 1);

  const handleQuickMatchup = (a: string, b: string, h: string, fmt: SeriesFormat = 'bo7') => {
    setTeamACode(a);
    setTeamBCode(b);
    setHcaTeam(h);
    setFormat(fmt);
  };

  const toggleSeriesExpand = (idx: number) => {
    setExpandedSeries((prev) => ({ ...prev, [idx]: !prev[idx] }));
  };

  const handleExportRotationCsv = (
    rotation: TeamPlayoffProfile['rotation'] | undefined,
    teamCode: string
  ) => {
    if (!rotation) return;
    exportToCsv(
      rotation as unknown as Record<string, unknown>[],
      [
        { key: 'playerName', label: 'Player' },
        { key: 'position', label: 'Pos' },
        { key: 'regularMpg', label: 'Reg MPG' },
        { key: 'playoffMpg', label: 'Playoff MPG' },
        { key: 'pts', label: 'PTS' },
        { key: 'reb', label: 'REB' },
        { key: 'ast', label: 'AST' },
        { key: 'role', label: 'Role' },
      ],
      `${teamCode}-playoff-rotation`
    );
  };

  return (
    <div className="space-y-8 pb-16">
      {/* Page Header */}
      <div className="flex flex-col md:flex-row md:items-center justify-between pb-6 border-b border-slate-800 gap-4">
        <div>
          <div className="flex items-center gap-2 text-xs font-mono font-bold text-amber-400 tracking-wider uppercase mb-1">
            <Trophy className="w-4 h-4" />
            <span>WNBA Postseason Engine</span>
          </div>
          <h1 className="text-3xl font-black text-white tracking-tight">
            Playoff Series Simulator
          </h1>
          {dataStamp}
          <p className="text-sm text-slate-400 mt-1 max-w-3xl leading-relaxed">
            Series: simulate any matchup, and browse past bracket games.{' '}
            <MethodologyLink href="/methodology/#series" />
          </p>
          <div className="mt-2">
            <HowToRead pageKey="playoff-series">
              Pick two teams and a format; the simulator runs 10,000 series using each team&apos;s{' '}
              <GlossaryTerm termKey="netRatingMargin" /> plus <GlossaryTerm termKey="hca" />. Results
              are reproducible: the same matchup always replays identically until you click
              &quot;re-roll&quot;.
            </HowToRead>
          </div>
        </div>

        {/* Tab Switcher */}
        <div className="flex items-center bg-surface-raised border border-slate-800 rounded-lg p-1 self-start md:self-auto">
          <button
            onClick={() => setActiveTab('simulator')}
            className={`flex items-center gap-2 px-4 py-2 rounded-md text-xs font-bold transition-all ${
              activeTab === 'simulator'
                ? 'bg-accent-600 text-white shadow-md'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            <Swords className="w-4 h-4" />
            <span>Series Simulator</span>
          </button>
          <button
            onClick={() => setActiveTab('historical')}
            className={`flex items-center gap-2 px-4 py-2 rounded-md text-xs font-bold transition-all ${
              activeTab === 'historical'
                ? 'bg-accent-600 text-white shadow-md'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            <History className="w-4 h-4" />
            <span>Historical Brackets</span>
          </button>
        </div>
      </div>

      {activeTab === 'simulator' ? (
        <>
          {/* Marquee Quick-Select Bar */}
          <div className="space-y-2">
            <span className="text-[0.6875rem] font-bold text-slate-400 uppercase tracking-wider block">
              Marquee Postseason Pairings
            </span>
            <div className="flex flex-wrap gap-2">
              <button
                onClick={() => handleQuickMatchup('NY', 'MIN', 'NY', 'bo7')}
                className="px-3 py-1.5 rounded-full text-xs font-mono font-bold bg-surface-raised border border-slate-800 hover:border-amber-500/60 text-slate-300 hover:text-amber-400 transition-all flex items-center gap-2"
              >
                <span>NY vs MIN</span>
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-amber-500 font-semibold">(2024/2026 Finals Rematch)</span>
              </button>
              <button
                onClick={() => handleQuickMatchup('LV', 'NY', 'LV', 'bo7')}
                className="px-3 py-1.5 rounded-full text-xs font-mono font-bold bg-surface-raised border border-slate-800 hover:border-amber-500/60 text-slate-300 hover:text-amber-400 transition-all flex items-center gap-2"
              >
                <span>LV vs NY</span>
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-semibold">(Heavyweight Clash)</span>
              </button>
              <button
                onClick={() => handleQuickMatchup('MIN', 'LV', 'MIN', 'bo5')}
                className="px-3 py-1.5 rounded-full text-xs font-mono font-bold bg-surface-raised border border-slate-800 hover:border-amber-500/60 text-slate-300 hover:text-amber-400 transition-all flex items-center gap-2"
              >
                <span>MIN vs LV</span>
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-semibold">(West Finals Bo5)</span>
              </button>
              <button
                onClick={() => handleQuickMatchup('IND', 'CHI', 'IND', 'bo3')}
                className="px-3 py-1.5 rounded-full text-xs font-mono font-bold bg-surface-raised border border-slate-800 hover:border-amber-500/60 text-slate-300 hover:text-amber-400 transition-all flex items-center gap-2"
              >
                <span>IND vs CHI</span>
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-semibold">(Midwest Bo3)</span>
              </button>
              <button
                onClick={() => handleQuickMatchup('CON', 'IND', 'CON', 'bo5')}
                className="px-3 py-1.5 rounded-full text-xs font-mono font-bold bg-surface-raised border border-slate-800 hover:border-amber-500/60 text-slate-300 hover:text-amber-400 transition-all flex items-center gap-2"
              >
                <span>CON vs IND</span>
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-semibold">(East Semifinals)</span>
              </button>
              <button
                onClick={() => handleQuickMatchup('GS', 'LA', 'GS', 'bo3')}
                className="px-3 py-1.5 rounded-full text-xs font-mono font-bold bg-surface-raised border border-slate-800 hover:border-amber-500/60 text-slate-300 hover:text-amber-400 transition-all flex items-center gap-2"
              >
                <span>GS vs LA</span>
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-semibold">(California Clash)</span>
              </button>
            </div>
          </div>

          {/* Matchup Setup Panel */}
          <div className="bg-surface-raised/90 border border-slate-800 rounded-2xl p-6 shadow-xl">
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-center">
              {/* Team A Picker */}
              <div className="lg:col-span-4 bg-surface/60 border border-slate-800 rounded-xl p-4 space-y-3">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-mono uppercase tracking-wider text-amber-400 font-bold">
                    Team A
                  </span>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono px-2 py-0.5 rounded bg-slate-800 text-slate-400">
                    {teamA?.conference}ern Conf
                  </span>
                </div>
                <div className="flex items-center gap-3">
                  <TeamLink team={teamACode}><TeamLogo team={teamACode} size="lg" /></TeamLink>
                  <div className="flex-1">
                    <select
                      aria-label="Team A"
                      value={teamACode}
                      onChange={(e) => {
                        const newA = e.target.value;
                        setTeamACode(newA);
                        if (hcaTeam === teamACode) setHcaTeam(newA);
                      }}
                      className="w-full bg-surface-raised border border-slate-700 rounded-lg px-3 py-2 text-sm font-bold text-white focus:outline-none focus:border-amber-500"
                    >
                      <TeamOptions
                        teams={teamKeys}
                        label={(k) => <>{catalog.teams[k]?.teamName || k} ({k})</>}
                        disabled={(k) => k === teamBCode}
                      />
                    </select>
                    <div className="flex items-center gap-2 mt-1.5 text-xs text-slate-400">
                      <span>Wins: <strong className="text-white font-mono">{teamA?.regularWins}</strong></span>
                      <span>•</span>
                      <span>Playoff Net: <strong className="text-amber-400 font-mono">+{teamA?.playoffNetRtg}</strong></span>
                    </div>
                  </div>
                </div>
              </div>

              {/* Controls: Swap, Format & HCA */}
              <div className="lg:col-span-4 flex flex-col items-center justify-center space-y-4">
                <div className="flex items-center gap-2">
                  <button
                    onClick={handleSwap}
                    aria-label="Swap teams"
                    className="p-2.5 rounded-full bg-slate-800 hover:bg-slate-700 text-slate-300 hover:text-white transition-all border border-slate-700 shadow-md group"
                    title="Swap Teams"
                  >
                    <ArrowRightLeft className="w-4 h-4 group-hover:scale-110 transition-transform" />
                  </button>
                  <button
                    onClick={handleReroll}
                    aria-label="Re-roll simulation with a new random seed"
                    className="p-2.5 rounded-full bg-slate-800 hover:bg-slate-700 text-slate-300 hover:text-white transition-all border border-slate-700 shadow-md group"
                    title="Re-roll: advance to a new seed for this matchup"
                  >
                    <Dices className="w-4 h-4 group-hover:scale-110 transition-transform" />
                  </button>
                </div>
                {rerollNonce > 0 && (
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono text-slate-400 -mt-2">
                    Re-roll #{rerollNonce}
                  </span>
                )}

                {/* Series Format Selector */}
                <div className="w-full space-y-1">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono text-slate-400 uppercase tracking-wider block text-center">
                    Postseason Round Format
                  </span>
                  <div className="grid grid-cols-3 gap-1 bg-surface p-1 rounded-lg border border-slate-800">
                    {(['bo3', 'bo5', 'bo7'] as SeriesFormat[]).map((fmt) => (
                      <button
                        key={fmt}
                        onClick={() => setFormat(fmt)}
                        className={`py-1.5 text-[0.6875rem] font-mono font-bold rounded-md transition-all text-center ${
                          format === fmt
                            ? 'bg-accent-600 text-white shadow-sm'
                            : 'text-slate-400 hover:text-white hover:bg-surface-raised'
                        }`}
                      >
                        {fmt === 'bo3' ? 'Bo3 (R1)' : fmt === 'bo5' ? 'Bo5 (Semis)' : 'Bo7 (Finals)'}
                      </button>
                    ))}
                  </div>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 text-center block font-mono">
                    {FORMAT_CONFIGS[format].label} — Win {FORMAT_CONFIGS[format].winThreshold} to advance
                  </span>
                </div>

                {/* Home Court Selector */}
                <div className="w-full space-y-1">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono text-slate-400 uppercase tracking-wider block text-center">
                    Home-Court Advantage (+2.40 PTS)
                  </span>
                  <div className="grid grid-cols-2 gap-1 bg-surface p-1 rounded-lg border border-slate-800">
                    <button
                      onClick={() => setHcaTeam(teamACode)}
                      className={`py-1 text-xs font-mono font-bold rounded-md transition-all ${
                        hcaTeam === teamACode
                          ? 'bg-amber-500/20 text-amber-300 border border-amber-500/40'
                          : 'text-slate-400 hover:text-white'
                      }`}
                    >
                      {teamACode} HCA
                    </button>
                    <button
                      onClick={() => setHcaTeam(teamBCode)}
                      className={`py-1 text-xs font-mono font-bold rounded-md transition-all ${
                        hcaTeam === teamBCode
                          ? 'bg-sky-500/20 text-sky-300 border border-sky-500/40'
                          : 'text-slate-400 hover:text-white'
                      }`}
                    >
                      {teamBCode} HCA
                    </button>
                  </div>
                </div>
              </div>

              {/* Team B Picker */}
              <div className="lg:col-span-4 bg-surface/60 border border-slate-800 rounded-xl p-4 space-y-3">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-mono uppercase tracking-wider text-sky-400 font-bold">
                    Team B
                  </span>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono px-2 py-0.5 rounded bg-slate-800 text-slate-400">
                    {teamB?.conference}ern Conf
                  </span>
                </div>
                <div className="flex items-center gap-3">
                  <TeamLink team={teamBCode}><TeamLogo team={teamBCode} size="lg" /></TeamLink>
                  <div className="flex-1">
                    <select
                      aria-label="Team B"
                      value={teamBCode}
                      onChange={(e) => {
                        const newB = e.target.value;
                        setTeamBCode(newB);
                        if (hcaTeam === teamBCode) setHcaTeam(newB);
                      }}
                      className="w-full bg-surface-raised border border-slate-700 rounded-lg px-3 py-2 text-sm font-bold text-white focus:outline-none focus:border-sky-500"
                    >
                      <TeamOptions
                        teams={teamKeys}
                        label={(k) => <>{catalog.teams[k]?.teamName || k} ({k})</>}
                        disabled={(k) => k === teamACode}
                      />
                    </select>
                    <div className="flex items-center gap-2 mt-1.5 text-xs text-slate-400">
                      <span>Wins: <strong className="text-white font-mono">{teamB?.regularWins}</strong></span>
                      <span>•</span>
                      <span>Playoff Net: <strong className="text-sky-400 font-mono">+{teamB?.playoffNetRtg}</strong></span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>

          {result && result.insufficientData && (
            <div className="bg-rose-950/20 border border-rose-500/30 rounded-2xl p-6 shadow-xl flex items-center gap-3">
              <AlertTriangle className="w-5 h-5 text-rose-400 flex-shrink-0" />
              <div>
                <p className="text-sm font-bold text-rose-300">Insufficient Data</p>
                <p className="text-xs text-rose-200/80 mt-0.5">
                  {result.insufficientDataReason ||
                    'One or both teams are missing a playoff net rating, so no simulation was run.'}
                </p>
              </div>
            </div>
          )}

          {result && !result.insufficientData && (
            <>
              {/* Stat Highlights Bar */}
              <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
                <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 shadow">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono uppercase tracking-wider text-slate-400 block font-bold">
                    Series Win Probability
                  </span>
                  <div className="flex items-center justify-between mt-1">
                    <span className="font-mono text-lg font-black text-amber-400">
                      {(result.winProbA * 100).toFixed(1)}%
                    </span>
                    <span className="text-xs text-slate-400">vs</span>
                    <span className="font-mono text-lg font-black text-sky-400">
                      {(result.winProbB * 100).toFixed(1)}%
                    </span>
                  </div>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 mt-1 block">Model-projected series advance rate</span>
                </div>

                <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 shadow">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono uppercase tracking-wider text-slate-400 block font-bold">
                    Expected Series Length
                  </span>
                  <span className="font-mono text-2xl font-black text-white mt-1 block">
                    {result.avgGames} Games
                  </span>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 mt-0.5 block">
                    {FORMAT_CONFIGS[format].roundName} ({format.toUpperCase()})
                  </span>
                </div>

                <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 shadow">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono uppercase tracking-wider text-slate-400 block font-bold">
                    Series <GlossaryTerm termKey="sweepProb" />
                  </span>
                  <span className="font-mono text-2xl font-black text-indigo-400 mt-1 block">
                    {result.sweepProb}%
                  </span>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 mt-0.5 block">
                    {FORMAT_CONFIGS[format].winThreshold}-0 outcome likelihood
                  </span>
                </div>

                <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-4 shadow">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono uppercase tracking-wider text-slate-400 block font-bold">
                    <GlossaryTerm termKey="netRatingMargin" />
                  </span>
                  <span className="font-mono text-2xl font-black text-emerald-400 mt-1 block">
                    {result.netRatingMargin > 0 ? `+${result.netRatingMargin}` : result.netRatingMargin}
                  </span>
                  <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 mt-0.5 block">
                    Raw {result.ratingDiffRaw > 0 ? `+${result.ratingDiffRaw}` : result.ratingDiffRaw} / Mismatch {result.tacticalMismatchAdjustment > 0 ? `+${result.tacticalMismatchAdjustment}` : result.tacticalMismatchAdjustment}
                  </span>
                </div>
              </div>

              {/* Main Simulation Visuals: Prob Ring + Tactical Radar */}
              <div className="grid grid-cols-1 lg:grid-cols-12 gap-8 items-start">
                {/* Left: Prob Ring & Exact Scoreline Breakdown */}
                <div className="lg:col-span-5 bg-surface-raised/80 border border-slate-800 rounded-2xl p-6 shadow-lg space-y-6">
                  <div className="text-center">
                    <h3 className="text-sm font-bold text-white tracking-tight">
                      Monte Carlo Series Win Probabilities
                    </h3>
                    <p className="text-xs text-slate-400 mt-0.5">
                      Empirical normal CDF distribution with WNBA home margin variance (σ=14.0)
                    </p>
                  </div>

                  <SeriesProbRing
                    teamA={result.teamA}
                    teamB={result.teamB}
                    winProbA={result.winProbA}
                    winProbB={result.winProbB}
                    avgGames={result.avgGames}
                    gameDistributions={result.gameDistributions}
                  />

                  {/* Scoreline Distribution Table */}
                  <div className="pt-4 border-t border-slate-800/80 space-y-2">
                    <div className="flex items-center justify-between text-xs font-bold text-slate-300">
                      <span>Exact Outcome Probabilities</span>
                      <span className="font-mono text-[0.6875rem] sm:text-[0.625rem] text-slate-400">10,000 Sims</span>
                    </div>

                    <div className="grid grid-cols-2 gap-2 text-xs">
                      {/* Team A Outcomes */}
                      <div className="space-y-1.5 bg-surface/60 p-2.5 rounded-lg border border-slate-800/80">
                        <span className="font-bold text-amber-400 text-[0.6875rem] block">{result.teamA} Wins</span>
                        {result.gameDistributions
                          .filter((d) => d.winner === result.teamA)
                          .map((d) => (
                            <div key={`a_${d.games}`} className="flex items-center justify-between font-mono text-[0.6875rem]">
                              <span className="text-slate-400">in {d.games} games</span>
                              <span className="font-bold text-slate-200">{d.probPct}%</span>
                            </div>
                          ))}
                      </div>

                      {/* Team B Outcomes */}
                      <div className="space-y-1.5 bg-surface/60 p-2.5 rounded-lg border border-slate-800/80">
                        <span className="font-bold text-sky-400 text-[0.6875rem] block">{result.teamB} Wins</span>
                        {result.gameDistributions
                          .filter((d) => d.winner === result.teamB)
                          .map((d) => (
                            <div key={`b_${d.games}`} className="flex items-center justify-between font-mono text-[0.6875rem]">
                              <span className="text-slate-400">in {d.games} games</span>
                              <span className="font-bold text-slate-200">{d.probPct}%</span>
                            </div>
                          ))}
                      </div>
                    </div>
                  </div>
                </div>

                {/* Right: Tactical Mismatch Radar */}
                <div className="lg:col-span-7 space-y-6">
                  {teamA && teamB && (
                    <TacticalMismatchRadar
                      teamA={result.teamA}
                      teamB={result.teamB}
                      ratingsA={teamA.tacticalRatings}
                      ratingsB={teamB.tacticalRatings}
                      tacticalEdges={result.tacticalEdges}
                    />
                  )}
                </div>
              </div>

              {/* 8-Man Playoff Rotation Shortening Breakdown */}
              <div className="bg-surface-raised/80 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
                <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-3 border-b border-slate-800 gap-2">
                  <div>
                    <h3 className="text-base font-bold text-white tracking-tight flex items-center gap-2">
                      <ShieldCheck className="w-4 h-4 text-emerald-400" />
                      <span>Postseason Rotation Contraction (8-Man Model)</span>
                    </h3>
                    <p className="text-xs text-slate-400 mt-0.5">
                      WNBA regulation 40-minute scaling: benches contract to an 8-woman rotation totaling exactly 200 player-minutes.
                    </p>
                  </div>
                  <div className="text-[0.6875rem] font-mono text-slate-400">
                    Talent Leverage: <strong className="text-amber-400">+{teamA?.top3TalentBump}</strong> ({teamACode}) vs <strong className="text-sky-400">+{teamB?.top3TalentBump}</strong> ({teamBCode})
                  </div>
                </div>

                <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                  {/* Team A Rotation */}
                  <div className="space-y-3">
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2 text-xs font-bold text-amber-400">
                        <TeamLink team={teamACode}><TeamLogo team={teamACode} size="xs" /></TeamLink>
                        <span>{teamA?.teamName} Playoff Rotation</span>
                      </div>
                      <button
                        type="button"
                        onClick={() => handleExportRotationCsv(teamA?.rotation, teamACode)}
                        title="Export CSV"
                        aria-label="Export team A rotation as CSV"
                        data-export-exclude
                        className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
                      >
                        <Download className="w-3.5 h-3.5" />
                      </button>
                    </div>

                    <div className="overflow-x-auto border border-slate-800 rounded-lg">
                      <table className="w-full text-left text-xs font-mono">
                        <thead className="bg-surface text-slate-400 border-b border-slate-800">
                          <tr>
                            <th className="px-3 py-2">Player</th>
                            <th className="px-2 py-2">Pos</th>
                            <th className="px-2 py-2 text-right">Reg MPG</th>
                            <th className="px-2 py-2 text-right text-amber-400 font-bold">Playoff MPG</th>
                            <th className="px-2 py-2 text-right">PTS</th>
                            <th className="px-2 py-2 text-right">REB</th>
                            <th className="px-2 py-2 text-right">AST</th>
                            <th className="px-2 py-2 text-center">Role</th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-slate-800/60 bg-surface-raised/60">
                          {teamA?.rotation.map((p, idx) => (
                            <tr key={idx} className="hover:bg-slate-800/40">
                              <td className="px-3 py-2 font-semibold text-slate-200 truncate max-w-[7.5rem]">
                                <PlayerName id={p.playerId} name={p.playerName} />
                              </td>
                              <td className="px-2 py-2 text-slate-400">{p.position}</td>
                              <td className="px-2 py-2 text-right text-slate-400">{p.regularMpg}</td>
                              <td className="px-2 py-2 text-right text-amber-400 font-bold">{p.playoffMpg}</td>
                              <td className="px-2 py-2 text-right text-slate-300">{p.pts}</td>
                              <td className="px-2 py-2 text-right text-slate-300">{p.reb}</td>
                              <td className="px-2 py-2 text-right text-slate-300">{p.ast}</td>
                              <td className="px-2 py-2 text-center">
                                <span
                                  className={`text-[0.6875rem] sm:text-[0.5625rem] px-1.5 py-0.5 rounded font-sans font-bold ${
                                    p.role === 'Starter'
                                      ? 'bg-amber-500/20 text-amber-300 border border-amber-500/30'
                                      : p.role === 'Sixth Man'
                                      ? 'bg-indigo-500/20 text-indigo-300 border border-indigo-500/30'
                                      : 'bg-slate-800 text-slate-400'
                                  }`}
                                >
                                  {p.role}
                                </span>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  </div>

                  {/* Team B Rotation */}
                  <div className="space-y-3">
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2 text-xs font-bold text-sky-400">
                        <TeamLink team={teamBCode}><TeamLogo team={teamBCode} size="xs" /></TeamLink>
                        <span>{teamB?.teamName} Playoff Rotation</span>
                      </div>
                      <button
                        type="button"
                        onClick={() => handleExportRotationCsv(teamB?.rotation, teamBCode)}
                        title="Export CSV"
                        aria-label="Export team B rotation as CSV"
                        data-export-exclude
                        className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
                      >
                        <Download className="w-3.5 h-3.5" />
                      </button>
                    </div>

                    <div className="overflow-x-auto border border-slate-800 rounded-lg">
                      <table className="w-full text-left text-xs font-mono">
                        <thead className="bg-surface text-slate-400 border-b border-slate-800">
                          <tr>
                            <th className="px-3 py-2">Player</th>
                            <th className="px-2 py-2">Pos</th>
                            <th className="px-2 py-2 text-right">Reg MPG</th>
                            <th className="px-2 py-2 text-right text-sky-400 font-bold">Playoff MPG</th>
                            <th className="px-2 py-2 text-right">PTS</th>
                            <th className="px-2 py-2 text-right">REB</th>
                            <th className="px-2 py-2 text-right">AST</th>
                            <th className="px-2 py-2 text-center">Role</th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-slate-800/60 bg-surface-raised/60">
                          {teamB?.rotation.map((p, idx) => (
                            <tr key={idx} className="hover:bg-slate-800/40">
                              <td className="px-3 py-2 font-semibold text-slate-200 truncate max-w-[7.5rem]">
                                <PlayerName id={p.playerId} name={p.playerName} />
                              </td>
                              <td className="px-2 py-2 text-slate-400">{p.position}</td>
                              <td className="px-2 py-2 text-right text-slate-400">{p.regularMpg}</td>
                              <td className="px-2 py-2 text-right text-sky-400 font-bold">{p.playoffMpg}</td>
                              <td className="px-2 py-2 text-right text-slate-300">{p.pts}</td>
                              <td className="px-2 py-2 text-right text-slate-300">{p.reb}</td>
                              <td className="px-2 py-2 text-right text-slate-300">{p.ast}</td>
                              <td className="px-2 py-2 text-center">
                                <span
                                  className={`text-[0.6875rem] sm:text-[0.5625rem] px-1.5 py-0.5 rounded font-sans font-bold ${
                                    p.role === 'Starter'
                                      ? 'bg-sky-500/20 text-sky-300 border border-sky-500/30'
                                      : p.role === 'Sixth Man'
                                      ? 'bg-indigo-500/20 text-indigo-300 border border-indigo-500/30'
                                      : 'bg-slate-800 text-slate-400'
                                  }`}
                                >
                                  {p.role}
                                </span>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  </div>
                </div>
              </div>
            </>
          )}
        </>
      ) : (
        /* Historical Postseason Brackets Tab */
        <div className="space-y-6">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-4 border-b border-slate-800 gap-4">
            <div>
              <h2 className="text-lg font-bold text-white tracking-tight flex items-center gap-2">
                <History className="w-5 h-5 text-amber-400" />
                <span>Historical Postseason Series Archive</span>
              </h2>
              <p className="text-xs text-slate-400 mt-0.5">
                Real playoff series outcomes and game-by-game scores from 2022 to 2025.
              </p>
            </div>

            {/* Year Selector */}
            <div className="flex items-center gap-1.5 bg-surface-raised border border-slate-800 p-1 rounded-lg">
              {bracketYears.map((yr) => (
                <button
                  key={yr}
                  onClick={() => setSelectedYear(yr)}
                  className={`px-3 py-1.5 rounded-md text-xs font-mono font-bold transition-all ${
                    selectedYear === yr
                      ? 'bg-accent-600 text-white shadow'
                      : 'text-slate-400 hover:text-white hover:bg-slate-800'
                  }`}
                >
                  {yr}
                </button>
              ))}
            </div>
          </div>

          {/* Series Cards */}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            {(catalog.historicalBrackets?.[selectedYear] || []).map((series, idx) => {
              const isExpanded = !!expandedSeries[idx];
              const isWinnerA = series.winner === series.teamA;

              return (
                <div
                  key={idx}
                  className="bg-surface-raised/90 border border-slate-800 hover:border-slate-700 rounded-xl p-5 shadow-lg space-y-4 transition-all"
                >
                  <div className="flex items-center justify-between text-xs">
                    <span className="font-mono font-bold px-2 py-0.5 rounded bg-slate-800 text-amber-400">
                      {series.round}
                    </span>
                    <span className="text-slate-400 font-mono text-[0.6875rem]">
                      {series.gamesPlayed} of {series.seriesLength} Games
                    </span>
                  </div>

                  {/* Team A vs Team B Row */}
                  <div className="grid grid-cols-12 items-center gap-2 py-2">
                    {/* Team A */}
                    <div className={`col-span-5 flex items-center gap-2 ${isWinnerA ? 'text-white' : 'text-slate-400'}`}>
                      <TeamLink team={series.teamA}><TeamLogo team={series.teamA} size="md" /></TeamLink>
                      <div className="truncate">
                        <span className="text-sm font-bold block truncate"><TeamLink team={series.teamA}>{series.teamNameA}</TeamLink></span>
                        <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono text-slate-400">{series.teamA}</span>
                      </div>
                    </div>

                    {/* Result Center */}
                    <div className="col-span-2 text-center">
                      <span className="text-xs font-bold text-slate-400 block uppercase">VS</span>
                    </div>

                    {/* Team B */}
                    <div className={`col-span-5 flex items-center gap-2 justify-end text-right ${!isWinnerA ? 'text-white' : 'text-slate-400'}`}>
                      <div className="truncate">
                        <span className="text-sm font-bold block truncate"><TeamLink team={series.teamB}>{series.teamNameB}</TeamLink></span>
                        <span className="text-[0.6875rem] sm:text-[0.625rem] font-mono text-slate-400">{series.teamB}</span>
                      </div>
                      <TeamLink team={series.teamB}><TeamLogo team={series.teamB} size="md" /></TeamLink>
                    </div>
                  </div>

                  {/* Winner Banner */}
                  <div className="flex items-center justify-between pt-2 border-t border-slate-800/80 text-xs">
                    <div className="flex items-center gap-1.5">
                      <Trophy className="w-3.5 h-3.5 text-amber-400" />
                      <span className="text-slate-400">Winner:</span>
                      <strong className="text-amber-400">{series.winnerName}</strong>
                    </div>

                    <button
                      onClick={() => toggleSeriesExpand(idx)}
                      className="text-xs text-slate-400 hover:text-white flex items-center gap-1 transition-colors"
                    >
                      <span>{isExpanded ? 'Hide Games' : 'Game Scores'}</span>
                      {isExpanded ? <ChevronDown className="w-3.5 h-3.5" /> : <ChevronRight className="w-3.5 h-3.5" />}
                    </button>
                  </div>

                  {/* Expandable Game Box Scores */}
                  {isExpanded && series.games && series.games.length > 0 && (
                    <div className="pt-3 border-t border-slate-800/60 space-y-2">
                      <div className="space-y-1.5">
                        {series.games.map((g, gIdx) => (
                          <div
                            key={gIdx}
                            className="flex items-center justify-between bg-surface px-3 py-1.5 rounded-lg border border-slate-800/60 text-xs font-mono"
                          >
                            <span className="text-slate-400 text-[0.6875rem] sm:text-[0.625rem]">Game {gIdx + 1} ({g.gameDate})</span>
                            <div className="flex items-center gap-3">
                              <span className={g.scoreA > g.scoreB ? 'text-amber-400 font-bold' : 'text-slate-400'}>
                                {g.teamA} {g.scoreA}
                              </span>
                              <span className="text-slate-400">-</span>
                              <span className={g.scoreB > g.scoreA ? 'text-sky-400 font-bold' : 'text-slate-400'}>
                                {g.teamB} {g.scoreB}
                              </span>
                            </div>
                          </div>
                        ))}
                      </div>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
};
