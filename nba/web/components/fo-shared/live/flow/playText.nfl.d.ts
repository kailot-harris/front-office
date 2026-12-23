// Types for playText.nfl.js (kailot-harris/NBA_analytics#589). Keep in step with the JS file.
// The table is called through describePlay in playText.js; these exports are for tests and review.
import type { PlayTextResult } from './playText.js';

export declare function phrases(): string[];
export declare function describe(sport: string, row: object, game: object, grammar: object): PlayTextResult;
export declare const FOULS: Readonly<Record<string, string>>;
export declare const ENFORCEMENTS: readonly string[];
export declare const PASS_DEPTHS: Readonly<Record<string, string>>;
export declare const PASS_SIDES: Readonly<Record<string, string>>;
export declare const RUN_GAPS: Readonly<Record<string, string>>;
export declare const KICK_RESULTS: readonly string[];
