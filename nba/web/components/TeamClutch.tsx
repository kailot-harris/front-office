'use client';

/**
 * Team clutch exposure (front-office#326, MB-2): a view on the Momentum Board and a
 * section on team pages. Reads momentum_board.json's `team_clutch` block as
 * published; nothing is computed here except display formatting.
 *
 * Rules from the issue, enforced here and in the contract test:
 *  - the possession count sits beside every rate;
 *  - clutch net rating is drawn with its interval and never shows a rank;
 *  - an interval that includes zero is read as "not distinguishable from even".
 */
import React, { useId, useState } from 'react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { InfoTip } from '@/components/InfoTip';
import { signed } from '@/components/MomentumCharts';
import { FollowedMark, followedRowProps } from '@/components/fo-shared/FollowedHighlight';
import { useFollowedNba } from '@/lib/myTeams';
import type { TeamClutchBlock, TeamClutchMethods, TeamClutchRow } from '@/lib/momentumTypes';

export const NOT_DISTINGUISHABLE = 'not distinguishable from even';

const pct = (v: number) => `${(v * 100).toFixed(1)}%`;
const poss = (v: number | null) => (v === null ? '0 poss.' : `${v.toFixed(1)} poss.`);
const ordinal = (n: number) => {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
};

const Missing: React.FC<{ reason: string }> = ({ reason }) => (
  <span className="text-slate-400">
    <span aria-hidden="true">{'–'} </span>
    <span className="text-xs">{reason}</span>
  </span>
);

/** Possession count shown beside a rate. */
const Poss: React.FC<{ value: number | null }> = ({ value }) => (
  <span className="ml-1 text-[11px] text-slate-400" data-testid="clutch-poss">
    ({poss(value)})
  </span>
);

/**
 * Net rating with its interval as a horizontal range on a fixed scale with a zero
 * line. Decorative: the same numbers are written out beside it.
 */
export const IntervalBar: React.FC<{ low: number; high: number; value: number }> = ({ low, high, value }) => {
  const W = 120;
  const H = 14;
  const LIM = 150;
  const x = (v: number) => ((Math.max(-LIM, Math.min(LIM, v)) + LIM) / (2 * LIM)) * W;
  return (
    <svg
      viewBox={`0 0 ${W} ${H}`}
      width={W}
      height={H}
      aria-hidden="true"
      focusable="false"
      className="inline-block align-middle text-slate-400"
      data-testid="clutch-interval-bar"
    >
      <line x1={x(0)} x2={x(0)} y1={0} y2={H} stroke="currentColor" strokeDasharray="2 2" strokeWidth={1} />
      <line x1={x(low)} x2={x(high)} y1={H / 2} y2={H / 2} stroke="currentColor" strokeWidth={2} />
      <line x1={x(low)} x2={x(low)} y1={3} y2={H - 3} stroke="currentColor" strokeWidth={1.5} />
      <line x1={x(high)} x2={x(high)} y1={3} y2={H - 3} stroke="currentColor" strokeWidth={1.5} />
      <circle cx={x(value)} cy={H / 2} r={3} className="fill-slate-100" stroke="currentColor" />
    </svg>
  );
};

/** Net rating cell: value, interval drawn and written, the reading in words, possessions. */
export const NetRatingCell: React.FC<{ row: TeamClutchRow }> = ({ row }) => {
  if (row.clutch_net_rtg === null || row.clutch_net_rtg_low === null || row.clutch_net_rtg_high === null) {
    return <Missing reason={row.null_reasons?.clutch_net_rtg ?? row.null_reasons?.row ?? 'not available'} />;
  }
  const even = row.clutch_net_rtg_interval_includes_zero === true;
  return (
    <span className="inline-flex flex-wrap items-center gap-x-2 gap-y-0.5" data-testid="clutch-net-rtg">
      <span className="font-mono tabular-nums">{signed(row.clutch_net_rtg, 1)}</span>
      <IntervalBar low={row.clutch_net_rtg_low} high={row.clutch_net_rtg_high} value={row.clutch_net_rtg} />
      <span className="font-mono tabular-nums text-xs text-slate-300">
        {signed(row.clutch_net_rtg_low, 1)} to {signed(row.clutch_net_rtg_high, 1)}
      </span>
      <Poss value={row.clutch_possessions} />
      <span className={`text-xs ${even ? 'text-slate-300' : 'font-semibold text-slate-100'}`} data-testid="clutch-reading">
        {even ? NOT_DISTINGUISHABLE : row.clutch_net_rtg_reading}
      </span>
    </span>
  );
};

const RankNote: React.FC<{ rank: number | null; of: number }> = ({ rank, of }) =>
  rank === null ? null : (
    <span className="ml-1 text-[11px] text-slate-400">
      {ordinal(rank)} of {of}
    </span>
  );

const ExposureCell: React.FC<{ row: TeamClutchRow; teamCount: number }> = ({ row, teamCount }) =>
  row.clutch_games === null || row.clutch_exposure_rate === null ? (
    <Missing reason={row.null_reasons?.row ?? 'not available'} />
  ) : (
    <span className="whitespace-nowrap">
      <span className="font-mono tabular-nums">
        {row.clutch_games} of {row.games_played} ({pct(row.clutch_exposure_rate)})
      </span>
      <Poss value={row.clutch_possessions} />
      <RankNote rank={row.clutch_exposure_rank} of={teamCount} />
    </span>
  );

const RecordCell: React.FC<{ row: TeamClutchRow; teamCount: number }> = ({ row, teamCount }) =>
  row.clutch_wins === null || row.clutch_losses === null ? (
    <Missing reason={row.null_reasons?.row ?? 'not available'} />
  ) : (
    <span className="whitespace-nowrap">
      <span className="font-mono tabular-nums">
        {row.clutch_wins}-{row.clutch_losses}
        {row.clutch_win_pct !== null ? ` (${pct(row.clutch_win_pct)})` : ''}
      </span>
      <Poss value={row.clutch_possessions} />
      <RankNote rank={row.clutch_record_rank} of={teamCount} />
    </span>
  );

const YoyCell: React.FC<{ row: TeamClutchRow }> = ({ row }) =>
  row.clutch_win_pct_yoy_delta == null ? (
    <Missing reason={row.clutch_win_pct_yoy_delta_null_reason ?? 'not available'} />
  ) : (
    <span className="whitespace-nowrap font-mono tabular-nums">
      {signed(row.clutch_win_pct_yoy_delta * 100, 1)} percentage points
      {row.clutch_games_last_season != null && (
        <span className="ml-1 text-[11px] text-slate-400">({row.clutch_games_last_season} clutch games last season)</span>
      )}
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
  exposure:
    'Games that reached clutch time (4th quarter or overtime, 5:00 or less left, score within 5) out of games played. Ranked: 1st = most clutch games.',
  record: 'Wins and losses in those clutch games. Ranked by clutch win %.',
  possessions: 'Clutch possessions, the team’s own and its opponents’.',
  net: 'Points scored minus allowed per 100 clutch possessions, with a 95% interval. Not ranked: small samples make it too uncertain to order teams.',
  yoy: 'Change in clutch win % from last season, measured against the league average each season: (team minus league, this season) minus (team minus league, last season). Percentage points.',
};

/** The Momentum Board view: every team, one window at a time. */
export const TeamClutchView: React.FC<{ block: TeamClutchBlock; methods?: TeamClutchMethods }> = ({ block, methods }) => {
  const [win, setWin] = useState<string>(block.default_window);
  const gid = useId();
  // My Teams (front-office#313); the highlight styles come from the Momentum page.
  const isFollowed = useFollowedNba();
  const w = block.by_window[win] ?? block.by_window[block.windows[0]];
  const season = w.window === 'season';
  const league = block.league.by_window[w.window];
  return (
    <section className="space-y-4" aria-labelledby={`${gid}-h`} data-testid="team-clutch-view">
      <div className="space-y-1">
        <h2 id={`${gid}-h`} className="text-lg font-semibold text-slate-100">
          Team clutch exposure
        </h2>
        <p className="text-sm text-slate-400 max-w-3xl">
          How often each team plays in clutch time, how it has done there, and how many possessions that rests on.
          Clutch net rating is shown with its range and is not ranked.
        </p>
      </div>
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
              className={`min-h-8 rounded-md px-3 py-1 text-xs font-semibold transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent ${
                w.window === k
                  ? 'bg-accent-600 text-white shadow-sm'
                  : 'bg-slate-800/80 text-slate-300 hover:text-slate-100 hover:bg-slate-800'
              }`}
            >
              {block.by_window[k].label}
            </button>
          ))}
        </div>
      </div>
      {league && league.clutch_exposure_rate !== null && (
        <p className="text-xs text-slate-400" data-testid="team-clutch-league">
          League: {league.clutch_games} clutch games in {league.team_games} team games ({pct(league.clutch_exposure_rate)}).
        </p>
      )}
      <div className="relative overflow-x-auto rounded-xl border border-slate-800">
        <table className="w-full min-w-[60rem] text-sm">
          <caption className="sr-only">Team clutch exposure, {w.label.toLowerCase()}</caption>
          <thead className="bg-surface-raised/80 text-xs text-slate-300">
            <tr>
              <th scope="col" className="sticky left-0 z-10 bg-surface-raised px-3 py-2 text-left font-semibold">
                Team
              </th>
              <Head label="Clutch games" help={HELP.exposure} />
              <Head label="Clutch record" help={HELP.record} />
              <Head label="Possessions (for / against)" help={HELP.possessions} />
              <Head label="Clutch net rating" help={HELP.net} />
              {season && <Head label="Clutch win % vs last season" help={HELP.yoy} />}
            </tr>
          </thead>
          <tbody>
            {w.rows.map((r) => (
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
                <td className="px-3 py-2">
                  <ExposureCell row={r} teamCount={w.ranked_count} />
                </td>
                <td className="px-3 py-2">
                  <RecordCell row={r} teamCount={w.ranked_count} />
                </td>
                <td className="px-3 py-2 whitespace-nowrap font-mono tabular-nums">
                  {r.clutch_possessions_for === null ? (
                    <Missing reason={r.null_reasons?.row ?? 'not available'} />
                  ) : (
                    `${r.clutch_possessions_for.toFixed(1)} / ${(r.clutch_possessions_against ?? 0).toFixed(1)}`
                  )}
                </td>
                <td className="px-3 py-2">
                  <NetRatingCell row={r} />
                </td>
                {season && (
                  <td className="px-3 py-2">
                    <YoyCell row={r} />
                  </td>
                )}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <TeamClutchNotes block={block} methods={methods} />
    </section>
  );
};

/** Method summary shown under the view and the team-page section. */
export const TeamClutchNotes: React.FC<{ block: TeamClutchBlock; methods?: TeamClutchMethods }> = ({ block, methods }) => {
  const lg = block.league;
  return (
    <div className="space-y-1 text-xs text-slate-400 max-w-3xl" data-testid="team-clutch-notes">
      <p>
        Net rating ranges are {methods ? Math.round(methods.interval.level * 100) : 95}% intervals (normal approximation
        using the league&apos;s clutch scoring variation per possession). When a range includes zero the team is{' '}
        {NOT_DISTINGUISHABLE}.
      </p>
      {lg.clutch_win_pct_this_season !== null && lg.clutch_win_pct_last_season !== null && (
        <p>
          The change from last season is measured against the league each season: league clutch win %{' '}
          {pct(lg.clutch_win_pct_this_season)} in {lg.this_season} and {pct(lg.clutch_win_pct_last_season)} in{' '}
          {lg.last_season} ({lg.last_season_scope}), computed from the games.
        </p>
      )}
    </div>
  );
};

/** Team page section: one team across every window. */
export const TeamClutchSection: React.FC<{
  team: string;
  block: TeamClutchBlock;
  methods?: TeamClutchMethods;
}> = ({ team, block, methods }) => {
  const rows = block.windows
    .map((k) => ({ w: block.by_window[k], row: block.by_window[k]?.rows.find((r) => r.team === team) }))
    .filter((x): x is { w: TeamClutchBlock['by_window'][string]; row: TeamClutchRow } => !!x.w && !!x.row);
  if (!rows.length) return null;
  const season = rows.find((x) => x.w.window === 'season')?.row;
  return (
    <div className="space-y-3">
      <div className="overflow-x-auto">
        <table className="w-full min-w-[44rem] text-sm">
          <caption className="sr-only">Clutch exposure by window</caption>
          <thead>
            <tr className="text-left text-xs text-slate-400">
              <th scope="col" className="py-1.5 pr-3 font-semibold">Window</th>
              <th scope="col" className="py-1.5 pr-3 font-semibold">Clutch games</th>
              <th scope="col" className="py-1.5 pr-3 font-semibold">Clutch record</th>
              <th scope="col" className="py-1.5 pr-3 font-semibold">Clutch net rating (95% range)</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/60 text-slate-200">
            {rows.map(({ w, row }) => (
              <tr key={w.window} data-testid="team-clutch-window" data-window={w.window}>
                <th scope="row" className="py-1.5 pr-3 text-left font-normal text-slate-300 whitespace-nowrap">
                  {w.label}
                </th>
                <td className="py-1.5 pr-3">
                  <ExposureCell row={row} teamCount={w.ranked_count} />
                </td>
                <td className="py-1.5 pr-3">
                  <RecordCell row={row} teamCount={w.ranked_count} />
                </td>
                <td className="py-1.5 pr-3">
                  <NetRatingCell row={row} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {season && (
        <p className="text-sm text-slate-300" data-testid="team-clutch-yoy">
          Clutch win % against the league, change from last season:{' '}
          <YoyCell row={season} />
        </p>
      )}
      <TeamClutchNotes block={block} methods={methods} />
    </div>
  );
};
