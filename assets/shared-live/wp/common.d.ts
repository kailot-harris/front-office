// Types for common.js (front-office#352). Keep in step with the JS file.

export type GamePhase = 'pre' | 'in' | 'post';

export declare const TIPOFF_GATE: number;
export declare function isFiniteNumber(v: unknown): v is number;
export declare function isSigma(sigma: unknown): sigma is number;

/** Standard normal CDF; null when z is not a number. */
export declare function normCdf(z: number): number;
export declare function normCdf(z: number | null | undefined): number | null;
/** Inverse standard normal CDF; throws RangeError outside (0, 1). */
export declare function normInv(p: number): number;

export interface PregameInput {
  predicted_margin: number | null;
  predicted_home_win_prob: number | null;
}

export interface PregameMargin {
  margin: number;
  source: 'logged_margin' | 'implied_by_logged_prob';
}

/** The pre-game margin the live model starts from, or null when there is no usable projection. */
export declare function pregameMargin(game: PregameInput | null | undefined, sigma: number | null | undefined): PregameMargin | null;

export declare function settled(lead: number): 0 | 0.5 | 1;

export type ScriptStatus = 'on_script' | 'home_ahead' | 'away_ahead';

export interface ModelVsReality {
  status: ScriptStatus;
  expectedLead: number;
  actualLead: number;
  threshold: number;
}

export declare function modelVsReality(
  lead: number | null | undefined,
  margin: number | null | undefined,
  sigma: number | null | undefined,
  elapsed: number,
): ModelVsReality | null;

export interface UpsetStatus {
  underdog: 'home' | 'away' | null;
  /** Pre-game win probability of the underdog. */
  underdogPregameProb: number | null;
  /** Live: the underdog's live WP is above 50% (false when there is no live WP). */
  inProgress: boolean;
  /** Finished: the underdog won. */
  final: boolean;
  /** 0.5 - the underdog's pre-game probability. */
  magnitude: number | null;
}

export declare function upsetStatus(pregameHomeProb: number | null, state: GamePhase, homeWp: number | null, lead: number): UpsetStatus;
