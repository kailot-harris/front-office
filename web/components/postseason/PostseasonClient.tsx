'use client';

/**
 * The NFL playoff bracket. Above, the drawn tree (NFL_analytics#507): scheduled games, with the
 * projected field in Wild Card slots the league has not scheduled. Below, the round-by-round list
 * (front-office#287), from postseason.json only: each scheduled game with its state, the model's
 * forecast and, once final, the forecast graded against the result. Games kicking off today also poll the ESPN
 * scoreboard in the browser so a live score shows between daily data refreshes.
 */
import Link from 'next/link';
import { useEffect, useState } from 'react';
import { useLiveScoreboard } from '@/components/live/useLiveFeed';
import { PostseasonGameCard } from '@/components/postseason/PostseasonGameCard';
import { BracketTree } from '@/components/postseason/BracketTree';
import { isNeutralSite } from '@/lib/live/playoffGames';
import { buildBracket } from '@/lib/postseason/bracket';
import type { PostseasonDataset, PostseasonGame, ProjectedField } from '@/lib/postseason/types';
import {
  byConference,
  liveTrackedIds,
  nextUnsetRound,
  playedRoundsNewestFirst,
} from '@/lib/postseason/view';

export interface PostseasonClientProps {
  data: PostseasonDataset | null;
  /** postseason_projected_field.json; null before the pipeline has written it. */
  projectedField?: ProjectedField | null;
  /** game_id -> ESPN event id (nfl_team_crosswalk.json). */
  eventIds: Record<string, string>;
}

function useNow(): number | null {
  // Null during the static render, so the server HTML never depends on build time.
  const [now, setNow] = useState<number | null>(null);
  useEffect(() => {
    setNow(Date.now());
    const t = setInterval(() => setNow(Date.now()), 5 * 60_000);
    return () => clearInterval(t);
  }, []);
  return now;
}

export function PostseasonClient({ data, projectedField = null, eventIds }: PostseasonClientProps) {
  const now = useNow();
  const tracked = data && now != null ? liveTrackedIds(data, eventIds, now) : [];
  const feed = useLiveScoreboard(tracked, tracked.length > 0);

  const bracket = buildBracket(data, projectedField);
  const liveFor = (g: PostseasonGame) => {
    const id = eventIds[g.game_id];
    return id ? feed.games[id] : undefined;
  };

  if (!data || !bracket) {
    return (
      <section data-testid="postseason-empty" className="rounded-xl border border-slate-800 bg-surface-raised/80 p-6 space-y-2">
        <h2 className="text-lg font-bold text-white">The {data?.season ?? ''} bracket is not set yet</h2>
        <p className="text-sm text-slate-300 max-w-2xl">
          The NFL sets the playoff field after the last regular-season week. Once the Wild Card games are on the
          schedule, this page shows every postseason game, the model&apos;s forecast for it and, after the final
          whistle, whether the forecast was right.
        </p>
        <p className="text-sm text-slate-300">
          For the projected field and each team&apos;s chances today, see the{' '}
          <Link href="/playoffs" className="font-semibold text-fo-accent underline underline-offset-2">
            Playoff Simulator
          </Link>
          .
        </p>
      </section>
    );
  }

  // Only projections so far: no game, forecast or grade to list.
  if (data.status === 'not_set') return <BracketTree bracket={bracket} liveFor={liveFor} />;

  const rounds = playedRoundsNewestFirst(data);
  const next = nextUnsetRound(data);
  const { summary } = data;

  return (
    <div className="space-y-8">
      <BracketTree bracket={bracket} liveFor={liveFor} />

      <dl className="grid grid-cols-2 sm:grid-cols-3 gap-3 max-w-2xl" data-testid="postseason-summary">
        <div className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
          <dt className="text-xs text-slate-400">Games final</dt>
          <dd className="font-mono text-lg font-bold text-white">
            {summary.games_final} of {summary.games_scheduled} scheduled
          </dd>
        </div>
        <div className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
          <dt className="text-xs text-slate-400">Pre-game forecasts right</dt>
          <dd className="font-mono text-lg font-bold text-white">
            {summary.graded ? `${summary.correct} of ${summary.graded}` : 'None graded yet'}
          </dd>
        </div>
        <div className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
          <dt className="text-xs text-slate-400">Status</dt>
          <dd className="font-mono text-lg font-bold text-white">{data.status === 'complete' ? 'Complete' : 'Under way'}</dd>
        </div>
      </dl>

      {!data.seeds_verified && (
        <p className="text-xs text-slate-400 max-w-2xl">
          Seeds are not shown: they could not be checked against the Wild Card schedule.
        </p>
      )}

      {next && (
        <p className="text-sm text-slate-300" data-testid="postseason-next">
          <span className="font-semibold text-white">{next.label}:</span> matchups are set when the round before it ends.
        </p>
      )}

      {rounds.map((round) => (
        <section key={round.code} aria-labelledby={`round-${round.key}`} className="space-y-4">
          <h2 id={`round-${round.key}`} className="text-xl font-black tracking-tight text-white">
            {round.label}
          </h2>
          {byConference(round.games).map((group) => (
            <div key={group.label ?? 'none'} className="space-y-2">
              {group.label && <h3 className="text-xs font-mono font-bold uppercase text-slate-400">{group.label}</h3>}
              <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
                {group.games.map((g) => (
                  <PostseasonGameCard key={g.game_id} game={g} live={liveFor(g)} neutralSite={isNeutralSite(g, round.code)} />
                ))}
              </ul>
            </div>
          ))}
        </section>
      ))}
    </div>
  );
}
