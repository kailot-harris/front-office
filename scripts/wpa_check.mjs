#!/usr/bin/env node
/**
 * wpa_check.mjs
 *
 * Gate 6 of scripts/predeploy_gate.mjs (front-office#342, WP-0): checks each
 * sport's Win Probability Added files against the contract in
 * docs/win-probability-added.md.
 *
 *   <sport>/web/public/data/player_wpa.json         season, one row per player
 *   <sport>/web/public/data/wpa_games/<game_id>.json  one file per final game
 *
 * Both validate against their schema (schemas/player_wpa.schema.json,
 * schemas/wpa_game.schema.json), then the rules a schema cannot express:
 *
 *   - sport matches the folder; a game file is named after its game_id;
 *   - parts_available: a part marked false is null in every row, a part
 *     marked true is a number in every row;
 *   - wpa_total = offense + defense_events + defense_shared, and the same for
 *     the neutral parts (null parts count as 0);
 *   - sum to team: for each team, the players' wpa_total plus the team's
 *     unattributed value equals the team's wp_change, to rounding;
 *   - per game: wp_change is home_wp_end - home_wp_start (negated for away),
 *     moments are in play order, the last moment ends at home_wp_end, and
 *     excitement, peak importance and the biggest swing match the moments;
 *   - per season: wpa_per_game and season_share match wpa_total, no player
 *     has more games than the team, top_games is largest first, and the
 *     reliability rule (percentiles and z-scores only when split-half
 *     agreement is 0.7 or higher) holds.
 *
 * "To rounding": values may be rounded to 4 decimals, so a sum of n published
 * values may be off by n half-units of the 4th decimal. See ROUNDING_STEP.
 *
 * A sport with neither file only warns (no sport publishes one yet), and so
 * does a sport with one of the two. Plain Node 22, no dependencies.
 *
 * Usage:
 *   node scripts/wpa_check.mjs [rootDir]
 *       aggregator layout: <rootDir>/<sport>/web/public/data/... for all four
 *   node scripts/wpa_check.mjs --sport nba --repo <sport-repo-root>
 *       one sport repo checkout: <repo>/web/public/data/... (#357)
 * Exit code 1 on any failure, 2 on bad arguments. Schemas are found relative
 * to this script (../schemas/), so keep scripts/ and schemas/ side by side
 * when copying.
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
export const SEASON_SCHEMA_PATH = path.join(HERE, '..', 'schemas', 'player_wpa.schema.json');
export const GAME_SCHEMA_PATH = path.join(HERE, '..', 'schemas', 'wpa_game.schema.json');
export const WPA_SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const SEASON_REL_PATH = ['web', 'public', 'data', 'player_wpa.json'];
export const GAMES_REL_DIR = ['web', 'public', 'data', 'wpa_games'];

/** Published values may be rounded to 4 decimals (proposed). */
export const ROUNDING_STEP = 1e-4;
/** Reliability rule (owner, 2026-12-09): ranked only at 0.7 or higher. */
export const RANKED_SPLIT_HALF = 0.7;
/** Largest error a sum of `terms` rounded values can carry. */
export const tolerance = (terms) => terms * (ROUNDING_STEP / 2) + 1e-9;

const PARTS = ['offense', 'defense_events', 'defense_shared'];

// --- Minimal JSON Schema validator ------------------------------------

const SUPPORTED_KEYWORDS = new Set([
  '$schema', '$id', '$defs', '$ref', 'title', 'description',
  'type', 'const', 'enum', 'required', 'properties', 'additionalProperties',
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
 * Validate `value` against `schema`. `root` resolves local "#/$defs/x" refs.
 * Throws on any keyword it does not implement, so a schema cannot grow a rule
 * that nothing enforces. Returns [{ path, message }].
 */
export function validateAgainstSchema(value, schema, at = '$', root = schema) {
  for (const k of Object.keys(schema)) {
    if (!SUPPORTED_KEYWORDS.has(k)) throw new Error(`wpa validator: unsupported schema keyword "${k}" at ${at}`);
  }
  if (schema.$ref !== undefined) {
    const m = /^#\/\$defs\/([A-Za-z0-9_]+)$/.exec(schema.$ref);
    if (!m || !root.$defs || !root.$defs[m[1]]) throw new Error(`wpa validator: unresolvable $ref "${schema.$ref}" at ${at}`);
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
    for (const [k, child] of Object.entries(value)) {
      if (props[k]) errors.push(...validateAgainstSchema(child, props[k], `${at}.${k}`, root));
      else if (schema.additionalProperties === false) err(`unexpected key "${k}"`, `${at}.${k}`);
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
export const loadSeasonSchema = () => readJson(SEASON_SCHEMA_PATH);
export const loadGameSchema = () => readJson(GAME_SCHEMA_PATH);

// --- Shared row rules ----------------------------------------------------

const close = (a, b, terms) => Math.abs(a - b) <= tolerance(terms);
const fmt = (x) => Number(x.toFixed(6));
const isRealDate = (s) => !Number.isNaN(Date.parse(s));

/** parts_available consistency and part sums for one player row. */
function checkPlayerParts(row, partsAvailable, where, errors) {
  for (const prefix of ['wpa_', 'wpa_neutral_']) {
    let sum = 0;
    for (const part of PARTS) {
      const key = `${prefix}${part}`;
      const v = row[key];
      if (partsAvailable[part] && v === null) errors.push(`${where}: ${key} is null but parts_available.${part} is true`);
      if (!partsAvailable[part] && v !== null) errors.push(`${where}: ${key} is ${v} but parts_available.${part} is false (must be null)`);
      if (typeof v === 'number') sum += v;
    }
    const totalKey = `${prefix}total`;
    if (!close(row[totalKey], sum, PARTS.length + 1)) {
      errors.push(`${where}: ${totalKey} ${row[totalKey]} does not equal the sum of its parts ${fmt(sum)}`);
    }
  }
}

/**
 * Sum to team: for each team, sum(players wpa_total) + unattributed must
 * equal wp_change to rounding.
 */
function checkSumToTeam(teams, players, label, errors) {
  for (const t of teams) {
    const rows = players.filter((p) => p.team === t.team);
    const sum = rows.reduce((s, p) => s + p.wpa_total, 0) + t.unattributed;
    // terms: every player total, the unattributed value, and the wp_change itself
    if (!close(sum, t.wp_change, rows.length + 2)) {
      errors.push(`${label}: sum to team failed for ${t.team}: players ${fmt(sum - t.unattributed)} + unattributed ${t.unattributed} = ${fmt(sum)}, but wp_change is ${t.wp_change} (off by ${fmt(sum - t.wp_change)})`);
    }
  }
}

// --- Per-game file ---------------------------------------------------------

/** Validate one parsed per-game file. Returns { errors, warnings }. */
export function checkGameContent(game, { sport, fileName, schema = loadGameSchema() } = {}) {
  const errors = validateAgainstSchema(game, schema).map((e) => `schema: ${e.path} ${e.message}`);
  const warnings = [];
  if (errors.length) return { errors, warnings };

  const label = `game ${game.game_id}`;
  if (sport && game.sport !== sport) errors.push(`${label}: sport is "${game.sport}" but the file is published under ${sport}/`);
  if (fileName && fileName !== `${game.game_id}.json`) errors.push(`${label}: file is named ${fileName}, expected ${game.game_id}.json`);
  if (!isRealDate(game.game_date)) errors.push(`${label}: game_date "${game.game_date}" is not a real date`);
  if (!isRealDate(game.generated_at)) errors.push(`${label}: generated_at "${game.generated_at}" is not a real date`);
  if (game.home_team === game.away_team) errors.push(`${label}: home_team and away_team are both "${game.home_team}"`);

  // Teams: one home row, one away row, wp_change from the curve's ends.
  const homeChange = game.home_wp_end - game.home_wp_start;
  const expected = { home: [game.home_team, homeChange], away: [game.away_team, -homeChange] };
  for (const side of ['home', 'away']) {
    const rows = game.teams.filter((t) => t.side === side);
    if (rows.length !== 1) { errors.push(`${label}: teams must have exactly one ${side} row`); continue; }
    const [code, change] = expected[side];
    if (rows[0].team !== code) errors.push(`${label}: ${side} team row is "${rows[0].team}", expected "${code}"`);
    if (!close(rows[0].wp_change, change, 3)) errors.push(`${label}: ${side} wp_change ${rows[0].wp_change} should be ${fmt(change)} (home_wp_end - home_wp_start${side === 'away' ? ', negated' : ''})`);
  }
  if (errors.length) return { errors, warnings };

  // Players.
  const seen = new Set();
  game.players.forEach((p, i) => {
    const where = `${label} players[${i}] (${p.player_id})`;
    if (p.team !== game.home_team && p.team !== game.away_team) errors.push(`${where}: team "${p.team}" is neither home nor away`);
    if (seen.has(p.player_id)) errors.push(`${where}: duplicate player_id`);
    seen.add(p.player_id);
    checkPlayerParts(p, game.parts_available, where, errors);
  });
  checkSumToTeam(game.teams, game.players, label, errors);

  // Moments, excitement, peak importance, biggest swing.
  const mi = game.moment_importance;
  const ms = mi.moments;
  let prevWp = game.home_wp_start;
  let total = 0;
  let leadChanges = 0;
  let prevSide = prevWp > 0.5 ? 1 : prevWp < 0.5 ? -1 : 0;
  let maxAbs = -1;
  const deltas = [];
  for (let i = 0; i < ms.length; i++) {
    const m = ms[i];
    if (i > 0 && !(m.order > ms[i - 1].order)) errors.push(`${label}: moments[${i}].order ${m.order} is not after ${ms[i - 1].order}`);
    const d = m.home_wp - prevWp;
    deltas.push({ m, before: prevWp, d });
    total += Math.abs(d);
    maxAbs = Math.max(maxAbs, Math.abs(d));
    const side = m.home_wp > 0.5 ? 1 : m.home_wp < 0.5 ? -1 : 0;
    if (side !== 0 && prevSide !== 0 && side !== prevSide) leadChanges++;
    if (side !== 0) prevSide = side;
    prevWp = m.home_wp;
  }
  const n = ms.length;
  if (!close(ms[n - 1].home_wp, game.home_wp_end, 1)) errors.push(`${label}: last moment home_wp ${ms[n - 1].home_wp} does not end at home_wp_end ${game.home_wp_end}`);
  if (!close(game.excitement.total_movement, total, 2 * n + 1)) errors.push(`${label}: excitement.total_movement ${game.excitement.total_movement} should be ${fmt(total)} (sum of absolute moment changes)`);
  if (game.excitement.lead_changes !== leadChanges) errors.push(`${label}: excitement.lead_changes ${game.excitement.lead_changes} should be ${leadChanges}`);

  const peak = Math.max(...ms.map((m) => m.importance));
  if (!close(mi.peak, peak, 1)) errors.push(`${label}: moment_importance.peak ${mi.peak} should be ${peak}`);
  const peakMoment = ms.find((m) => m.order === mi.peak_order);
  if (!peakMoment) errors.push(`${label}: moment_importance.peak_order ${mi.peak_order} is not a moment`);
  else if (!close(peakMoment.importance, peak, 1)) errors.push(`${label}: moment ${mi.peak_order} has importance ${peakMoment.importance}, not the peak ${peak}`);

  const bs = game.biggest_swing;
  if (bs === null) {
    if (maxAbs > tolerance(2)) errors.push(`${label}: biggest_swing is null but the curve moves by up to ${fmt(maxAbs)}`);
  } else {
    const hit = deltas.find((x) => x.m.order === bs.order);
    if (!hit) {
      errors.push(`${label}: biggest_swing.order ${bs.order} is not a moment`);
    } else {
      if (!close(Math.abs(hit.d), maxAbs, 4)) errors.push(`${label}: biggest_swing at order ${bs.order} moves ${fmt(Math.abs(hit.d))}, but the largest move is ${fmt(maxAbs)}`);
      if (!close(bs.home_wp_before, hit.before, 1) || !close(bs.home_wp_after, hit.m.home_wp, 1)) errors.push(`${label}: biggest_swing before/after ${bs.home_wp_before}/${bs.home_wp_after} do not match the moments (${hit.before}/${hit.m.home_wp})`);
      if (bs.period !== hit.m.period || bs.clock_sec !== hit.m.clock_sec) errors.push(`${label}: biggest_swing period/clock do not match moment ${bs.order}`);
      if (!close(bs.home_wp_change, bs.home_wp_after - bs.home_wp_before, 3)) errors.push(`${label}: biggest_swing.home_wp_change ${bs.home_wp_change} is not after - before`);
      const gainer = bs.home_wp_change > 0 ? game.home_team : game.away_team;
      if (bs.team !== gainer) errors.push(`${label}: biggest_swing.team is "${bs.team}" but ${gainer} gained on the play`);
    }
  }
  return { errors, warnings };
}

// --- Season file -----------------------------------------------------------

const PCT_Z_KEYS = [
  'wpa_total_percentile_league',
  'wpa_total_z_league',
  'wpa_total_percentile_position',
  'wpa_total_z_position',
];

/** Validate one parsed player_wpa.json. Returns { errors, warnings }. */
export function checkSeasonContent(file, { sport, schema = loadSeasonSchema() } = {}) {
  const errors = validateAgainstSchema(file, schema).map((e) => `schema: ${e.path} ${e.message}`);
  const warnings = [];
  if (errors.length) return { errors, warnings };

  const label = 'player_wpa';
  if (sport && file.sport !== sport) errors.push(`${label}: sport is "${file.sport}" but the file is published under ${sport}/`);
  if (!isRealDate(file.generated_at)) errors.push(`${label}: generated_at "${file.generated_at}" is not a real date`);
  if (!isRealDate(file.through_date)) errors.push(`${label}: through_date "${file.through_date}" is not a real date`);
  else if (file.through_date > file.generated_at.slice(0, 10)) errors.push(`${label}: through_date ${file.through_date} is after generated_at ${file.generated_at}`);

  const teams = new Map();
  for (const t of file.teams) {
    if (teams.has(t.team)) errors.push(`${label}: team ${t.team} listed twice`);
    teams.set(t.team, t);
  }

  const split = file.reliability.split_half_agreement;
  const ranked = split !== null && split >= RANKED_SPLIT_HALF;
  if (split === null) warnings.push(`${label}: reliability.split_half_agreement is null; percentiles and z-scores stay null (pending #335/#344)`);

  const seen = new Set();
  file.players.forEach((p, i) => {
    const where = `${label} players[${i}] (${p.player_id}, ${p.team})`;
    const key = `${p.player_id}|${p.team}`;
    if (seen.has(key)) errors.push(`${where}: duplicate row (one row per player per team)`);
    seen.add(key);
    const team = teams.get(p.team);
    if (!team) errors.push(`${where}: team ${p.team} is not in teams`);
    else if (p.games > team.games) errors.push(`${where}: games ${p.games} is more than the team's ${team.games}`);
    checkPlayerParts(p, file.parts_available, where, errors);
    if (!close(p.wpa_per_game, p.wpa_total / p.games, 2)) errors.push(`${where}: wpa_per_game ${p.wpa_per_game} should be wpa_total / games = ${fmt(p.wpa_total / p.games)}`);
    if (!close(p.season_share, p.wpa_total / file.season_games, 2)) errors.push(`${where}: season_share ${p.season_share} should be wpa_total / season_games = ${fmt(p.wpa_total / file.season_games)}`);

    for (const [pk, zk] of [[PCT_Z_KEYS[0], PCT_Z_KEYS[1]], [PCT_Z_KEYS[2], PCT_Z_KEYS[3]]]) {
      if ((p[pk] === null) !== (p[zk] === null)) errors.push(`${where}: ${pk} and ${zk} must both be null or both be set`);
    }
    if (!ranked) {
      const set = PCT_Z_KEYS.filter((k) => p[k] !== null);
      if (set.length) errors.push(`${where}: ${set.join(', ')} set, but split_half_agreement ${split} is below ${RANKED_SPLIT_HALF} (reliability rule: not ranked)`);
    }
    const minimum = file.reliability.sample_minimum;
    if (ranked && minimum !== null && p.wpa_total_percentile_league !== null && (p.sample_count === null || p.sample_count < minimum)) {
      errors.push(`${where}: ranked with sample_count ${p.sample_count} below sample_minimum ${minimum}`);
    }

    if (p.top_games.length > p.games) errors.push(`${where}: top_games has ${p.top_games.length} games but the player played ${p.games}`);
    const ids = new Set();
    p.top_games.forEach((g, j) => {
      if (ids.has(g.game_id)) errors.push(`${where}: top_games[${j}] repeats game ${g.game_id}`);
      ids.add(g.game_id);
      if (j > 0 && g.wpa_total > p.top_games[j - 1].wpa_total) errors.push(`${where}: top_games is not largest first at [${j}]`);
      if (g.game_date > file.through_date) errors.push(`${where}: top_games[${j}] game_date ${g.game_date} is after through_date`);
    });
  });
  checkSumToTeam(file.teams, file.players, label, errors);
  return { errors, warnings };
}

// --- Gate entry point --------------------------------------------------------

/**
 * Check every sport under rootDir. Each sport lives at <rootDir>/<sport>
 * unless `sportDirs` names its folder (a sport repo checkout, #357).
 * Returns { blocked, sports: [{ sport, status, errors, warnings, gamesChecked }] }
 * where status is 'ok' | 'missing' | 'failed'.
 */
export function checkWpaFiles(rootDir, { sports = WPA_SPORTS, sportDirs = {} } = {}) {
  const seasonSchema = loadSeasonSchema();
  const gameSchema = loadGameSchema();
  const results = [];
  for (const sport of sports) {
    const errors = [];
    const warnings = [];
    const sportDir = sportDirs[sport] || path.join(rootDir, sport);
    const seasonFile = path.join(sportDir, ...SEASON_REL_PATH);
    const gamesDir = path.join(sportDir, ...GAMES_REL_DIR);
    const seasonRel = [sport, ...SEASON_REL_PATH].join('/');
    const gamesRel = [sport, ...GAMES_REL_DIR].join('/');
    const hasSeason = fs.existsSync(seasonFile);
    const hasGames = fs.existsSync(gamesDir);
    let gamesChecked = 0;

    if (!hasSeason && !hasGames) {
      warnings.push(`no ${seasonRel} or ${gamesRel}/ yet`);
      results.push({ sport, status: 'missing', errors, warnings, gamesChecked });
      continue;
    }
    if (hasSeason) {
      try {
        const r = checkSeasonContent(readJson(seasonFile), { sport, schema: seasonSchema });
        errors.push(...r.errors);
        warnings.push(...r.warnings);
      } catch (e) {
        errors.push(`${seasonRel}: not valid JSON: ${e.message}`);
      }
    } else {
      warnings.push(`no ${seasonRel} yet (per-game files only)`);
    }
    if (hasGames) {
      for (const name of fs.readdirSync(gamesDir).filter((f) => f.toLowerCase().endsWith('.json')).sort()) {
        gamesChecked++;
        try {
          const r = checkGameContent(readJson(path.join(gamesDir, name)), { sport, fileName: name, schema: gameSchema });
          errors.push(...r.errors.map((e) => `${gamesRel}/${name}: ${e}`));
          warnings.push(...r.warnings.map((w) => `${gamesRel}/${name}: ${w}`));
        } catch (e) {
          errors.push(`${gamesRel}/${name}: not valid JSON: ${e.message}`);
        }
      }
    } else {
      warnings.push(`no ${gamesRel}/ yet; sum to team is checked on season totals only`);
    }
    results.push({ sport, status: errors.length ? 'failed' : 'ok', errors, warnings, gamesChecked });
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
    if (!WPA_SPORTS.includes(opts.sport)) return { error: `--sport must be one of ${WPA_SPORTS.join(', ')}` };
    if (positional.length) return { error: 'give either a root folder or --sport/--repo, not both' };
    const repo = path.resolve(cwd, opts.repo);
    return { rootDir: path.dirname(repo), sports: [opts.sport], sportDirs: { [opts.sport]: repo } };
  }
  if (positional.length > 1) return { error: 'at most one root folder' };
  return { rootDir: path.resolve(cwd, positional[0] || '.'), sports: WPA_SPORTS, sportDirs: {} };
}

// Standalone:
//   node scripts/wpa_check.mjs [rootDir]
//   node scripts/wpa_check.mjs --sport nba --repo <sport-repo-root>
const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  const args = parseArgs(process.argv.slice(2));
  if (args.error) {
    console.error(`wpa_check: ${args.error}\nusage: node scripts/wpa_check.mjs [rootDir]\n       node scripts/wpa_check.mjs --sport <mlb|nba|nfl|wnba> --repo <sport-repo-root>`);
    process.exitCode = 2;
  } else {
    const res = checkWpaFiles(args.rootDir, { sports: args.sports, sportDirs: args.sportDirs });
    for (const s of res.sports) {
      console.log(`${s.status.toUpperCase()} ${s.sport}${s.gamesChecked ? ` (${s.gamesChecked} game file(s))` : ''}`);
      for (const e of s.errors) console.log(`  error: ${e}`);
      for (const w of s.warnings) console.log(`  warn: ${w}`);
    }
    process.exitCode = res.blocked ? 1 : 0;
  }
}
