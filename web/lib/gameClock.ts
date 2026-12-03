/**
 * One shared game clock for the rotation map and the game flow chart
 * (NBA_analytics#294, game panel Part 2): seconds from tip-off, overtime
 * included. Regulation periods are 720 s, overtime periods 300 s, so every
 * game minute starts on a whole minute and map column m covers
 * [(m - 1) * 60, m * 60). The map's margin is the margin at the END of a
 * minute, so a map column is marked at m * 60 seconds.
 */
import type { GameFlowPayload } from '@/lib/gameDetailTypes';

export const REGULATION_PERIOD_SEC = 720;
export const OT_PERIOD_SEC = 300;
export const REGULATION_PERIODS = 4;

/** Seconds from tip-off at which period p (1-based) starts. */
export function periodStartSec(p: number): number {
  if (p <= REGULATION_PERIODS + 1) return (p - 1) * REGULATION_PERIOD_SEC;
  return REGULATION_PERIODS * REGULATION_PERIOD_SEC + (p - REGULATION_PERIODS - 1) * OT_PERIOD_SEC;
}

/** Total game length in seconds for a game with `periods` periods. */
export function gameLengthSec(periods: number): number {
  return periodStartSec(Math.max(REGULATION_PERIODS, periods) + 1);
}

/** Moment marked for map column m (1-based): the end of that minute. */
export function minuteToSec(m: number): number {
  return m * 60;
}

/** Map column (1-based) containing the moment `sec`, clamped to [1, minutes]. */
export function secToMinute(sec: number, minutes: number): number {
  return Math.min(Math.max(1, Math.ceil(sec / 60)), Math.max(1, minutes));
}

/** Period (1-based) containing `sec`; a period boundary belongs to the period that just ended. */
export function periodAt(sec: number): number {
  let p = 1;
  while (sec > periodStartSec(p + 1)) p += 1;
  return p;
}

export function periodName(p: number): string {
  return p <= REGULATION_PERIODS ? `Q${p}` : `OT${p - REGULATION_PERIODS}`;
}

/** "Q2 7:30 left" style label for a moment. */
export function clockLabel(sec: number): string {
  const p = periodAt(sec);
  const len = p <= REGULATION_PERIODS ? REGULATION_PERIOD_SEC : OT_PERIOD_SEC;
  const left = Math.max(0, periodStartSec(p) + len - sec);
  const mm = Math.floor(left / 60);
  const ss = String(Math.round(left % 60)).padStart(2, '0');
  return left === 0 ? `end of ${periodName(p)}` : `${periodName(p)} ${mm}:${ss} left`;
}

export type FlowPoint = GameFlowPayload['timeline'][number];

/** The last timeline point at or before `sec` (the score at that moment), or null before the first point. */
export function scoreAt(timeline: readonly FlowPoint[], sec: number): FlowPoint | null {
  let found: FlowPoint | null = null;
  for (const pt of timeline) {
    if (pt.elapsed_sec <= sec) found = pt;
    else break;
  }
  return found;
}

/** Home-minus-away margin turned to the page team's view (positive = page team leads). */
export function teamMargin(homeMinusAway: number, isHome: boolean): number {
  return isHome ? homeMinusAway : -homeMinusAway;
}
