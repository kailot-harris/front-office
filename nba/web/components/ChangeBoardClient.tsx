'use client';

/**
 * Change board: two lists, Improved and Slumped, for one stat and one window. A player is listed only
 * when their per-minute level over the last n games differs from their own earlier games this season by
 * more than chance explains (the file's rules.q false-alarm limit). Describes games already played.
 *
 * Filters only hide rows; they never change who is listed.
 */
import React, { useMemo, useState } from 'react';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamLogo } from '@/components/TeamLogo';
import {
  CHANGE_DEFAULT_STAT,
  CHANGE_DEFAULT_WINDOW,
  type ChangeBoardPayload,
  type ChangeRow,
  type ChangeStatKey,
} from '@/lib/changeBoardTypes';

const signed = (v: number) => `${v > 0 ? '+' : v < 0 ? '−' : ''}${Math.abs(v).toFixed(1)}`;

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
/** "2026-12-02" -> "Dec 2" (no time zone involved). */
function shortDate(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso);
  return m ? `${MONTHS[Number(m[2]) - 1]} ${Number(m[3])}` : iso;
}

const selectClass =
  'mt-1 block w-full bg-surface border border-slate-800 text-sm text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500';

function List({ title, rows, total, empty }: { title: string; rows: ChangeRow[]; total: number; empty: string }) {
  return (
    <section aria-label={title} className="min-w-0 space-y-2">
      <h2 className="text-lg font-bold text-white">
        {title} <span className="text-sm font-normal text-slate-400">({rows.length})</span>
      </h2>
      {rows.length === 0 ? (
        <p role="note" className="rounded-xl border border-slate-800 p-4 text-sm text-slate-300">
          {total === 0 ? empty : 'No players match these filters.'}
        </p>
      ) : (
        <div className="overflow-x-auto rounded-xl border border-slate-800 bg-surface-raised/70" tabIndex={0} role="region" aria-label={`${title} table`}>
          <table className="w-full border-collapse text-left text-sm">
            <caption className="sr-only">{`${title}: per 36 minutes, earlier games against the recent window`}</caption>
            <thead>
              <tr className="border-b border-slate-800 bg-surface/80 text-xs text-slate-400">
                <th scope="col" className="sticky left-0 z-10 bg-surface px-3 py-3">Player</th>
                <th scope="col" className="px-3 py-3">Team</th>
                <th scope="col" className="px-3 py-3 text-right">Earlier /36</th>
                <th scope="col" className="px-3 py-3 text-right">Recent /36</th>
                <th scope="col" className="px-3 py-3 text-right">Change /36</th>
                <th scope="col" className="px-3 py-3">Since (est.)</th>
                <th scope="col" className="px-3 py-3 text-right">Min/game (earlier → recent)</th>
              </tr>
            </thead>
            <tbody className="text-slate-200">
              {rows.map((p) => (
                <tr key={p.id} data-testid="change-row" className="border-b border-slate-800/60 last:border-0">
                  <th scope="row" className="sticky left-0 bg-surface px-3 py-2 font-semibold">
                    <PlayerName id={p.id} name={p.name} />
                    {p.rookie ? <span className="ml-2 text-xs font-normal text-slate-400">Rookie</span> : null}
                  </th>
                  <td className="px-3 py-2">
                    <TeamLink team={p.team} className="inline-flex min-h-6 items-center gap-2">
                      <TeamLogo team={p.team} size="xs" /> {p.team}
                    </TeamLink>
                  </td>
                  <td className="px-3 py-2 text-right tabular-nums">{p.earlier36.toFixed(1)}</td>
                  <td className="px-3 py-2 text-right tabular-nums">{p.recent36.toFixed(1)}</td>
                  <td className="px-3 py-2 text-right font-semibold tabular-nums">{signed(p.change36)}</td>
                  <td className="whitespace-nowrap px-3 py-2">
                    {p.since ? (
                      <>
                        {shortDate(p.since)}
                        {p.games_since !== null ? (
                          <span className="block text-xs text-slate-400">{`${p.games_since} ${p.games_since === 1 ? 'game' : 'games'}`}</span>
                        ) : null}
                      </>
                    ) : (
                      '–'
                    )}
                  </td>
                  <td className="whitespace-nowrap px-3 py-2 text-right tabular-nums">
                    {p.min_earlier.toFixed(1)} → {p.min_recent.toFixed(1)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

export function ChangeBoardClient({ data }: { data: ChangeBoardPayload | null }) {
  const windowsAvailable = data?.windows.map((w) => w.n) ?? [];
  const [games, setGames] = useState(() => (windowsAvailable.includes(CHANGE_DEFAULT_WINDOW) ? CHANGE_DEFAULT_WINDOW : (windowsAvailable[windowsAvailable.length - 1] ?? CHANGE_DEFAULT_WINDOW)));
  const [stat, setStat] = useState<ChangeStatKey>(CHANGE_DEFAULT_STAT);
  const [position, setPosition] = useState('all');
  const [conference, setConference] = useState('all');
  const [group, setGroup] = useState('all');

  const board = data?.windows.find((w) => w.n === games)?.stats.find((s) => s.key === stat);
  const keep = useMemo(
    () => (p: ChangeRow) =>
      (position === 'all' || p.position === position) &&
      (conference === 'all' || p.conference === conference) &&
      (group === 'all' || p.rookie === true),
    [position, conference, group],
  );

  if (!data || data.windows.length === 0) {
    return (
      <p role="status" className="rounded-xl border border-slate-800 bg-surface-raised/70 p-6 text-sm text-slate-300">
        The Change board data is not available right now.
      </p>
    );
  }
  if (data.league_games < data.rules.min_league_games) {
    return (
      <p role="status" className="rounded-xl border border-slate-800 bg-surface-raised/70 p-6 text-sm text-slate-300">
        {`Season ${data.season}: the board opens after ${data.rules.min_league_games} league games (${data.league_games} played so far).`}
      </p>
    );
  }

  const label = board?.label ?? stat;
  // Both lists empty: "changed". Only one empty: that list says "rose" or "fell", so it
  // never claims nobody changed while the other list has players.
  const emptyText = (verb: string) =>
    `No player's ${label.toLowerCase()} per minute ${verb} by more than chance explains over the last ${games} games.`;
  const noneListed = (board?.improved.length ?? 0) === 0 && (board?.slumped.length ?? 0) === 0;
  const emptyImproved = emptyText(noneListed ? 'changed' : 'rose');
  const emptySlumped = emptyText(noneListed ? 'changed' : 'fell');
  const improved = (board?.improved ?? []).filter(keep);
  const slumped = (board?.slumped ?? []).filter(keep);
  const statOptions = data.windows[0].stats;
  const rookiesUnknown =
    group === 'rookies' && [...(board?.improved ?? []), ...(board?.slumped ?? [])].length > 0 &&
    [...(board?.improved ?? []), ...(board?.slumped ?? [])].every((p) => p.rookie === null);

  return (
    <div className="space-y-4">
      <div className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4">
        <div className="grid grid-cols-2 gap-3 md:grid-cols-5">
          <label className="text-xs text-slate-400">
            Games
            <select className={selectClass} value={games} onChange={(e) => setGames(Number(e.target.value))}>
              {data.windows.map((w) => (
                <option key={w.n} value={w.n}>{`Last ${w.n}`}</option>
              ))}
            </select>
          </label>
          <label className="text-xs text-slate-400">
            Stat
            <select className={selectClass} value={stat} onChange={(e) => setStat(e.target.value as ChangeStatKey)}>
              {statOptions.map((s) => (
                <option key={s.key} value={s.key}>{s.label}</option>
              ))}
            </select>
          </label>
          <label className="text-xs text-slate-400">
            Position
            <select className={selectClass} value={position} onChange={(e) => setPosition(e.target.value)}>
              <option value="all">All positions</option>
              <option value="G">Guards</option>
              <option value="F">Forwards</option>
              <option value="C">Centers</option>
            </select>
          </label>
          <label className="text-xs text-slate-400">
            Conference
            <select className={selectClass} value={conference} onChange={(e) => setConference(e.target.value)}>
              <option value="all">Both</option>
              <option value="East">East</option>
              <option value="West">West</option>
            </select>
          </label>
          <label className="text-xs text-slate-400">
            Players
            <select className={selectClass} value={group} onChange={(e) => setGroup(e.target.value)}>
              <option value="all">All players</option>
              <option value="rookies">Rookies</option>
            </select>
          </label>
        </div>
      </div>

      <p className="text-sm text-slate-400" data-testid="change-summary" aria-live="polite">
        {improved.length + slumped.length} {improved.length + slumped.length === 1 ? 'player' : 'players'} shown.{' '}
        {`${board?.tested ?? 0} players were checked: each played at least ${games + data.rules.earlier_min_games} games, ` +
          `averaged ${data.rules.min_minutes} or more minutes a game both in their earlier games and in the last ${games}, ` +
          `and played in the last ${data.rules.active_days} days.`}{' '}
        Season {data.season}, games through {data.through_date}.
      </p>
      {rookiesUnknown ? <p role="note" className="text-sm text-slate-400">This season’s rookies are not listed yet.</p> : null}

      <div className="grid grid-cols-1 gap-6 2xl:grid-cols-2">
        <List title="Improved" rows={improved} total={board?.improved.length ?? 0} empty={emptyImproved} />
        <List title="Slumped" rows={slumped} total={board?.slumped.length ?? 0} empty={emptySlumped} />
      </div>
    </div>
  );
}
