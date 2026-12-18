'use client';

import React, { useEffect, useState } from 'react';
import { DefensiveProfile, compareGated, gatedDefenseValue } from '@/lib/defenseTypes';
import { VersatilityScatter } from './VersatilityScatter';
import { Search, ChevronRight, ArrowUpDown } from 'lucide-react';
import { PlayerDetailProvider, usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import type { RapmSeasonWindow } from '@/lib/seasonWindow';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { TeamShotDefencePanel } from '@/components/teamShotDefence/TeamShotDefencePanel';
import type { TeamShotDefenceFile, TeamShotDefenceIndex } from '@/lib/teamShotDefenceTypes';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import { ScoreViewProvider, StaticScoreText, useScoreView } from '@/components/fo-shared/ScoreViewContext';
import { PageScoreControls } from '@/components/PageScoreControls';
import { DEFENSE_SCORE_STATS, findPageStat, pageStatScore } from '@/lib/standardScoreDisplay';

interface DefenseClientProps {
  initialProfiles: DefensiveProfile[];
  /** Season label and last-game date read from the published JSON; null when the file is unreadable. */
  seasonWindow: RapmSeasonWindow | null;
  /** Team defensive shot chart (front-office#337); null when its files are unreadable. */
  teamShotIndex?: TeamShotDefenceIndex | null;
  teamShotTeams?: Record<string, TeamShotDefenceFile>;
  /** defensive_metrics.json's ZS-1 block (front-office#383); null shows raw values only. */
  standardScores?: StandardScoresBlock | null;
}

type DefenseView = 'defenders' | 'team-shots';
const DEFENSE_VIEWS: { id: DefenseView; label: string }[] = [
  { id: 'defenders', label: 'Defenders' },
  { id: 'team-shots', label: 'Team shot defense' },
];

const plain = (v: number | null) => (v == null ? 'N/A' : `${v}`);

/**
 * The Defense page mounts the shared player panel; picking a defender opens it (front-office#285).
 * The score view (Raw / Percentile / z-score, front-office#383) wraps both, so the panel follows it.
 */
export const DefenseClient: React.FC<DefenseClientProps> = (props) => (
  <ScoreViewProvider>
    <PlayerDetailProvider>
      <DefenseContent {...props} />
    </PlayerDetailProvider>
  </ScoreViewProvider>
);

const DefenseContent: React.FC<DefenseClientProps> = ({
  initialProfiles,
  seasonWindow,
  teamShotIndex = null,
  teamShotTeams = {},
  standardScores = null,
}) => {
  const { view: scoreView } = useScoreView();
  // The page's own tab set: the existing defender view, and the team shot chart (front-office#337).
  const [view, setView] = useState<DefenseView>('defenders');
  const [initialTeam, setInitialTeam] = useState<string | undefined>(undefined);
  useEffect(() => {
    const q = new URLSearchParams(window.location.search);
    if (q.get('view') === 'team-shots') setView('team-shots');
    const t = q.get('team');
    if (t) setInitialTeam(t.toUpperCase());
  }, []);
  const chooseView = (v: DefenseView) => {
    setView(v);
    const url = new URL(window.location.href);
    if (v === 'team-shots') url.searchParams.set('view', v);
    else url.searchParams.delete('view');
    window.history.replaceState(null, '', url.toString());
  };
  const [searchQuery, setSearchQuery] = useState('');
  // The selected defender is the one open in the player panel (?player=<id>); the card lives there.
  const panel = usePlayerDetail();
  const activeId = panel?.activeId ?? null;
  const selectedProfile = initialProfiles.find((p) => p.playerId === activeId) ?? null;
  const openPlayer = (p: DefensiveProfile) => panel?.openPlayer(p.playerId);
  const [selectedRoleFilter, setSelectedRoleFilter] = useState<string>('ALL');
  const [sortKey, setSortKey] = useState<'versatilityScore' | 'rimDeterrenceIndex' | 'dRapm'>('versatilityScore');

  // Read from the payload, never typed: the season of the D-RAPM fit.
  const rapmLabel = seasonWindow ? `dRAPM: ${seasonWindow.rapmSeason} fit` : null;

  const filteredProfiles = initialProfiles
    .filter((p) => {
      const matchesSearch =
        p.playerName.toLowerCase().includes(searchQuery.toLowerCase()) ||
        p.team.toLowerCase().includes(searchQuery.toLowerCase()) ||
        (p.defensiveRole ?? '').toLowerCase().includes(searchQuery.toLowerCase());
      const matchesRole =
        selectedRoleFilter === 'ALL' ||
        (selectedRoleFilter === 'ANCHOR' && p.position === 'C') ||
        (selectedRoleFilter === 'WING' && p.position === 'F') ||
        (selectedRoleFilter === 'POA' && p.position === 'G');
      return matchesSearch && matchesRole;
    })
    .sort((a, b) => {
      // Rim shift and D-RAPM follow the reliability rule: ranked rows by value, then
      // early reads (unranked, by sample), then hidden rows (front-office#336).
      if (sortKey === 'rimDeterrenceIndex') {
        // Most negative first: the smallest share of opponent shots at the rim while on the floor.
        return compareGated(gatedDefenseValue(a, sortKey), gatedDefenseValue(b, sortKey), true);
      }
      if (sortKey === 'dRapm') return compareGated(gatedDefenseValue(a, sortKey), gatedDefenseValue(b, sortKey), false);
      // Null (unobserved) rows always sort last.
      const av = a[sortKey];
      const bv = b[sortKey];
      if (av == null && bv == null) return 0;
      if (av == null) return 1;
      if (bv == null) return -1;
      return bv - av;
    });

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 p-5 rounded-2xl bg-gradient-to-r from-zinc-900 via-emerald-950/20 to-zinc-900 border border-emerald-900/30">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="text-xs text-zinc-500 font-mono">Shannon Entropy (H<sub>v</sub>) & Tracking Shares</span>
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
            Defensive Versatility & Rim Protection Architecture
          </h1>
          <DataFreshness generatedAt={seasonWindow?.generatedAt} source={DATA_SOURCES.defense} className="mt-1" />
          <p className="text-sm text-zinc-400 max-w-2xl mt-1">
            Defense: matchups, switching and rim protection.{' '}
            <MethodologyLink href="/defense/methodology/" />
          </p>
        </div>
      </div>

      <div role="tablist" aria-label="Defense views" className="flex gap-1 border-b border-slate-800" data-testid="defense-view-tabs">
        {DEFENSE_VIEWS.map((v) => (
          <button
            key={v.id}
            type="button"
            role="tab"
            id={`defense-tab-${v.id}`}
            aria-selected={view === v.id}
            aria-controls={`defense-panel-${v.id}`}
            data-testid={`defense-tab-${v.id}`}
            onClick={() => chooseView(v.id)}
            className={`px-4 py-2 text-sm font-semibold border-b-2 -mb-px ${
              view === v.id ? 'border-emerald-500 text-slate-100' : 'border-transparent text-slate-300 hover:text-slate-100'
            }`}
          >
            {v.label}
          </button>
        ))}
      </div>

      {view === 'team-shots' ? (
        <div role="tabpanel" id="defense-panel-team-shots" aria-labelledby="defense-tab-team-shots">
          <TeamShotDefencePanel index={teamShotIndex} teams={teamShotTeams} initialTeam={initialTeam} key={initialTeam ?? 'default'} />
        </div>
      ) : (
      <div role="tabpanel" id="defense-panel-defenders" aria-labelledby="defense-tab-defenders" className="space-y-6">
      <HowToReadDisclosure pageKey="defense">
        Switch <GlossaryTerm term="entropy" /> (H<sub>v</sub>) measures how spread a player&rsquo;s
        defensive assignments are across positions 1 through 5; a true switch defender has high
        entropy, while a specialist concentrated on one assignment has low entropy. D-RAPM is the
        defensive half of <GlossaryTerm term="RAPM" />. The rim shot share shift is the share of
        opponent shots taken at the rim while the player is on the floor minus the share while he
        is off it, in the same games, in percentage points (negative: fewer of the opponents&rsquo;
        shots came at the rim while he was on the floor). It describes what happened against this
        defense, not why. Both follow the reliability rule: a number that is not yet stable enough
        reads &ldquo;Not enough data yet this season&rdquo;.
      </HowToReadDisclosure>

      <PageScoreControls
        stats={DEFENSE_SCORE_STATS}
        block={standardScores}
        testId="defense-score-controls"
        methodologyHref="/defense/methodology/#standard-scores"
      />

      {/* Main Grid: Left Roster / Right Profile View */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Search & Leaderboard (4 cols) */}
        <div className="lg:col-span-4 space-y-4">
          <div className="p-4 rounded-xl bg-zinc-900/50 border border-zinc-800 space-y-3">
            <div className="relative">
              <Search className="w-4 h-4 absolute left-3 top-3 text-zinc-400" />
              <input
                type="text"
                placeholder="Search defender, team, role..."
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                className="w-full pl-9 pr-3 py-2 text-sm bg-zinc-950 border border-zinc-800 rounded-lg text-zinc-200 placeholder-zinc-500 focus:outline-none focus:border-emerald-500 transition-colors"
              />
            </div>

            {/* Role Filter Buttons */}
            <div className="flex items-center gap-1.5">
              {[
                { label: 'All Tiers', val: 'ALL' },
                { label: 'Anchors (C)', val: 'ANCHOR' },
                { label: 'Wings (F)', val: 'WING' },
                { label: 'POA (G)', val: 'POA' },
              ].map((tab) => (
                <button
                  key={tab.val}
                  onClick={() => setSelectedRoleFilter(tab.val)}
                  className={`flex-1 py-1 text-xs font-semibold rounded-md transition-colors ${
                    selectedRoleFilter === tab.val
                      ? 'bg-accent-600 text-white shadow-sm'
                      : 'bg-zinc-800/80 text-zinc-400 hover:text-zinc-200 hover:bg-zinc-800'
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            {/* Sort Options */}
            <div className="flex items-center justify-between text-xs text-zinc-400 pt-1">
              <span className="flex items-center gap-1">
                <ArrowUpDown className="w-3 h-3 text-emerald-400" /> Sort metric:
              </span>
              <div role="tablist" aria-label="Sort key" className="flex gap-2">
                <button role="tab" aria-selected={sortKey === 'versatilityScore'}
                  onClick={() => setSortKey('versatilityScore')}
                  className={`underline-offset-2 ${sortKey === 'versatilityScore' ? 'text-emerald-400 underline font-semibold' : 'hover:text-zinc-200'}`}
                >
                  H<sub>v</sub> Switch
                </button>
                <button role="tab" aria-selected={sortKey === 'rimDeterrenceIndex'}
                  onClick={() => setSortKey('rimDeterrenceIndex')}
                  className={`underline-offset-2 ${sortKey === 'rimDeterrenceIndex' ? 'text-emerald-400 underline font-semibold' : 'hover:text-zinc-200'}`}
                >
                  Rim share
                </button>
                <button role="tab" aria-selected={sortKey === 'dRapm'}
                  onClick={() => setSortKey('dRapm')}
                  className={`underline-offset-2 ${sortKey === 'dRapm' ? 'text-emerald-400 underline font-semibold' : 'hover:text-zinc-200'}`}
                >
                  D-RAPM
                </button>
                {rapmLabel && (
                  <span className="text-[11px] text-zinc-500 font-mono" data-testid="drapm-season-label">
                    {rapmLabel}
                  </span>
                )}
              </div>
            </div>
          </div>

          {/* Defenders List */}
          <div className="rounded-xl border border-zinc-800 bg-zinc-900/30 overflow-hidden divide-y divide-zinc-800/60 max-h-[620px] overflow-y-auto">
            {filteredProfiles.slice(0, 50).map((profile) => {
              const isSelected = profile.playerId === activeId;
              const gated = sortKey === 'versatilityScore' ? null : gatedDefenseValue(profile, sortKey);
              return (
                <button
                  type="button"
                  key={profile.playerId}
                  onClick={() => openPlayer(profile)}
                  aria-haspopup="dialog"
                  data-player-open={profile.playerId}
                  className={`w-full text-left p-3 flex items-center justify-between transition-colors ${
                    isSelected
                      ? 'bg-emerald-950/40 border-l-4 border-l-emerald-500 text-zinc-100'
                      : 'hover:bg-zinc-800/40 text-zinc-300'
                  }`}
                >
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="font-semibold text-sm">{profile.playerName}</span>
                      <span className="text-[11px] sm:text-[10px] font-mono px-1.5 py-0.5 rounded bg-zinc-800 text-zinc-400">
                        {profile.team} · {profile.position}
                      </span>
                    </div>
                    <div className="text-xs text-zinc-400 truncate max-w-[210px] mt-0.5">
                      {profile.defensiveRole ?? 'N/A (no current-season sample)'}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <div className="text-right">
                      {gated && gated.status === 'hidden' ? (
                        <div className="text-xs font-semibold text-zinc-500" data-testid="defense-list-hidden">
                          {gated.text}
                        </div>
                      ) : (
                        <div
                          className={`text-xs font-bold ${gated?.status === 'early_read' ? 'text-zinc-500' : 'text-emerald-400'}`}
                          data-reliability={gated?.status}
                        >
                          <StaticScoreText
                            data={pageStatScore(profile, standardScores, findPageStat(DEFENSE_SCORE_STATS, sortKey)!, profile.position)}
                            view={scoreView}
                            testId="defense-list-score"
                            valueText={gated ? gated.text : plain(profile.versatilityScore)}
                          />
                          {gated?.note && <div className="text-[10px] font-normal text-zinc-500">{gated.note}</div>}
                        </div>
                      )}
                      <div className="text-[11px] sm:text-[9px] text-zinc-500 uppercase">
                        {sortKey === 'rimDeterrenceIndex' ? 'Rim share shift' : sortKey === 'dRapm' ? `D-RAPM${seasonWindow ? ` (${seasonWindow.rapmSeason} fit)` : ''}` : 'Entropy'}
                      </div>
                    </div>
                    <ChevronRight className="w-4 h-4 text-zinc-500" />
                  </div>
                </button>
              );
            })}
          </div>
        </div>

        {/* Right Column: league scatter (8 cols). The selected defender's card is in the player panel. */}
        <div className="lg:col-span-8 space-y-5">
          {/* Versatility vs Rim Deterrence 2D Scatter Matrix */}
          <VersatilityScatter
            profiles={initialProfiles}
            selectedProfile={selectedProfile}
            onSelectProfile={openPlayer}
          />
        </div>
      </div>
      </div>
      )}
    </div>
  );
};
