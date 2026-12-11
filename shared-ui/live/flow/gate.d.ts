// Types for gate.js (front-office#429). Keep in step with the JS file.
import type { FlowPlay } from './archive.js';

export interface FlowMedians {
  regulationSec: number | null;
  regulationN: number;
  perOtSec: number | null;
  perOtN: number;
}
export interface FlowGameState {
  start: string;
  expectedEnd: string | null;
  nextCheck: string;
  step: number;
  status: 'pending' | 'archived';
}
export type DueReason = 'bootstrap' | 'not_started' | 'before_expected_end' | 'backoff_wait' | 'due' | 'archived';

export declare const BACKOFF_MINUTES: readonly number[];
export declare const EMPTY_MEDIANS: FlowMedians;
export declare function backoffMs(step: number): number;
export declare function expectedEnd(startIso: string, otPeriods: number, m: FlowMedians): string | null;
export declare function initialGameState(startIso: string, otPeriods: number, m: FlowMedians): FlowGameState;
export declare function refreshExpectedEnd(g: FlowGameState, otPeriods: number, m: FlowMedians): FlowGameState;
export declare function gateGame(g: FlowGameState, nowMs: number): { due: boolean; reason: DueReason };
export declare function afterNotFinal(g: FlowGameState, nowMs: number): FlowGameState;
export declare function afterArchived(g: FlowGameState): FlowGameState;
export declare function median(xs: readonly number[]): number | null;
export declare function gameSpans(a: { plays: readonly Pick<FlowPlay, 'period' | 'wallclock'>[] }, regulationPeriods: number): { regulationSec: number | null; otSec: number[] };
export declare function computeMedians(archives: readonly { plays: readonly Pick<FlowPlay, 'period' | 'wallclock'>[] }[], regulationPeriods: number): FlowMedians;
