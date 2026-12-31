// Types for stopStreaks.js. Keep in step with the JS file.
import type { FlowPlay } from './archive.js';
import type { RunTeam, UnansweredRun } from './runLabels.js';

export declare const DEFAULT_MIN_STOPS: number;
export declare const CLOCK_ENDED_MAX_SEC: number;

/** How a possession without points ended. */
export type StopKind = 'missedShot' | 'turnover' | 'missedFreeThrow';

export interface Possession {
  offense: RunTeam;
  /** First play after the previous possession ended. */
  startIdx: number;
  /** The play that ended the possession. */
  endIdx: number;
  /** Points the offense scored, a made extra shot included. */
  points: number;
  /** Null when the offense scored. */
  kind: StopKind | null;
  /** Ended on a steal, a block, an offensive foul, or a shot-clock, 8-second or 5-second violation. */
  forced: boolean;
  /** Missed shot with CLOCK_ENDED_MAX_SEC or less left in the period: neither a stop nor a break. */
  endedByClock: boolean;
}

export interface StopStreak {
  /** The defending team. */
  team: RunTeam;
  stops: number;
  /** First play of the first stopped possession. */
  startIdx: number;
  /** The play that ended the last stopped possession. */
  endIdx: number;
  /** Stops by kind; they add up to `stops`. */
  kinds: Record<StopKind, number>;
  forced: number;
  /** Points the defending team scored from startIdx to endIdx. */
  points: number;
  /** As on UnansweredRun: the defending team's win probability (0..100), null if unavailable. */
  startTeamWp: number | null;
  endTeamWp: number | null;
  deltaWp: number | null;
  /** True when the other side has not scored since, up to the cutoff index. */
  active: boolean;
}

export interface DetectStopsOptions {
  /** Fewest stops to list a streak (default 5). */
  minStops?: number;
  /** Cutoff play index (inclusive). Plays after it are never read. */
  upToIndex?: number;
}

export declare function splitPossessions(plays: readonly FlowPlay[]): Possession[];
export declare function detectStopStreaks(plays: readonly FlowPlay[], options?: DetectStopsOptions): StopStreak[];
export declare function formatStopBreakdown(streak: Pick<StopStreak, 'kinds' | 'forced'>): string;

/** One entry of the replay's list: a run with the streak it overlaps, or a streak on its own. */
export type RunOrStopEntry =
  | { kind: 'run'; startIdx: number; run: UnansweredRun; stops: StopStreak | null }
  | { kind: 'stops'; startIdx: number; streak: StopStreak };
export declare function runAndStopEntries(runs: readonly UnansweredRun[], streaks: readonly StopStreak[]): RunOrStopEntry[];
