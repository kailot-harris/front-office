'use client';

/**
 * Progressive row rendering for long tables (Players hub, 2026-12-10).
 *
 * After front-office#383 (#475) the Players hub rendered every row of two long tables at
 * once: the projections table (330 rows, ~7,500 DOM nodes) and the season win
 * probability table (~310 rows, ~5,000 nodes). With the league leaders and an open player
 * panel, /players?player=<id> came to ~14,700 nodes. Hydrating all of that is slow on a
 * busy machine, which is what pushed the deep-linked player panel past the e2e tests'
 * 10-second wait in CI (player-panel.spec.ts, score-view.spec.ts, wpa.spec.ts) and is
 * just as slow for a reader on a phone.
 *
 * So a table renders its first `initial` rows, then a sentinel row. When the sentinel
 * comes within `rootMargin` of the viewport the next `step` rows render, and so on, so
 * scrolling never meets the end of what is drawn. The sentinel row also holds a
 * "Show all" button for keyboard and screen-reader users. Every row stays reachable;
 * sorting and filtering still run over the full list, and rank numbers come from the
 * full list.
 *
 * The first render is the same on the server and the client (`initial` rows), so the
 * static export hydrates cleanly. Without IntersectionObserver (jsdom, old browsers)
 * every row renders right after mount.
 */
import { useCallback, useEffect, useRef, useState, type RefObject } from 'react';

export interface ProgressiveRows<T extends Element> {
  /** How many rows to render now (never more than `total`). */
  count: number;
  /** True while rows are held back; render the sentinel row only then. */
  hasMore: boolean;
  /** How many rows are held back. */
  remaining: number;
  /** Attach to the sentinel row. */
  sentinelRef: RefObject<T>;
  /** Render every row now (the sentinel's button). */
  showAll: () => void;
}

export const PROGRESSIVE_INITIAL_ROWS = 40;
export const PROGRESSIVE_STEP_ROWS = 60;

export function useProgressiveRows<T extends Element = HTMLTableRowElement>(
  total: number,
  { initial = PROGRESSIVE_INITIAL_ROWS, step = PROGRESSIVE_STEP_ROWS, rootMargin = '800px 0px' } = {},
): ProgressiveRows<T> {
  const [limit, setLimit] = useState(initial);
  const sentinelRef = useRef<T>(null);
  const count = Math.min(total, limit);
  const hasMore = count < total;

  const showAll = useCallback(() => setLimit(Number.POSITIVE_INFINITY), []);

  useEffect(() => {
    if (!hasMore) return undefined;
    if (typeof IntersectionObserver === 'undefined') {
      setLimit(Number.POSITIVE_INFINITY);
      return undefined;
    }
    const el = sentinelRef.current;
    if (!el) return undefined;
    const io = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) setLimit((n) => n + step);
      },
      { rootMargin },
    );
    io.observe(el);
    // Re-observed after each growth (count changes), so a sentinel that is still in
    // range after a step fires again.
    return () => io.disconnect();
  }, [hasMore, count, step, rootMargin]);

  return { count, hasMore, remaining: Math.max(0, total - count), sentinelRef, showAll };
}
