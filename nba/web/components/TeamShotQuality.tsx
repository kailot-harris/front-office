'use client';

/**
 * Rolling shot quality on both ends (front-office#327, MB-3): a view on the Momentum
 * Board. Reads momentum_board.json's `team_shot_quality` block as published; nothing
 * is computed here except display formatting and the row order.
 *
 * Rules from the issue, enforced here and in the contract test:
 *  - the gap (actual minus expected eFG%) is always drawn with its interval;
 *  - when the interval includes zero the cell says so in words and shows no rank;
 *  - on the 5- and 10-game windows the shrinkage rules are stated beside the table.
 */
import React, { useId, useState } from 'react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { InfoTip } from '@/components/InfoTip';
import { signed } from '@/components/MomentumCharts';
import { FollowedMark, followedRowProps } from '@/components/fo-shared/FollowedHighlight';
import { useFollowedNba } from '@/lib/myTeams';
import type {
  TeamShotQualityBlock,
  TeamShotQualityEnd,
  TeamShotQualityMethods,
  TeamShotQualityRow,
} from '@/lib/momentumTypes';

export const SQ_NOT_DISTINGUISHABLE = 'not distinguishable from expected';
export const SQ_NO_RANK = 'no rank';

const pct = (v: number) => `${(v * 100).toFixed(1)}%`;
const pts = (v: number) => signed(v * 100, 1);
const ordinal = (n: number) => {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
};

type End = 'offence' | 'defence';

const Missing: React.FC<{ reason: string }> = ({ reason }) => (
  <span className="text-slate-400">
    <span aria-hidden="true">{'–'} </span>
    <span className="text-xs">{reason}</span>
  </span>
);

/**
 * Gap with its interval as a horizontal range on a fixed scale (+/- 15 eFG points)
 * with a zero line. Decorative: the same numbers are written out beside it.
 */
export const GapIntervalBar: React.FC<{ low: number; high: number; value: number }> = ({ low, high, value }) => {
  const W = 120;
  const H = 14;
  const LIM = 0.15;
  const x = (v: number) => ((Math.max(-LIM, Math.min(LIM, v)) + LIM) / (2 * LIM)) * W;
  return (
    <svg
      viewBox={`0 0 ${W} ${H}`}
      width={W}
      height={H}
      aria-hidden="true"
      focusable="false"
      className="inline-block align-middle text-slate-400"
      data-testid="sq-interval-bar"
    >
      <line x1={x(0)} x2={x(0)} y1={0} y2={H} stroke="currentColor" strokeDasharray="2 2" strokeWidth={1} />
      <line x1={x(low)} x2={x(high)} y1={H / 2} y2={H / 2} stroke="currentColor" strokeWidth={2} />
      <line x1={x(low)} x2={x(low)} y1={3} y2={H - 3} stroke="currentColor" strokeWidth={1.5} />
      <line x1={x(high)} x2={x(high)} y1={3} y2={H - 3} stroke="currentColor" strokeWidth={1.5} />
      <circle cx={x(value)} cy={H / 2} r={3} className="fill-slate-100" stroke="currentColor" />
    </svg>
  );
};

const reason = (e: TeamShotQualityEnd) => e.null_reasons?.row ?? 'not available';

/** Gap cell: value, interval drawn and written, the reading in words, and the rank or "no rank". */
export const GapCell: React.FC<{ end: TeamShotQualityEnd; of: number }> = ({ end, of }) => {
  if (end.gap === null || end.gap_low === null || end.gap_high === null) return <Missing reason={reason(end)} />;
  const zero = end.gap_interval_includes_zero === true;
  return (
    <span className="inline-flex flex-wrap items-center gap-x-2 gap-y-0.5" data-testid="sq-gap">
      <span className="font-mono tabular-nums">{pts(end.gap)}</span>
      <GapIntervalBar low={end.gap_low} high={end.gap_high} value={end.gap} />
      <span className="font-mono tabular-nums text-xs text-slate-300" data-testid="sq-gap-range">
        {pts(end.gap_low)} to {pts(end.gap_high)}
      </span>
      <span className={`text-xs ${zero ? 'text-slate-300' : 'font-semibold text-slate-100'}`} data-testid="sq-reading">
        {zero ? SQ_NOT_DISTINGUISHABLE : end.gap_reading}
      </span>
      <span className="text-[11px] text-slate-400" data-testid="sq-gap-rank">
        {zero || end.gap_rank === null ? SQ_NO_RANK : `${ordinal(end.gap_rank)} of ${of}`}
      </span>
    </span>
  );
};

const XefgCell: React.FC<{ end: TeamShotQualityEnd; of: number }> = ({ end, of }) =>
  end.xefg === null ? (
    <Missing reason={reason(end)} />
  ) : (
    <span className="whitespace-nowrap">
      <span className="font-mono tabular-nums" data-testid="sq-xefg">{pct(end.xefg)}</span>
      {end.xefg_rank !== null && (
        <span className="ml-1 text-[11px] text-slate-400">
          {ordinal(end.xefg_rank)} of {of}
        </span>
      )}
      {end.attempts !== null && <span className="ml-1 text-[11px] text-slate-400">({end.attempts} att.)</span>}
    </span>
  );

const ActualCell: React.FC<{ end: TeamShotQualityEnd }> = ({ end }) =>
  end.actual_efg === null ? (
    <Missing reason={reason(end)} />
  ) : (
    <span className="whitespace-nowrap font-mono tabular-nums" data-testid="sq-actual">
      {pct(end.actual_efg)}
    </span>
  );

const Head: React.FC<{ label: string; help: string; className?: string }> = ({ label, help, className = '' }) => (
  <th scope="col" className={`px-3 py-2 text-left font-semibold whitespace-nowrap ${className}`}>
    <span className="inline-flex items-center gap-0.5">
      {label}
      <InfoTip label={label}>{help}</InfoTip>
    </span>
  </th>
);

const HELP = {
  xefg_off:
    "The eFG% a league-average shooter would make on this team's shots, given where they were taken and what type they were. Ranked: 1st = the best shot mix.",
  xefg_def:
    "The eFG% a league-average shooter would make on the shots opponents took against this team. Ranked: 1st = the lowest (the best shot mix allowed).",
  actual_off: "The team's eFG% on the same shots.",
  actual_def: 'Opponents’ eFG% on the same shots.',
  gap_off:
    'Actual minus expected, in eFG percentage points, with a 95% range. Ranked (1st = most above expected) only when the range does not include zero.',
  gap_def:
    'Opponents’ actual minus expected, in eFG percentage points, with a 95% range. Ranked (1st = furthest below expected) only when the range does not include zero.',
};

const BTN =
  'min-h-8 rounded-md px-3 py-1 text-xs font-semibold transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent';
const btnState = (on: boolean) =>
  on ? 'bg-accent-600 text-white shadow-sm' : 'bg-slate-800/80 text-slate-300 hover:text-slate-100 hover:bg-slate-800';

/** Row order: by expected eFG% rank on the chosen end, unranked teams last. */
export const sortShotQualityRows = (rows: TeamShotQualityRow[], end: End): TeamShotQualityRow[] =>
  [...rows].sort((a, b) => {
    const ra = a[end].xefg_rank;
    const rb = b[end].xefg_rank;
    if (ra === null && rb === null) return a.team.localeCompare(b.team);
    if (ra === null) return 1;
    if (rb === null) return -1;
    return ra - rb || a.team.localeCompare(b.team);
  });

/** The Momentum Board view: every team, one window at a time, both ends. */
export const TeamShotQualityView: React.FC<{ block: TeamShotQualityBlock; methods?: TeamShotQualityMethods }> = ({
  block,
  methods,
}) => {
  const [win, setWin] = useState<string>(block.default_window);
  const [sortEnd, setSortEnd] = useState<End>('defence');
  const gid = useId();
  // My Teams (front-office#313); the highlight styles come from the Momentum page.
  const isFollowed = useFollowedNba();
  const w = block.by_window[win] ?? block.by_window[block.windows[0]];
  const league = block.league.by_window[w.window];
  const rows = sortShotQualityRows(w.rows, sortEnd);
  return (
    <section className="space-y-4" aria-labelledby={`${gid}-h`} data-testid="team-shot-quality-view">
      <div className="space-y-1">
        <h2 id={`${gid}-h`} className="text-lg font-semibold text-slate-100">
          Shot quality, both ends
        </h2>
        <p className="text-sm text-slate-400 max-w-3xl">
          Expected eFG% from where and how shots were taken, the eFG% actually made, and the gap between them with
          its 95% range, for each team&apos;s offence and for its opponents against its defence. The gap separates
          shot quality from hot or cold shooting. When a range includes zero the gap is {SQ_NOT_DISTINGUISHABLE} and
          has no rank.
        </p>
      </div>
      <div className="flex flex-wrap items-end gap-x-6 gap-y-3">
        <div>
          <div id={`${gid}-win`} className="mb-1 text-xs font-semibold text-slate-300">
            Games in window
          </div>
          <div role="group" aria-labelledby={`${gid}-win`} className="inline-flex flex-wrap gap-1.5">
            {block.windows.map((k) => (
              <button
                key={k}
                type="button"
                aria-pressed={w.window === k}
                onClick={() => setWin(k)}
                className={`${BTN} ${btnState(w.window === k)}`}
              >
                {block.by_window[k].label}
              </button>
            ))}
          </div>
        </div>
        <div>
          <div id={`${gid}-sort`} className="mb-1 text-xs font-semibold text-slate-300">
            Order by expected eFG%
          </div>
          <div role="group" aria-labelledby={`${gid}-sort`} className="inline-flex flex-wrap gap-1.5">
            {(
              [
                ['defence', 'Defence (allowed)'],
                ['offence', 'Offence'],
              ] as const
            ).map(([k, label]) => (
              <button
                key={k}
                type="button"
                aria-pressed={sortEnd === k}
                onClick={() => setSortEnd(k)}
                className={`${BTN} ${btnState(sortEnd === k)}`}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
      </div>
      {w.shrunk && (
        <div className="max-w-3xl rounded-md border border-slate-800 px-3 py-2 text-xs text-slate-300" data-testid="sq-shrink-note">
          <p className="font-semibold text-slate-200">Small window: values are shrunk</p>
          <ul className="mt-1 list-disc space-y-0.5 pl-4">
            <li>Expected eFG%, both ends: toward the team&apos;s own season value.</li>
            <li>Defensive gap: toward zero.</li>
            <li>Offensive gap: toward the team&apos;s own season gap.</li>
          </ul>
          <p className="mt-1 text-slate-400">The range keeps its unshrunk width.</p>
        </div>
      )}
      {league && league.xefg !== null && league.actual_efg !== null && (
        <p className="text-xs text-slate-400" data-testid="sq-league">
          League over these games: expected eFG% {pct(league.xefg)}, actual {pct(league.actual_efg)}, {league.attempts}{' '}
          attempts.
        </p>
      )}
      <div className="relative overflow-x-auto rounded-xl border border-slate-800">
        <table className="w-full min-w-[80rem] text-sm">
          <caption className="sr-only">Shot quality on offence and defence, {w.label.toLowerCase()}</caption>
          <thead className="bg-surface-raised/80 text-xs text-slate-300">
            <tr>
              <th scope="col" rowSpan={2} className="sticky left-0 z-10 bg-surface-raised px-3 py-2 text-left font-semibold align-bottom">
                Team
              </th>
              <th scope="colgroup" colSpan={3} className="border-b border-slate-800 px-3 pt-2 text-left font-semibold text-slate-200">
                Offence
              </th>
              <th scope="colgroup" colSpan={3} className="border-b border-l border-slate-800 px-3 pt-2 text-left font-semibold text-slate-200">
                Defence (opponents&apos; shots)
              </th>
            </tr>
            <tr>
              <Head label="Expected eFG%" help={HELP.xefg_off} />
              <Head label="Actual eFG%" help={HELP.actual_off} />
              <Head label="Gap (95% range)" help={HELP.gap_off} />
              <Head label="Expected eFG% allowed" help={HELP.xefg_def} className="border-l border-slate-800" />
              <Head label="Actual eFG% allowed" help={HELP.actual_def} />
              <Head label="Gap allowed (95% range)" help={HELP.gap_def} />
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr
                key={r.team}
                data-team={r.team}
                {...followedRowProps(isFollowed(r.team))}
                className={`border-t border-slate-800/70 ${r.ranked ? 'text-slate-200' : 'bg-slate-900/40 text-slate-400'}${
                  isFollowed(r.team) ? ' fo-followed' : ''
                }`}
              >
                <td className="sticky left-0 z-10 bg-surface px-3 py-2">
                  <span className="flex items-center gap-2">
                    <TeamLogo team={r.team} size="sm" />
                    <TeamLink team={r.team} className="font-semibold text-slate-100">
                      {r.team_name}
                    </TeamLink>
                    {isFollowed(r.team) ? <FollowedMark /> : null}
                    {!r.ranked && <span className="text-[11px] text-slate-400">unranked</span>}
                  </span>
                </td>
                <td className="px-3 py-2" data-end="offence">
                  <XefgCell end={r.offence} of={w.ranked_count} />
                </td>
                <td className="px-3 py-2">
                  <ActualCell end={r.offence} />
                </td>
                <td className="px-3 py-2" data-testid="sq-gap-offence">
                  <GapCell end={r.offence} of={w.ranked_count} />
                </td>
                <td className="border-l border-slate-800 px-3 py-2" data-end="defence">
                  <XefgCell end={r.defence} of={w.ranked_count} />
                </td>
                <td className="px-3 py-2">
                  <ActualCell end={r.defence} />
                </td>
                <td className="px-3 py-2" data-testid="sq-gap-defence">
                  <GapCell end={r.defence} of={w.ranked_count} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <TeamShotQualityNotes methods={methods} />
    </section>
  );
};

/** Method summary under the view. */
export const TeamShotQualityNotes: React.FC<{ methods?: TeamShotQualityMethods }> = ({ methods }) => (
  <div className="space-y-1 text-xs text-slate-400 max-w-3xl" data-testid="team-shot-quality-notes">
    <p>
      Ranges are {methods ? Math.round(methods.interval.level * 100) : 95}% intervals: the gap plus or minus 1.96
      standard errors of a league-average shooter&apos;s eFG% on the same shots. When a range includes zero the gap is{' '}
      {SQ_NOT_DISTINGUISHABLE} and is not ranked.
    </p>
    {methods && <p>{methods.shrinkage.windows}</p>}
    {methods && <p>{methods.actual_vs_box}</p>}
  </div>
);
