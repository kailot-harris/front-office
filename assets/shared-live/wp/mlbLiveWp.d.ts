// Types for mlbLiveWp.js (front-office#433). Keep in step with the JS file.
import type { GamePhase } from './common.js';

export { TIPOFF_GATE, normCdf, normInv, upsetStatus, type GamePhase, type UpsetStatus } from './common.js';

export declare const REGULATION_INNINGS: number;
export type Half = 'top' | 'bottom';
export type Variant = 'regular_season' | 'postseason';
export declare const HALVES: readonly Half[];
export declare const VARIANTS: readonly Variant[];
/** Base-state bitmask: 1 = runner on first, 2 = second, 4 = third. */
export declare function basesMask(first: boolean, second: boolean, third: boolean): number;

/** The checked export (MLB-Analytics web/public/data/live/live_wp_model.json). */
export interface MlbLiveWpModel {
  modelVersion: string;
  leadMin: number;
  leadMax: number;
  regulationOuts: number;
  extrasStartBases: Readonly<Record<Variant, number>>;
  /** tables[variant][inning - 1 (9 = any extra inning)][half][outs][bases][lead - leadMin] */
  tables: Readonly<Record<Variant, readonly (readonly (readonly (readonly (readonly number[])[])[])[])[]>>;
}

export declare function parseMlbLiveWpModel(raw: unknown): { ok: true; model: MlbLiveWpModel } | { ok: false; error: string };

export interface MlbGameState {
  inning: number;
  half: Half;
  /** 0-2, or 3 when the half has just ended. */
  outs: number;
  /** basesMask(...) */
  bases: number;
  /** Home runs minus away runs. */
  lead: number;
}

export declare function nextState(state: MlbGameState, model: MlbLiveWpModel, variant?: Variant): MlbGameState | { settled: number } | null;
export declare function remainingFraction(inning: number, half: Half, outs: number, model: MlbLiveWpModel): number;
export declare function tableWp(model: MlbLiveWpModel, state: MlbGameState, variant?: Variant): number | null;
export declare function firstPitchWp(model: MlbLiveWpModel, variant?: Variant): number;

export interface MlbWpInput {
  state: GamePhase;
  model: MlbLiveWpModel | null | undefined;
  /** The logged pre-game home win probability, in (0, 1). */
  pregameHomeProb: number | null;
  inning?: number | null;
  half?: Half | null;
  outs?: number | null;
  bases?: number | null;
  lead: number | null;
  /** True in the postseason (extra innings start with the bases empty). */
  postseason?: boolean;
}

/** Live probability that the home team wins; null when an input it needs is missing. */
export declare function liveHomeWp(input: MlbWpInput): number | null;
