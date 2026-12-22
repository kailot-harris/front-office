/**
 * Game-flow archive format shared by every sport (front-office#429, epic #419 decision 1).
 * Framework-free ES module; types in archive.d.ts. Copied into each sport app at
 * components/fo-shared/live/flow/ and into assets/shared-live/flow/ by
 * tools/sync-fo-shared-ui.mjs, like the shared WP models beside it.
 *
 * One file per finished game, <data>/flow/<gameId>.json. The header and play fields are the
 * same for every sport; anything sport-specific lives only in the play's optional block
 * named after the sport (`nba`, `nfl`, `wnba`, `mlb`). Plays are stored in feed (game) order
 * and `order` is the play's index in the stored array.
 *
 * Win probability is stored, not recomputed: `homeWp` is the home team's win probability
 * after the play, computed once when the archive is written by the sport's model, and
 * `wpInputs` holds the pre-game inputs that model used. A game without pre-game inputs
 * stores null for every input and every homeWp (never a substitute).
 *
 * Versions:
 *   1  the NBA/NFL format before this layer (NBA_analytics#371, NFL_analytics#288):
 *      wpInputs is { margin, sigma } and there is no model version.
 *   2  adds `modelVersion`, the version of the win-probability model that wrote homeWp
 *      (owner decision 2026-12-11, record 0003 in front-office#438), and lets wpInputs carry
 *      other named numbers a model needs (MLB's model is not margin-based).
 * Readers accept both; the shared producer writes 2. An archive whose play text the site's
 * wording library wrote (playText.js, NBA_analytics#590) also carries `textVersion`, the
 * wording version (PLAY-TEXT-FIELDS.md section 1); without it `text` is the feed's. A play's `text` may be null: the feed had
 * no description (two WNBA ejection plays in 2026, written by WNBA_analytics
 * build_live_wp_curves.R).
 */

export const FLOW_SCHEMA_VERSION = 2;
export const FLOW_SCHEMA_VERSIONS = [1, 2];
export const FLOW_SPORTS = ['nba', 'nfl', 'wnba', 'mlb'];
/** Files in the flow folder that are not archives (producer state, logged predictions). */
export const isArchiveFileName = (name) => name.endsWith('.json') && !name.startsWith('_');

const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const isInt = (v) => Number.isInteger(v);
const isNonNegInt = (v) => Number.isInteger(v) && v >= 0;
const isIso = (v) => typeof v === 'string' && Number.isFinite(Date.parse(v));
const isNum = (v) => typeof v === 'number' && Number.isFinite(v);

function checkTeam(t, path, out) {
  if (!isObj(t)) return out.push(`${path}: not an object`);
  if (typeof t.id !== 'string' || t.id.length === 0) out.push(`${path}.id: not a non-empty string`);
  if (typeof t.abbr !== 'string' || t.abbr.length === 0) out.push(`${path}.abbr: not a non-empty string`);
  if (typeof t.name !== 'string') out.push(`${path}.name: not a string`);
  if (!isNonNegInt(t.score)) out.push(`${path}.score: not a whole number >= 0`);
}

/** Whether the archive's pre-game inputs are present (any input set). */
export function hasWpInputs(wpInputs) {
  return isObj(wpInputs) && Object.values(wpInputs).some((v) => v != null);
}

/**
 * Every problem with a flow archive, as `path: message` strings ([] when it is valid).
 * Unknown top-level and play keys are allowed (as the sport zod schemas allow them).
 */
export function archiveProblems(a) {
  const out = [];
  if (!isObj(a)) return ['archive: not an object'];
  if (!FLOW_SCHEMA_VERSIONS.includes(a.schemaVersion)) out.push(`schemaVersion: ${JSON.stringify(a.schemaVersion)} is not one of ${FLOW_SCHEMA_VERSIONS.join(', ')}`);
  if (!FLOW_SPORTS.includes(a.sport)) out.push(`sport: ${JSON.stringify(a.sport)} is not one of ${FLOW_SPORTS.join(', ')}`);
  if (typeof a.gameId !== 'string' || a.gameId.length === 0) out.push('gameId: not a non-empty string');
  if (!isInt(a.season)) out.push('season: not a whole number');
  if (typeof a.date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(a.date)) out.push('date: not YYYY-MM-DD');
  if (!isIso(a.generatedAt)) out.push('generatedAt: not an ISO-8601 timestamp');
  // Present only on archives whose play text the wording library wrote (NBA_analytics#590).
  if (a.textVersion !== undefined && !(isInt(a.textVersion) && a.textVersion >= 1)) out.push('textVersion: not a whole number >= 1');
  if (a.status !== 'final') out.push('status: not "final"');
  checkTeam(a.home, 'home', out);
  checkTeam(a.away, 'away', out);
  if (!isInt(a.periods) || a.periods < 1) out.push('periods: not a whole number >= 1');

  const w = a.wpInputs;
  if (!isObj(w)) out.push('wpInputs: not an object');
  else {
    for (const [k, v] of Object.entries(w)) if (v !== null && !isNum(v)) out.push(`wpInputs.${k}: not a number or null`);
    if (a.schemaVersion === 1 && !('margin' in w && 'sigma' in w)) out.push('wpInputs: version 1 needs margin and sigma');
    if (w.sigma != null && !(w.sigma > 0)) out.push('wpInputs.sigma: not positive');
  }
  if (a.schemaVersion === 2) {
    if (typeof a.modelVersion !== 'string' || a.modelVersion.length === 0) out.push('modelVersion: version 2 needs the model version that wrote homeWp');
  } else if (a.modelVersion !== undefined) out.push('modelVersion: only in version 2');

  const inputs = hasWpInputs(w);
  if (!Array.isArray(a.plays)) out.push('plays: not an array');
  else {
    a.plays.forEach((p, i) => {
      const at = `plays.${i}`;
      if (!isObj(p)) return out.push(`${at}: not an object`);
      if (p.order !== i) out.push(`${at}.order: ${p.order} at index ${i}`);
      if (!isInt(p.period) || p.period < 1) out.push(`${at}.period: not a whole number >= 1`);
      if (!(isNum(p.clockSec) && p.clockSec >= 0)) out.push(`${at}.clockSec: not a number >= 0`);
      if (p.wallclock !== null && !isIso(p.wallclock)) out.push(`${at}.wallclock: not an ISO-8601 timestamp or null`);
      if (!isNonNegInt(p.homeScore)) out.push(`${at}.homeScore: not a whole number >= 0`);
      if (!isNonNegInt(p.awayScore)) out.push(`${at}.awayScore: not a whole number >= 0`);
      if (p.side !== null && p.side !== 'home' && p.side !== 'away') out.push(`${at}.side: not home, away or null`);
      if (typeof p.type !== 'string') out.push(`${at}.type: not a string`);
      if (p.text !== null && typeof p.text !== 'string') out.push(`${at}.text: not a string or null`);
      if (typeof p.scoring !== 'boolean') out.push(`${at}.scoring: not true or false`);
      if (!Array.isArray(p.athleteIds) || !p.athleteIds.every((x) => typeof x === 'string')) out.push(`${at}.athleteIds: not a list of strings`);
      if (p.homeWp !== null && !(isNum(p.homeWp) && p.homeWp >= 0 && p.homeWp <= 1)) out.push(`${at}.homeWp: not a probability or null`);
      if ((p.homeWp != null) !== inputs) out.push(`${at}.homeWp: ${inputs ? 'missing although wpInputs are set' : 'set without wpInputs'}`);
      for (const s of FLOW_SPORTS) {
        if (p[s] === undefined) continue;
        if (s !== a.sport) out.push(`${at}.${s}: a ${a.sport} archive carries only its own sport block`);
        else if (!isObj(p[s])) out.push(`${at}.${s}: not an object`);
      }
    });
  }
  return out;
}

/** `{ ok: true, archive }` or `{ ok: false, error }` (the first problem). */
export function parseArchive(raw) {
  const problems = archiveProblems(raw);
  return problems.length ? { ok: false, error: problems[0], problems } : { ok: true, archive: raw };
}

/** The model version that wrote an archive's homeWp, or null for a version 1 archive (not recorded). */
export const archiveModelVersion = (a) => (a && a.schemaVersion >= 2 ? a.modelVersion : null);
