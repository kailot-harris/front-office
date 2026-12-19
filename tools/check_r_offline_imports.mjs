#!/usr/bin/env node
/**
 * Static offline-CI R library import guard.
 *
 * Scans every `.R` file under this repo's four sport subtree mirrors (`mlb/`,
 * `nba/`, `nfl/`, `wnba/`, skipping `node_modules`, `.git`, `renv`, `archive`,
 * and `tests`) for unconditional `library(pkg)` / `require(pkg)` calls that
 * attach heavy network-fetch packages (hoopR, nflfastR, nflreadr, wehoop,
 * baseballr). Such calls make a script fail to even load on an offline CI host
 * that lacks those packages. Lazy `requireNamespace("pkg", quietly = TRUE)`
 * guards are the preferred pattern and are never flagged.
 *
 * R `#` comments are stripped (respecting quotes) and string literal contents
 * are masked, so `library(...)` text inside comments or strings never matches.
 *
 * Existing hits must be listed in the reviewed allow-list
 * (`tools/r_offline_imports_allowlist.json`, entries `{file, line, package,
 * reason}`). The guard fails on any un-allowlisted hit AND on any stale entry
 * that no longer matches a hit on disk, so entries are removed as files migrate
 * to `requireNamespace`.
 *
 * Never writes inside `mlb/`, `nba/`, `nfl/`, or `wnba/`. A directory that
 * holds its own `.git` file or folder (a nested checkout or worktree) is not
 * part of the scanned repo and is skipped.
 *
 * SHARED FILE (front-office#498): this exact file is also kept in each sport
 * repo as `tools/check_r_offline_imports.mjs`, byte-identical, so a sport pull
 * request runs the same rule before its lines can reach the aggregator. The
 * aggregator holds the copies identical: `tools/check_shared_file_drift.mjs`
 * compares the sports with each other, and
 * `tools/test_check_r_offline_imports.mjs` compares this file with each sport
 * mirror. Only the invocation differs:
 *
 *   aggregator, all four sports:  node tools/check_r_offline_imports.mjs
 *   aggregator, one sport:        node tools/check_r_offline_imports.mjs --sport nba
 *   inside a sport repo:          node tools/check_r_offline_imports.mjs --sport-repo nba
 *
 * Allow-lists. A sport repo keeps its own reviewed entries in
 * `tools/r_offline_imports_allowlist.json`, paths relative to that repo. In
 * the aggregator, a sport whose mirror carries that file is checked against
 * it alone; a sport without one falls back to this repo's central
 * `tools/r_offline_imports_allowlist.json` (paths prefixed `<sport>/`). Each
 * grandfathered line therefore has one owner, and migrating it is a change in
 * the sport repo only.
 * `--allowlist` replaces the central list (aggregator) or the sport's own list
 * (sport repo); it never overrides a list a sport mirror carries.
 *
 * Usage:
 *   node tools/check_r_offline_imports.mjs [--root <dir>] [--allowlist <path>]
 *                                          [--sport <name> | --sport-repo <name>]
 *
 * Environment overrides (used by tests):
 *   OFFLINE_R_GUARD_ROOT       Root directory containing sport subtrees
 *   OFFLINE_R_GUARD_ALLOWLIST  Path to JSON allow-list file
 *
 * Exit codes:
 *   0 = clean
 *   1 = un-allowlisted hit(s) or stale allow-list entries (a fault in the scanned files)
 *   2 = the check itself could not run (bad argument, unreadable or invalid allow-list)
 */

import { readFileSync, readdirSync, existsSync, realpathSync } from 'node:fs';
import { join, dirname, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const DEFAULT_ROOT = join(__dirname, '..');
const DEFAULT_ALLOWLIST = join(__dirname, 'r_offline_imports_allowlist.json');
export const SPORT_ALLOWLIST = 'tools/r_offline_imports_allowlist.json';

export const SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const SKIP_DIRS = new Set(['node_modules', '.git', 'renv', 'archive', 'tests']);
export const HEAVY_PACKAGES = ['hoopR', 'nflfastR', 'nflreadr', 'wehoop', 'baseballr'];
const HEAVY_SET = new Set(HEAVY_PACKAGES);

/**
 * Returns a copy of `source` with `#` comments blanked and the contents of
 * quoted literals replaced by spaces (quote characters kept). Line structure
 * and character offsets are preserved.
 */
export function maskCommentsAndStrings(source) {
  const out = [];
  let inQuote = null;
  let inComment = false;

  for (let i = 0; i < source.length; i += 1) {
    const ch = source[i];

    if (inComment) {
      if (ch === '\n' || ch === '\r') {
        if (ch === '\n') inComment = false;
        out.push(ch);
      } else {
        out.push(' ');
      }
      continue;
    }

    if (inQuote !== null) {
      if (ch === '\\' && i + 1 < source.length) {
        out.push(' ', source[i + 1] === '\n' ? '\n' : ' ');
        i += 1;
        continue;
      }
      if (ch === inQuote) {
        inQuote = null;
        out.push(ch);
      } else {
        out.push(ch === '\n' || ch === '\r' ? ch : ' ');
      }
      continue;
    }

    if (ch === '"' || ch === "'" || ch === '`') {
      inQuote = ch;
      out.push(ch);
      continue;
    }
    if (ch === '#') {
      inComment = true;
      out.push(' ');
      continue;
    }
    out.push(ch);
  }
  return out.join('');
}

function lineNumberAt(text, index) {
  let line = 1;
  for (let i = 0; i < index; i += 1) {
    if (text.charCodeAt(i) === 10) line += 1;
  }
  return line;
}

const CALL_RE = /(?<![A-Za-z0-9_.])(library|require)\s*\(\s*/g;
const ARG_RE = /^(?:package\s*=\s*)?(["'`]?)([A-Za-z][A-Za-z0-9.]*)\1\s*[,)]/;

/** Returns hits `{file, line, package, call}` for one file's source text. */
export function scanSource(relPath, source) {
  const masked = maskCommentsAndStrings(source);
  const hits = [];
  for (const m of masked.matchAll(CALL_RE)) {
    const argStart = m.index + m[0].length;
    // Read the argument from the raw source (masked text blanks quoted names),
    // but only after confirming the call itself is live code.
    const argMatch = ARG_RE.exec(source.slice(argStart, argStart + 80));
    if (!argMatch) continue;
    const pkg = argMatch[2];
    if (!HEAVY_SET.has(pkg)) continue;
    hits.push({ file: relPath, line: lineNumberAt(masked, m.index), package: pkg, call: m[1] });
  }
  return hits;
}

export function loadAllowlist(allowlistPath) {
  const parsed = JSON.parse(readFileSync(allowlistPath, 'utf8'));
  const rawEntries = Array.isArray(parsed) ? parsed : parsed?.entries;
  if (!Array.isArray(rawEntries)) {
    throw new Error(`Allow-list at ${allowlistPath} must contain an 'entries' array.`);
  }
  return rawEntries.map((entry, idx) => {
    if (!entry || typeof entry !== 'object') throw new Error(`Allow-list entry #${idx} must be an object.`);
    const file = typeof entry.file === 'string' ? entry.file.replace(/\\/g, '/').trim() : '';
    const pkg = typeof entry.package === 'string' ? entry.package.trim() : '';
    const reason = typeof entry.reason === 'string' ? entry.reason.trim() : '';
    if (!file || file.includes('*')) throw new Error(`Allow-list entry #${idx} must specify an exact 'file' path.`);
    if (!Number.isInteger(entry.line) || entry.line < 1) throw new Error(`Allow-list entry #${idx} (${file}) needs a positive integer 'line'.`);
    if (!HEAVY_SET.has(pkg)) throw new Error(`Allow-list entry #${idx} (${file}) has unknown package '${pkg}'.`);
    if (reason.length < 10 || /[\r\n]/.test(reason)) throw new Error(`Allow-list entry #${idx} (${file}) needs a concrete one-line 'reason'.`);
    return { file, line: entry.line, package: pkg, reason };
  });
}

function collectRFiles(dirs) {
  const collected = [];
  function walk(dir, base, prefix) {
    let entries;
    try {
      entries = readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const entry of entries) {
      if (SKIP_DIRS.has(entry.name) || entry.isSymbolicLink()) continue;
      const full = join(dir, entry.name);
      if (entry.isDirectory()) {
        if (!existsSync(join(full, '.git'))) walk(full, base, prefix);
      } else if (entry.isFile() && /\.R$/.test(entry.name)) {
        collected.push({ absPath: full, relPath: `${prefix}${relative(base, full).replace(/\\/g, '/')}` });
      }
    }
  }
  for (const { base, prefix } of dirs) {
    if (existsSync(base)) walk(base, base, prefix);
  }
  collected.sort((a, b) => a.relPath.localeCompare(b.relPath));
  return collected;
}

const keyOf = (x) => `${x.file}:${x.line}:${x.package}`;

/**
 * Scans one layout. Every file path is reported as `<sport>/<path>`; in
 * sport-repo mode `main()` prints it without the prefix.
 *
 * - aggregator layout (default): `rootDir` holds `mlb/ nba/ nfl/ wnba/`;
 *   `sport` limits the scan, and the allow-list, to one of them.
 * - sport-repo layout: `sportRepo` names the sport whose files sit at `rootDir`.
 */
export function scanRepository({ rootDir = DEFAULT_ROOT, allowlistPath = null, sport = null, sportRepo = null } = {}) {
  for (const name of [sport, sportRepo]) {
    if (name !== null && !SPORTS.includes(name)) throw new Error(`Unknown sport '${name}' (allowed: ${SPORTS.join(', ')}).`);
  }
  if (sport && sportRepo) throw new Error('Use --sport or --sport-repo, not both.');
  const sports = sportRepo ? [sportRepo] : sport ? [sport] : SPORTS;
  const central = allowlistPath || DEFAULT_ALLOWLIST;

  const dirs = [];
  const allowlist = [];
  for (const s of sports) {
    const sportDir = sportRepo ? rootDir : join(rootDir, s);
    dirs.push({ base: sportDir, prefix: `${s}/` });
    const ownList = allowlistPath && sportRepo ? allowlistPath : join(sportDir, SPORT_ALLOWLIST);
    if (sportRepo || existsSync(ownList)) {
      // The sport's own list; in a sport repo a missing file means no grandfathered lines.
      if (existsSync(ownList)) allowlist.push(...loadAllowlist(ownList).map((e) => ({ ...e, file: `${s}/${e.file}` })));
    } else {
      allowlist.push(...loadAllowlist(central).filter((e) => e.file.startsWith(`${s}/`)));
    }
  }
  if (!sportRepo && !sport) {
    // Central entries outside the four sport folders can never match; they report as stale.
    allowlist.push(...loadAllowlist(central).filter((e) => !SPORTS.some((s) => e.file.startsWith(`${s}/`))));
  }

  const files = collectRFiles(dirs);
  const hits = files.flatMap(({ absPath, relPath }) => scanSource(relPath, readFileSync(absPath, 'utf8')));

  const allowKeys = new Set(allowlist.map(keyOf));
  const hitKeys = new Set(hits.map(keyOf));
  const violations = hits.filter((h) => !allowKeys.has(keyOf(h)));
  const stale = allowlist.filter((e) => !hitKeys.has(keyOf(e)));

  return { filesScanned: files.length, allowlistEntries: allowlist.length, hits, violations, stale, sports };
}

function parseCliArgs(argv) {
  let rootDir = process.env.OFFLINE_R_GUARD_ROOT || DEFAULT_ROOT;
  let allowlistPath = process.env.OFFLINE_R_GUARD_ALLOWLIST || null;
  let sport = null;
  let sportRepo = null;
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--root' && argv[i + 1]) {
      rootDir = resolve(argv[i + 1]);
      i += 1;
    } else if (argv[i] === '--allowlist' && argv[i + 1]) {
      allowlistPath = resolve(argv[i + 1]);
      i += 1;
    } else if (argv[i] === '--sport' && argv[i + 1]) {
      sport = argv[i + 1];
      i += 1;
    } else if (argv[i] === '--sport-repo' && argv[i + 1]) {
      sportRepo = argv[i + 1];
      i += 1;
    } else {
      throw new Error(`Unknown or incomplete argument: ${argv[i]}`);
    }
  }
  return { rootDir, allowlistPath, sport, sportRepo };
}

function main() {
  let report;
  let args = {};
  try {
    args = parseCliArgs(process.argv.slice(2));
    report = scanRepository(args);
  } catch (err) {
    console.error(`check_r_offline_imports: ERROR -- the check could not run: ${err.message}`);
    process.exit(2);
  }
  // In a sport repo, print paths as they are in that repo.
  const shown = (f) => (args.sportRepo ? f.slice(args.sportRepo.length + 1) : f);
  const listFile = args.sportRepo ? SPORT_ALLOWLIST : `tools/r_offline_imports_allowlist.json or <sport>/${SPORT_ALLOWLIST}`;

  if (report.violations.length > 0 || report.stale.length > 0) {
    console.error(
      `check_r_offline_imports: FAILED -- ${report.violations.length} un-allowlisted heavy import(s), ${report.stale.length} stale allow-list entr(ies) across ${report.filesScanned} R file(s):`
    );
    for (const v of report.violations) console.error(`  - ${shown(v.file)}:${v.line} ${v.call}(${v.package})`);
    for (const s of report.stale) console.error(`  - STALE allow-list entry ${shown(s.file)}:${s.line} (${s.package}) no longer matches on disk`);
    console.error('');
    console.error('Fix: replace library()/require() with a lazy requireNamespace("pkg", quietly = TRUE) guard');
    console.error(`(preferred), or update ${listFile} (remove stale entries).`);
    process.exit(1);
  }

  console.log(
    `check_r_offline_imports: OK -- scanned ${report.filesScanned} R file(s) across ${report.sports.join(', ')} (${report.hits.length} allow-listed hit(s), 0 violations, 0 stale)`
  );
}

const isMain =
  Boolean(process.argv[1]) &&
  existsSync(resolve(process.argv[1])) &&
  realpathSync(resolve(process.argv[1])) === realpathSync(fileURLToPath(import.meta.url));

if (isMain) main();
