import React from 'react';
import { pickFromMargin } from '@/lib/live/cardState';
import Link from 'next/link';
import { LayoutGrid } from 'lucide-react';
import { getLiveEventIds, getLiveParams, getLiveWpModel, getMatchupsData, getPostseason } from '@/lib/data';
import { playoffTrackedGames } from '@/lib/live/playoffGames';
import { LiveWall } from '@/components/live/LiveWall';
import type { LiveTrackedGame } from '@/components/live/LiveToday';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Live wall',
  description:
    'Every NFL game currently in progress in one ranked grid: score, clock, live win probability and the last play, best game first.',
};

/**
 * Live wall (NFL_analytics#305).
 *
 * Statically exported like every other page here, so the route and its HTML are
 * always built and always reachable, in season or out. The "3+ games" threshold
 * is a promotion rule only and is decided in the browser after the live feed
 * answers; this page renders whatever is in progress, including one game or none.
 *
 * The wall reads the ESPN scoreboard and nothing else, which is one request per
 * poll for the whole slate. It needs no quarterback-roster file: tiles carry no
 * quarterback-change adjustment, which stays a followed-game concern on
 * /matchups.
 */
export default function LiveWallPage() {
  const dataset = getMatchupsData();
  const { sigma } = getLiveParams();
  const eventIds = getLiveEventIds();
  const wpModel = getLiveWpModel();

  // This week's and next week's games with an ESPN event id; the client keeps
  // only today's (ET), then only the ones actually in progress.
  const liveGames: LiveTrackedGame[] = dataset.matchups
    .filter((m) => (m.week === dataset.active_week || m.week === dataset.active_week + 1) && eventIds[m.game_id])
    .map((m): LiveTrackedGame => ({
      game_id: m.game_id,
      event_id: eventIds[m.game_id],
      game_date: m.gameday,
      home_team: m.home_team,
      away_team: m.away_team,
      predicted_margin: m.projected_margin,
      predicted_home_win_prob: m.home_win_prob,
      predicted_winner: pickFromMargin(m.projected_margin, m.home_team, m.away_team),
      is_completed: m.is_completed === true,
    }))
    // Playoff games join here only; the matchups file stays regular season (NFL_analytics#516).
    .concat(playoffTrackedGames(getPostseason(), eventIds));

  // Local simulator only: pretend "today" is this ET date (YYYY-MM-DD). Never set in a deployed build.
  const simDate = process.env.NEXT_PUBLIC_NFL_LIVE_SIM_TODAY;
  const simToday = simDate && /^\d{4}-\d{2}-\d{2}$/.test(simDate) ? new Date(`${simDate}T17:00:00Z`) : undefined;

  return (
    <div className="mx-auto max-w-7xl space-y-6 px-4 py-8 sm:px-6 lg:px-8">
      <div className="relative pb-6">
        <div className="mb-1 flex items-center gap-2">
          <span className="flex items-center gap-1.5 rounded-full border border-emerald-500/20 bg-emerald-500/10 px-2.5 py-0.5 font-mono text-xs font-bold uppercase tracking-wider text-emerald-400">
            <LayoutGrid className="h-3.5 w-3.5" aria-hidden="true" />
            <span>Ranked best game first</span>
          </span>
          <span className="font-mono text-xs text-slate-400">Updates while games are in progress</span>
        </div>
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-emerald-400">NFL</span> Live wall
        </h1>
        <DataStamp generatedAt={generatedAtOf(dataset)} source={DATA_SOURCES.liveWall} />
        <p className="mt-1 max-w-3xl text-sm text-slate-400">
          Every game in progress at once, ordered by how close and how late it is. Each tile opens that game&rsquo;s full
          detail &mdash; play-by-play, box score, Drives and Team stats &mdash; on{' '}
          <Link href="/matchups" className="text-accent-400 underline decoration-accent-400/50 underline-offset-2 hover:decoration-accent-400">
            Matchups
          </Link>
          .{' '}
          <MethodologyLink href="/matchups/methodology/#live" />
        </p>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent" />
      </div>

      <p className="max-w-3xl text-xs text-slate-400">
        Tiles read the live scoreboard only, so they show the score, the clock, possession, down and distance, field
        position and the scoreboard&rsquo;s one-line description of the last play. The full play-by-play is one click
        away on Matchups. The order is recalculated as the games move and settles every 30 seconds, so a tile does not
        move out from under you mid-read.
      </p>

      <LiveWall games={liveGames} sigma={sigma} wpModel={wpModel} now={simToday} />
    </div>
  );
}
