/**
 * Drive heat for the NFL live companion's Drives tab: how much win probability
 * each drive moved toward the team that had the ball.
 *
 * The per-play home win probability series is an INPUT (`homeWps[i]` = home WP
 * after the i-th play, plays sorted by `seq`), so the same code works for the
 * score-and-clock curve and for a situation-aware series.
 *
 *   swing = (home WP after the drive's last play - home WP before its first play)
 *           signed for the offense (offense gained = positive)
 *
 * "Before the first play" is the home WP after the previous play in game order;
 * for the game's first play it is the kickoff home WP the caller passes in.
 * A drive whose plays are not in the play list (or whose offense is unknown)
 * gets a null swing: no value is made up for it. The colour scale is the
 * largest |swing| among the game's drives, read from the data.
 */
import type { LiveDrive, LivePlay } from '@/lib/live/espnAdapter';
import { gameSecondsAt } from '@/lib/live/liveClock';

export interface DriveHeatPoint {
  period: number;
  clockSec: number;
  /** Seconds since kickoff. */
  gameSec: number;
}

export interface DriveHeat {
  driveId: string;
  teamId: string | null;
  /** Which side had the ball; null when the drive's team is unknown. */
  side: 'home' | 'away' | null;
  /** Win probability change for the offense (+0.12 = gained 12 points of WP); null when it cannot be computed. */
  swing: number | null;
  /** Home WP before the first play and after the last play; null when not found. */
  homeWpBefore: number | null;
  homeWpAfter: number | null;
  /** Game time of the drive's first and last plays; null when its plays are not in the list. */
  start: DriveHeatPoint | null;
  end: DriveHeatPoint | null;
  inProgress: boolean;
}

export interface DriveHeatResult {
  /** One entry per drive, in the order given. */
  drives: DriveHeat[];
  /** The game's largest |swing| (0 when no drive has one). */
  maxAbsSwing: number;
}

const point = (p: LivePlay): DriveHeatPoint => ({ period: p.period, clockSec: p.clockSec, gameSec: gameSecondsAt(p.period, p.clockSec) });
const finite = (x: number | null | undefined): x is number => typeof x === 'number' && Number.isFinite(x);

export function driveHeat(
  drives: readonly LiveDrive[],
  plays: readonly LivePlay[],
  homeWps: readonly (number | null)[],
  homeId: string,
  kickoffHomeWp: number | null,
): DriveHeatResult {
  const sorted = [...plays].sort((a, b) => a.order - b.order);
  // First and last index (in game order) of each drive's plays.
  const span = new Map<string, { first: number; last: number }>();
  sorted.forEach((p, i) => {
    if (p.driveId == null) return;
    const s = span.get(p.driveId);
    if (s) s.last = i;
    else span.set(p.driveId, { first: i, last: i });
  });

  let maxAbsSwing = 0;
  const out = drives.map((d): DriveHeat => {
    const side = d.teamId == null ? null : d.teamId === homeId ? 'home' : 'away';
    const s = span.get(d.id);
    const base: DriveHeat = {
      driveId: d.id,
      teamId: d.teamId,
      side,
      swing: null,
      homeWpBefore: null,
      homeWpAfter: null,
      start: s ? point(sorted[s.first]) : null,
      end: s ? point(sorted[s.last]) : null,
      inProgress: d.inProgress,
    };
    if (!s) return base;
    const before = s.first === 0 ? kickoffHomeWp : homeWps[s.first - 1];
    const after = homeWps[s.last];
    if (!finite(before) || !finite(after)) return base;
    base.homeWpBefore = before;
    base.homeWpAfter = after;
    if (side == null) return base;
    const homeDelta = after - before;
    base.swing = side === 'home' ? homeDelta : -homeDelta;
    maxAbsSwing = Math.max(maxAbsSwing, Math.abs(base.swing));
    return base;
  });
  return { drives: out, maxAbsSwing };
}
