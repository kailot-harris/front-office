#!/usr/bin/env node
/**
 * Copy the shared UI source (this repo's shared-ui/) into sport web apps,
 * byte for byte, and record sha256 hashes in <web>/lib/fo-shared.json
 * (front-office#274, spec 2026-12-08 decision 10; follows web/scripts/sync-fo-theme.mjs).
 * Moved here from the unversioned front-office/fo-shared-ui/ folder on 2026-12-09.
 *
 *   node tools/sync-fo-shared-ui.mjs <sport web dir> [...more]
 *   node tools/sync-fo-shared-ui.mjs --check <sport web dir> [...more]
 *
 * Copies:  shared-ui/*                    -> <web>/components/fo-shared/*
 *          shared-ui/live/**              -> <web>/components/fo-shared/live/** (front-office#352)
 *          shared-ui/_test/*.test.ts      -> <web>/tests/unit/*.test.ts (node; foShared.test.ts and others)
 *          shared-ui/_test/*.test.tsx     -> <web>/tests/components/*.test.tsx (jsdom)
 * --check writes nothing and exits 1 if any target differs from the source
 * (missing, edited, or extra files anywhere under components/fo-shared/).
 * Per-sport values live in <web>/lib/foSportConfig.ts, which this never touches.
 *
 * Sync targets are sport-repo checkouts (worktrees), never this repo's own
 * mlb/ nba/ nfl/ wnba/ subtree mirrors: those are overwritten by the next
 * subtree pull, so writing there is refused. --check against the mirrors is
 * fine and is what CI runs (check-shared-file-drift.yml).
 *
 * The manifest's `source` string is kept as 'front-office/fo-shared-ui' on
 * purpose: changing it would mark every sport's lib/fo-shared.json stale.
 * Update it together with the next real sync to all four sports.
 */
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, realpathSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
// SHARED_UI_SRC lets the test point the script at a scratch source.
const SRC = process.env.SHARED_UI_SRC ? resolve(process.env.SHARED_UI_SRC) : join(ROOT, 'shared-ui');
const args = process.argv.slice(2);
const check = args[0] === '--check';
const mirrorsMode = args[0] === '--mirrors';
const targets = (check || mirrorsMode) ? args.slice(1) : args;
if (targets.length === 0) {
  console.error('usage: node tools/sync-fo-shared-ui.mjs [--check | --mirrors] <sport web dir> [...]');
  process.exit(2);
}
const sha = (p) => createHash('sha256').update(readFileSync(p)).digest('hex');
/** Every file under dir, as forward-slash paths relative to dir, sorted. */
const walk = (dir) => {
  if (!existsSync(dir)) return [];
  const out = [];
  const visit = (d) => {
    for (const e of readdirSync(d, { withFileTypes: true })) {
      const p = join(d, e.name);
      if (e.isDirectory()) visit(p);
      else out.push(relative(dir, p).split(sep).join('/'));
    }
  };
  visit(dir);
  return out.sort();
};
/** Removes empty folders under dir (not dir itself). */
const pruneEmpty = (dir) => {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    if (!e.isDirectory()) continue;
    const p = join(dir, e.name);
    pruneEmpty(p);
    if (readdirSync(p).length === 0) rmSync(p, { recursive: true });
  }
};

// --mirrors: the copies must agree with EACH OTHER and with their own
// lib/fo-shared.json, but not necessarily with shared-ui/ on this branch.
// This is the required CI check. Comparing against shared-ui/ would go red on
// every shared-UI change until all four sports re-sync and the subtree pulls
// land, so that comparison (--check) runs advisory-only in CI.
// Release order for a shared-UI change: (1) PR here changing shared-ui/;
// (2) sync from that branch into each sport worktree, merge the four sport PRs;
// (3) subtree pulls land here; (4) merge the shared-ui/ PR once --check is green.
if (mirrorsMode) {
  const seen = [];
  let bad = 0;
  for (const web of targets.map((t) => resolve(t))) {
    const mf = join(web, 'lib/fo-shared.json');
    if (!existsSync(mf)) { console.error(`DRIFT ${web}\n  missing lib/fo-shared.json`); bad++; continue; }
    const text = readFileSync(mf, 'utf8');
    const problems = [];
    let files = {};
    try { files = JSON.parse(text).files || {}; } catch { problems.push('unreadable lib/fo-shared.json'); }
    for (const [to, h] of Object.entries(files)) {
      const p = join(web, to);
      if (!existsSync(p)) problems.push(`missing ${to}`);
      else if (sha(p) !== h) problems.push(`differs from its manifest ${to}`);
    }
    for (const f of walk(join(web, 'components/fo-shared'))) {
      if (!(`components/fo-shared/${f}` in files)) problems.push(`extra components/fo-shared/${f}`);
    }
    if (seen.length && seen[0].text !== text) problems.push(`manifest differs from ${seen[0].web}`);
    seen.push({ web, text });
    if (problems.length) { bad++; console.error(`DRIFT ${web}\n  ${problems.join('\n  ')}`); }
    else console.log(`ok    ${web}`);
  }
  process.exit(bad ? 1 : 0);
}
if (!check) {
  // realpath both sides so a junction or symlink into a mirror is caught too.
  const real = (p) => (existsSync(p) ? realpathSync(p) : resolve(p)).toLowerCase();
  const mirrors = ['mlb', 'nba', 'nfl', 'wnba'].map((s) => real(join(ROOT, s)));
  for (const t of targets.map(real)) {
    if (mirrors.some((m) => t === m || t.startsWith(m + '\\') || t.startsWith(m + '/'))) {
      console.error(`refusing to write into this repo's subtree mirror: ${t}\n` +
        'sync into a sport-repo worktree instead; the mirror updates on the next subtree pull.');
      process.exit(2);
    }
  }
}

const FILES = [
  ...readdirSync(SRC).filter((f) => statSync(join(SRC, f)).isFile()).sort()
    .map((f) => [f, `components/fo-shared/${f}`]),
  // Shared live models and their fixtures (front-office#352, #353), subfolders included.
  ...walk(join(SRC, 'live')).map((f) => [`live/${f}`, `components/fo-shared/live/${f}`]),
  // Node tests run in each sport's node vitest project (tests/unit/**): the drift check
  // foShared.test.ts, and the live win-probability parity test.
  ...readdirSync(join(SRC, '_test')).filter((f) => f.endsWith('.test.ts')).sort()
    .map((f) => [`_test/${f}`, `tests/unit/${f}`]),
  // Component tests run in each sport's jsdom vitest project (tests/components/**).
  ...readdirSync(join(SRC, '_test')).filter((f) => f.endsWith('.test.tsx')).sort()
    .map((f) => [`_test/${f}`, `tests/components/${f}`]),
];
const TARGETS = new Set(FILES.map(([, to]) => to));
const manifestText = (JSON.stringify({
  source: 'front-office/fo-shared-ui',
  files: Object.fromEntries(FILES.map(([from, to]) => [to, sha(join(SRC, from))])),
}, null, 2) + '\n');

let bad = 0;
for (const web of targets.map((t) => resolve(t))) {
  if (!existsSync(join(web, 'package.json'))) { console.error(`not a web app: ${web}`); process.exit(2); }
  if (check) {
    const problems = [];
    for (const [from, to] of FILES) {
      const p = join(web, to);
      if (!existsSync(p)) problems.push(`missing ${to}`);
      else if (sha(p) !== sha(join(SRC, from))) problems.push(`differs ${to}`);
    }
    for (const f of walk(join(web, 'components/fo-shared'))) {
      if (!TARGETS.has(`components/fo-shared/${f}`)) problems.push(`extra components/fo-shared/${f}`);
    }
    const mf = join(web, 'lib/fo-shared.json');
    if (!existsSync(mf) || readFileSync(mf, 'utf8') !== manifestText) problems.push('stale lib/fo-shared.json');
    if (problems.length) { bad++; console.error(`DRIFT ${web}\n  ${problems.join('\n  ')}`); }
    else console.log(`ok    ${web}`);
    continue;
  }
  const dir = join(web, 'components/fo-shared');
  for (const f of walk(dir)) {
    if (!TARGETS.has(`components/fo-shared/${f}`)) rmSync(join(dir, f));
  }
  if (existsSync(dir)) pruneEmpty(dir);
  for (const [from, to] of FILES) {
    mkdirSync(dirname(join(web, to)), { recursive: true });
    copyFileSync(join(SRC, from), join(web, to));
  }
  mkdirSync(join(web, 'lib'), { recursive: true });
  writeFileSync(join(web, 'lib/fo-shared.json'), manifestText);
  console.log(`synced ${FILES.length} files -> ${web}`);
}
process.exit(bad ? 1 : 0);
