/**
 * Sport-neutral replay state for archived game flow (NBA_analytics#371).
 *
 * All replay state is one play index: everything shown (chart, score, stat lines) is
 * computed from plays[0..index]. Bursts are the steps the replay takes every
 * REPLAY_TICK_MS; each sport supplies its own rule for which burst a play falls in
 * (see lib/flow/nbaReplay.ts), and burstEnds turns that into play indices.
 */
import type { FlowPlay } from '@/lib/flow/archiveSchema';

/** One burst of game time is shown every 10 seconds at 1x (issue #371). */
export const REPLAY_TICK_MS = 10_000;
export const REPLAY_SPEEDS = [1, 2] as const;
export type ReplaySpeed = (typeof REPLAY_SPEEDS)[number];

/**
 * Last play index of each burst, from each play's burst number (feed order). A burst's
 * end is the play before the first play that falls in a later burst, so the replay
 * never shows a play before one that precedes it in the feed. Empty bursts repeat the
 * previous end (-1 before the first play).
 */
export function burstEnds(burstOfPlay: readonly number[], totalBursts: number): number[] {
  const ends: number[] = [];
  let i = 0;
  for (let b = 0; b < totalBursts; b++) {
    while (i < burstOfPlay.length && burstOfPlay[i] <= b) i++;
    ends.push(i - 1);
  }
  // Plays past the last counted burst (should not happen) belong to the final burst.
  if (ends.length > 0) ends[ends.length - 1] = burstOfPlay.length - 1;
  return ends;
}

/** Index after one step forward: the end of the next burst that moves past `index`. */
export function stepForward(index: number, ends: readonly number[]): number {
  for (const e of ends) if (e > index) return e;
  return ends.length ? ends[ends.length - 1] : index;
}

/** Index after one step back: the end of the latest burst before `index` (0 at the start). */
export function stepBack(index: number, ends: readonly number[]): number {
  let out = 0;
  for (const e of ends) if (e < index && e >= 0) out = e;
  return out;
}

/** The burst (0-based) the replay is in at `index`. */
export function burstAt(index: number, ends: readonly number[]): number {
  const b = ends.findIndex((e) => e >= index);
  return b < 0 ? Math.max(0, ends.length - 1) : b;
}

export const clampIndex = (index: number, n: number) => Math.max(0, Math.min(n - 1, Math.round(index)));

/** Score after play `index`. */
export function scoreAt(plays: readonly FlowPlay[], index: number): { home: number; away: number } {
  const p = plays[clampIndex(index, plays.length)];
  return p ? { home: p.homeScore, away: p.awayScore } : { home: 0, away: 0 };
}

export interface FlowPoint {
  index: number;
  /** Game time position (seconds from the start), sport-specific; see the sport module. */
  x: number;
  /** Home score minus away score after the play. */
  margin: number;
  /** Stored home win probability after the play (archive homeWp), never recomputed here. */
  wp: number | null;
}

/** Chart points, one per play, using the sport's game-time function for x. */
export function flowPoints(plays: readonly FlowPlay[], gameSec: (p: FlowPlay) => number): FlowPoint[] {
  return plays.map((p, i) => ({ index: i, x: gameSec(p), margin: p.homeScore - p.awayScore, wp: p.homeWp }));
}

/** The chart plots stored win probability when every play has one, else the score margin. */
export const hasStoredWp = (points: readonly FlowPoint[]) => points.length > 0 && points.every((p) => p.wp != null);

/** Index of the last play at or before game time `x` (0 when x is before every play). */
export function indexAtX(points: readonly FlowPoint[], x: number): number {
  let out = 0;
  for (const p of points) {
    if (p.x <= x) out = p.index;
    else break;
  }
  return out;
}
