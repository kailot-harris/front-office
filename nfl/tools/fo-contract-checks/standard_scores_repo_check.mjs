#!/usr/bin/env node
/**
 * Run the aggregator's standard-scores check (deploy gate 7, front-office#381)
 * against this sport checkout, the way scripts/forecast_ledger_check.mjs and
 * scripts/wpa_check.mjs run with --sport/--repo (front-office#357).
 *
 * The vendored scripts/standard_scores_check.mjs (byte-for-byte, pinned by
 * manifest.json; never edit it) only takes a front-office root and reads
 * <root>/<sport>/web/public/data. A sport checkout keeps its data at
 * <repo>/web/public/data, so this wrapper (owned here, not vendored) calls the
 * check's exported checkStandardScoresFiles() with the checkout's parent as the
 * root and the checkout's folder name as the "sport" folder. It checks exactly
 * the files the deploy would.
 *
 *   node tools/fo-contract-checks/standard_scores_repo_check.mjs --sport nfl --repo <dir>
 *
 * Exit 0: every file that carries a standard_scores block passes (or none
 * does); 1: at least one fails; 2: bad arguments.
 */
import path from 'node:path';
import fs from 'node:fs';
import { checkStandardScoresFiles } from './scripts/standard_scores_check.mjs';

function arg(name) {
  const i = process.argv.indexOf(name);
  return i > 0 && i + 1 < process.argv.length ? process.argv[i + 1] : null;
}

const sport = arg('--sport');
const repo = arg('--repo');
if (!sport || !repo || !fs.existsSync(path.join(repo, 'web', 'public', 'data'))) {
  console.error('usage: standard_scores_repo_check.mjs --sport <sport> --repo <sport checkout with web/public/data>');
  process.exit(2);
}
const abs = path.resolve(repo);
const res = checkStandardScoresFiles(path.dirname(abs), { sports: [path.basename(abs)] });
for (const s of res.sports) {
  console.log(`${s.status.toUpperCase()} ${sport} (${s.filesWithBlock} of ${s.filesScanned} file(s) carry standard_scores)`);
  for (const e of s.errors) console.log(`  error: ${e}`);
  for (const w of s.warnings) console.log(`  warn: ${w}`);
}
process.exitCode = res.blocked ? 1 : 0;
