'use client';

/**
 * Team defensive shot chart (front-office#337 DS-1, team level first; the player
 * chart waits). Used as the Defense page's "Team shot defence" tab (team picker,
 * court map, scatter) and, with `fixedTeam`, as a section of the team pages.
 */
import React, { useState } from 'react';
import Link from 'next/link';
import { TeamShotDefenceCourt } from './TeamShotDefenceCourt';
import { TeamShotDefenceScatter } from './TeamShotDefenceScatter';
import { TSD_HOLD_NOTE, type TeamShotDefenceFile, type TeamShotDefenceIndex } from '@/lib/teamShotDefenceTypes';
import { followedFirst, useFollowedNba } from '@/lib/myTeams';

export interface TeamShotDefencePanelProps {
  index: TeamShotDefenceIndex | null;
  teams: Record<string, TeamShotDefenceFile>;
  /** Team page: one defence, no picker; the scatter highlights it. */
  fixedTeam?: string;
  initialTeam?: string;
}

export function TeamShotDefencePanel({ index, teams, fixedTeam, initialTeam }: TeamShotDefencePanelProps) {
  const codes = Object.keys(teams).sort();
  const [picked, setPicked] = useState<string>(fixedTeam ?? (initialTeam && teams[initialTeam] ? initialTeam : codes[0] ?? ''));
  // My Teams (front-office#313): followed teams first in the team picker.
  const isFollowed = useFollowedNba();
  const pickerCodes = followedFirst(codes, (c) => c, isFollowed);
  const team = fixedTeam ?? picked;
  const data = teams[team];
  const prefix = fixedTeam ? 'team-tsd' : 'tsd';

  if (!index || !data) {
    return (
      <p className="text-sm text-slate-300" data-testid={`${prefix}-unavailable`}>
        The team defensive shot chart could not be read.
      </p>
    );
  }

  const mins = index.method.minimums;
  return (
    <div className="space-y-5" data-testid={`${prefix}-panel`}>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="max-w-3xl space-y-1">
          <p className="text-sm text-slate-300">
            Where opponents shoot, and how well, <strong className="text-slate-100">against this defense</strong>, compared
            with the league: {index.season}, regular season through {index.through_date}. Each number is the share (or
            accuracy) against this defense minus the league&rsquo;s, in percentage points, with a 95% interval.
          </p>
          <p className="text-xs text-slate-300" data-testid={`${prefix}-caveat`}>
            The opponents&rsquo; own shooting tendencies are not accounted for, and the numbers describe what happened,
            not why.
          </p>
          {index.holds.length > 0 ? (
            <p className="text-xs text-slate-300" data-testid={`${prefix}-hold-note`}>
              <strong className="text-slate-100">Rim and paint shot shares, and accuracy at the rim, are under review.</strong> {TSD_HOLD_NOTE}
            </p>
          ) : null}
        </div>
        {!fixedTeam ? (
          <label className="text-xs text-slate-300">
            Defense
            <select
              value={team}
              onChange={(e) => setPicked(e.target.value)}
              className="ml-2 bg-surface border border-slate-800 text-sm text-slate-200 rounded-lg px-2 py-1.5"
              data-testid="tsd-team-select"
            >
              {pickerCodes.map((c) => (
                <option key={c} value={c}>{c}</option>
              ))}
            </select>
          </label>
        ) : null}
      </div>

      <TeamShotDefenceCourt key={team} data={data} testIdPrefix={prefix} />

      <p className="text-xs text-slate-300" data-testid={`${prefix}-tier-note`}>
        Reliability rule: a number is ranked (with its percentile) once the defense has faced enough opponent shots for
        split-half agreement of {index.method.bars.ranked}, from the defensive reliability study; from{' '}
        {index.method.bars.early_read} it is shown grayed as an early read with its count; below that it is not shown.
        Corner 3 share: early read from {mins.corner_3.share.early_read?.toLocaleString('en-US') ?? 'never'}, ranked from{' '}
        {mins.corner_3.share.ranked?.toLocaleString('en-US') ?? 'never in one season'} shots faced. Minimums are the
        study&rsquo;s recommendations, pending owner confirmation.{' '}
        <Link href="/defense/methodology/#team-shot-defence" className="underline underline-offset-2">
          How this is measured
        </Link>
      </p>

      {fixedTeam ? (
        <p className="text-sm">
          <Link href="/defense/?view=team-shots" className="font-medium text-indigo-400 hover:underline" data-testid="team-tsd-defense-link">
            Every defense, and the league-wide test of two ideas
          </Link>
        </p>
      ) : (
        <TeamShotDefenceScatter index={index} highlightTeam={team} />
      )}
    </div>
  );
}
