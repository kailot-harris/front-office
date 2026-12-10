// Types for wpHistory.js (front-office#353). Keep in step with the JS file.

export declare const WINDOW_MS: number;
export declare const MIN_POINTS: number;
export declare const COLLECTING_TEXT: string;
export declare const KEY_PREFIX: string;

/** One poll: the time (ms since epoch) and the win probability the card showed, in [0, 1]. */
export interface WpPoint {
  t: number;
  wp: number;
}

/** The parts of Storage this module uses (sessionStorage in the browser, a fake in tests). */
export interface WpHistoryStorage {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
  removeItem(key: string): void;
}

export interface WpHistoryOptions {
  /** Defaults to sessionStorage; null means none is available. */
  storage?: WpHistoryStorage | null;
  /** Defaults to Date.now. */
  now?: () => number;
}

export declare function historyKey(sport: string, gameId: string): string;
export declare function parseHistory(raw: string | null | undefined): WpPoint[];
export declare function readHistory(sport: string, gameId: string, opts?: WpHistoryOptions): WpPoint[];
export declare function appendPoint(sport: string, gameId: string, point: WpPoint | null | undefined, opts?: WpHistoryOptions): WpPoint[];
export declare function dropGame(sport: string, gameId: string, opts?: WpHistoryOptions): void;
/** "Win probability moved from 54% to 71% over the last 10 min", or null under MIN_POINTS points. */
export declare function describe(points: readonly WpPoint[] | null | undefined, label?: string): string | null;
