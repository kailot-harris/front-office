/**
 * Play wording in the site's own words (kailot-harris/NBA_analytics#589, front-office#505).
 *
 * describePlay(sport, play, game) turns one flow-archive play row (archive.js) into one sentence
 * written from the row's structured fields: past tense, the actor's name first, one grammar for
 * every sport with a vocabulary table per sport (playText.basketball.js for NBA and WNBA,
 * playText.nfl.js, playText.mlb.js). The field names and their allowed values are the approved
 * tables in PLAY-TEXT-FIELDS.md in this folder.
 *
 * The structural rule: the wording never sees a provider sentence. describePlay removes the
 * row's `text` before any template runs, and no template reads a property called `text`.
 * tools/test_play_text.mjs proves both, and that the output does not change when `text` is set.
 *
 * Three tiers (design 2.3): `template` (a sentence from the fields), `outline` (a chain such as
 * a fumble, told in order from the roles), `generic` (a short fixed sentence for a play type
 * with no template). A field that holds a value outside its approved list throws
 * PlayTextError: the caller fails that game closed and stores nothing.
 *
 * ownWordsCheck(site, provider, strip) is the closeness test the conversion scripts run against
 * the private store (tools/check_own_words.mjs). See OWN_WORDS below for the rule.
 *
 * The shared producer (producer.js) calls describePlay and ownWordsCheck for a sport whose
 * adapter sets `siteText: true` (NBA_analytics#590); no sport has it on yet.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import * as basketball from './playText.basketball.js';
import * as nfl from './playText.nfl.js';
import * as mlb from './playText.mlb.js';

/**
 * The wording version written to an archive's top-level `textVersion` (PLAY-TEXT-FIELDS.md
 * section 1). Bump it with any change that alters a sentence for the same stored fields.
 */
export const PLAY_TEXT_VERSION = 2; // 2: basketball overtime periods worded as overtimes (front-office#523)

export class PlayTextError extends Error {
  constructor(message) {
    super(message);
    this.name = 'PlayTextError';
  }
}

const TABLES = { nba: basketball, wnba: basketball, nfl, mlb };
export const PLAY_TEXT_SPORTS = Object.freeze(Object.keys(TABLES));

// ------------------------------------------------------------------ grammar helpers

const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const str = (v) => (typeof v === 'string' && v.trim() !== '' ? v.trim() : null);

/** "a" or "an" before a word (by its first letter; the vocabulary has no silent-h words). */
export function article(word) {
  // "an" before vowels and numbers said with a vowel sound: 8, 11, 18, 80-89 (and 8xx).
  return /^(?:[aeiou]|8|1[18](?!\d))/i.test(word) ? `an ${word}` : `a ${word}`;
}
/** "1 yard", "5 yards". */
export function plural(n, one, many = `${one}s`) {
  return `${n} ${Math.abs(n) === 1 ? one : many}`;
}
/** 1st, 2nd, 3rd, 4th, 11th, 21st. */
export function ordinal(n) {
  const t = n % 100;
  if (t >= 11 && t <= 13) return `${n}th`;
  return `${n}${['th', 'st', 'nd', 'rd'][n % 10] || 'th'}`;
}
/** first ... tenth as words (beyond ten: the numeral form). */
export function ordinalWord(n) {
  return ['first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth'][n - 1] || ordinal(n);
}
/** one ... ten as words (beyond ten: the numeral). */
export function numberWord(n) {
  return ['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten'][n - 1] || String(n);
}
/** "A", "A and B", "A, B and C" (empty and repeated names dropped). */
export function joinList(items) {
  const a = [...new Set(items.filter((x) => str(x)))];
  if (a.length < 2) return a.join('');
  return `${a.slice(0, -1).join(', ')} and ${a[a.length - 1]}`;
}
/** Capitalise the first letter and end with exactly one full stop. */
export function sentence(s) {
  const t = s.replace(/\s+/g, ' ').trim().replace(/[.\s]+$/, '');
  return `${t.charAt(0).toUpperCase()}${t.slice(1)}.`;
}
/** Joins sentences, each already ending in a full stop. */
export const sentences = (...parts) => parts.filter(Boolean).join(' ');

/** Team name for a side ('home' | 'away'), or null. */
export function teamName(game, side) {
  const t = isObj(game) && (side === 'home' || side === 'away') ? game[side] : null;
  return isObj(t) ? str(t.name) || str(t.abbr) : null;
}
export function teamAbbr(game, side) {
  const t = isObj(game) && (side === 'home' || side === 'away') ? game[side] : null;
  return isObj(t) ? str(t.abbr) || str(t.name) : null;
}

/** Throws unless `value` is null/absent or one of `allowed`. Returns the value or null. */
export function oneOf(value, allowed, where) {
  if (value === undefined || value === null) return null;
  if (!allowed.includes(value)) throw new PlayTextError(`${where}: ${JSON.stringify(value)} is not an allowed value`);
  return value;
}
/** Throws unless `value` is null/absent or an integer in [lo, hi]. Returns the value or null. */
export function intIn(value, lo, hi, where) {
  if (value === undefined || value === null) return null;
  if (!Number.isInteger(value) || value < lo || value > hi) {
    throw new PlayTextError(`${where}: ${JSON.stringify(value)} is not a whole number from ${lo} to ${hi}`);
  }
  return value;
}
/** Throws unless `value` is null/absent or a boolean. Absent reads as false. */
export function flag(value, where) {
  if (value === undefined || value === null) return false;
  if (typeof value !== 'boolean') throw new PlayTextError(`${where}: ${JSON.stringify(value)} is not true or false`);
  return value;
}

const GRAMMAR = Object.freeze({ article, plural, ordinal, ordinalWord, numberWord, joinList, sentence, sentences, teamName, teamAbbr, oneOf, intIn, flag, str, isObj, PlayTextError });

// ------------------------------------------------------------------ describePlay

/**
 * One sentence for one play, with the tier that wrote it.
 * @returns {{ text: string, tier: 'template' | 'outline' | 'generic', key: string }}
 */
export function describePlayResult(sport, play, game) {
  const table = TABLES[sport];
  if (!table) throw new PlayTextError(`sport: ${JSON.stringify(sport)} is not one of ${PLAY_TEXT_SPORTS.join(', ')}`);
  if (!isObj(play)) throw new PlayTextError('play: not an object');
  // The structural rule: the provider sentence is removed here, before any template runs.
  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  const { text, ...row } = play;
  const out = table.describe(sport, Object.freeze(row), isObj(game) ? game : {}, GRAMMAR);
  if (!out || typeof out.text !== 'string' || out.text === '') throw new PlayTextError(`${sport}: no sentence for type ${JSON.stringify(row.type)}`);
  return { text: out.text, tier: out.tier, key: out.key };
}

/** One sentence for one play (see describePlayResult). */
export function describePlay(sport, play, game) {
  return describePlayResult(sport, play, game).text;
}

/** Every fixed phrase a sport's table can write, for the banned-word test. */
export function templatePhrases(sport) {
  const table = TABLES[sport];
  if (!table) throw new PlayTextError(`sport: ${JSON.stringify(sport)} is not one of ${PLAY_TEXT_SPORTS.join(', ')}`);
  return table.phrases();
}

// ------------------------------------------------------------------ own-words check

/**
 * The own-words rule (design 2.4, layer 2; NBA_analytics#589):
 *   1. Normalise both sentences: lower case, accents folded, the row's names (players and teams)
 *      removed, digits removed, every other non-letter turned into a space.
 *   2. `equal`: fail when the two normalised sentences are the same, unless the whole site
 *      sentence is one allow-listed term of art (a "Two-minute warning." row can only be said one way).
 *   3. `overlap`: the share of the site sentence's distinct word three-grams that also occur in
 *      the provider's. Fail at OWN_WORDS.maxOverlap (one half) or more. For a site sentence of
 *      fewer than OWN_WORDS.shortWords (six) words a three-gram that lies wholly inside an
 *      allow-listed term of art, or holds one whole, is not counted as shared: short sentences have one to three
 *      three-grams, so one shared term of art would otherwise fail them on its own.
 *   A site sentence of fewer than three words has no three-grams and is judged by rule 2 only.
 */
export const OWN_WORDS = Object.freeze({
  maxOverlap: 0.5,
  shortWords: 6,
  /** Reviewed terms of art (normalised form). Keep short: copying could hide here. */
  termsOfArt: Object.freeze([
    'two minute warning',
    'loose ball foul',
    'clear path foul',
    'double lane violation',
    'delay of game',
    'free throw',
    'jump ball',
    'shot clock',
    'sacrifice fly',
    'sacrifice bunt',
    'double play',
    'triple play',
    'fielder s choice',
    'catcher s interference',
    'hit by a pitch',
    'fair catch',
  ]),
});

const fold = (v) => String(v ?? '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
const words = (v) => fold(v).replace(/[0-9]+/g, ' ').replace(/[^a-z]+/g, ' ').split(' ').filter(Boolean);

/**
 * The normalised word list for one sentence; `strip` is the row's names (strings). A name is
 * removed only as whole words in sequence ("MIN" never eats the "min" of "minute").
 */
export function normaliseWords(sentenceText, strip = []) {
  let w = words(sentenceText);
  const names = [...new Map(strip.filter((x) => str(x)).map((x) => [words(x).join(' '), words(x)])).values()]
    .filter((n) => n.length > 0)
    .sort((a, b) => b.length - a.length);
  for (const n of names) {
    const out = [];
    for (let i = 0; i < w.length;) {
      if (n.every((x, j) => w[i + j] === x)) i += n.length;
      else out.push(w[i++]);
    }
    w = out;
  }
  return w;
}

const trigrams = (w) => {
  const out = new Set();
  for (let i = 0; i + 3 <= w.length; i++) out.add(w.slice(i, i + 3).join(' '));
  return out;
};
/** Three-grams that lie wholly inside an allow-listed term of art. */
const holdsTerm = (gram) => OWN_WORDS.termsOfArt.some((t) => ` ${gram} `.includes(` ${t} `) || ` ${t} `.includes(` ${gram} `));

/**
 * Compares one site sentence with the provider's sentence for the same play.
 * @param {string} site  the site-written sentence
 * @param {string|null} provider  the provider's sentence (null or '' when the feed had none)
 * @param {string[]} strip  the row's names: players, team names and abbreviations
 * @returns {{ pass: boolean, rule: 'equal' | 'overlap' | null, overlap: number, words: number }}
 */
export function ownWordsCheck(site, provider, strip = []) {
  const a = normaliseWords(site, strip);
  const b = normaliseWords(provider, strip);
  const joined = a.join(' ');
  if (b.length > 0 && joined === b.join(' ') && !OWN_WORDS.termsOfArt.includes(joined)) {
    return { pass: false, rule: 'equal', overlap: 1, words: a.length };
  }
  // Containment: a provider sentence of three or more words copied whole
  // into a longer site sentence fails, however much padding surrounds it.
  if (b.length >= 3 && !OWN_WORDS.termsOfArt.includes(b.join(' ')) && (' ' + joined + ' ').includes(' ' + b.join(' ') + ' ')) {
    return { pass: false, rule: 'contains', overlap: 1, words: a.length };
  }
  const ga = trigrams(a);
  if (ga.size === 0 || b.length === 0) return { pass: true, rule: null, overlap: 0, words: a.length };
  const gb = trigrams(b);
  let shared = 0;
  for (const g of ga) if (gb.has(g) && !(a.length < OWN_WORDS.shortWords && holdsTerm(g))) shared++;
  const overlap = shared / ga.size;
  const pass = overlap < OWN_WORDS.maxOverlap;
  return { pass, rule: pass ? null : 'overlap', overlap, words: a.length };
}

/** The names ownWordsCheck strips for one row: its players and both teams. */
export function rowNames(sport, play, game) {
  const out = [];
  const block = isObj(play) && isObj(play[sport]) ? play[sport] : {};
  if (Array.isArray(block.athleteNames)) out.push(...block.athleteNames);
  if (Array.isArray(block.participants)) out.push(...block.participants.map((p) => (isObj(p) ? p.name : null)));
  if (Array.isArray(block.penalties)) out.push(...block.penalties.map((p) => (isObj(p) ? p.name : null)));
  for (const side of ['home', 'away']) {
    const t = isObj(game) ? game[side] : null;
    if (isObj(t)) out.push(t.name, t.abbr);
  }
  return out.filter((x) => str(x));
}
