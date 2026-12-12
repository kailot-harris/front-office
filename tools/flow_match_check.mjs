#!/usr/bin/env node
/**
 * Flow match check (front-office#429, epic #419 decision 4: "match first").
 *
 * Runs the shared layer next to a sport's existing code and fails if any play's win
 * probability differs beyond rounding. Two parts per sport:
 *
 *   archives  every stored flow archive (<web>/public/data/flow/<id>.json) is replayed:
 *             the sport's archive adapter (tools/flow-match/adapters/<sport>.mjs, a
 *             SportFlowAdapter in the sense of shared-ui/live/flow/contracts.js) turns
 *             each stored play into model inputs, the shared model (shared-ui/live/wp,
 *             as a SportWpModel) gives the home win probability, and that is compared
 *             with the `homeWp`
 *             the sport's own code stored when it wrote the archive.
 *   live      the golden live win-probability cases for the sport's shared modules
 *             (shared-ui/live/wp/_fixtures/parity.json, the sport TypeScript's outputs)
 *             must reproduce exactly, as in tools/test_live_wp_parity.mjs.
 *
 * Each archive must pass the shared format (shared-ui/live/flow/archive.js); one that does
 * not is listed as unreadable and fails the sport.
 * Archives without pre-game inputs (homeWp null on every play) are counted, not checked:
 * there is nothing stored to match. An archive whose stored homeWp is a number where the
 * shared model gives null (or the reverse) is a mismatch.
 *
 *   node tools/flow_match_check.mjs [--sport nba,nfl] [--web <sport>=<dir>] [--tolerance 1e-9] [--json <file>]
 *
 * --web points a sport at another web directory (a sport repo checkout's web/); the default
 * is this repo's subtree mirror, <sport>/web. Exit 0 when every sport asked for passes,
 * 1 on any mismatch, 2 on a usage or input error.
 */
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { archiveProblems, hasWpInputs, isArchiveFileName } from '../shared-ui/live/flow/archive.js';
import { adapterProblems, modelProblems } from '../shared-ui/live/flow/contracts.js';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Default tolerance: floating-point rounding, far below any shown figure (0.1 percentage point is 1e-3). */
export const DEFAULT_TOLERANCE = 1e-9;
/** Sports that have an archive adapter here. */
export const ADAPTER_SPORTS = ['nba', 'nfl', 'mlb'];
const MAX_LISTED = 10;

export async function loadAdapter(sport) {
  if (!ADAPTER_SPORTS.includes(sport)) return null;
  return import(pathToFileURL(join(ROOT, 'tools/flow-match/adapters', `${sport}.mjs`)).href);
}

/** Exact equality for golden values (same rule as tools/test_live_wp_parity.mjs). */
function same(a, b) {
  if (typeof a === 'number' || typeof b === 'number') return a === b;
  if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return a === b;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a).filter((k) => a[k] !== undefined).sort();
  const kb = Object.keys(b).filter((k) => b[k] !== undefined).sort();
  return ka.length === kb.length && ka.every((k, i) => k === kb[i] && same(a[k], b[k]));
}

/** Live part: the sport's golden cases through the shared modules. */
export async function checkLive(sport, modules, fixture) {
  const mods = {};
  for (const m of modules) mods[m] = await import(pathToFileURL(join(ROOT, 'shared-ui/live/wp', `${m}.js`)).href);
  const block = fixture[sport];
  const models = {};
  if (block?.models) {
    for (const [k, raw] of Object.entries(block.models)) {
      const r = mods.nflSituationWp.parseLiveWpModel(raw);
      if (r.ok) models[k] = r.model;
    }
  }
  const res = (a) => {
    if (a && typeof a === 'object' && '$model' in a) return models[a.$model];
    if (a && typeof a === 'object' && '$epTable' in a) return models[a.$epTable]?.ep_table;
    return a;
  };
  const failed = [];
  const cases = (block?.cases ?? []).filter((c) => modules.includes(c.module));
  for (const c of cases) {
    const fn = mods[c.module]?.[c.fn];
    if (typeof fn !== 'function') { failed.push(`${c.id}: ${c.module}.${c.fn} is not exported`); continue; }
    const args = c.args.map(res);
    if (c.expected && typeof c.expected === 'object' && '$throws' in c.expected) {
      try { fn(...args); failed.push(`${c.id}: did not throw`); } catch (e) { if (e.constructor.name !== c.expected.$throws) failed.push(`${c.id}: threw ${e.constructor.name}`); }
      continue;
    }
    const got = fn(...args);
    if (!same(got, c.expected)) failed.push(`${c.id}: got ${JSON.stringify(got)}, expected ${JSON.stringify(c.expected)}`);
  }
  return { cases: cases.length, failed };
}

/** Archive part for one sport web directory. */
export function checkArchives(adapterModule, webDir, tolerance) {
  const flowDir = join(webDir, 'public/data/flow');
  const out = { archives: 0, checked: 0, noInputs: 0, unreadable: [], plays: 0, mismatchedPlays: 0, maxAbsDiff: 0, mismatchedGames: [], modelVersion: null };
  if (!existsSync(flowDir)) return { ...out, error: `no flow archives at ${flowDir}` };
  const made = adapterModule.createAdapter(webDir);
  if (!made.ok) return { ...out, error: made.error };
  const { adapter, model } = made;
  const contract = [...adapterProblems(adapter, ['modelInputs']), ...modelProblems(model)];
  if (contract.length) return { ...out, error: `adapter or model breaks the layer contract: ${contract.join('; ')}` };
  out.modelVersion = model.version;
  const files = readdirSync(flowDir).filter(isArchiveFileName).sort();
  for (const f of files) {
    out.archives += 1;
    let a;
    try { a = JSON.parse(readFileSync(join(flowDir, f), 'utf8')); } catch (e) { out.unreadable.push(`${f}: ${e.message}`); continue; }
    const problems = archiveProblems(a);
    if (problems.length) { out.unreadable.push(`${f}: ${problems[0]}`); continue; }
    if (a.sport !== adapter.sport) { out.unreadable.push(`${f}: a ${a.sport} archive, not ${adapter.sport}`); continue; }
    if (!hasWpInputs(a.wpInputs)) { out.noInputs += 1; continue; }
    out.checked += 1;
    const inputs = adapter.modelInputs(a);
    let bad = 0;
    let gameMax = 0;
    let first = null;
    a.plays.forEach((p, i) => {
      out.plays += 1;
      const got = model.homeWp(inputs[i]);
      const want = p.homeWp;
      const diff = got == null || want == null ? (got === want ? 0 : Infinity) : Math.abs(got - want);
      if (diff > gameMax) gameMax = diff;
      if (diff > tolerance) {
        bad += 1;
        if (first == null) first = { order: p.order, stored: want, shared: got };
      }
    });
    if (gameMax > out.maxAbsDiff) out.maxAbsDiff = gameMax;
    if (bad > 0) {
      out.mismatchedPlays += bad;
      out.mismatchedGames.push({ gameId: a.gameId, date: a.date, generatedAt: a.generatedAt, plays: bad, of: a.plays.length, maxAbsDiff: gameMax, first });
    }
  }
  return out;
}

export async function runMatchCheck({ sports, webDirs = {}, tolerance = DEFAULT_TOLERANCE }) {
  const fixture = JSON.parse(readFileSync(join(ROOT, 'shared-ui/live/wp/_fixtures/parity.json'), 'utf8'));
  const results = [];
  for (const sport of sports) {
    const adapter = await loadAdapter(sport);
    const webDir = resolve(webDirs[sport] ?? join(ROOT, sport, 'web'));
    if (!adapter) {
      results.push({ sport, webDir, passed: false, error: `no archive adapter for ${sport} (tools/flow-match/adapters/${sport}.mjs)` });
      continue;
    }
    const archives = checkArchives(adapter, webDir, tolerance);
    // A sport with no sport TypeScript to take golden values from supplies its own cases (MLB: R values).
    const live = adapter.checkLiveCases ? adapter.checkLiveCases() : await checkLive(sport, adapter.liveModules, fixture);
    const passed = !archives.error && archives.unreadable.length === 0 && archives.checked > 0 && archives.mismatchedPlays === 0 && live.cases > 0 && live.failed.length === 0;
    results.push({ sport, webDir, tolerance, passed, archives, live });
  }
  return results;
}

const fmt = (x) => (x === Infinity ? 'null vs number' : x === 0 ? '0' : x.toExponential(2));

export function formatReport(results) {
  const lines = [];
  for (const r of results) {
    lines.push(`${r.passed ? 'PASS' : 'FAIL'}  ${r.sport}  ${r.webDir}`);
    if (r.error) { lines.push(`      ${r.error}`); continue; }
    const a = r.archives;
    if (a.error) lines.push(`      archives: ${a.error}`);
    else {
      lines.push(`      archives: ${a.archives} files, ${a.checked} checked, ${a.noInputs} without pre-game inputs; ${a.plays} plays, ${a.mismatchedPlays} beyond ${r.tolerance} (max diff ${fmt(a.maxAbsDiff)}); model ${a.modelVersion ?? 'n/a'}`);
      for (const u of a.unreadable.slice(0, MAX_LISTED)) lines.push(`        unreadable ${u}`);
      const games = [...a.mismatchedGames].sort((x, y) => y.maxAbsDiff - x.maxAbsDiff);
      for (const g of games.slice(0, MAX_LISTED)) {
        lines.push(`        ${g.gameId} (${g.date}, written ${g.generatedAt}): ${g.plays}/${g.of} plays, max ${fmt(g.maxAbsDiff)}, first at play ${g.first.order}: stored ${g.first.stored}, shared ${g.first.shared}`);
      }
      if (games.length > MAX_LISTED) lines.push(`        ... and ${games.length - MAX_LISTED} more games`);
    }
    lines.push(`      live: ${r.live.cases} golden cases, ${r.live.failed.length} failed`);
    for (const f of r.live.failed.slice(0, MAX_LISTED)) lines.push(`        ${f}`);
  }
  return lines.join('\n');
}

async function main(argv) {
  let sports = ADAPTER_SPORTS;
  const webDirs = {};
  let tolerance = DEFAULT_TOLERANCE;
  let jsonOut = null;
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const v = argv[i + 1];
    if (a === '--sport') { sports = v.split(',').map((s) => s.trim()).filter(Boolean); i++; }
    else if (a === '--web') { const [s, ...d] = v.split('='); webDirs[s] = d.join('='); i++; }
    else if (a === '--tolerance') { tolerance = Number(v); i++; }
    else if (a === '--json') { jsonOut = v; i++; }
    else { console.error(`unknown argument ${a}\nusage: node tools/flow_match_check.mjs [--sport nba,nfl] [--web <sport>=<dir>] [--tolerance 1e-9] [--json <file>]`); return 2; }
  }
  if (!(tolerance >= 0)) { console.error('--tolerance must be a number >= 0'); return 2; }
  const results = await runMatchCheck({ sports, webDirs, tolerance });
  console.log(formatReport(results));
  if (jsonOut) writeFileSync(jsonOut, `${JSON.stringify(results, null, 2)}\n`);
  return results.every((r) => r.passed) ? 0 : 1;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = await main(process.argv.slice(2));
}
