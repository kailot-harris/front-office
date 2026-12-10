'use client';

/**
 * Browser polling for the in-game companion. Plain GETs with no custom headers
 * (a custom header triggers a CORS preflight that ESPN answers with 403).
 * Live state lives in memory only; nothing is written anywhere.
 *
 * Every poll follows the shared request budget (components/fo-shared/liveBudget.js,
 * front-office#350): cards every 30 s, the Live wall and the game panel every 10 s, every
 * 5 s while a tracked game is in a clutch window (last 2:00 of the first half, or the 4th
 * quarter/OT with a margin of 8 or less), nothing while no tracked game is live or due.
 * Errors back off 30 s, 60 s, 2, 4 then 10 min and polling stops for the visit after 5
 * failures in a row. The site-level live-config.json can switch it all off.
 * Both hooks pause while the tab is hidden.
 */
import { useEffect, useRef, useState } from 'react';
import {
  adaptScoreboard,
  adaptSummary,
  feedBase,
  scoreboardDates,
  scoreboardUrl,
  summaryUrl,
  type LiveBox,
  type LiveDrive,
  type LiveGame,
  type LivePlay,
  type TeamStatLine,
} from '@/lib/live/espnAdapter';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { getLiveConfig } from '@/lib/live/liveConfig';
import { BUDGET, isClutch, nextPollMs, type BudgetGame, type LiveConfig } from '@/components/fo-shared/liveBudget';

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

/** Which budget a scoreboard hook polls on: cards, or the Live wall. */
export type ScoreboardView = 'card' | 'live';

const SPORT = 'nfl';

const toBudget = (g: LiveGame): BudgetGame => ({
  state: g.state,
  startTime: g.startTime,
  period: g.period,
  clockSec: g.clockSec,
  inBreak: g.inBreak,
  homeScore: g.home.score,
  awayScore: g.away.score,
});

/** Worst failure count (and its Retry-After) across the URLs one poll needs. */
function failuresAcross(urls: readonly string[]): { count: number; retryAfterMs: number } {
  let count = 0;
  let retryAfterMs = 0;
  for (const u of urls) {
    const f = liveFetcher.failuresFor(u);
    count = Math.max(count, f.count);
    retryAfterMs = Math.max(retryAfterMs, f.retryAfterMs);
  }
  return { count, retryAfterMs };
}

/** Minimum age at which this view may reuse another view's response instead of fetching. */
function minAgeFor(view: ScoreboardView | 'summary', config: LiveConfig, clutch: boolean): number {
  if (clutch) return Math.max(BUDGET.clutchMs, config.clutchMs);
  return view === 'card' ? config.cardMs : config.liveMs;
}

export function useLiveScoreboard(trackedIds: readonly string[], enabled = true, view: ScoreboardView = 'card'): ScoreboardFeed {
  const [feed, setFeed] = useState<ScoreboardFeed>({ status: 'loading', games: {}, invalid: [], updatedAt: null });
  const lastGames = useRef<LiveGame[]>([]);
  const key = `${view}:${trackedIds.join(',')}`;
  usePoller(
    async () => {
      const config = await getLiveConfig();
      if (!config.enabled) {
        // Live switched off site-wide: keep showing the published results.
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        return null;
      }
      const tracked = new Set(trackedIds);
      const base = feedBase();
      const urls = scoreboardDates(new Date()).map((d) => scoreboardUrl(base, d));
      const clutchBefore = lastGames.current.some((g) => isClutch(SPORT, toBudget(g) as Parameters<typeof isClutch>[1]));
      try {
        const minAge = minAgeFor(view, config, clutchBefore);
        const payloads = await Promise.all(urls.map((u) => liveFetcher.getJson(u, minAge)));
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
        lastGames.current = found;
        // A tracked game that failed the schema, or is not on the scoreboard yet, is looked
        // for again at the view's rate rather than dropped.
        return nextPollMs({ view, sport: SPORT, games: found.map(toBudget), config, missing: trackedIds.length - found.length });
      } catch {
        setFeed((f) => ({ ...f, status: 'unavailable', updatedAt: Date.now() }));
        const { count, retryAfterMs } = failuresAcross(urls);
        return nextPollMs({
          view,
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
      const config = await getLiveConfig();
      if (!config.enabled) {
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        return null;
      }
      const url = summaryUrl(feedBase(), eventId);
      // A final game's summary is read once and not polled again.
      const games: BudgetGame[] = stateRef.current === 'post' ? [] : [{ state: 'in', startTime: '' }];
      try {
        const s = adaptSummary(await liveFetcher.getJson(url, minAgeFor('summary', config, false)));
        if (!s.ok) throw new Error(s.error);
        setFeed({ status: 'ok', plays: s.plays, drives: s.drives, box: s.box, teamStats: s.teamStats });
        return nextPollMs({ view: 'summary', sport: SPORT, games, config });
      } catch {
        setFeed((f) => ({ ...f, status: 'unavailable' }));
        if (stateRef.current === 'post') return null;
        const { count, retryAfterMs } = liveFetcher.failuresFor(url);
        return nextPollMs({ view: 'summary', sport: SPORT, games, config, failures: Math.max(1, count), retryAfterMs });
      }
    },
    eventId != null && gameState !== 'pre',
    `${eventId}:${gameState === 'post' ? 'post' : 'live'}`,
  );
  return feed;
}
