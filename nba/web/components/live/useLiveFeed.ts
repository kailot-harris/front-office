'use client';

/**
 * Browser polling for the in-game companion. Plain GETs with no custom headers
 * (a custom header triggers a CORS preflight that ESPN answers with 403).
 * Live state lives in memory only; nothing is written anywhere.
 *
 * Scoreboard: every 2 s once a tracked game is in progress or past its
 * scheduled start (breaks included), up to 60 s before that, stops once every
 * tracked game is final. Summary: every 2 s for the one game the reader opened.
 * A failed request is retried once after a short backoff (lib/live/scoreboardFetch.ts), then
 * the next poll comes after 10 s. Both pause while the tab is hidden.
 */
import { useEffect, useRef, useState } from 'react';
import {
  adaptScoreboard,
  adaptSummary,
  feedBase,
  scoreboardDates,
  scoreboardPollMs,
  scoreboardUrl,
  summaryUrl,
  SUMMARY_POLL_MS,
  ERROR_POLL_MS,
  IDLE_POLL_MS,
  type LiveBox,
  type LiveGame,
  type LivePlay,
} from '@/lib/live/espnAdapter';

import type { LiveInjuryItem } from '@/lib/live/liveWp';
import { liveFetcher } from '@/lib/live/scoreboardFetch';

export type FeedStatus = 'loading' | 'ok' | 'unavailable';

/** If a live scoreboard has not received a fresh response for this long, flag a stall. */
export const FEED_STALL_MS = 30_000;

export interface ScoreboardFeed {
  status: FeedStatus;
  /** Tracked games found on the scoreboard, by event id. */
  games: Record<string, LiveGame>;
  /** Tracked event ids whose payload failed the schema. */
  invalid: string[];
  updatedAt: number | null;
  /** True when at least one game is live and the feed has not refreshed within FEED_STALL_MS. */
  stalled: boolean;
}

const isHidden = () => typeof document !== 'undefined' && document.visibilityState === 'hidden';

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

/** Shared across every live hook on the page: one request per URL (date), retried once (front-office#268). */
const getJson = (url: string): Promise<unknown> => liveFetcher.getJson(url);

export function useLiveScoreboard(trackedIds: readonly string[], enabled = true): ScoreboardFeed {
  const [feed, setFeed] = useState<ScoreboardFeed>({ status: 'loading', games: {}, invalid: [], updatedAt: null, stalled: false });
  const key = trackedIds.join(',');
  usePoller(
    async () => {
      const tracked = new Set(trackedIds);
      const base = feedBase();
      try {
        const payloads = await Promise.all(scoreboardDates(new Date()).map((d) => getJson(scoreboardUrl(base, d))));
        const games: Record<string, LiveGame> = {};
        const invalid: string[] = [];
        for (const payload of payloads) {
          const sb = adaptScoreboard(payload);
          if (!sb.ok) throw new Error(sb.error);
          for (const ev of sb.events) {
            if (ev.ok && tracked.has(ev.game.eventId)) games[ev.game.eventId] = ev.game;
            else if (!ev.ok && ev.eventId && tracked.has(ev.eventId)) invalid.push(ev.eventId);
          }
        }
        setFeed({ status: 'ok', games, invalid, updatedAt: Date.now(), stalled: false });
        const found = Object.values(games);
        // A tracked game that failed the schema, or is not on the scoreboard yet, is retried at
        // the slow rate rather than dropped.
        const missing = trackedIds.length - found.length;
        return scoreboardPollMs(found) ?? (missing > 0 ? IDLE_POLL_MS : null);
      } catch {
        setFeed((f) => {
          const anyLive = Object.values(f.games).some((g) => g.state === 'in');
          const stalled = anyLive && f.updatedAt != null && Date.now() - f.updatedAt >= FEED_STALL_MS;
          return { ...f, status: 'unavailable', stalled };
        });
        return ERROR_POLL_MS;
      }
    },
    enabled && trackedIds.length > 0,
    key,
  );
  return feed;
}

export interface SummaryFeed {
  status: FeedStatus;
  plays: LivePlay[];
  /** Live box score, or null when the summary has none yet (or it failed the schema). */
  box: LiveBox | null;
  /** Whitelisted ESPN injury statuses for late scratches & in-game ruled-out players. */
  injuries: LiveInjuryItem[];
}

export function useLiveSummary(eventId: string | null, gameState: LiveGame['state'] | null): SummaryFeed {
  const [feed, setFeed] = useState<SummaryFeed>({ status: 'loading', plays: [], box: null, injuries: [] });
  const stateRef = useRef(gameState);
  stateRef.current = gameState;
  useEffect(() => setFeed({ status: 'loading', plays: [], box: null, injuries: [] }), [eventId]);
  usePoller(
    async () => {
      if (!eventId) return null;
      try {
        const s = adaptSummary(await getJson(summaryUrl(feedBase(), eventId)));
        if (!s.ok) throw new Error(s.error);
        setFeed({ status: 'ok', plays: s.plays, box: s.box, injuries: s.injuries });
      } catch {
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        return stateRef.current === 'post' ? null : ERROR_POLL_MS;
      }
      return stateRef.current === 'post' ? null : SUMMARY_POLL_MS;
    },
    eventId != null && gameState !== 'pre',
    `${eventId}:${gameState === 'post' ? 'post' : 'live'}`,
  );
  return feed;
}
