// Types for replay.js (front-office#429). Keep in step with the JS file.
import type { FlowPlay } from './archive.js';

export declare const REPLAY_TICK_MS: number;
export declare const REPLAY_SPEEDS: readonly [1, 2];
export type ReplaySpeed = 1 | 2;

export interface FlowPoint {
  index: number;
  /** Game time position, from the sport adapter's gameSec. */
  x: number;
  /** Home score minus away score after the play. */
  margin: number;
  /** Stored home win probability after the play, never recomputed here. */
  wp: number | null;
}

export declare function burstEnds(burstOfPlay: readonly number[], totalBursts: number): number[];
export declare function stepForward(index: number, ends: readonly number[]): number;
export declare function stepBack(index: number, ends: readonly number[]): number;
export declare function burstAt(index: number, ends: readonly number[]): number;
export declare function clampIndex(index: number, n: number): number;
export declare function scoreAt(plays: readonly FlowPlay[], index: number): { home: number; away: number };
export declare function flowPoints(plays: readonly FlowPlay[], gameSec: (p: FlowPlay) => number): FlowPoint[];
export declare function hasStoredWp(points: readonly FlowPoint[]): boolean;
export declare function indexAtX(points: readonly FlowPoint[], x: number): number;
