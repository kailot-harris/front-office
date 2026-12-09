'use client';

import React, { useState } from 'react';
import { DefensiveProfile } from '@/lib/defenseTypes';
import { dRapmMeta, dRapmColorClass } from '@/lib/defenseTypes';
import { VersatilityScatter } from './VersatilityScatter';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { Shield, Search, ChevronRight } from 'lucide-react';

interface DefenseClientProps {
  initialProfiles: DefensiveProfile[];
}

/** Picking a defender opens the shared player panel (front-office#285). */
export const DefenseClient: React.FC<DefenseClientProps> = (props) => (
  <PlayerDetailProvider>
    <DefenseContent {...props} />
  </PlayerDetailProvider>
);

const DefenseContent: React.FC<DefenseClientProps> = ({ initialProfiles }) => {
  const panel = usePlayerDetail();
  const [searchQuery, setSearchQuery] = useState('');
  const activeId = panel?.activeId ?? null;
  const selectedProfile = activeId ? initialProfiles.find((p) => p.playerId === activeId) ?? null : null;
  const openProfile = (p: DefensiveProfile) => panel?.openPlayer(p.playerId);
  const [selectedRoleFilter, setSelectedRoleFilter] = useState<string>('ALL');
  const [sortKey, setSortKey] = useState<'versatilityScore' | 'rimDfgDelta' | 'dRapm'>('versatilityScore');

  const filteredProfiles = initialProfiles
    .filter((p) => {
      const matchesSearch =
        p.playerName.toLowerCase().includes(searchQuery.toLowerCase()) ||
        p.team.toLowerCase().includes(searchQuery.toLowerCase()) ||
        p.defensiveRole.toLowerCase().includes(searchQuery.toLowerCase());
      const matchesRole =
        selectedRoleFilter === 'ALL' ||
        (selectedRoleFilter === 'ANCHOR' && p.position === 'C') ||
        (selectedRoleFilter === 'WING' && p.position === 'F') ||
        (selectedRoleFilter === 'POA' && p.position === 'G');
      return matchesSearch && matchesRole;
    })
    .sort((a, b) => {
      if (sortKey === 'rimDfgDelta') return a.rimDfgDelta - b.rimDfgDelta; // Lower (more negative) is better
      if (sortKey === 'dRapm') {
        // dRapm is zero-centred (0 = league average), so plain descending order is
        // correct — but a heuristic estimate is not on the same scale as a fitted
        // dRAPM, so never interleave the two: rank all fitted values first.
        const aReal = a.dRapmSource !== 'heuristic_fallback';
        const bReal = b.dRapmSource !== 'heuristic_fallback';
        if (aReal !== bReal) return aReal ? -1 : 1;
        return b.dRapm - a.dRapm;
      }
      return b[sortKey] - a[sortKey];
    });

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 p-5 rounded-2xl bg-gradient-to-r from-slate-900 via-indigo-950/30 to-slate-900 border border-slate-800 shadow-xl">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-indigo-500/10 text-indigo-400 border border-indigo-500/20 flex items-center gap-1">
              <Shield className="w-3.5 h-3.5" /> Positional Versatility & Coverage Matrix
            </span>
            <span className="text-xs text-slate-400 font-mono">Shannon Entropy (H<sub>v</sub>) & Tracking Shares</span>
          </div>
          <h1 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-white">
            Defensive Versatility & Rim Protection Architecture
          </h1>
          <p className="text-sm text-slate-300 max-w-2xl mt-1">
            Defense: switching, rim protection and defensive rating.{' '}
            <MethodologyLink href="/defense/methodology/" />
          </p>
          <div className="mt-2">
            <HowToRead pageKey="defense">
              Switch entropy (H<sub>v</sub>) measures how evenly a player&apos;s defensive matchups
              spread across positions 1 through 5 — higher means a true switch-everything
              defender, lower means a specialist who mostly guards one spot. Defensive{' '}
              <GlossaryTerm termKey="rapm" /> is the same ridge-regression approach as offensive
              RAPM, just fit to defensive point prevention instead of scoring, so it carries the
              same 0-is-average scale. Sort by rim field-goal suppression (more negative is
              stronger) to find the best rim protectors, then click a name or a dot to open that
              defender&apos;s full profile.
            </HowToRead>
          </div>
        </div>
      </div>

      {/* Main Grid: Left Roster / Right Profile View */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Search & Leaderboard (4 cols) */}
        <div className="lg:col-span-4 space-y-4">
          <div className="p-4 rounded-xl bg-surface-raised/50 border border-slate-800 space-y-3">
            <div className="relative">
              <Search className="w-4 h-4 absolute left-3 top-3 text-slate-400" />
              <input
                type="text"
                placeholder="Search defender, team, role..."
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                className="w-full pl-9 pr-3 py-2 text-sm bg-surface border border-slate-800 rounded-lg text-slate-200 placeholder-slate-500 focus:outline-none focus:border-indigo-500 transition-colors"
              />
            </div>

            {/* Role Filter Buttons */}
            <div className="flex items-center gap-1.5 flex-wrap">
              {[
                { label: 'All Tiers', val: 'ALL' },
                { label: 'Anchors (C)', val: 'ANCHOR' },
                { label: 'Wings (F)', val: 'WING' },
                { label: 'POA Guards (G)', val: 'POA' },
              ].map((rf) => (
                <button
                  key={rf.val}
                  onClick={() => setSelectedRoleFilter(rf.val)}
                  className={`px-2.5 py-1 text-xs rounded-md font-medium transition-colors ${
                    selectedRoleFilter === rf.val
                      ? 'bg-accent-600 text-white'
                      : 'bg-surface text-slate-400 hover:text-slate-200 border border-slate-800'
                  }`}
                >
                  {rf.label}
                </button>
              ))}
            </div>

            {/* Sort Key Selector */}
            <div className="flex items-center justify-between text-xs text-slate-400 pt-1 border-t border-slate-800/80">
              <span>Sort leaderboard by:</span>
              <select
                aria-label="Sort leaderboard by"
                value={sortKey}
                onChange={(e) =>
                  setSortKey(
                    e.target.value as 'versatilityScore' | 'rimDfgDelta' | 'dRapm'
                  )
                }
                className="bg-surface border border-slate-800 rounded px-2 py-0.5 text-xs text-slate-200 focus:outline-none focus:border-indigo-500"
              >
                <option value="versatilityScore">Versatility Score (H_v)</option>
                <option value="rimDfgDelta">Rim DFG% Delta (Low is Best)</option>
                <option value="dRapm">Defensive Rating (dRAPM, est. where unmatched)</option>
              </select>
            </div>
          </div>

          {/* Defenders List */}
          <div className="space-y-2 max-h-[640px] overflow-y-auto pr-1" tabIndex={0} role="region" aria-label="Defender leaderboard">
            {filteredProfiles.map((p) => {
              const isSelected = p.playerId === activeId;
              return (
                <div
                  key={p.playerId}
                  onClick={() => openProfile(p)}
                  className={`p-3 rounded-xl border transition-all cursor-pointer flex items-center justify-between gap-3 ${
                    isSelected
                      ? 'bg-accent-950/30 border-accent-500/50 shadow-md shadow-accent-500/10'
                      : 'bg-surface-raised/40 border-slate-800/80 hover:border-slate-700'
                  }`}
                >
                  <div className="flex items-center gap-3">
                    <TeamLink team={p.team}><TeamLogo team={p.team} size="sm" /></TeamLink>
                    <div>
                      <div className="flex items-center gap-1.5">
                        <PlayerName id={p.playerId} name={p.playerName} className="text-sm font-bold text-slate-100" />
                        <span className="text-[11px] sm:text-[10px] font-mono px-1.5 py-0.2 rounded bg-slate-800 text-slate-400">
                          {p.position}
                        </span>
                      </div>
                      <div className="text-[11px] text-slate-400 truncate max-w-[180px]">
                        {p.defensiveRole}
                      </div>
                    </div>
                  </div>

                  <div className="flex items-center gap-2 text-right">
                    <div>
                      <div className="text-[11px] sm:text-[10px] text-slate-400">
                        {sortKey === 'rimDfgDelta'
                          ? 'Rim Δ'
                          : sortKey === 'dRapm'
                          ? dRapmMeta(p).badge
                          : 'H_vers'}
                      </div>
                      <div
                        className={`text-xs font-mono font-bold ${
                          sortKey === 'dRapm'
                            ? dRapmColorClass(p)
                            : sortKey === 'rimDfgDelta' && p.rimDfgDelta <= -5
                            ? 'text-emerald-400'
                            : 'text-indigo-400'
                        }`}
                      >
                        {sortKey === 'rimDfgDelta'
                          ? `${p.rimDfgDelta}%`
                          : sortKey === 'dRapm'
                          ? `${p.dRapm > 0 ? '+' : ''}${p.dRapm.toFixed(2)}`
                          : p.versatilityScore}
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

        {/* Right Column: scatter (8 cols); the dossier is the player panel's Defense section */}
        <div className="lg:col-span-8 space-y-6">
          {/* Versatility vs Rim Scatter Explorer */}
          <VersatilityScatter
            profiles={filteredProfiles}
            selectedProfile={selectedProfile}
            onSelectProfile={openProfile}
          />
        </div>
      </div>
    </div>
  );
};
