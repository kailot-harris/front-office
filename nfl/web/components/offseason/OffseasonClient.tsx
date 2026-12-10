'use client';

/**
 * NFL Offseason page (front-office#292). Reads offseason.json only: pending free agents and
 * next-season cap commitments from OverTheCap contracts, the next draft's first-round order
 * from the nflverse schedule, and trades made after the Super Bowl. A section whose events
 * have not happened yet says so instead of showing a guess.
 */
import { useMemo, useState, type ReactNode } from 'react';
import { TeamLink } from '@/components/teamPage/TeamLink';
import type { OffseasonDataset, PendingFreeAgent } from '@/lib/offseason/types';
import {
  DRAFT_GROUP_LABEL,
  draftOrderNote,
  money,
  pct3,
  sortCapTeams,
  teamsWithFreeAgents,
  tradeItemLabel,
  tradesNote,
  type CapSortKey,
} from '@/lib/offseason/view';

export interface OffseasonClientProps {
  data: OffseasonDataset | null;
}

function Section({ id, title, children, lead }: { id: string; title: string; lead?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4 sm:p-5 space-y-3">
      <div>
        <h2 id={id} className="text-lg font-bold text-white">
          {title}
        </h2>
        {lead && <p className="mt-1 text-sm text-slate-400 max-w-3xl">{lead}</p>}
      </div>
      {children}
    </section>
  );
}

function Empty({ testId, children }: { testId: string; children: ReactNode }) {
  return (
    <p data-testid={testId} className="rounded-lg border border-dashed border-slate-700 px-4 py-6 text-center text-sm text-slate-400">
      {children}
    </p>
  );
}

function FreeAgentTable({ rows, showTeam, testId }: { rows: PendingFreeAgent[]; showTeam: boolean; testId: string }) {
  return (
    <div className="overflow-x-auto">
      <table data-testid={testId} className="w-full text-left text-xs font-mono">
        <thead className="text-slate-400 uppercase text-[11px] tracking-wider border-b border-slate-800">
          <tr>
            <th className="px-3 py-2">Player</th>
            <th className="px-3 py-2">Pos</th>
            {showTeam && <th className="px-3 py-2">Team</th>}
            <th className="px-3 py-2 text-right">APY</th>
            <th className="px-3 py-2 text-right">Contract</th>
            <th className="px-3 py-2 text-right">Signed</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-800">
          {rows.map((r) => (
            <tr key={`${r.player}-${r.team}`} className="text-slate-300">
              <td className="px-3 py-2 font-sans font-semibold text-white">{r.player}</td>
              <td className="px-3 py-2">{r.position}</td>
              {showTeam && (
                <td className="px-3 py-2">
                  <TeamLink team={r.team}>{r.team}</TeamLink>
                </td>
              )}
              <td className="px-3 py-2 text-right tabular-nums">{money(r.apy)}</td>
              <td className="px-3 py-2 text-right tabular-nums">
                {money(r.value)} / {r.years} yr{r.years === 1 ? '' : 's'}
              </td>
              <td className="px-3 py-2 text-right tabular-nums">{r.year_signed}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

const CAP_COLUMNS: { key: CapSortKey; label: string }[] = [
  { key: 'committed', label: 'Committed' },
  { key: 'players_under_contract', label: 'Players signed' },
  { key: 'pending_fa_count', label: 'Pending FAs' },
  { key: 'pending_fa_apy', label: 'Pending FA APY' },
];

export function OffseasonClient({ data }: OffseasonClientProps) {
  const faTeams = useMemo(() => (data ? teamsWithFreeAgents(data) : []), [data]);
  const [team, setTeam] = useState<string>('');
  const [capSort, setCapSort] = useState<CapSortKey>('committed');

  if (!data) {
    return <Empty testId="offseason-empty">The offseason data has not been published yet.</Empty>;
  }

  const fa = data.free_agents;
  const cap = data.cap;
  const teamRows = team ? fa.by_team[team] ?? [] : [];
  const teamCap = team ? cap.teams.find((t) => t.team === team) : undefined;
  const capRows = sortCapTeams(cap.teams, capSort);
  const draftNote = draftOrderNote(data);
  const tradeNote = tradesNote(data);

  return (
    <div className="space-y-6">
      <dl data-testid="offseason-summary" className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {[
          ['Pending free agents', String(fa.total)],
          ['Their combined APY', money(fa.total_apy)],
          [`${cap.season} cap`, cap.cap_ceiling == null ? 'Not announced' : money(cap.cap_ceiling)],
          [`${data.draft_order.draft_year} draft order`, data.draft_order.status === 'complete' ? 'Set' : data.draft_order.status === 'partial' ? 'Partly set' : 'Not set'],
        ].map(([label, value]) => (
          <div key={label} className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
            <dt className="text-xs text-slate-400">{label}</dt>
            <dd className="mt-1 font-mono text-lg font-bold text-white tabular-nums">{value}</dd>
          </div>
        ))}
      </dl>

      <Section
        id="offseason-free-agents"
        title="Pending free agents"
        lead={
          <>
            Players whose current contract ends with the {fa.final_season} season, by average annual value (APY). Restricted
            and exclusive-rights status, franchise tags and extensions signed after the last data refresh are not shown.
          </>
        }
      >
        {fa.league_top.length ? (
          <FreeAgentTable rows={fa.league_top} showTeam testId="offseason-fa-league" />
        ) : (
          <Empty testId="offseason-fa-empty">No active contract ends with the {fa.final_season} season.</Empty>
        )}
        <div className="flex flex-wrap items-center gap-3 pt-2">
          <label htmlFor="offseason-fa-team" className="text-sm text-slate-300">
            By team
          </label>
          <select
            id="offseason-fa-team"
            value={team}
            onChange={(e) => setTeam(e.target.value)}
            className="rounded-lg border border-slate-700 bg-surface px-3 py-1.5 text-sm text-white"
          >
            <option value="">Choose a team</option>
            {faTeams.map((t) => (
              <option key={t} value={t}>
                {cap.teams.find((c) => c.team === t)?.name ?? t}
              </option>
            ))}
          </select>
          {teamCap && (
            <span data-testid="offseason-fa-team-total" className="text-xs font-mono text-slate-400">
              {teamCap.pending_fa_count} pending, {money(teamCap.pending_fa_apy)} APY
              {teamCap.pending_fa_count > teamRows.length ? ` (top ${teamRows.length} shown)` : ''}
            </span>
          )}
        </div>
        {team && <FreeAgentTable rows={teamRows} showTeam={false} testId="offseason-fa-team-table" />}
      </Section>

      <Section
        id="offseason-cap"
        title={`${cap.season} cap commitments`}
        lead={
          <>
            Each team&apos;s {cap.season} cap numbers for the contracts it holds today, including charges for void years.
            Dead money from players already released is not in the contracts data, so it is not counted.
          </>
        }
      >
        {cap.cap_ceiling == null && (
          <p data-testid="offseason-cap-pending" className="text-sm text-slate-300">
            The {cap.season} salary cap has not been announced, so cap space is not shown yet.
          </p>
        )}
        <div className="overflow-x-auto">
          <table data-testid="offseason-cap-table" className="w-full text-left text-xs font-mono">
            <thead className="text-slate-400 uppercase text-[11px] tracking-wider border-b border-slate-800">
              <tr>
                <th className="px-3 py-2">Team</th>
                {CAP_COLUMNS.map((c) => (
                  <th key={c.key} className="px-3 py-2 text-right" aria-sort={capSort === c.key ? 'descending' : 'none'}>
                    <button
                      type="button"
                      onClick={() => setCapSort(c.key)}
                      className={`uppercase tracking-wider ${capSort === c.key ? 'text-fo-accent font-bold' : 'hover:text-white'}`}
                    >
                      {c.label}
                    </button>
                  </th>
                ))}
                <th className="px-3 py-2 text-right">Cap space</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800">
              {capRows.map((t) => (
                <tr key={t.team} className="text-slate-300">
                  <td className="px-3 py-2 font-sans">
                    <TeamLink team={t.team}>{t.name}</TeamLink>
                  </td>
                  <td className="px-3 py-2 text-right tabular-nums text-white">{money(t.committed)}</td>
                  <td className="px-3 py-2 text-right tabular-nums">{t.players_under_contract}</td>
                  <td className="px-3 py-2 text-right tabular-nums">{t.pending_fa_count}</td>
                  <td className="px-3 py-2 text-right tabular-nums">{money(t.pending_fa_apy)}</td>
                  <td className="px-3 py-2 text-right tabular-nums">{money(t.cap_space)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Section>

      <Section
        id="offseason-draft"
        title={`${data.draft_order.draft_year} draft order: first round`}
        lead="Original slots from final results: worse record first, then the lower strength of schedule. Picks traded or forfeited are not reflected."
      >
        {draftNote && data.draft_order.picks.length === 0 ? (
          <Empty testId="offseason-draft-empty">{draftNote}</Empty>
        ) : (
          <>
            {draftNote && <p className="text-sm text-slate-400">{draftNote}</p>}
            <ol data-testid="offseason-draft" className="grid gap-2 sm:grid-cols-2">
              {data.draft_order.picks.map((p) => (
                <li key={p.pick} className="flex items-center gap-3 rounded-lg border border-slate-800 px-3 py-2">
                  <span className="w-8 font-mono text-lg font-bold text-fo-accent tabular-nums">{p.pick}</span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-semibold text-white">
                      <TeamLink team={p.team}>{p.name}</TeamLink>
                    </span>
                    <span className="block text-xs text-slate-400">
                      {p.record} · SOS {pct3(p.sos)} · {DRAFT_GROUP_LABEL[p.group]}
                      {p.tie_unresolved ? ' · tie not yet broken' : ''}
                    </span>
                  </span>
                </li>
              ))}
            </ol>
          </>
        )}
      </Section>

      <Section id="offseason-trades" title="Offseason trades" lead="Trades dated after the Super Bowl, newest first.">
        {tradeNote ? (
          <Empty testId="offseason-trades-empty">
            {tradeNote}
            {data.trades.latest_source_date ? ` The trades feed currently runs through ${data.trades.latest_source_date}.` : ''}
          </Empty>
        ) : (
          <ul data-testid="offseason-trades" className="space-y-3">
            {data.trades.trades.map((t) => (
              <li key={t.trade_id} className="rounded-lg border border-slate-800 px-3 py-2">
                <p className="text-xs font-mono text-slate-400">
                  {t.trade_date} · {t.teams.join(' / ')}
                </p>
                <ul className="mt-1 space-y-0.5 text-sm text-slate-300">
                  {t.items.map((it, i) => (
                    <li key={i}>
                      <span className="font-mono text-xs text-slate-400">
                        {it.from} to {it.to}:
                      </span>{' '}
                      {tradeItemLabel(it)}
                    </li>
                  ))}
                </ul>
              </li>
            ))}
          </ul>
        )}
      </Section>
    </div>
  );
}
