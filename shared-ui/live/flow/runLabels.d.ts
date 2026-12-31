// Types for runLabels.js (front-office#482). Keep in step with the JS file.
import type { FlowPlay } from './archive.js';
import type { FlowPoint } from './replay.js';

export declare const DEFAULT_MIN_RUN_POINTS: number;
export declare const BIG_SWING_PP: number;
export declare const COMEBACK_MIN_SEC_LEFT: number;
export declare const COMEBACK_LOOKBACK_SEC: number;

export type RunTeam = 'home' | 'away';

export interface UnansweredRun {
  team: RunTeam;
  points: number;
  startIdx: number;
  endIdx: number;
  startX: number;
  endX: number;
  startPeriod: number;
  endPeriod: number;
  startClockSec: number;
  endClockSec: number;
  /** Team win probability (0..100) right before the run, or null if unavailable / pinned. */
  startTeamWp: number | null;
  /** Team win probability (0..100) at the last unpinned play of the run, or null if unavailable / pinned. */
  endTeamWp: number | null;
  /** Change in team win probability in percentage points, or null if unavailable / pinned. */
  deltaWp: number | null;
  /** True when |deltaWp| >= BIG_SWING_PP. */
  isBigSwing: boolean;
  /** True when the opponent has not broken this run up to the causal cutoff index. */
  active: boolean;
}

export interface DetectRunsOptions {
  /** Minimum unanswered points to include a run (default 10). */
  minPoints?: number;
  /** Causal cutoff play index (inclusive). Plays after this index are never inspected. */
  upToIndex?: number;
  /** Chart points corresponding 1:1 with `plays`, used for `startX` / `endX`. */
  points?: readonly FlowPoint[];
}

export interface ComebackPaceOptions {
  index: number;
  totalX: number;
  homeAbbr: string;
  awayAbbr: string;
  /** Hide comeback pace when at most this many seconds remain (default 60). */
  minSecLeft?: number;
  /** Causal lookback window in seconds for recent scoring pace (default 300). */
  lookbackSec?: number;
}

export interface ComebackPace {
  tied: boolean;
  trailingTeam: RunTeam | null;
  trailingAbbr: string | null;
  leadingAbbr: string | null;
  deficit: number;
  secLeft: number;
  requiredPerMin: number;
  recentElapsedMin: number | null;
  recentRatePerMin: number | null;
  text: string;
}

export declare function isPinnedWp(wp: number | null | undefined): boolean;
export declare function formatMinSec(sec: number): string;
export declare function formatSignedPp(deltaWp: number): string;
export declare function formatRunWpSummary(run: Pick<UnansweredRun, 'startTeamWp' | 'endTeamWp' | 'deltaWp'>): string | null;
export declare function computeRunWpDelta(
  plays: readonly FlowPlay[],
  team: RunTeam,
  startIdx: number,
  endIdx: number,
): Pick<UnansweredRun, 'startTeamWp' | 'endTeamWp' | 'deltaWp'>;
export declare function detectUnansweredRuns(plays: readonly FlowPlay[], options?: DetectRunsOptions): UnansweredRun[];
export declare function computeComebackPace(
  plays: readonly FlowPlay[],
  points: readonly FlowPoint[],
  options: ComebackPaceOptions,
): ComebackPace | null;
