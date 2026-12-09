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
 *          shared-ui/_test/foShared.test.ts -> <web>/tests/unit/foShared.test.ts
 * --check writes nothing and exits 1 if any target differs from the source
 * (missing, edited, or extra files in components/fo-shared/).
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
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
// SHARED_UI_SRC lets the test point the script at a scratch source.
const SRC = process.env.SHARED_UI_SRC ? resolve(process.env.SHARED_UI_SRC) : join(ROOT, 'shared-ui');
const args = process.argv.slice(2);
const check = args[0] === '--check';
const targets = check ? args.slice(1) : args;
if (targets.length === 0) {
  console.error('usage: node tools/sync-fo-shared-ui.mjs [--check] <sport web dir> [...]');
  process.exit(2);
}
if (!check) {
  const mirrors = ['mlb', 'nba', 'nfl', 'wnba'].map((s) => join(ROOT, s).toLowerCase());
  for (const t of targets.map((x) => resolve(x).toLowerCase())) {
    if (mirrors.some((m) => t === m || t.startsWith(m + '\\') || t.startsWith(m + '/'))) {
      console.error(`refusing to write into this repo's subtree mirror: ${t}\n` +
        'sync into a sport-repo worktree instead; the mirror updates on the next subtree pull.');
      process.exit(2);
    }
  }
}

const sha = (p) => createHash('sha256').update(readFileSync(p)).digest('hex');
const FILES = [
  ...readdirSync(SRC).filter((f) => statSync(join(SRC, f)).isFile()).sort()
    .map((f) => [f, `components/fo-shared/${f}`]),
  ['_test/foShared.test.ts', 'tests/unit/foShared.test.ts'],
];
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
    const dir = join(web, 'components/fo-shared');
    if (existsSync(dir)) for (const f of readdirSync(dir)) {
      if (!FILES.some(([, to]) => to === `components/fo-shared/${f}`)) problems.push(`extra components/fo-shared/${f}`);
    }
    const mf = join(web, 'lib/fo-shared.json');
    if (!existsSync(mf) || readFileSync(mf, 'utf8') !== manifestText) problems.push('stale lib/fo-shared.json');
    if (problems.length) { bad++; console.error(`DRIFT ${web}\n  ${problems.join('\n  ')}`); }
    else console.log(`ok    ${web}`);
    continue;
  }
  const dir = join(web, 'components/fo-shared');
  if (existsSync(dir)) for (const f of readdirSync(dir)) {
    if (!FILES.some(([, to]) => to === `components/fo-shared/${f}`)) rmSync(join(dir, f));
  }
  for (const [from, to] of FILES) {
    mkdirSync(dirname(join(web, to)), { recursive: true });
    copyFileSync(join(SRC, from), join(web, to));
  }
  mkdirSync(join(web, 'lib'), { recursive: true });
  writeFileSync(join(web, 'lib/fo-shared.json'), manifestText);
  console.log(`synced ${FILES.length} files -> ${web}`);
}
process.exit(bad ? 1 : 0);
