#!/usr/bin/env node
/**
 * Unit tests for tools/check_r_offline_imports.mjs.
 *
 * Plain Node (`node:assert/strict`) with isolated temp directories; the sport
 * subtrees (mlb/, nba/, nfl/, wnba/) are never modified.
 *
 * Usage:
 *   node tools/test_check_r_offline_imports.mjs
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const GUARD = join(__dirname, 'check_r_offline_imports.mjs');

function runGuard(env = {}, args = []) {
  const res = spawnSync(process.execPath, [GUARD, ...args], {
    encoding: 'utf8',
    env: { ...process.env, ...env },
  });
  return { status: res.status, out: `${res.stdout}${res.stderr}` };
}

function withWorkspace(files, entries, fn, args = []) {
  const root = mkdtempSync(join(tmpdir(), 'fo-r-offline-guard-'));
  try {
    for (const [rel, content] of Object.entries(files)) {
      const p = join(root, rel);
      mkdirSync(dirname(p), { recursive: true });
      writeFileSync(p, content);
    }
    const allow = join(root, 'allowlist.json');
    writeFileSync(allow, JSON.stringify({ schema_version: '1.0', entries }, null, 2));
    return fn(runGuard({ OFFLINE_R_GUARD_ROOT: root, OFFLINE_R_GUARD_ALLOWLIST: allow }, args), root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

test('current repository passes with seeded allow-list', () => {
  const r = runGuard({ OFFLINE_R_GUARD_ROOT: '', OFFLINE_R_GUARD_ALLOWLIST: '' });
  assert.equal(r.status, 0, r.out);
  assert.match(r.out, /0 violations, 0 stale/);
});

test('fails on un-allowlisted library(hoopR)', () => {
  withWorkspace({ 'nba/x.R': 'x <- 1\nlibrary(hoopR)\n' }, [], (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /nba\/x\.R:2 library\(hoopR\)/);
  });
});

test('fails on un-allowlisted require("nflreadr")', () => {
  withWorkspace({ 'nfl/y.R': 'require("nflreadr")\n' }, [], (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /nfl\/y\.R:1 require\(nflreadr\)/);
  });
});

test('allow-listed hit passes', () => {
  withWorkspace(
    { 'wnba/z.R': 'suppressPackageStartupMessages({\n  library(wehoop)\n})\n' },
    [{ file: 'wnba/z.R', line: 2, package: 'wehoop', reason: 'reviewed legacy import' }],
    (r) => assert.equal(r.status, 0, r.out)
  );
});

test('lazy requireNamespace("hoopR") and non-heavy packages are allowed', () => {
  const src = [
    'if (!requireNamespace("hoopR", quietly = TRUE)) stop("need hoopR")',
    'library(dplyr)',
    'x <- hoopR::load_nba_pbp(2025)',
  ].join('\n');
  withWorkspace({ 'nba/lazy.R': src }, [], (r) => assert.equal(r.status, 0, r.out));
});

test('ignores library() inside # comments and string literals', () => {
  const src = [
    '# library(hoopR)',
    'x <- 1 # require(nflreadr)',
    'msg <- "run library(baseballr) first # not a comment"',
    "y <- 'library(wehoop)'",
  ].join('\n');
  withWorkspace({ 'mlb/c.R': src }, [], (r) => assert.equal(r.status, 0, r.out));
});

test('fails on stale allow-list entry', () => {
  withWorkspace(
    { 'nba/migrated.R': 'requireNamespace("hoopR", quietly = TRUE)\n' },
    [{ file: 'nba/migrated.R', line: 1, package: 'hoopR', reason: 'was library(hoopR) before migration' }],
    (r) => {
      assert.equal(r.status, 1, r.out);
      assert.match(r.out, /STALE allow-list entry nba\/migrated\.R:1/);
    }
  );
});

test('skips tests/, archive/, renv/ directories', () => {
  withWorkspace(
    {
      'nba/tests/t.R': 'library(hoopR)\n',
      'nfl/archive/old.R': 'library(nflfastR)\n',
      'mlb/renv/lib.R': 'library(baseballr)\n',
      'wnba/ok.R': 'x <- 1\n',
    },
    [],
    (r) => assert.equal(r.status, 0, r.out)
  );
});

// --- front-office#498: one sport, sport-repo layout, sport-owned allow-lists ---

// Runs the guard on a scratch tree with no allow-list override, so sport-owned lists are read.
function withTree(files, args, fn) {
  const root = mkdtempSync(join(tmpdir(), 'fo-r-offline-guard-'));
  try {
    for (const [rel, content] of Object.entries(files)) {
      const p = join(root, rel);
      mkdirSync(dirname(p), { recursive: true });
      writeFileSync(p, content);
    }
    const central = join(root, 'central.json');
    if (!files['central.json']) writeFileSync(central, JSON.stringify({ entries: [] }));
    return fn(runGuard({ OFFLINE_R_GUARD_ROOT: '', OFFLINE_R_GUARD_ALLOWLIST: '' }, ['--root', root, ...(args.includes('--sport-repo') ? [] : ['--allowlist', central]), ...args]), root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const list = (entries) => JSON.stringify({ schema_version: '1.0', entries });

test('--sport limits the scan to one sport: a fault elsewhere does not fail it', () => {
  withWorkspace({ 'nba/ok.R': 'x <- 1\n', 'nfl/bad.R': 'library(nflreadr)\n' }, [], (r) => {
    assert.equal(r.status, 0, r.out);
    assert.match(r.out, /across nba \(/);
  }, ['--sport', 'nba']);
  withWorkspace({ 'nba/ok.R': 'x <- 1\n', 'nfl/bad.R': 'library(nflreadr)\n' }, [], (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /nfl\/bad\.R:1 library\(nflreadr\)/);
  }, ['--sport', 'nfl']);
});

test('--sport ignores central entries of other sports (no false stale)', () => {
  withWorkspace({ 'nba/ok.R': 'x <- 1\n' },
    [{ file: 'nfl/gone.R', line: 1, package: 'nflreadr', reason: 'entry of another sport' }],
    (r) => assert.equal(r.status, 0, r.out), ['--sport', 'nba']);
});

test('--sport-repo: planted library(hoopR) in a sport repo fails, path shown repo-relative', () => {
  withTree({ 'tools/study.R': 'library(hoopR)\n', 'R/ok.R': 'x <- 1\n' }, ['--sport-repo', 'nba'], (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /  - tools\/study\.R:1 library\(hoopR\)/);
  });
});

test('--sport-repo: the sport repo own allow-list is used; tests/ still skipped', () => {
  withTree({
    'daily_ingest.R': 'library(hoopR)\n',
    'tests/t.R': 'library(hoopR)\n',
    'tools/r_offline_imports_allowlist.json': list([{ file: 'daily_ingest.R', line: 1, package: 'hoopR', reason: 'reviewed legacy import' }]),
  }, ['--sport-repo', 'nba'], (r) => assert.equal(r.status, 0, r.out));
});

test('--sport-repo: a stale entry in the sport repo list fails', () => {
  withTree({
    'daily_ingest.R': 'requireNamespace("hoopR", quietly = TRUE)\n',
    'tools/r_offline_imports_allowlist.json': list([{ file: 'daily_ingest.R', line: 1, package: 'hoopR', reason: 'was library(hoopR) before migration' }]),
  }, ['--sport-repo', 'nba'], (r) => {
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /STALE allow-list entry daily_ingest\.R:1/);
  });
});

test('aggregator: a sport mirror carrying its own list replaces the central entries for that sport', () => {
  withTree({
    'nba/daily_ingest.R': 'requireNamespace("hoopR", quietly = TRUE)\n',
    'nba/tools/r_offline_imports_allowlist.json': list([]),
    'nfl/sync.R': 'library(nflreadr)\n',
    'central.json': list([
      { file: 'nba/daily_ingest.R', line: 1, package: 'hoopR', reason: 'migrated in the sport repo' },
      { file: 'nfl/sync.R', line: 1, package: 'nflreadr', reason: 'reviewed legacy import' },
    ]),
  }, [], (r) => assert.equal(r.status, 0, r.out));
});

test('a nested checkout (directory with its own .git) is skipped', () => {
  withTree({ 'R/ok.R': 'x <- 1\n', '.nba-worktrees/feature/.git': 'gitdir: elsewhere\n', '.nba-worktrees/feature/bad.R': 'library(hoopR)\n' },
    ['--sport-repo', 'nba'], (r) => assert.equal(r.status, 0, r.out));
});

test('the check that cannot run exits 2, not 1: unknown sport, bad allow-list', () => {
  withTree({}, ['--sport', 'cricket'], (r) => {
    assert.equal(r.status, 2, r.out);
    assert.match(r.out, /could not run/);
  });
  withTree({ 'x.R': 'x <- 1\n', 'tools/r_offline_imports_allowlist.json': '{ not json' }, ['--sport-repo', 'nfl'], (r) => assert.equal(r.status, 2, r.out));
});

test('each sport mirror that carries the scanner holds a byte-identical copy of this one', () => {
  const ROOT = join(__dirname, '..');
  const mine = readFileSync(GUARD).toString('utf8').replace(/\r\n/g, '\n');
  for (const sport of ['mlb', 'nba', 'nfl', 'wnba']) {
    const copy = join(ROOT, sport, 'tools', 'check_r_offline_imports.mjs');
    if (!existsSync(copy)) continue; // not adopted or not synced yet
    assert.equal(readFileSync(copy).toString('utf8').replace(/\r\n/g, '\n'), mine, `${sport}/tools/check_r_offline_imports.mjs differs from tools/check_r_offline_imports.mjs`);
  }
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
