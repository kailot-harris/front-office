'use client';

/**
 * Live wall (NFL_analytics#305): every game currently in progress in one
 * ranked grid, best game first.
 *
 * Reader-driven. No auto-focus, no rotation, no detail panel of its own: each
 * tile is a link into /matchups?game=<game_id>&live=<game_id>. `?game=` opens the
 * game in the shared detail panel (front-office#283), which shows the live tabs
 * (Game flow, Box score, Team stats, Drives, Key moments, Hot & cold) once the game
 * has kicked off. /matchups folds `?live=` into `?game=`; nothing renders inline.
 *
 * Team names on a tile stay plain text (front-office#286): the tile body is one
 * link, and a team link inside it would nest one link in another. The "How this
 * is computed" link (front-office#352) sits below that link, never inside it.
 *
 * Win probability and its sparkline come from the shared model and the shared
 * browser history (components/fo-shared/live, front-office#352/#353): one point
 * per scoreboard poll, kept in sessionStorage, the same history /matchups uses.
 *
 * Feed cost is flat by construction. The only subscription here is
 * `useLiveScoreboard`, one request per poll covering the whole slate however
 * many games are on it. Tiles never touch the per-game summary endpoint, so
 * they carry no real play-by-play: the one "what just happened" signal is
 * ESPN's scoreboard last-play string.
 *
 * Rank is recomputed every poll; the DOM order re-sorts on the fixed
 * WALL_RESORT_MS cadence with an animated slide, which is skipped outright when
 * the reader asks for reduced motion.
 */
import Link from 'next/link';
import React, { useEffect, useMemo, useRef, useState } from 'react';
import { AlertTriangle, Flame, LayoutGrid, Radio, Sparkles, Target } from 'lucide-react';
import { scoreboardDates, type LiveGame } from '@/lib/live/espnAdapter';
import { isClutch, marginNote, pregameMargin, upsetStatus } from '@/components/fo-shared/live/wp/nflLiveWp';
import { situationHomeWp, type LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import { appendPoint, dropGame, readHistory, type WpPoint } from '@/components/fo-shared/live/wpHistory';
import { WpSparkline } from '@/components/fo-shared/WpSparkline';
import { HowComputedLink } from './HowComputedLink';
import { cardState } from '@/lib/live/cardState';
import { hidesLiveNumber, NEUTRAL_SITE_LABEL, PLAYOFF_OT_TEXT, PLAYOFF_REG_NOTE } from '@/lib/live/playoffGames';
import { computeExcitementIndex, type ExcitementSummary } from '@/lib/live/excitement';
import { LIVE_PARAM } from '@/lib/live/liveDeepLink';
import { WALL_RESORT_MS, wallOrder, wallRank, type RankedEntry, type WallRankScore } from '@/lib/live/wallRank';
import { useLiveScoreboard } from './useLiveFeed';
import { LIVE_CREDIT, LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { PublishLiveGameCount } from './LiveWallPromo';
import { WP_HISTORY_SPORT, type LiveTrackedGame } from './LiveToday';

export interface LiveWallProps {
  games: LiveTrackedGame[];
  sigma: number;
  /** Situation-aware model from live_wp_model.json; used only when its status is "shipped". */
  wpModel?: LiveWpModel | null;
  /** Test hook: the clock used to decide which games are "today". */
  now?: Date;
  /** Test hook: skip the slide animation (jsdom has no layout to measure). */
  animate?: boolean;
}

/** Longest last-play line a tile shows; the rest is cut with an ellipsis. */
export const LAST_PLAY_MAX = 110;

export function truncateLastPlay(text: string, max = LAST_PLAY_MAX): string {
  const t = text.trim();
  if (t.length <= max) return t;
  const cut = t.slice(0, max - 1);
  const space = cut.lastIndexOf(' ');
  return `${(space > max * 0.6 ? cut.slice(0, space) : cut).trimEnd()}…`;
}

/**
 * Live home win probability for a tile: the situation-aware model when it has
 * shipped and the feed carries the full situation, else the score-and-clock
 * formula. No quarterback-change adjustment — that stays a followed-game
 * concern on /matchups — so the wall needs no roster file. Null (no figure)
 * when an input the model needs is missing.
 */
function tileHomeWp(live: LiveGame, margin: number, sigma: number, model: LiveWpModel | null): number | null {
  const s = live.situation;
  return situationHomeWp(
    {
      lead: live.home.score - live.away.score,
      period: live.period,
      clockSec: live.clockSec,
      pregameMargin: margin,
      poss: s?.possSide ?? null,
      down: s?.down ?? null,
      ydsToGo: s?.distance ?? null,
      yardline100: s?.yardline100 ?? null,
      homeTimeouts: s?.homeTimeouts ?? null,
      awayTimeouts: s?.awayTimeouts ?? null,
    },
    model,
    { phase: live.state, sigma },
  );
}

const pct = (p: number) => `${Math.round(p * 100)}%`;

interface WallTileData {
  tracked: LiveTrackedGame;
  live: LiveGame;
  /** null when the game has no pre-game projection to start the live number from. */
  hasProjection: boolean;
  /** null (no figure) without a projection or when another input is missing. */
  wp: number | null;
  /** Browser-collected history for the sparkline (shared store, last 10 min). */
  history: WpPoint[];
  excitement: ExcitementSummary | null;
  rank: WallRankScore;
}

const BADGE = 'rounded-full border px-2 py-0.5 font-mono text-[11px] sm:text-[10px]';

/**
 * A tile's link: the game's detail panel on /matchups, with the live tabs. `trailingSlash` is on, so the slash before the query is deliberate.
 */
export const liveWallGameHref = (gameId: string): string =>
  `/matchups/?game=${encodeURIComponent(gameId)}&${LIVE_PARAM}=${encodeURIComponent(gameId)}`;

function WallTile({ data }: { data: WallTileData }) {
  const { tracked, live, hasProjection, wp, history, excitement, rank } = data;
  const lead = live.home.score - live.away.score;
  const { playoff } = tracked;
  const noOvertimeNumber = hidesLiveNumber(playoff, live.period);
  const possSide = live.situation?.possSide ?? null;
  const upset = wp == null ? null : upsetStatus(tracked.predicted_home_win_prob, live.state, wp, lead);
  const underdogAbbr =
    upset?.underdog === 'home' ? tracked.home_team : upset?.underdog === 'away' ? tracked.away_team : null;
  const clutch = isClutch(live.state, live.period, live.clockSec, lead);
  // Clutch time already says "close, and it matters now"; the margin note would only
  // repeat it in a weaker form, so it yields.
  const margin = clutch ? null : marginNote(live.state, lead);
  const ball = possSide === 'home' ? tracked.home_team : possSide === 'away' ? tracked.away_team : null;

  const side = (abbr: string, score: number, which: 'home' | 'away') => (
    <div className="flex items-baseline justify-between gap-2">
      <span className="flex items-center gap-1.5 font-mono font-bold text-white">
        <span
          className={`h-1.5 w-1.5 flex-shrink-0 rounded-full ${possSide === which ? 'bg-amber-300' : 'bg-transparent'}`}
          aria-hidden="true"
        />
        {abbr}
      </span>
      <span className="font-mono text-lg font-black tabular-nums text-white">{score}</span>
    </div>
  );

  return (
    <div className="motion-reduce:transition-none flex h-full flex-col rounded-xl border border-slate-800 bg-surface-raised transition-colors hover:border-emerald-500/40 hover:bg-slate-800/40">
    <Link
      href={liveWallGameHref(tracked.game_id)}
      data-testid={`wall-tile-${tracked.game_id}`}
      data-wall-score={rank.score.toFixed(4)}
      className="flex flex-1 flex-col gap-2 rounded-xl p-3.5"
    >
      {playoff && (
        <div className="font-mono text-[11px] font-semibold text-slate-300">
          {playoff.roundLabel}
          {playoff.neutralSite && <span className="font-normal text-slate-400"> · {NEUTRAL_SITE_LABEL}</span>}
        </div>
      )}
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0 flex-1 space-y-0.5">
          {side(tracked.away_team, live.away.score, 'away')}
          {side(tracked.home_team, live.home.score, 'home')}
        </div>
        <div className="text-right">
          <div className="font-mono text-xs text-slate-300">{live.detail}</div>
          {ball && <div className="font-mono text-[11px] text-amber-300 sm:text-[10px]">{ball} ball</div>}
        </div>
      </div>

      {noOvertimeNumber ? (
        <p className="text-[11px] leading-snug text-slate-400" data-testid={`wall-playoff-ot-${tracked.game_id}`}>
          {PLAYOFF_OT_TEXT}
        </p>
      ) : wp == null ? (
        <div className="flex items-center gap-1.5 font-mono text-[11px] text-slate-400" data-testid={`wall-wp-missing-${tracked.game_id}`}>
          <AlertTriangle className="h-3.5 w-3.5 flex-shrink-0" aria-hidden="true" />
          {hasProjection
            ? 'Live win probability not available: an input the model needs is missing'
            : 'No pre-game projection to start the live number from'}
        </div>
      ) : (
        <div>
          <div className="flex justify-between font-mono text-[11px] text-slate-400 sm:text-[10px]">
            <span>
              {tracked.away_team} {pct(1 - wp)}
            </span>
            <span>
              {tracked.home_team} {pct(wp)}
            </span>
          </div>
          <div
            className="mt-1 flex h-1.5 overflow-hidden rounded-full bg-slate-700"
            aria-label={`${tracked.home_team} win probability ${pct(wp)}`}
          >
            <div className="bg-slate-400" style={{ width: `${(1 - wp) * 100}%` }} />
            <div className="bg-emerald-400" style={{ width: `${wp * 100}%` }} />
          </div>
        </div>
      )}

      {playoff && wp != null && (
        <p className="text-[11px] leading-snug text-slate-400" data-testid={`wall-playoff-note-${tracked.game_id}`}>
          {PLAYOFF_REG_NOTE}
        </p>
      )}

      {wp != null && <WpSparkline points={history} teamLabel={tracked.home_team} />}

      {live.situation && (live.situation.downDistance || live.situation.ballOn) && (
        <div className="font-mono text-[11px] text-slate-400" data-testid={`wall-situation-${tracked.game_id}`}>
          {live.situation.downDistance ?? ''}
          {live.situation.downDistance && live.situation.ballOn ? ' at ' : ''}
          {live.situation.ballOn ?? ''}
        </div>
      )}

      {live.lastPlay && (
        <p className="text-[11px] leading-snug text-slate-400" data-testid={`wall-last-play-${tracked.game_id}`}>
          {truncateLastPlay(live.lastPlay)}
        </p>
      )}

      <div className="mt-auto flex flex-wrap gap-1.5">
        {clutch && (
          <span className={`${BADGE} flex items-center gap-1 border-orange-500/30 bg-orange-500/10 text-orange-300`}>
            <Flame className="h-3 w-3" aria-hidden="true" /> Clutch time
          </span>
        )}
        {upset?.inProgress && underdogAbbr && (
          <span className={`${BADGE} border-amber-500/30 bg-amber-500/10 text-amber-300`}>
            Upset watch: {underdogAbbr} now favored
          </span>
        )}
        {rank.scoringThreat > 0 && (
          <span
            className={`${BADGE} flex items-center gap-1 border-rose-500/30 bg-rose-500/10 text-rose-300`}
            data-testid={`wall-threat-${tracked.game_id}`}
          >
            <Target className="h-3 w-3" aria-hidden="true" /> Scoring threat
          </span>
        )}
        {margin && (
          <span
            className={`${BADGE} border-sky-500/30 bg-sky-500/10 text-sky-300`}
            data-testid={`wall-margin-${tracked.game_id}`}
          >
            {margin}
          </span>
        )}
        {excitement && (
          <span
            className={`${BADGE} flex items-center gap-1 border-slate-600 bg-slate-500/10 text-slate-300`}
            title={`${excitement.tier} — win probability movement over the last 10 min`}
          >
            <Sparkles className="h-3 w-3" aria-hidden="true" /> Swing {excitement.score.toFixed(1)}/10
          </span>
        )}
      </div>
    </Link>
      {wp != null && (
        <div className="px-3.5 pb-2">
          <HowComputedLink testId={`wall-wp-how-${tracked.game_id}`} />
        </div>
      )}
    </div>
  );
}

export function LiveWall({ games, sigma, wpModel, now, animate = true }: LiveWallProps) {
  const model = wpModel && wpModel.status === 'shipped' ? wpModel : null;
  // The page is statically exported on the build date, so "today" is decided in
  // the browser after mount; deciding it during render would mismatch hydration
  // whenever the reader's date differs from the build's.
  const [clientNow, setClientNow] = useState<Date | null>(now ?? null);
  useEffect(() => {
    if (!now) setClientNow(new Date());
  }, [now]);

  const today = useMemo(() => {
    if (!clientNow) return [];
    const dates = new Set(scoreboardDates(clientNow).map((d) => `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6)}`));
    return games.filter((g) => dates.has(g.game_date));
  }, [games, clientNow]);
  const ids = useMemo(() => today.map((g) => g.event_id), [today]);
  const feed = useLiveScoreboard(ids, true, 'live');

  // Win-probability history per game (front-office#353): the shared sessionStorage store, one
  // point per scoreboard poll result the wall already made (no extra requests), the same history
  // the /matchups cards use. A game the published data has finished is dropped.
  const [, setHistoryVersion] = useState(0);
  const tileWp = (tracked: LiveTrackedGame, live: LiveGame): number | null => {
    if (hidesLiveNumber(tracked.playoff, live.period)) return null;
    const pm = pregameMargin(tracked, sigma);
    return pm ? tileHomeWp(live, pm.margin, sigma, model) : null;
  };
  const pollPoint = useRef(tileWp);
  pollPoint.current = tileWp;
  const todayRef = useRef(today);
  todayRef.current = today;
  useEffect(() => {
    if (feed.status !== 'ok' || feed.updatedAt == null) return;
    let added = false;
    for (const tracked of todayRef.current) {
      const live = feed.games[tracked.event_id];
      const phase = cardState(tracked, live).phase;
      if (phase === 'published') {
        dropGame(WP_HISTORY_SPORT, tracked.game_id);
        continue;
      }
      if (!live || phase !== 'live') continue;
      const wp = pollPoint.current(tracked, live);
      if (wp == null) continue;
      appendPoint(WP_HISTORY_SPORT, tracked.game_id, { t: feed.updatedAt, wp });
      added = true;
    }
    if (added) setHistoryVersion((v) => v + 1);
  }, [feed]);

  const tiles: WallTileData[] = [];
  for (const tracked of today) {
    const live = feed.games[tracked.event_id];
    if (!live || live.state !== 'in') continue;
    const hasProjection = pregameMargin(tracked, sigma) != null;
    const wp = tileWp(tracked, live);
    const history = wp == null ? [] : readHistory(WP_HISTORY_SPORT, tracked.game_id);
    const excitement = computeExcitementIndex(history.map((p) => ({ y: p.wp })));
    tiles.push({
      tracked,
      live,
      hasProjection,
      wp,
      history,
      excitement,
      rank: wallRank({
        state: live.state,
        // Playoff overtime has no number by rule, not by a missing input: rank it as an even game.
        homeWp: wp ?? (hidesLiveNumber(tracked.playoff, live.period) ? 0.5 : Number.NaN),
        period: live.period,
        clockSec: live.clockSec,
        lead: live.home.score - live.away.score,
        possSide: live.situation?.possSide ?? null,
        yardline100: live.situation?.yardline100 ?? null,
        excitement: excitement?.score ?? null,
      }),
    });
  }

  // Rank is recomputed on every poll, but the order the reader sees only changes
  // on the WALL_RESORT_MS cadence, so a tile does not slide out from under a
  // reach. Accepted cost: "best game first" can be up to 30s stale.
  const ranksRef = useRef<RankedEntry[]>([]);
  ranksRef.current = tiles.map((t) => ({ id: t.tracked.game_id, rank: t.rank }));
  const [settledOrder, setSettledOrder] = useState<string[]>([]);
  useEffect(() => {
    const timer = setInterval(() => setSettledOrder(wallOrder(ranksRef.current)), WALL_RESORT_MS);
    return () => clearInterval(timer);
  }, []);

  // Membership, as opposed to order, is reconciled as soon as it changes: the
  // first paint settles into rank order, a game that goes final leaves, and a
  // game that kicks off joins at the end until the next re-sort moves it.
  const membershipKey = [...ranksRef.current.map((e) => e.id)].sort().join(',');
  useEffect(() => {
    setSettledOrder((previous) => {
      const present = new Set(ranksRef.current.map((e) => e.id));
      const stillLive = previous.filter((id) => present.has(id));
      const liveSet = new Set(stillLive);
      const added = wallOrder(ranksRef.current.filter((e) => !liveSet.has(e.id)));
      if (added.length === 0 && stillLive.length === previous.length) return previous;
      return [...stillLive, ...added];
    });
  }, [membershipKey]);

  const byId = new Map(tiles.map((t) => [t.tracked.game_id, t]));
  const kept = settledOrder.filter((id) => byId.has(id));
  const keptSet = new Set(kept);
  // A game that kicked off since the last re-sort is appended in rank order
  // rather than held back: the wall never hides a live game.
  const fresh = wallOrder(ranksRef.current.filter((e) => !keptSet.has(e.id)));
  const ordered = [...kept, ...fresh].map((id) => byId.get(id)!);

  // FLIP slide: measure before the re-sort, translate the tile back to where it
  // was, then release it. Skipped entirely when the reader prefers reduced motion.
  const nodes = useRef(new Map<string, HTMLElement>());
  const rects = useRef(new Map<string, { left: number; top: number }>());
  const orderKey = ordered.map((t) => t.tracked.game_id).join(',');
  useEffect(() => {
    const reduced =
      typeof window !== 'undefined' &&
      typeof window.matchMedia === 'function' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const previous = rects.current;
    const current = new Map<string, { left: number; top: number }>();
    for (const [id, el] of nodes.current) {
      const box = el.getBoundingClientRect();
      current.set(id, { left: box.left, top: box.top });
    }
    if (animate && !reduced) {
      for (const [id, el] of nodes.current) {
        const was = previous.get(id);
        const is = current.get(id);
        if (!was || !is) continue;
        const dx = was.left - is.left;
        const dy = was.top - is.top;
        if (Math.abs(dx) < 1 && Math.abs(dy) < 1) continue;
        el.style.transition = 'none';
        el.style.transform = `translate(${dx}px, ${dy}px)`;
        requestAnimationFrame(() => {
          el.style.transition = 'transform 420ms cubic-bezier(0.22, 1, 0.36, 1)';
          el.style.transform = '';
        });
      }
    }
    rects.current = current;
  }, [orderKey, animate]);

  const loading = feed.status === 'loading' && clientNow != null && ids.length > 0;

  return (
    <section aria-labelledby="live-wall-heading" className="space-y-4">
      <PublishLiveGameCount count={ordered.length} />
      <div className="flex flex-wrap items-center gap-2">
        <h2 id="live-wall-heading" className="flex items-center gap-2 text-lg font-black text-white">
          {ordered.length > 0 ? (
            <Radio className="h-4 w-4 text-rose-400" aria-hidden="true" />
          ) : (
            <LayoutGrid className="h-4 w-4 text-emerald-400" aria-hidden="true" />
          )}
          Games in progress
        </h2>
        <span
          data-testid="wall-live-count"
          className="rounded-full border border-emerald-500/30 bg-emerald-500/10 px-2 py-0.5 font-mono text-[11px] text-emerald-300 sm:text-[10px]"
        >
          {ordered.length}
        </span>
        {feed.status === 'unavailable' && (
          <span data-testid="live-scores-unavailable" className="font-mono text-xs text-slate-400">{LIVE_SCORES_UNAVAILABLE}</span>
        )}
        <span data-testid="live-credit" className="text-[11px] text-slate-500">{LIVE_CREDIT}</span>
      </div>

      {ordered.length === 0 ? (
        <div
          data-testid="wall-empty"
          className="rounded-xl border border-slate-800 bg-surface-raised p-6 text-sm text-slate-400"
        >
          <p className="text-white">
            {loading ? 'Looking for games in progress…' : 'No game is in progress right now.'}
          </p>
          <p className="mt-1">
            The wall fills in as games kick off and empties as they finish.{' '}
            <Link href="/matchups" className="text-accent-400 underline decoration-accent-400/50 underline-offset-2 hover:decoration-accent-400">
              Matchups
            </Link>{' '}
            has the scores and the schedule.
          </p>
        </div>
      ) : (
        <div data-testid="wall-grid" className="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
          {ordered.map((tile) => (
            <div
              key={tile.tracked.game_id}
              ref={(el) => {
                if (el) nodes.current.set(tile.tracked.game_id, el);
                else nodes.current.delete(tile.tracked.game_id);
              }}
              className="motion-reduce:transition-none"
            >
              <WallTile data={tile} />
            </div>
          ))}
        </div>
      )}
    </section>
  );
}
