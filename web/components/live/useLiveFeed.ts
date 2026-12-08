'use client';

/**
 * Browser polling for the in-game companion. Plain GETs with no custom headers
 * (a custom header triggers a CORS preflight that ESPN answers with 403).
 * Live state lives in memory only; nothing is written anywhere.
 *
 * Scoreboard: every 15 s while a tracked game is live, 60 s at a break or
 * before kickoff, stops once every tracked game is final. Summary: every 30 s for
 * the one game the reader opened. Both pause while the tab is hidden. A failed request is
 * retried once after a short backoff (lib/live/scoreboardFetch.ts) before the next poll.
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
  type LiveBox,
  type LiveDrive,
  type LiveGame,
  type LivePlay,
  type TeamStatLine,
} from '@/lib/live/espnAdapter';
import { liveFetcher } from '@/lib/live/scoreboardFetch';

export type FeedStatus = 'loading' | 'ok' | 'unavailable';

export interface ScoreboardFeed {
  status: FeedStatus;
  /** Tracked games found on the scoreboard, by event id. */
  games: Record<string, LiveGame>;
  /** Tracked event ids whose payload failed the schema. */
  invalid: string[];
  updatedAt: number | null;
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
  const [feed, setFeed] = useState<ScoreboardFeed>({ status: 'loading', games: {}, invalid: [], updatedAt: null });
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
        setFeed({ status: 'ok', games, invalid, updatedAt: Date.now() });
        const found = Object.values(games);
        // A tracked game that failed the schema, or is not on the scoreboard yet, is retried at
        // the slow rate rather than dropped.
        const missing = trackedIds.length - found.length;
        return scoreboardPollMs(found) ?? (missing > 0 ? 60_000 : null);
      } catch {
        setFeed((f) => ({ ...f, status: 'unavailable', updatedAt: Date.now() }));
        return 60_000;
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
  drives: LiveDrive[];
  /** Live box score, or null when the summary has none yet (or it failed the schema). */
  box: LiveBox | null;
  teamStats: TeamStatLine[] | null;
}

export function useLiveSummary(eventId: string | null, gameState: LiveGame['state'] | null): SummaryFeed {
  const [feed, setFeed] = useState<SummaryFeed>({ status: 'loading', plays: [], drives: [], box: null, teamStats: null });
  const stateRef = useRef(gameState);
  stateRef.current = gameState;
  useEffect(() => setFeed({ status: 'loading', plays: [], drives: [], box: null, teamStats: null }), [eventId]);
  usePoller(
    async () => {
      if (!eventId) return null;
      try {
        const s = adaptSummary(await getJson(summaryUrl(feedBase(), eventId)));
        if (!s.ok) throw new Error(s.error);
        setFeed({ status: 'ok', plays: s.plays, drives: s.drives, box: s.box, teamStats: s.teamStats });
      } catch {
        setFeed((f) => ({ ...f, status: 'unavailable' }));
      }
      return stateRef.current === 'post' ? null : SUMMARY_POLL_MS;
    },
    eventId != null && gameState !== 'pre',
    `${eventId}:${gameState === 'post' ? 'post' : 'live'}`,
  );
  return feed;
}
