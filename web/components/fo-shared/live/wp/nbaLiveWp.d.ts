// Types for nbaLiveWp.js (front-office#352). Keep in step with the JS file.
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

export interface LiveParams {
  sigma: number;
  modelVersion: string;
}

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
  /** Net home margin shift (points per 48 min) from late scratches and ruled-out injuries (omitted: none). */
  injuryAdj?: number | null;
}

/** Live probability that the home team wins; null when an input it needs is missing. */
export declare function liveHomeWp(input: WpInput): number | null;

export declare function isEoqHeave(period: number, clockSec: number, playText?: string): boolean;
export declare function isIntentionalFoul(period: number, clockSec: number, lead: number, playText?: string, playType?: string): boolean;

export interface PlayerValueEntry {
  name: string;
  team: string;
  mpg: number;
  impact_pts: number;
}

export interface LivePlayerValues {
  replacement_rapm: number;
  attenuation: number;
  n_players: number;
  source?: string;
  by_athlete_id: Readonly<Record<string, PlayerValueEntry>>;
}

export interface LiveInjuryItem {
  athleteId: string;
  name: string;
  teamId: string;
  status: string;
}

export interface InjuryAdjustment {
  homeDeltaPts: number;
  awayDeltaPts: number;
  /** Net shift to home expected margin (awayDeltaPts - homeDeltaPts). */
  netHomeAdj: number;
  playersOut: { athleteId: string; name: string; side: 'home' | 'away'; impactPts: number }[];
}

export declare function computeInjuryAdjustment(
  injuries: readonly LiveInjuryItem[],
  playerValues: LivePlayerValues | null | undefined,
  homeTeamId: string,
  awayTeamId: string,
): InjuryAdjustment;

export declare function isClutch(state: GamePhase, period: number, clockSec: number, lead: number): boolean;

export type MarginNote = 'Tied' | 'One possession';
export declare function marginNote(state: GamePhase, lead: number): MarginNote | null;
