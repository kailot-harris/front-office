// Types for wnbaLiveWp.js (front-office#401). Keep in step with the JS file.
import type { GamePhase } from './common.js';

export {
  TIPOFF_GATE,
  normCdf,
  normInv,
  pregameMargin,
  modelVsReality,
  upsetStatus,
  type GamePhase,
  type PregameInput,
  type PregameMargin,
  type ScriptStatus,
  type ModelVsReality,
  type UpsetStatus,
} from './common.js';

export declare const REGULATION_PERIOD_SEC: number;
export declare const OT_PERIOD_SEC: number;
export declare const REGULATION_PERIODS: number;
export declare const REGULATION_SEC: number;

export declare function secondsRemaining(period: number, clockSec: number): number;
export declare function remainingFraction(period: number, clockSec: number): number;
export declare function elapsedFraction(period: number, clockSec: number): number;

export interface WpInput {
  state: GamePhase;
  /** Home minus away. */
  lead: number | null;
  period: number | null;
  clockSec: number | null;
  margin: number | null;
  sigma: number | null;
  /** Possession term in home points (omitted: score only; null or NaN: missing, so no figure). */
  possessionPoints?: number | null;
}

/** Live probability that the home team wins; null when an input it needs is missing. */
export declare function liveHomeWp(input: WpInput): number | null;

export declare function isClutch(state: GamePhase, period: number, clockSec: number, lead: number): boolean;

export type MarginNote = 'Tied' | 'One possession';
export declare function marginNote(state: GamePhase, lead: number): MarginNote | null;
