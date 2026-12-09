'use client';

/**
 * Rotation map (NBA_analytics#300, W2). Rows are players, columns are game
 * minutes. The season view shades each cell by the season on-court share for
 * minutes 1-48 plus one grouped overtime column (only when the team has played
 * overtime). The game selector switches to one game's minute-by-minute
 * on-court fractions, with this team's score margin along the bottom.
 *
 * Accessibility: the grid is a real table (row and column headers); every cell
 * carries screen-reader text naming the player, the minute and the share as a
 * percent, and a legend gives the values behind the shading.
 */
import React, { useId, useMemo, useState } from 'react';
import type { RotationMapFile, RotationMapGame } from '@/lib/types';
import { ROTATION_DATA_MISSING_MESSAGE } from '@/lib/rotationsConfig';
import { PlayerName } from '@/components/playerDetail/PlayerName';

export interface RotationMapProps {
  /** This team's map file, or null when it has not been published. */
  map: RotationMapFile | null;
  /**
   * Selected view (ESPN game id or SEASON_VIEW). When given, the picker is
   * controlled by the caller (the page keeps it in ?game=); otherwise the map
   * keeps its own state.
   */
  view?: string;
  onViewChange?: (view: string) => void;
  /** Game minute (1-based) marked across the player rows, from the game flow chart. */
  markerMinute?: number | null;
  /** Hover or tap on a game-view minute column (null on leave). Omitted = no link. */
  onMinuteHover?: (minute: number | null) => void;
  /** ESPN player id whose row is highlighted (box-score hover). */
  highlightPlayerId?: string | null;
}

export const SEASON_VIEW = 'season';
const REGULATION_MINUTES = 48;
const LEGEND_STEPS = [0, 0.25, 0.5, 0.75, 1] as const;
/** Minutes whose number is printed in the header row (quarter starts and the last regulation minute). */
const LABELLED_MINUTES = new Set([1, 13, 25, 37, 48]);

const pct = (share: number): string => `${Math.round(share * 100)}%`;
const signed = (n: number): string => (n > 0 ? `+${n}` : `${n}`);

/** Cell fill: the themed accent shade at an opacity equal to the share (0 transparent, 1 solid). */
const fill = (share: number): React.CSSProperties => ({
  backgroundColor: `rgb(var(--c-indigo-500) / ${Math.max(0, Math.min(1, share)).toFixed(3)})`,
});

/** Label for game minute m (1-based) of a game: regulation minutes by number, overtime as "OT1 minute 2". */
export function minuteLabel(m: number): string {
  if (m <= REGULATION_MINUTES) return `minute ${m}`;
  const ot = Math.floor((m - REGULATION_MINUTES - 1) / 5) + 1;
  const inOt = ((m - REGULATION_MINUTES - 1) % 5) + 1;
  return `OT${ot} minute ${inOt}`;
}

function gameOptionLabel(g: RotationMapGame): string {
  const final = g.margin.length ? g.margin[g.margin.length - 1] : 0;
  const result = final > 0 ? 'W' : final < 0 ? 'L' : 'T';
  return `${g.game_date} ${g.is_home ? 'vs' : 'at'} ${g.opponent} (${result} ${signed(final)})`;
}

interface Row {
  id: string;
  name: string;
  values: number[];
}

const cellBase = 'h-6 min-w-[0.85rem] border border-slate-800 p-0';
const headBase = 'px-0 pb-1 text-center align-bottom text-[10px] font-normal text-slate-400';

export function RotationMap({
  map,
  view: controlledView,
  onViewChange,
  markerMinute = null,
  onMinuteHover,
  highlightPlayerId = null,
}: RotationMapProps) {
  const selectId = useId();
  const [ownView, setOwnView] = useState<string>(SEASON_VIEW);
  const view = controlledView ?? ownView;
  const setView = (v: string) => {
    if (controlledView === undefined) setOwnView(v);
    onViewChange?.(v);
  };

  const names = useMemo(
    () => new Map((map?.players ?? []).map((p) => [p.player_id, p.player_name])),
    [map],
  );

  if (!map || map.players.length === 0) {
    return (
      <p className="text-sm text-slate-300" data-testid="rotation-map-missing">
        {ROTATION_DATA_MISSING_MESSAGE}
      </p>
    );
  }

  const game = view === SEASON_VIEW ? null : map.games.find((g) => g.game_id === view) ?? null;
  const hasOt = map.players.some((p) => p.ot_share !== null);

  let rows: Row[];
  let minutes: number;
  if (game) {
    minutes = game.margin.length;
    const order = new Map(map.players.map((p, i) => [p.player_id, i]));
    rows = game.players
      .map((p) => ({ id: p.player_id, name: names.get(p.player_id) ?? p.player_id, values: p.on_court }))
      .sort((a, b) => (order.get(a.id) ?? Infinity) - (order.get(b.id) ?? Infinity));
  } else {
    minutes = REGULATION_MINUTES;
    rows = map.players.map((p) => ({ id: p.player_id, name: p.player_name, values: p.share }));
  }
  const minuteNumbers = Array.from({ length: minutes }, (_, i) => i + 1);
  const valueWord = game ? 'on court for' : 'on court in';
  const valueTail = game ? 'of the minute' : 'of games';
  const marked = game ? markerMinute : null;
  const hover = game && onMinuteHover ? onMinuteHover : null;

  const caption = game
    ? `${map.team} rotation, ${gameOptionLabel(game)}: share of each minute on court, with the score margin (${map.team} minus opponent) at the end of each minute.`
    : `${map.team} rotation, ${map.season} season: share of games in which each player was on court at each game minute${hasOt ? ', plus overtime as one column' : ''}.`;

  return (
    <div className="space-y-3" data-testid="rotation-map">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <label htmlFor={selectId} className="mb-1 block text-xs font-semibold text-slate-300">
            Show
          </label>
          <select
            id={selectId}
            value={game ? game.game_id : SEASON_VIEW}
            onChange={(e) => setView(e.target.value)}
            className="min-h-8 rounded-md border border-slate-700 bg-surface-raised px-2 py-1 text-xs text-slate-100 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
          >
            <option value={SEASON_VIEW}>
              Season {map.season} ({map.games.length} {map.games.length === 1 ? 'game' : 'games'})
            </option>
            {map.games.map((g) => (
              <option key={g.game_id} value={g.game_id}>
                {gameOptionLabel(g)}
              </option>
            ))}
          </select>
        </div>
        <figure className="m-0" aria-labelledby={`${selectId}-legend`}>
          <figcaption id={`${selectId}-legend`} className="mb-1 text-xs font-semibold text-slate-300">
            {game ? 'Share of the minute on court' : 'Share of games on court'}
          </figcaption>
          <ul className="flex items-center gap-2 text-[11px] text-slate-300" data-testid="rotation-map-legend">
            {LEGEND_STEPS.map((s) => (
              <li key={s} className="flex items-center gap-1">
                <span aria-hidden="true" className="inline-block h-3 w-4 border border-slate-700" style={fill(s)} />
                {pct(s)}
              </li>
            ))}
          </ul>
        </figure>
      </div>

      <div
        className="overflow-x-auto rounded-md focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent"
        tabIndex={0}
        role="region"
        aria-label={`${map.team} rotation map grid`}
      >
        <table
          className="border-collapse text-xs"
          data-testid="rotation-map-table"
          data-view={game ? 'game' : 'season'}
          onMouseLeave={hover ? () => hover(null) : undefined}
        >
          <caption className="sr-only">{caption}</caption>
          <thead>
            <tr>
              <th scope="col" className="sticky left-0 bg-surface-raised pr-2 text-left align-bottom text-xs font-semibold text-slate-300">
                Player
              </th>
              {minuteNumbers.map((m) => {
                const visible = LABELLED_MINUTES.has(m) || (m > REGULATION_MINUTES && (m - REGULATION_MINUTES - 1) % 5 === 0);
                const text = m > REGULATION_MINUTES ? `OT${Math.floor((m - REGULATION_MINUTES - 1) / 5) + 1}` : `${m}`;
                return (
                  <th key={m} scope="col" className={headBase} data-marker={marked === m ? 'true' : undefined}>
                    {marked === m && (
                      <span aria-hidden="true" className="block leading-none text-amber-300" data-testid="rotation-map-marker-head">
                        ▼
                      </span>
                    )}
                    {visible ? (
                      <>
                        <span aria-hidden="true">{text}</span>
                        <span className="sr-only">{minuteLabel(m)}</span>
                      </>
                    ) : (
                      <span className="sr-only">{minuteLabel(m)}</span>
                    )}
                  </th>
                );
              })}
              {!game && hasOt && (
                <th scope="col" className={`${headBase} pl-1`}>
                  <span aria-hidden="true">OT</span>
                  <span className="sr-only">overtime, all periods</span>
                </th>
              )}
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => {
              const otShare = map.players.find((p) => p.player_id === r.id)?.ot_share ?? null;
              return (
                <tr
                  key={r.id}
                  data-testid="rotation-map-row"
                  data-player-id={r.id}
                  data-highlighted={highlightPlayerId === r.id ? 'true' : undefined}
                  className={highlightPlayerId === r.id ? 'outline outline-2 outline-amber-300' : undefined}
                >
                  <th scope="row" className="sticky left-0 whitespace-nowrap bg-surface-raised pr-2 text-left font-medium text-slate-200">
                    {highlightPlayerId === r.id && (
                      <span aria-hidden="true" className="mr-1 text-amber-300">
                        ▶
                      </span>
                    )}
                    <PlayerName id={r.id} name={r.name} />
                    {highlightPlayerId === r.id && <span className="sr-only"> (highlighted from the box score)</span>}
                  </th>
                  {minuteNumbers.map((m) => {
                    const v = r.values[m - 1] ?? 0;
                    const isMarked = marked === m;
                    return (
                      <td
                        key={m}
                        className={isMarked ? `${cellBase} border-x-2 border-x-amber-300` : cellBase}
                        style={isMarked ? { ...fill(v), boxShadow: 'inset 0 0 0 1px rgb(255 255 255 / 0.7)' } : fill(v)}
                        title={`${r.name}, ${minuteLabel(m)}: ${pct(v)}`}
                        data-minute={m}
                        data-marker={isMarked ? 'true' : undefined}
                        onMouseEnter={hover ? () => hover(m) : undefined}
                        onClick={hover ? () => hover(m) : undefined}
                      >
                        <span className="sr-only">{`${r.name}, ${minuteLabel(m)}, ${valueWord} ${pct(v)} ${valueTail}`}</span>
                      </td>
                    );
                  })}
                  {!game && hasOt && (
                    <td className={`${cellBase} border-l-2 border-l-slate-500`} style={fill(otShare ?? 0)} title={`${r.name}, overtime: ${pct(otShare ?? 0)}`}>
                      <span className="sr-only">{`${r.name}, overtime, on court for ${pct(otShare ?? 0)} of overtime minutes`}</span>
                    </td>
                  )}
                </tr>
              );
            })}
          </tbody>
          {game && (
            <tfoot>
              <tr data-testid="rotation-map-margin">
                <th scope="row" className="sticky left-0 whitespace-nowrap bg-surface-raised pr-2 pt-1 text-left font-medium text-slate-300">
                  Margin
                </th>
                {game.margin.map((v, i) => (
                  <td
                    key={i}
                    className={`px-0 pt-1 text-center text-[9px] tabular-nums ${v > 0 ? 'text-emerald-400' : v < 0 ? 'text-rose-400' : 'text-slate-400'}`}
                  >
                    <span aria-hidden="true">{signed(v)}</span>
                    <span className="sr-only">{`Margin after ${minuteLabel(i + 1)}: ${signed(v)}`}</span>
                  </td>
                ))}
              </tr>
            </tfoot>
          )}
        </table>
      </div>
      {game && (
        <p className="text-xs text-slate-400" data-testid="rotation-map-final">
          Final margin {signed(game.margin[game.margin.length - 1] ?? 0)} ({map.team} minus {game.opponent}).
        </p>
      )}
    </div>
  );
}
