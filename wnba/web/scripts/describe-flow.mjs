#!/usr/bin/env node
// describe-flow.mjs - one-off converter for the WNBA flow archives (kailot-harris/WNBA_analytics#417,
// programme kailot-harris/front-office#505).
//
// Runs the shared wording library (components/fo-shared/live/flow/playText.js, synced, never edited
// here) over every archive: lifts `distanceFt` and `reviewSide` out of the provider's play sentence
// into fields (values per kailot-harris/NBA_analytics#587, PLAY-TEXT-FIELDS.md section 3), writes
// the site's own sentence into `text`, sets `textVersion`, and runs the own-words check of each
// new sentence against the provider's sentence from the private store.
//
// The provider sentence is read from the private store copy (`--raw`), never from a tracked file,
// and no sentence (provider or site) is printed, logged or written to the report: only counts,
// ids and field values. The private store is read only.
//
// Rules the code enforces (not left to the operator):
//   - fail closed: a game with any failure is not written; plays compared + plays with no provider
//     sentence + plays the library could not word must equal plays present, or the run stops;
//   - the 6 provider-exception plays (data/flow_known_play_exceptions.csv: the provider's athlete id
//     and its own sentence name different players) leave the disputed player out of the site
//     sentence; the stored athleteIds/athleteNames stay as they are;
//   - names are the archive's `athleteNames` (a renamed player's current name; owner decision of
//     2026-12-21 on WNBA_analytics#421), so nothing is rewritten for the three renamed ids;
//   - a lifted value outside the approved list fails the game and is never stored;
//   - output keeps the archiver's number text byte for byte (homeWp and clockSec are re-emitted from
//     their source text), so a data commit changes only what this step changes.
//
// Usage (dry run to a scratch folder):
//   node scripts/describe-flow.mjs --raw <private store flow-raw> --out <scratch dir> \
//        [--in public/data/flow] [--exceptions ../data/flow_known_play_exceptions.csv] \
//        [--report <file.json>] [--pairs <file.json> --pairs-n 30 --seed 417]
// `--pairs` writes before/after pairs (they hold the provider sentences) and is refused inside any
// git checkout. Writing into `--in` itself needs `--allow-in-place` (the real conversion run only).

import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { archiveProblems } from '../components/fo-shared/live/flow/archive.js';
import {
  PLAY_TEXT_VERSION,
  PlayTextError,
  describePlayResult,
  normaliseWords,
  ownWordsCheck,
  rowNames,
} from '../components/fo-shared/live/flow/playText.js';

const SPORT = 'wnba';
const HERE = path.dirname(fileURLToPath(import.meta.url));

// ------------------------------------------------------------------ byte-exact JSON

/** A number kept as the text the archiver wrote (only where the text differs from JS's own). */
class RawNumber {
  constructor(source, value) {
    this.source = source;
    this.value = value;
  }
}

/** Parses archive text; numbers whose source text JS would not reproduce are RawNumber. */
export function parseExact(text) {
  let sawContext = false;
  const parsed = JSON.parse(text, function reviver(_key, value, context) {
    if (context !== undefined) sawContext = true;
    if (typeof value === 'number' && context && typeof context.source === 'string' && context.source !== JSON.stringify(value)) {
      return new RawNumber(context.source, value);
    }
    return value;
  });
  if (!sawContext) throw new Error('this Node has no JSON.parse source text access (needs Node 22): refusing to rewrite number text');
  return parsed;
}

/** Compact JSON like JSON.stringify, with RawNumber emitted as its source text. */
export function stringifyExact(v) {
  if (v instanceof RawNumber) return v.source;
  if (v === null || typeof v !== 'object') return JSON.stringify(v);
  if (Array.isArray(v)) return `[${v.map((x) => (x === undefined ? 'null' : stringifyExact(x))).join(',')}]`;
  const parts = [];
  for (const [k, x] of Object.entries(v)) if (x !== undefined) parts.push(`${JSON.stringify(k)}:${stringifyExact(x)}`);
  return `{${parts.join(',')}}`;
}

// ------------------------------------------------------------------ small inputs

/** Minimal CSV reader (double-quoted fields, doubled quotes); returns rows of objects by header. */
export function parseCsv(text) {
  const rows = [];
  let row = [];
  let field = '';
  let quoted = false;
  const t = text.replace(/^\uFEFF/, '');
  for (let i = 0; i < t.length; i++) {
    const c = t[i];
    if (quoted) {
      if (c === '"' && t[i + 1] === '"') { field += '"'; i++; }
      else if (c === '"') quoted = false;
      else field += c;
    } else if (c === '"') quoted = true;
    else if (c === ',') { row.push(field); field = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && t[i + 1] === '\n') i++;
      row.push(field); field = '';
      if (row.some((x) => x !== '')) rows.push(row);
      row = [];
    } else field += c;
  }
  if (field !== '' || row.length) { row.push(field); if (row.some((x) => x !== '')) rows.push(row); }
  const [head, ...body] = rows;
  return body.map((r) => Object.fromEntries(head.map((h, i) => [h, r[i] ?? ''])));
}

/** Provider exceptions as a map "gameId:order" -> athlete id (only ids are kept; the reason is dropped). */
export function loadExceptions(csvText) {
  const map = new Map();
  for (const r of parseCsv(csvText)) {
    if (!/^\d+$/.test(r.game_id) || !/^\d+$/.test(r.play_order) || !/^\d+$/.test(r.athlete_id)) {
      throw new Error('flow_known_play_exceptions: a row has a game id, play order or athlete id that is not a whole number');
    }
    map.set(`${r.game_id}:${r.play_order}`, r.athlete_id);
  }
  return map;
}

// ------------------------------------------------------------------ lifting

const FOOT = /(\d{1,3})[- ]foot/i;

/**
 * The two new fields for one play, read from its row and the provider's sentence.
 * `distanceFt`: shot rows only, the number before "foot" (0 to 94, else the lift throws).
 * `reviewSide`: review and challenge rows only; the row's own side when it has one, else
 * `official` for a referee review and `unknown` for a coach's challenge with no team stored.
 * (The bracketed team tag in review sentences is not used: it is not the challenger.)
 * @returns {{ distanceFt?: number, reviewSide?: string }}
 */
export function liftFields(play, provider) {
  const out = {};
  const label = String(play.type ?? '').toLowerCase().replace(/\s+/g, ' ').trim();
  const block = play[SPORT] && typeof play[SPORT] === 'object' ? play[SPORT] : {};
  if (block.shooting === true && !/^free throw/.test(label) && typeof provider === 'string') {
    const m = FOOT.exec(provider);
    if (m) {
      const ft = Number(m[1]);
      if (!Number.isInteger(ft) || ft < 0 || ft > 94) throw new LiftError('distance_out_of_range', `distanceFt ${ft} is outside 0 to 94`);
      out.distanceFt = ft;
    }
  }
  if (/challenge|review/.test(label)) {
    // A stored side other than home, away or none is not understood: fail closed, never guess.
    if (play.side !== undefined && play.side !== null && play.side !== '' && play.side !== 'home' && play.side !== 'away') {
      throw new LiftError('review_side_out_of_range', 'a review row carries a side that is not home or away');
    }
    const side = play.side === 'home' || play.side === 'away' ? play.side : /coach|^challenge/.test(label) ? 'unknown' : 'official';
    out.reviewSide = side;
  }
  return out;
}

export class LiftError extends Error {
  constructor(reason, message) {
    super(message);
    this.reason = reason;
  }
}

// ------------------------------------------------------------------ one archive

/** Every play present is compared, has no provider sentence, was left unworded, or was skipped by a named failure. */
export function accountingOk(p) {
  return p.compared + p.noProvider + p.unworded + p.skipped === p.present;
}

const bump = (o, k, n = 1) => { o[k] = (o[k] || 0) + n; };

/**
 * Converts one parsed archive (from `parseExact`) using the provider's rows from the private store.
 * Never throws for a data problem: returns `{ ok: false, failures }`.
 * @param {{ archive: any, raw: any, exceptions: Map<string,string> }} o
 */
export function convertArchive({ archive, raw, exceptions, accounting = accountingOk }) {
  const stats = {
    present: 0, compared: 0, noProvider: 0, unworded: 0, skipped: 0,
    equalityOnly: { siteUnder3: 0, providerUnder3: 0 },
    tiers: {}, genericKeys: {}, lifted: { distanceFt: 0, reviewSide: {} }, exceptionsApplied: [], pairs: [],
  };
  const failures = [];
  const fail = (order, reason, extra = {}) => failures.push({ gameId: archive.gameId, order, reason, ...extra });

  const plays = Array.isArray(archive.plays) ? archive.plays : [];
  const rawPlays = Array.isArray(raw && raw.plays) ? raw.plays : [];
  stats.present = plays.length;
  if (archive.textVersion !== undefined) { fail(null, 'already_converted'); return { ok: false, failures, stats }; }
  if (plays.length !== rawPlays.length) { fail(null, 'play_count_mismatch'); return { ok: false, failures, stats }; }

  const newPlays = [];
  plays.forEach((play, i) => {
    const order = play.order;
    const rp = rawPlays[i];
    if (!rp || rp.order !== order) { fail(order, 'order_mismatch'); stats.skipped++; newPlays.push(play); return; }
    const provider = typeof rp.text === 'string' ? rp.text : null;
    const block = play[SPORT] && typeof play[SPORT] === 'object' ? play[SPORT] : {};
    const names = Array.isArray(block.athleteNames) ? [...block.athleteNames] : [];
    const ids = Array.isArray(play.athleteIds) ? play.athleteIds : [];
    if (names.length !== ids.length) { fail(order, 'names_ids_length'); stats.skipped++; newPlays.push(play); return; }

    // The disputed player is left out of the site sentence (position kept, so roles stay right).
    const disputed = exceptions.get(`${archive.gameId}:${order}`);
    const wordNames = [...names];
    if (disputed !== undefined) {
      const at = ids.indexOf(disputed);
      if (at < 0) { fail(order, 'exception_id_absent'); stats.skipped++; newPlays.push(play); return; }
      wordNames[at] = null;
      stats.exceptionsApplied.push({ gameId: archive.gameId, order, athleteId: disputed });
    }

    let lifted;
    try { lifted = liftFields(play, provider); } catch (e) {
      if (!(e instanceof LiftError)) throw e;
      fail(order, e.reason); stats.skipped++; newPlays.push(play); return;
    }

    // The row the library sees: no `text`, the lifted fields in, the disputed name out.
    const { text: _old, ...rowNoText } = play; // eslint-disable-line @typescript-eslint/no-unused-vars
    const wordRow = { ...rowNoText, [SPORT]: { ...block, ...lifted, athleteNames: wordNames } };
    let made;
    try { made = describePlayResult(SPORT, JSON.parse(stringifyExact(wordRow)), archive); } catch (e) {
      if (!(e instanceof PlayTextError)) throw e;
      stats.unworded++;
      fail(order, 'wording_error'); newPlays.push(play); return;
    }
    bump(stats.tiers, made.tier);
    if (made.tier === 'generic') bump(stats.genericKeys, made.key);
    if (lifted.distanceFt !== undefined) stats.lifted.distanceFt++;
    if (lifted.reviewSide !== undefined) bump(stats.lifted.reviewSide, lifted.reviewSide);

    const strip = rowNames(SPORT, play, archive);
    // A provider sentence with no words once normalised (blank, digits only) cannot be compared.
    if (provider === null || normaliseWords(provider, strip).length === 0) stats.noProvider++;
    else {
      stats.compared++;
      if (normaliseWords(made.text, strip).length < 3) stats.equalityOnly.siteUnder3++;
      if (normaliseWords(provider, strip).length < 3) stats.equalityOnly.providerUnder3++;
      const res = ownWordsCheck(made.text, provider, strip);
      if (!res.pass) fail(order, `own_words_${res.rule}`, { overlap: Math.round(res.overlap * 1000) / 1000, words: res.words, tier: made.tier });
    }
    stats.pairs.push({ gameId: archive.gameId, order, before: provider, after: made.text });

    newPlays.push({ ...play, text: made.text, [SPORT]: { ...block, ...lifted } });
  });

  if (!accounting(stats)) fail(null, 'accounting_mismatch');

  // textVersion sits beside generatedAt, as the shared producer writes it.
  const out = {};
  for (const [k, v] of Object.entries(archive)) {
    if (k === 'plays') continue;
    out[k] = v;
    if (k === 'generatedAt') out.textVersion = PLAY_TEXT_VERSION;
  }
  out.plays = newPlays;
  const problems = archiveProblems(JSON.parse(stringifyExact(out)));
  if (problems.length) fail(null, 'archive_invalid_after', { count: problems.length });
  return { ok: failures.length === 0, archive: out, failures, stats };
}

// ------------------------------------------------------------------ the run

const sha256 = (s) => createHash('sha256').update(s).digest('hex');
const lf = (s) => s.replace(/\r\n/g, '\n');

function insideGitCheckout(p) {
  let d = path.resolve(p);
  for (;;) {
    if (fs.existsSync(path.join(d, '.git'))) return true;
    const up = path.dirname(d);
    if (up === d) return false;
    d = up;
  }
}
const within = (child, parent) => {
  const r = path.relative(path.resolve(parent), path.resolve(child));
  return r === '' || (!r.startsWith('..') && !path.isAbsolute(r));
};

function mulberry32(a) {
  return () => {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Runs the whole folder. Returns the report (counts and ids only). */
export function run(opts) {
  const { convert = convertArchive, inDir, rawDir, outDir, exceptionsPath, pairsPath, pairsN = 30, seed = 417, allowInPlace = false } = opts;
  if (!rawDir) throw new Error('--raw (the private store flow-raw folder) is required');
  if (!outDir) throw new Error('--out is required');
  if (within(outDir, rawDir) || within(rawDir, outDir)) throw new Error('--out and --raw must be separate folders (the private store is read only)');
  if (path.resolve(outDir) === path.resolve(inDir) && !allowInPlace) throw new Error('--out is the input folder: pass --allow-in-place for the real conversion run');
  if (pairsPath && insideGitCheckout(path.dirname(path.resolve(pairsPath)))) throw new Error('--pairs holds provider sentences and may not be written inside a git checkout');

  const manifest = JSON.parse(fs.readFileSync(path.join(rawDir, 'MANIFEST.json'), 'utf8'));
  const shaBy = new Map(manifest.files.map((f) => [f.file, f.sha256]));
  const exceptions = loadExceptions(fs.readFileSync(exceptionsPath, 'utf8'));
  const names = fs.readdirSync(inDir).filter((f) => /^\d+\.json$/.test(f)).sort();
  // Every exception must name a game that is in the folder; checked before anything is written.
  const gameIds = new Set(names.map((n) => n.replace('.json', '')));
  const stray = [...exceptions.keys()].filter((k) => !gameIds.has(k.split(':')[0]));
  if (stray.length) throw new Error(`${stray.length} exception(s) name a game that is not in the input folder: nothing written`);
  // ... and a play with that order carrying that athlete id; an incomplete list writes nothing.
  let absentOnPlay = 0;
  for (const [key, athleteId] of exceptions) {
    const [gid, ord] = key.split(':');
    const a = JSON.parse(fs.readFileSync(path.join(inDir, `${gid}.json`), 'utf8'));
    const hit = (a.plays || []).find((pl) => String(pl.order) === ord);
    if (!hit || !Array.isArray(hit.athleteIds) || !hit.athleteIds.includes(athleteId)) absentOnPlay++;
  }
  if (absentOnPlay) throw new Error(`${absentOnPlay} exception(s) name a play or athlete that is not in the archive: nothing written`);
  fs.mkdirSync(outDir, { recursive: true });

  const rep = {
    textVersion: PLAY_TEXT_VERSION,
    games: names.length, gamesWritten: 0, gamesFailed: 0, manifestFiles: shaBy.size,
    snapshotMismatch: { raw: 0, archive: 0, missingRaw: 0 },
    plays: { present: 0, compared: 0, noProvider: 0, unworded: 0, skipped: 0 },
    equalityOnly: { siteUnder3: 0, providerUnder3: 0 },
    exceptionsExpected: exceptions.size,
    tiers: {}, genericKeys: {}, lifted: { distanceFt: 0, reviewSide: {} },
    failuresByReason: {}, failureRows: [], exceptionsApplied: [],
    bytes: { archiveIn: 0, archiveOutSameGames: 0 },
  };
  const candidates = [];
  for (const name of names) {
    const inText = lf(fs.readFileSync(path.join(inDir, name), 'utf8'));
    const rawPath = path.join(rawDir, name);
    if (!fs.existsSync(rawPath)) { rep.snapshotMismatch.missingRaw++; bump(rep.failuresByReason, 'no_raw_copy'); rep.failureRows.push({ gameId: name.replace('.json', ''), order: null, reason: 'no_raw_copy' }); rep.gamesFailed++; continue; }
    const rawText = fs.readFileSync(rawPath, 'utf8');
    if (shaBy.get(name) !== sha256(rawText)) {
      rep.snapshotMismatch.raw++; bump(rep.failuresByReason, 'raw_copy_changed_since_snapshot');
      rep.failureRows.push({ gameId: name.replace('.json', ''), order: null, reason: 'raw_copy_changed_since_snapshot' });
      rep.gamesFailed++; continue;
    }
    // Checked out files may carry CRLF; git's bytes are LF. The archive must equal the snapshot.
    if (shaBy.get(name) !== sha256(inText)) {
      rep.snapshotMismatch.archive++; bump(rep.failuresByReason, 'archive_changed_since_snapshot');
      rep.failureRows.push({ gameId: name.replace('.json', ''), order: null, reason: 'archive_changed_since_snapshot' });
      rep.gamesFailed++; continue;
    }
    const parsedIn = parseExact(inText);
    // The writer re-encodes strings, so the input must survive parse-then-write byte for byte.
    if (`${stringifyExact(parsedIn)}\n` !== inText) {
      bump(rep.failuresByReason, 'input_not_byte_stable');
      rep.failureRows.push({ gameId: name.replace('.json', ''), order: null, reason: 'input_not_byte_stable' });
      rep.gamesFailed++; continue;
    }
    const r = convert({ archive: parsedIn, raw: JSON.parse(rawText), exceptions });
    for (const k of ['present', 'compared', 'noProvider', 'unworded', 'skipped']) rep.plays[k] += r.stats[k];
    for (const [k, v] of Object.entries(r.stats.tiers)) bump(rep.tiers, k, v);
    for (const [k, v] of Object.entries(r.stats.genericKeys)) bump(rep.genericKeys, k, v);
    rep.lifted.distanceFt += r.stats.lifted.distanceFt;
    for (const [k, v] of Object.entries(r.stats.lifted.reviewSide)) bump(rep.lifted.reviewSide, k, v);
    for (const k of ['siteUnder3', 'providerUnder3']) rep.equalityOnly[k] += r.stats.equalityOnly[k];
    rep.exceptionsApplied.push(...r.stats.exceptionsApplied);
    for (const f of r.failures) { bump(rep.failuresByReason, f.reason); rep.failureRows.push(f); }
    for (const p of r.stats.pairs) candidates.push(p);
    if (!r.ok) { rep.gamesFailed++; continue; }
    const outText = `${stringifyExact(r.archive)}\n`;
    fs.writeFileSync(path.join(outDir, name), outText);
    rep.gamesWritten++;
    rep.bytes.archiveIn += Buffer.byteLength(inText);
    rep.bytes.archiveOutSameGames += Buffer.byteLength(outText);
  }
  const b = rep.bytes;
  b.changePct = b.archiveIn ? Math.round(((b.archiveOutSameGames - b.archiveIn) / b.archiveIn) * 10000) / 100 : null;
  rep.overlapRowsAtOrAbove = rep.failureRows.filter((f) => f.reason === 'own_words_overlap' || f.reason === 'own_words_contains' || f.reason === 'own_words_equal');
  rep.accountingOk = accountingOk(rep.plays);
  rep.exceptionsOk = rep.exceptionsApplied.length === rep.exceptionsExpected;
  rep.ok = rep.gamesFailed === 0 && rep.accountingOk && rep.exceptionsOk;

  if (pairsPath) {
    const rnd = mulberry32(seed);
    const pool = candidates.map((p, i) => [rnd(), i]).sort((x, y) => x[0] - y[0]).slice(0, pairsN).map(([, i]) => candidates[i]);
    fs.writeFileSync(pairsPath, JSON.stringify({ note: 'PRIVATE: holds provider sentences; never commit or paste', seed, pairs: pool }, null, 1));
    rep.pairsWritten = pool.length;
  }
  return rep;
}

function arg(argv, name, dflt) {
  const i = argv.indexOf(name);
  return i >= 0 ? argv[i + 1] : dflt;
}

export function main(argv, deps = {}) {
  const rep = (deps.run ?? run)({
    inDir: path.resolve(arg(argv, '--in', path.join(HERE, '..', 'public', 'data', 'flow'))),
    rawDir: arg(argv, '--raw', process.env.FLOW_RAW_STORE),
    outDir: arg(argv, '--out'),
    exceptionsPath: path.resolve(arg(argv, '--exceptions', path.join(HERE, '..', '..', 'data', 'flow_known_play_exceptions.csv'))),
    pairsPath: arg(argv, '--pairs'),
    pairsN: Number(arg(argv, '--pairs-n', '30')),
    seed: Number(arg(argv, '--seed', '417')),
    allowInPlace: argv.includes('--allow-in-place'),
  });
  const reportPath = arg(argv, '--report');
  const json = JSON.stringify(rep, null, 2);
  if (reportPath) fs.writeFileSync(reportPath, `${json}\n`);
  const { failureRows, overlapRowsAtOrAbove, exceptionsApplied, ...summary } = rep; // eslint-disable-line @typescript-eslint/no-unused-vars
  console.log(JSON.stringify({ ...summary, failureRowCount: failureRows.length, overlapRowCount: overlapRowsAtOrAbove.length, exceptionsApplied: exceptionsApplied.length }, null, 2));
  return rep.ok ? 0 : 1;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) process.exitCode = main(process.argv.slice(2));
