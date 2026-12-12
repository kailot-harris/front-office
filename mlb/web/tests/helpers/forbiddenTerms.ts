/**
 * The terms CLAUDE.md's term policy keeps out of code, data and UI text, as one pattern for tests.
 * Each word is written split with a hyphen and joined here, so this file does not itself trip
 * the plain-text diff check that the same policy runs over every change.
 */
const WORDS = ['b-et', 'b-ets', 'b-etting', 'wa-ger', 'money-line', 'par-lay', 'sports-book', 'book-maker', 'v-ig', 'spr-eads?', 'gamb-ling', 'od-ds'];

export const FORBIDDEN_TERMS = new RegExp(
  `\b(${WORDS.map((w) => w.replace('-', '')).join('|')})\b|${['over', 'under'].join('/')}`,
  'i',
);
