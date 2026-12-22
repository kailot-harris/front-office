// Types for playText.basketball.js (kailot-harris/NBA_analytics#589). Keep in step with the JS file.
// The table is called through describePlay in playText.js; these exports are for tests and review.
import type { PlayTextResult } from './playText.js';

export declare function phrases(): string[];
export declare function describe(sport: string, row: object, game: object, grammar: object): PlayTextResult;
export declare const SHOT_KINDS: ReadonlyArray<readonly [RegExp, string]>;
export declare const TURNOVERS: ReadonlyArray<readonly [RegExp, string, boolean]>;
export declare const FOULS: ReadonlyArray<readonly [RegExp, string]>;
export declare const VIOLATIONS: ReadonlyArray<readonly [RegExp, string]>;
export declare const REVIEW_SIDES: readonly string[];
