'use client';

/**
 * View switch on /passing (front-office#339): the existing quarterback throw maps stay the
 * default view, unchanged; "Against each defence" adds the defence deterrence view and "Run
 * direction by rusher" (front-office#340) the rusher lane charts. Not a hub tab and not a
 * sidebar item: a local switch inside the existing page.
 */
import React, { useState } from 'react';
import { DefenceDeterrencePanel } from './DefenceDeterrencePanel';
import { teamSlice, type DeterrencePayload } from '@/lib/defenceDeterrence';
import { formatUpdated } from '@/lib/dataStamp';
import { RunnersView } from '@/components/rushing/RunnersView';
import type { RushIndex } from '@/lib/rusherLanes';
import { TeamOptions } from '@/components/myTeams/NflMyTeams';

type View = 'qb' | 'defence' | 'runners';

export function DefenceDeterrenceView({ data }: { data: DeterrencePayload | null }) {
  const teams = data ? [...data.teams].sort((a, b) => a.team_name.localeCompare(b.team_name)) : [];
  const [team, setTeam] = useState<string>(teams[0]?.team ?? '');
  if (!data || !teams.length) {
    return (
      <p className="text-sm text-slate-400" data-testid="deterrence-unavailable">
        The defense view is unavailable: its data file has not been published yet.
      </p>
    );
  }
  const slice = teamSlice(data, team) ?? teams[0];
  const when = formatUpdated(data.generated_at);
  return (
    <div className="space-y-4" data-testid="deterrence-view">
      <div>
        <h2 className="text-xl font-bold text-white font-space">Against each defense</h2>
        <p className="mt-1 text-sm text-slate-300">
          Where opponents threw and ran against a defense, and how those plays went, compared with what the same offenses did
          against every other defense. Each opponent counts in proportion to its plays against this defense.
        </p>
        {when ? (
          <p className="mt-1 text-xs font-mono text-slate-400" data-testid="deterrence-freshness">
            Updated <time dateTime={data.generated_at}>{when}</time> · Source: nflverse play-by-play
          </p>
        ) : null}
      </div>
      <label className="flex items-center gap-2 text-sm text-slate-300">
        Defense
        <select
          value={slice.team}
          onChange={(e) => setTeam(e.target.value)}
          data-testid="deterrence-team-select"
          className="rounded-md border border-slate-700 bg-surface px-2 py-1 text-sm text-slate-100"
        >
          {/* My Teams (front-office#314): followed teams first. */}
          <TeamOptions
            items={teams}
            teamOf={(t) => t.team}
            renderOption={(t) => (
              <option key={t.team} value={t.team}>
                {t.team_name}
              </option>
            )}
          />
        </select>
      </label>
      <DefenceDeterrencePanel
        key={slice.team}
        team={slice}
        season={data.season}
        throughWeek={data.through_week}
        limits={data.limits}
        defaults={data.default_view ?? null}
      />
    </div>
  );
}

export function PassingViews({
  qbView,
  deterrence,
  rushing = null,
}: {
  qbView: React.ReactNode;
  deterrence: DeterrencePayload | null;
  rushing?: RushIndex | null;
}) {
  const [view, setView] = useState<View>('qb');
  const tab = (v: View, label: string) => (
    <button
      type="button"
      aria-pressed={view === v}
      data-testid={`passing-view-${v}`}
      onClick={() => setView(v)}
      className={`rounded-md border px-3 py-1.5 text-sm font-medium ${
        view === v ? 'border-emerald-400 bg-emerald-500/10 text-slate-100' : 'border-slate-700 text-slate-300 hover:border-slate-500'
      }`}
    >
      {label}
    </button>
  );
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2" role="group" aria-label="Passing charts view">
        {tab('qb', 'Quarterback throw maps')}
        {tab('defence', 'Against each defense')}
        {tab('runners', 'Run direction by rusher')}
      </div>
      {view === 'qb' ? qbView : view === 'defence' ? <DefenceDeterrenceView data={deterrence} /> : <RunnersView index={rushing} />}
    </div>
  );
}

export default PassingViews;
