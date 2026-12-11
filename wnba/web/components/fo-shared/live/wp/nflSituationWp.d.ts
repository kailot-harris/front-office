// Types for nflSituationWp.js (front-office#352). Keep in step with the JS file.
import type { GamePhase } from './common.js';

export declare const BASE_FEATURES: readonly [
  'lead',
  'sec_left',
  'frac_left',
  'is_ot',
  'lead_scaled',
  'pregame_margin',
  'pregame_x_frac',
  'poss_home',
  'down',
  'ydstogo',
  'yardline_100',
  'ep_off',
  'ep_home',
];
export declare const TIMEOUT_FEATURES: readonly ['home_timeouts', 'away_timeouts', 'timeouts_diff'];

export declare function featureFactors(name: string): string[] | null;

export interface LogisticSpec {
  family: 'logistic';
  intercept: number;
  coef: Record<string, number>;
}
export type GamTerm =
  | { type: 'linear'; feature: string; coef: number }
  | { type: 'smooth1d'; feature: string; x: number[]; y: number[] }
  | { type: 'smooth2d'; features: [string, string]; x: number[]; y: number[]; z: number[][] };
export interface GamSpec {
  family: 'gam';
  intercept: number;
  terms: GamTerm[];
}
export interface XgbNode {
  nodeid: number;
  leaf?: number;
  split?: string;
  split_condition?: number;
  yes?: number;
  no?: number;
  missing?: number;
  children?: XgbNode[];
}
export interface XgbSpec {
  family: 'xgboost';
  base_margin: number;
  features: string[];
  trees: XgbNode[];
}
export interface NnetSpec {
  family: 'nnet';
  features: string[];
  center: number[];
  scale: number[];
  W1: number[][];
  b1: number[];
  W2: number[];
  b2: number;
}
export type ModelSpec = LogisticSpec | GamSpec | XgbSpec | NnetSpec;

export declare function specFeatures(spec: ModelSpec): string[];

export interface EpTable {
  ydstogo_breaks: number[];
  yardline_breaks: number[];
  values: number[][][];
}

export interface ParitySampleState {
  lead: number;
  period: number;
  clockSec: number;
  pregameMargin: number;
  poss: 'home' | 'away';
  down: number;
  ydsToGo: number;
  yardline100: number;
  homeTimeouts: 0 | 1 | 2 | 3 | null;
  awayTimeouts: 0 | 1 | 2 | 3 | null;
}

export interface LiveWpModel {
  schema_version: 1;
  generated_at: string;
  code_commit: string;
  status: 'shipped' | 'not_shipped';
  selected_family: 'logistic' | 'gam' | 'xgboost' | 'nnet';
  feature_constants: { frac_eps: number };
  ep_table: EpTable;
  variants: { full: ModelSpec; no_timeouts: ModelSpec };
  gate: { passed: boolean; [key: string]: unknown };
  cv?: unknown[];
  parity_sample?: { state: ParitySampleState; p_full: number | null; p_no_timeouts: number }[];
}

/** The validated model, or the first problem when the payload fails the contract. */
export declare function parseLiveWpModel(raw: unknown): { ok: true; model: LiveWpModel } | { ok: false; error: string };

/** Live state, home perspective (contract section 1). Situation fields are null when the feed has none. */
export interface LiveWpState {
  lead: number | null;
  period: number | null;
  clockSec: number | null;
  pregameMargin: number | null;
  poss: 'home' | 'away' | null;
  down: number | null;
  ydsToGo: number | null;
  yardline100: number | null;
  homeTimeouts: number | null;
  awayTimeouts: number | null;
}
export type CompleteState = LiveWpState & {
  lead: number;
  period: number;
  clockSec: number;
  pregameMargin: number;
  poss: 'home' | 'away';
  down: number;
  ydsToGo: number;
  yardline100: number;
};

export declare function isComplete(s: LiveWpState): s is LiveWpState & { poss: 'home' | 'away'; down: number; ydsToGo: number; yardline100: number };

export type Variant = 'full' | 'no_timeouts';
export declare function chooseVariant(s: Pick<LiveWpState, 'homeTimeouts' | 'awayTimeouts'>): Variant;

export declare function interp1(xs: readonly number[], ys: readonly number[], v: number): number;
export declare function interp2(xs: readonly number[], ys: readonly number[], zz: readonly (readonly number[])[], u: number, v: number): number;
export declare function epOff(t: EpTable, down: number, ydsToGo: number, yardline100: number): number;
export declare function buildFeatures(s: CompleteState, model: Pick<LiveWpModel, 'feature_constants' | 'ep_table'>, variant: Variant): Record<string, number>;
export declare function featureValue(features: Record<string, number>, name: string): number | null;

/** Logistic link; null when z is not a number. */
export declare function logistic(z: number): number;
export declare function logistic(z: number | null | undefined): number | null;

export declare function xgbTreeLeaf(node: XgbNode, f: Record<string, number>): number;
export declare function specLogit(spec: ModelSpec, features: Record<string, number>): number;

/** Model probability for one variant (no shipping check); null when a state input is missing. */
export declare function variantHomeWp(s: LiveWpState, model: LiveWpModel, variant: Variant): number | null;

export interface FallbackArgs {
  /** Game phase from the feed; 'pre' and 'post' always use the score-and-clock formula. */
  phase: GamePhase;
  sigma: number | null;
}
export type WpSource = 'situation_full' | 'situation_no_timeouts' | 'score_clock';

export declare function situationHomeWpDetail(
  s: LiveWpState,
  model: LiveWpModel | null,
  fb: FallbackArgs,
): { wp: number; source: WpSource } | { wp: null; source: null };

export declare function situationHomeWp(s: LiveWpState, model: LiveWpModel | null, fb: FallbackArgs): number | null;
