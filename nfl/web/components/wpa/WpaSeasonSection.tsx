'use client';

/**
 * Season Win Probability Added on the Players page (front-office#400, WP-2), following
 * NBA's section (front-office#343).
 *
 * Player rows follow the owner's reliability rule (lib/wpaTypes.ts WPA_DISPLAY_BARS):
 * shown ranked only when player_wpa.json publishes a sample minimum. Until then the
 * section says why the values are withheld, with this season's split-half agreement,
 * and shows the team totals, which need no per-player reliability.
 * Claims stay descriptive: credit on the plays that name a player, never causal.
 */
import React, { useMemo, useState } from 'react';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { TeamLink } from '@/components/teamPage/TeamLink';
import {
  WPA_DISPLAY_BARS,
  WPA_PART_LABELS,
  formatWins,
  rankedWpaRows,
  wpaGap,
  wpaTeamRows,
  type PlayerWpaFile,
} from '@/lib/wpaTypes';

export interface WpaSeasonSectionProps {
  data: PlayerWpaFile | null;
}

export function WpaSeasonSection({ data }: WpaSeasonSectionProps) {
  const [team, setTeam] = useState('All');
  const ranked = useMemo(() => (data ? rankedWpaRows(data, team) : []), [data, team]);
  const teamRows = useMemo(() => (data ? wpaTeamRows(data) : []), [data]);

  if (!data) {
    return (
      <section aria-labelledby="wpa-title" data-testid="wpa-season" className="rounded-xl border border-slate-800 p-4 mt-8">
        <h2 id="wpa-title" className="text-lg font-bold text-white">Win probability added</h2>
        <p className="text-sm text-slate-400 mt-1">The season win probability file could not be read.</p>
      </section>
    );
  }

  const { split_half_agreement: agreement, sample_minimum: minimum, sample_unit: unit } = data.reliability;
  const teams = Array.from(new Set(data.players.map((p) => p.team))).sort();

  return (
    <section
      aria-labelledby="wpa-title"
      data-testid="wpa-season"
      className="bg-surface-raised/70 border border-slate-800 rounded-xl p-4 space-y-4 mt-8"
    >
      <div>
        <h2 id="wpa-title" className="text-lg font-bold text-white">
          Win probability added, {data.season}
        </h2>
        <p className="text-sm text-slate-400 mt-1 max-w-3xl">
          How much each play moved a team&rsquo;s chance of winning, credited to the players the play names, through{' '}
          {data.through_date}. +1.00 means the team&rsquo;s chance of winning rose by a full win in total on those plays.
          It describes what happened on those plays, not why.
        </p>
      </div>

      {minimum === null ? (
        <div data-testid="wpa-withheld" className="text-sm text-slate-300 border-l-2 border-dashed border-slate-600 pl-3 max-w-3xl">
          <p className="font-semibold text-slate-200">Player values are withheld for now.</p>
          <p className="mt-1">
            A player&rsquo;s value is shown only once it is stable: when the season&rsquo;s {unit} are split into two
            random halves, the two halves must agree at {WPA_DISPLAY_BARS.ranked} or better to rank players, or{' '}
            {WPA_DISPLAY_BARS.early_read} for an early read. This season the best agreement at any sample size is{' '}
            <span data-testid="wpa-agreement" className="font-mono">{agreement === null ? 'N/A' : agreement.toFixed(2)}</span>,
            so one half of a player&rsquo;s {unit} says little about the other half yet. A football player is named on far
            fewer plays than a basketball player, so this takes longer to settle.
          </p>
        </div>
      ) : (
        <div className="space-y-2">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="text-xs text-slate-300" data-testid="wpa-tier-note">
              Ranked from {minimum.toLocaleString('en-US')} {unit} (split-half agreement{' '}
              {agreement === null ? 'N/A' : agreement.toFixed(2)}).
            </p>
            <select
              aria-label="Filter win probability added by team"
              value={team}
              onChange={(e) => setTeam(e.target.value)}
              className="bg-surface border border-slate-800 text-xs text-slate-200 rounded-lg px-3 py-2"
            >
              <option value="All">All Teams</option>
              {teams.map((t) => (
                <option key={t} value={t}>{t}</option>
              ))}
            </select>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm border-collapse" data-testid="wpa-table">
              <caption className="sr-only">Season win probability added by player</caption>
              <thead>
                <tr className="border-b border-slate-800 text-slate-300 text-xs">
                  <th scope="col" className="py-2 px-3 text-center">Rank</th>
                  <th scope="col" className="py-2 px-3">Player</th>
                  <th scope="col" className="py-2 px-3 text-center">Team</th>
                  <th scope="col" className="py-2 px-3 text-center">Pos</th>
                  <th scope="col" className="py-2 px-3 text-center">Games</th>
                  <th scope="col" className="py-2 px-3 text-right">Total</th>
                  <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.offense}</th>
                  <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.defense_events}</th>
                  <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.neutral}</th>
                  <th scope="col" className="py-2 px-3 text-right">{WPA_PART_LABELS.gap}</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60">
                {ranked.map((p, i) => (
                  <tr key={`${p.player_id}|${p.team}`} data-testid="wpa-row" className="text-slate-200">
                    <td className="py-2 px-3 text-center font-mono text-xs">{i + 1}</td>
                    <td className="py-2 px-3">
                      <PlayerName id={p.player_id} name={p.player_name} className="font-semibold" />
                    </td>
                    <td className="py-2 px-3 text-center">
                      <TeamLink team={p.team} className="font-mono text-xs font-bold">{p.team}</TeamLink>
                    </td>
                    <td className="py-2 px-3 text-center font-mono text-xs">{p.position}</td>
                    <td className="py-2 px-3 text-center font-mono text-xs">{p.games}</td>
                    <td className="py-2 px-3 text-right font-mono font-bold">{formatWins(p.wpa_total)}</td>
                    <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_offense)}</td>
                    <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_defense_events)}</td>
                    <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(p.wpa_neutral_total)}</td>
                    <td className="py-2 px-3 text-right font-mono text-xs">{formatWins(wpaGap(p))}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      <div>
        <h3 className="text-sm font-semibold text-white">By team</h3>
        <p className="text-xs text-slate-400 mt-1 max-w-3xl">
          A team&rsquo;s season change is its wins above its pregame expectation: each game adds the final result minus the
          kickoff win probability. The part credited to named players and the unattributed part (timeouts, penalties,
          period ends, plays naming no one on that side) add up to it.
        </p>
        <div className="overflow-x-auto mt-2">
          <table className="w-full text-left text-sm border-collapse" data-testid="wpa-team-table">
            <caption className="sr-only">Season win probability change by team</caption>
            <thead>
              <tr className="border-b border-slate-800 text-slate-300 text-xs">
                <th scope="col" className="py-2 px-3">Team</th>
                <th scope="col" className="py-2 px-3 text-center">Games</th>
                <th scope="col" className="py-2 px-3 text-right">Season change</th>
                <th scope="col" className="py-2 px-3 text-right">Credited to players</th>
                <th scope="col" className="py-2 px-3 text-right">Unattributed</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60">
              {teamRows.map((t) => (
                <tr key={t.team} data-testid="wpa-team-row" className="text-slate-200">
                  <td className="py-1.5 px-3">
                    <TeamLink team={t.team} className="font-mono text-xs font-bold">{t.team}</TeamLink>
                  </td>
                  <td className="py-1.5 px-3 text-center font-mono text-xs">{t.games}</td>
                  <td className="py-1.5 px-3 text-right font-mono font-bold">{formatWins(t.wp_change)}</td>
                  <td className="py-1.5 px-3 text-right font-mono text-xs">{formatWins(t.credited)}</td>
                  <td className="py-1.5 px-3 text-right font-mono text-xs">{formatWins(t.unattributed)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      <details className="text-xs text-slate-300" data-testid="wpa-methodology">
        <summary className="cursor-pointer font-semibold text-slate-200">How this is measured</summary>
        <div className="space-y-2 mt-2 max-w-3xl">
          <p>
            Every play moves the site&rsquo;s own in-game win probability (the curve on each game&rsquo;s Game flow tab).
            The home team is credited with the change and the away team with its negative.
          </p>
          <p>
            <strong>{WPA_PART_LABELS.offense}:</strong> a completed or incomplete pass is split evenly between the passer
            and the target; interceptions and sacks go to the passer and runs to the rusher. Field goals go to the kicker
            and returns to the returner. <strong>{WPA_PART_LABELS.defense_events}:</strong> the defenders the play names
            (tackler, sacker, pass defender, forced fumble, recovery, interception, block) share the defense&rsquo;s side
            of the play equally; coverage tackles on kicks count here too. There is no shared on-field part: the play
            data names no other defenders. Change that cannot be placed on players goes to the team&rsquo;s unattributed
            value.
          </p>
          <p>
            Because the named tackler takes the defense&rsquo;s whole share, a tackle at the end of a long gain counts
            against the tackler, so players who make many of those tackles, such as defensive backs, can total
            negative.
          </p>
          <p>
            <strong>{WPA_PART_LABELS.neutral}:</strong> the same plays valued as if every moment mattered equally (each
            change divided by how far the next play could move win probability, relative to an average play, with a
            floor). <strong>{WPA_PART_LABELS.gap}</strong> is positive when a player&rsquo;s credit came more from
            high-importance moments.
          </p>
          <p>
            Reliability: the season&rsquo;s {unit} are split into random halves and the two halves&rsquo; values compared
            across players, at each sample size. Percentile and z-score are left empty until the site&rsquo;s convention is
            set (front-office#344).
          </p>
          <p>
            Rules the owner set with this build: two or more named defenders split the defense&rsquo;s share equally;
            penalties, and plays a penalty wipes out or adds yards to, go to unattributed; kicker and returner credit
            counts as offense and coverage tackles as defense.
          </p>
          <p data-testid="wpa-extra-points">
            Extra points are recorded inside the touchdown play, with one win probability for both, so the try&rsquo;s
            change goes to the touchdown&rsquo;s players and the kicker is credited for field goals only.
          </p>
        </div>
      </details>
    </section>
  );
}
