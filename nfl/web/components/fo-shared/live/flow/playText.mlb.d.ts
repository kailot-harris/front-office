// Types for playText.mlb.js (kailot-harris/NBA_analytics#589). Keep in step with the JS file.
// The table is called through describePlay in playText.js; these exports are for tests and review.
import type { PlayTextResult } from './playText.js';

export declare function phrases(): string[];
export declare function describe(sport: string, row: object, game: object, grammar: object): PlayTextResult;
export declare const BATTED_BALLS: Readonly<Record<string, string>>;
export declare const POSITIONS: Readonly<Record<string, string>>;
export declare const STRIKEOUT_KINDS: Readonly<Record<string, string>>;
export declare const BATTER: Readonly<Record<string, string>>;
