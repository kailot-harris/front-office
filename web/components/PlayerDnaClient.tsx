'use client';

import React, { useState } from 'react';
import { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import { DnaManifoldScatter } from './DnaManifoldScatter';
import { Search, Dna, ChevronRight } from 'lucide-react';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import type { RapmSeasonWindow } from '@/lib/seasonWindow';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';

interface PlayerDnaClientProps {
  initialProfiles: PlayerDnaProfile[];
  /** Season label and last-game date read from the published JSON; null when the file is unreadable. */
  seasonWindow: RapmSeasonWindow | null;
}

/** The DNA page mounts the shared player panel; picking a player opens it (front-office#285). */
export const PlayerDnaClient: React.FC<PlayerDnaClientProps> = (props) => (
  <PlayerDetailProvider>
    <PlayerDnaContent {...props} />
  </PlayerDetailProvider>
);

const PlayerDnaContent: React.FC<PlayerDnaClientProps> = ({ initialProfiles, seasonWindow }) => {
  const [searchQuery, setSearchQuery] = useState('');
  // The selected player is the one open in the player panel (?player=<id>); its DNA card lives there.
  const panel = usePlayerDetail();
  const activeId = panel?.activeId ?? null;
  const selectedPlayer = initialProfiles.find((p) => p.playerId === activeId) ?? null;
  const openPlayer = (p: PlayerDnaProfile) => panel?.openPlayer(p.playerId);
  const [selectedPosFilter, setSelectedPosFilter] = useState<string>('ALL');

  const filteredPlayers = initialProfiles.filter((p) => {
    const matchesSearch =
      p.playerName.toLowerCase().includes(searchQuery.toLowerCase()) ||
      p.team.toLowerCase().includes(searchQuery.toLowerCase()) ||
      (p.archetype ?? '').toLowerCase().includes(searchQuery.toLowerCase());
    const matchesPos = selectedPosFilter === 'ALL' || p.position === selectedPosFilter;
    return matchesSearch && matchesPos;
  });

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 p-5 rounded-2xl bg-gradient-to-r from-zinc-900 via-sky-950/20 to-zinc-900 border border-sky-900/30">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-sky-500/10 text-sky-400 border border-sky-500/20 flex items-center gap-1">
              <Dna className="w-3.5 h-3.5" /> High-Dimensional Player DNA
            </span>
            <span className="text-xs text-zinc-500 font-mono">15-D Manifold Embedding</span>
            {seasonWindow && (
              <SeasonSourceBadge
                season={seasonWindow.season}
                kind="observed"
                label={`Games through ${seasonWindow.throughDate} · season`}
                title={`Computed from ${seasonWindow.season} games played through ${seasonWindow.throughDate}`}
              />
            )}
          </div>
          <h1 className="text-2xl font-bold tracking-tight text-zinc-100">
            Player DNA & Nearest Current-Season Comparables
          </h1>
          <DataFreshness generatedAt={seasonWindow?.generatedAt} source={DATA_SOURCES.playerDna} className="mt-1" />
          <p className="text-sm text-zinc-400 max-w-2xl mt-1">
            Player DNA: playing style and the most similar players this season.{' '}
            <MethodologyLink href="/methodology/#player-dna" />
          </p>
        </div>
      </div>

      <HowToReadDisclosure pageKey="player-dna">
        Each player&rsquo;s 15-D skill vector is projected onto a shared <GlossaryTerm term="manifold" /> and
        matched by cosine similarity to find the {seasonWindow?.season ?? 'current-season'} peers with the closest stylistic
        fingerprint, not necessarily the closest box-score stats.
      </HowToReadDisclosure>

      {/* Main Grid: Left Directory / Right Focus Profile */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Search & Player Roster (4 cols) */}
        <div className="lg:col-span-4 space-y-4">
          <div className="p-4 rounded-xl bg-zinc-900/50 border border-zinc-800 space-y-3">
            <div className="relative">
              <Search className="w-4 h-4 absolute left-3 top-3 text-zinc-400" />
              <input
                type="text"
                placeholder="Search player, team, or archetype..."
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                className="w-full pl-9 pr-3 py-2 text-sm bg-zinc-950 border border-zinc-800 rounded-lg text-zinc-200 placeholder-zinc-500 focus:outline-none focus:border-sky-500 transition-colors"
              />
            </div>

            {/* Position filter buttons */}
            <div className="flex items-center gap-1.5">
              {['ALL', 'G', 'F', 'C'].map((pos) => (
                <button
                  key={pos}
                  onClick={() => setSelectedPosFilter(pos)}
                  className={`flex-1 py-1 text-xs font-semibold rounded-md transition-colors ${
                    selectedPosFilter === pos
                      ? 'bg-accent-600 text-white shadow-sm'
                      : 'bg-zinc-800/80 text-zinc-400 hover:text-zinc-200 hover:bg-zinc-800'
                  }`}
                >
                  {pos === 'ALL' ? 'All Roles' : pos}
                </button>
              ))}
            </div>
          </div>

          {/* Player Scroll List */}
          <div className="rounded-xl border border-zinc-800 bg-zinc-900/30 overflow-hidden divide-y divide-zinc-800/60 max-h-[620px] overflow-y-auto">
            {filteredPlayers.slice(0, 50).map((player) => {
              const isSelected = player.playerId === activeId;
              return (
                <button
                  type="button"
                  key={player.playerId}
                  onClick={() => openPlayer(player)}
                  aria-haspopup="dialog"
                  data-player-open={player.playerId}
                  className={`w-full text-left p-3 flex items-center justify-between transition-colors ${
                    isSelected
                      ? 'bg-sky-950/40 border-l-4 border-l-sky-500 text-zinc-100'
                      : 'hover:bg-zinc-800/40 text-zinc-300'
                  }`}
                >
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="font-semibold text-sm">{player.playerName}</span>
                      <span className="text-[11px] sm:text-[10px] font-mono px-1.5 py-0.5 rounded bg-zinc-800 text-zinc-400">
                        {player.team} · {player.position}
                      </span>
                    </div>
                    <div className="text-xs text-zinc-400 truncate max-w-[210px] mt-0.5">
                      {player.archetype ?? 'Insufficient data'}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <div className="text-right">
                      <div className="text-xs font-bold text-sky-400">{player.overallRating ?? '—'}</div>
                      <div className="text-[11px] sm:text-[9px] text-zinc-500 uppercase">Rating</div>
                    </div>
                    <ChevronRight className="w-4 h-4 text-zinc-500" />
                  </div>
                </button>
              );
            })}
          </div>
        </div>

        {/* Right Column: league manifold (8 cols). The selected player's DNA card is in the player panel. */}
        <div className="lg:col-span-8 space-y-5">
          {/* 2D Manifold Scatter */}
          <DnaManifoldScatter
            players={initialProfiles}
            selectedPlayer={selectedPlayer}
            onSelectPlayer={openPlayer}
          />
        </div>
      </div>
    </div>
  );
};
