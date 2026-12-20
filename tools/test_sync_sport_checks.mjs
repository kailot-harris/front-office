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
import { createHash } from 'node:crypto';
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
      // The workflow: 10 = hold; 11 = hold, a check could not run; anything
      // else = hold, the gate itself crashed.
      held[sport] = r.status === 10 ? out
        : r.status === 11 ? `could not run (exit 11): ${out}`
          : `gate crashed (exit ${r.status}): ${out}`;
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
  assert.match(r.held.wnba, /design-token check has failures new with the wnba pull/);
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
  assert.match(r.held.nba, /^could not run \(exit 11\): /);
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

// --- design tokens: hold only for FAIL lines the baseline did not have ---
const sha = (t) => createHash('sha256').update(t).digest('hex');
function drift(root, sport) { write(root, `${sport}/${TOKENS}`, `/* drifted ${sport} */\n`); }

test('tokens: baseline red, a pull that fixes a failure is kept', () => withRoot((root) => {
  drift(root, 'nba'); drift(root, 'wnba');
  const canon = readFileSync(join(root, 'assets', 'design-tokens.css'));
  const r = simulateSync(root, { nba: { [TOKENS]: canon } });
  assert.deepEqual(r.synced, SPORTS);
}));

test('tokens: a pull that fixes one failure and adds another is held', () => withRoot((root) => {
  drift(root, 'nba'); drift(root, 'wnba');
  const r = simulateSync(root, { nba: { [TOKENS]: '/* drifted differently */\n' } });
  assert.deepEqual(Object.keys(r.held), ['nba']);
  assert.match(r.held.nba, /failures new with the nba pull:\nFAIL nba\/web\/app\/design-tokens\.css: drifted/);
}));

test('tokens: baseline red, a pull that changes only ok lines is kept', () => withRoot((root) => {
  drift(root, 'wnba');
  rmSync(join(root, 'nba', ...TOKENS.split('/'))); // nba "missing (PENDING adoption)", an ok line
  const canon = readFileSync(join(root, 'assets', 'design-tokens.css'));
  const r = simulateSync(root, { nba: { [TOKENS]: canon } }); // now "identical", another ok line
  assert.deepEqual(r.synced, SPORTS);
}));

test('tokens: baseline red, an unrelated pull is kept', () => withRoot((root) => {
  drift(root, 'wnba');
  const r = simulateSync(root, { nfl: clean });
  assert.deepEqual(r.synced, SPORTS);
}));

test('tokens: a token release (canonical changed on main) has a route: each sport bringing the new copy is kept', () => withRoot((root) => {
  const next = `${readFileSync(join(root, 'assets', 'design-tokens.css'), 'utf8')}\n/* release 2 */\n`;
  writeFileSync(join(root, 'assets', 'design-tokens.css'), next);
  writeFileSync(join(root, 'assets', 'design-tokens.sha256'), `${sha(next)}  design-tokens.css\n`);
  const pulls = Object.fromEntries(SPORTS.map((s) => [s, { [TOKENS]: next }]));
  const r = simulateSync(root, pulls);
  assert.deepEqual(r.synced, SPORTS);
}));

test('a sport folder missing from the tree is held, not passed', () => withRoot((root) => {
  rmSync(join(root, 'nfl'), { recursive: true, force: true });
  const r = simulateSync(root, { mlb: clean });
  assert.deepEqual(Object.keys(r.held), ['nfl']);
  assert.match(r.held.nfl, /nfl\/ folder is missing/);
}));

test('tokens: a token check that throws (copy turned into a folder) is held as could-not-run, not kept', () => withRoot((root) => {
  // Baseline green. The check exits 1 with no FAIL line, so a FAIL-set
  // compare alone would find nothing new and keep the pull.
  rmSync(join(root, 'nba', ...TOKENS.split('/')));
  const r2 = simulateSync(root, { nba: { [TOKENS + '/x']: 'a folder now\n' } });
  // (This harness's undo leaves the new folder behind, so the sports after
  // nba are held the same way; git reset in the workflow removes it.)
  assert.ok(!r2.synced.includes('nba') && r2.held.nba, JSON.stringify(r2));
  assert.match(r2.held.nba, /^could not run \(exit 11\): /);
  assert.match(r2.held.nba, /design-token check could not run/);
}));

test('tokens: a sport already drifted that pulls a different wrong copy is held (the FAIL line carries the hash; holding is the safe side)', () => withRoot((root) => {
  drift(root, 'nba');
  const r = simulateSync(root, { nba: { [TOKENS]: '/* another wrong copy */\n' } });
  assert.deepEqual(Object.keys(r.held), ['nba']);
  assert.match(r.held.nba, /failures new with the nba pull/);
}));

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
