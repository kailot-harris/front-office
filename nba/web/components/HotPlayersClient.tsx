'use client';

/**
 * Hot Players board: one row per player, ranked by how far their recent average sits from the
 * league's, with their usual level beside it. Describes games already played.
 *
 * Filters only hide rows: ranks and z-scores always compare a player with the whole league.
 * A stat that is not steady enough over a window (reliability 0.5 to 0.7) is listed greyed
 * by name, with no z-score, rank or sort; below 0.5 it is not shown (owner rule 2026-12-09).
 */
import React, { useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, ArrowUpDown } from 'lucide-react';
import { OutlierMarker, FO_OUTLIER_CSS } from '@/components/fo-shared/OutlierMarker';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamLogo } from '@/components/TeamLogo';
import { compareNullsLast } from '@/lib/standardScoreDisplay';
import { hotStat, type HotPlayer, type HotPlayersPayload, type HotStatKey } from '@/lib/hotPlayersTypes';

type SortKey = 'player' | 'team' | 'position' | 'minutes' | 'avg' | 'z' | 'usual_z' | 'diff';
type SortDir = 'asc' | 'desc';
const TEXT_KEYS: SortKey[] = ['player', 'team', 'position'];

const signed = (v: number | null) => (v === null ? '–' : `${v > 0 ? '+' : v < 0 ? '−' : ''}${Math.abs(v).toFixed(2)}`);

function sortValue(p: HotPlayer, key: SortKey, stat: HotStatKey): string | number | null {
  if (key === 'player' || key === 'team' || key === 'position') return p[key];
  return key === 'minutes' ? p.minutes : hotStat(p, stat, key);
}

/** The default window, or early in a season the longest one that has players yet. */
function startWindow(data: HotPlayersPayload | null): number {
  const filled = data?.windows.filter((w) => w.player_count > 0) ?? [];
  const want = data?.default_window ?? 9;
  return filled.length === 0 || filled.some((w) => w.games === want) ? want : Math.max(...filled.map((w) => w.games));
}

const selectClass =
  'mt-1 block w-full bg-surface border border-slate-800 text-sm text-slate-200 rounded-lg px-3 py-2 focus:outline-none focus:border-indigo-500';

export function HotPlayersClient({ data }: { data: HotPlayersPayload | null }) {
  const [games, setGames] = useState(() => startWindow(data));
  const [stat, setStat] = useState<HotStatKey>(data?.default_stat ?? 'pra');
  const [position, setPosition] = useState('all');
  const [conference, setConference] = useState('all');
  const [group, setGroup] = useState('all');
  const [sort, setSort] = useState<{ key: SortKey; dir: SortDir }>({ key: 'z', dir: 'desc' });

  const windowInfo = data?.windows.find((w) => w.games === games);
  const status = windowInfo?.stats.find((s) => s.key === stat)?.status ?? 'hidden';
  const ranked = status === 'ranked';
  const diffStatus = windowInfo?.stats.find((s) => s.key === stat)?.diff_status ?? 'hidden';
  const showDiff = ranked && diffStatus !== 'hidden';
  const activeSort =
    !ranked && !(TEXT_KEYS.includes(sort.key) || sort.key === 'minutes')
      ? { key: 'player' as const, dir: 'asc' as const }
      : sort.key === 'diff' && diffStatus !== 'ranked'
        ? { key: 'z' as const, dir: 'desc' as const }
        : sort;
  const { key: sortKey, dir: sortDir } = activeSort;

  const rows = useMemo(() => {
    const players = data?.boards.find((b) => b.games === games)?.players ?? [];
    return players
      .filter(
        (p) =>
          (position === 'all' || p.position === position) &&
          (conference === 'all' || p.conference === conference) &&
          (group === 'all' || p.rookie === true),
      )
      .sort((a, b) => {
        const x = sortValue(a, sortKey, stat);
        const y = sortValue(b, sortKey, stat);
        const c =
          typeof x === 'number' || typeof y === 'number'
            ? compareNullsLast(x as number | null, y as number | null, sortDir)
            : x === null || y === null
              ? Number(x === null) - Number(y === null)
              : (sortDir === 'asc' ? 1 : -1) * String(x).localeCompare(String(y));
        return c || a.player.localeCompare(b.player);
      });
  }, [data, games, stat, position, conference, group, sortKey, sortDir]);

  if (!data || data.boards.every((b) => b.players.length === 0)) {
    return (
      <p role="status" className="rounded-xl border border-slate-800 bg-surface-raised/70 p-6 text-sm text-slate-300">
        {!data
          ? 'The Hot Players data is not available right now.'
          : data.league_games < data.rules.min_league_games
            ? `Season ${data.season}: the board opens after ${data.rules.min_league_games} league games (${data.league_games} played so far).`
            : `Season ${data.season}: no player has played enough games yet.`}
      </p>
    );
  }

  const enough = (windowInfo?.player_count ?? 0) > 0;
  const rookiesUnknown = data.boards.find((b) => b.games === games)?.players.every((p) => p.rookie === null);
  const label = data.stats.find((s) => s.key === stat)?.label ?? stat;
  const lower = label.toLowerCase();
  const setSortKey = (key: SortKey) =>
    setSort(
      sortKey === key
        ? { key, dir: sortDir === 'desc' ? 'asc' : 'desc' }
        : { key, dir: TEXT_KEYS.includes(key) ? 'asc' : 'desc' },
    );

  const header = (key: SortKey, text: string, className: string, sortable = true) => {
    const on = sortKey === key;
    const Icon = on ? (sortDir === 'desc' ? ArrowDown : ArrowUp) : ArrowUpDown;
    return (
      <th scope="col" className={className} aria-sort={on ? (sortDir === 'desc' ? 'descending' : 'ascending') : undefined}>
        {sortable ? (
          <button type="button" onClick={() => setSortKey(key)} className="inline-flex min-h-6 items-center gap-1 hover:text-white">
            {text}
            <Icon className="h-3 w-3 shrink-0" aria-hidden="true" />
          </button>
        ) : (
          text
        )}
      </th>
    );
  };

  return (
    <div className="space-y-4">
      <style dangerouslySetInnerHTML={{ __html: FO_OUTLIER_CSS }} />
      <div className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4">
        <div className="grid grid-cols-2 gap-3 md:grid-cols-5">
          <label className="text-xs text-slate-400">
            Games
            <select className={selectClass} value={games} onChange={(e) => setGames(Number(e.target.value))}>
              {data.windows.map((w) => (
                <option key={w.games} value={w.games}>{`Last ${w.games}`}</option>
              ))}
            </select>
          </label>
          <label className="text-xs text-slate-400">
            Stat
            <select className={selectClass} value={stat} onChange={(e) => setStat(e.target.value as HotStatKey)}>
              {data.stats.map((s) => (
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

      {enough && (
        <p className="text-sm text-slate-400" data-testid="hot-players-summary" aria-live="polite">
          {rows.length} {rows.length === 1 ? 'player' : 'players'} shown. Scores compare each player with all{' '}
          {windowInfo?.player_count} who averaged {data.rules.min_minutes} or more minutes over their last {games} games and
          played in the last {data.rules.active_days} days. Season {data.season}, games through {data.through_date}.
        </p>
      )}

      {enough && status === 'early_read' && (
        <p role="note" className="rounded-lg border border-slate-800 p-3 text-sm text-slate-300">
          Early read: {lower} over {games} games change too much from game to game to rank players, so they are listed by name
          with no z-score.
        </p>
      )}

      {!enough ? (
        <p role="note" className="rounded-xl border border-slate-800 p-6 text-sm text-slate-300">
          Not enough players have played {games} games yet this season. Pick a shorter window.
        </p>
      ) : status === 'hidden' ? (
        <p role="note" className="rounded-xl border border-slate-800 p-6 text-sm text-slate-300">
          {label} over {games} games change too much from game to game to show. Pick a longer window or another stat.
        </p>
      ) : rows.length === 0 ? (
        <p className="rounded-xl border border-slate-800 p-6 text-sm text-slate-300">{group === 'rookies' && rookiesUnknown ? 'This season’s rookies are not listed yet.' : 'No players match these filters.'}</p>
      ) : (
        <div className="overflow-x-auto rounded-xl border border-slate-800 bg-surface-raised/70" tabIndex={0} role="region" aria-label="Hot Players table">
          <table className="w-full border-collapse text-left text-sm">
            <caption className="sr-only">{`${label}, last ${games} games, compared with the league`}</caption>
            <thead>
              <tr className="border-b border-slate-800 bg-surface/80 text-xs text-slate-400">
                <th scope="col" className="hidden px-3 py-3 text-center sm:table-cell">Rank</th>
                {header('player', 'Player', 'sticky left-0 z-10 bg-surface px-3 py-3')}
                {header('z', 'Z-score now', 'px-3 py-3 text-right', ranked)}
                {header('usual_z', 'Usual', 'px-3 py-3 text-right', ranked)}
                {showDiff && header('diff', 'Difference', 'px-3 py-3 text-right', diffStatus === 'ranked')}
                {header('avg', 'Average', 'px-3 py-3 text-right', ranked)}
                {header('team', 'Team', 'px-3 py-3')}
                {header('position', 'Pos', 'px-3 py-3')}
                {header('minutes', 'Minutes', 'px-3 py-3 text-right')}
              </tr>
            </thead>
            <tbody className={ranked ? 'text-slate-200' : 'text-slate-400'}>
              {rows.map((p) => {
                const z = hotStat(p, stat, 'z');
                const usual = hotStat(p, stat, 'usual_z');
                const usualAvg = hotStat(p, stat, 'usual_avg');
                return (
                  <tr key={p.player_id} data-testid="hot-player-row" className="border-b border-slate-800/60 last:border-0">
                    <td className="hidden px-3 py-2 text-center tabular-nums text-slate-400 sm:table-cell">{hotStat(p, stat, 'rank') ?? '–'}</td>
                    <th scope="row" className="sticky left-0 bg-surface px-3 py-2 font-semibold">
                      {ranked ? <span className="mr-2 font-normal tabular-nums text-slate-400 sm:hidden">{hotStat(p, stat, 'rank') ?? '–'}</span> : null}
                      <PlayerName id={p.player_id} name={p.player} />
                      {p.rookie ? <span className="ml-2 text-xs font-normal text-slate-400">Rookie</span> : null}
                    </th>
                    <td className="whitespace-nowrap px-3 py-2 text-right font-semibold tabular-nums">
                      <OutlierMarker z={z} peerLabel="players in the league" compact withStyles={false} /> {signed(z)}
                    </td>
                    <td className="px-3 py-2 text-right tabular-nums">{signed(usual)}</td>
                    {showDiff && (
                      <td className={`px-3 py-2 text-right tabular-nums${diffStatus === 'ranked' ? '' : ' text-slate-400'}`}>{signed(hotStat(p, stat, 'diff'))}</td>
                    )}
                    <td className="whitespace-nowrap px-3 py-2 text-right tabular-nums">
                      {hotStat(p, stat, 'avg')?.toFixed(1)}
                      <span className="block text-xs text-slate-400">{usualAvg === null ? 'no usual yet' : `usually ${usualAvg.toFixed(1)}`}</span>
                    </td>
                    <td className="px-3 py-2">
                      <TeamLink team={p.team} className="inline-flex min-h-6 items-center gap-2">
                        <TeamLogo team={p.team} size="xs" /> {p.team}
                      </TeamLink>
                    </td>
                    <td className="px-3 py-2">{p.position ?? '–'}</td>
                    <td className="px-3 py-2 text-right tabular-nums">{p.minutes.toFixed(1)}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
