/**
 * Methodology section "Percentiles and z-scores" (front-office#386, convention
 * docs/zscore-convention.md on front-office#344).
 *
 * Server component: the method in short, the published position mapping (owner decision
 * 6, from player_leaders.json methods.position_groups) and one row per stat from every
 * published standard_scores block, so the table always matches the data. Nothing here
 * computes a percentile, a z-score or a minimum.
 */
import React from 'react';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import { standardScoreMethodRows, type PositionGroupMapping } from '@/lib/standardScoreDisplay';
import type { LeaderCard } from '@/lib/playerLeadersTypes';

const GROUP_NAMES: Record<string, string> = {
  QB: 'Quarterbacks',
  RB: 'Running backs',
  WR: 'Wide receivers',
  TE: 'Tight ends',
  DL: 'Defensive linemen',
  LB: 'Linebackers',
  DB: 'Defensive backs',
};

export interface StandardScoresMethodologyProps {
  leaders: { cards: Pick<LeaderCard, 'key' | 'label' | 'unit_label'>[]; block: StandardScoresBlock | null } | null;
  others: { source: string; block: StandardScoresBlock | null }[];
  mapping: PositionGroupMapping[] | null;
}

export function StandardScoresMethodology({ leaders, others, mapping }: StandardScoresMethodologyProps) {
  const rows = standardScoreMethodRows(leaders, others);
  const season = leaders?.block?.season ?? others.find((o) => o.block)?.block?.season ?? null;
  return (
    <div data-testid="standard-scores-methodology" className="space-y-3">
      <p>
        On the Players page, the <strong>Percentile</strong> and <strong>z-score</strong> views add a figure beside a
        player&apos;s value; the <strong>Raw</strong> view (the default) shows the values alone. Every figure is computed in
        the data pipeline and published with the data; the page does not compute any.
      </p>
      <ul className="list-disc pl-5 space-y-1">
        <li>
          <strong>Percentile</strong> (mid-rank, 1 decimal): the share of qualified players below this player, counting
          ties as half. It never reaches 0 or 100.
        </li>
        <li>
          <strong>z-score</strong> (2 decimals): how many standard deviations the value sits from the group mean. A stat
          whose qualified values are strongly skewed (skewness beyond 1) uses a rank-based (normal-score) z instead;
          shares use a logit z. The table names the type for each stat.
        </li>
        <li>
          <strong>Peer groups.</strong> Each player is compared with qualified players in his position group (the
          headline figure) and with all qualified players (the league line in the tooltip). A group with fewer than 10
          qualified players gets no figure; groups are never merged.
        </li>
        <li>
          <strong>Who qualifies.</strong> The minimum for each stat comes from the leader reliability study&apos;s
          split-half curve, never set by hand: a stat is <strong>ranked</strong> once a player&apos;s sample reaches the
          first size where agreement between his odd and even games is 0.7 or more. Between 0.5 and 0.7 it is an{' '}
          <strong>early read</strong>: the value is greyed with its sample and no percentile. Below 0.5 it is{' '}
          <strong>hidden</strong>. A stat the study has not measured yet is <strong>pending</strong> and gets no figure.
          This is not the leader card&apos;s own minimum.
        </li>
        <li>
          <strong>Outlier marker.</strong> A diamond marks a ranked figure whose position-group z, rounded to 2
          decimals, is 2.00 or more from zero, in either direction.
        </li>
      </ul>

      <p className="font-semibold text-slate-200">Position groups</p>
      <p>
        The group follows the roster position string, so an outside linebacker (OLB) is a linebacker whatever the
        scheme. Offensive linemen, kickers, punters and long snappers have no position group and are compared with the
        league only.
      </p>
      {mapping && mapping.length ? (
        <table data-testid="standard-scores-position-groups" className="w-full max-w-xl text-left text-xs">
          <caption className="sr-only">Position groups for percentiles and z-scores</caption>
          <thead>
            <tr className="text-slate-400">
              <th scope="col" className="py-1 pr-3 font-semibold">Group</th>
              <th scope="col" className="py-1 font-semibold">Roster positions</th>
            </tr>
          </thead>
          <tbody>
            {mapping.map((m) => (
              <tr key={m.group} className="border-t border-slate-800/70">
                <td className="py-1 pr-3">
                  {GROUP_NAMES[m.group] ?? m.group} ({m.group})
                </td>
                <td className="py-1">{m.positions.join(', ')}</td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : (
        <p>The position mapping is not published right now.</p>
      )}

      <p className="font-semibold text-slate-200">Status of each stat{season ? ` (${season})` : ''}</p>
      {rows.length ? (
        <div className="overflow-x-auto">
          <table data-testid="standard-scores-status" className="w-full text-left text-xs">
            <caption className="sr-only">Percentile and z-score status of each Players page stat</caption>
            <thead>
              <tr className="text-slate-400">
                <th scope="col" className="py-1 pr-3 font-semibold">Stat</th>
                <th scope="col" className="py-1 pr-3 font-semibold">Status</th>
                <th scope="col" className="py-1 pr-3 font-semibold">z-score type</th>
                <th scope="col" className="py-1 pr-3 font-semibold">Minimum</th>
                <th scope="col" className="py-1 pr-3 font-semibold">Split-half agreement at the minimum</th>
                <th scope="col" className="py-1 font-semibold">Qualified players</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={`${r.source}-${r.key}`} data-testid={`standard-scores-row-${r.key}`} data-status={r.status} className="border-t border-slate-800/70">
                  <td className="py-1 pr-3">{r.label}</td>
                  <td className="py-1 pr-3">{r.statusText}</td>
                  <td className="py-1 pr-3">{r.zType}</td>
                  <td className="py-1 pr-3 tabular-nums">{r.minimumText}</td>
                  <td className="py-1 pr-3 tabular-nums">{r.splitHalf}</td>
                  <td className="py-1 tabular-nums">{r.leagueCount ?? '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : (
        <p>No standard-score data is published right now.</p>
      )}
    </div>
  );
}
