// Types for playText.js (kailot-harris/NBA_analytics#589). Keep in step with the JS file.
import type { FlowSport } from './archive.js';

export declare const PLAY_TEXT_VERSION: number;
export declare const PLAY_TEXT_SPORTS: readonly FlowSport[];
export declare class PlayTextError extends Error {}

export type PlayTextTier = 'template' | 'outline' | 'generic';
export interface PlayTextResult {
  text: string;
  tier: PlayTextTier;
  /** Which template wrote the sentence (for coverage counts). */
  key: string;
}
/**
 * The game a play belongs to. Pass the whole archive: NFL extra points are credited only when the
 * PAT scorer holds the `kicker` role on some row of the same game, so without `plays` no extra
 * point is ever mentioned.
 */
export interface PlayTextGame {
  home?: { name?: string; abbr?: string };
  away?: { name?: string; abbr?: string };
  /** Periods played. Not read by the wording: overtime comes from the league's regulation count. */
  periods?: number;
  /** Every play row of the game (the archive's `plays`). */
  plays?: object[];
}

/** One sentence for one play row; the row's `text` is ignored. Throws PlayTextError on a value outside the approved tables. */
export declare function describePlay(sport: FlowSport, play: object, game?: PlayTextGame): string;
export declare function describePlayResult(sport: FlowSport, play: object, game?: PlayTextGame): PlayTextResult;
/** Every fixed phrase a sport's table can write (for the banned-word test). */
export declare function templatePhrases(sport: FlowSport): string[];

export declare function article(word: string): string;
export declare function plural(n: number, one: string, many?: string): string;
export declare function ordinal(n: number): string;
export declare function ordinalWord(n: number): string;
export declare function numberWord(n: number): string;
export declare function joinList(items: Array<string | null | undefined>): string;
export declare function sentence(s: string): string;
export declare function sentences(...parts: Array<string | null | undefined | false>): string;
export declare function teamName(game: PlayTextGame | null | undefined, side: unknown): string | null;
export declare function teamAbbr(game: PlayTextGame | null | undefined, side: unknown): string | null;
export declare function oneOf<T>(value: unknown, allowed: readonly T[], where: string): T | null;
export declare function intIn(value: unknown, lo: number, hi: number, where: string): number | null;
export declare function flag(value: unknown, where: string): boolean;

export declare const OWN_WORDS: Readonly<{ maxOverlap: number; shortWords: number; termsOfArt: readonly string[] }>;
export interface OwnWordsResult {
  pass: boolean;
  rule: 'equal' | 'overlap' | null;
  /** Share of the site sentence's distinct word three-grams found in the provider's (0..1). */
  overlap: number;
  /** Words in the normalised site sentence. */
  words: number;
}
export declare function normaliseWords(sentenceText: string | null | undefined, strip?: string[]): string[];
export declare function ownWordsCheck(site: string, provider: string | null | undefined, strip?: string[]): OwnWordsResult;
export declare function rowNames(sport: FlowSport, play: object, game?: PlayTextGame): string[];
