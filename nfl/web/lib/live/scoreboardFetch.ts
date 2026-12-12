/**
 * Fault-tolerant, shared ESPN JSON fetch for the live companion (front-office#268).
 *
 * ESPN's public endpoints are unofficial. Under load they sometimes answer with an error or
 * rate-limit response that carries no CORS header, which the browser reports as a network
 * failure. So every request here:
 *
 *   - is retried ONCE after a short backoff, then gives up (the caller keeps showing the last
 *     published results with LIVE_SCORES_UNAVAILABLE as a muted note);
 *   - logs nothing at error or warn level (a failure is expected, not a bug);
 *   - is shared: every caller asking for the same URL while a request is in flight, or within
 *     SHARE_MS of it settling, gets the same promise. The nav badge and the page's live panel
 *     both read the scoreboard on mount, so without this each date was requested twice.
 *
 * The scoreboard URL carries the date (`?dates=YYYYMMDD`), so keying by URL is keying by date.
 */

/** Muted line shown when the live feed cannot be reached (the published results stay on the page). */
import { createBudgetFetcher, type BudgetFetcher } from '@/components/fo-shared/liveBudget';

export { LIVE_CREDIT } from '@/components/fo-shared/liveBudget';

// The shared wording, the same on every sport and the landing page (front-office#268).
export { LIVE_UNAVAILABLE as LIVE_SCORES_UNAVAILABLE } from '@/components/fo-shared/liveBudget';

/** Wait before the single retry. */
export const RETRY_BACKOFF_MS = 1_000;
/** A settled response is reused by other callers for this long. Shorter than any poll interval. */
export const SHARE_MS = 1_500;

export type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

export interface SharedFetcherOptions {
  fetchImpl?: FetchLike;
  backoffMs?: number;
  shareMs?: number;
  now?: () => number;
  sleep?: (ms: number) => Promise<void>;
}

export interface SharedFetcher {
  /** JSON at `url`, fetched at most once per share window and retried once on failure. */
  getJson(url: string): Promise<unknown>;
  /** Forget every cached request (tests). */
  clear(): void;
}

const defaultSleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

export function createSharedFetcher(opts: SharedFetcherOptions = {}): SharedFetcher {
  const fetchImpl: FetchLike = opts.fetchImpl ?? ((url, init) => fetch(url, init));
  const backoffMs = opts.backoffMs ?? RETRY_BACKOFF_MS;
  const shareMs = opts.shareMs ?? SHARE_MS;
  const now = opts.now ?? (() => Date.now());
  const sleep = opts.sleep ?? defaultSleep;
  const entries = new Map<string, { promise: Promise<unknown>; settledAt: number | null }>();

  const once = async (url: string): Promise<unknown> => {
    // Plain GET with no custom headers: a custom header triggers a CORS preflight ESPN refuses.
    const res = await fetchImpl(url, { cache: 'no-store' });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    return res.json();
  };

  const withRetry = async (url: string): Promise<unknown> => {
    try {
      return await once(url);
    } catch {
      await sleep(backoffMs);
      return once(url);
    }
  };

  return {
    getJson(url) {
      const hit = entries.get(url);
      if (hit && (hit.settledAt == null || now() - hit.settledAt < shareMs)) return hit.promise;
      const entry: { promise: Promise<unknown>; settledAt: number | null } = { promise: withRetry(url), settledAt: null };
      const settle = () => {
        entry.settledAt = now();
      };
      // Handled here so a shared rejection never surfaces as an unhandled rejection; callers
      // still receive the original promise and handle the failure themselves.
      entry.promise.then(settle, settle);
      entries.set(url, entry);
      return entry.promise;
    },
    clear() {
      entries.clear();
    },
  };
}

/** The page-wide fetcher every live hook uses. */
/**
 * The page-wide fetcher every live hook uses: the shared request budget (front-office#350).
 * It shares in-flight requests, reuses results younger than the caller's interval (never under
 * 5 s), shares results with other open tabs, and counts failures for the backoff. It does not
 * retry immediately; a failure waits for the next scheduled poll. createSharedFetcher above is
 * kept for its tests and is no longer used by the live hooks.
 */
export const liveFetcher: BudgetFetcher = createBudgetFetcher();
