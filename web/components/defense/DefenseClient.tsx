'use client';

/**
 * The NFL Defense page (front-office#292), in step with the NBA and WNBA Defense pages: a
 * "Defenders" view (defensive leaders, then corners and safeties with one defender's coverage
 * figures beside the list) and a "Teams" view (team defensive EPA, then where opponents threw
 * and ran against each defense). Every figure is read from a published pipeline file; this
 * component only selects, filters and sorts them.
 */
import React, { useMemo, useState } from 'react';
import { LeaderCardView } from '@/components/LeagueLeadersPanel';
import { CoveragePanel } from '@/components/coverage/CoveragePanel';
import { useCoverageFile } from '@/components/coverage/useCoverageFile';
import { DefenceDeterrenceView } from '@/components/defence/PassingViews';
import { COVERAGE_STATS, GROUP_LABEL, type CoverageIndexEntry } from '@/lib/coverageDefenders';
import {
  TEAM_COLUMNS,
  coverageShownCount,
  filterCoverage,
  formatTeamValue,
  sortCoverage,
  sortTeams,
  teamWindow,
} from '@/lib/defense/view';
import type {
  CoverageFilter,
  CoverageSortKey,
  DefenseCoverage,
  DefenseLeaders,
  DefensePageData,
  TeamDefenseRow,
  TeamSortKey,
} from '@/lib/defense/types';

type View = 'defenders' | 'teams';

const VIEWS: { id: View; label: string }[] = [
  { id: 'defenders', label: 'Defenders' },
  { id: 'teams', label: 'Teams' },
];

const FILTERS: { id: CoverageFilter; label: string }[] = [
  { id: 'ALL', label: 'All' },
  { id: 'CB', label: 'Corners' },
  { id: 'S', label: 'Safeties' },
];

const SORTS: { id: CoverageSortKey; label: string }[] = [
  { id: 'targets', label: 'Targets' },
  { id: 'pass_snaps_estimated', label: 'Est. pass snaps' },
  { id: 'games', label: 'Games' },
];

const LIST_LIMIT = 40;

function Empty({ testId, children }: { testId: string; children: React.ReactNode }) {
  return (
    <p className="rounded-md border border-dotted border-slate-600 p-3 text-sm text-slate-400" data-testid={testId}>
      {children}
    </p>
  );
}

function LeadersSection({ leaders }: { leaders: DefenseLeaders | null }) {
  return (
    <section aria-labelledby="defense-leaders-title" className="space-y-3" data-testid="defense-leaders">
      <div>
        <h2 id="defense-leaders-title" className="text-xl font-bold text-white">
          Defensive leaders{' '}
          {leaders ? <span className="text-sm font-semibold text-slate-400">{leaders.season} regular season</span> : null}
        </h2>
        <p className="text-xs text-slate-400">
          Qualified players only, from the League Leaders boards. Each card shows the top 3 and opens to the top 10.
        </p>
      </div>
      {leaders ? (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
          {leaders.cards.map((c) => (
            <LeaderCardView key={c.key} card={c} />
          ))}
        </div>
      ) : (
        <Empty testId="defense-leaders-unavailable">Defensive leaders are unavailable: the leaders file has not been published yet.</Empty>
      )}
    </section>
  );
}

function tierSummary(p: CoverageIndexEntry): string {
  const shown = COVERAGE_STATS.filter((s) => p.tiers[s] !== 'hidden').length;
  return shown === 0 ? 'All withheld' : `${shown} of ${COVERAGE_STATS.length} shown`;
}

function SelectedDefender({ id }: { id: string | null }) {
  const { file, loading, error } = useCoverageFile(id);
  if (!id) return <Empty testId="coverage-pick">Pick a corner or safety to see his coverage figures.</Empty>;
  if (loading) return <p className="text-sm text-slate-400">Loading…</p>;
  if (error || !file) return <Empty testId="coverage-file-missing">This defender&apos;s coverage file is not available.</Empty>;
  return (
    <div className="space-y-2">
      <h3 className="text-lg font-bold text-white" data-testid="coverage-selected-name">
        {file.player_name}{' '}
        <span className="text-sm font-semibold text-slate-400">
          {file.team} · {GROUP_LABEL[file.position].one}
        </span>
      </h3>
      <CoveragePanel file={file} />
    </div>
  );
}

function CoverageSection({ coverage }: { coverage: DefenseCoverage | null }) {
  const [query, setQuery] = useState('');
  const [group, setGroup] = useState<CoverageFilter>('ALL');
  const [sortKey, setSortKey] = useState<CoverageSortKey>('targets');
  const players = useMemo(() => coverage?.players ?? [], [coverage]);
  const rows = useMemo(() => sortCoverage(filterCoverage(players, query, group), sortKey), [players, query, group, sortKey]);
  const [picked, setPicked] = useState<string | null>(null);
  const selected = picked ?? rows[0]?.player_id ?? null;

  return (
    <section aria-labelledby="defense-coverage-title" className="space-y-3" data-testid="defense-coverage">
      <div>
        <h2 id="defense-coverage-title" className="text-xl font-bold text-white">
          Coverage: corners and safeties
        </h2>
        {coverage ? (
          <p className="text-xs text-slate-400">
            {coverage.season} season through week {coverage.through_week}. {players.length} defenders;{' '}
            {coverageShownCount(coverage)} of their {players.length * COVERAGE_STATS.length} figures pass the reliability bar
            (ranked or early read). Each is compared with the norm for his position.
          </p>
        ) : null}
      </div>
      {!coverage || !players.length ? (
        <Empty testId="defense-coverage-unavailable">Coverage figures are unavailable: the coverage file has not been published yet.</Empty>
      ) : (
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
          <div className="lg:col-span-5 space-y-3">
            <div className="space-y-2 rounded-xl border border-slate-800 bg-surface-raised p-3">
              <label className="block text-xs text-slate-400">
                Search
                <input
                  type="text"
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  placeholder="Search defender or team"
                  aria-label="Search defender or team"
                  data-testid="coverage-search"
                  className="mt-1 w-full rounded-md border border-slate-700 bg-surface px-2 py-1.5 text-sm text-slate-100 placeholder-slate-500"
                />
              </label>
              <div className="flex gap-1" role="group" aria-label="Position">
                {FILTERS.map((f) => (
                  <button
                    key={f.id}
                    type="button"
                    aria-pressed={group === f.id}
                    onClick={() => setGroup(f.id)}
                    data-testid={`coverage-filter-${f.id}`}
                    className={`flex-1 rounded-md px-2 py-1 text-xs font-semibold ${
                      group === f.id ? 'bg-fo-accent text-on-accent' : 'bg-slate-800 text-slate-300 hover:text-slate-100'
                    }`}
                  >
                    {f.label}
                  </button>
                ))}
              </div>
              <label className="flex items-center gap-2 text-xs text-slate-400">
                Sort by
                <select
                  value={sortKey}
                  onChange={(e) => setSortKey(e.target.value as CoverageSortKey)}
                  data-testid="coverage-sort"
                  className="rounded-md border border-slate-700 bg-surface px-2 py-1 text-xs text-slate-100"
                >
                  {SORTS.map((s) => (
                    <option key={s.id} value={s.id}>
                      {s.label}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <p className="text-xs text-slate-400" data-testid="coverage-count">
              {rows.length > LIST_LIMIT ? `Showing ${LIST_LIMIT} of ${rows.length}` : `${rows.length} shown`}
            </p>
            <ul className="space-y-1" data-testid="coverage-list">
              {rows.slice(0, LIST_LIMIT).map((p) => (
                <li key={p.player_id}>
                  <button
                    type="button"
                    onClick={() => setPicked(p.player_id)}
                    aria-pressed={selected === p.player_id}
                    data-testid="coverage-row"
                    className={`w-full rounded-lg border px-3 py-2 text-left ${
                      selected === p.player_id ? 'border-fo-accent bg-slate-800' : 'border-slate-800 hover:border-slate-600'
                    }`}
                  >
                    <span className="flex items-baseline justify-between gap-2">
                      <span className="text-sm font-semibold text-slate-100">{p.player_name}</span>
                      <span className="text-xs text-slate-400">
                        {p.team} · {p.position}
                      </span>
                    </span>
                    <span className="mt-0.5 flex flex-wrap gap-x-3 text-[11px] font-mono text-slate-400">
                      <span>{p.games} g</span>
                      <span>{p.pass_snaps_estimated} est. pass snaps</span>
                      <span>{p.targets} targets</span>
                      <span>{tierSummary(p)}</span>
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          </div>
          <div className="lg:col-span-7">
            <SelectedDefender id={selected} />
          </div>
        </div>
      )}
    </section>
  );
}

function TeamTable({ teams }: { teams: TeamDefenseRow[] }) {
  const [sortKey, setSortKey] = useState<TeamSortKey>('def_epa_per_play');
  const rows = useMemo(() => sortTeams(teams, sortKey), [teams, sortKey]);
  const games = teamWindow(teams);
  return (
    <section aria-labelledby="defense-teams-title" className="space-y-3" data-testid="defense-teams">
      <div>
        <h2 id="defense-teams-title" className="text-xl font-bold text-white">
          Team defense
        </h2>
        <p className="text-xs text-slate-400">
          What opponents did against each defense{games !== null ? ` over its last ${games} games` : ''}. Lower is better in
          every column; rank 1 is the lowest. Pick a column to sort by it.
        </p>
      </div>
      {!teams.length ? (
        <Empty testId="defense-teams-unavailable">Team defensive figures are unavailable: the team file has not been published yet.</Empty>
      ) : (
        <div className="overflow-x-auto rounded-xl border border-slate-800">
          <table className="min-w-full text-sm" data-testid="defense-team-table">
            <thead className="bg-surface-raised text-xs text-slate-300">
              <tr>
                <th scope="col" className="px-3 py-2 text-left">
                  #
                </th>
                <th scope="col" className="px-3 py-2 text-left">
                  Defense
                </th>
                {TEAM_COLUMNS.map((c) => (
                  <th key={c.key} scope="col" aria-sort={sortKey === c.key ? 'ascending' : 'none'} className="px-3 py-2 text-right">
                    <button
                      type="button"
                      onClick={() => setSortKey(c.key)}
                      data-testid={`team-sort-${c.key}`}
                      className={`font-semibold ${sortKey === c.key ? 'text-fo-accent' : 'text-slate-300 hover:text-slate-100'}`}
                    >
                      {c.label}
                    </button>
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r, i) => (
                <tr key={r.team} className="border-t border-slate-800" data-testid="defense-team-row">
                  <td className="px-3 py-1.5 font-mono text-slate-400">{r[sortKey] === null ? '—' : i + 1}</td>
                  <td className="px-3 py-1.5 text-slate-100">{r.team_name}</td>
                  {TEAM_COLUMNS.map((c) => (
                    <td key={c.key} className="px-3 py-1.5 text-right font-mono text-slate-200">
                      {formatTeamValue(r[c.key], c.format)}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

export function DefenseClient({ data }: { data: DefensePageData | null }) {
  const [view, setView] = useState<View>('defenders');
  return (
    <div className="space-y-6">
      <div role="tablist" aria-label="Defense views" className="flex gap-1 border-b border-slate-800" data-testid="defense-view-tabs">
        {VIEWS.map((v) => (
          <button
            key={v.id}
            type="button"
            role="tab"
            id={`defense-tab-${v.id}`}
            aria-selected={view === v.id}
            aria-controls={`defense-panel-${v.id}`}
            data-testid={`defense-tab-${v.id}`}
            onClick={() => setView(v.id)}
            className={`-mb-px border-b-2 px-4 py-2 text-sm font-semibold ${
              view === v.id ? 'border-fo-accent text-slate-100' : 'border-transparent text-slate-300 hover:text-slate-100'
            }`}
          >
            {v.label}
          </button>
        ))}
      </div>
      {view === 'defenders' ? (
        <div role="tabpanel" id="defense-panel-defenders" aria-labelledby="defense-tab-defenders" className="space-y-10">
          <LeadersSection leaders={data?.leaders ?? null} />
          <CoverageSection coverage={data?.coverage ?? null} />
        </div>
      ) : (
        <div role="tabpanel" id="defense-panel-teams" aria-labelledby="defense-tab-teams" className="space-y-10">
          <TeamTable teams={data?.teams ?? []} />
          <DefenceDeterrenceView data={data?.deterrence ?? null} />
        </div>
      )}
    </div>
  );
}

export default DefenseClient;
