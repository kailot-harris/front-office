'use client';

/**
 * Change board: two lists, Improved and Slumped (Up and Down for usage), for one stat and one window, or for
 * every stat with movers in that window (All stats, the opening view). A player is listed only
 * when their level (per 36 minutes, or a percentage) over the last n games differs from their own earlier
 * games this season by more than chance explains (the file's rules.q false-alarm limit). Describes games
 * already played. The page offers only the stats and windows the file holds; a stat that exists but is not
 * shown for the chosen window gets a plain "not shown" state with one-click choices. An early-read view
 * (status early_read) is shown the site's early-read way: values greyed and marked "early read", and its counts.
 * The page opens on All stats over the last 18 games, or another window when that one lists nobody (changeOpeningWindow).
 *
 * Filters only hide rows; they never change who is listed.
 */
import React, { useMemo, useRef, useState } from 'react';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamLogo } from '@/components/TeamLogo';
import {
  CHANGE_SCHEMA_VERSION,
  CHANGE_STAT_ORDER,
  byChangeStat,
  changeHasMovers,
  changeListTitles,
  changeOpeningWindow,
  type ChangeBoardPayload,
  type ChangeRow,
  type ChangeStatBoard,
  type ChangeStatKey,
  type ChangeUnit,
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

/** ["a", "b", "c"] -> "a, b and c". */
const andList = (xs: string[]) => (xs.length <= 2 ? xs.join(' and ') : `${xs.slice(0, -1).join(', ')} and ${xs[xs.length - 1]}`);

const COLUMNS: Record<ChangeUnit, { earlier: string; recent: string; change: string; caption: string }> = {
  per36: { earlier: 'Earlier /36', recent: 'Recent /36', change: 'Change /36', caption: 'per 36 minutes' },
  pct: { earlier: 'Earlier %', recent: 'Recent %', change: 'Change (pp)', caption: 'in percent' },
};

/** The mark beside a heading whose view is an early read. */
const EarlyReadTag = () => (
  <span data-testid="change-early-read-tag" className="ml-2 text-xs font-normal text-fo-muted">
    early read
  </span>
);

/** One list. `stat` is given in All stats, where the list sits under its stat's heading (which carries the early-read mark). */
function List({ title, rows, total, empty, unit, earlyRead, stat }: { title: string; rows: ChangeRow[]; total: number; empty: string; unit: ChangeUnit; earlyRead: boolean; stat?: string }) {
  const Heading = stat ? 'h3' : 'h2';
  const name = stat ? `${stat}: ${title}` : title;
  const cols = COLUMNS[unit];
  // Early read: the theme's faint text tone, never bold, with the words under the change. The muted token
  // alone is too close to this table's body text (1.1 to 1.5 to 1 across the themes) to read as grey.
  const value = earlyRead ? 'text-slate-500' : '';
  return (
    <section aria-label={name} className="min-w-0 space-y-2">
      <Heading className={stat ? 'text-sm font-bold text-slate-200' : 'text-lg font-bold text-white'}>
        {title} <span className="text-sm font-normal text-slate-400">({rows.length})</span>
        {earlyRead && !stat ? <EarlyReadTag /> : null}
      </Heading>
      {rows.length === 0 ? (
        <p role="note" className="rounded-xl border border-slate-800 p-4 text-sm text-slate-300">
          {total === 0 ? empty : 'No players match these filters.'}
        </p>
      ) : (
        <div className="overflow-x-auto rounded-xl border border-slate-800 bg-surface-raised/70" tabIndex={0} role="region" aria-label={`${name} table`}>
          <table className="w-full border-collapse text-left text-sm">
            <caption className="sr-only">{`${name}: ${cols.caption}, earlier games against the recent window`}</caption>
            <thead>
              <tr className="border-b border-slate-800 bg-surface/80 text-xs text-slate-400">
                <th scope="col" className="sticky left-0 z-10 bg-surface px-3 py-3">Player</th>
                <th scope="col" className="px-3 py-3">Team</th>
                <th scope="col" className="px-3 py-3 text-right">{cols.earlier}</th>
                <th scope="col" className="px-3 py-3 text-right">{cols.recent}</th>
                <th scope="col" className="px-3 py-3 text-right">{cols.change}</th>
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
                  <td className={`px-3 py-2 text-right tabular-nums ${value}`}>{p.earlier.toFixed(1)}</td>
                  <td className={`px-3 py-2 text-right tabular-nums ${value}`}>{p.recent.toFixed(1)}</td>
                  <td data-testid="change-value" className={`px-3 py-2 text-right tabular-nums ${earlyRead ? value : 'font-semibold'}`}>
                    {signed(p.change)}
                    {earlyRead ? (
                      <span data-testid="change-early-read-row" className="block whitespace-nowrap text-xs">early read</span>
                    ) : null}
                  </td>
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

// The minimum a rate stat needs, in words, for its denominator (R/change_board.R CB_STAT_DEFS min_den).
function minimumText(stat: ChangeStatKey, n: number): string {
  if (stat === 'ft_pct') return `attempted at least ${n} free throws`;
  if (stat === 'ts_pct') return `had at least ${n / 2} true-shooting attempts (field-goal attempts plus 0.44 of free-throw attempts)`;
  return `had a denominator of at least ${n}`;
}

/** The early-read note: how the view did in past seasons. */
function EarlyReadNote({ board }: { board: ChangeStatBoard }) {
  if (board.status !== 'early_read' || !board.past_listings) return null;
  return (
    <p role="note" data-testid="change-early-read" className="text-sm text-fo-muted">
      {`Early read: in past seasons this view listed ${board.past_listings.real} players on real games against ${board.past_listings.chance} ` +
        'when nothing was changing, close to the bar for showing it. Its values are greyed and marked “early read”: treat these changes as likely, not proven.'}
    </p>
  );
}

/** All stats: a section for each stat with movers in the window; the other stats are named in one line each way. */
function AllStats({ boards, notShown, games, keep }: { boards: ChangeStatBoard[]; notShown: string[]; games: number; keep: (p: ChangeRow) => boolean }) {
  const noMovers = boards.filter((b) => !changeHasMovers(b));
  const quiet = noMovers.filter((b) => b.tested > 0).map((b) => (b.status === 'early_read' ? `${b.label} (early read)` : b.label));
  // Nobody checked is not the same as nobody changed.
  const unchecked = noMovers.filter((b) => b.tested === 0).map((b) => b.label);
  return (
    <>
      {boards.filter(changeHasMovers).sort(byChangeStat).map((b) => {
        const [up, down] = changeListTitles(b.key);
        const earlyRead = b.status === 'early_read';
        // A side nobody is on is left out here; the single-stat view says so in words.
        const lists = [{ title: up, all: b.improved }, { title: down, all: b.slumped }].filter((l) => l.all.length > 0);
        return (
          <section key={b.key} aria-label={b.label} data-testid="change-stat-section" className="space-y-2">
            <h2 className="text-lg font-bold text-white">
              {b.label}
              {earlyRead ? <> <EarlyReadTag /></> : null}
            </h2>
            <p data-testid="change-checked" className="text-sm text-slate-400">
              {`${b.tested} players checked${b.min_den != null ? `, each of whom ${minimumText(b.key, b.min_den)} in each stretch` : ''}.`}
            </p>
            <EarlyReadNote board={b} />
            {lists.some((l) => l.all.some(keep)) ? (
              <div className="grid grid-cols-1 gap-6 2xl:grid-cols-2">
                {lists.map((l) => (
                  <List key={l.title} stat={b.label} title={l.title} rows={l.all.filter(keep)} total={l.all.length} empty="" unit={b.unit} earlyRead={earlyRead} />
                ))}
              </div>
            ) : (
              <p role="note" className="rounded-xl border border-slate-800 p-4 text-sm text-slate-300">No players match these filters.</p>
            )}
          </section>
        );
      })}
      {quiet.length > 0 ? (
        <p role="note" data-testid="change-quiet" className="rounded-xl border border-slate-800 p-4 text-sm text-slate-300">
          {`No changes larger than chance explains over the last ${games} games: ${andList(quiet)}.`}
        </p>
      ) : null}
      {unchecked.length > 0 ? (
        <p role="note" data-testid="change-unchecked" className="text-sm text-slate-400">
          {`No players could be checked over the last ${games} games: ${andList(unchecked)}.`}
        </p>
      ) : null}
      {notShown.length > 0 ? (
        <p role="note" data-testid="change-all-not-shown" className="text-sm text-slate-400">
          {`Not shown over the last ${games} games: ${andList(notShown)}. In past seasons ` +
            `${notShown.length === 1 ? 'this view' : 'these views'} could not tell real changes from chance well enough.`}
        </p>
      ) : null}
    </>
  );
}

export function ChangeBoardClient({ data: fileData }: { data: ChangeBoardPayload | null }) {
  // A file of another schema is never read as rows (its fields differ).
  const data = fileData && fileData.schema_version === CHANGE_SCHEMA_VERSION ? fileData : null;
  // The stats the file holds in any window, in menu order (never a stat the file lacks).
  const statOptions = CHANGE_STAT_ORDER.flatMap((k) => {
    const b = data?.windows.flatMap((w) => w.stats).find((s) => s.key === k);
    return b ? [{ key: k, label: b.label }] : [];
  });
  const [games, setGames] = useState(() => changeOpeningWindow(data?.windows ?? []));
  const [stat, setStat] = useState<ChangeStatKey | 'all'>('all');
  const [position, setPosition] = useState('all');
  const [conference, setConference] = useState('all');
  const [group, setGroup] = useState('all');
  // The Games menu takes focus when a "Show last N games" button (which then disappears) is pressed.
  const gamesRef = useRef<HTMLSelectElement>(null);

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

  const all = stat === 'all';
  const windowBoards = data.windows.find((w) => w.n === games)?.stats ?? [];
  const label = all ? 'All stats' : board?.label ?? statOptions.find((s) => s.key === stat)?.label ?? stat;
  // The windows in which this stat is shown (the file holds only shown views).
  const shownIn = data.windows.filter((w) => w.stats.some((s) => s.key === stat)).map((w) => w.n);
  const unit: ChangeUnit = board?.unit ?? 'per36';
  // Both lists empty: "changed". Only one empty: that list says "rose" or "fell", so it
  // never claims nobody changed while the other list has players. "per minute" only for rates.
  const emptyText = (verb: string) =>
    `No player's ${label.toLowerCase()}${unit === 'per36' ? ' per minute' : ''} ${verb} by more than chance explains over the last ${games} games.`;
  const noneListed = (board?.improved.length ?? 0) === 0 && (board?.slumped.length ?? 0) === 0;
  const emptyImproved = emptyText(noneListed ? 'changed' : 'rose');
  const emptySlumped = emptyText(noneListed ? 'changed' : 'fell');
  const [upTitle, downTitle] = all ? ['', ''] : changeListTitles(stat);
  const earlyRead = board?.status === 'early_read';
  const improved = (board?.improved ?? []).filter(keep);
  const slumped = (board?.slumped ?? []).filter(keep);
  // Players shown; in All stats a player listed for several stats counts once.
  const shown = new Set((all ? windowBoards : board ? [board] : []).flatMap((b) => [...b.improved, ...b.slumped]).filter(keep).map((p) => p.id)).size;
  const shownText = `${shown} ${shown === 1 ? 'player' : 'players'} shown.`;
  const listed = (all ? windowBoards : board ? [board] : []).flatMap((b) => [...b.improved, ...b.slumped]);
  const rookiesUnknown = group === 'rookies' && listed.length > 0 && listed.every((p) => p.rookie === null);
  const checkedRule =
    `each played at least ${games + data.rules.earlier_min_games} games, ` +
    `averaged ${data.rules.min_minutes} or more minutes a game both in their earlier games and in the last ${games}, ` +
    `and played in the last ${data.rules.active_days} days`;

  return (
    <div className="space-y-4">
      <div className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4">
        <div className="grid grid-cols-2 gap-3 md:grid-cols-5">
          <label className="text-xs text-slate-400">
            Games
            <select ref={gamesRef} className={selectClass} value={games} onChange={(e) => setGames(Number(e.target.value))}>
              {data.windows.map((w) => (
                <option key={w.n} value={w.n}>{`Last ${w.n}`}</option>
              ))}
            </select>
          </label>
          <label className="text-xs text-slate-400">
            Stat
            <select className={selectClass} value={stat} onChange={(e) => setStat(e.target.value as ChangeStatKey | 'all')}>
              <option value="all">All stats</option>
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

      <p className="sr-only" aria-live="polite" data-testid="change-status">
        {all || board
          ? `${label}, last ${games} games${earlyRead ? ' (early read)' : ''}: ${shownText}`
          : `${label} over the last ${games} games isn't shown.`}
      </p>
      {all ? (
        <>
          <p className="text-sm text-slate-400" data-testid="change-summary">
            {`${shownText} Players were checked for each stat: ${checkedRule}. Season ${data.season}, games through ${data.through_date}.`}
          </p>
          {rookiesUnknown ? <p role="note" className="text-sm text-slate-400">This season’s rookies are not listed yet.</p> : null}
          <AllStats
            boards={windowBoards}
            notShown={statOptions.filter((o) => !windowBoards.some((b) => b.key === o.key)).map((o) => o.label)}
            games={games}
            keep={keep}
          />
        </>
      ) : !board ? (
        <div role="note" data-testid="change-not-shown" className="rounded-xl border border-slate-800 bg-surface-raised/70 p-4 text-sm text-slate-300">
          <p>
            {`${label} over the last ${games} games isn't shown: in past seasons this view could not tell real changes from chance well enough. `}
            {`Shown for ${label}: ${andList(shownIn.map((n) => `last ${n}`))} games.`}
          </p>
          <div className="mt-3 flex flex-wrap gap-2">
            {shownIn.map((n) => (
              <button
                key={n}
                type="button"
                onClick={() => {
                  setGames(n);
                  gamesRef.current?.focus();
                }}
                className="rounded-lg border border-slate-700 px-3 py-1.5 text-slate-200 hover:border-indigo-500 focus:outline-none focus:border-indigo-500"
              >
                {`Show last ${n} games`}
              </button>
            ))}
          </div>
        </div>
      ) : (
        <>
      <p className="text-sm text-slate-400" data-testid="change-summary">
        {shownText}{' '}
        {`${board.tested} players were checked: ${checkedRule}` +
          (board.min_den != null ? `, and ${minimumText(stat, board.min_den)} in each stretch.` : '.')}{' '}
        Season {data.season}, games through {data.through_date}.
      </p>
      <EarlyReadNote board={board} />
      {rookiesUnknown ? <p role="note" className="text-sm text-slate-400">This season’s rookies are not listed yet.</p> : null}

      <div className="grid grid-cols-1 gap-6 2xl:grid-cols-2">
        <List title={upTitle} rows={improved} total={board?.improved.length ?? 0} empty={emptyImproved} unit={unit} earlyRead={earlyRead} />
        <List title={downTitle} rows={slumped} total={board?.slumped.length ?? 0} empty={emptySlumped} unit={unit} earlyRead={earlyRead} />
      </div>
        </>
      )}
    </div>
  );
}
