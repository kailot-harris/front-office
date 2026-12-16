'use client';

/**
 * Explorer slot of /rotations/<team> (NBA_analytics#304, W3). Loads the team's
 * stints file for the chosen season at runtime (data/rotations/<team>_stints_
 * <season>.json under the basePath), lets the reader set any players on or off,
 * and shows raw ("unadjusted") splits for all 11 stats with minutes,
 * possessions and an approximate 95% interval. The numbers come from
 * lib/rotationSplits.ts (parity-tested against R).
 *
 * Sample tiers (docs/rotations_contract.md): under 100 split minutes a row is
 * grey, "very small sample: mostly noise", with no colour; from 100 up to the
 * stat's floor it is tagged "small sample"; at or above the floor it is shown
 * normally. Floors come from the cards file, else 300 for every stat. Colour is
 * never the only cue: every tier and direction also has a text label.
 *
 * Categories (NBA_analytics#317): rows are grouped under "Impact" and "Style"
 * headings. Only Impact rows get colour and a "(better)" / "(worse)" label;
 * Style rows (usage, shot mix, assist rate) show the difference plainly, since
 * neither direction is better or worse.
 *
 * URL: ?season=&on=&off= (rotationExplorerHref / parseRotationExplorerParams)
 * pre-sets the split, and the URL is kept in sync with history.replaceState as
 * the reader changes it. A season that is not in `seasons` (an old link to a
 * season whose stints are no longer published) falls back to the first,
 * current, season.
 *
 * Season control: a select when there are several seasons; with one season
 * (stints are published for the current season only) a plain, non-interactive
 * label.
 */
import React, { useEffect, useId, useMemo, useRef, useState } from 'react';
import { useSearchParams } from 'next/navigation';
import type { RotationFloors, RotationStatKey, RotationStintsFile } from '@/lib/types';
import { BASE_PATH } from '@/lib/basePath';
import {
  ROTATION_CATEGORY_LABEL,
  ROTATION_CATEGORY_ORDER,
  ROTATION_DATA_MISSING_MESSAGE,
  ROTATION_STAT_META,
  parseRotationExplorerParams,
  rotationExplorerHref,
  rotationTeamSlug,
} from '@/lib/rotationsConfig';
import {
  ROTATION_EXPLORER_SEASONS_FALLBACK,
  ROTATION_SMALL_SAMPLE_MINUTES,
  ROTATION_STAT_ORDER,
  computeSplit,
  prepareStints,
  resolveFloors,
  sampleTier,
  type PreparedStints,
  type SampleTier,
  type StatSplit,
} from '@/lib/rotationSplits';
import { PlayerName } from '@/components/playerDetail/PlayerName';


export interface RotationExplorerProps {
  /** Upper-case team code, e.g. "NYK". */
  team: string;
  /** Seasons with stint files, newest first (index.json `seasons`); the first is the default. */
  seasons?: readonly string[];
  /** Per-stat floors from the team's cards file, or null when it has not been published. */
  floors?: RotationFloors | null;
  /**
   * Seasons whose stints file was published with this build (checked at build
   * time). Any other season shows the not-published message without a request.
   * Omitted: unknown, so every season is fetched (a 404 is the missing state).
   */
  publishedSeasons?: readonly string[];
}

/**
 * What the explorer slot shows before the client takes over (the static HTML):
 * the not-published message when no season's stints file was published, else a
 * loading line.
 */
export function RotationExplorerFallback({ published }: { published?: readonly string[] }) {
  if (published && published.length === 0) {
    return (
      <p className="text-sm text-slate-400" data-testid="rotation-explorer-missing">
        {ROTATION_DATA_MISSING_MESSAGE}
      </p>
    );
  }
  return (
    <p className="text-sm text-slate-400" data-testid="rotation-explorer-loading">
      Loading the explorer...
    </p>
  );
}

type Choice = 'any' | 'on' | 'off';

type LoadState =
  | { status: 'loading' }
  | { status: 'missing' }
  | { status: 'error' }
  | { status: 'ready'; file: RotationStintsFile; prepared: PreparedStints };

/** Runtime URL of a stints file, always through the basePath helper. */
export const rotationStintsUrl = (team: string, season: string): string =>
  `${BASE_PATH}/data/rotations/${rotationTeamSlug(team)}_stints_${season}.json`;

const fmt1 = (v: number): string => v.toFixed(1);
const signed1 = (v: number): string => {
  const r = Math.round(v * 10) / 10;
  if (r === 0) return '0.0';
  return `${r > 0 ? '+' : '-'}${Math.abs(r).toFixed(1)}`;
};
const count = (v: number): string => Math.round(v).toLocaleString('en-US');

const TIER_LABEL: Record<SampleTier, string> = {
  noise: 'very small sample: mostly noise',
  small: 'small sample',
  normal: 'enough minutes',
};

/** "better" / "worse" for an Impact stat; always null for a Style stat. */
export function directionWord(stat: RotationStatKey, diff: number): string | null {
  const { better, category } = ROTATION_STAT_META[stat];
  const r = Math.round(diff * 10) / 10;
  if (category !== 'impact' || !better || r === 0) return null;
  const up = r > 0;
  return (better === 'higher') === up ? 'better' : 'worse';
}

function sameList(a: readonly string[], b: readonly string[]): boolean {
  return a.length === b.length && a.every((x, i) => x === b[i]);
}

interface Selection {
  season: string;
  on: string[];
  off: string[];
}

function selectionFromParams(params: URLSearchParams | null, seasons: readonly string[]): Selection {
  const p = parseRotationExplorerParams(params ?? new URLSearchParams());
  const season = p.season && seasons.includes(p.season) ? p.season : seasons[0];
  return { season, on: p.on, off: p.off };
}

const sel0 = (params: URLSearchParams | null, seasons: readonly string[]): string =>
  selectionFromParams(params, seasons).season;

export function RotationExplorer({
  team,
  seasons: seasonsProp,
  floors: floorsProp = null,
  publishedSeasons,
}: RotationExplorerProps) {
  const seasons = seasonsProp && seasonsProp.length > 0 ? seasonsProp : ROTATION_EXPLORER_SEASONS_FALLBACK;
  const floors = useMemo(() => resolveFloors(floorsProp), [floorsProp]);
  const searchParams = useSearchParams();
  // Only the explorer's own params: the ranked list writes stat/min/sort/show
  // to the same query, and a change there must not reset the selection.
  const paramsKey = (() => {
    const q = new URLSearchParams();
    for (const k of ['season', 'on', 'off']) {
      const v = searchParams?.get(k);
      if (v !== null && v !== undefined) q.set(k, v);
    }
    return q.toString();
  })();
  const [sel, setSel] = useState<Selection>(() => selectionFromParams(searchParams, seasons));
  const [load, setLoad] = useState<LoadState>(() =>
    publishedSeasons && !publishedSeasons.includes(sel0(searchParams, seasons))
      ? { status: 'missing' }
      : { status: 'loading' },
  );
  const cache = useRef(new Map<string, LoadState>());
  const ids = useId();

  // URL -> state (a card link clicked on this page, back/forward).
  useEffect(() => {
    const next = selectionFromParams(new URLSearchParams(paramsKey), seasons);
    if (!paramsKey) return;
    setSel((cur) =>
      cur.season === next.season && sameList(cur.on, next.on) && sameList(cur.off, next.off) ? cur : next,
    );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [paramsKey]);

  // Load the season's stints file (cached per season).
  useEffect(() => {
    let cancelled = false;
    if (publishedSeasons && !publishedSeasons.includes(sel.season)) {
      setLoad({ status: 'missing' });
      return;
    }
    const hit = cache.current.get(sel.season);
    if (hit) {
      setLoad(hit);
      return;
    }
    setLoad({ status: 'loading' });
    (async () => {
      let state: LoadState;
      try {
        const res = await fetch(rotationStintsUrl(team, sel.season));
        if (res.status === 404) state = { status: 'missing' };
        else if (!res.ok) state = { status: 'error' };
        else {
          const file = (await res.json()) as RotationStintsFile;
          state = { status: 'ready', file, prepared: prepareStints(file) };
        }
      } catch {
        state = { status: 'error' };
      }
      if (state.status !== 'error') cache.current.set(sel.season, state);
      if (!cancelled) setLoad(state);
    })();
    return () => {
      cancelled = true;
    };
    // publishedSeasons is fixed at build time.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [team, sel.season]);

  const update = (next: Selection) => {
    setSel(next);
    if (typeof window === 'undefined') return;
    const href = rotationExplorerHref(team, next);
    const query = href.split('?')[1].split('#')[0];
    const url = `${window.location.pathname}?${query}${window.location.hash || '#explorer'}`;
    window.history.replaceState(window.history.state, '', url);
  };

  const roster = useMemo(() => {
    if (load.status !== 'ready') return [];
    const mins = new Map<string, number>();
    load.prepared.lineups.forEach((l, i) => {
      for (const id of l) mins.set(id, (mins.get(id) ?? 0) + load.prepared.minutes[i]);
    });
    return load.file.players
      .map((p) => ({ id: String(p.player_id), name: p.player_name, minutes: mins.get(String(p.player_id)) ?? 0 }))
      .sort((a, b) => b.minutes - a.minutes || a.name.localeCompare(b.name));
  }, [load]);

  const rosterIds = useMemo(() => new Set(roster.map((r) => r.id)), [roster]);
  const activeOn = sel.on.filter((id) => rosterIds.has(id));
  const activeOff = sel.off.filter((id) => rosterIds.has(id));
  const ignored = load.status === 'ready' ? [...sel.on, ...sel.off].filter((id) => !rosterIds.has(id)) : [];

  const result = useMemo(() => {
    if (load.status !== 'ready' || (activeOn.length === 0 && activeOff.length === 0)) return null;
    return computeSplit(load.prepared, { on: activeOn, off: activeOff });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [load, activeOn.join(','), activeOff.join(',')]);

  const choiceOf = (id: string): Choice => (sel.on.includes(id) ? 'on' : sel.off.includes(id) ? 'off' : 'any');
  const setChoice = (id: string, choice: Choice) => {
    const on = sel.on.filter((x) => x !== id);
    const off = sel.off.filter((x) => x !== id);
    if (choice === 'on') on.push(id);
    if (choice === 'off') off.push(id);
    update({ ...sel, on, off });
  };

  const nameOf = (id: string): string => roster.find((r) => r.id === id)?.name ?? id;

  return (
    <div className="space-y-4" data-testid="rotation-explorer">
      <p className="text-sm text-slate-300">
        Set any players on or off to compare the team&apos;s stats in the stints that match (the split) with the rest
        of its stints (the comparison). All figures here are <strong>unadjusted</strong>: plain on/off numbers, not
        adjusted for the other players on the floor.
      </p>

      <div className="flex flex-wrap items-end gap-4">
        {seasons.length > 1 ? (
          <div>
            <label htmlFor={`${ids}-season`} className="block text-xs text-slate-400">
              Season
            </label>
            <select
              id={`${ids}-season`}
              data-testid="rotation-explorer-season"
              className="rounded-md border border-slate-700 bg-surface-raised px-2 py-1 text-sm text-slate-100"
              value={sel.season}
              onChange={(e) => update({ ...sel, season: e.target.value })}
            >
              {seasons.map((s) => (
                <option key={s} value={s}>
                  {s}
                </option>
              ))}
            </select>
          </div>
        ) : (
          <div>
            <p className="text-xs text-slate-400">Season</p>
            <p className="py-1 text-sm text-slate-100" data-testid="rotation-explorer-season">
              {sel.season}
            </p>
          </div>
        )}
        {(sel.on.length > 0 || sel.off.length > 0) && (
          <button
            type="button"
            className="rounded-md border border-slate-700 px-3 py-1 text-sm text-slate-200 hover:bg-slate-800"
            onClick={() => update({ ...sel, on: [], off: [] })}
          >
            Clear players
          </button>
        )}
      </div>

      {load.status === 'loading' && (
        <p className="text-sm text-slate-400" role="status" data-testid="rotation-explorer-loading">
          Loading {sel.season} rotation data...
        </p>
      )}
      {load.status === 'missing' && (
        <p className="text-sm text-slate-400" data-testid="rotation-explorer-missing">
          {ROTATION_DATA_MISSING_MESSAGE}
        </p>
      )}
      {load.status === 'error' && (
        <p className="text-sm text-rose-400" role="alert" data-testid="rotation-explorer-error">
          The rotation data could not be loaded. Try reloading the page.
        </p>
      )}

      {load.status === 'ready' && (
        <div className="grid grid-cols-1 gap-4 xl:grid-cols-[minmax(0,20rem)_minmax(0,1fr)]">
          <div className="space-y-2">
            <h3 className="text-base font-semibold text-slate-100">{`${sel.season} roster`}</h3>
            <ul className="max-h-[32rem] space-y-1 overflow-y-auto pr-1" data-testid="rotation-explorer-roster">
              {roster.map((p) => (
                <li key={p.id}>
                  <fieldset className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-md border border-slate-800 px-2 py-1">
                    <legend className="sr-only">{p.name}</legend>
                    <span className="min-w-[9rem] flex-1 text-sm text-slate-100">
                      <PlayerName id={p.id} name={p.name} />
                      <span className="ml-1 text-xs text-slate-400" aria-hidden="true">{`${count(p.minutes)} min`}</span>
                    </span>
                    {(['any', 'on', 'off'] as const).map((c) => (
                      <label key={c} className="flex items-center gap-1 text-xs text-slate-300">
                        {/* WCAG 2.5.8: a 13 px radio is under the 24 px minimum once the name above it is a 24 px
                            target. Scaling draws and hit-tests it at 24 px without touching layout, so the roster
                            rows keep their height and wrapping. The origin keeps the growth off the label text. */}
                        <input
                          className="origin-[70%_50%] scale-[1.85]"
                          type="radio"
                          name={`${ids}-player-${p.id}`}
                          value={c}
                          checked={choiceOf(p.id) === c}
                          onChange={() => setChoice(p.id, c)}
                        />
                        {c === 'any' ? 'Either' : c === 'on' ? 'On' : 'Off'}
                      </label>
                    ))}
                  </fieldset>
                </li>
              ))}
            </ul>
          </div>

          <div className="space-y-3" data-testid="rotation-explorer-results">
            {ignored.length > 0 && (
              <p className="text-xs text-amber-300" data-testid="rotation-explorer-ignored">
                {`Not on the ${sel.season} roster, so left out of the split: ${ignored.join(', ')}.`}
              </p>
            )}
            {!result ? (
              <p className="text-sm text-slate-400" data-testid="rotation-explorer-prompt">
                Choose at least one player to set on or off.
              </p>
            ) : (
              <SplitTable
                result={result}
                floors={floors}
                onNames={activeOn.map(nameOf)}
                offNames={activeOff.map(nameOf)}
                season={sel.season}
              />
            )}
          </div>
        </div>
      )}
    </div>
  );
}

function splitLabel(onNames: string[], offNames: string[]): string {
  const parts: string[] = [];
  if (onNames.length) parts.push(`${onNames.join(', ')} on`);
  if (offNames.length) parts.push(`${offNames.join(', ')} off`);
  return parts.join('; ');
}

function SplitTable({
  result,
  floors,
  onNames,
  offNames,
  season,
}: {
  result: ReturnType<typeof computeSplit>;
  floors: RotationFloors;
  onNames: string[];
  offNames: string[];
  season: string;
}) {
  const label = splitLabel(onNames, offNames);
  return (
    <div className="space-y-2">
      <p className="text-sm text-slate-200" data-testid="rotation-explorer-summary">
        {`Split (${label}): ${fmt1(result.splitMinutes)} minutes, ${count(result.splitPossessions)} possessions, ${result.splitGames} games. Comparison (the rest): ${fmt1(result.comparisonMinutes)} minutes, ${count(result.comparisonPossessions)} possessions.`}
      </p>
      {result.splitMinutes < ROTATION_SMALL_SAMPLE_MINUTES && (
        <p className="text-xs text-slate-400" data-testid="rotation-explorer-noise-note">
          {`Under ${ROTATION_SMALL_SAMPLE_MINUTES} minutes the split is very small: mostly noise.`}
        </p>
      )}
      <div className="overflow-x-auto">
        <table className="min-w-full text-sm" data-testid="rotation-explorer-table">
          <caption className="sr-only">{`Unadjusted split for ${label}, ${season}`}</caption>
          <thead>
            <tr className="border-b border-slate-800 text-left text-xs text-slate-400">
              <th scope="col" className="py-1 pr-3 font-medium">Stat</th>
              <th scope="col" className="py-1 pr-3 text-right font-medium">Split</th>
              <th scope="col" className="py-1 pr-3 text-right font-medium">Comparison</th>
              <th scope="col" className="py-1 pr-3 text-right font-medium">Difference (unadjusted)</th>
              <th scope="col" className="py-1 pr-3 text-right font-medium">Approximate 95% interval, unadjusted</th>
              <th scope="col" className="py-1 font-medium">Sample</th>
            </tr>
          </thead>
          {ROTATION_CATEGORY_ORDER.map((category) => (
            <tbody key={category} data-testid={`rotation-explorer-group-${category}`}>
              <tr className="border-b border-slate-800">
                <th
                  scope="rowgroup"
                  colSpan={6}
                  className="pt-3 pb-1 text-left text-xs font-semibold uppercase tracking-wide text-slate-300"
                  data-testid="rotation-explorer-group-heading"
                >
                  {ROTATION_CATEGORY_LABEL[category]}
                  {category === 'style' && (
                    <span className="ml-2 font-normal normal-case tracking-normal text-slate-400">
                      Neither direction is better or worse.
                    </span>
                  )}
                </th>
              </tr>
              {ROTATION_STAT_ORDER.filter((stat) => ROTATION_STAT_META[stat].category === category).map((stat) => (
                <StatRow
                  key={stat}
                  stat={stat}
                  s={result.stats[stat]}
                  tier={sampleTier(result.splitMinutes, floors[stat])}
                  floor={floors[stat]}
                />
              ))}
            </tbody>
          ))}
        </table>
      </div>
      <p className="text-xs text-slate-400">
        Ratings are points per 100 possessions; the other stats are percentages, and their differences are percentage
        points. Only Impact rows are marked better or worse; Style rows describe how the team plays. Usage is the combined share of the team&apos;s plays used by the players set on (not shown when no
        player is on). The interval is an approximate 95% interval, unadjusted: the difference plus or minus 1.96
        game-clustered standard errors. It is not shown when a side has fewer than 2 games.
      </p>
    </div>
  );
}

function StatRow({
  stat,
  s,
  tier,
  floor,
}: {
  stat: RotationStatKey;
  s: StatSplit | undefined;
  tier: SampleTier;
  floor: number;
}) {
  const meta = ROTATION_STAT_META[stat];
  const name = meta.name.charAt(0).toUpperCase() + meta.name.slice(1);
  const grey = tier === 'noise';
  const rowClass = grey ? 'border-b border-slate-800 text-slate-400' : 'border-b border-slate-800 text-slate-200';
  const word = !grey && s?.difference != null ? directionWord(stat, s.difference) : null;
  const diffColour =
    !word ? '' : word === 'better' ? 'text-emerald-400' : 'text-rose-400';
  return (
    <tr
      className={rowClass}
      data-testid="rotation-explorer-row"
      data-stat={stat}
      data-tier={tier}
      data-category={meta.category}
    >
      <th scope="row" className="py-1 pr-3 text-left font-normal">
        {name}
      </th>
      {!s ? (
        <td colSpan={4} className="py-1 pr-3 text-right text-slate-400">
          Shown when at least one player is set on
        </td>
      ) : (
        <>
          <td className="py-1 pr-3 text-right tabular-nums">{s.split == null ? 'n/a' : fmt1(s.split)}</td>
          <td className="py-1 pr-3 text-right tabular-nums">{s.comparison == null ? 'n/a' : fmt1(s.comparison)}</td>
          <td className={`py-1 pr-3 text-right tabular-nums ${diffColour}`} data-testid="rotation-explorer-diff">
            {s.difference == null ? 'n/a' : signed1(s.difference)}
            {word && <span className="ml-1 text-xs">{`(${word})`}</span>}
          </td>
          <td className="py-1 pr-3 text-right tabular-nums" data-testid="rotation-explorer-interval">
            {s.intervalLow == null || s.intervalHigh == null
              ? 'not shown'
              : `${signed1(s.intervalLow)} to ${signed1(s.intervalHigh)}`}
          </td>
        </>
      )}
      <td className="py-1 text-xs" data-testid="rotation-explorer-tier">
        {tier === 'normal' ? (
          <span className="text-slate-400">{TIER_LABEL.normal}</span>
        ) : tier === 'small' ? (
          <span className="rounded border border-amber-400/60 px-1 text-amber-300">
            {TIER_LABEL.small}
            <span className="sr-only">{`: under the ${count(floor)}-minute floor for this stat`}</span>
          </span>
        ) : (
          <span>{TIER_LABEL.noise}</span>
        )}
      </td>
    </tr>
  );
}
