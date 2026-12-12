'use client';

/**
 * Season Win Probability Added on the Players hub (front-office#343, WP-1).
 *
 * Rows follow the owner's reliability rule (lib/wpaTypes.ts wpaTier): ranked rows
 * in rank order, early reads greyed, unranked (alphabetical) and labelled with their
 * sample count, and players below the early-read minimum left out with a count.
 * Claims stay descriptive: credit "while on the floor", never causal.
 */
import React, { useMemo, useState } from 'react';
import { useProgressiveRows } from '@/lib/useProgressiveRows';
import { ProgressiveSentinelRow } from '@/components/ProgressiveSentinelRow';
import Link from 'next/link';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { followedFirst, useFollowedNba } from '@/lib/myTeams';
import {
  WPA_PART_LABELS,
  formatWins,
  wpaGap,
  wpaGameHref,
  wpaTier,
  type PlayerWpaFile,
  type WpaMethodology,
  type WpaPlayerRow,
} from '@/lib/wpaTypes';

export interface WpaSeasonSectionProps {
  data: PlayerWpaFile | null;
  methodology: WpaMethodology | null;
}

function percentileText(p: WpaPlayerRow): { text: string; title: string } {
  if (p.wpa_total_percentile_league === null) {
    return { text: '—', title: 'Percentile not published yet: the convention is pending (front-office#344).' };
  }
  return {
    text: `${Math.round(p.wpa_total_percentile_league)}th`,
    title: `z-score ${p.wpa_total_z_league?.toFixed(2) ?? 'N/A'} within the league`,
  };
}

export function WpaSeasonSection({ data, methodology }: WpaSeasonSectionProps) {
  const [team, setTeam] = useState('All');
  // My Teams (front-office#313): followed teams first in the team picker.
  const isFollowed = useFollowedNba();
  const rows = useMemo(() => {
    if (!data || !methodology) return { ranked: [], early: [], hidden: 0 };
    const pool = data.players.filter((p) => team === 'All' || p.team === team);
    const ranked: WpaPlayerRow[] = [];
    const early: WpaPlayerRow[] = [];
    let hidden = 0;
    for (const p of pool) {
      const t = wpaTier(p.sample_count, methodology.minimums);
      if (t === 'ranked') ranked.push(p);
      else if (t === 'early_read') early.push(p);
      else hidden++;
    }
    ranked.sort((a, b) => b.wpa_total - a.wpa_total);
    early.sort((a, b) => a.player_name.localeCompare(b.player_name));
    return { ranked, early, hidden };
  }, [data, methodology, team]);

  // Draw the rows progressively (lib/useProgressiveRows.ts): ~310 at once made /players
  // slow to hydrate. Ranks come from the full ranked list.
  const ordered = useMemo(() => [
    ...rows.ranked.map((p, i) => ({ p, rank: i + 1 as number | null })),
    ...rows.early.map((p) => ({ p, rank: null as number | null })),
  ], [rows]);
  const progressive = useProgressiveRows(ordered.length);

  if (!data || !methodology) {
    return (
      <section aria-labelledby="wpa-title" data-testid="wpa-season" className="rounded-xl border border-slate-800 p-4">
        <h2 id="wpa-title" className="text-lg font-bold text-white">Win probability added</h2>
        <p className="text-sm text-slate-400 mt-1">The season win probability files could not be read.</p>
      </section>
    );
  }

  const teams = Array.from(new Set(data.players.map((p) => p.team))).sort();
  const { minimums } = methodology;
  const unit = methodology.sample_unit;
  const rowFor = (p: WpaPlayerRow, rank: number | null) => {
    const early = rank === null;
    const pct = percentileText(p);
    const best = p.top_games[0];
    return (
      <tr
        key={`${p.player_id}|${p.team}`}
        data-testid="wpa-row"
        data-tier={early ? 'early_read' : 'ranked'}
        className={early ? 'text-slate-400 border-l-2 border-dashed border-slate-600' : 'text-slate-200'}
      >
        <td className="py-2 px-3 text-center font-mono text-xs">{rank ?? '—'}</td>
        <td className="py-2 px-3">
          <PlayerName id={p.player_id} name={p.player_name} className="font-semibold" />
          {early && (
            <span className="ml-2 inline-flex items-center px-1.5 py-0.5 rounded text-[11px] font-semibold border border-slate-600 text-slate-300">
              Early read · {p.sample_count?.toLocaleString('en-US')} {unit}
            </span>
          )}
        </td>
        <td className="py-2 px-3 text-center">
          <TeamLink team={p.team} className="font-mono text-xs font-bold">{p.team}</TeamLink>
        </td>
        <td className="py-2 px-3 text-center font-mono text-xs">{p.games}</td>
        <td className="py-2 px-3 text-right font-mono font-bold">{formatWins(p.wpa_total)}</td>
        <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_offense)}</td>
        <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_defense_events)}</td>
        <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_defense_shared)}</td>
        <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_neutral_total)}</td>
        <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(wpaGap(p))}</td>
        <td className="py-2 px-3 text-center font-mono text-xs" title={pct.title}>{pct.text}</td>
        <td className="py-2 px-3 text-xs">
          {best ? (
            <Link href={wpaGameHref(best.game_id)} className="underline underline-offset-2 hover:text-white">
              {best.game_date} ({formatWins(best.wpa_total)})
            </Link>
          ) : (
            '—'
          )}
        </td>
      </tr>
    );
  };

  return (
    <section aria-labelledby="wpa-title" data-testid="wpa-season" className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 space-y-4">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 id="wpa-title" className="text-lg font-bold text-white">
            Win probability added, {data.season}
          </h2>
          <p className="text-sm text-slate-400 mt-1 max-w-3xl">
            Each player&rsquo;s share of his team&rsquo;s win probability changes, play by play, through{' '}
            {data.through_date}. +1.00 means the team&rsquo;s chance of winning rose by a full win in total on plays
            credited to him while on the floor. It describes what happened on those plays, not why.
          </p>
        </div>
        <select
          aria-label="Filter win probability added by team"
          value={team}
          onChange={(e) => setTeam(e.target.value)}
          className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2"
        >
          <option value="All">All Teams</option>
          {followedFirst(teams, (t) => t, isFollowed).map((t) => (
            <option key={t} value={t}>{t}</option>
          ))}
        </select>
      </div>

      <p className="text-xs text-slate-300" data-testid="wpa-tier-note">
        {minimums.ranked === null
          ? `Not ranked yet: this season's split-half agreement has not reached ${methodology.bars.ranked}. `
          : `Ranked from ${minimums.ranked.toLocaleString('en-US')} ${unit}. `}
        {minimums.early_read === null
          ? `No sample size reaches ${methodology.bars.early_read} either, so every value is withheld for now.`
          : `Players with ${minimums.early_read.toLocaleString('en-US')} or more ${unit} are shown grayed as an early read, in name order.`}{' '}
        {rows.hidden > 0 && `${rows.hidden} player rows below that minimum are not shown.`} Minimums are proposed,
        from this season&rsquo;s split-half curve.
      </p>

      {rows.ranked.length + rows.early.length > 0 && (
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm border-collapse" data-testid="wpa-table">
            <caption className="sr-only">Season win probability added by player</caption>
            <thead>
              <tr className="border-b border-slate-800 text-slate-300 text-xs">
                <th scope="col" className="py-2 px-3 text-center">Rank</th>
                <th scope="col" className="py-2 px-3">Player</th>
                <th scope="col" className="py-2 px-3 text-center">Team</th>
                <th scope="col" className="py-2 px-3 text-center">Games</th>
                <th scope="col" className="py-2 px-3 text-right">Total</th>
                <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.offense}</th>
                <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.defense_events}</th>
                <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.defense_shared}</th>
                <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.neutral}</th>
                <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.gap}</th>
                <th scope="col" className="py-2 px-3 text-center">Percentile</th>
                <th scope="col" className="py-2 px-3">Biggest game</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60">
              {ordered.slice(0, progressive.count).map(({ p, rank }) => rowFor(p, rank))}
              {progressive.hasMore && (
                <ProgressiveSentinelRow
                  sentinelRef={progressive.sentinelRef}
                  colSpan={12}
                  remaining={progressive.remaining}
                  onShowAll={progressive.showAll}
                  noun="players"
                  testId="wpa-more-rows"
                />
              )}
            </tbody>
          </table>
        </div>
      )}

      <details className="text-xs text-slate-300" data-testid="wpa-methodology">
        <summary className="cursor-pointer font-semibold text-slate-200">How this is measured</summary>
        <div className="space-y-2 mt-2 max-w-3xl">
          <p>
            Every play moves the site&rsquo;s own in-game win probability (the curve on each game&rsquo;s Game flow tab).
            The home team is credited with the change and the away team with its negative, so a team&rsquo;s season
            total is its wins above its pregame expectation.
          </p>
          <p>
            <strong>{WPA_PART_LABELS.offense}:</strong> the players named on the play for the team with the ball (shooter,
            assister, turnover, free throws, offensive rebounds). <strong>{WPA_PART_LABELS.defense_events}:</strong> steals,
            blocks, defensive rebounds and fouls, credited to the named defender.{' '}
            <strong>{WPA_PART_LABELS.defense_shared}:</strong> the rest of each defensive play, split equally among the
            five defenders on the floor. It is shown as its own part and never folded into an individual number.
            Change that cannot be placed on players goes to the team&rsquo;s unattributed value.
          </p>
          <p>
            <strong>{WPA_PART_LABELS.neutral}:</strong> the same plays valued as if every moment mattered equally (each
            change divided by how far the next play could move win probability, relative to an average play, with a
            floor of {methodology.importance.neutral_importance_floor}). <strong>{WPA_PART_LABELS.gap}</strong> is positive
            when a player&rsquo;s credit came more from high-importance moments.
          </p>
          <p>{methodology.reliability_method}</p>
          <p>
            Percentile and z-score are left empty until the site&rsquo;s convention is set (front-office#344); when set, the
            percentile is shown and the z-score sits in the tooltip.
          </p>
          <p className="font-semibold text-slate-200">Proposed, awaiting the owner:</p>
          <ul className="list-disc pl-5 space-y-1">
            {methodology.proposed.map((x) => (
              <li key={x.key}>{x.text}</li>
            ))}
          </ul>
        </div>
      </details>
    </section>
  );
}
