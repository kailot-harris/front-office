import React from 'react';
import Link from 'next/link';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import type { TeamScheduleGame } from '@/lib/teamPageData';

// The team page's "Schedule and results" section, from data passed in. app/teams/[team]/page.tsx
// feeds it the published schedule; the test-only live-cards fixture page feeds it a recorded slate.

const pct = (x: number): string => `${(x * 100).toFixed(1)}%`;

function ScheduleRow({ g }: { g: TeamScheduleGame }) {
  const outcome = g.result
    ? `${g.result} ${g.team_score}-${g.opponent_score}`
    : g.is_completed
      ? g.status_detail
      : g.win_prob !== null
        ? `Model: ${pct(g.win_prob)} win chance`
        : g.status_detail;
  return (
    <tr data-testid="team-schedule-game" data-game-id={g.game_id} data-completed={g.is_completed ? 'true' : 'false'}>
      <td className="py-1.5 pr-3 font-mono text-xs text-slate-300 whitespace-nowrap">{g.game_date}</td>
      <td className="py-1.5 pr-3 text-slate-200">
        <span className="text-slate-400">{g.home ? 'vs' : '@'}</span>{' '}
        <TeamLink team={g.opponent}>{g.opponent_name}</TeamLink>
        {g.game_type !== 'R' ? (
          <span className="ml-2 text-xs text-slate-400">{g.series_description}</span>
        ) : null}
      </td>
      <td
        className={`py-1.5 pr-3 font-mono text-xs ${
          g.result === 'W' ? 'text-emerald-300' : g.result === 'L' ? 'text-rose-300' : 'text-slate-300'
        }`}
      >
        {outcome}
      </td>
      <td className="py-1.5 text-right">
        <Link
          href={`/matchups?game=${encodeURIComponent(g.game_id)}`}
          className="text-xs font-medium text-indigo-400 hover:underline"
          data-testid="team-schedule-game-link"
          aria-label={`Game details: ${g.home ? 'vs' : 'at'} ${g.opponent_name}, ${g.game_date}`}
        >
          Game
        </Link>
      </td>
    </tr>
  );
}

function ScheduleTable({ caption, games }: { caption: string; games: TeamScheduleGame[] }) {
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-sm">
        <caption className="text-left text-xs font-semibold uppercase tracking-wide text-slate-400 pb-1">
          {caption} ({games.length})
        </caption>
        <thead className="sr-only">
          <tr>
            <th scope="col">Date</th>
            <th scope="col">Opponent</th>
            <th scope="col">Result or model win chance</th>
            <th scope="col">Game details</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-800/60">
          {games.map((g) => (
            <ScheduleRow key={g.game_id} g={g} />
          ))}
        </tbody>
      </table>
    </div>
  );
}

export function ScheduleSection({ team, games, generatedAt }: { team: string; games: TeamScheduleGame[]; generatedAt: string | undefined }) {
  const played = games.filter((g) => g.is_completed).reverse();
  const upcoming = games.filter((g) => !g.is_completed);
  return (
    <div className="space-y-4">
      <DataFreshness generatedAt={generatedAt} source={DATA_SOURCES.matchups} />
      {/* Live scores and not-yet-published finals for today's games (front-office#351). */}
      <LiveResultStrip
        testId="team-live-results"
        games={upcoming.map((g) => ({
          game_id: g.game_id,
          game_date: g.game_date,
          home_team: g.home ? team : g.opponent,
          away_team: g.home ? g.opponent : team,
          predicted_winner: g.predicted_winner,
          status_detail: g.status_detail,
        }))}
      />
      {upcoming.length > 0 ? <ScheduleTable caption="Upcoming" games={upcoming} /> : null}
      {played.length > 0 ? <ScheduleTable caption="Results, latest first" games={played} /> : null}
    </div>
  );
}

