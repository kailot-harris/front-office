'use client';

/**
 * Rotation & Bullpen (front-office#290): one club at a time, its starting rotation, bullpen roles
 * and when each reliever came in, and its lineups. Every figure comes from rotation_bullpen.json;
 * a section with no rows says so instead of showing anything made up.
 */
import React, { useMemo, useState } from 'react';
import type {
  BattingSlot,
  RotationBullpenDataset,
  RotationBullpenTeam,
} from '@/lib/rotationBullpen/types';
import {
  ENTRY_INNING_BUCKETS,
  ENTRY_INNING_LABEL,
  ROLE_LABEL,
  SCORE_STATES,
  SCORE_STATE_LABEL,
  closeGameShare,
  ipNotation,
  pct,
  relieversByRole,
  shares,
  sortedTeams,
  usualEntry,
} from '@/lib/rotationBullpen/view';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';

const card = 'bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden';
const th = 'py-2.5 px-3 text-[11px] font-bold uppercase tracking-wider text-slate-400';
const td = 'py-2.5 px-3';

export function EmptyNote({ children }: { children: React.ReactNode }) {
  return (
    <p className="text-sm text-slate-400 border border-dashed border-slate-700 rounded-lg p-4" data-testid="rb-empty">
      {children}
    </p>
  );
}

function SectionHead({ id, title, children }: { id: string; title: string; children?: React.ReactNode }) {
  return (
    <div className="mb-3">
      <h2 id={id} className="text-xl font-bold text-white">
        {title}
      </h2>
      {children && <p className="text-sm text-slate-400 mt-1 max-w-3xl">{children}</p>}
    </div>
  );
}

function RotationSection({ team, minStarts, longBreak }: { team: RotationBullpenTeam; minStarts: number; longBreak: number }) {
  const { turn, starters, other_starts } = team.rotation;
  return (
    <section aria-labelledby="rb-rotation" data-testid="rb-rotation">
      <SectionHead id="rb-rotation" title="Starting rotation">
        Pitchers with {minStarts} or more starts. Days of rest count the days between two of his starts for
        this club; gaps longer than {longBreak} days (injured list, a trip to the minors) are counted
        separately and left out of the median.
      </SectionHead>
      {starters.length === 0 ? (
        <EmptyNote>No pitcher made {minStarts} or more starts for this club.</EmptyNote>
      ) : (
        <div className="space-y-4">
          {turn.length > 0 && (
            <div className={`${card} p-4`}>
              <div className="text-xs uppercase font-semibold text-slate-400">Last turn of the season, in order</div>
              <ol className="mt-2 flex flex-wrap gap-2">
                {turn.map((s) => (
                  <li key={s.pitcher_id} className="px-3 py-1.5 rounded-lg bg-slate-800 text-sm text-white">
                    <span className="font-mono text-fo-accent mr-1.5">{s.slot}.</span>
                    {s.pitcher}
                  </li>
                ))}
              </ol>
            </div>
          )}
          <div className={card}>
            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse text-sm">
                <thead>
                  <tr className="border-b border-slate-800 bg-surface/60">
                    <th className={th}>Pitcher</th>
                    <th className={`${th} text-right`}>Starts</th>
                    <th className={`${th} text-right`}>IP per start</th>
                    <th className={`${th} text-right`}>Median rest</th>
                    <th className={`${th} text-right`}>4 days or less</th>
                    <th className={`${th} text-right`}>5 days</th>
                    <th className={`${th} text-right`}>6+ days</th>
                    <th className={`${th} text-right`}>Long breaks</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-800/60">
                  {starters.map((s) => (
                    <tr key={s.pitcher_id}>
                      <td className={`${td} font-semibold text-white`}>{s.pitcher}</td>
                      <td className={`${td} text-right font-mono`}>{s.starts}</td>
                      <td className={`${td} text-right font-mono`}>{ipNotation(s.ip_per_start)}</td>
                      <td className={`${td} text-right font-mono`}>
                        {s.median_rest_days === null ? '—' : `${s.median_rest_days} days`}
                      </td>
                      <td className={`${td} text-right font-mono`}>{s.rest_4_or_less}</td>
                      <td className={`${td} text-right font-mono`}>{s.rest_5}</td>
                      <td className={`${td} text-right font-mono`}>{s.rest_6_plus}</td>
                      <td className={`${td} text-right font-mono text-slate-400`}>{s.long_breaks}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            {other_starts > 0 && (
              <p className="px-3 py-2 text-xs text-slate-400 border-t border-slate-800">
                Plus {other_starts} start{other_starts === 1 ? '' : 's'} by pitchers with fewer than {minStarts}.
              </p>
            )}
          </div>
        </div>
      )}
    </section>
  );
}

function Distribution<K extends string>({
  counts,
  keys,
  labels,
}: {
  counts: Record<K, number>;
  keys: K[];
  labels: Record<K, string>;
}) {
  const rows = shares(counts, keys);
  return (
    <span className="flex flex-wrap gap-x-2 gap-y-0.5 text-xs font-mono">
      {rows
        .filter((r) => r.count > 0)
        .map((r) => (
          <span key={r.key} className="text-slate-300">
            {labels[r.key]} <span className="text-slate-400">{pct(r.share)}</span>
          </span>
        ))}
    </span>
  );
}

function BullpenSection({ team, data }: { team: RotationBullpenTeam; data: RotationBullpenDataset }) {
  const r = data.rules;
  const groups = relieversByRole(team);
  return (
    <section aria-labelledby="rb-bullpen" data-testid="rb-bullpen">
      <SectionHead id="rb-bullpen" title="Bullpen roles">
        Relievers with {r.bullpen_min_appearances} or more relief appearances. Closer: the club&apos;s saves leader,
        if he has at least {r.closer_min_saves}. Setup: up to {r.setup_max} other relievers with the most holds (at
        least {r.setup_min_holds}). Everyone else is middle relief. Entry inning and score are taken when he
        faced his first batter; gmLI is FanGraphs&apos; average leverage when he entered (1.0 is an average spot).
      </SectionHead>
      {team.bullpen.length === 0 ? (
        <EmptyNote>No reliever made {r.bullpen_min_appearances} or more relief appearances for this club.</EmptyNote>
      ) : (
        <div className={card}>
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-sm">
              <thead>
                <tr className="border-b border-slate-800 bg-surface/60">
                  <th className={th}>Pitcher</th>
                  <th className={th}>Role</th>
                  <th className={`${th} text-right`}>G</th>
                  <th className={`${th} text-right`}>SV</th>
                  <th className={`${th} text-right`}>HLD</th>
                  <th className={`${th} text-right`}>BS</th>
                  <th className={`${th} text-right`}>gmLI</th>
                  <th className={th}>Usually enters</th>
                  <th className={th}>Entry inning</th>
                  <th className={th}>Score when he entered</th>
                  <th className={`${th} text-right`}>Close games</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60">
                {groups.flatMap((g) =>
                  g.relievers.map((rv) => {
                    const usual = usualEntry(rv.entry_inning, ENTRY_INNING_BUCKETS);
                    return (
                      <tr key={rv.pitcher_id} data-role={rv.role}>
                        <td className={`${td} font-semibold text-white whitespace-nowrap`}>{rv.pitcher}</td>
                        <td className={td}>
                          <span
                            className={`text-xs font-bold px-2 py-0.5 rounded-full border ${
                              rv.role === 'closer'
                                ? 'border-amber-500/40 text-amber-300'
                                : rv.role === 'setup'
                                  ? 'border-sky-500/40 text-sky-300'
                                  : 'border-slate-600 text-slate-300'
                            }`}
                          >
                            {ROLE_LABEL[rv.role]}
                          </span>
                        </td>
                        <td className={`${td} text-right font-mono`}>{rv.appearances}</td>
                        <td className={`${td} text-right font-mono`}>{rv.saves}</td>
                        <td className={`${td} text-right font-mono`}>{rv.holds}</td>
                        <td className={`${td} text-right font-mono`}>{rv.blown_saves}</td>
                        <td className={`${td} text-right font-mono`}>{rv.gm_li === null ? '—' : rv.gm_li.toFixed(2)}</td>
                        <td className={`${td} text-xs text-slate-300 whitespace-nowrap`}>
                          {usual ? ENTRY_INNING_LABEL[usual] : '—'}
                        </td>
                        <td className={td}>
                          <Distribution counts={rv.entry_inning} keys={ENTRY_INNING_BUCKETS} labels={ENTRY_INNING_LABEL} />
                        </td>
                        <td className={td}>
                          <Distribution counts={rv.entry_score} keys={SCORE_STATES} labels={SCORE_STATE_LABEL} />
                        </td>
                        <td className={`${td} text-right font-mono`}>{pct(closeGameShare(rv))}</td>
                      </tr>
                    );
                  })
                )}
              </tbody>
            </table>
          </div>
          <p className="px-3 py-2 text-xs text-slate-400 border-t border-slate-800">
            Close games: share of his entries with the score tied or within 3 runs either way.
          </p>
        </div>
      )}
    </section>
  );
}

function BattingOrderTable({ title, slots, games }: { title: string; slots: BattingSlot[]; games: number }) {
  return (
    <div className={card}>
      <div className="px-3 py-2 border-b border-slate-800 text-sm font-bold text-white">
        {title} <span className="text-xs font-normal text-slate-400">({games} games)</span>
      </div>
      {games === 0 ? (
        <p className="p-3 text-sm text-slate-400">No games against this hand.</p>
      ) : (
        <table className="w-full text-left border-collapse text-sm">
          <thead>
            <tr className="border-b border-slate-800 bg-surface/60">
              <th className={th}>#</th>
              <th className={th}>Most starts in this slot</th>
              <th className={`${th} text-right`}>Starts</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/60">
            {slots.map((s) => (
              <tr key={s.slot}>
                <td className={`${td} font-mono text-fo-accent`}>{s.slot}</td>
                <td className={td}>
                  <span className="text-white">{s.players[0]?.player ?? '—'}</span>
                  {s.players.length > 1 && (
                    <span className="block text-xs text-slate-400">
                      also {s.players.slice(1).map((p) => `${p.player} (${p.starts})`).join(', ')}
                    </span>
                  )}
                </td>
                <td className={`${td} text-right font-mono`}>{s.players[0]?.starts ?? 0}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}

function LineupSection({ team }: { team: RotationBullpenTeam }) {
  const l = team.lineups;
  return (
    <section aria-labelledby="rb-lineups" data-testid="rb-lineups">
      <SectionHead id="rb-lineups" title="Lineups">
        The starting nine of every game, split by the throwing hand of the other club&apos;s starting pitcher.
        {l.games > 0 && ` ${l.distinct_lineups} different batting orders in ${l.games} games.`}
      </SectionHead>
      {l.games === 0 ? (
        <EmptyNote>No starting lineups were recorded for this club.</EmptyNote>
      ) : (
        <div className="space-y-4">
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
            <BattingOrderTable title="Against right-handed starters" slots={l.batting_order_vs_rhp} games={l.games_vs_rhp} />
            <BattingOrderTable title="Against left-handed starters" slots={l.batting_order_vs_lhp} games={l.games_vs_lhp} />
          </div>
          <div className={card}>
            <div className="px-3 py-2 border-b border-slate-800 text-sm font-bold text-white">Starts by position</div>
            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse text-sm">
                <thead>
                  <tr className="border-b border-slate-800 bg-surface/60">
                    <th className={th}>Pos</th>
                    <th className={th}>Starters (starts: vs RHP / vs LHP)</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-800/60">
                  {l.positions.map((p) => (
                    <tr key={p.position} data-platoon={p.platoon ? 'true' : undefined}>
                      <td className={`${td} font-mono text-fo-accent align-top`}>
                        {p.position}
                        {p.platoon && (
                          <span className="block mt-1 text-[11px] font-sans font-bold text-amber-300">Platoon</span>
                        )}
                      </td>
                      <td className={td}>
                        {p.players.length === 0 ? (
                          <span className="text-slate-400">—</span>
                        ) : (
                          <ul className="space-y-0.5">
                            {p.players.map((pl) => (
                              <li key={pl.player_id}>
                                <span className="text-white">{pl.player}</span>{' '}
                                <span className="font-mono text-xs text-slate-400">
                                  {pl.starts}: {pl.vs_rhp} / {pl.vs_lhp}
                                </span>
                              </li>
                            ))}
                          </ul>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="px-3 py-2 text-xs text-slate-400 border-t border-slate-800">
              Platoon: the player with the most starts against right-handers is not the one with the most against
              left-handers.
            </p>
          </div>
        </div>
      )}
    </section>
  );
}

export function RotationBullpenClient({ data }: { data: RotationBullpenDataset | null }) {
  const teams = useMemo(() => sortedTeams(data), [data]);
  const [teamCode, setTeamCode] = useState<string | null>(teams[0]?.team ?? null);
  const team = teams.find((t) => t.team === teamCode) ?? teams[0] ?? null;

  if (!data || !team) {
    return (
      <EmptyNote>
        The rotation, bullpen and lineup data has not been published yet. It is built from MLB Stats API box scores
        and play-by-play by the data pipeline.
      </EmptyNote>
    );
  }

  return (
    <div className="space-y-8">
      <div className="flex flex-wrap items-center gap-3">
        <label htmlFor="rb-team" className="text-sm font-semibold text-slate-300">
          Club
        </label>
        <select
          id="rb-team"
          value={team.team}
          onChange={(e) => setTeamCode(e.target.value)}
          className="bg-surface-raised border border-slate-700 rounded-lg px-3 py-2 text-sm text-white"
        >
          {teams.map((t) => (
            <option key={t.team} value={t.team}>
              {t.team_name}
            </option>
          ))}
        </select>
        <span className="flex items-center gap-2 text-sm text-slate-400">
          <TeamLogo team={team.team} size="sm" />
          <TeamLink team={team.team}>{team.team_name}</TeamLink>
          <span>
            · {data.season_label}, {team.games} games
          </span>
        </span>
      </div>
      {data.games_missing.length > 0 && (
        <p className="text-xs text-slate-400">
          {data.games_missing.length} of {data.games_expected} games could not be read from MLB Stats API and are not
          counted.
        </p>
      )}
      <RotationSection team={team} minStarts={data.rules.rotation_min_starts} longBreak={data.rules.long_break_days} />
      <BullpenSection team={team} data={data} />
      <LineupSection team={team} />
    </div>
  );
}
