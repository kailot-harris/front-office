// Tests for tools/sync-fo-shared-ui.mjs. Run: node --test tools/test_sync_fo_shared_ui.mjs
// Uses scratch directories only; never writes into shared-ui/ or the subtree mirrors.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { cpSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync, appendFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SCRIPT = join(ROOT, 'tools', 'sync-fo-shared-ui.mjs');

function run(args, env = {}) {
  return spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8', env: { ...process.env, ...env } });
}
function scratchWeb() {
  const web = join(mkdtempSync(join(tmpdir(), 'fo-shared-')), 'web');
  mkdirSync(web, { recursive: true });
  writeFileSync(join(web, 'package.json'), '{}\n');
  return web;
}
function scratchSrc() {
  const src = join(mkdtempSync(join(tmpdir(), 'fo-shared-src-')), 'shared-ui');
  cpSync(join(ROOT, 'shared-ui'), src, { recursive: true });
  return src;
}

test('sync then --check passes, and the copies are byte-identical', () => {
  const web = scratchWeb();
  assert.equal(run([web]).status, 0);
  assert.equal(run(['--check', web]).status, 0);
  assert.deepEqual(readFileSync(join(web, 'components/fo-shared/index.ts')), readFileSync(join(ROOT, 'shared-ui/index.ts')));
  assert.ok(existsSync(join(web, 'tests/unit/foShared.test.ts')));
});

test('--check fails on an edited copy', () => {
  const web = scratchWeb();
  run([web]);
  appendFileSync(join(web, 'components/fo-shared/HubTabs.tsx'), '\n// local edit\n');
  const r = run(['--check', web]);
  assert.equal(r.status, 1);
  assert.match(r.stderr, /differs components\/fo-shared\/HubTabs.tsx/);
});

test('--check fails on an extra file and when the source changes', () => {
  const web = scratchWeb();
  run([web]);
  writeFileSync(join(web, 'components/fo-shared/Extra.tsx'), 'x');
  assert.match(run(['--check', web]).stderr, /extra components\/fo-shared\/Extra.tsx/);

  const web2 = scratchWeb();
  run([web2]);
  const src = scratchSrc();
  appendFileSync(join(src, 'index.ts'), '\n');
  const r = run(['--check', web2], { SHARED_UI_SRC: src });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /stale lib\/fo-shared.json/);
});

test('refuses to write into the subtree mirrors', () => {
  const r = run([join(ROOT, 'nba', 'web')]);
  assert.equal(r.status, 2);
  assert.match(r.stderr, /refusing to write/);
});

test('--mirrors passes when copies agree even if shared-ui/ moved on, fails on a hand edit', () => {
  const a = scratchWeb(), b = scratchWeb();
  run([a]); run([b]);
  // shared-ui/ changes on a branch: --check goes red, --mirrors stays green.
  const src = scratchSrc();
  appendFileSync(join(src, 'index.ts'), '\n');
  assert.equal(run(['--check', a], { SHARED_UI_SRC: src }).status, 1);
  assert.equal(run(['--mirrors', a, b], { SHARED_UI_SRC: src }).status, 0);
  // A hand edit in one sport's copy fails --mirrors.
  appendFileSync(join(b, 'components/fo-shared/HubTabs.tsx'), '\n// hand edit\n');
  const r = run(['--mirrors', a, b]);
  assert.equal(r.status, 1);
  assert.match(r.stderr, /differs from its manifest components\/fo-shared\/HubTabs.tsx/);
});

test('--mirrors fails when one sport synced a different version', () => {
  const a = scratchWeb(), b = scratchWeb();
  run([a]);
  const src = scratchSrc();
  appendFileSync(join(src, 'index.ts'), '\n');
  run([b], { SHARED_UI_SRC: src });
  const r = run(['--mirrors', a, b]);
  assert.equal(r.status, 1);
  assert.match(r.stderr, /manifest differs from/);
});

test('the four subtree mirrors agree with each other', () => {
  const webs = ['mlb', 'nba', 'nfl', 'wnba'].map((s) => join(ROOT, s, 'web'));
  const r = run(['--mirrors', ...webs]);
  assert.equal(r.status, 0, r.stderr);
});

// Advisory, like the --check CI step: red while a shared-UI change is mid-release
// (see the release order in tools/sync-fo-shared-ui.mjs). Set SHARED_UI_STRICT=1
// to enforce it, e.g. before merging a shared-ui/ PR.
test('the four subtree mirrors match shared-ui/', { skip: process.env.SHARED_UI_STRICT !== '1' && 'advisory; set SHARED_UI_STRICT=1' }, () => {
  const webs = ['mlb', 'nba', 'nfl', 'wnba'].map((s) => join(ROOT, s, 'web'));
  const r = run(['--check', ...webs]);
  assert.equal(r.status, 0, r.stderr);
});
