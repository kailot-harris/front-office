#!/usr/bin/env node
/**
 * predeploy_gate.mjs
 *
 * CI-runnable pre-publish gate for deploy.yml (#98, part of #94 Phase 3.2).
 *
 * This is a deliberately lightweight, repo-local stand-in for the full
 * local-machine auditor at
 * `.agents/skills/front-office-audit/scripts/audit_site.mjs`. That script
 * lives one directory ABOVE this repo, in an untracked tooling directory on
 * a single developer's machine — it is not vendored into any git repo, so a
 * GitHub Actions runner (a fresh, isolated VM with no access to this
 * machine's filesystem) cannot reach it, clone it, or run it. Rather than
 * invent a way to ship that script to CI (there isn't a safe one — it would
 * mean either checking a local path into the workflow, which fails on every
 * runner, or standing up some new distribution channel, which is out of
 * scope for this issue), this script reimplements the two checks #98 calls
 * out as HARD gates using only what the aggregator repo already has
 * checked out in CI: the four vendored sport subtrees (mlb/, nba/, nfl/,
 * wnba/) produced by sync-sports.yml's `git subtree pull`.
 *
 * Hard gates (exit 1 blocks deploy):
 *   1. Uncommitted drift: `git status --porcelain` is non-empty anywhere in
 *      the checked-out tree after the sync/checkout step. On a clean deploy
 *      (the only path deploy.yml runs today) this is always empty, so the
 *      happy path is unaffected.
 *   2. Synthetic-data flags: scans for an explicit, opt-in marker,
 *      `SYNTHETIC-DATA-FLAG` (case-insensitive), in tracked files under the
 *      four sport subtrees and the aggregator's own source. NOTE: as of
 *      #98 there is no established, repo-wide convention for marking
 *      fabricated/synthetic data (see issue #98 and the `synthetic-data`
 *      GitHub label, which tracks issues, not a file-level marker). This
 *      check is intentionally a hook for a marker that does not exist yet
 *      in code today — it will simply find nothing until a convention is
 *      defined and adopted (tracked separately). It is included now, as a
 *      hard gate, so that landing a convention later requires zero workflow
 *      changes — just start writing the marker.
 *
 *   3. Fabrication idioms (#108): invokes `tools/check_fabrication_idioms.mjs`
 *      to scan `build_*.R` and `export_*.R` across mlb/, nba/, nfl/, wnba/ for
 *      unreviewed RNG, player-name literal overrides, affine box-score clamps,
 *      and unreviewed hard-coded metric vectors/tribbles.
 *
 *   4. Betting terms (#250): parses every published JSON file under each
 *      sport's `web/public/data/` (mlb, nba, nfl, wnba; recursive, so it
 *      covers per-game `wp_curves/` too) and blocks if any object key or
 *      string value contains a banned bet word. Keys and strings are split
 *      on snake_case, camelCase, hyphens, slashes and other punctuation and
 *      matched as whole words. The term list and its allow-list are recorded
 *      in CLAUDE.md ("Betting-term policy"); keep the two in sync.
 *      Since #342 it also scans the aggregator's own data contracts,
 *      every JSON file under `schemas/`, so a contract cannot introduce a banned key name
 *      before any sport publishes the file. The WPA files
 *      (`player_wpa.json`, `wpa_games/*.json`) sit under `web/public/data/`
 *      and are scanned with the rest.
 *      Since #317 it also scans the site search index (`search-index.json`),
 *      built in memory from nav/switcher.json and each sport's published
 *      teams_index.json and player_dna_profiles.json exactly as
 *      tools/build_search_index.mjs builds it at deploy (which also refuses
 *      to write an index with a banned term).
 *
 *   6. Win Probability Added (#342): runs scripts/wpa_check.mjs over each
 *      sport's `web/public/data/player_wpa.json` and
 *      `web/public/data/wpa_games/*.json`: schema
 *      (schemas/player_wpa.schema.json, schemas/wpa_game.schema.json), part
 *      sums, and the sum-to-team rule. A sport with no files yet only warns.
 *      Contract: docs/win-probability-added.md.
 *
 *   5. Forecast ledger (#298): runs scripts/forecast_ledger_check.mjs over
 *      each sport's `web/public/data/forecast_ledger.json`: schema
 *      (schemas/forecast_ledger.schema.json), genuine rows forecast before
 *      game_start, one row per game per kind, and append-only against the
 *      deployed ledger (fetched read-only from the live site) and against
 *      earlier versions in git (#356; needs fetch-depth in deploy.yml). If
 *      neither can be read the gate fails. Owner corrections in
 *      <sport>/data/forecast_ledger_corrections.json (#355) excuse an edited
 *      or withdrawn row; each one applied is printed, with the withdrawn
 *      count. A sport with no ledger yet only warns.
 *      Contract: docs/forecast-ledger.md.
 *
 *   7. Standard scores (#381): runs scripts/standard_scores_check.mjs over
 *      every published JSON under each sport's `web/public/data/` (recursive)
 *      that carries a `standard_scores` block (ZS-1 convention, section 3.6
 *      of docs/zscore-convention.md): block schema
 *      (schemas/standard_scores.schema.json), percentile in (0, 100) to 1 dp,
 *      z finite to 2 dp, null unless the stat is ranked (one exception: early
 *      reads of wpa_total, section 8 there), null for peer groups
 *      under 10, every new field's stat listed in the block, key names.
 *      Files without the block are skipped.
 *
 * Warn-only (never fails the build):
 *   - Accessibility findings are explicitly out of scope here per #98's
 *     acceptance criteria ("should not block on accessibility findings from
 *     #96 initially"). This script does not run any a11y checks at all; if
 *     #96 lands an a11y job, wire its output as a separate, non-blocking
 *     step/annotation rather than adding it here.
 *
 * Usage: node scripts/predeploy_gate.mjs
 * Exit code 0 = clear to deploy. Exit code 1 = blocked, see stdout for why.
 */

import { execFileSync, execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { checkForecastLedgers } from './forecast_ledger_check.mjs';
import { checkWpaFiles } from './wpa_check.mjs';
import { checkStandardScoresFiles } from './standard_scores_check.mjs';
import { buildSearchIndexFromRepo, INDEX_FILE } from '../tools/build_search_index.mjs';

const ROOT_DIR = process.cwd();
const SPORT_DIRS = ['mlb', 'nba', 'nfl', 'wnba'];
const SYNTHETIC_FLAG_PATTERN = /SYNTHETIC-DATA-FLAG/i;
// Keep this scan cheap and signal-only: text-ish source files, skip the
// usual noise directories so a huge node_modules/out/.next tree doesn't
// make every CI run slow.
const SCAN_EXTENSIONS = new Set(['.R', '.ts', '.tsx', '.js', '.jsx', '.mjs', '.md', '.json']);
const SKIP_DIR_NAMES = new Set(['node_modules', '.git', '.next', 'out', 'renv', '.venv', 'dist', 'build']);

function run(cmd, cwd = ROOT_DIR) {
  try {
    return execSync(cmd, { cwd, encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  } catch (err) {
    // git status/log should not normally throw; surface stderr if it does.
    return (err.stdout ? err.stdout.toString() : '') + (err.stderr ? err.stderr.toString() : '');
  }
}

function checkUncommittedDrift() {
  const findings = [];

  // Whole-tree check: catches drift anywhere, including the aggregator's
  // own files, not just the sport subtrees.
  const porcelain = run('git status --porcelain').trim();
  if (porcelain) {
    const lines = porcelain.split('\n').filter(Boolean);
    findings.push({
      scope: 'repo root',
      files: lines,
    });
  }

  return findings;
}

function walk(dir, visit) {
  let entries;
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const entry of entries) {
    if (SKIP_DIR_NAMES.has(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walk(full, visit);
    } else if (entry.isFile()) {
      visit(full);
    }
  }
}

function checkSyntheticDataFlags() {
  const flagged = [];
  const scanRoots = [...SPORT_DIRS.map((d) => path.join(ROOT_DIR, d)), ROOT_DIR];
  const seen = new Set();

  for (const root of scanRoots) {
    if (!fs.existsSync(root)) continue;
    walk(root, (filePath) => {
      if (seen.has(filePath)) return;
      const ext = path.extname(filePath);
      if (!SCAN_EXTENSIONS.has(ext)) return;
      // Don't scan this gate script itself (it legitimately mentions the
      // marker string in comments above) or any file under scripts/.
      if (filePath.includes(`${path.sep}scripts${path.sep}`)) return;
      seen.add(filePath);

      let content;
      try {
        content = fs.readFileSync(filePath, 'utf-8');
      } catch {
        return;
      }
      if (SYNTHETIC_FLAG_PATTERN.test(content)) {
        flagged.push(path.relative(ROOT_DIR, filePath));
      }
    });
  }

  return flagged;
}

export function guardSummaryLines(output) {
  return String(output || '')
    .split('\n')
    .map((line) => line.trimEnd())
    .filter((line) => line.trim() !== '' && !/^\s*\[(SCAN|EXCLUDED|SKIPPED)\]/.test(line));
}

function checkFabricationIdioms() {
  const guardPath = path.join(ROOT_DIR, 'tools', 'check_fabrication_idioms.mjs');
  if (!fs.existsSync(guardPath)) {
    return { ok: false, output: `Missing guard script: ${guardPath}` };
  }
  try {
    const stdout = execFileSync(process.execPath, [guardPath], {
      cwd: ROOT_DIR,
      encoding: 'utf-8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    return { ok: true, output: stdout.trim() };
  } catch (err) {
    const combined = [err.stdout, err.stderr]
      .filter(Boolean)
      .map((s) => s.toString().trim())
      .filter(Boolean)
      .join('\n');
    return { ok: false, output: combined || err.message };
  }
}

// --- Gate 4 helpers: betting terms (#250) ------------------------------
// Policy (owner, 2026-12-03/04): ban only words for actual bets. Keep this
// list in sync with CLAUDE.md "Betting-term policy".
//
// Single banned words (whole-word match on split tokens).
export const BANNED_BET_WORDS = new Set([
  'wager', 'wagers', 'wagered', 'wagering',
  'stake', 'stakes', 'staked',
  'moneyline', 'moneylines',
  'parlay', 'parlays',
  'sportsbook', 'sportsbooks',
  'bookmaker', 'bookmakers',
  'vig', 'vigorish',
  'spread', 'spreads',
  'bet', 'bets', 'betting', 'bettor', 'bettors',
  'gambling', 'gamble', 'gambler', 'gamblers',
]);
// Banned multi-word phrases: consecutive tokens anywhere in one key or one
// string value (covers snake_case, camelCase and spaced text).
export const BANNED_BET_PHRASES = [
  ['american', 'odds'],
  ['decimal', 'odds'],
  ['fractional', 'odds'],
  ['market', 'odds'],
  ['implied', 'probability'],
];
// Banned compounds: consecutive tokens inside ONE whitespace-free chunk
// (over_under, overUnder, over/under, odds-on). Matching these only within
// a chunk keeps ordinary prose like "playoff odds on Monday" allowed.
export const BANNED_BET_COMPOUNDS = [
  ['over', 'under'],
  ['odds', 'on'],
];
// Explicitly allowed (documented; none of these are in the lists above):
// odds, log_odds/log-odds, playoff odds, postseason odds, favorite(s),
// upset(s), juice.

function splitChunk(chunk) {
  return chunk
    .replace(/([a-z0-9])([A-Z])/g, '$1 $2')
    .replace(/([A-Z]+)([A-Z][a-z])/g, '$1 $2')
    .split(/[^A-Za-z0-9]+/)
    .filter(Boolean)
    .map((t) => t.toLowerCase());
}

function hasSequence(tokens, seq) {
  for (let i = 0; i + seq.length <= tokens.length; i++) {
    if (seq.every((w, j) => tokens[i + j] === w)) return true;
  }
  return false;
}

/** Return the banned terms found in one key or string value. */
export function findBetTermsInText(text) {
  const hits = new Set();
  const chunks = String(text).split(/\s+/).filter(Boolean);
  const allTokens = [];
  for (const chunk of chunks) {
    const tokens = splitChunk(chunk);
    for (const seq of BANNED_BET_COMPOUNDS) {
      if (hasSequence(tokens, seq)) hits.add(seq.join('_'));
    }
    allTokens.push(...tokens);
  }
  for (const t of allTokens) {
    if (BANNED_BET_WORDS.has(t)) hits.add(t);
  }
  for (const seq of BANNED_BET_PHRASES) {
    if (hasSequence(allTokens, seq)) hits.add(seq.join('_'));
  }
  return [...hits];
}

/** Walk a parsed JSON value; return [{ jsonPath, where, text, terms }]. */
export function findBetTermsInJson(value, jsonPath = '$') {
  const out = [];
  const visit = (v, p) => {
    if (typeof v === 'string') {
      const terms = findBetTermsInText(v);
      if (terms.length) out.push({ jsonPath: p, where: 'value', text: v, terms });
    } else if (Array.isArray(v)) {
      v.forEach((item, i) => visit(item, `${p}[${i}]`));
    } else if (v && typeof v === 'object') {
      for (const [k, child] of Object.entries(v)) {
        const terms = findBetTermsInText(k);
        if (terms.length) out.push({ jsonPath: `${p}.${k}`, where: 'key', text: k, terms });
        visit(child, `${p}.${k}`);
      }
    }
  };
  visit(value, jsonPath);
  return out;
}

/** Scan one JSON file. Unparseable files are scanned as one raw string. */
export function scanJsonFileForBetTerms(filePath) {
  let raw = fs.readFileSync(filePath, 'utf-8');
  if (raw.charCodeAt(0) === 0xfeff) raw = raw.slice(1);
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch {
    const terms = findBetTermsInText(raw);
    return terms.length ? [{ jsonPath: '(unparseable)', where: 'raw', text: '', terms }] : [];
  }
  return findBetTermsInJson(parsed);
}

/**
 * Scan every *.json under each sport's web/public/data/ (recursive), plus the
 * aggregator's own contract schemas under schemas/ (#342), plus the site
 * search index built from them (#317; only when rootDir has nav/switcher.json).
 */
export function checkBettingTerms(rootDir = ROOT_DIR) {
  const hits = [];
  let filesScanned = 0;
  for (const sport of SPORT_DIRS) {
    const dataDir = path.join(rootDir, sport, 'web', 'public', 'data');
    if (!fs.existsSync(dataDir)) continue;
    walk(dataDir, (filePath) => {
      if (path.extname(filePath).toLowerCase() !== '.json') return;
      filesScanned++;
      for (const h of scanJsonFileForBetTerms(filePath)) {
        hits.push({ file: path.relative(rootDir, filePath), ...h });
      }
    });
  }
  const schemaDir = path.join(rootDir, 'schemas');
  if (fs.existsSync(schemaDir)) {
    walk(schemaDir, (filePath) => {
      if (path.extname(filePath).toLowerCase() !== '.json') return;
      filesScanned++;
      for (const h of scanJsonFileForBetTerms(filePath)) {
        hits.push({ file: path.relative(rootDir, filePath), ...h });
      }
    });
  }
  // The site search index (#317): built from the files above, so it is
  // scanned as the visitor will receive it (labels, hub names, URLs).
  const built = buildSearchIndexFromRepo(rootDir);
  if (built) {
    filesScanned++;
    for (const h of findBetTermsInJson(built.index)) {
      hits.push({ file: `${INDEX_FILE} (built from <sport>/web/public/data)`, ...h });
    }
  }
  return { filesScanned, hits };
}

/**
 * Sports whose gate 5 or gate 6 failed (#357, owner decision 2026-12-10):
 * with hold-back on, those sports are held back and the deploy serves their
 * last good build while the other sports publish. Returns the sorted list.
 */
export function heldBackSports(ledgerSports, wpaSports) {
  const held = new Set();
  for (const r of [...ledgerSports, ...wpaSports]) {
    if (r.status === 'failed') held.add(r.sport);
  }
  return [...held].sort();
}

/**
 * The deploy decision for gates 5 and 6. Hold-back is opt-in
 * (PREDEPLOY_HOLD_BACK=1, set only by deploy.yml), so the pull-request check
 * still fails on a bad ledger or WPA file. Holding back every sport would
 * publish nothing new, so that blocks instead.
 */
export function gate56Decision(held, { holdBack, allSports = ['mlb', 'nba', 'nfl', 'wnba'] }) {
  if (held.length === 0) return { blocked: false, heldBack: [] };
  if (!holdBack) return { blocked: true, heldBack: [] };
  if (allSports.every((s) => held.includes(s))) return { blocked: true, heldBack: [] };
  return { blocked: false, heldBack: held };
}

async function main() {
  console.log('=== Pre-publish gate (#98, #108, #250, #298, #342, #381) ===');
  console.log('Hard gates: uncommitted drift, synthetic-data flags, fabrication idioms, betting terms, forecast ledger, Win Probability Added contract, standard scores.');
  console.log('Warn-only: accessibility (not run by this script; see #96).');
  console.log('');

  let blocked = false;

  // --- Gate 1: uncommitted drift -------------------------------------
  const drift = checkUncommittedDrift();
  if (drift.length > 0) {
    blocked = true;
    console.log('BLOCKED: uncommitted drift detected.');
    for (const d of drift) {
      console.log(`  scope: ${d.scope}`);
      for (const f of d.files.slice(0, 20)) {
        console.log(`    ${f}`);
      }
      if (d.files.length > 20) {
        console.log(`    ... and ${d.files.length - 20} more`);
      }
    }
  } else {
    console.log('OK: no uncommitted drift.');
  }

  // --- Gate 2: synthetic-data flags -----------------------------------
  const flags = checkSyntheticDataFlags();
  if (flags.length > 0) {
    blocked = true;
    console.log('BLOCKED: synthetic-data flag(s) found in tracked source:');
    for (const f of flags.slice(0, 20)) {
      console.log(`  ${f}`);
    }
    if (flags.length > 20) {
      console.log(`  ... and ${flags.length - 20} more`);
    }
  } else {
    console.log('OK: no synthetic-data flags found.');
  }

  // --- Gate 3: fabrication idioms (#108) ------------------------------
  const fabricationGate = checkFabricationIdioms();
  if (!fabricationGate.ok) {
    blocked = true;
    console.log('BLOCKED: fabrication-idiom guard failed:');
    // The guard lists every scanned, excluded and skipped file on stdout
    // before the violations on stderr; drop those listings so the violations
    // are shown (front-office#491 part 1 added the skipped list).
    for (const line of guardSummaryLines(fabricationGate.output)) {
      console.log(`  ${line}`);
    }
  } else {
    const summary = guardSummaryLines(fabricationGate.output);
    console.log(`OK: ${summary[summary.length - 1] || 'no unreviewed fabrication idioms found.'}`);
  }

  // --- Gate 4: betting terms in published JSON (#250) -----------------
  const betGate = checkBettingTerms(ROOT_DIR);
  if (betGate.hits.length > 0) {
    blocked = true;
    console.log(`BLOCKED: betting term(s) found in published JSON (${betGate.hits.length} hit(s)):`);
    for (const h of betGate.hits.slice(0, 40)) {
      const snippet = h.text.length > 80 ? `${h.text.slice(0, 77)}...` : h.text;
      console.log(`  ${h.file} ${h.jsonPath} [${h.where}] terms=${h.terms.join(',')} "${snippet}"`);
    }
    if (betGate.hits.length > 40) {
      console.log(`  ... and ${betGate.hits.length - 40} more`);
    }
  } else {
    console.log(`OK: no betting terms in ${betGate.filesScanned} published JSON file(s).`);
  }

  // --- Gate 5: forecast ledger (#298) --------------------------------
  const ledgerGate = await checkForecastLedgers(ROOT_DIR);
  for (const r of ledgerGate.sports) {
    if (r.status === 'failed') {
      console.log(`FAILED: forecast ledger for ${r.sport} failed (${r.errors.length} error(s)):`);
      for (const e of r.errors.slice(0, 40)) console.log(`  ${e}`);
      if (r.errors.length > 40) console.log(`  ... and ${r.errors.length - 40} more`);
    } else if (r.status === 'missing') {
      console.log(`WARN: forecast ledger for ${r.sport}: ${r.warnings.join('; ')} (warn-only until all four sports publish).`);
      continue;
    } else {
      console.log(`OK: forecast ledger for ${r.sport} is valid and append-only (withdrawn rows: ${r.withdrawn}).`);
    }
    for (const c of r.corrections) console.log(`  CORRECTION: ${c}`);
    for (const w of r.warnings) console.log(`  WARN: ${w}`);
  }

  // --- Gate 6: Win Probability Added contract (#342) ------------------
  // (Gate 5 is the forecast ledger from #298, on its own branch.)
  const wpaGate = checkWpaFiles(ROOT_DIR);
  for (const r of wpaGate.sports) {
    if (r.status === 'failed') {
      console.log(`FAILED: Win Probability Added files for ${r.sport} failed (${r.errors.length} error(s)):`);
      for (const e of r.errors.slice(0, 40)) console.log(`  ${e}`);
      if (r.errors.length > 40) console.log(`  ... and ${r.errors.length - 40} more`);
    } else if (r.status === 'missing') {
      console.log(`WARN: Win Probability Added for ${r.sport}: ${r.warnings.join('; ')} (warn-only until a sport publishes).`);
      continue;
    } else {
      console.log(`OK: Win Probability Added files for ${r.sport} are valid (${r.gamesChecked} game file(s)).`);
    }
    for (const w of r.warnings) console.log(`  WARN: ${w}`);
  }

  // --- Gates 5 and 6: hold back the failing sports (#357) -------------
  const holdBack = process.env.PREDEPLOY_HOLD_BACK === '1';
  const held = heldBackSports(ledgerGate.sports, wpaGate.sports);
  const decision = gate56Decision(held, { holdBack });
  if (decision.blocked) {
    blocked = true;
    console.log(holdBack
      ? `BLOCKED: gates 5/6 failed for every sport (${held.join(', ')}); nothing new to publish.`
      : `BLOCKED: gates 5/6 failed for ${held.join(', ')} (hold-back is off outside deploy.yml).`);
  } else if (decision.heldBack.length > 0) {
    for (const sport of decision.heldBack) {
      console.log(`HELD BACK: ${sport.toUpperCase()} failed gate 5 or 6. The site keeps serving ${sport.toUpperCase()}'s last good deploy (tag release-${sport}-latest); the other sports publish. This is not a failed deploy: fo_deploy.ps1 -Action verify will show ${sport} as "differs" until ${sport.toUpperCase()} passes again.`);
      if (process.env.GITHUB_ACTIONS) {
        console.log(`::warning title=${sport.toUpperCase()} held back (gate 5/6)::${sport.toUpperCase()} is served from its last good deploy; verify will show it as "differs" until it passes again.`);
      }
    }
  }
  if (process.env.GITHUB_OUTPUT) {
    fs.appendFileSync(process.env.GITHUB_OUTPUT, `held_back=${decision.heldBack.join(',')}
`);
  }

  // --- Gate 7: standard scores block and fields (#381) ----------------
  const zsGate = checkStandardScoresFiles(ROOT_DIR);
  for (const r of zsGate.sports) {
    if (r.status === 'failed') {
      blocked = true;
      console.log(`BLOCKED: gate 7 standard scores for ${r.sport} failed (${r.errors.length} error(s)):`);
      for (const e of r.errors.slice(0, 40)) console.log(`  ${e}`);
      if (r.errors.length > 40) console.log(`  ... and ${r.errors.length - 40} more`);
    } else if (r.status === 'none') {
      console.log(`OK: gate 7 standard scores for ${r.sport}: none of ${r.filesScanned} published JSON file(s) carries a standard_scores block (nothing to check).`);
    } else {
      console.log(`OK: gate 7 standard scores for ${r.sport}: ${r.filesWithBlock} file(s) with a standard_scores block are valid.`);
    }
    for (const w of r.warnings) console.log(`  WARN: ${w}`);
  }

  console.log('');
  if (blocked) {
    console.log('Result: BLOCKED — deploy will not proceed.');
    process.exitCode = 1;
  } else {
    console.log('Result: CLEAR — proceeding to publish.');
    process.exitCode = 0;
  }
}

// Run only when invoked directly, so tests can import the gate-4 helpers.
const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  await main();
}
