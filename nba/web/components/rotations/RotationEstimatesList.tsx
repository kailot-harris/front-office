'use client';
/**
 * Ranked pairings slot of /rotations/<team> (NBA_analytics#294, step 3).
 * Every tested pairing for the chosen stat and "minutes together" option from
 * the team's estimates file, ranked by estimated effect (or by minutes), each
 * with its margin-of-error bar on a shared axis with zero marked, its minutes,
 * a read ("clear of zero" / "too early to tell") and a Strong badge.
 *
 * The file is read at build time and passed down (static export; the list
 * needs every option at hand to switch without a request). Settings live in
 * the URL query (stat, min, sort, show; see lib/rotationEstimates.ts) and are
 * written back with history.replaceState, keeping the explorer's own params.
 *
 * Accessibility: the list is a real table whose cells carry text values
 * (effect, interval, minutes, read, badge); the bars are decorative
 * (aria-hidden) and repeat what the text says.
 */
import React, { useEffect, useId, useMemo, useState } from 'react';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import type { RotationEstimatesFile, RotationStatKey } from '@/lib/types';
import { ROTATION_CATEGORY_LABEL, ROTATION_CATEGORY_ORDER, ROTATION_STAT_META } from '@/lib/rotationsConfig';
import {
  ESTIMATE_STATS,
  ROTATION_ESTIMATES_MISSING_MESSAGE,
  type EstimatesSettings,
  axisPercent,
  estimateReadText,
  estimateRows,
  estimatesAxis,
  estimatesOption,
  estimatesQuery,
  parseEstimatesSettings,
} from '@/lib/rotationEstimates';
import { formatSigned } from '@/components/rotations/RotationCards';
import { PlayerName } from '@/components/playerDetail/PlayerName';

export interface RotationEstimatesListProps {
  /** This team's estimates file, or null when it has not been published. */
  estimates: RotationEstimatesFile | null;
}

const selectClass =
  'rounded-md border border-slate-700 bg-surface px-2 py-1 text-sm text-slate-100 focus:outline-none focus:ring-2 focus:ring-accent-400';
const linkClass = 'font-medium text-indigo-400 hover:underline';
const formatCount = (v: number): string => Math.round(v).toLocaleString('en-US');

export function RotationEstimatesList({ estimates }: RotationEstimatesListProps) {
  if (!estimates) {
    return (
      <p className="text-sm text-slate-400" data-testid="rotation-estimates-missing">
        {ROTATION_ESTIMATES_MISSING_MESSAGE}
      </p>
    );
  }
  return <EstimatesBody file={estimates} />;
}

/** Shown while the client reads the URL (Suspense fallback): the note only. */
export function RotationEstimatesFallback() {
  return <p className="text-sm text-slate-400">Loading ranked pairings.</p>;
}

function EstimatesBody({ file }: { file: RotationEstimatesFile }) {
  const searchParams = useSearchParams();
  const paramsKey = searchParams?.toString() ?? '';
  const [s, setS] = useState<EstimatesSettings>(() => parseEstimatesSettings(searchParams, file));
  const ids = useId();

  // URL -> state (back/forward, a pasted link).
  useEffect(() => {
    const next = parseEstimatesSettings(new URLSearchParams(paramsKey), file);
    setS((cur) =>
      cur.stat === next.stat && cur.min === next.min && cur.sort === next.sort && cur.show === next.show ? cur : next,
    );
  }, [paramsKey, file]);

  const update = (patch: Partial<EstimatesSettings>) => {
    const next = { ...s, ...patch };
    setS(next);
    if (typeof window !== 'undefined') {
      const q = estimatesQuery(window.location.search, next, file);
      // window.location.pathname keeps the deployed basePath (/front-office/nba);
      // Next's usePathname() leaves it out, which would rewrite the URL to a 404.
      const path = window.location.pathname;
      window.history.replaceState(window.history.state, '', `${path}${q ? `?${q}` : ''}${window.location.hash}`);
    }
  };

  const option = estimatesOption(file, s.min);
  const rows = useMemo(() => estimateRows(option, s), [option, s]);
  const axis = useMemo(() => estimatesAxis(rows), [rows]);
  const meta = ROTATION_STAT_META[s.stat];
  const zero = axisPercent(0, axis);
  const allForStat = option ? option.estimates.filter((e) => e.stat === s.stat).length : 0;

  return (
    <div className="space-y-4" data-testid="rotation-estimates">
      <p className="text-sm text-slate-300" data-testid="rotation-estimates-note">
        {`Every pairing tested for ${file.team}, ${file.season} season. Each bar is the margin of error around the adjusted estimate (a bootstrap interval); the thin vertical mark is zero. The order is by estimated effect, not by how sure we are: a pair near the top may still be noise. Early in the season most bars cross zero, which means too early to tell. Strong marks the few results that also pass the multiple-test check. `}
        <Link href="/rotations/methodology" className={linkClass}>
          How these estimates are made
        </Link>
      </p>

      <div className="flex flex-wrap gap-4" role="group" aria-label="Ranked pairings settings">
        <label className="flex flex-col gap-1 text-xs text-slate-400" htmlFor={`${ids}-stat`}>
          Stat
          <select
            id={`${ids}-stat`}
            className={selectClass}
            value={s.stat}
            onChange={(e) => update({ stat: e.target.value as RotationStatKey })}
            data-testid="rotation-estimates-stat"
          >
            {ROTATION_CATEGORY_ORDER.map((cat) => (
              <optgroup key={cat} label={ROTATION_CATEGORY_LABEL[cat]}>
                {ESTIMATE_STATS.filter((k) => ROTATION_STAT_META[k].category === cat).map((k) => (
                  <option key={k} value={k}>
                    {ROTATION_STAT_META[k].name}
                  </option>
                ))}
              </optgroup>
            ))}
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs text-slate-400" htmlFor={`${ids}-min`}>
          Minutes together
          <select
            id={`${ids}-min`}
            className={selectClass}
            value={String(s.min)}
            onChange={(e) => update({ min: Number(e.target.value) })}
            data-testid="rotation-estimates-min"
          >
            {file.minutes_options.map((m, i) => (
              <option key={m} value={String(m)}>
                {i === file.minutes_options.length - 1 ? `${m}+` : `${m}`}
              </option>
            ))}
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs text-slate-400" htmlFor={`${ids}-sort`}>
          Sort by
          <select
            id={`${ids}-sort`}
            className={selectClass}
            value={s.sort}
            onChange={(e) => update({ sort: e.target.value as EstimatesSettings['sort'] })}
            data-testid="rotation-estimates-sort"
          >
            <option value="effect">Estimated effect</option>
            <option value="minutes">Minutes together</option>
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs text-slate-400" htmlFor={`${ids}-show`}>
          Show
          <select
            id={`${ids}-show`}
            className={selectClass}
            value={s.show}
            onChange={(e) => update({ show: e.target.value as EstimatesSettings['show'] })}
            data-testid="rotation-estimates-show"
          >
            <option value="all">All pairings</option>
            <option value="clear">Only clear of zero</option>
          </select>
        </label>
      </div>

      <p className="text-xs text-slate-400" data-testid="rotation-estimates-floor">
        {`Pairs with fewer than ${formatCount(s.min)} minutes together are not listed at this setting.${
          meta.better ? ` ${meta.better === 'lower' ? 'Lower' : 'Higher'} ${meta.name} is better for ${file.team}.` : ''
        } Values are in ${meta.unit}.`}
      </p>

      {rows.length === 0 ? (
        <p className="text-sm text-slate-300" data-testid="rotation-estimates-empty">
          {allForStat === 0
            ? `No pairing has ${formatCount(s.min)} minutes together with an estimate for ${meta.name} yet.`
            : `None of the ${formatCount(allForStat)} pairings for ${meta.name} has a bar clear of zero at this setting.`}
        </p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full text-sm text-slate-200" data-testid="rotation-estimates-table">
            <caption className="sr-only">
              {`${file.team} pairings, ${meta.name}, at least ${formatCount(s.min)} minutes together, sorted by ${
                s.sort === 'effect' ? 'estimated effect' : 'minutes together'
              }`}
            </caption>
            <thead>
              <tr className="text-left text-xs text-slate-400">
                <th scope="col" className="py-1 pr-3 font-medium">#</th>
                <th scope="col" className="py-1 pr-3 font-medium">Pair</th>
                <th scope="col" className="py-1 pr-3 font-medium">Adjusted effect (margin of error)</th>
                <th scope="col" className="py-1 pr-3 font-medium min-w-[10rem]">
                  <span className="sr-only">Margin-of-error bar</span>
                </th>
                <th scope="col" className="py-1 pr-3 font-medium text-right">Minutes together</th>
                <th scope="col" className="py-1 font-medium">Read</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r, i) => {
                const left = axisPercent(r.interval_low, axis);
                const right = axisPercent(r.interval_high, axis);
                return (
                  <tr
                    key={`${r.player_a_id}-${r.player_b_id}`}
                    className="border-t border-slate-800"
                    data-testid="rotation-estimate-row"
                    data-strong={r.strong ? 'true' : 'false'}
                  >
                    <td className="py-1.5 pr-3 text-slate-400">{i + 1}</td>
                    <td className="py-1.5 pr-3">
                      {/* Inline, so a pair wraps inside a name as it always has; py-1.5 pads the inline box to 24 px (NBA_analytics#536). */}
                      <PlayerName id={r.player_a_id} name={r.player_a_name} className="py-1.5" />
                      {' and '}
                      <PlayerName id={r.player_b_id} name={r.player_b_name} className="py-1.5" />
                    </td>
                    <td className="py-1.5 pr-3 whitespace-nowrap" data-testid="rotation-estimate-effect">
                      {`${formatSigned(r.adjusted)} (${formatSigned(r.interval_low)} to ${formatSigned(r.interval_high)})`}
                    </td>
                    <td className="py-1.5 pr-3">
                      <div className="relative h-4 w-full" aria-hidden="true" data-testid="rotation-estimate-bar">
                        <div
                          className="absolute top-0 bottom-0 w-px bg-slate-400"
                          style={{ left: `${zero}%` }}
                          data-testid="rotation-estimate-zero"
                        />
                        <div
                          className={`absolute top-1.5 h-1 rounded ${r.clear_of_zero ? 'bg-indigo-400' : 'bg-slate-500'}`}
                          style={{ left: `${left}%`, width: `${Math.max(right - left, 0.5)}%` }}
                        />
                        <div
                          className="absolute top-0.5 h-3 w-1 -ml-0.5 rounded bg-slate-100"
                          style={{ left: `${axisPercent(r.adjusted, axis)}%` }}
                        />
                      </div>
                    </td>
                    <td className="py-1.5 pr-3 text-right tabular-nums">{formatCount(r.minutes)}</td>
                    <td className="py-1.5 whitespace-nowrap" data-testid="rotation-estimate-read">
                      {estimateReadText(r)}
                      {r.strong && (
                        <span
                          className="ml-2 rounded border border-emerald-500/60 px-1.5 py-0.5 text-xs font-semibold text-emerald-300"
                          data-testid="rotation-estimate-strong"
                        >
                          Strong
                        </span>
                      )}
                    </td>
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
