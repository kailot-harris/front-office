'use client';

import { useMemo, useState } from 'react';
import type { CoachingDataset, CoachingTeam, CoachingTendencies, TendencyKey } from '@/lib/coaching/types';
import {
  TENDENCIES,
  cardTendencies,
  coachAnchor,
  diffFromLeague,
  diffText,
  rateText,
  recordText,
  sortTeams,
  tenureText,
  winPctText,
} from '@/lib/coaching/view';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';

function TendencyList({ t, league }: { t: CoachingTendencies; league: CoachingTendencies }) {
  return (
    <dl className="grid grid-cols-1 gap-x-4 gap-y-1 sm:grid-cols-2 text-sm" data-testid="coaching-tendencies">
      {TENDENCIES.map((spec) => {
        const rate = t[spec.key];
        const d = diffFromLeague(rate, league[spec.key]);
        return (
          <div key={spec.key} className="flex items-baseline justify-between gap-3 border-b border-slate-800/60 py-1">
            <dt className="text-slate-400" title={spec.definition}>
              {spec.label}
            </dt>
            <dd className="text-right">
              <span className={`font-mono ${rate.value === null ? 'text-xs text-slate-500' : 'text-slate-100'}`}>
                {rateText(rate)}
              </span>
              {d !== null ? <span className="ml-2 text-xs text-slate-400">{diffText(d)}</span> : null}
            </dd>
          </div>
        );
      })}
    </dl>
  );
}

function TeamCard({ team, data }: { team: CoachingTeam; data: CoachingDataset }) {
  const m = team.manager;
  const shown = cardTendencies(team);
  const sm = team.season_managers;
  // List the season's managers unless the current manager managed every game.
  const showSeason = sm.length > 0 && !(sm.length === 1 && m !== null && sm[0].person_id === m.person_id);
  return (
    <section
      id={coachAnchor(team.team)}
      className="scroll-mt-24 rounded-lg border border-slate-800 bg-surface-raised/40 p-4 space-y-4"
      data-testid="coaching-team"
      data-team={team.team}
    >
      <header className="flex items-center gap-3">
        <TeamLogo team={team.team} size="md" />
        <h2 className="text-lg font-bold text-slate-100">
          <TeamLink team={team.team}>{team.team_name}</TeamLink>
        </h2>
      </header>

      {m ? (
        <div data-testid="coaching-manager">
          <p className="text-base font-semibold text-slate-100">
            {m.name}{' '}
            <span className="text-sm font-normal text-slate-400">
              {m.title}
              {m.interim ? ' (interim)' : ''}
            </span>
          </p>
          <p className="text-xs text-slate-400">{tenureText(team, data.season)}</p>
          <dl className="mt-2 grid grid-cols-2 gap-3 text-sm">
            <div className="rounded border border-slate-800 p-2">
              <dt className="text-xs text-slate-400">Record with the club</dt>
              <dd className="font-mono text-slate-100" data-testid="coaching-club-record">
                {recordText(m.club_record)}{' '}
                <span className="text-xs text-slate-400">{winPctText(m.club_record)}</span>
              </dd>
              {m.club_record ? (
                <dd className="text-xs text-slate-400">
                  {m.club_record.first_season === m.club_record.last_season
                    ? m.club_record.first_season
                    : `${m.club_record.first_season}–${m.club_record.last_season}`}
                </dd>
              ) : null}
            </div>
            <div className="rounded border border-slate-800 p-2">
              <dt className="text-xs text-slate-400">Career record</dt>
              <dd className="font-mono text-slate-100" data-testid="coaching-career-record">
                {recordText(m.career_record)}{' '}
                <span className="text-xs text-slate-400">{winPctText(m.career_record)}</span>
              </dd>
              {m.career_record ? (
                <dd className="text-xs text-slate-400">
                  {m.career_record.seasons} season{m.career_record.seasons === 1 ? '' : 's'}, {m.career_record.clubs} club
                  {m.career_record.clubs === 1 ? '' : 's'}
                  {m.career_record.possibly_truncated ? ` (records start in ${data.history_start_season})` : ''}
                </dd>
              ) : (
                <dd className="text-xs text-slate-400">No MLB regular-season games as manager since {data.history_start_season}</dd>
              )}
            </div>
          </dl>
        </div>
      ) : (
        <p className="text-sm text-slate-400" data-testid="coaching-no-manager">
          MLB lists no manager for this club as of {data.staff_as_of}.
        </p>
      )}

      {showSeason ? (
        <div>
          <h3 className="text-xs font-semibold uppercase tracking-wide text-slate-400">Who managed the {data.season} games</h3>
          <ul className="mt-1 text-sm text-slate-200">
            {team.season_managers.map((s) => (
              <li key={s.person_id} data-testid="coaching-season-manager">
                {s.name ?? 'Unnamed'}: <span className="font-mono">{s.wins}-{s.losses}</span>{' '}
                <span className="text-xs text-slate-400">
                  ({s.games} games, {s.first_game} to {s.last_game})
                </span>
              </li>
            ))}
          </ul>
        </div>
      ) : null}

      <div>
        <h3 className="text-xs font-semibold uppercase tracking-wide text-slate-400">
          {data.season} tendencies{shown && shown.who !== m?.name ? ` (games managed by ${shown.who})` : ''}
        </h3>
        {shown ? (
          <TendencyList t={shown.tendencies} league={data.league_tendencies} />
        ) : (
          <p className="text-sm text-slate-400">No {data.season} games to measure.</p>
        )}
      </div>

      <div>
        <h3 className="text-xs font-semibold uppercase tracking-wide text-slate-400">Coaching staff ({team.staff.length})</h3>
        {team.staff.length > 0 ? (
          <ul className="mt-1 grid grid-cols-1 gap-x-4 sm:grid-cols-2 text-sm" data-testid="coaching-staff">
            {team.staff.map((s) => (
              <li key={`${s.person_id}-${s.title}`} className="flex justify-between gap-2 border-b border-slate-800/60 py-0.5">
                <span className="text-slate-200">{s.name}</span>
                <span className="text-right text-xs text-slate-400">{s.title}</span>
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-sm text-slate-400">MLB lists no coaches for this club as of {data.staff_as_of}.</p>
        )}
      </div>
    </section>
  );
}

export default function CoachingClient({ data }: { data: CoachingDataset }) {
  const [query, setQuery] = useState('');
  const [sortKey, setSortKey] = useState<TendencyKey | 'team'>('team');

  const teams = useMemo(() => {
    const q = query.trim().toLowerCase();
    const hit = data.teams.filter(
      (t) =>
        !q ||
        t.team.toLowerCase().includes(q) ||
        t.team_name.toLowerCase().includes(q) ||
        (t.manager?.name.toLowerCase().includes(q) ?? false) ||
        t.staff.some((s) => s.name.toLowerCase().includes(q)),
    );
    return sortTeams(hit, sortKey);
  }, [data.teams, query, sortKey]);

  return (
    <div className="space-y-6">
      <div className="overflow-x-auto rounded-lg border border-slate-800">
        <table className="w-full text-sm" data-testid="coaching-league-table">
          <caption className="px-3 pt-2 text-left text-xs font-semibold uppercase tracking-wide text-slate-400">
            League rate, {data.season} regular season ({data.league_tendencies.games} club games)
          </caption>
          <thead>
            <tr className="text-left text-xs text-slate-400">
              {TENDENCIES.map((s) => (
                <th key={s.key} scope="col" className="px-3 py-1.5 font-semibold" title={s.definition}>
                  {s.short}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            <tr className="font-mono text-slate-100">
              {TENDENCIES.map((s) => (
                <td key={s.key} className="px-3 py-1.5">
                  {rateText(data.league_tendencies[s.key])}
                </td>
              ))}
            </tr>
          </tbody>
        </table>
      </div>

      <div className="flex flex-col gap-3 sm:flex-row sm:items-end">
        <label className="flex flex-col text-xs text-slate-400">
          Find a club, manager or coach
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            className="mt-1 rounded border border-slate-700 bg-surface px-2 py-1 text-sm text-slate-100"
            data-testid="coaching-search"
          />
        </label>
        <label className="flex flex-col text-xs text-slate-400">
          Order clubs by
          <select
            value={sortKey}
            onChange={(e) => setSortKey(e.target.value as TendencyKey | 'team')}
            className="mt-1 rounded border border-slate-700 bg-surface px-2 py-1 text-sm text-slate-100"
            data-testid="coaching-sort"
          >
            <option value="team">Club code</option>
            {TENDENCIES.map((s) => (
              <option key={s.key} value={s.key}>
                {s.label} (highest first)
              </option>
            ))}
          </select>
        </label>
      </div>

      {teams.length === 0 ? (
        <p className="text-sm text-slate-400">No club, manager or coach matches “{query}”.</p>
      ) : (
        <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
          {teams.map((t) => (
            <TeamCard key={t.team} team={t} data={data} />
          ))}
        </div>
      )}
    </div>
  );
}
