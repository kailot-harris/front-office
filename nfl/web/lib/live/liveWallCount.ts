/**
 * The number of games currently in progress, shared with the nav badge
 * (NFL_analytics#305).
 *
 * A module-level store rather than a second poller on purpose: the wall and the
 * /matchups panel each already hold a scoreboard subscription, and the live-wall
 * feature is specified to cost exactly one scoreboard request per poll for the
 * whole slate. Whichever live panel is mounted publishes the count here and the
 * nav entry reads it; nothing in this file touches the network.
 */
let count = 0;
const listeners = new Set<() => void>();

export function publishLiveGameCount(next: number): void {
  const n = Number.isFinite(next) && next > 0 ? Math.floor(next) : 0;
  if (n === count) return;
  count = n;
  for (const listener of listeners) listener();
}

export const liveGameCount = (): number => count;

export function subscribeLiveGameCount(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/** Test hook: drop the published count and every listener. */
export function resetLiveGameCount(): void {
  count = 0;
  listeners.clear();
}
