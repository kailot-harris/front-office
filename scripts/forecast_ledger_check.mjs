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
 *   c. Append-only against the previously deployed ledger: no row has
 *      disappeared and no row has changed, except home_won going from null to
 *      true/false, and a postponed game's game_start/game_date moving while
 *      the forecast still precedes the new start (allowed, but warned).
 *
 * A new season is allowed only with an archive of the deployed season (see
 * seasonRollover). A sport with no ledger warns and passes.
 * A sport whose ledger was deployed before but is now missing fails.
 * A previous ledger that answers 404 means "no previous ledger".
 * Any other failure to read the previous ledger (network down, 5xx) warns:
 * the append-only part cannot run, the rest of the check still does.
 *
 * The previous ledger is read from FORECAST_LEDGER_PREVIOUS_BASE (default:
 * the live site). It may be an http(s) URL or a local folder laid out as
 * <base>/<sport>/data/forecast_ledger.json. Set it to "none" to skip the
 * append-only comparison. Tests pass their own loader and never touch the
 * network.
 *
 * Plain Node 22, no dependencies: validateAgainstSchema() supports only the
 * JSON Schema keywords the ledger schema uses and throws on any other, so the
 * schema cannot silently grow a rule that nothing enforces.
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
export const LEDGER_SCHEMA_PATH = path.join(HERE, '..', 'schemas', 'forecast_ledger.schema.json');
export const LEDGER_SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const LEDGER_REL_PATH = path.join('web', 'public', 'data', 'forecast_ledger.json');
export const DEFAULT_PREVIOUS_BASE = 'https://kailot-harris.github.io/front-office';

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

const POSTPONE_FIELDS = new Set(['game_start', 'game_date']);

/**
 * Append-only check of `current` against the previously deployed `previous`.
 * Returns { errors, warnings }.
 */
export function compareWithPrevious(previous, current) {
  const errors = [];
  const warnings = [];
  const curByKey = new Map(current.rows.map((r) => [rowKey(r), r]));
  for (const old of previous.rows || []) {
    const key = rowKey(old);
    const now = curByKey.get(key);
    const label = `(${old.game_id}, ${old.kind})`;
    if (!now) {
      errors.push(`removed row: ${label} was in the deployed ledger and is gone`);
      continue;
    }
    const changed = [];
    let postponed = false;
    for (const f of new Set([...Object.keys(old), ...Object.keys(now)])) {
      if (Object.is(old[f], now[f])) continue;
      if (f === 'home_won' && old[f] === null && typeof now[f] === 'boolean') continue;
      if (POSTPONE_FIELDS.has(f)) { postponed = true; continue; }
      changed.push(`${f}: ${JSON.stringify(old[f])} -> ${JSON.stringify(now[f])}`);
    }
    if (postponed) {
      // Contract: update game_start only if the forecast still precedes it.
      const stillBefore = Date.parse(now.forecast_generated_at) < Date.parse(now.game_start);
      if (old.home_won !== null) {
        changed.push(`game_start/game_date moved on a final game (${old.game_start} -> ${now.game_start})`);
      } else if (!stillBefore) {
        changed.push(`game_start moved to ${now.game_start}, which is not after forecast_generated_at ${now.forecast_generated_at}`);
      } else {
        warnings.push(`postponed: ${label} game_start ${old.game_start} -> ${now.game_start}; flag it in the PR`);
      }
    }
    if (changed.length) errors.push(`edited row: ${label} changed after it was deployed: ${changed.join('; ')}`);
  }
  return { errors, warnings };
}

// --- Loading the previously deployed ledger ----------------------------

/**
 * Build a loader for the deployed ledger. Returns async (sport) =>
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
 * applies). Otherwise returns { errors, warnings }:
 *  - the season may never go backwards;
 *  - on a new season, the deployed ledger's rows are checked append-only
 *    against the committed archive for that season instead of the new file.
 * Season labels ("2026", "2026-27") sort correctly as strings.
 */
export function seasonRollover(previous, current, rootDir, sport, schema = loadLedgerSchema()) {
  if (previous.season === current.season) return null;
  if (String(current.season) < String(previous.season)) {
    return { errors: [`season went backwards: deployed ${previous.season}, now ${current.season}`], warnings: [] };
  }
  const rel = archiveRelPath(previous.season);
  const shown = `${sport}/${rel.split(path.sep).join('/')}`;
  const file = path.join(rootDir, sport, rel);
  if (!fs.existsSync(file)) {
    return { errors: [`season rollover ${previous.season} -> ${current.season}: archive ${shown} is missing, so the deployed rows would be lost`], warnings: [] };
  }
  let archive;
  try {
    archive = readJson(file);
  } catch (e) {
    return { errors: [`archive ${shown}: not valid JSON: ${e.message}`], warnings: [] };
  }
  const content = checkLedgerContent(archive, { sport, schema });
  const errors = content.errors.map((e) => `archive ${shown}: ${e}`);
  const warnings = [...content.warnings, `season rollover ${previous.season} -> ${current.season}: deployed rows checked against ${shown}`];
  if (!errors.length) {
    if (archive.season !== previous.season) errors.push(`archive ${shown}: season is ${archive.season}, expected ${previous.season}`);
    const cmp = compareWithPrevious(previous, archive);
    errors.push(...cmp.errors.map((e) => `archive ${shown}: ${e}`));
    warnings.push(...cmp.warnings);
  }
  return { errors, warnings };
}

// --- Gate entry point ----------------------------------------------------

/**
 * Check every sport's ledger under rootDir.
 * Returns { blocked, sports: [{ sport, status, errors, warnings }] } where
 * status is 'ok' | 'missing' | 'failed'.
 */
export async function checkForecastLedgers(rootDir, { loadPrevious = makePreviousLoader(), sports = LEDGER_SPORTS } = {}) {
  const schema = loadLedgerSchema();
  const results = [];
  for (const sport of sports) {
    const file = path.join(rootDir, sport, LEDGER_REL_PATH);
    const errors = [];
    const warnings = [];
    const prev = await loadPrevious(sport);
    if (!fs.existsSync(file)) {
      if (prev.status === 'found') {
        errors.push(`removed ledger: ${sport}/${LEDGER_REL_PATH.split(path.sep).join('/')} is missing but a ledger is deployed`);
      } else {
        warnings.push(`no ledger yet at ${sport}/${LEDGER_REL_PATH.split(path.sep).join('/')}`);
      }
      results.push({ sport, status: errors.length ? 'failed' : 'missing', errors, warnings });
      continue;
    }
    let ledger;
    try {
      ledger = readJson(file);
    } catch (e) {
      results.push({ sport, status: 'failed', errors: [`not valid JSON: ${e.message}`], warnings });
      continue;
    }
    const content = checkLedgerContent(ledger, { sport, schema });
    errors.push(...content.errors);
    warnings.push(...content.warnings);
    if (prev.status === 'found' && Array.isArray(ledger.rows)) {
      const roll = seasonRollover(prev.ledger, ledger, rootDir, sport, schema);
      const cmp = roll || compareWithPrevious(prev.ledger, ledger);
      errors.push(...cmp.errors);
      warnings.push(...cmp.warnings);
    } else if (prev.status === 'unknown') {
      warnings.push(`append-only check skipped: could not read the deployed ledger (${prev.reason})`);
    }
    results.push({ sport, status: errors.length ? 'failed' : 'ok', errors, warnings });
  }
  return { blocked: results.some((r) => r.status === 'failed'), sports: results };
}

// Standalone: node scripts/forecast_ledger_check.mjs [rootDir]
const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  const res = await checkForecastLedgers(path.resolve(process.argv[2] || process.cwd()));
  for (const s of res.sports) {
    console.log(`${s.status.toUpperCase()} ${s.sport}`);
    for (const e of s.errors) console.log(`  error: ${e}`);
    for (const w of s.warnings) console.log(`  warn: ${w}`);
  }
  process.exitCode = res.blocked ? 1 : 0;
}
