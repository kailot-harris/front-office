/**
 * Player-name exemption for the zero-betting check on offseason_monitor.json
 * (MLB-Analytics#322, owner: "Exempt the name"). Same rules as the R helper
 * R/zero_betting_names.R:
 *  - only the short whole-word terms can be exempt, taken at run time from the
 *    R guard's own list (a single lower-case word wrapped in \b...\b), so no
 *    term is written here;
 *  - an occurrence is ignored only inside a whole-word occurrence of a name
 *    the file itself lists in a `playerName` field, and only when that name
 *    holds the term as a whole word;
 *  - no names: nothing is ignored.
 */
import fs from 'fs';
import path from 'path';

const R_GUARD_FILE = path.resolve(__dirname, '../../../tools/offseason/render_memo.R');

/** Short whole-word terms from the R guard's FORBIDDEN_BETTING_TERMS. */
export function shortWholeWordTerms(rSource: string = fs.readFileSync(R_GUARD_FILE, 'utf-8')): string[] {
  const block = rSource.match(/FORBIDDEN_BETTING_TERMS\s*<-\s*c\(([\s\S]*?)\)/);
  if (!block) throw new Error('FORBIDDEN_BETTING_TERMS not found in the R guard');
  const terms = [...block[1].matchAll(/"([^"]*)"/g)].map((m) => m[1]);
  return terms
    .map((t) => t.match(/^\\\\b([a-z]+)\\\\b$/))
    .filter((m): m is RegExpMatchArray => m !== null)
    .map((m) => m[1]);
}

const PLAYER_ID = /^[BP]_\d+$/;

/**
 * Player names of offseason_monitor.json: editions[].confirmedChanges[].playerName,
 * only on rows whose playerId is a real player id (B_ or P_ plus digits).
 * Hand-written notes, claims and team-update labels elsewhere in the file never count.
 */
export function collectPlayerNames(data: unknown): Set<string> {
  const out = new Set<string>();
  const editions = (data as { editions?: unknown })?.editions;
  if (!Array.isArray(editions)) return out;
  for (const ed of editions) {
    const rows = (ed as { confirmedChanges?: unknown })?.confirmedChanges;
    if (!Array.isArray(rows)) continue;
    for (const row of rows) {
      const r = row as { playerId?: unknown; playerName?: unknown };
      if (typeof r?.playerId === 'string' && PLAYER_ID.test(r.playerId) &&
          typeof r.playerName === 'string' && r.playerName.trim()) {
        out.add(r.playerName.trim());
      }
    }
  }
  return out;
}

const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/**
 * Lower-cased text with every whole-word occurrence of each name that holds
 * `term` as a whole word replaced by a space. Other text is untouched.
 */
export function maskPlayerNames(
  text: string,
  names: Iterable<string>,
  term: string,
  strip: Iterable<string> = [term],
): string {
  let t = text.toLowerCase();
  const termRe = new RegExp(`\\b${escapeRe(term)}\\b`, 'i');
  for (const n of names) {
    const ln = n.trim().toLowerCase();
    if (!ln || !termRe.test(ln)) continue;
    // one-word names, and names made only of exemptable words (`strip`), never count
    if (ln.split(/\s+/).length < 2) continue;
    let rest = ln;
    for (const s of strip) rest = rest.replace(new RegExp(`\\b${escapeRe(s)}\\b`, 'gi'), '');
    if (!/\p{L}/u.test(rest)) continue;
    const re = new RegExp(`(?<![\\p{L}\\p{N}])${escapeRe(ln)}(?![\\p{L}\\p{N}])`, 'gu');
    t = t.replace(re, ' ');
  }
  return t;
}

/**
 * Forbidden words found in a JSON file's text, after the name exemption for
 * the `exemptable` words. Unparseable JSON: no names, nothing exempt.
 */
export function zeroBettingHits(text: string, forbiddenWords: string[], exemptable: Set<string>): string[] {
  const raw = text.toLowerCase();
  let names: Set<string>;
  try {
    names = collectPlayerNames(JSON.parse(text));
  } catch {
    names = new Set();
  }
  return forbiddenWords.filter((term) => {
    const checked = exemptable.has(term) ? maskPlayerNames(raw, names, term, exemptable) : raw;
    return checked.includes(term);
  });
}
