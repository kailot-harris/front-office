'use client';

import React from 'react';
import { PlayoffDataset } from '@/lib/types';
import type { PostseasonDataset } from '@/lib/postseason/types';
import { PlayoffBracketSimulator } from '@/components/PlayoffBracketSimulator';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, NflFollowedStyles, followedRow, useNflFollowed } from '@/components/myTeams/NflMyTeams';
import {
  Award,
  Trophy,
  Shield,
  HelpCircle,
} from 'lucide-react';
import { num, percent } from '@/lib/format';
import { MethodologyLink } from '@/components/MethodologyNotes';

interface PlayoffsClientProps {
  dataset: PlayoffDataset;
  postseason?: PostseasonDataset | null;
}

export const PlayoffsClient: React.FC<PlayoffsClientProps> = ({ dataset, postseason }) => {
  const afc1 = dataset.afc_seeds[0];
  const nfc1 = dataset.nfc_seeds[0];
  // My Teams (front-office#314): followed rows are marked once the stored list is read.
  const { isFollowed } = useNflFollowed();

  // Top Super Bowl Favorite across all seeds
  const allSeeds = [...dataset.afc_seeds, ...dataset.nfc_seeds];
  const topSbFav = [...allSeeds].sort((a, b) => b.super_bowl_win_prob - a.super_bowl_win_prob)[0];

  return (
    <div className="space-y-6">
      <NflFollowedStyles />
      {/* Top Postseason Summary Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
        {/* AFC #1 Seed */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={afc1?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-red-500/20 text-red-400 rounded-md border border-red-500/30 shadow">
              <Award className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono flex items-center gap-1">
              <span>AFC #1 Seed (1st-Round Bye)</span>
            </div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={afc1?.team}>{afc1?.team_name}</TeamLink></span>
              <span className="text-xs font-semibold text-emerald-400 flex-shrink-0 font-mono">
                {afc1?.role === 'division_winner' ? 'Div Champ' : 'Wild Card'}
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              Div: {afc1?.division} • Pwr: +{num(afc1?.power_rating)}
            </div>
          </div>
        </div>

        {/* NFC #1 Seed */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={nfc1?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-blue-500/20 text-blue-400 rounded-md border border-blue-500/30 shadow">
              <Award className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono flex items-center gap-1">
              <span>NFC #1 Seed (1st-Round Bye)</span>
            </div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={nfc1?.team}>{nfc1?.team_name}</TeamLink></span>
              <span className="text-xs font-semibold text-emerald-400 flex-shrink-0 font-mono">
                {nfc1?.role === 'division_winner' ? 'Div Champ' : 'Wild Card'}
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              Div: {nfc1?.division} • Pwr: +{num(nfc1?.power_rating)}
            </div>
          </div>
        </div>

        {/* Super Bowl Equity Leader */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
          <div className="relative flex-shrink-0">
            <div className="w-12 h-12 rounded-xl bg-surface/80 border border-slate-800 flex items-center justify-center p-1.5 shadow-inner">
              <TeamLogo team={topSbFav?.team} size="lg" />
            </div>
            <div className="absolute -bottom-1 -right-1 p-1 bg-amber-500/20 text-amber-400 rounded-md border border-amber-500/30 shadow">
              <Trophy className="w-3.5 h-3.5" />
            </div>
          </div>
          <div className="min-w-0">
            <div className="text-[11px] text-slate-400 uppercase font-semibold font-mono">Super Bowl Equity Leader</div>
            <div className="text-base font-bold text-white flex items-baseline gap-2 truncate">
              <span className="truncate"><TeamLink team={topSbFav?.team}>{topSbFav?.team_name}</TeamLink></span>
              <span className="text-xs font-semibold text-amber-400 flex-shrink-0 font-mono">
                {percent(topSbFav?.super_bowl_win_prob, 1)} SB
              </span>
            </div>
            <div className="text-xs text-slate-400 font-mono">
              Conf: {percent(topSbFav?.conf_champ_win_prob)} • Div: {percent(topSbFav?.divisional_win_prob)}
            </div>
          </div>
        </div>
      </div>

      {/* Playoff Bracket Simulator Component */}
      <PlayoffBracketSimulator dataset={dataset} postseason={postseason} />

      {/* Bubble Contenders Grid ("In the Hunt") */}
      <div className="space-y-3">
        <div className="flex items-center justify-between border-b border-slate-800 pb-2">
          <div className="flex items-center gap-2">
            <Shield className="w-4 h-4 text-emerald-400" />
            <h2 className="text-sm font-bold text-white uppercase tracking-wider font-mono">
              In The Hunt • Playoff Bubble Franchises
            </h2>
          </div>
          <span className="text-xs font-mono text-slate-400">Next 4 Teams Out Per Conference</span>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          {/* AFC Bubble */}
          <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 space-y-3">
            <div className="flex items-center justify-between border-b border-slate-800/80 pb-2">
              <span className="text-xs font-mono uppercase text-red-400 font-bold flex items-center gap-1.5">
                <span className="w-2 h-2 rounded-full bg-red-500" />
                AFC Bubble Contenders
              </span>
              <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">Playoff Equity</span>
            </div>
            <div className="space-y-2">
              {dataset.afc_bubble.map((team, idx) => (
                <div
                  key={team.team}
                  {...followedRow(isFollowed(team.team), 'flex items-center justify-between p-2 rounded-lg bg-surface/40 hover:bg-slate-800/40 transition-colors')}
                >
                  <div className="flex items-center gap-2.5 min-w-0">
                    <span className="text-xs font-mono font-bold text-slate-500 w-4">
                      #{idx + 8}
                    </span>
                    <TeamLogo team={team.team} size="sm" />
                    <div className="min-w-0">
                      <span className="font-bold text-xs text-white block truncate"><TeamLink team={team.team}>{team.team_name}</TeamLink><FollowedTeamMark team={team.team} /></span>
                      <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">{team.division}</span>
                    </div>
                  </div>
                  <span className="text-xs font-mono font-bold px-2 py-0.5 rounded bg-cyan-500/10 text-cyan-400 border border-cyan-500/20">
                    {percent(team.playoff_prob, 1)} Playoff Prob
                  </span>
                </div>
              ))}
            </div>
          </div>

          {/* NFC Bubble */}
          <div className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 space-y-3">
            <div className="flex items-center justify-between border-b border-slate-800/80 pb-2">
              <span className="text-xs font-mono uppercase text-blue-400 font-bold flex items-center gap-1.5">
                <span className="w-2 h-2 rounded-full bg-blue-500" />
                NFC Bubble Contenders
              </span>
              <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">Playoff Equity</span>
            </div>
            <div className="space-y-2">
              {dataset.nfc_bubble.map((team, idx) => (
                <div
                  key={team.team}
                  {...followedRow(isFollowed(team.team), 'flex items-center justify-between p-2 rounded-lg bg-surface/40 hover:bg-slate-800/40 transition-colors')}
                >
                  <div className="flex items-center gap-2.5 min-w-0">
                    <span className="text-xs font-mono font-bold text-slate-500 w-4">
                      #{idx + 8}
                    </span>
                    <TeamLogo team={team.team} size="sm" />
                    <div className="min-w-0">
                      <span className="font-bold text-xs text-white block truncate"><TeamLink team={team.team}>{team.team_name}</TeamLink><FollowedTeamMark team={team.team} /></span>
                      <span className="text-[11px] sm:text-[10px] font-mono text-slate-500">{team.division}</span>
                    </div>
                  </div>
                  <span className="text-xs font-mono font-bold px-2 py-0.5 rounded bg-cyan-500/10 text-cyan-400 border border-cyan-500/20">
                    {percent(team.playoff_prob, 1)} Playoff Prob
                  </span>
                </div>
              ))}
            </div>
          </div>
        </div>
      </div>

      {/* Official NFL Tiebreaker reference: full order lives on /playoffs/methodology */}
      <p className="flex items-center gap-2 text-xs text-slate-400">
        <HelpCircle className="w-4 h-4 text-emerald-400" />
        <span>
          Official NFL tiebreakers.{' '}
          <MethodologyLink href="/playoffs/methodology/" />
        </span>
      </p>
    </div>
  );
};
