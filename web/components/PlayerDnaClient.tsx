'use client';

import React, { useState, useEffect } from 'react';
import { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import { DnaManifoldScatter } from './DnaManifoldScatter';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { BASE_PATH } from '@/lib/basePath';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { Search, Dna, ChevronRight, Loader2 } from 'lucide-react';

interface PlayerDnaClientProps {
  initialProfiles: PlayerDnaProfile[];
  // Issue #134: total row count across the full dataset, so the UI can show
  // "loading the rest" state while only `initialProfiles` (the first screen)
  // has been embedded in the static HTML.
  totalProfileCount?: number;
}

/**
 * Picking a player opens the shared player panel (front-office#285); the panel now
 * holds the selected-player dossier this page used to show on the right.
 */
export const PlayerDnaClient: React.FC<PlayerDnaClientProps> = (props) => (
  <PlayerDetailProvider>
    <PlayerDnaContent {...props} />
  </PlayerDetailProvider>
);

const PlayerDnaContent: React.FC<PlayerDnaClientProps> = ({ initialProfiles, totalProfileCount }) => {
  const panel = usePlayerDetail();
  // Issue #134: `profiles` starts as just the first-screen slice embedded in
  // the static HTML and is swapped for the full dataset once it's fetched
  // client-side, rather than serializing every player's DNA profile into
  // the page itself (that inflated this route's generated HTML to ~608 KB).
  const [profiles, setProfiles] = useState<PlayerDnaProfile[]>(initialProfiles);
  const [isLoadingFull, setIsLoadingFull] = useState(
    Boolean(totalProfileCount && totalProfileCount > initialProfiles.length)
  );

  useEffect(() => {
    if (!totalProfileCount || totalProfileCount <= initialProfiles.length) return;
    let cancelled = false;
    fetch(`${BASE_PATH}/data/player_dna_profiles.json`)
      .then((res) => (res.ok ? res.json() : Promise.reject(new Error(`HTTP ${res.status}`))))
      .then((full: PlayerDnaProfile[]) => {
        if (!cancelled && Array.isArray(full) && full.length > 0) {
          setProfiles(full);
        }
      })
      .catch((err) => console.error('Failed to fetch full player DNA dataset:', err))
      .finally(() => {
        if (!cancelled) setIsLoadingFull(false);
      });
    return () => {
      cancelled = true;
    };
    // Only ever re-fetch if the initial screen itself changes (it doesn't in practice).
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const [searchQuery, setSearchQuery] = useState('');
  const [selectedPosFilter, setSelectedPosFilter] = useState<string>('ALL');
  const activeId = panel?.activeId ?? null;
  const selectedPlayer = activeId ? profiles.find((p) => p.playerId === activeId) ?? null : null;
  const openPlayer = (p: PlayerDnaProfile) => panel?.openPlayer(p.playerId);

  const filteredPlayers = profiles.filter((p) => {
    const matchesSearch =
      p.playerName.toLowerCase().includes(searchQuery.toLowerCase()) ||
      p.team.toLowerCase().includes(searchQuery.toLowerCase()) ||
      p.archetype.toLowerCase().includes(searchQuery.toLowerCase());
    const matchesPos = selectedPosFilter === 'ALL' || p.position === selectedPosFilter;
    return matchesSearch && matchesPos;
  });

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 p-5 rounded-2xl bg-gradient-to-r from-slate-900 via-indigo-950/40 to-slate-900 border border-slate-800 shadow-xl">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-indigo-500/10 text-indigo-400 border border-indigo-500/20 flex items-center gap-1">
              <Dna className="w-3.5 h-3.5" /> High-Dimensional Player DNA
            </span>
            <span className="text-xs text-slate-400 font-mono">12-D Manifold Embedding</span>
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-white">
            Player DNA & Skill Fingerprints
          </h1>
          <p className="text-sm text-slate-300 max-w-2xl mt-1">
            Player DNA: skill profiles and the most similar current players.{' '}
            <MethodologyLink href="/methodology/#player-dna" />
          </p>
          <div className="mt-2">
            <HowToRead pageKey="player-dna">
              Search, then tap a player&apos;s name (or a dot on the map) to open their profile: the
              12-dimensional skill fingerprint, projected stats, and the current-roster peers most
              stylistically similar to them.
            </HowToRead>
          </div>
        </div>
      </div>

      {/* Main Grid: Left Directory / Right Manifold Map */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Search & Player Roster (4 cols) */}
        <div className="lg:col-span-4 space-y-4">
          <div className="p-4 rounded-xl bg-surface-raised/50 border border-slate-800 space-y-3">
            <div className="relative">
              <Search className="w-4 h-4 absolute left-3 top-3 text-slate-400" />
              <input
                type="text"
                placeholder="Search player, team, or archetype..."
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                className="w-full pl-9 pr-3 py-2 text-sm bg-surface border border-slate-800 rounded-lg text-slate-200 placeholder-slate-500 focus:outline-none focus:border-indigo-500 transition-colors"
              />
            </div>

            <div role="status" aria-live="polite">
            {isLoadingFull && (
              <div className="flex items-center gap-1.5 text-[11px] sm:text-[10px] text-slate-400 font-mono">
                <Loader2 className="w-3 h-3 animate-spin" />
                <span>
                  Loading full roster ({initialProfiles.length} of {totalProfileCount} shown)...
                </span>
              </div>
            )}
            </div>

            {/* Position Filter Buttons */}
            <div className="flex items-center gap-1.5">
              {['ALL', 'G', 'F', 'C'].map((pos) => (
                <button
                  key={pos}
                  onClick={() => setSelectedPosFilter(pos)}
                  className={`px-3 py-1 text-xs rounded-md font-medium transition-colors ${
                    selectedPosFilter === pos
                      ? 'bg-accent-600 text-white'
                      : 'bg-surface text-slate-400 hover:text-slate-200 border border-slate-800'
                  }`}
                >
                  {pos === 'ALL' ? 'All Positions' : pos}
                </button>
              ))}
            </div>
          </div>

          {/* Player Cards List */}
          <div className="space-y-2 max-h-[600px] overflow-y-auto pr-1" tabIndex={0} role="region" aria-label="Player list">
            {filteredPlayers.map((player) => {
              const isSelected = player.playerId === activeId;
              return (
                <div
                  key={player.playerId}
                  onClick={() => openPlayer(player)}
                  className={`p-3 rounded-xl border transition-all cursor-pointer flex items-center justify-between gap-3 ${
                    isSelected
                      ? 'bg-accent-950/30 border-accent-500/50 shadow-md shadow-accent-500/10'
                      : 'bg-surface-raised/40 border-slate-800/80 hover:border-slate-700'
                  }`}
                >
                  <div className="flex items-center gap-3">
                    <TeamLink team={player.team}><TeamLogo team={player.team} size="sm" /></TeamLink>
                    <div>
                      <div className="flex items-center gap-1.5">
                        <PlayerName id={player.playerId} name={player.playerName} className="text-sm font-bold text-slate-100" />
                        <span className="text-[11px] sm:text-[10px] font-mono px-1.5 py-0.2 rounded bg-slate-800 text-slate-400">
                          {player.position}
                        </span>
                      </div>
                      <div className="text-[11px] text-slate-400 truncate max-w-[180px]">
                        {player.archetype}
                      </div>
                    </div>
                  </div>

                  <div className="flex items-center gap-2 text-right">
                    <div>
                      <div className="text-[11px] sm:text-[10px] text-slate-400">Overall</div>
                      <div className="text-xs font-mono font-bold text-indigo-400">
                        {player.overallRating}
                      </div>
                    </div>
                    <ChevronRight
                      className={`w-4 h-4 text-slate-400 transition-transform ${
                        isSelected ? 'text-accent-400 translate-x-0.5' : ''
                      }`}
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Right Column: manifold map (8 cols); the dossier is the player panel */}
        <div className="lg:col-span-8 space-y-6">
          {/* Manifold Scatter Plot Section */}
          <DnaManifoldScatter
            players={filteredPlayers}
            selectedPlayer={selectedPlayer}
            onSelectPlayer={openPlayer}
          />
        </div>
      </div>
    </div>
  );
};
