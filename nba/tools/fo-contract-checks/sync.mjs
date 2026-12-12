#!/usr/bin/env node
/**
 * Vendored copies of the front-office aggregator's forecast-ledger check (deploy
 * gate 5) and Win Probability Added check (gate 6), front-office#357.
 *
 * The aggregator (kailot-harris/front-office) owns scripts/ and schemas/ in this
 * folder. They are byte-for-byte copies at one pinned commit, recorded with each
 * file's sha256 in manifest.json. Never edit a copy here: change it in
 * front-office, then re-pin.
 *
 *   node tools/fo-contract-checks/sync.mjs <40-char front-office commit>
 *       fetch the six files at that commit and rewrite manifest.json
 *   node tools/fo-contract-checks/sync.mjs --check
 *       verify every file against manifest.json; exit 1 on any mismatch
 *
 * tools/publish_web.R (assertion V) and tests/test_fo_contract_checks_vendor.R
 * run the same hash check in R; CI runs --check before running the checks.
 * Plain Node 22, no packages.
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const MANIFEST = join(HERE, 'manifest.json');
const SOURCE_REPO = 'kailot-harris/front-office';
// Paths are the same in front-office and here (scripts/ beside schemas/, which
// the scripts rely on to find their schemas).
const FILES = [
  'scripts/forecast_ledger_check.mjs',
  'scripts/wpa_check.mjs',
  'schemas/forecast_ledger.schema.json',
  'schemas/forecast_ledger_corrections.schema.json',
  'schemas/player_wpa.schema.json',
  'schemas/wpa_game.schema.json',
];

const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');

function check() {
  const manifest = JSON.parse(readFileSync(MANIFEST, 'utf8'));
  const problems = [];
  const listed = Object.keys(manifest.files || {});
  for (const f of FILES) if (!listed.includes(f)) problems.push(`${f}: not listed in manifest.json`);
  for (const [f, { sha256: want }] of Object.entries(manifest.files || {})) {
    const p = join(HERE, f);
    if (!existsSync(p)) { problems.push(`${f}: missing`); continue; }
    const got = sha256(readFileSync(p));
    if (got !== want) problems.push(`${f}: sha256 ${got} does not match manifest.json ${want} (edited locally? re-pin with sync.mjs)`);
  }
  if (problems.length) {
    for (const p of problems) console.error(`fo-contract-checks: ${p}`);
    process.exitCode = 1;
  } else {
    console.log(`fo-contract-checks: ${listed.length} file(s) match manifest.json (${SOURCE_REPO}@${manifest.source_commit})`);
  }
}

async function sync(commit) {
  if (!/^[0-9a-f]{40}$/.test(commit)) {
    console.error('fo-contract-checks: give the full 40-character front-office commit SHA');
    process.exitCode = 2;
    return;
  }
  const files = {};
  for (const f of FILES) {
    const url = `https://raw.githubusercontent.com/${SOURCE_REPO}/${commit}/${f}`;
    const res = await fetch(url, { signal: AbortSignal.timeout(30000) });
    if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
    const buf = Buffer.from(await res.arrayBuffer());
    mkdirSync(dirname(join(HERE, f)), { recursive: true });
    writeFileSync(join(HERE, f), buf);
    files[f] = { sha256: sha256(buf) };
  }
  const manifest = { source_repo: SOURCE_REPO, source_commit: commit, files };
  writeFileSync(MANIFEST, JSON.stringify(manifest, null, 2) + '\n');
  console.log(`fo-contract-checks: copied ${FILES.length} files from ${SOURCE_REPO}@${commit}`);
}

const arg = process.argv[2];
if (arg === '--check') check();
else if (arg && !arg.startsWith('--')) await sync(arg);
else {
  console.error('usage: node tools/fo-contract-checks/sync.mjs <front-office commit sha> | --check');
  process.exitCode = 2;
}
