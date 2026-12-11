'use client';

/**
 * Browser polling of ESPN's WNBA scoreboard for the live cards (front-office#351). Modelled on
 * NBA_analytics components/live/useLiveFeed.ts, cut down to the 'card' view.
 *
 * Plain GETs with no custom headers (a custom header triggers a CORS preflight ESPN refuses).
 * Live state lives in memory only; nothing is written anywhere. Every poll follows the shared
 * request budget (components/fo-shared/liveBudget.js, front-office#350): every 30 s while a
 * tracked game is live or due, every 5 s in a clutch window, nothing otherwise. Errors back off
 * and polling stops for the visit after repeated failures. The site-level live-config.json can
 * switch it all off (a missing or invalid file means off). Polling pauses while the tab is hidden.
 */
import { useEffect, useRef, useState } from 'react';
import { adaptScoreboard, feedBase, scoreboardDates, scoreboardUrl, type LiveGame } from '@/lib/live/espnAdapter';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { getLiveConfig } from '@/lib/live/liveConfig';
import { BUDGET, isClutch, nextPollMs, type BudgetGame, type LiveConfig } from '@/components/fo-shared/liveBudget';

export type FeedStatus = 'loading' | 'ok' | 'unavailable';

export interface ScoreboardFeed {
  status: FeedStatus;
  /** Tracked games found on the scoreboard, by ESPN event id (the committed game_id). */
  games: Record<string, LiveGame>;
  updatedAt: number | null;
}

const SPORT = 'wnba';
const VIEW = 'card';

const isHidden = () => typeof document !== 'undefined' && document.visibilityState === 'hidden';

const toBudget = (g: LiveGame): BudgetGame => ({
  state: g.state,
  startTime: g.startTime,
  period: g.period,
  clockSec: g.clockSec,
  inBreak: g.inBreak,
  homeScore: g.home.score,
  awayScore: g.away.score,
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

export function useLiveScoreboard(trackedIds: readonly string[], enabled = true): ScoreboardFeed {
  const [feed, setFeed] = useState<ScoreboardFeed>({ status: 'loading', games: {}, updatedAt: null });
  const lastGames = useRef<LiveGame[]>([]);
  usePoller(
    async () => {
      const config = await getLiveConfig();
      if (!config.enabled) {
        // Live switched off site-wide: keep showing the published results.
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        return null;
      }
      const tracked = new Set(trackedIds);
      const urls = scoreboardDates(new Date()).map((d) => scoreboardUrl(feedBase(), d));
      const clutch = lastGames.current.some((g) => isClutch(SPORT, toBudget(g) as Parameters<typeof isClutch>[1]));
      try {
        const payloads = await Promise.all(urls.map((u) => liveFetcher.getJson(u, minAgeFor(config, clutch))));
        const games: Record<string, LiveGame> = {};
        for (const payload of payloads) {
          const sb = adaptScoreboard(payload);
          if (!sb.ok) throw new Error(sb.error);
          for (const ev of sb.events) if (ev.ok && tracked.has(ev.game.eventId)) games[ev.game.eventId] = ev.game;
        }
        setFeed({ status: 'ok', games, updatedAt: Date.now() });
        const found = Object.values(games);
        lastGames.current = found;
        // A tracked game not on the scoreboard yet is looked for again at the card rate.
        return nextPollMs({ view: VIEW, sport: SPORT, games: found.map(toBudget), config, missing: trackedIds.length - found.length });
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
          missing: trackedIds.length,
        });
      }
    },
    enabled && trackedIds.length > 0,
    trackedIds.join(','),
  );
  return feed;
}
