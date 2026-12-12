/**
 * Sport-neutral replay state for archived game flow (front-office#429; moved from NBA
 * Analytics web/lib/flow/replay.ts, NBA_analytics#371).
 *
 * All replay state is one play index: everything shown (chart, score, stat lines) is computed
 * from plays[0..index]. Bursts are the steps the replay takes every REPLAY_TICK_MS; the sport
 * adapter supplies its own rule for which burst a play falls in (SportFlowAdapter.burstOf),
 * and burstEnds turns that into play indices. The chart's x axis is the adapter's game time
 * (SportFlowAdapter.gameSec).
 */

/** One burst of game time is shown every 10 seconds at 1x. */
export const REPLAY_TICK_MS = 10_000;
export const REPLAY_SPEEDS = [1, 2];

/**
 * Last play index of each burst, from each play's burst number (feed order). A burst's end is
 * the play before the first play that falls in a later burst. Empty bursts repeat the previous
 * end (-1 before the first play).
 */
export function burstEnds(burstOfPlay, totalBursts) {
  const ends = [];
  let i = 0;
  for (let b = 0; b < totalBursts; b++) {
    while (i < burstOfPlay.length && burstOfPlay[i] <= b) i++;
    ends.push(i - 1);
  }
  if (ends.length > 0) ends[ends.length - 1] = burstOfPlay.length - 1;
  return ends;
}

/** Index after one step forward: the end of the next burst that moves past `index`. */
export function stepForward(index, ends) {
  for (const e of ends) if (e > index) return e;
  return ends.length ? ends[ends.length - 1] : index;
}

/** Index after one step back: the end of the latest burst before `index` (0 at the start). */
export function stepBack(index, ends) {
  let out = 0;
  for (const e of ends) if (e < index && e >= 0) out = e;
  return out;
}

/** The burst (0-based) the replay is in at `index`. */
export function burstAt(index, ends) {
  const b = ends.findIndex((e) => e >= index);
  return b < 0 ? Math.max(0, ends.length - 1) : b;
}

export const clampIndex = (index, n) => Math.max(0, Math.min(n - 1, Math.round(index)));

/** Score after play `index`. */
export function scoreAt(plays, index) {
  const p = plays[clampIndex(index, plays.length)];
  return p ? { home: p.homeScore, away: p.awayScore } : { home: 0, away: 0 };
}

/** Chart points, one per play, using the sport's game-time function for x. */
export function flowPoints(plays, gameSec) {
  return plays.map((p, i) => ({ index: i, x: gameSec(p), margin: p.homeScore - p.awayScore, wp: p.homeWp }));
}

/** The chart plots stored win probability when every play has one, else the score margin. */
export const hasStoredWp = (points) => points.length > 0 && points.every((p) => p.wp != null);

/** Index of the last play at or before game time `x` (0 when x is before every play). */
export function indexAtX(points, x) {
  let out = 0;
  for (const p of points) {
    if (p.x <= x) out = p.index;
    else break;
  }
  return out;
}
