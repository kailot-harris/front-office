#!/usr/bin/env node
/**
 * forecast_ledger_check.mjs
 *
 * Gate 5 of scripts/predeploy_gate.mjs (front-office#298, SB-1): checks each
 * sport's forecast ledger at <sport>/web/public/data/forecast_ledger.json.
 *
 *   a. The file validates against schemas/forecast_ledger.schema.json.
 *   b. Rules the schema cannot express: `sport` matches the folder, home and
 *      away teams differ, one row per game_id per kind, every genuine row has
 *      forecast_generated_at strictly before game_start, no forecast is newer
 *      than the file's generated_at, and no result exists before game_start.
 *   c. Append-only against earlier versions: no row has disappeared and no
 *      row has changed, except home_won going from null to true/false, and a
 *      postponed game's game_start/game_date moving while the forecast still
 *      precedes the new start (allowed, but warned).
 *   d. Owner corrections (#355): <sport>/data/forecast_ledger_corrections.json
 *      (schemas/forecast_ledger_corrections.schema.json) may excuse an edited
 *      or removed row. Every correction applied is reported. A correction may
 *      never change home_win_probability or forecast_generated_at on a genuine
 *      row (such a row can only be withdrawn), and a withdrawn row may not come
 *      back. Withdrawn rows are counted per sport. A missing file means no
 *      corrections. Only the owner adds entries; agents never do.
 *
 * The append-only check (c) runs against two sources (#356):
 *   - the deployed ledger on the live site (FORECAST_LEDGER_PREVIOUS_BASE,
 *     default: the live site; an http(s) URL, a local folder laid out as
 *     <base>/<sport>/data/forecast_ledger.json, or "none" to skip it). A 404
 *     means "nothing deployed yet";
 *   - the ledger in git at HEAD and up to FORECAST_LEDGER_GIT_DEPTH (default
 *     20) first-parent commits before it, read with `git rev-parse` and
 *     `git cat-file`; no network. A shallow clone needs enough history
 *     (deploy.yml sets fetch-depth for this).
 * If one source cannot be read the gate warns and uses the other. If neither
 * can be read the gate fails.
 *
 * A new season is allowed only with an archive of the deployed season (see
 * seasonRollover). A sport with no ledger warns and passes. A sport whose
 * ledger was deployed (or committed) before but is now missing fails.
 *
 * Usage:
 *   node scripts/forecast_ledger_check.mjs [rootDir]
 *       aggregator layout: <rootDir>/<sport>/web/public/data/... for all four
 *   node scripts/forecast_ledger_check.mjs --sport nba --repo <sport-repo-root>
 *       one sport repo checkout: <repo>/web/public/data/forecast_ledger.json,
 *       <repo>/data/forecast_ledger_corrections.json (#357)
 * Exit code 1 on any failure, 2 on bad arguments.
 *
 * Plain Node 22, no dependencies (git on PATH for the git comparison):
 * validateAgainstSchema() supports only the JSON Schema keywords the ledger
 * schemas use and throws on any other, so a schema cannot silently grow a
 * rule that nothing enforces. Schemas are found relative to this script
 * (../schemas/), so keep scripts/ and schemas/ side by side when copying.
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
export const LEDGER_SCHEMA_PATH = path.join(HERE, '..', 'schemas', 'forecast_ledger.schema.json');
export const CORRECTIONS_SCHEMA_PATH = path.join(HERE, '..', 'schemas', 'forecast_ledger_corrections.schema.json');
export const LEDGER_SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const LEDGER_REL_PATH = path.join('web', 'public', 'data', 'forecast_ledger.json');
/** Corrections file, relative to the sport folder (sport repo root). */
export const CORRECTIONS_REL_PATH = path.join('data', 'forecast_ledger_corrections.json');
export const DEFAULT_PREVIOUS_BASE = 'https://kailot-harris.github.io/front-office';
/** How many first-parent commits before HEAD the git comparison reads. */
export const DEFAULT_GIT_DEPTH = 20;
/** Fields a correction may never change on a genuine row (withdraw instead). */
export const FROZEN_GENUINE_FIELDS = ['home_win_probability', 'forecast_generated_at'];

const posix = (p) => p.split(path.sep).join('/');

// --- Minimal JSON Schema validator ------------------------------------

const SUPPORTED_KEYWORDS = new Set([
  '$schema', '$id', 'title', 'description',
  'type', 'const', 'enum', 'required', 'properties', 'additionalProperties',
  'items', 'minLength', 'pattern',
  'minimum', 'maximum', 'exclusiveMinimum', 'exclusiveMaximum',
]);

function jsonType(v) {
  if (v === null) return 'null';
  if (Array.isArray(v)) return 'array';
  if (Number.isInteger(v)) return 'integer';
  return typeof v; // string, number, boolean, object
}

function typeMatches(v, t) {
  const actual = jsonType(v);
  if (t === 'number') return actual === 'number' || actual === 'integer';
  return actual === t;
}

/** Validate `value` against `schema`. Returns [{ path, message }]. */
export function validateAgainstSchema(value, schema, at = '$') {
  const errors = [];
  for (const k of Object.keys(schema)) {
    if (!SUPPORTED_KEYWORDS.has(k)) throw new Error(`forecast ledger validator: unsupported schema keyword "${k}" at ${at}`);
  }
  const err = (message, p = at) => errors.push({ path: p, message });

  if (schema.type !== undefined) {
    const types = Array.isArray(schema.type) ? schema.type : [schema.type];
    if (!types.some((t) => typeMatches(value, t))) {
      err(`expected ${types.join(' or ')}, got ${jsonType(value)}`);
      return errors;
    }
  }
  if ('const' in schema && value !== schema.const) err(`must equal ${JSON.stringify(schema.const)}`);
  if (schema.enum && !schema.enum.includes(value)) err(`must be one of ${schema.enum.map((e) => JSON.stringify(e)).join(', ')}`);

  if (typeof value === 'string') {
    if (schema.minLength !== undefined && value.length < schema.minLength) err(`must have length >= ${schema.minLength}`);
    if (schema.pattern !== undefined && !new RegExp(schema.pattern, 'u').test(value)) err(`must match ${schema.pattern}`);
  }
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) err('must be finite');
    if (schema.minimum !== undefined && !(value >= schema.minimum)) err(`must be >= ${schema.minimum}`);
    if (schema.maximum !== undefined && !(value <= schema.maximum)) err(`must be <= ${schema.maximum}`);
    if (schema.exclusiveMinimum !== undefined && !(value > schema.exclusiveMinimum)) err(`must be > ${schema.exclusiveMinimum}`);
    if (schema.exclusiveMaximum !== undefined && !(value < schema.exclusiveMaximum)) err(`must be < ${schema.exclusiveMaximum}`);
  }
  if (jsonType(value) === 'object') {
    const props = schema.properties || {};
    for (const r of schema.required || []) {
      if (!(r in value)) err(`missing required key "${r}"`);
    }
    for (const [k, child] of Object.entries(value)) {
      if (props[k]) errors.push(...validateAgainstSchema(child, props[k], `${at}.${k}`));
      else if (schema.additionalProperties === false) err(`unexpected key "${k}"`, `${at}.${k}`);
    }
  }
  if (Array.isArray(value) && schema.items) {
    value.forEach((item, i) => errors.push(...validateAgainstSchema(item, schema.items, `${at}[${i}]`)));
  }
  return errors;
}

export function loadLedgerSchema() {
  return JSON.parse(fs.readFileSync(LEDGER_SCHEMA_PATH, 'utf-8'));
}

// --- Contract rules ----------------------------------------------------

/** Rows are keyed by game_id + kind (one row per game per kind). */
export const rowKey = (r) => `${r.game_id}|${r.kind}`;

/**
 * Validate one parsed ledger: schema plus rules the schema cannot express.
 * Returns { errors: [string], warnings: [string] }.
 */
export function checkLedgerContent(ledger, { sport, schema = loadLedgerSchema() } = {}) {
  const errors = validateAgainstSchema(ledger, schema).map((e) => `schema: ${e.path} ${e.message}`);
  const warnings = [];
  if (errors.length) return { errors, warnings }; // later rules assume the shape

  if (sport && ledger.sport !== sport) errors.push(`sport is "${ledger.sport}" but the file is published under ${sport}/`);
  const fileTime = Date.parse(ledger.generated_at);
  const seen = new Map();
  ledger.rows.forEach((r, i) => {
    const where = `rows[${i}] (${r.game_id}, ${r.kind})`;
    for (const f of ['game_date', 'game_start', 'forecast_generated_at']) {
      if (Number.isNaN(Date.parse(r[f]))) errors.push(`${where}: ${f} "${r[f]}" is not a real date`);
    }
    if (seen.has(rowKey(r))) errors.push(`${where}: duplicate of rows[${seen.get(rowKey(r))}] (one row per game per kind)`);
    else seen.set(rowKey(r), i);
    if (r.home_team === r.away_team) errors.push(`${where}: home_team and away_team are both "${r.home_team}"`);
    const fc = Date.parse(r.forecast_generated_at);
    const start = Date.parse(r.game_start);
    if (r.kind === 'genuine' && !(fc < start)) {
      errors.push(`${where}: late forecast: genuine row has forecast_generated_at ${r.forecast_generated_at} not before game_start ${r.game_start} (label it backtest)`);
    }
    if (fc > fileTime) errors.push(`${where}: forecast_generated_at ${r.forecast_generated_at} is after the file's generated_at ${ledger.generated_at}`);
    if (r.home_won !== null && start > fileTime) errors.push(`${where}: home_won is set but game_start ${r.game_start} is after the file's generated_at`);
  });
  if (Number.isNaN(fileTime)) errors.push(`generated_at "${ledger.generated_at}" is not a real date`);
  return { errors, warnings };
}

// --- Owner corrections (#355) -------------------------------------------

export function loadCorrectionsSchema() {
  return JSON.parse(fs.readFileSync(CORRECTIONS_SCHEMA_PATH, 'utf-8'));
}

const show = (v) => JSON.stringify(v);

/**
 * Validate a parsed corrections file. Returns { errors, corrections } where
 * `corrections` holds only the entries that passed (in file order), so a bad
 * entry is reported but never applied.
 */
export function checkCorrections(file, { sport, schema = loadCorrectionsSchema() } = {}) {
  const errors = validateAgainstSchema(file, schema).map((e) => `corrections schema: ${e.path} ${e.message}`);
  if (errors.length) return { errors, corrections: [] };
  if (sport && file.sport !== sport) errors.push(`corrections file sport is "${file.sport}" but it belongs to ${sport}/`);
  const corrections = [];
  file.corrections.forEach((c, i) => {
    const where = `corrections[${i}] (${c.game_id}, ${c.kind})`;
    const changes = Object.entries(c.changes || {});
    const bad = [];
    if (c.action === 'edit' && !changes.length) bad.push('an edit must list at least one changed field');
    if (c.action === 'withdraw' && changes.length) bad.push('a withdrawal must not list changes (the row is removed)');
    if (c.action === 'edit' && c.kind === 'genuine') {
      const frozen = changes.map(([f]) => f).filter((f) => FROZEN_GENUINE_FIELDS.includes(f));
      if (frozen.length) bad.push(`correction refused: it changes ${frozen.join(' and ')} on a genuine row; a genuine forecast can only be withdrawn`);
    }
    for (const [f, { old, new: now }] of changes) {
      if (Object.is(old, now)) bad.push(`${f}: old and new are the same (${show(old)})`);
    }
    if (c.changes?.game_id && c.changes.game_id.old !== c.game_id) bad.push(`changes.game_id.old ${show(c.changes.game_id.old)} does not match game_id ${show(c.game_id)}`);
    if (c.changes?.kind) {
      if (c.changes.kind.old !== c.kind) bad.push(`changes.kind.old ${show(c.changes.kind.old)} does not match kind ${show(c.kind)}`);
      if (c.changes.kind.new === 'genuine') bad.push('correction refused: a backtest row can never become genuine');
    }
    if (bad.length) errors.push(...bad.map((b) => `${where}: ${b}`));
    else corrections.push(c);
  });
  return { errors, corrections };
}

/**
 * Read <sportDir>/data/forecast_ledger_corrections.json. A missing file means
 * no corrections. Returns { present, errors, corrections }.
 */
export function loadCorrections(sportDir, { sport, schema = loadCorrectionsSchema() } = {}) {
  const file = path.join(sportDir, CORRECTIONS_REL_PATH);
  if (!fs.existsSync(file)) return { present: false, errors: [], corrections: [] };
  let parsed;
  try {
    parsed = readJson(file);
  } catch (e) {
    return { present: true, errors: [`corrections file is not valid JSON: ${e.message}`], corrections: [] };
  }
  return { present: true, ...checkCorrections(parsed, { sport, schema }) };
}

/** Number of withdrawn rows (for the track record page, #299). */
export const countWithdrawn = (corrections) => corrections.filter((c) => c.action === 'withdraw').length;

function describeCorrection(c, label) {
  const what = c.action === 'withdraw'
    ? 'withdrawn'
    : `edited ${Object.entries(c.changes).map(([f, v]) => `${f}: ${show(v.old)} -> ${show(v.new)}`).join('; ')}`;
  return `${label} ${what} (reason: ${c.reason}; approved by ${c.approved_by} on ${c.date})`;
}

// --- Append-only comparison ----------------------------------------------

const POSTPONE_FIELDS = new Set(['game_start', 'game_date']);

/**
 * Append-only check of `current` against an earlier version `previous`,
 * honoring owner corrections (applied in file order, so later entries may
 * build on earlier ones). Returns { errors, warnings, applied }, where
 * `applied` describes each correction that excused a change.
 */
export function compareWithPrevious(previous, current, corrections = []) {
  const errors = [];
  const warnings = [];
  const applied = [];
  const curByKey = new Map(current.rows.map((r) => [rowKey(r), r]));
  for (const old of previous.rows || []) {
    const label = `(${old.game_id}, ${old.kind})`;
    let expected = old;
    let withdrawal = null;
    const usedHere = [];
    for (const c of corrections) {
      if (c.game_id !== expected.game_id || c.kind !== expected.kind) continue;
      if (c.action === 'withdraw') { withdrawal = c; break; }
      const changes = Object.entries(c.changes);
      if (!changes.every(([f, v]) => Object.is(expected[f], v.old))) continue; // already applied, or stale
      expected = { ...expected };
      for (const [f, v] of changes) expected[f] = v.new;
      usedHere.push(c);
    }
    if (withdrawal) {
      applied.push(`correction applied: ${describeCorrection(withdrawal, label)}`);
      continue;
    }
    const now = curByKey.get(rowKey(expected));
    if (!now) {
      errors.push(`removed row: ${label} was in the deployed ledger and is gone (no withdraw entry in the corrections file)`);
      continue;
    }
    const changed = [];
    let postponed = false;
    for (const f of new Set([...Object.keys(expected), ...Object.keys(now)])) {
      if (Object.is(expected[f], now[f])) continue;
      if (f === 'home_won' && expected[f] === null && typeof now[f] === 'boolean') continue;
      if (POSTPONE_FIELDS.has(f)) { postponed = true; continue; }
      changed.push(`${f}: ${show(expected[f])} -> ${show(now[f])}`);
    }
    if (postponed) {
      // Contract: update game_start only if the forecast still precedes it.
      const stillBefore = Date.parse(now.forecast_generated_at) < Date.parse(now.game_start);
      if (expected.home_won !== null) {
        changed.push(`game_start/game_date moved on a final game (${expected.game_start} -> ${now.game_start})`);
      } else if (!stillBefore) {
        changed.push(`game_start moved to ${now.game_start}, which is not after forecast_generated_at ${now.forecast_generated_at}`);
      } else {
        warnings.push(`postponed: ${label} game_start ${expected.game_start} -> ${now.game_start}; flag it in the PR`);
      }
    }
    if (changed.length) {
      errors.push(`edited row: ${label} changed after it was deployed: ${changed.join('; ')} (no matching entry in the corrections file)`);
    } else {
      for (const c of usedHere) applied.push(`correction applied: ${describeCorrection(c, label)}`);
    }
  }
  return { errors, warnings, applied };
}

// --- Loading earlier versions ----------------------------------------------

/**
 * Build a loader for the deployed ledger on the live site. Returns async (sport) =>
 * { status: 'found', ledger } | { status: 'none' } | { status: 'unknown', reason }.
 */
export function makePreviousLoader(base = process.env.FORECAST_LEDGER_PREVIOUS_BASE || DEFAULT_PREVIOUS_BASE, fetchImpl = globalThis.fetch) {
  if (base === 'none') return async () => ({ status: 'unknown', reason: 'FORECAST_LEDGER_PREVIOUS_BASE=none' });
  if (/^https?:\/\//i.test(base)) {
    return async (sport) => {
      const url = `${base.replace(/\/+$/, '')}/${sport}/data/forecast_ledger.json`;
      let res;
      try {
        res = await fetchImpl(url, { signal: AbortSignal.timeout(20000) });
      } catch (e) {
        return { status: 'unknown', reason: `${url}: ${e.message}` };
      }
      if (res.status === 404) return { status: 'none' };
      if (!res.ok) return { status: 'unknown', reason: `${url}: HTTP ${res.status}` };
      try {
        return { status: 'found', ledger: JSON.parse((await res.text()).replace(/^﻿/, '')) };
      } catch (e) {
        return { status: 'unknown', reason: `${url}: deployed file is not JSON (${e.message})` };
      }
    };
  }
  return async (sport) => {
    const file = path.join(base, sport, 'data', 'forecast_ledger.json');
    if (!fs.existsSync(file)) return { status: 'none' };
    try {
      return { status: 'found', ledger: readJson(file) };
    } catch (e) {
      return { status: 'unknown', reason: `${file}: ${e.message}` };
    }
  };
}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, 'utf-8').replace(/^﻿/, ''));
}

/**
 * Build a loader for earlier versions of the ledger in git (#356). Returns
 * async (sport, sportDir) =>
 *   { status: 'found', versions: [{ rev, ledger }], skipped: [string] }
 *   | { status: 'none' }               (history readable; no earlier ledger)
 *   | { status: 'unknown', reason }    (not a checkout, or no earlier commit)
 * Reads the ledger at HEAD, HEAD~1, ... HEAD~depth (first parents), one entry
 * per distinct content. The comparison counts as run only if there is an
 * earlier commit or the working file differs from HEAD; a depth-1 clone whose
 * file equals HEAD proves nothing.
 */
export function makeGitLoader(depth = Number(process.env.FORECAST_LEDGER_GIT_DEPTH) || DEFAULT_GIT_DEPTH) {
  return async (sport, sportDir) => {
    const run = (args, opts = {}) => execFileSync('git', ['-C', sportDir, ...args], { stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 512 * 1024 * 1024, ...opts });
    const ok = (args) => { try { run(args); return true; } catch { return false; } };
    if (!fs.existsSync(sportDir)) return { status: 'unknown', reason: `${sportDir} does not exist` };
    let prefix;
    try {
      prefix = run(['rev-parse', '--show-prefix'], { encoding: 'utf-8' }).trim();
    } catch (e) {
      return { status: 'unknown', reason: `git history unavailable at ${sportDir} (${String(e.stderr || e.message).trim().split('\n')[0]})` };
    }
    if (!ok(['rev-parse', '--verify', '-q', 'HEAD^{commit}'])) return { status: 'unknown', reason: 'git checkout has no commits' };
    const rel = prefix + posix(LEDGER_REL_PATH);
    const hasParent = ok(['rev-parse', '--verify', '-q', 'HEAD~1^{commit}']);
    const workingDiffers = !ok(['diff', '--quiet', 'HEAD', '--', posix(LEDGER_REL_PATH)]);
    if (!hasParent && !workingDiffers) {
      return { status: 'unknown', reason: 'no commit before HEAD in this checkout (shallow clone? fetch more history)' };
    }
    const blobs = new Map(); // blob id -> newest rev holding it
    for (let k = 0; k <= depth; k++) {
      const rev = k === 0 ? 'HEAD' : `HEAD~${k}`;
      if (!ok(['rev-parse', '--verify', '-q', `${rev}^{commit}`])) break; // history ends (or shallow boundary)
      let blob;
      try {
        blob = run(['rev-parse', '--verify', '-q', `${rev}:${rel}`], { encoding: 'utf-8' }).trim();
      } catch {
        continue; // no ledger at this commit
      }
      if (!blobs.has(blob)) blobs.set(blob, rev);
    }
    const versions = [];
    const skipped = [];
    for (const [blob, rev] of blobs) {
      try {
        versions.push({ rev, ledger: JSON.parse(run(['cat-file', 'blob', blob], { encoding: 'utf-8' }).replace(/^﻿/, '')) });
      } catch (e) {
        skipped.push(`git ${rev}: ledger is not JSON (${e.message.split('\n')[0]})`);
      }
    }
    if (!versions.length && !skipped.length) return { status: 'none' };
    return { status: 'found', versions, skipped };
  };
}

// --- Season rollover -------------------------------------------------------

/** Archive path for a finished season, relative to the sport folder. */
export function archiveRelPath(season) {
  return path.join('data', 'forecast_ledger_archive', `forecast_ledger_${season}.json`);
}

/**
 * Owner decision (2026-12-09): one season per published file; a finished
 * season moves to <sport>/data/forecast_ledger_archive/forecast_ledger_<season>.json.
 *
 * Returns null when the season did not change (the normal append-only check
 * applies). Otherwise returns { errors, warnings, applied }:
 *  - the season may never go backwards;
 *  - on a new season, the deployed ledger's rows are checked append-only
 *    against the committed archive for that season instead of the new file.
 * Season labels ("2026", "2026-27") sort correctly as strings.
 * `sportDir` defaults to <rootDir>/<sport>; corrections apply to the archive.
 */
export function seasonRollover(previous, current, rootDir, sport, schema = loadLedgerSchema(), { sportDir = path.join(rootDir, sport), corrections = [] } = {}) {
  if (previous.season === current.season) return null;
  if (String(current.season) < String(previous.season)) {
    return { errors: [`season went backwards: deployed ${previous.season}, now ${current.season}`], warnings: [], applied: [] };
  }
  const rel = archiveRelPath(previous.season);
  const shown = `${sport}/${posix(rel)}`;
  const file = path.join(sportDir, rel);
  if (!fs.existsSync(file)) {
    return { errors: [`season rollover ${previous.season} -> ${current.season}: archive ${shown} is missing, so the deployed rows would be lost`], warnings: [], applied: [] };
  }
  let archive;
  try {
    archive = readJson(file);
  } catch (e) {
    return { errors: [`archive ${shown}: not valid JSON: ${e.message}`], warnings: [], applied: [] };
  }
  const content = checkLedgerContent(archive, { sport, schema });
  const errors = content.errors.map((e) => `archive ${shown}: ${e}`);
  const warnings = [...content.warnings, `season rollover ${previous.season} -> ${current.season}: deployed rows checked against ${shown}`];
  const applied = [];
  if (!errors.length) {
    if (archive.season !== previous.season) errors.push(`archive ${shown}: season is ${archive.season}, expected ${previous.season}`);
    const cmp = compareWithPrevious(previous, archive, corrections);
    errors.push(...cmp.errors.map((e) => `archive ${shown}: ${e}`));
    warnings.push(...cmp.warnings);
    applied.push(...cmp.applied);
  }
  return { errors, warnings, applied };
}

// --- Gate entry point ----------------------------------------------------

/** Collect messages from several comparisons, listing every source once per message. */
function collector() {
  const seen = new Map();
  return {
    add(msgs, source) {
      for (const m of msgs) {
        if (!seen.has(m)) seen.set(m, []);
        if (!seen.get(m).includes(source)) seen.get(m).push(source);
      }
    },
    list: (withSource = true) => [...seen].map(([m, s]) => (withSource ? `${m} [vs ${s.join(', ')}]` : m)),
  };
}

/**
 * Check one sport's ledger in `sportDir` (the aggregator's <root>/<sport>, or
 * a sport repo root). Returns { sport, status, errors, warnings, corrections,
 * withdrawn } where status is 'ok' | 'missing' | 'failed', `corrections`
 * lists each correction applied and `withdrawn` counts withdrawn rows.
 */
export async function checkSportLedger(sport, sportDir, {
  loadPrevious = makePreviousLoader(),
  loadGit = makeGitLoader(),
  schema = loadLedgerSchema(),
  correctionsSchema = loadCorrectionsSchema(),
} = {}) {
  const file = path.join(sportDir, LEDGER_REL_PATH);
  const shownFile = `${sport}/${posix(LEDGER_REL_PATH)}`;
  const errors = [];
  const warnings = [];
  const corr = loadCorrections(sportDir, { sport, schema: correctionsSchema });
  errors.push(...corr.errors.map((e) => `${sport}/${posix(CORRECTIONS_REL_PATH)}: ${e}`));
  const { corrections } = corr;
  const withdrawn = countWithdrawn(corrections);
  const result = (status, extra = {}) => ({ sport, status: errors.length ? 'failed' : status, errors, warnings, corrections: [], withdrawn, ...extra });

  const live = await loadPrevious(sport);
  const git = await loadGit(sport, sportDir);
  const earlier = [];
  if (live.status === 'found') earlier.push({ source: 'live site', ledger: live.ledger });
  if (git.status === 'found') {
    for (const v of git.versions) earlier.push({ source: `git ${v.rev}`, ledger: v.ledger });
    warnings.push(...(git.skipped || []));
  }
  const neither = live.status === 'unknown' && git.status === 'unknown';
  const unreadable = `the deployed ledger could not be read (${live.reason}) and git history is unavailable (${git.reason})`;

  if (!fs.existsSync(file)) {
    if (earlier.length) errors.push(`removed ledger: ${shownFile} is missing but a ledger is deployed (found in: ${earlier.map((e) => e.source).join(', ')})`);
    else if (neither) errors.push(`no ledger at ${shownFile}, and whether one was deployed is unknown: ${unreadable}`);
    else warnings.push(`no ledger yet at ${shownFile}`);
    return result('missing');
  }
  let ledger;
  try {
    ledger = readJson(file);
  } catch (e) {
    errors.push(`not valid JSON: ${e.message}`);
    return result('failed');
  }
  const content = checkLedgerContent(ledger, { sport, schema });
  errors.push(...content.errors);
  warnings.push(...content.warnings);
  if (!Array.isArray(ledger.rows)) return result('failed');

  const withdrawnKeys = new Set(corrections.filter((c) => c.action === 'withdraw').map(rowKey));
  for (const r of ledger.rows) {
    if (withdrawnKeys.has(rowKey(r))) errors.push(`withdrawn row: (${r.game_id}, ${r.kind}) is withdrawn in the corrections file but is in the ledger`);
  }

  if (neither) {
    errors.push(`append-only check could not run: ${unreadable}`);
    return result('failed');
  }
  if (live.status === 'unknown') warnings.push(`live-site comparison skipped (${live.reason}); the git comparison ran`);
  if (git.status === 'unknown') warnings.push(`git comparison skipped (${git.reason}); the live-site comparison ran`);

  const errs = collector();
  const warns = collector();
  const applied = collector();
  for (const { source, ledger: prev } of earlier) {
    if (!Array.isArray(prev.rows)) continue;
    const cmp = seasonRollover(prev, ledger, path.dirname(sportDir), sport, schema, { sportDir, corrections })
      || compareWithPrevious(prev, ledger, corrections);
    errs.add(cmp.errors, source);
    warns.add(cmp.warnings, source);
    applied.add(cmp.applied, source);
  }
  errors.push(...errs.list());
  warnings.push(...warns.list());
  return result('ok', { corrections: applied.list(false) });
}

/**
 * Check every sport's ledger. Each sport lives at <rootDir>/<sport> unless
 * `sportDirs` names its folder (a sport repo checkout, #357).
 * Returns { blocked, sports: [{ sport, status, errors, warnings, corrections, withdrawn }] }.
 */
export async function checkForecastLedgers(rootDir, {
  loadPrevious = makePreviousLoader(),
  loadGit = makeGitLoader(),
  sports = LEDGER_SPORTS,
  sportDirs = {},
} = {}) {
  const schema = loadLedgerSchema();
  const correctionsSchema = loadCorrectionsSchema();
  const results = [];
  for (const sport of sports) {
    const sportDir = sportDirs[sport] || path.join(rootDir, sport);
    results.push(await checkSportLedger(sport, sportDir, { loadPrevious, loadGit, schema, correctionsSchema }));
  }
  return { blocked: results.some((r) => r.status === 'failed'), sports: results };
}

/**
 * Parse the command line: `[rootDir]` or `--sport <sport> --repo <dir>`.
 * Returns { rootDir, sports, sportDirs } or { error }.
 */
export function parseArgs(argv, cwd = process.cwd()) {
  const opts = {};
  const positional = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--sport' || a === '--repo') {
      if (argv[i + 1] === undefined) return { error: `${a} needs a value` };
      opts[a.slice(2)] = argv[++i];
    } else if (a.startsWith('--')) {
      return { error: `unknown option ${a}` };
    } else positional.push(a);
  }
  if (opts.sport || opts.repo) {
    if (!opts.sport || !opts.repo) return { error: '--sport and --repo go together' };
    if (!LEDGER_SPORTS.includes(opts.sport)) return { error: `--sport must be one of ${LEDGER_SPORTS.join(', ')}` };
    if (positional.length) return { error: 'give either a root folder or --sport/--repo, not both' };
    const repo = path.resolve(cwd, opts.repo);
    return { rootDir: path.dirname(repo), sports: [opts.sport], sportDirs: { [opts.sport]: repo } };
  }
  if (positional.length > 1) return { error: 'at most one root folder' };
  return { rootDir: path.resolve(cwd, positional[0] || '.'), sports: LEDGER_SPORTS, sportDirs: {} };
}

// Standalone:
//   node scripts/forecast_ledger_check.mjs [rootDir]
//   node scripts/forecast_ledger_check.mjs --sport nba --repo <sport-repo-root>
const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  const args = parseArgs(process.argv.slice(2));
  if (args.error) {
    console.error(`forecast_ledger_check: ${args.error}\nusage: node scripts/forecast_ledger_check.mjs [rootDir]\n       node scripts/forecast_ledger_check.mjs --sport <mlb|nba|nfl|wnba> --repo <sport-repo-root>`);
    process.exitCode = 2;
  } else {
    const res = await checkForecastLedgers(args.rootDir, { sports: args.sports, sportDirs: args.sportDirs });
    for (const s of res.sports) {
      console.log(`${s.status.toUpperCase()} ${s.sport} (withdrawn rows: ${s.withdrawn})`);
      for (const c of s.corrections) console.log(`  ${c}`);
      for (const e of s.errors) console.log(`  error: ${e}`);
      for (const w of s.warnings) console.log(`  warn: ${w}`);
    }
    process.exitCode = res.blocked ? 1 : 0;
  }
}
