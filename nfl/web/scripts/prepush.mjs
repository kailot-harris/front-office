#!/usr/bin/env node
/**
 * One local check to run before every push (front-office#442, CI-2).
 *
 *   cd web && npm run prepush          # checks picked from what changed vs origin/main
 *   cd web && npm run prepush -- --all # every check below, whatever changed
 *
 * CI runs on one shared self-hosted desktop behind a one-slot host lock, so a
 * push that fails CI costs everyone queued behind it a full run. This runs the
 * cheap part of CI locally first. It never runs the production build or the
 * Playwright browser suite. Target: under about 3 minutes.
 *
 * Steps, in order (each runs even if an earlier one failed, as in CI):
 *   1. web: `npm run test:fast` (scripts/run-test-suite.mjs --fast), which is
 *      TypeScript, ESLint, vitest node and vitest components. Always runs.
 *   2. R, when the change can affect R (the same rule CI uses,
 *      .github/scripts/ci-changes.sh): the parse check and the chart-script
 *      authenticity check, then R tests. With R_TESTS = 'runner' that is the
 *      CI runner itself (.github/scripts/run-tests.R, every test). With
 *      R_TESTS = 'selected' (repos whose full R suite takes several minutes)
 *      it is only the tests/test_*.R files that changed or that name a
 *      changed R file, directly or through one R file that names it, run
 *      several at a time; `--all` runs every tests/test_*.R that way. CI
 *      still runs the whole suite.
 *   3. front-office contract checks, when published data under
 *      web/public/data/ (or the vendored checks) changed: the same commands as
 *      the quick-checks job in .github/workflows/ci.yml.
 *
 * "Changed" means the diff from the merge base with origin/main to the working
 * tree, plus untracked files. Run `git fetch origin` first if origin/main is
 * old; an old origin/main only makes this run more checks, never fewer. If the
 * changed paths cannot be worked out, every step runs.
 *
 * Exit code 0 only when every step that ran passed.
 */

import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// ------------------------------------------------------- per-repo settings ---
// Mirror .github/workflows/ci.yml. Keep in step with it when that file changes.
const SPORT = 'nfl';
// As CI's web and R jobs: allow the between-publishes state the results refresh
// leaves (web/tests/helpers/refreshState.ts). The publish gate does not set it.
const WEB_ENV = { FO_REFRESH_STATE_OK: '1' };
const R_ENV = WEB_ENV;
// 'selected': tests/test_*.R picked from the change, run in parallel.
// 'runner': .github/scripts/run-tests.R, the whole suite, as CI runs it.
const R_TESTS = 'selected';
const CONTRACT_CHECKS = [
  ['node', 'tools/fo-contract-checks/sync.mjs', '--verify'],
  ['node', 'tools/fo-contract-checks/scripts/forecast_ledger_check.mjs', '--sport', SPORT, '--repo', '.'],
  ['node', 'tools/fo-contract-checks/scripts/wpa_check.mjs', '--sport', SPORT, '--repo', '.'],
  ['node', 'tools/fo-contract-checks/standard_scores_repo_check.mjs', '--sport', SPORT, '--repo', '.'],
];
// ------------------------------------------------------------------------------

const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REPO = path.resolve(WEB_DIR, '..');
const ALL = process.argv.includes('--all');
const IS_WIN = process.platform === 'win32';

function git(args) {
  const r = spawnSync('git', args, { cwd: REPO, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${(r.stderr || '').trim()}`);
  return r.stdout;
}

function changedPaths() {
  const base = git(['merge-base', 'HEAD', 'origin/main']).trim();
  const tracked = git(['diff', '--name-only', base]);
  const untracked = git(['ls-files', '--others', '--exclude-standard']);
  return [...new Set(`${tracked}\n${untracked}`.split(/\r?\n/).filter(Boolean))];
}

// Git for Windows' bash, not C:\Windows\System32\bash.exe (WSL), which may
// come first on PATH in PowerShell.
function bashPath() {
  if (!IS_WIN) return 'bash';
  const r = spawnSync('git', ['--exec-path'], { encoding: 'utf8' });
  if (r.status === 0) {
    // <git>/mingw64/libexec/git-core -> <git>/bin/bash.exe
    const candidate = path.resolve(r.stdout.trim(), '..', '..', '..', 'bin', 'bash.exe');
    if (fs.existsSync(candidate)) return candidate;
  }
  return 'bash';
}

/** web/r flags from CI's own classifier, so local and CI agree. */
function classify(paths) {
  const r = spawnSync(bashPath(), ['.github/scripts/ci-changes.sh'], {
    cwd: REPO,
    input: paths.join('\n') + '\n',
    encoding: 'utf8',
  });
  if (r.status !== 0) throw new Error(`ci-changes.sh failed: ${(r.stderr || '').trim()}`);
  const out = Object.fromEntries(
    r.stdout.split(/\r?\n/).filter((l) => l.includes('=')).map((l) => l.split('=')),
  );
  return { web: out.web === 'true', r: out.r === 'true' };
}

/**
 * tests/test_*.R files for R_TESTS = 'selected': every one with --all or when
 * the R tooling itself changed; otherwise the changed ones plus those that
 * name a changed R file, directly or through one R file that names it
 * (tests source the files they test by name).
 */
function selectRTests(paths) {
  const all = fs
    .readdirSync(path.join(REPO, 'tests'))
    .filter((f) => /^test_.*\.R$/.test(f))
    .sort()
    .map((f) => `tests/${f}`);
  if (paths === null) return all;
  if (paths.some((p) => p.startsWith('.github/') || p === 'renv.lock' || p.endsWith('.Rprofile'))) return all;
  const changedR = paths.filter((p) => /\.R$/i.test(p) && fs.existsSync(path.join(REPO, p)));
  const picked = new Set(changedR.filter((p) => all.includes(p)));
  const names = new Set(changedR.filter((p) => !all.includes(p)).map((p) => path.basename(p)));
  const grepR = (needles) => {
    if (needles.size === 0) return [];
    const args = ['grep', '-l', '-F'];
    for (const n of needles) args.push('-e', n);
    const r = spawnSync('git', [...args, '--', '*.R'], { cwd: REPO, encoding: 'utf8' });
    return r.status === 0 ? r.stdout.split(/\r?\n/).filter(Boolean) : [];
  };
  for (const f of grepR(names)) names.add(path.basename(f));
  for (const f of grepR(names)) if (all.includes(f)) picked.add(f);
  return [...picked].sort();
}

/** Run R test files several at a time; print the output of failures only. */
async function runRTestsParallel(files) {
  const workers = Math.max(2, Math.min(8, Math.floor(os.cpus().length / 2)));
  console.log(`${files.length} file(s), ${workers} at a time`);
  const failures = [];
  let next = 0;
  const one = () =>
    new Promise((resolve) => {
      const f = files[next++];
      if (!f) return resolve(false);
      const child = spawn('Rscript', [f], { cwd: REPO, env: { ...process.env, ...R_ENV } });
      let out = '';
      child.stdout.on('data', (d) => (out += d));
      child.stderr.on('data', (d) => (out += d));
      child.on('error', (e) => {
        failures.push({ f, out: `could not start Rscript: ${e.message}` });
        resolve(true);
      });
      child.on('close', (code) => {
        if (code !== 0) failures.push({ f, out });
        console.log(`  ${code === 0 ? 'pass' : 'FAIL'}  ${f}`);
        resolve(true);
      });
    });
  await Promise.all(
    Array.from({ length: workers }, async () => {
      while (await one());
    }),
  );
  for (const { f, out } of failures) console.log(`\n---- ${f} (failed)\n${out}`);
  console.log(`${files.length - failures.length} passed, ${failures.length} failed`);
  return failures.length === 0;
}

let runR = true;
let runContracts = true;
let reason = '--all';
let paths = null;
if (!ALL) {
  try {
    paths = changedPaths();
    runR = paths.length === 0 ? false : classify(paths).r;
    runContracts = paths.some(
      (p) => p.startsWith('web/public/data/') || p.startsWith('tools/fo-contract-checks/'),
    );
    reason = `${paths.length} changed path(s) vs origin/main`;
  } catch (err) {
    paths = null;
    reason = `could not work out the changed paths (${err.message}); running everything`;
  }
}

const steps = [{ label: 'web: npm run test:fast (types, lint, vitest)', cwd: WEB_DIR, cmd: ['npm', 'run', 'test:fast'], env: WEB_ENV }];
if (runR) {
  steps.push(
    { label: 'R: parse every tracked R file', cwd: REPO, cmd: ['Rscript', '.github/scripts/parse-all.R'] },
    { label: 'R: chart-script authenticity', cwd: REPO, cmd: ['Rscript', '.github/scripts/check-chart-authenticity.R'] },
    // front-office#498: the aggregator's R offline-import rule, as CI's quick checks run it.
    { label: 'R: offline-import check (front-office rule)', cwd: REPO, cmd: ['node', 'tools/check_r_offline_imports.mjs', '--sport-repo', 'nfl'] },
  );
  if (R_TESTS === 'runner') {
    steps.push({ label: 'R: tests (.github/scripts/run-tests.R)', cwd: REPO, cmd: ['Rscript', '.github/scripts/run-tests.R'] });
  } else {
    const files = selectRTests(paths);
    if (files.length) {
      steps.push({ label: `R: tests (${files.length} selected tests/test_*.R)`, run: () => runRTestsParallel(files) });
    } else {
      console.log('R tests: none name a changed R file');
    }
  }
}
if (runContracts) {
  for (const cmd of CONTRACT_CHECKS) {
    steps.push({ label: `contract: ${path.basename(cmd[1])}`, cwd: REPO, cmd });
  }
}

console.log(`prepush (${SPORT}): ${reason}`);
console.log(`  R checks: ${runR ? 'yes' : 'skipped, no change can affect R'}`);
console.log(`  contract checks: ${runContracts ? 'yes' : 'skipped, web/public/data unchanged'}\n`);

const t0 = Date.now();
const results = [];
for (const s of steps) {
  const start = Date.now();
  let ok;
  if (s.run) {
    console.log(`\n=== ${s.label}`);
    ok = await s.run();
  } else {
    console.log(`\n=== ${s.label}\n$ ${s.cmd.join(' ')}`);
    const r = spawnSync(s.cmd[0], s.cmd.slice(1), {
      cwd: s.cwd,
      stdio: 'inherit',
      shell: IS_WIN && s.cmd[0] === 'npm',
      env: { ...process.env, ...(s.cwd === REPO ? R_ENV : {}), ...(s.env ?? {}) },
    });
    ok = r.status === 0;
    if (r.error) console.error(`  could not start ${s.cmd[0]}: ${r.error.message}`);
  }
  results.push({ label: s.label, ok, secs: (Date.now() - start) / 1000 });
}

const total = (Date.now() - t0) / 1000;
console.log('\n=== prepush summary');
for (const r of results) console.log(`  ${r.ok ? 'PASS' : 'FAIL'}  ${r.secs.toFixed(0).padStart(4)}s  ${r.label}`);
const failed = results.filter((r) => !r.ok).length;
console.log(`  total ${total.toFixed(0)}s, ${failed ? `${failed} failed: do not push` : 'all passed'}`);
process.exit(failed ? 1 : 0);
