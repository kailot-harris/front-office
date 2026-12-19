#!/usr/bin/env node
/**
 * Tests for tools/sync_sport_checks.mjs (front-office#498): the per-sport
 * hold-back decision the subtree sync makes before it pushes.
 *
 * Each case builds a scratch aggregator tree (real canonical design tokens,
 * four sport folders), then replays the sync loop of
 * .github/workflows/sync-sports.yml: record a baseline, "pull" each sport
 * (write its files), run the gate for that sport, keep the pull on exit 0,
 * undo it and hold the sport on any other exit, re-record the baseline after
 * a kept pull. Nothing under mlb/, nba/, nfl/ or wnba/ of this repo is touched.
 *
 * Usage: node tools/test_sync_sport_checks.mjs
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO = join(__dirname, '..');
const GATE = join(__dirname, 'sync_sport_checks.mjs');
const SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
const TOKENS = 'web/app/design-tokens.css';

function write(root, rel, content) {
  const p = join(root, rel);
  mkdirSync(dirname(p), { recursive: true });
  writeFileSync(p, content);
}

function scratchTree() {
  const root = mkdtempSync(join(tmpdir(), 'fo-sync-gate-'));
  mkdirSync(join(root, 'assets'), { recursive: true });
  copyFileSync(join(REPO, 'assets', 'design-tokens.css'), join(root, 'assets', 'design-tokens.css'));
  copyFileSync(join(REPO, 'assets', 'design-tokens.sha256'), join(root, 'assets', 'design-tokens.sha256'));
  for (const s of SPORTS) {
    write(root, `${s}/R/ok.R`, 'x <- 1\n');
    mkdirSync(join(root, s, 'web', 'app'), { recursive: true });
    copyFileSync(join(REPO, 'assets', 'design-tokens.css'), join(root, s, ...TOKENS.split('/')));
  }
  write(root, 'central.json', JSON.stringify({ entries: [] }));
  return root;
}

const gate = (args) => spawnSync(process.execPath, [GATE, ...args], { encoding: 'utf8' });

/** Replays the sync loop. `pulls` maps sport -> {relPath: content}. */
function simulateSync(root, pulls) {
  const baseline = join(root, 'baseline.txt');
  const rec = gate(['--record-baseline', baseline, '--root', root]);
  assert.equal(rec.status, 0, rec.stdout + rec.stderr);
  const synced = [];
  const held = {};
  for (const sport of SPORTS) {
    const files = pulls[sport] || {};
    const before = {};
    for (const rel of Object.keys(files)) {
      const p = join(root, sport, rel);
      before[rel] = existsSync(p) ? readFileSync(p) : null;
      write(root, `${sport}/${rel}`, files[rel]);
    }
    const r = gate(['--sport', sport, '--baseline', baseline, '--root', root, '--allowlist', join(root, 'central.json')]);
    const out = `${r.stdout}${r.stderr}`;
    if (r.status === 0) {
      synced.push(sport);
      gate(['--record-baseline', baseline, '--root', root]);
    } else {
      // The workflow: 10 = hold; anything else = hold, gate crashed.
      held[sport] = r.status === 10 ? out : `gate crashed (exit ${r.status}): ${out}`;
      for (const [rel, old] of Object.entries(before)) {
        const p = join(root, sport, rel);
        if (old === null) rmSync(p, { force: true });
        else writeFileSync(p, old);
      }
    }
  }
  return { synced, held };
}

const tests = [];
const test = (name, fn) => tests.push({ name, fn });
function withRoot(fn) {
  const root = scratchTree();
  try { fn(root); } finally { rmSync(root, { recursive: true, force: true }); }
}

const clean = { 'tools/new_study.R': 'if (!requireNamespace("hoopR", quietly = TRUE)) stop("x")\n' };
const badImport = (pkg) => ({ 'tools/new_study.R': `library(${pkg})\n` });
const driftTokens = { [TOKENS]: '/* drifted copy */\n' };

test('all clean: every sport syncs, none held', () => withRoot((root) => {
  const r = simulateSync(root, { mlb: clean, nba: clean, nfl: clean, wnba: clean });
  assert.deepEqual(r.synced, SPORTS);
  assert.deepEqual(Object.keys(r.held), []);
}));

test('one sport fails (nfl library(nflreadr)): only nfl held, the other three sync', () => withRoot((root) => {
  const r = simulateSync(root, { mlb: clean, nba: clean, nfl: badImport('nflreadr'), wnba: clean });
  assert.deepEqual(r.synced, ['mlb', 'nba', 'wnba']);
  assert.deepEqual(Object.keys(r.held), ['nfl']);
  assert.match(r.held.nfl, /R offline-import check failed for nfl/);
  assert.match(r.held.nfl, /nfl\/tools\/new_study\.R:1 library\(nflreadr\)/);
}));

test('two sports fail (nba import, wnba token copy drift): both held, mlb and nfl sync', () => withRoot((root) => {
  const r = simulateSync(root, { mlb: clean, nba: badImport('hoopR'), nfl: clean, wnba: driftTokens });
  assert.deepEqual(r.synced, ['mlb', 'nfl']);
  assert.deepEqual(Object.keys(r.held).sort(), ['nba', 'wnba']);
  assert.match(r.held.wnba, /design-token check fails in a new way after the wnba pull/);
  assert.match(r.held.wnba, /wnba\/web\/app\/design-tokens\.css: drifted/);
}));

test('all four fail: all held, nothing synced', () => withRoot((root) => {
  const r = simulateSync(root, { mlb: badImport('baseballr'), nba: badImport('hoopR'), nfl: driftTokens, wnba: badImport('wehoop') });
  assert.deepEqual(r.synced, []);
  assert.deepEqual(Object.keys(r.held), SPORTS);
}));

test('the check itself crashes for one sport: that sport held and the reason says so; others sync', () => withRoot((root) => {
  const broken = { 'tools/r_offline_imports_allowlist.json': '{ not json' };
  const r = simulateSync(root, { mlb: clean, nba: broken, nfl: clean, wnba: clean });
  assert.deepEqual(r.synced, ['mlb', 'nfl', 'wnba']);
  assert.deepEqual(Object.keys(r.held), ['nba']);
  assert.match(r.held.nba, /could not run for nba \(exit 2\)/);
}));

test('an import fault already in one sport folder holds only that sport, never the others', () => withRoot((root) => {
  write(root, 'nfl/old_tool.R', 'library(nflreadr)\n');
  const r = simulateSync(root, { mlb: clean, nba: clean, nfl: clean, wnba: clean });
  assert.deepEqual(r.synced, ['mlb', 'nba', 'wnba']);
  assert.deepEqual(Object.keys(r.held), ['nfl']);
}));

test('a token fault already on main before any pull holds nobody', () => withRoot((root) => {
  writeFileSync(join(root, 'assets', 'design-tokens.sha256'), `${'0'.repeat(64)}  design-tokens.css\n`);
  const r = simulateSync(root, { mlb: clean, nba: clean, nfl: clean, wnba: clean });
  assert.deepEqual(r.synced, SPORTS);
}));

test('the gate refuses bad usage with exit 2 (the workflow then holds that sport as "gate crashed")', () => {
  assert.equal(gate(['--sport', 'cricket', '--baseline', 'x']).status, 2);
  assert.equal(gate(['--sport', 'nba']).status, 2);
});

test('sync-sports.yml runs this gate per sport and holds on any exit but 0', () => {
  const yml = readFileSync(join(REPO, '.github', 'workflows', 'sync-sports.yml'), 'utf8');
  assert.match(yml, /node tools\/sync_sport_checks\.mjs --sport "\$sport"/);
  assert.match(yml, /node tools\/sync_sport_checks\.mjs --record-baseline/);
  assert.match(yml, /0\) checks_new=0 ;;/);
  assert.match(yml, /\*\) checks_new=1; checks_out="# the sync check gate itself crashed/);
});

let failed = 0;
for (const { name, fn } of tests) {
  try {
    fn();
    console.log(`ok - ${name}`);
  } catch (err) {
    failed += 1;
    console.error(`not ok - ${name}\n  ${err.message}`);
  }
}
console.log(`${tests.length - failed}/${tests.length} tests passed`);
process.exit(failed > 0 ? 1 : 0);
