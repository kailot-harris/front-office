#!/usr/bin/env node
/**
 * Vendored copies of the aggregator's forecast-ledger check (deploy gate 5),
 * Win Probability Added check (deploy gate 6), kailot-harris/front-office#357,
 * and standard-scores check (deploy gate 7, front-office#381; run here through
 * the local wrapper standard_scores_repo_check.mjs, which is not vendored).
 *
 * The aggregator (kailot-harris/front-office) owns these eight files. Never edit
 * the copies here: change them there, then re-pin this folder at the new commit:
 *
 *   node tools/fo-contract-checks/sync.mjs <40-character front-office commit sha>
 *
 * That downloads each file byte for byte from raw.githubusercontent.com at that
 * commit into scripts/ and schemas/ (the scripts find their schemas at
 * ../schemas/, so the two folders must stay side by side) and rewrites
 * manifest.json with the commit and each file's sha256. Commit the result on its
 * own, so a pin bump is easy to see and to revert.
 *
 *   node tools/fo-contract-checks/sync.mjs --verify
 *
 * re-hashes the copies here against manifest.json and exits 1 on any mismatch
 * or missing file. CI runs it before the checks; tests/test_fo_contract_checks_vendor.R
 * checks the same thing from the R suite.
 */
import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const MANIFEST = join(HERE, 'manifest.json');
const REPOSITORY = 'kailot-harris/front-office';
// Paths are the same in front-office and here (relative to this folder).
const FILES = [
  'scripts/forecast_ledger_check.mjs',
  'scripts/wpa_check.mjs',
  'schemas/forecast_ledger.schema.json',
  'schemas/forecast_ledger_corrections.schema.json',
  'schemas/player_wpa.schema.json',
  'schemas/wpa_game.schema.json',
  'scripts/standard_scores_check.mjs',
  'schemas/standard_scores.schema.json',
];

const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');

function verify() {
  if (!existsSync(MANIFEST)) {
    console.error(`fo-contract-checks: ${MANIFEST} is missing`);
    return 1;
  }
  const manifest = JSON.parse(readFileSync(MANIFEST, 'utf8'));
  let bad = 0;
  for (const rel of FILES) {
    const want = manifest.files?.[rel];
    const path = join(HERE, rel);
    if (!want) { console.error(`  [MISSING] ${rel}: not listed in manifest.json`); bad++; continue; }
    if (!existsSync(path)) { console.error(`  [MISSING] ${rel}: file not found`); bad++; continue; }
    const have = sha256(readFileSync(path));
    if (have !== want) {
      console.error(`  [CHANGED] ${rel}: sha256 ${have} does not match manifest ${want}`);
      bad++;
    } else {
      console.log(`  [OK]      ${rel}`);
    }
  }
  if (bad) {
    console.error(`fo-contract-checks: ${bad} file(s) differ from ${REPOSITORY}@${manifest.commit}. ` +
      'Do not edit the copies; re-run sync.mjs at a front-office commit instead.');
    return 1;
  }
  console.log(`fo-contract-checks: ${FILES.length} file(s) match ${REPOSITORY}@${manifest.commit}`);
  return 0;
}

async function sync(commit) {
  const files = {};
  for (const rel of FILES) {
    const url = `https://raw.githubusercontent.com/${REPOSITORY}/${commit}/${rel}`;
    const res = await fetch(url);
    if (!res.ok) throw new Error(`GET ${url} -> HTTP ${res.status}`);
    const buf = Buffer.from(await res.arrayBuffer());
    mkdirSync(dirname(join(HERE, rel)), { recursive: true });
    writeFileSync(join(HERE, rel), buf);
    files[rel] = sha256(buf);
  }
  const manifest = { repository: REPOSITORY, commit, files };
  writeFileSync(MANIFEST, JSON.stringify(manifest, null, 2) + '\n');
  console.log(`fo-contract-checks: copied ${FILES.length} file(s) from ${REPOSITORY}@${commit}`);
}

const arg = process.argv[2];
if (arg === '--verify') {
  process.exit(verify());
} else if (arg && /^[0-9a-f]{40}$/.test(arg)) {
  sync(arg).catch((e) => { console.error(`fo-contract-checks: ${e.message}`); process.exit(1); });
} else {
  console.error('usage: node tools/fo-contract-checks/sync.mjs <40-character commit sha> | --verify');
  process.exit(2);
}
