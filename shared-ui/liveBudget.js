/**
 * Live scores request budget (front-office#350, epic #354).
 *
 * Framework-free ES module: no React, no imports, so the plain-HTML landing page can load it
 * with <script type="module"> and each sport's Next app imports it from components/fo-shared/.
 * Types live in liveBudget.d.ts beside this file.
 *
 * ESPN's scoreboard endpoints are unofficial and publish no rate limit, so every live view on
 * the site goes through this one budget, per visitor:
 *   - cards (Today hub, team pages, landing, nav badge) poll every 30 s;
 *   - the Live wall and the game panel poll every 10 s;
 *   - while a game is in a clutch window (per-sport rules below) every 5 s;
 *   - nothing is fetched when no tracked game is live or due;
 *   - errors back off 30 s, 60 s, 2 min, 4 min, then 10 min; Retry-After is respected;
 *     after 5 failures in a row live polling stops for the visit;
 *   - a site-level live-config.json can switch live off or raise (never lower) the intervals,
 *     and a missing or invalid config means OFF.
 * The intervals follow ESPN's own Cache-Control: max-age (scoreboards 10 s idle, 3-5 s live;
 * measured 2026-12-09). 30 s is the least common multiple of those lifetimes and 5 s is the
 * floor, because polling faster mostly returns the same cached copy.
 */

/** Credit line shown wherever live ESPN data appears. */
export const LIVE_CREDIT = 'Live scores: ESPN';

/**
 * The one muted line every live view shows when the ESPN feed fails (front-office#268): the
 * published rows stay on the page and nothing is logged. Same words on the landing page
 * (assets/landing/digest.js keeps a copy; tools/test_live_budget.mjs checks they match).
 */
export const LIVE_UNAVAILABLE = 'Live scores unavailable; showing last published results';

export const BUDGET = Object.freeze({
  cardMs: 30_000,
  liveMs: 10_000,
  summaryMs: 10_000,
  clutchMs: 5_000,
  /** No view ever fetches the same URL more often than this. */
  floorMs: 5_000,
  backoffMs: Object.freeze([30_000, 60_000, 120_000, 240_000, 600_000]),
  /** Failures in a row after which live polling stops for the visit. */
  maxFailures: 5,
  /** How often a page re-reads live-config.json. */
  configRefreshMs: 600_000,
});

const VIEW_MS = { card: BUDGET.cardMs, live: BUDGET.liveMs, summary: BUDGET.summaryMs };

const margin = (g) => Math.abs(Number(g.homeScore) - Number(g.awayScore));

/**
 * Clutch windows (owner spec interview, 2026-12-09). Close-score thresholds come from each
 * sport repo's build_clutch_dataset.R; MLB has no game-state definition in its repo, so it
 * uses a baseline still to be verified in spring training.
 *
 *   NBA, WNBA: last 1:00 of Q1-Q3 (time only), or Q4/OT at 5:00 or less with margin <= 5.
 *   NFL: last 2:00 of the first half (time only), or Q4/OT with margin <= 8.
 *   MLB: 7th inning or later with margin <= 1, or the tying run on base or at bat.
 */
export function isClutch(sport, g) {
  if (!g || g.state !== 'in' || g.inBreak) return false;
  const period = Number(g.period);
  const clock = Number(g.clockSec);
  const m = margin(g);
  if (!Number.isFinite(period) || !Number.isFinite(m)) return false;
  switch (sport) {
    case 'nba':
    case 'wnba':
      if (!Number.isFinite(clock)) return false;
      if (period >= 1 && period <= 3) return clock <= 60;
      return period >= 4 && clock <= 300 && m <= 5;
    case 'nfl':
      if (period === 2) return Number.isFinite(clock) && clock <= 120;
      return period >= 4 && m <= 8;
    case 'mlb':
      return period >= 7 && (m <= 1 || g.tyingRunOnBaseOrAtBat === true);
    default:
      return false;
  }
}

/** Parses a Retry-After header value (seconds or HTTP date) into milliseconds, or 0. */
export function parseRetryAfter(value, nowMs = Date.now()) {
  if (value == null || value === '') return 0;
  const secs = Number(value);
  if (Number.isFinite(secs)) return Math.max(0, secs * 1000);
  const at = Date.parse(String(value));
  return Number.isFinite(at) ? Math.max(0, at - nowMs) : 0;
}

/**
 * Delay before the next fetch for one view, or null to stop.
 *
 * @param {object} args
 * @param {'card'|'live'|'summary'} args.view
 * @param {string} args.sport
 * @param {Array<object>} args.games  tracked games: { state: 'pre'|'in'|'post', startTime, ...clutch fields }
 * @param {number} [args.nowMs]
 * @param {number} [args.failures]   failures in a row so far
 * @param {number} [args.retryAfterMs]
 * @param {object|null} [args.config]  result of parseLiveConfig()
 * @param {number} [args.missing]    tracked games not on the scoreboard yet
 */
export function nextPollMs({ view, sport, games, nowMs = Date.now(), failures = 0, retryAfterMs = 0, config = null, missing = 0 }) {
  if (!config || config.enabled !== true) return null;
  if (failures >= BUDGET.maxFailures) return null;
  const viewMs = Math.max(VIEW_MS[view] ?? BUDGET.cardMs, view === 'card' ? config.cardMs : config.liveMs);
  const clutchMs = Math.max(BUDGET.clutchMs, config.clutchMs);
  if (failures > 0) {
    const step = BUDGET.backoffMs[Math.min(failures, BUDGET.backoffMs.length) - 1];
    return Math.max(step, retryAfterMs, viewMs);
  }
  const list = Array.isArray(games) ? games : [];
  const due = list.filter((g) => g.state === 'in' || (g.state === 'pre' && !(Date.parse(g.startTime) > nowMs)));
  if (due.length > 0) {
    if (view !== 'summary' && due.some((g) => isClutch(sport, g))) return Math.max(BUDGET.floorMs, clutchMs);
    return Math.max(BUDGET.floorMs, viewMs);
  }
  // Nothing live: sleep until the first scheduled start, without fetching in between.
  const starts = list.filter((g) => g.state === 'pre').map((g) => Date.parse(g.startTime)).filter(Number.isFinite);
  if (starts.length > 0) return Math.max(BUDGET.floorMs, viewMs, Math.min(...starts) - nowMs);
  // A tracked game not on the scoreboard yet is looked for again at the view's rate.
  if (missing > 0) return Math.max(BUDGET.floorMs, viewMs);
  return null;
}

/**
 * Validates live-config.json. Anything missing or invalid means live is OFF: when in doubt,
 * fail away from ESPN. Intervals can only raise the code's minimums.
 */
export function parseLiveConfig(raw) {
  const off = { enabled: false, cardMs: BUDGET.cardMs, liveMs: BUDGET.liveMs, clutchMs: BUDGET.clutchMs };
  if (!raw || typeof raw !== 'object' || raw.enabled !== true) return off;
  const sec = (v, min) => (typeof v === 'number' && Number.isFinite(v) && v * 1000 >= min ? v * 1000 : min);
  return {
    enabled: true,
    cardMs: sec(raw.cardSec, BUDGET.cardMs),
    liveMs: sec(raw.liveSec, BUDGET.liveMs),
    clutchMs: sec(raw.clutchSec, BUDGET.clutchMs),
  };
}

/** Fetches and validates the config. Any failure returns OFF. */
export async function loadLiveConfig(url, fetchImpl = (u, i) => fetch(u, i)) {
  try {
    const res = await fetchImpl(url, { cache: 'no-store' });
    if (!res.ok) {
      // Read and discard the body: an unread error page keeps the request open, which holds
      // a page out of network idle (the static e2e servers answer a missing config with 404.html).
      await res.text().catch(() => {});
      return parseLiveConfig(null);
    }
    return parseLiveConfig(await res.json());
  } catch {
    return parseLiveConfig(null);
  }
}

export class LiveFetchError extends Error {
  constructor(message, retryAfterMs = 0) {
    super(message);
    this.name = 'LiveFetchError';
    this.retryAfterMs = retryAfterMs;
  }
}

/**
 * One fetcher per page. Requests for the same URL share an in-flight promise, and a result
 * younger than the caller's minimum age is reused instead of fetching again. Results are also
 * shared with other open tabs of the site over BroadcastChannel (memory only; nothing is
 * written to storage). Failures are counted per URL; the caller asks failuresFor(url) to back
 * off. There is no immediate retry: a failure waits for the next scheduled poll.
 */
export function createBudgetFetcher(opts = {}) {
  const fetchImpl = opts.fetchImpl ?? ((u, i) => fetch(u, i));
  const now = opts.now ?? (() => Date.now());
  const entries = new Map(); // url -> { at, data } | { promise }
  const failures = new Map(); // url -> { count, retryAfterMs }
  let channel = null;
  if (opts.channel !== null && typeof BroadcastChannel !== 'undefined') {
    try {
      channel = opts.channel ?? new BroadcastChannel('fo-live-budget');
      channel.onmessage = (ev) => {
        const m = ev && ev.data;
        if (!m || typeof m.url !== 'string' || typeof m.at !== 'number') return;
        const cur = entries.get(m.url);
        if (!cur || cur.at == null || cur.at < m.at) entries.set(m.url, { at: m.at, data: m.data });
      };
    } catch {
      channel = null;
    }
  }

  const fetchOnce = async (url) => {
    // Plain GET with no custom headers: a custom header triggers a CORS preflight ESPN refuses.
    const res = await fetchImpl(url, { cache: 'no-store' });
    if (!res.ok) {
      const ra = res.headers && typeof res.headers.get === 'function' ? res.headers.get('Retry-After') : null;
      throw new LiveFetchError(`HTTP ${res.status}`, parseRetryAfter(ra, now()));
    }
    return res.json();
  };

  return {
    /** JSON at `url`; reuses a result younger than minAgeMs (never below BUDGET.floorMs). */
    async getJson(url, minAgeMs = BUDGET.floorMs) {
      const age = Math.max(BUDGET.floorMs, minAgeMs);
      const hit = entries.get(url);
      if (hit && hit.promise) return hit.promise;
      if (hit && hit.at != null && now() - hit.at < age) return hit.data;
      const promise = fetchOnce(url).then(
        (data) => {
          const at = now();
          entries.set(url, { at, data });
          failures.delete(url);
          if (channel) {
            try {
              channel.postMessage({ url, at, data });
            } catch {
              /* another tab simply fetches for itself */
            }
          }
          return data;
        },
        (err) => {
          if (hit && hit.at != null) entries.set(url, hit);
          else entries.delete(url);
          const prev = failures.get(url);
          failures.set(url, {
            count: (prev ? prev.count : 0) + 1,
            retryAfterMs: err instanceof LiveFetchError ? err.retryAfterMs : 0,
          });
          throw err;
        },
      );
      entries.set(url, { promise });
      return promise;
    },
    failuresFor(url) {
      return failures.get(url) ?? { count: 0, retryAfterMs: 0 };
    },
    clear() {
      entries.clear();
      failures.clear();
    },
    close() {
      if (channel) channel.close();
    },
  };
}

/**
 * On-screen grade for a game ESPN shows as final but the published data does not have yet
 * (front-office#351). Same rule as tools/refresh_live_results.R: the committed pick against
 * ESPN's winner, nothing re-derived. Returns null for ties, missing picks or unfinished games.
 */
export function gradePick(predictedWinnerAbbr, game) {
  if (!predictedWinnerAbbr || !game || game.state !== 'post') return null;
  const hs = Number(game.homeScore);
  const as = Number(game.awayScore);
  if (!Number.isFinite(hs) || !Number.isFinite(as) || hs === as) return null;
  const winner = hs > as ? game.homeAbbr : game.awayAbbr;
  if (!winner) return null;
  return String(predictedWinnerAbbr).toUpperCase() === String(winner).toUpperCase() ? 'correct' : 'incorrect';
}
