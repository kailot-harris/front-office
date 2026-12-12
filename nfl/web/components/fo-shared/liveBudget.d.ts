// Types for liveBudget.js (front-office#350). Keep in step with the JS file.

export declare const LIVE_CREDIT: string;
/** Fallback line when the live feed fails (front-office#268). */
export declare const LIVE_UNAVAILABLE: string;

export declare const BUDGET: Readonly<{
  cardMs: number;
  liveMs: number;
  summaryMs: number;
  clutchMs: number;
  floorMs: number;
  backoffMs: readonly number[];
  maxFailures: number;
  configRefreshMs: number;
}>;

export type LiveSport = 'nba' | 'wnba' | 'nfl' | 'mlb';
export type LiveView = 'card' | 'live' | 'summary';
export type LiveState = 'pre' | 'in' | 'post';

export interface ClutchInput {
  state: LiveState;
  period: number;
  clockSec?: number;
  inBreak?: boolean;
  homeScore: number;
  awayScore: number;
  /** MLB only: the tying run is on base or at bat. */
  tyingRunOnBaseOrAtBat?: boolean;
}

export interface BudgetGame extends Partial<ClutchInput> {
  state: LiveState;
  startTime: string;
}

export interface LiveConfig {
  enabled: boolean;
  cardMs: number;
  liveMs: number;
  clutchMs: number;
}

export declare function isClutch(sport: LiveSport | string, g: ClutchInput | null | undefined): boolean;
export declare function parseRetryAfter(value: string | null | undefined, nowMs?: number): number;
export declare function nextPollMs(args: {
  view: LiveView;
  sport: LiveSport | string;
  games: readonly BudgetGame[];
  nowMs?: number;
  failures?: number;
  retryAfterMs?: number;
  config?: LiveConfig | null;
  missing?: number;
}): number | null;
export declare function parseLiveConfig(raw: unknown): LiveConfig;
export declare function loadLiveConfig(
  url: string,
  fetchImpl?: (url: string, init?: RequestInit) => Promise<Response>,
): Promise<LiveConfig>;

export declare class LiveFetchError extends Error {
  constructor(message: string, retryAfterMs?: number);
  retryAfterMs: number;
}

export interface BudgetFetcher {
  getJson(url: string, minAgeMs?: number): Promise<unknown>;
  failuresFor(url: string): { count: number; retryAfterMs: number };
  clear(): void;
  close(): void;
}
export declare function createBudgetFetcher(opts?: {
  fetchImpl?: (url: string, init?: RequestInit) => Promise<Response>;
  now?: () => number;
  /** Pass null to disable cross-tab sharing (tests). */
  channel?: BroadcastChannel | null;
}): BudgetFetcher;

export declare function gradePick(
  predictedWinnerAbbr: string | null | undefined,
  game: { state: LiveState; homeScore: number; awayScore: number; homeAbbr: string; awayAbbr: string } | null | undefined,
): 'correct' | 'incorrect' | null;
