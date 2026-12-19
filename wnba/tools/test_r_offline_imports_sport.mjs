#!/usr/bin/env node
/**
 * Sport-repo tests for tools/check_r_offline_imports.mjs (front-office#498).
 *
 * SHARED FILE: byte-identical in all four sport repos (the aggregator's
 * tools/check_shared_file_drift.mjs compares them). The scanner beside it is
 * a byte-identical copy of the aggregator's own tools/check_r_offline_imports.mjs;
 * change it there first, then copy it here in all four repos.
 *
 * 1. This repo, as it is, passes (with its own tools/r_offline_imports_allowlist.json).
 * 2. Planted faults in a scratch tree fail: a library()/require() of a heavy
 *    fetch package, a stale allow-list entry. Exemptions still hold:
 *    requireNamespace(), comments and strings, tests/, archive/, renv/.
 * 3. A check that cannot run exits 2, never 0.
 *
 * Usage: node tools/test_r_offline_imports_sport.mjs <mlb|nba|nfl|wnba>
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO = join(__dirname, '..');
const SCANNER = join(__dirname, 'check_r_offline_imports.mjs');
const SPORT = process.argv[2];
if (!['mlb', 'nba', 'nfl', 'wnba'].includes(SPORT)) {
  console.error('usage: node tools/test_r_offline_imports_sport.mjs <mlb|nba|nfl|wnba>');
  process.exit(2);
}

function scan(root, sport = SPORT) {
  const r = spawnSync(process.execPath, [SCANNER, '--sport-repo', sport, '--root', root], {
    encoding: 'utf8',
    env: { ...process.env, OFFLINE_R_GUARD_ROOT: '', OFFLINE_R_GUARD_ALLOWLIST: '' },
  });
  return { status: r.status, out: `${r.stdout}${r.stderr}` };
}

function withTree(files, fn) {
  const root = mkdtempSync(join(tmpdir(), 'r-offline-sport-'));
  try {
    for (const [rel, content] of Object.entries(files)) {
      mkdirSync(dirname(join(root, rel)), { recursive: true });
      writeFileSync(join(root, rel), content);
    }
    return fn(scan(root));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const list = (entries) => JSON.stringify({ schema_version: '1.0', entries });

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

test(`this ${SPORT} repo passes as it is`, () => {
  const r = scan(REPO);
  assert.equal(r.status, 0, r.out);
  assert.match(r.out, /0 violations, 0 stale/);
});

test('planted library(hoopR) in a research tool fails, with its repo path', () => {
  withTree({ 'tools/planted_study.R': 'x <- 1\nlibrary(hoopR)\n' }, (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /  - tools\/planted_study\.R:2 library\(hoopR\)/);
  });
});

test('planted require("nflreadr") and library(package = wehoop) fail', () => {
  withTree({ 'R/a.R': 'require("nflreadr")\n', 'b.R': 'library(package = wehoop)\n' }, (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /R\/a\.R:1 require\(nflreadr\)/);
    assert.match(r.out, /b\.R:1 library\(wehoop\)/);
  });
});

test('requireNamespace(), comments, strings, tests/, archive/, renv/ are not flagged', () => {
  withTree({
    'tools/ok.R': 'if (!requireNamespace("baseballr", quietly = TRUE)) stop("x")\n# library(hoopR)\nm <- "library(nflfastR)"\n',
    'tests/t.R': 'library(hoopR)\n',
    'archive/old.R': 'library(nflfastR)\n',
    'renv/lib.R': 'library(baseballr)\n',
  }, (r) => assert.equal(r.status, 0, r.out));
});

test('an allow-listed line passes; the entry going stale fails', () => {
  const entry = [{ file: 'daily_ingest.R', line: 1, package: 'hoopR', reason: 'reviewed legacy import' }];
  withTree({ 'daily_ingest.R': 'library(hoopR)\n', 'tools/r_offline_imports_allowlist.json': list(entry) },
    (r) => assert.equal(r.status, 0, r.out));
  withTree({ 'daily_ingest.R': 'requireNamespace("hoopR")\n', 'tools/r_offline_imports_allowlist.json': list(entry) }, (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /STALE allow-list entry daily_ingest\.R:1/);
  });
});

test('a check that cannot run exits 2 (broken allow-list)', () => {
  withTree({ 'x.R': 'x <- 1\n', 'tools/r_offline_imports_allowlist.json': '{ not json' }, (r) => {
    assert.equal(r.status, 2, r.out);
    assert.match(r.out, /could not run/);
  });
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
