#!/usr/bin/env node
/**
 * standard_scores_check.mjs
 *
 * Gate 7 of scripts/predeploy_gate.mjs (front-office#381, ZS-2.0): checks the
 * `standard_scores` metadata block and the new percentile / z-score fields
 * defined by the ZS-1 convention (docs/zscore-convention.md, section 3.6,
 * front-office#344).
 *
 * Every published JSON under <sport>/web/public/data/** (recursive) that
 * carries a `standard_scores` object is checked; files without one are
 * skipped, so files published before the convention pass untouched. The
 * block may sit at the top level or inside the file (one block per file);
 * its stats govern the new fields anywhere in that file.
 *
 *   - the block validates against schemas/standard_scores.schema.json;
 *   - key names: snake_case rows `<key>_percentile_league`, `<key>_z_league`,
 *     `<key>_percentile_position`, `<key>_z_position`; camelCase rows
 *     `<key>PercentileLeague`, `<key>ZLeague`, ...; nested objects with a
 *     `value` get siblings `percentile_league`, `z_league`, ... Misspelt
 *     forms (`pctl`, `zscore` + peer, peer suffixes other than league or
 *     position, mixed case styles, `pct` / `_p<n>` on a listed stat) fail.
 *     Existing `*_zscore` keys are legacy and are not touched;
 *   - every new field belongs to a stat listed in `standard_scores.stats`;
 *   - percentile: null, or a number strictly between 0 and 100, 1 dp at most;
 *   - z: null, or a finite number, 2 dp at most;
 *   - reliability rule (owner, 2026-12-09): non-null only when the stat's
 *     status is `ranked`. `wpa_total` alone may also be `early_read` (owner,
 *     2026-12-31; docs/zscore-convention.md section 8);
 *   - a peer group with fewer than 10 qualified members publishes null
 *     (league: `peer_groups.league`; position: the row's group in
 *     `peer_groups.position`, read from the nearest `position_group` / `positionGroup`,
 *     `peer_group`, `position` or `pos` field that names a listed group).
 *
 * Plain Node 22, no dependencies.
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/** Stats whose early reads may carry percentiles and z-scores (docs/zscore-convention.md section 8). */
const EARLY_READ_SCORED_STATS = new Set(['wpa_total']);

const HERE = path.dirname(fileURLToPath(import.meta.url));
export const SCHEMA_PATH = path.join(HERE, '..', 'schemas', 'standard_scores.schema.json');
export const STANDARD_SCORES_SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const DATA_REL_DIR = ['web', 'public', 'data'];
export const BLOCK_KEY = 'standard_scores';
/** A file named <name>.standard_scores.json carries the block for <name>.json. */
export const SIDECAR_SUFFIX = '.standard_scores.json';
const SIDECAR_DATA_KEY = 'sidecar_target';
/** Convention 3.4 (owner decision 7): smaller peer groups publish null. */
export const MIN_PEER_GROUP = 10;
const SKIP_DIR_NAMES = new Set(['node_modules', '.git', '.next', 'out', 'renv', '.venv', 'dist', 'build']);

// --- Minimal JSON Schema validator ------------------------------------
// Same approach as scripts/wpa_check.mjs, plus additionalProperties as a
// schema, propertyNames and minProperties (needed for the stats map).

const SUPPORTED_KEYWORDS = new Set([
  '$schema', '$id', '$defs', '$ref', 'title', 'description',
  'type', 'const', 'enum', 'required', 'properties', 'additionalProperties',
  'propertyNames', 'minProperties',
  'items', 'minItems', 'maxItems', 'minLength', 'pattern',
  'minimum', 'maximum', 'exclusiveMinimum', 'exclusiveMaximum',
]);

function jsonType(v) {
  if (v === null) return 'null';
  if (Array.isArray(v)) return 'array';
  if (Number.isInteger(v)) return 'integer';
  return typeof v;
}

function typeMatches(v, t) {
  const actual = jsonType(v);
  if (t === 'number') return actual === 'number' || actual === 'integer';
  return actual === t;
}

/**
 * Validate `value` against `schema`. Throws on any keyword it does not
 * implement, so a schema cannot grow a rule that nothing enforces.
 * Returns [{ path, message }].
 */
export function validateAgainstSchema(value, schema, at = '$', root = schema) {
  for (const k of Object.keys(schema)) {
    if (!SUPPORTED_KEYWORDS.has(k)) throw new Error(`standard_scores validator: unsupported schema keyword "${k}" at ${at}`);
  }
  if (schema.$ref !== undefined) {
    const m = /^#\/\$defs\/([A-Za-z0-9_]+)$/.exec(schema.$ref);
    if (!m || !root.$defs || !root.$defs[m[1]]) throw new Error(`standard_scores validator: unresolvable $ref "${schema.$ref}" at ${at}`);
    return validateAgainstSchema(value, root.$defs[m[1]], at, root);
  }
  const errors = [];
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
    if (schema.minProperties !== undefined && Object.keys(value).length < schema.minProperties) err(`must have at least ${schema.minProperties} key(s)`);
    for (const [k, child] of Object.entries(value)) {
      if (schema.propertyNames) {
        for (const e of validateAgainstSchema(k, schema.propertyNames, `${at}.${k}`, root)) err(`key name ${e.message}`, e.path);
      }
      if (props[k]) errors.push(...validateAgainstSchema(child, props[k], `${at}.${k}`, root));
      else if (schema.additionalProperties === false) err(`unexpected key "${k}"`, `${at}.${k}`);
      else if (schema.additionalProperties && typeof schema.additionalProperties === 'object') {
        errors.push(...validateAgainstSchema(child, schema.additionalProperties, `${at}.${k}`, root));
      }
    }
  }
  if (Array.isArray(value)) {
    if (schema.minItems !== undefined && value.length < schema.minItems) err(`must have at least ${schema.minItems} item(s)`);
    if (schema.maxItems !== undefined && value.length > schema.maxItems) err(`must have at most ${schema.maxItems} item(s)`);
    if (schema.items) value.forEach((item, i) => errors.push(...validateAgainstSchema(item, schema.items, `${at}[${i}]`, root)));
  }
  return errors;
}

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf-8').replace(/^﻿/, ''));
export const loadSchema = () => readJson(SCHEMA_PATH);

// --- Key names -------------------------------------------------------------

/** snake_case flat row: <key>_percentile_league etc. */
const SNAKE_RE = /^([a-z][a-z0-9]*(?:_[a-z0-9]+)*)_(percentile|z)_(league|position)$/;
/** camelCase flat row: <key>PercentileLeague etc. (no underscores). */
const CAMEL_RE = /^([a-z][A-Za-z0-9]*?)(Percentile|Z)(League|Position)$/;
/** Sibling of `value` in a nested object. */
const NESTED_RE = /^(percentile|z)_(league|position)$/;

const SCORE_WORDS = new Set(['percentile', 'z']);
const PEER_WORDS = new Set(['league', 'position']);
/** Peer-like suffixes that are not allowed (convention: league or position only). */
const OTHER_PEER_WORDS = new Set([
  'team', 'teams', 'conference', 'conf', 'division', 'div', 'pos', 'positions',
  'group', 'peer', 'peers', 'all', 'overall', 'global', 'lg', 'season', 'role',
]);
/** Score spellings the convention never allows in new keys. */
const ALWAYS_WRONG_SCORE_WORDS = new Set(['pctl', 'pctile', 'percentiles', 'zscore', 'zscores', 'zs']);

const tokenize = (key) => key.replace(/([a-z0-9])([A-Z])/g, '$1_$2').replace(/([A-Z])([A-Z][a-z])/g, '$1_$2').split(/[^A-Za-z0-9]+/).filter(Boolean).map((t) => t.toLowerCase());
const normalizeKey = (key) => key.toLowerCase().replace(/[^a-z0-9]/g, '');

/**
 * Classify one object key. Returns
 *   { kind: 'field', score, peer, base }  a well-formed flat new field,
 *   { kind: 'nested', score, peer }       a well-formed nested sibling,
 *   { kind: 'bad', message }              a misnamed new field,
 *   null                                  not a new-style field.
 * `isDeclared(normalizedBase)` says whether a stat with that name is listed.
 */
export function classifyKey(key, { hasValueSibling = false, isDeclared = () => false } = {}) {
  let m = NESTED_RE.exec(key);
  if (m) {
    if (!hasValueSibling) return { kind: 'bad', message: `"${key}" is the nested form and must sit beside a "value" key; on a flat row use <key>_${m[1]}_${m[2]}` };
    return { kind: 'nested', score: m[1], peer: m[2] };
  }
  m = SNAKE_RE.exec(key);
  if (m) return { kind: 'field', score: m[2], peer: m[3], base: m[1] };
  m = CAMEL_RE.exec(key);
  if (m) return { kind: 'field', score: m[2].toLowerCase(), peer: m[3].toLowerCase(), base: m[1] };

  const toks = tokenize(key);
  if (toks.length < 2) return null;
  const [a, b] = toks.slice(-2);
  const baseNorm = toks.slice(0, -2).join('');
  if (SCORE_WORDS.has(a) && PEER_WORDS.has(b)) {
    return { kind: 'bad', message: `"${key}" mixes case styles; use <key>_${a}_${b} in snake_case files or <key>${a === 'z' ? 'Z' : 'Percentile'}${b[0].toUpperCase()}${b.slice(1)} in camelCase files` };
  }
  if (SCORE_WORDS.has(a) && OTHER_PEER_WORDS.has(b)) {
    return { kind: 'bad', message: `"${key}" has peer suffix "${b}"; the peer suffix is league or position, nothing else` };
  }
  if (PEER_WORDS.has(b) && ALWAYS_WRONG_SCORE_WORDS.has(a)) {
    return { kind: 'bad', message: `"${key}" spells the score as "${a}"; new keys spell out percentile or z` };
  }
  if (PEER_WORDS.has(b) && (a === 'pct' || /^p[0-9]+$/.test(a)) && isDeclared(baseNorm)) {
    return { kind: 'bad', message: `"${key}" uses "${a}" on a listed stat; new keys spell out percentile or z (pct and _p<n> mean other things)` };
  }
  if (PEER_WORDS.has(a) && SCORE_WORDS.has(b) && isDeclared(baseNorm)) {
    return { kind: 'bad', message: `"${key}" puts the peer before the score; use <key>_${b}_${a}` };
  }
  return null;
}

// --- Values ----------------------------------------------------------------

/** True when v has at most `dp` decimals (as published). */
const hasAtMostDp = (v, dp) => Number(v.toFixed(dp)) === v;

function checkValue(v, score) {
  if (v === null) return null;
  if (typeof v !== 'number' || !Number.isFinite(v)) return `must be null or a finite number, got ${JSON.stringify(v)}`;
  if (score === 'percentile') {
    if (!(v > 0 && v < 100)) return `percentile ${v} must be strictly between 0 and 100 (mid-rank never gives 0 or 100)`;
    if (!hasAtMostDp(v, 1)) return `percentile ${v} has more than 1 decimal`;
  } else if (!hasAtMostDp(v, 2)) {
    return `z ${v} has more than 2 decimals`;
  }
  return null;
}

// --- One file --------------------------------------------------------------

const ROW_GROUP_FIELDS = ['position_group', 'positionGroup', 'peer_group', 'peerGroup', 'position', 'pos'];
const fmtPath = (segs) => '$' + segs.map((s) => (typeof s === 'number' ? `[${s}]` : `.${s}`)).join('');

/** Find every standard_scores object in a parsed document: [{ path, block }]. */
export function findBlocks(doc) {
  const found = [];
  const visit = (v, segs) => {
    if (Array.isArray(v)) { v.forEach((x, i) => visit(x, [...segs, i])); return; }
    if (!v || typeof v !== 'object') return;
    for (const [k, c] of Object.entries(v)) {
      if (k === BLOCK_KEY) found.push({ path: fmtPath([...segs, k]), block: c });
      else visit(c, [...segs, k]);
    }
  };
  visit(doc, []);
  return found;
}

/**
 * Check one parsed document. Returns { hasBlock, errors, warnings }.
 * A document without a standard_scores key returns hasBlock false and no errors.
 */
export function checkStandardScoresContent(doc, { schema = loadSchema() } = {}) {
  const errors = [];
  const warnings = [];
  const blocks = findBlocks(doc);
  if (blocks.length === 0) return { hasBlock: false, errors, warnings };
  if (blocks.length > 1) {
    errors.push(`${blocks.length} standard_scores blocks (${blocks.map((b) => b.path).join(', ')}); a file carries one`);
    return { hasBlock: true, errors, warnings };
  }
  const { path: blockPath, block } = blocks[0];
  const schemaErrors = validateAgainstSchema(block, schema, blockPath);
  if (schemaErrors.length) {
    errors.push(...schemaErrors.map((e) => `schema: ${e.path} ${e.message}`));
    return { hasBlock: true, errors, warnings };
  }

  const stats = block.stats;
  const byNorm = new Map(Object.keys(stats).map((k) => [normalizeKey(k), k]));
  const isDeclared = (norm) => norm.length > 0 && byNorm.has(norm);

  /** Row's position group: nearest ancestor naming a listed group. */
  const rowGroup = (ancestors, groups) => {
    for (let i = ancestors.length - 1; i >= 0; i--) {
      const o = ancestors[i];
      for (const f of ROW_GROUP_FIELDS) {
        if (typeof o[f] === 'string' && Object.prototype.hasOwnProperty.call(groups, o[f])) return o[f];
      }
    }
    return undefined;
  };

  const checkField = (where, statKey, score, peer, v, ancestors) => {
    const s = stats[statKey];
    const bad = checkValue(v, score);
    if (bad) { errors.push(`${where}: ${bad}`); return; }
    if (v === null) return;
    const scored = s.status === 'ranked' || (s.status === 'early_read' && EARLY_READ_SCORED_STATS.has(statKey));
    if (!scored) {
      errors.push(`${where}: is ${v} but stat "${statKey}" has status "${s.status}" (reliability rule: null unless ranked)`);
      return;
    }
    if (peer === 'league') {
      const n = s.peer_groups.league;
      if (n === undefined) errors.push(`${where}: is ${v} but stat "${statKey}" has no league peer group in peer_groups`);
      else if (n < MIN_PEER_GROUP) errors.push(`${where}: is ${v} but the league peer group of "${statKey}" has ${n} member(s), fewer than ${MIN_PEER_GROUP} (must be null)`);
      return;
    }
    const groups = s.peer_groups.position;
    if (groups === undefined) { errors.push(`${where}: is ${v} but stat "${statKey}" has no position peer group in peer_groups`); return; }
    const g = rowGroup(ancestors, groups);
    if (g !== undefined) {
      if (groups[g] < MIN_PEER_GROUP) errors.push(`${where}: is ${v} but position group ${g} of "${statKey}" has ${groups[g]} member(s), fewer than ${MIN_PEER_GROUP} (must be null)`);
    } else if (Object.values(groups).every((n) => n < MIN_PEER_GROUP)) {
      errors.push(`${where}: is ${v} but every position group of "${statKey}" has fewer than ${MIN_PEER_GROUP} members (must be null)`);
    }
  };

  const visit = (v, segs, ancestors) => {
    if (Array.isArray(v)) { v.forEach((x, i) => visit(x, [...segs, i], ancestors)); return; }
    if (!v || typeof v !== 'object') return;
    const here = [...ancestors, v];
    const hasValueSibling = Object.prototype.hasOwnProperty.call(v, 'value');
    for (const [k, c] of Object.entries(v)) {
      if (k === BLOCK_KEY) continue;
      const kSegs = [...segs, k];
      const where = fmtPath(kSegs);
      const cls = classifyKey(k, { hasValueSibling, isDeclared });
      if (cls) {
        if (cls.kind === 'bad') {
          errors.push(`${where}: key name: ${cls.message}`);
        } else if (cls.kind === 'field') {
          if (!Object.prototype.hasOwnProperty.call(stats, cls.base)) errors.push(`${where}: stat "${cls.base}" is not listed in standard_scores.stats`);
          else checkField(where, cls.base, cls.score, cls.peer, c, here);
        } else {
          // Nested sibling: the stat is the parent key, a dotted path ending
          // at the parent (ratings.ortg), or the `key` field of the object or
          // of an enclosing object.
          const names = segs.filter((s) => typeof s === 'string');
          const candidates = [];
          for (let i = names.length - 1; i >= 0; i--) candidates.push(names.slice(i).join('.'));
          // The object's own `key`, then each enclosing object's `key`
          // (leader-card rows sit under cards[key=<stat>]).
          for (let i = here.length - 1; i >= 0; i--) {
            if (typeof here[i].key === 'string' && !candidates.includes(here[i].key)) candidates.push(here[i].key);
          }
          const statKey = candidates.find((c2) => Object.prototype.hasOwnProperty.call(stats, c2));
          if (statKey === undefined) errors.push(`${where}: none of ${candidates.map((x) => `"${x}"`).join(', ') || '(no parent key)'} is listed in standard_scores.stats`);
          else checkField(where, statKey, cls.score, cls.peer, c, here);
        }
        continue;
      }
      visit(c, kSegs, here);
    }
  };
  visit(doc, [], []);
  return { hasBlock: true, errors, warnings };
}

// --- Gate entry point --------------------------------------------------------

function walk(dir, visit) {
  let entries;
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const entry of entries) {
    if (SKIP_DIR_NAMES.has(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(full, visit);
    else if (entry.isFile()) visit(full);
  }
}

/**
 * Check every sport under rootDir.
 * Returns { blocked, sports: [{ sport, status, errors, warnings, filesScanned, filesWithBlock }] }
 * where status is 'ok' (blocks found and valid) | 'none' (no file carries a
 * block) | 'failed'.
 */
export function checkStandardScoresFiles(rootDir, { sports = STANDARD_SCORES_SPORTS } = {}) {
  const schema = loadSchema();
  const results = [];
  for (const sport of sports) {
    const errors = [];
    const warnings = [];
    let filesScanned = 0;
    let filesWithBlock = 0;
    const dataDir = path.join(rootDir, sport, ...DATA_REL_DIR);
    walk(dataDir, (file) => {
      if (path.extname(file).toLowerCase() !== '.json') return;
      filesScanned++;
      const rel = path.relative(rootDir, file).split(path.sep).join('/');
      const text = fs.readFileSync(file, 'utf-8');
      // Cheap pre-filter: a file that never names the block cannot carry it.
      if (!text.includes(`"${BLOCK_KEY}"`)) return;
      let doc;
      try {
        doc = JSON.parse(text.replace(/^﻿/, ''));
      } catch (e) {
        errors.push(`${rel}: not valid JSON: ${e.message}`);
        return;
      }
      // Sidecar: <name>.standard_scores.json carries the block for
      // <name>.json in the same folder, for files whose top level is an
      // array (no place for the block without changing their shape).
      if (file.toLowerCase().endsWith(SIDECAR_SUFFIX)) {
        const target = file.slice(0, -SIDECAR_SUFFIX.length) + '.json';
        const targetRel = path.relative(rootDir, target).split(path.sep).join('/');
        if (!doc || typeof doc !== 'object' || Array.isArray(doc) || Object.keys(doc).join() !== BLOCK_KEY) {
          errors.push(`${rel}: a sidecar holds only {"${BLOCK_KEY}": {...}}`);
          return;
        }
        let targetDoc;
        try {
          targetDoc = JSON.parse(fs.readFileSync(target, 'utf-8').replace(/^﻿/, ''));
        } catch (e) {
          errors.push(`${rel}: sidecar target ${targetRel} is missing or not valid JSON: ${e.message}`);
          return;
        }
        doc = { [BLOCK_KEY]: doc[BLOCK_KEY], [SIDECAR_DATA_KEY]: targetDoc };
      }
      const r = checkStandardScoresContent(doc, { schema });
      if (!r.hasBlock) return;
      filesWithBlock++;
      errors.push(...r.errors.map((e) => `${rel}: ${e}`));
      warnings.push(...r.warnings.map((w) => `${rel}: ${w}`));
    });
    const status = errors.length ? 'failed' : filesWithBlock ? 'ok' : 'none';
    results.push({ sport, status, errors, warnings, filesScanned, filesWithBlock });
  }
  return { blocked: results.some((r) => r.status === 'failed'), sports: results };
}

// Standalone: node scripts/standard_scores_check.mjs [rootDir]
const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  const res = checkStandardScoresFiles(path.resolve(process.argv[2] || process.cwd()));
  for (const s of res.sports) {
    console.log(`${s.status.toUpperCase()} ${s.sport} (${s.filesWithBlock} of ${s.filesScanned} file(s) carry standard_scores)`);
    for (const e of s.errors) console.log(`  error: ${e}`);
    for (const w of s.warnings) console.log(`  warn: ${w}`);
  }
  process.exitCode = res.blocked ? 1 : 0;
}
