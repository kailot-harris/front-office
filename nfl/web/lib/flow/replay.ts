/**
 * Sport-neutral replay stepping. The replay state is one play index
 * `i` in [-1, plays.length - 1] (-1 = before the first play). Each sport
 * supplies its bursts (contiguous play ranges, in order); one burst is shown
 * per replay tick.
 */

/** Replay tick at 1x: one burst every 10 seconds (issue spec). */
export const REPLAY_BURST_MS = 10_000;
export const REPLAY_SPEEDS = [1, 2] as const;
export type ReplaySpeed = (typeof REPLAY_SPEEDS)[number];

export interface Burst {
  /** Sport-specific grouping key (NFL: drive index). */
  key: number;
  /** First and last play index, inclusive. */
  start: number;
  end: number;
}

/** Index of the burst holding play i, or -1 before the first play. */
export function burstOf(bursts: readonly Burst[], i: number): number {
  if (i < 0) return -1;
  return bursts.findIndex((b) => i >= b.start && i <= b.end);
}

/** Play index after stepping one burst forward: the end of the burst after the last completed one. */
export function stepForward(bursts: readonly Burst[], i: number): number {
  if (bursts.length === 0) return i;
  const k = burstOf(bursts, i);
  if (k === -1) return bursts[0].end;
  // Mid-burst: finish this burst; at its end: the whole next one.
  if (i < bursts[k].end) return bursts[k].end;
  return k + 1 < bursts.length ? bursts[k + 1].end : bursts[k].end;
}

/** Play index after stepping one burst back: the end of the burst before the current one (-1 = before kickoff). */
export function stepBack(bursts: readonly Burst[], i: number): number {
  const k = burstOf(bursts, i);
  if (k <= 0) return -1;
  return bursts[k - 1].end;
}

/** Last play index whose x (e.g. game seconds) is at or before `x`; -1 when none. Plays are in game order. */
export function indexAtX(xs: readonly number[], x: number): number {
  let out = -1;
  for (let k = 0; k < xs.length; k++) {
    if (xs[k] <= x) out = k;
    else break;
  }
  return out;
}
