'use client';

/**
 * Browser polling of ESPN's MLB scoreboard for the live cards (front-office#351). Ported from
 * WNBA_analytics components/live/useLiveScoreboard.ts (itself cut down from NBA_analytics
 * useLiveFeed.ts) to the 'card' view. MLB has no live model, so this carries scores and game
 * state only, never a win probability.
 *
 * Plain GETs with no custom headers (a custom header triggers a CORS preflight ESPN refuses).
 * Live state lives in memory only; nothing is written anywhere. Every poll follows the shared
 * request budget (components/fo-shared/liveBudget.js, front-office#350) through its own fetcher
 * (lib/live/scoreboardFetch.ts): every 30 s while a tracked game is live or due, every 5 s in an
 * MLB clutch window, nothing otherwise. Errors back off and polling stops for the visit after
 * repeated failures. The site-level live-config.json can switch it all off (a missing or invalid
 * file means off). Polling pauses while the tab is hidden.
 */
import { useEffect, useRef, useState } from 'react';
import {
  adaptScoreboard,
  feedBase,
  isoDate,
  scoreboardDates,
  scoreboardUrl,
  tyingRunOnBaseOrAtBat,
  type LiveGame,
} from '@/lib/live/espnAdapter';
import { matchLiveGames, type TrackedGame } from '@/lib/live/cardState';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { getLiveConfig } from '@/lib/live/liveConfig';
import { BUDGET, isClutch, nextPollMs, type BudgetGame, type LiveConfig } from '@/components/fo-shared/liveBudget';

export type FeedStatus = 'loading' | 'ok' | 'unavailable';

export interface ScoreboardFeed {
  status: FeedStatus;
  /** Tracked games found on the scoreboard, by committed game_id (game_pk). */
  games: Record<string, LiveGame>;
  updatedAt: number | null;
}

const SPORT = 'mlb';
const VIEW = 'card';

const isHidden = () => typeof document !== 'undefined' && document.visibilityState === 'hidden';

const toBudget = (g: LiveGame): BudgetGame => ({
  state: g.state,
  startTime: g.startTime,
  period: g.inning,
  inBreak: g.half === 'middle' || g.half === 'end',
  homeScore: g.home.score,
  awayScore: g.away.score,
  tyingRunOnBaseOrAtBat: tyingRunOnBaseOrAtBat(g),
});

function minAgeFor(config: LiveConfig, clutch: boolean): number {
  return clutch ? Math.max(BUDGET.clutchMs, config.clutchMs) : config.cardMs;
}

/** Runs `tick` now and again after the delay it returns; pauses while the page is hidden. */
function usePoller(tick: () => Promise<number | null>, enabled: boolean, key: string) {
  const tickRef = useRef(tick);
  tickRef.current = tick;
  useEffect(() => {
    if (!enabled) return;
    let timer: ReturnType<typeof setTimeout> | null = null;
    let stopped = false;
    let running = false;
    const clear = () => {
      if (timer) clearTimeout(timer);
      timer = null;
    };
    const run = async () => {
      if (stopped || running || isHidden()) return;
      running = true;
      clear();
      let next: number | null = null;
      try {
        next = await tickRef.current();
      } finally {
        running = false;
      }
      if (!stopped && next != null && !isHidden()) timer = setTimeout(run, next);
    };
    const onVisibility = () => {
      if (isHidden()) clear();
      else void run();
    };
    document.addEventListener('visibilitychange', onVisibility);
    void run();
    return () => {
      stopped = true;
      clear();
      document.removeEventListener('visibilitychange', onVisibility);
    };
  }, [enabled, key]);
}

export function useLiveScoreboard(tracked: readonly TrackedGame[], enabled = true): ScoreboardFeed {
  const [feed, setFeed] = useState<ScoreboardFeed>({ status: 'loading', games: {}, updatedAt: null });
  const lastGames = useRef<LiveGame[]>([]);
  const trackedRef = useRef(tracked);
  trackedRef.current = tracked;
  usePoller(
    async () => {
      const config = await getLiveConfig();
      if (!config.enabled) {
        // Live switched off site-wide: keep showing the published results.
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        return null;
      }
      const list = trackedRef.current;
      const dates = scoreboardDates(new Date());
      const urls = dates.map((d) => scoreboardUrl(feedBase(), d));
      const clutch = lastGames.current.some((g) => isClutch(SPORT, toBudget(g) as Parameters<typeof isClutch>[1]));
      try {
        const payloads = await Promise.all(urls.map((u) => liveFetcher.getJson(u, minAgeFor(config, clutch))));
        const espn: Array<{ date: string; game: LiveGame }> = [];
        payloads.forEach((payload, i) => {
          const sb = adaptScoreboard(payload);
          if (!sb.ok) throw new Error(sb.error);
          for (const ev of sb.events) if (ev.ok) espn.push({ date: isoDate(dates[i]), game: ev.game });
        });
        const games = matchLiveGames(list, espn);
        setFeed({ status: 'ok', games, updatedAt: Date.now() });
        const found = Object.values(games);
        lastGames.current = found;
        // A tracked game not on the scoreboard yet is looked for again at the card rate.
        return nextPollMs({ view: VIEW, sport: SPORT, games: found.map(toBudget), config, missing: list.length - found.length });
      } catch {
        let count = 0;
        let retryAfterMs = 0;
        for (const u of urls) {
          const f = liveFetcher.failuresFor(u);
          count = Math.max(count, f.count);
          retryAfterMs = Math.max(retryAfterMs, f.retryAfterMs);
        }
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        return nextPollMs({
          view: VIEW,
          sport: SPORT,
          games: lastGames.current.map(toBudget),
          config,
          failures: Math.max(1, count),
          retryAfterMs,
          missing: list.length,
        });
      }
    },
    enabled && tracked.length > 0,
    tracked.map((t) => t.game_id).join(','),
  );
  return feed;
}
