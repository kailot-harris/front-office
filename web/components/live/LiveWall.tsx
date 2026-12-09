'use client';

/**
 * Live wall (NBA_analytics#395): every game currently in progress, in one ranked grid.
 *
 * Reader-driven. Nothing auto-focuses, nothing rotates, no tile takes over the page.
 *
 * Feed cost is flat: ONE `useLiveScoreboard` for the whole wall, which is one scoreboard
 * request every 2 s covering every game regardless of how many are on. Tiles never touch
 * the per-game summary endpoint, so they carry no real play-by-play — the only
 * "what just happened" signal here is ESPN's scoreboard `lastPlay` string. Full
 * play-by-play, box scores and the detail tabs stay on /matchups, which every tile
 * links to: `?game=<id>` opens the game in the shared detail panel (front-office#282) and
 * `?live=<id>` opens the live companion's tabs behind it, shown when the panel closes.
 *
 * Order comes from lib/live/wallRank.ts, a pure function of current state, so the grid is
 * right on the first paint after the feed responds. Rank is recomputed every poll but the
 * DOM re-sorts only every WALL_RESORT_MS, so a tile cannot move out from under a reader's
 * hand on every tick. A game appears when it tips and leaves at final.
 */
import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import Link from 'next/link';
import { Activity, Flame, Radio } from 'lucide-react';
import { scoreboardDates, type LiveGame } from '@/lib/live/espnAdapter';
import {
  isClutch,
  liveHomeWp,
  marginNote,
  pregameMargin,
  REGULATION_SEC,
  upsetStatus,
} from '@/lib/live/liveWp';
import { computeExcitementIndex } from '@/lib/live/excitement';
import { gameSecondsAt } from '@/lib/live/liveClock';
import { LIVE_PARAM } from '@/lib/live/liveDeepLink';
import { rankWallGames, WALL_RESORT_MS, type WallRankInput } from '@/lib/live/wallRank';
import { useLiveScoreboard } from './useLiveFeed';
import { LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import type { LiveTrackedGame } from './LiveTonight';

/** How long a tile takes to slide to its new place after a re-sort. */
const SLIDE_MS = 400;
/** Longest last-play string a tile prints before it is cut short. */
const LAST_PLAY_MAX = 90;

export interface LiveWallProps {
  /** Tracked games with a logged pre-game projection; the client keeps the ones dated today (ET). */
  games: LiveTrackedGame[];
  /** margin_sigma from live_params.json. */
  sigma: number;
  /** Test hook: the clock used to decide which games are "today". */
  now?: Date;
}

const pct = (p: number) => `${Math.round(p * 100)}%`;

const truncate = (text: string, max = LAST_PLAY_MAX) =>
  text.length <= max ? text : `${text.slice(0, max - 1).trimEnd()}…`;

/** True while the visitor has asked for reduced motion. */
function usePrefersReducedMotion(): boolean {
  const [reduced, setReduced] = useState(false);
  useEffect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return;
    const mq = window.matchMedia('(prefers-reduced-motion: reduce)');
    setReduced(mq.matches);
    const onChange = (e: MediaQueryListEvent) => setReduced(e.matches);
    if (typeof mq.addEventListener === 'function') {
      mq.addEventListener('change', onChange);
      return () => mq.removeEventListener('change', onChange);
    }
    return undefined;
  }, []);
  return reduced;
}

/**
 * Slide tiles from where they were to where the re-sort put them (a FLIP: measure, invert,
 * play). Positions are re-measured only when the order key changes, which is once every
 * WALL_RESORT_MS. With reduced motion asked for, tiles simply appear in the new order.
 */
function useSlideOnResort(orderKey: string, animate: boolean) {
  const nodes = useRef(new Map<string, HTMLElement>());
  const previous = useRef(new Map<string, { left: number; top: number }>());

  // One stable callback per game id: a fresh function each render would make React detach
  // and reattach every ref on every poll.
  const callbacks = useRef(new Map<string, (el: HTMLElement | null) => void>());
  const register = useCallback((id: string) => {
    const existing = callbacks.current.get(id);
    if (existing) return existing;
    const fn = (el: HTMLElement | null) => {
      if (el) nodes.current.set(id, el);
      else nodes.current.delete(id);
    };
    callbacks.current.set(id, fn);
    return fn;
  }, []);

  useLayoutEffect(() => {
    for (const [id, el] of nodes.current) {
      const rect = el.getBoundingClientRect();
      const first = previous.current.get(id);
      if (animate && first) {
        const dx = first.left - rect.left;
        const dy = first.top - rect.top;
        if (Math.abs(dx) > 1 || Math.abs(dy) > 1) {
          el.style.transition = 'none';
          el.style.transform = `translate(${dx}px, ${dy}px)`;
          const play = () => {
            el.style.transition = `transform ${SLIDE_MS}ms ease`;
            el.style.transform = '';
          };
          if (typeof requestAnimationFrame === 'function') requestAnimationFrame(play);
          else play();
        }
      }
      previous.current.set(id, { left: rect.left, top: rect.top });
    }
  }, [orderKey, animate]);

  return register;
}

function WpSparkline({ points, label }: { points: readonly { x: number; y: number }[]; label: string }) {
  if (points.length < 2) {
    return (
      <p className="h-10 flex items-end text-[11px] text-slate-500 font-mono">
        Win probability history builds while this page is open
      </p>
    );
  }
  const maxX = Math.max(REGULATION_SEC, ...points.map((p) => p.x));
  const W = 240;
  const H = 40;
  const d = points
    .map((p, i) => `${i === 0 ? 'M' : 'L'}${((p.x / maxX) * W).toFixed(1)},${((1 - p.y) * H).toFixed(1)}`)
    .join(' ');
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-10" role="img" aria-label={label}>
      <line x1={0} x2={W} y1={H / 2} y2={H / 2} stroke="currentColor" className="text-slate-700" strokeDasharray="3 3" />
      <path d={d} fill="none" stroke="currentColor" className="text-orange-400" strokeWidth={1.5} />
    </svg>
  );
}

interface TileProps {
  tracked: LiveTrackedGame;
  live: LiveGame;
  wp: number;
  lead: number;
  history: readonly { x: number; y: number }[];
  rank: number;
}

/** A tile's link: the game's detail panel on /matchups, with its live companion open behind it. */
export const liveWallGameHref = (gameId: string): string =>
  `/matchups?game=${encodeURIComponent(gameId)}&${LIVE_PARAM}=${encodeURIComponent(gameId)}`;

/** One game. Scoreboard-derived only; the whole tile opens the game's detail panel on /matchups. */
function LiveWallTile({ tracked, live, wp, lead, history, rank }: TileProps) {
  const clutch = isClutch(live.state, live.period, live.clockSec, lead);
  const upset = upsetStatus(tracked.predicted_home_win_prob, live.state, wp, lead);
  const excitement = computeExcitementIndex(history);
  // Clutch time already says "close, and it matters now"; the margin note would only
  // repeat it in a weaker form, so it yields.
  const margin = clutch ? null : marginNote(live.state, lead);
  const underdogAbbr =
    upset.underdog === 'home' ? tracked.home_team : upset.underdog === 'away' ? tracked.away_team : null;

  return (
    <Link
      href={liveWallGameHref(tracked.game_id)}
      data-testid={`wall-tile-${tracked.game_id}`}
      data-wall-rank={rank}
      className="block bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm space-y-2.5 hover:border-slate-600 focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent-400 transition-colors"
      aria-label={`${tracked.away_team} at ${tracked.home_team}, ${live.detail}. Open the game detail on Matchups.`}
    >
      <div className="flex items-start justify-between gap-2">
        <div className="font-mono text-white">
          <div>
            <span className="font-bold">{tracked.away_team}</span>{' '}
            <span className="tabular-nums">{live.away.score}</span>
          </div>
          <div>
            <span className="font-bold">{tracked.home_team}</span>{' '}
            <span className="tabular-nums">{live.home.score}</span>
          </div>
        </div>
        <span className="text-xs text-slate-400 font-mono text-right shrink-0">{live.detail}</span>
      </div>

      <div>
        <div className="flex justify-between text-[11px] font-mono text-slate-400">
          <span>
            {tracked.away_team} {pct(1 - wp)}
          </span>
          <span>
            {tracked.home_team} {pct(wp)}
          </span>
        </div>
        <div
          className="h-2 rounded-full bg-slate-700 overflow-hidden flex mt-1"
          aria-label={`${tracked.home_team} win probability ${pct(wp)}`}
        >
          <div className="bg-slate-400" style={{ width: `${(1 - wp) * 100}%` }} />
          <div className="bg-orange-400" style={{ width: `${wp * 100}%` }} />
        </div>
      </div>

      <WpSparkline
        points={history}
        label={`${tracked.home_team} win probability since this page opened`}
      />

      <p
        className="text-[11px] text-slate-300 font-mono truncate"
        data-testid={`wall-tile-lastplay-${tracked.game_id}`}
        title={live.lastPlay ?? undefined}
      >
        {live.lastPlay ? truncate(live.lastPlay) : 'No play reported yet'}
      </p>

      <div className="flex flex-wrap gap-1.5 text-[11px] font-mono">
        {clutch && (
          <span className="px-2 py-0.5 rounded-full bg-orange-500/10 text-orange-300 border border-orange-500/30 flex items-center gap-1">
            <Flame className="w-3 h-3" /> Clutch time
          </span>
        )}
        {upset.inProgress && underdogAbbr && (
          <span className="px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30">
            Upset watch: {underdogAbbr} now favored
          </span>
        )}
        {margin && (
          <span
            data-testid={`wall-tile-margin-${tracked.game_id}`}
            className="px-2 py-0.5 rounded-full bg-sky-500/10 text-sky-300 border border-sky-500/30"
          >
            {margin}
          </span>
        )}
        {excitement && (
          <span
            data-testid={`wall-tile-excitement-${tracked.game_id}`}
            className="px-2 py-0.5 rounded-full bg-indigo-500/10 text-indigo-300 border border-indigo-500/30"
            title={`${excitement.tier} — win probability movement since this page opened`}
          >
            Swing {excitement.score.toFixed(1)}/10
          </span>
        )}
      </div>
    </Link>
  );
}

export function LiveWall({ games, sigma, now }: LiveWallProps) {
  // "Today" is decided in the browser after mount: the page is prerendered on the build
  // date, so deciding it during render would mismatch on hydration (same reason as
  // LiveTonight). The route itself is always exported; only its contents are client-side.
  const [clientNow, setClientNow] = useState<Date | null>(now ?? null);
  useEffect(() => {
    if (!now) setClientNow(new Date());
  }, [now]);

  const today = useMemo(() => {
    if (!clientNow) return [];
    const dates = new Set(
      scoreboardDates(clientNow).map((d) => `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6)}`),
    );
    return games.filter((g) => dates.has(g.game_date));
  }, [games, clientNow]);

  const ids = useMemo(() => today.map((g) => g.game_id), [today]);
  const feed = useLiveScoreboard(ids);

  // In-memory win-probability history per game, from the moment this page opened. No extra
  // requests: every point comes from a scoreboard poll the wall already made.
  const historyRef = useRef<Record<string, { x: number; y: number }[]>>({});

  const liveGames = useMemo(() => {
    const out: { tracked: LiveTrackedGame; live: LiveGame; wp: number; lead: number }[] = [];
    for (const tracked of today) {
      const live = feed.games[tracked.game_id];
      if (!live || live.state !== 'in') continue;
      const pm = pregameMargin(tracked, sigma);
      if (!pm) continue;
      const lead = live.home.score - live.away.score;
      const wp = liveHomeWp({
        state: live.state,
        lead,
        period: live.period,
        clockSec: live.clockSec,
        margin: pm.margin,
        sigma,
      });
      out.push({ tracked, live, wp, lead });
    }
    return out;
  }, [today, feed.games, sigma]);

  for (const g of liveGames) {
    const x = gameSecondsAt(g.live.period, g.live.clockSec);
    const h = (historyRef.current[g.tracked.game_id] ??= []);
    const last = h[h.length - 1];
    if (!last || last.x !== x || last.y !== g.wp) h.push({ x, y: g.wp });
  }

  // Rank is recomputed on every poll (this render); the DOM order is not.
  const ranked = useMemo(() => {
    const inputs: WallRankInput[] = liveGames.map((g) => ({
      gameId: g.tracked.game_id,
      state: g.live.state,
      period: g.live.period,
      clockSec: g.live.clockSec,
      homeWp: g.wp,
      lead: g.lead,
      excitement: computeExcitementIndex(historyRef.current[g.tracked.game_id] ?? [])?.score ?? null,
    }));
    return rankWallGames(inputs).map((s) => s.gameId);
  }, [liveGames]);

  const rankedKey = ranked.join(',');
  const latestRank = useRef<string[]>(ranked);
  latestRank.current = ranked;

  // The order on screen. Null until the first ranking arrives, so the very first paint uses
  // the live ranking directly and is correct from state alone.
  const [settledOrder, setSettledOrder] = useState<string[] | null>(null);
  useEffect(() => {
    if (settledOrder === null && latestRank.current.length > 0) setSettledOrder(latestRank.current);
  }, [settledOrder, rankedKey]);
  useEffect(() => {
    const timer = setInterval(() => setSettledOrder(latestRank.current), WALL_RESORT_MS);
    return () => clearInterval(timer);
  }, []);

  // Games that tipped since the last re-sort join the end of the grid now and slide into
  // their ranked place at the next one; games that went final leave immediately.
  const shownIds = useMemo(() => {
    if (!settledOrder) return ranked;
    const settledAt = new Map(settledOrder.map((id, i) => [id, i]));
    const rankAt = new Map(ranked.map((id, i) => [id, i]));
    return [...ranked].sort((a, b) => {
      const sa = settledAt.get(a);
      const sb = settledAt.get(b);
      if (sa != null && sb != null) return sa - sb;
      if (sa != null) return -1;
      if (sb != null) return 1;
      return (rankAt.get(a) ?? 0) - (rankAt.get(b) ?? 0);
    });
  }, [ranked, settledOrder]);

  const reducedMotion = usePrefersReducedMotion();
  const register = useSlideOnResort(shownIds.join(','), !reducedMotion);

  const byId = useMemo(() => new Map(liveGames.map((g) => [g.tracked.game_id, g])), [liveGames]);
  const liveCount = shownIds.length;

  return (
    <section className="space-y-4" aria-labelledby="live-wall-heading">
      <div className="relative pb-5">
        <div className="flex items-center gap-2 mb-1">
          <span className="text-xs font-bold uppercase tracking-wider px-2.5 py-0.5 rounded-full bg-accent-500/10 text-accent-400 border border-accent-500/20 font-mono flex items-center gap-1.5">
            {liveCount > 0 ? <Radio className="w-3.5 h-3.5" /> : <Activity className="w-3.5 h-3.5" />}
            <span>{liveCount > 0 ? `${liveCount} in progress` : 'Nothing in progress'}</span>
          </span>
          {feed.stalled && (
            <span
              data-testid="wall-feed-stalled"
              className="text-[11px] font-mono px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30"
            >
              Live feed stalled — retrying
            </span>
          )}
          {!feed.stalled && feed.status === 'unavailable' && (
            <span data-testid="live-scores-unavailable" className="text-xs text-slate-400 font-mono">{LIVE_SCORES_UNAVAILABLE}</span>
          )}
        </div>
        <h1 id="live-wall-heading" className="text-3xl font-black tracking-tight text-white">
          <span className="text-orange-400">Live</span> wall
        </h1>
        <p className="text-slate-400 text-sm mt-1 max-w-3xl">
          Every game in progress, best game first. Order comes from how close the live win
          probability is, how little time is left and whether the game is in clutch time; it
          re-sorts every 30 seconds so tiles stay still long enough to read. Open any tile for
          play-by-play and the box score.
        </p>
        <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent mt-4" />
      </div>

      {liveCount === 0 ? (
        <div
          data-testid="wall-empty"
          className="bg-surface-raised border border-slate-800 rounded-xl p-6 text-sm text-slate-300 space-y-2"
        >
          <p className="font-bold text-white">No games in progress.</p>
          <p className="text-slate-400">
            The wall fills in as games tip off and empties as they go final.{' '}
            <Link href="/matchups" className="text-accent-400 underline decoration-accent-400/50 underline-offset-2 hover:decoration-accent-400">
              Scores and the schedule are on Matchups →
            </Link>
          </p>
        </div>
      ) : (
        <div
          data-testid="wall-grid"
          className="grid gap-3 md:grid-cols-2 xl:grid-cols-3"
        >
          {shownIds.map((id, i) => {
            const g = byId.get(id);
            if (!g) return null;
            return (
              <div key={id} ref={register(id)} className="will-change-transform">
                <LiveWallTile
                  tracked={g.tracked}
                  live={g.live}
                  wp={g.wp}
                  lead={g.lead}
                  history={historyRef.current[id] ?? []}
                  rank={i + 1}
                />
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
