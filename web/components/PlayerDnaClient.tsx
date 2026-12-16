'use client';

import React, { useState, useMemo, useEffect } from 'react';
import { PlayerDnaProfile, PlayerDnaDataset } from '@/lib/types';
import { TeamLogo } from './TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { BASE_PATH } from '@/lib/basePath';
import { HowToRead } from './HowToRead';
import { MethodologyLink } from './MethodologyNotes';
import {
  Search,
  ArrowRightLeft,
  X,
  Crosshair,
} from 'lucide-react';
import { tablistKeys } from '@/lib/a11y';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES } from '@/lib/dataStamp';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { RadarChart } from '@/components/playerDetail/DnaRadarChart';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { TeamOptions } from '@/components/myTeams/NflMyTeams';

interface PlayerDnaClientProps {
  initialProfiles: PlayerDnaProfile[];
  /** Total number of profiles in the full dataset, if more than `initialProfiles` were shipped. */
  totalCount?: number;
  /** Season window the profiles were built from (config.R CURRENT_SEASON), from the data. */
  season: number;
  /** Last completed regular-season week in the data. */
  throughWeek: number;
  /** ISO timestamp the dataset was built. */
  generatedAt: string;
}

/** Build date shown on the page (UTC so server and client render the same text). */
function formatBuildDate(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleDateString('en-US', { year: 'numeric', month: 'short', day: 'numeric', timeZone: 'UTC' });
}


/** The page's one player panel (front-office#285): picking a player opens it. */
// The profile opened first: Patrick Mahomes, by GSIS id. A name is never a key (NFL_analytics#433).
const DEFAULT_PLAYER_GSIS_ID = '00-0033873';

export default function PlayerDnaClient(props: PlayerDnaClientProps) {
  return (
    <PlayerDetailProvider>
      <PlayerDnaContent {...props} />
    </PlayerDetailProvider>
  );
}

function PlayerDnaContent({ initialProfiles, totalCount, season, throughWeek, generatedAt }: PlayerDnaClientProps) {
  const panel = usePlayerDetail();
  // #134: the server only sends the first screen of rows (see app/player-dna/page.tsx). If more exist,
  // fetch the rest from the same JSON file the server read, client-side, so search/filter/compare
  // still work across the full roster without inlining ~900 KB of HTML on every page load.
  const [profiles, setProfiles] = useState<PlayerDnaProfile[]>(initialProfiles);
  const [isLoadingRest, setIsLoadingRest] = useState(
    typeof totalCount === 'number' && totalCount > initialProfiles.length
  );

  useEffect(() => {
    if (!isLoadingRest) return;
    let cancelled = false;
    fetch(`${BASE_PATH}/data/player_dna_profiles.json`)
      .then((res) => {
        if (!res.ok) throw new Error(`Failed to load play style dataset: ${res.status}`);
        return res.json() as Promise<PlayerDnaDataset>;
      })
      .then((full) => {
        if (!cancelled) setProfiles(full.profiles);
      })
      .catch(() => {
        // Keep the initial (partial) set rendered rather than blanking the page.
      })
      .finally(() => {
        if (!cancelled) setIsLoadingRest(false);
      });
    return () => {
      cancelled = true;
    };
    // Only ever needs to run once on mount.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const [searchQuery, setSearchQuery] = useState('');
  const [selectedPos, setSelectedPos] = useState<string>('ALL');
  const [selectedTeam, setSelectedTeam] = useState<string>('ALL');
  const [selectedPlayerId, setSelectedPlayerId] = useState<string>(
    initialProfiles.find((p) => p.playerId === DEFAULT_PLAYER_GSIS_ID)?.playerId || initialProfiles[0]?.playerId
  );
  const [comparePlayerId, setComparePlayerId] = useState<string | null>(null);
  const [isCompareMode, setIsCompareMode] = useState(false);

  // The open player (?player=) is the page's selected player too: it anchors the
  // manifold and is player A in compare mode.
  const activeId = panel?.activeId ?? null;
  useEffect(() => {
    if (activeId && profiles.some((p) => p.playerId === activeId)) setSelectedPlayerId(activeId);
  }, [activeId, profiles]);
  const pickPlayer = (id: string) => {
    setSelectedPlayerId(id);
    panel?.openPlayer(id);
  };

  // Unique sorted teams list
  const teams = useMemo(() => {
    return Array.from(new Set(profiles.map((p) => p.team))).sort();
  }, [profiles]);

  // Filtered players
  const filteredPlayers = useMemo(() => {
    return profiles.filter((p) => {
      const q = searchQuery.toLowerCase();
      const matchesSearch =
        p.playerName.toLowerCase().includes(q) ||
        p.team.toLowerCase().includes(q) ||
        (p.archetype ?? '').toLowerCase().includes(q);
      const matchesPos = selectedPos === 'ALL' || p.position === selectedPos;
      const matchesTeam = selectedTeam === 'ALL' || p.team === selectedTeam;
      return matchesSearch && matchesPos && matchesTeam;
    });
  }, [profiles, searchQuery, selectedPos, selectedTeam]);

  // Selected player objects
  const selectedPlayer = useMemo(() => {
    return profiles.find((p) => p.playerId === selectedPlayerId) || filteredPlayers[0] || profiles[0];
  }, [profiles, selectedPlayerId, filteredPlayers]);

  const comparePlayer = useMemo(() => {
    if (!comparePlayerId) return null;
    return profiles.find((p) => p.playerId === comparePlayerId) || null;
  }, [profiles, comparePlayerId]);

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="relative overflow-hidden p-6 rounded-2xl bg-gradient-to-r from-surface via-surface-raised to-surface border border-emerald-500/30 shadow-xl">
        <div className="relative z-10 flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex flex-wrap items-center gap-2 mb-2">
              <span className="text-xs text-slate-400 font-mono">
                {profiles.length} Empirical Skill Profiles{isLoadingRest ? ' (loading full roster…)' : ''}
              </span>
              <span className="text-xs text-slate-400 font-mono" data-testid="dna-window">
                {season} season &middot; Updated {formatBuildDate(generatedAt)}, through Week {throughWeek}
              </span>
            </div>
            <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-white font-space">
              Play Style & Similar Players
            </h1>
            <DataStamp generatedAt={generatedAt} source={DATA_SOURCES.nflverseNgs} />
            <p className="text-sm text-slate-300 max-w-3xl mt-1.5 leading-relaxed">
              Play style: skill profiles and the most similar players this season.{' '}
              <MethodologyLink href="/methodology/#player-dna" />
            </p>
          </div>

          <div className="flex items-center gap-2">
            <button
              onClick={() => {
                setIsCompareMode(!isCompareMode);
                if (isCompareMode) setComparePlayerId(null);
              }}
              className={`px-3.5 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 transition-all shadow-sm ${
                isCompareMode
                  ? 'bg-cyan-500 text-slate-950 shadow-cyan-500/30 font-bold'
                  : 'bg-slate-800 text-slate-200 hover:bg-slate-700 border border-slate-700'
              }`}
            >
              <ArrowRightLeft className="w-4 h-4" />
              {isCompareMode ? 'Exit Compare Mode' : 'Compare 2 Players'}
            </button>
          </div>
        </div>
      </div>

      <HowToRead pageKey="player-dna">
        <p>
          Each player is reduced to a vector of empirical skill traits (deep accuracy, pressure resilience, quick
          game execution, YAC over expected) measured directly from play-by-play, not scouting grades.{' '}
          <strong>Nearest comparables</strong> are found by cosine similarity &mdash; the other {season} players at
          the same position (Weeks 1&ndash;{throughWeek}) whose skill vectors point in the most similar direction,
          regardless of raw volume. A skill that could not be measured for a player shows as n/a and is never
          estimated; players with too few measured skills have no comparables. Use Compare Mode to place two players&apos; vectors side by side on the same scale.
        </p>
      </HowToRead>

      {/* Main Filter & Search Control Bar */}
      <div className="p-4 rounded-xl bg-surface-raised/80 border border-slate-800/80 shadow-sm flex flex-col md:flex-row items-stretch md:items-center justify-between gap-3">
        {/* Search Input */}
        <div className="relative flex-1 max-w-md">
          <Search className="w-4 h-4 absolute left-3 top-3 text-slate-400" />
          <input
            type="text"
            placeholder="Search player name, team, or archetype..."
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            className="w-full pl-9 pr-4 py-2 text-sm bg-slate-950 border border-slate-800 rounded-lg text-slate-100 placeholder-slate-500 focus:outline-none focus:border-emerald-500 transition-colors"
          />
        </div>

        {/* Position Filter Pills */}
        <div role="tablist" onKeyDown={tablistKeys} className="flex items-center gap-1 bg-slate-950 p-1 rounded-lg border border-slate-800/80">
          {['ALL', 'QB', 'WR', 'RB', 'TE'].map((pos) => (
            <button
              role="tab"
              aria-selected={selectedPos === pos}
              key={pos}
              onClick={() => setSelectedPos(pos)}
              className={`px-3 py-1 rounded text-xs font-semibold font-mono transition-colors ${
                selectedPos === pos
                  ? 'bg-fo-accent text-on-accent shadow-sm'
                  : 'text-slate-400 hover:text-slate-200'
              }`}
            >
              {pos}
            </button>
          ))}
        </div>

        {/* Team Dropdown */}
        <div className="flex items-center gap-2">
          <span className="text-xs text-slate-400 font-mono">Team:</span>
          <select
            value={selectedTeam}
            onChange={(e) => setSelectedTeam(e.target.value)}
            aria-label="Filter by NFL team"
            className="px-3 py-1.5 text-xs font-mono bg-slate-950 border border-slate-800 rounded-lg text-slate-200 focus:outline-none focus:border-emerald-500"
          >
            <option value="ALL">All 32 Teams</option>
            {/* My Teams (front-office#314): followed teams first. */}
            <TeamOptions
              items={teams}
              teamOf={(tm) => tm}
              renderOption={(tm) => (
                <option key={tm} value={tm}>
                  {tm}
                </option>
              )}
            />
          </select>
        </div>
      </div>

      {/* Main Grid: Left Roster Directory / Right Detailed Radar & Peer Analysis */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Player Directory (4 cols) */}
        <div className="lg:col-span-4 space-y-3">
          <div className="flex items-center justify-between text-xs font-mono text-slate-400 px-1">
            <span>Qualified players ({filteredPlayers.length})</span>
            {isCompareMode && (
              <span className="text-cyan-400 font-bold">Select comparison target</span>
            )}
          </div>

          <div className="rounded-xl border border-slate-800/80 bg-surface/50 overflow-hidden divide-y divide-slate-800/60 max-h-[720px] overflow-y-auto">
            {filteredPlayers.slice(0, 80).map((player) => {
              const isSelectedA = player.playerId === selectedPlayer?.playerId;
              const isSelectedB = player.playerId === comparePlayer?.playerId;

              return (
                <button
                  key={player.playerId}
                  type="button"
                  aria-haspopup={isCompareMode ? undefined : 'dialog'}
                  data-player-open={isCompareMode ? undefined : player.playerId}
                  onClick={() => {
                    if (isCompareMode) {
                      if (isSelectedA) return;
                      setComparePlayerId(player.playerId);
                    } else {
                      pickPlayer(player.playerId);
                    }
                  }}
                  className={`w-full text-left p-3 flex items-center justify-between transition-colors ${
                    isSelectedA
                      ? 'bg-emerald-950/40 border-l-4 border-emerald-400'
                      : isSelectedB
                      ? 'bg-cyan-950/40 border-l-4 border-cyan-400'
                      : 'hover:bg-slate-900/40'
                  }`}
                >
                  <div className="flex items-center gap-2.5 min-w-0">
                    <TeamLogo team={player.team} size="sm" />
                    <div className="min-w-0">
                      <div className="flex items-center gap-1.5">
                        <span className="font-semibold text-sm text-slate-100 truncate">
                          {player.playerName}
                        </span>
                        <span className="px-1.5 py-0.2 rounded text-[11px] sm:text-[10px] font-mono font-bold bg-slate-800 text-slate-300">
                          {player.position}
                        </span>
                      </div>
                      <p className="text-[11px] text-slate-400 truncate">{player.archetype ?? 'Insufficient data'}</p>
                    </div>
                  </div>

                  <div className="text-right flex-shrink-0 ml-2">
                    <span className="text-xs font-bold font-mono text-emerald-400 block">
                      {player.overallRating === null ? 'n/a' : player.overallRating.toFixed(1)}
                    </span>
                    <span className="text-[11px] sm:text-[10px] text-slate-500 font-mono uppercase">Rating</span>
                  </div>
                </button>
              );
            })}
          </div>
        </div>

        {/* Right Column: compare view and style manifold (8 cols); one player's card is the player panel. */}
        <div className="lg:col-span-8 space-y-6">
          {/* Comparison Banner if Player B is active */}
          {comparePlayer && (
            <div className="p-3.5 rounded-xl bg-cyan-950/30 border border-cyan-500/30 flex items-center justify-between">
              <div className="flex items-center gap-3">
                <TeamLink team={comparePlayer.team}><TeamLogo team={comparePlayer.team} size="md" /></TeamLink>
                <div>
                  <div className="flex items-center gap-2">
                    <span className="text-xs text-cyan-400 font-mono uppercase font-bold">
                      Comparing Against:
                    </span>
                    <PlayerName id={comparePlayer.playerId} name={comparePlayer.playerName} className="font-bold text-sm text-white" />
                    <span className="text-xs text-slate-400 font-mono">({comparePlayer.position} - {comparePlayer.team})</span>
                  </div>
                  <p className="text-xs text-cyan-200/80">{comparePlayer.archetype ?? 'Insufficient data'}</p>
                </div>
              </div>

              <button
                onClick={() => setComparePlayerId(null)}
                className="p-1 rounded-lg hover:bg-slate-800 text-slate-400 hover:text-white"
                title="Remove comparison"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
          )}

          {/* Compare view: both players' radars and percentiles (one player's view lives in the player panel). */}
          {comparePlayer && (
          <div className="grid grid-cols-1 md:grid-cols-2 gap-6 items-center">
            {/* SVG Radar Chart */}
            <RadarChart playerA={selectedPlayer} playerB={comparePlayer} size={320} />

            {/* Trait breakdown progress bars */}
            <div className="space-y-3.5 p-4 rounded-xl bg-slate-950/60 border border-slate-800/80">
              <div className="flex items-center justify-between border-b border-slate-800 pb-2">
                <span className="text-xs font-bold font-mono text-slate-300 uppercase tracking-wider">
                  Empirical Percentiles
                </span>
                <span className="text-[11px] font-mono text-slate-500">0 - 100 Scale</span>
              </div>

              {selectedPlayer.radarAxes.map((axis) => {
                const compVal = comparePlayer?.radarAxes.find((ax) => ax.axis === axis.axis)?.value;
                const delta =
                  compVal !== undefined && compVal !== null && axis.value !== null ? axis.value - compVal : null;

                return (
                  <div key={axis.axis} className="space-y-1">
                    <div className="flex items-center justify-between text-xs font-mono">
                      <span className="text-slate-300 font-medium">{axis.label}</span>
                      <div className="flex items-center gap-2">
                        <span className="text-emerald-400 font-bold">{axis.value === null ? 'n/a' : axis.value.toFixed(1)}</span>
                        {delta !== null && (
                          <span
                            className={`text-[11px] sm:text-[10px] font-bold ${
                              delta > 0
                                ? 'text-emerald-400'
                                : delta < 0
                                ? 'text-cyan-400'
                                : 'text-slate-400'
                            }`}
                          >
                            ({delta > 0 ? '+' : ''}
                            {delta.toFixed(1)})
                          </span>
                        )}
                      </div>
                    </div>
                    <div className="h-2 rounded-full bg-slate-800 overflow-hidden relative">
                      <div
                        className="h-full bg-emerald-500 rounded-full transition-all duration-300"
                        style={{ width: `${axis.value ?? 0}%` }}
                      />
                      {compVal !== undefined && compVal !== null && (
                        <div
                          className="h-full bg-cyan-400/80 rounded-full absolute top-0 left-0 transition-all duration-300 opacity-60"
                          style={{ width: `${compVal}%` }}
                        />
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
          )}

          {/* 2D Style Manifold Scatter Embeddings */}
          <div className="p-4 rounded-xl bg-surface-raised/60 border border-slate-800/80 space-y-3">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2">
                <Crosshair className="w-4 h-4 text-emerald-400" />
                <h2 className="text-sm font-bold text-slate-200 font-space">
                  2D Stylistic Manifold Projection
                </h2>
              </div>
              <span className="text-xs font-mono text-slate-400">
                {selectedPlayer.position === 'QB'
                  ? 'Verticality vs. Mobility'
                  : 'Explosiveness vs. Workload Volume'}
              </span>
            </div>

            <p className="text-xs text-slate-400">
              Interactive stylistic landscape. Click any node to open that player&apos;s panel with their play style radar profile. Keyboard
              and screen-reader users can pick the same players from the list.
            </p>

            <div className="relative h-64 w-full bg-slate-950 rounded-xl border border-slate-800/80 overflow-hidden flex items-center justify-center">
              {/* Axes lines */}
              <div className="absolute inset-y-0 left-1/2 w-px bg-slate-800" />
              <div className="absolute inset-x-0 top-1/2 h-px bg-slate-800" />

              {/* Quadrant labels */}
              <span className="absolute top-2 right-2 text-[11px] sm:text-[10px] font-mono text-slate-600 uppercase">
                {selectedPlayer.position === 'QB' ? 'Gunslinger / Dynamic' : 'High Volume / Explosive'}
              </span>
              <span className="absolute bottom-2 left-2 text-[11px] sm:text-[10px] font-mono text-slate-600 uppercase">
                {selectedPlayer.position === 'QB' ? 'Rhythm / Pocket' : 'Possession / Situational'}
              </span>

              {/* Scatter nodes for filtered players of this position */}
              {filteredPlayers
                .filter((p) => p.position === selectedPlayer.position && p.manifoldX !== null && p.manifoldY !== null)
                .slice(0, 70)
                .map((p) => {
                  const isPrimary = p.playerId === selectedPlayer.playerId;
                  const isCompare = p.playerId === comparePlayer?.playerId;

                  // Map manifold coordinates [-50, 50] to [5%, 95%]
                  const left = Math.max(5, Math.min(95, 50 + ((p.manifoldX ?? 0) * 0.8)));
                  const top = Math.max(5, Math.min(95, 50 - ((p.manifoldY ?? 0) * 0.8)));

                  // Mouse-only shortcut: nearby players overlap here, so these dots can't meet the 24px
                  // target-size rule. The player list above offers the same selection to keyboard and
                  // screen-reader users (WCAG 2.5.8's "equivalent control" exception), so the dots are
                  // kept out of the tab order and the accessibility tree.
                  return (
                    <div
                      key={p.playerId}
                      aria-hidden="true"
                      onClick={() => {
                        if (isCompareMode) {
                          if (p.playerId !== selectedPlayer.playerId) setComparePlayerId(p.playerId);
                        } else {
                          pickPlayer(p.playerId);
                        }
                      }}
                      title={`${p.playerName} (${p.team}) - ${p.archetype ?? 'Insufficient data'}`}
                      style={{ left: `${left}%`, top: `${top}%` }}
                      data-player-id={p.playerId}
                      className={`group absolute -translate-x-1/2 -translate-y-1/2 w-6 h-6 rounded-full flex items-center justify-center cursor-pointer ${
                        isPrimary || isCompare ? 'z-20' : 'z-10'
                      }`}
                    >
                      <span
                        aria-hidden="true"
                        className={`block rounded-full transition-transform group-hover:scale-150 ${
                          isPrimary
                            ? 'w-4 h-4 bg-emerald-400 ring-4 ring-emerald-500/40 shadow-[0_0_10px_#10b981]'
                            : isCompare
                            ? 'w-4 h-4 bg-cyan-400 ring-4 ring-cyan-500/40 shadow-[0_0_10px_#06b6d4]'
                            : 'w-2 h-2 bg-slate-600 group-hover:bg-slate-300'
                        }`}
                      />
                    </div>
                  );
                })}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
